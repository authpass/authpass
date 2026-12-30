// Only a supported browser launches the EXE. The DLL runs in AuthPass.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#ifdef AUTHPASS_MSIX
#include <appmodel.h>
#endif
#include <bcrypt.h>
#include <tlhelp32.h>
#include <string>
#include <cstring>
#include "identity.h"

#pragma comment(lib, "advapi32.lib")
#pragma comment(lib, "bcrypt.lib")

namespace {
// The same as Frame.limit in the app. Passkeys need more than logins.
constexpr DWORD kMax = 16 * 1024 + 4;
constexpr auto kFirefoxFile = L"app.authpass.demo.firefox.json";
constexpr auto kFirefoxBridge = L"authpass-firefox.exe";

std::wstring sibling(const wchar_t* name) {
  wchar_t path[MAX_PATH];
  DWORD n = GetModuleFileNameW(nullptr, path, MAX_PATH);
  if (!n || n >= MAX_PATH) return {};
  std::wstring file(path);
  return file.substr(0, file.rfind(L'\\') + 1) + name;
}

// Stable across restarts and upgrades in place. A moved or second copy
// must not inherit the original installation's pairing.
std::wstring directoryId() {
  const auto folder = sibling(L".");
  if (folder.empty()) return {};
  HANDLE dir = CreateFileW(folder.c_str(), FILE_READ_ATTRIBUTES,
      FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
      OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, nullptr);
  if (dir == INVALID_HANDLE_VALUE) return {};
  wchar_t path[MAX_PATH + 8];
  DWORD length = GetFinalPathNameByHandleW(dir, path, ARRAYSIZE(path), 0);
  CloseHandle(dir);
  if (!length || length >= ARRAYSIZE(path)) return {};
  BYTE digest[32];
  if (BCryptHash(BCRYPT_SHA256_ALG_HANDLE, nullptr, 0, reinterpret_cast<PUCHAR>(path),
                 static_cast<ULONG>(length * sizeof(wchar_t)), digest, sizeof(digest)) != 0) return {};
  std::wstring name;
  constexpr auto hex = L"0123456789abcdef";
  for (BYTE b : digest) {
    name += hex[b >> 4];
    name += hex[b & 15];
  }
  return name;
}

// Routing only. Each connection still verifies the live peer below.
std::wstring pipeName() {
  TOKEN_STATISTICS stats{};
  DWORD bytes;
  if (!GetTokenInformation(GetCurrentProcessToken(), TokenStatistics,
                           &stats, sizeof(stats), &bytes)) return {};
  const auto id = directoryId();
  if (id.empty()) return {};
  return std::wstring(kPipe) + L"-" +
      std::to_wstring(stats.AuthenticationId.HighPart) + L"-" +
      std::to_wstring(stats.AuthenticationId.LowPart) + L"-" + id;
}

// Match a live process in this session. Keep the handle open across the
// check so a later lookup cannot silently substitute a recycled process ID.
bool matches(DWORD pid, const std::wstring& expected, bool parent = false) {
  HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | SYNCHRONIZE, FALSE, pid);
  if (!process) return false;
  DWORD ours, theirs, size = MAX_PATH;
  FILETIME created, child, end, kernel, user;
  wchar_t path[MAX_PATH];
  bool ok = ProcessIdToSessionId(pid, &theirs) &&
      ProcessIdToSessionId(GetCurrentProcessId(), &ours) && ours == theirs &&
      QueryFullProcessImageNameW(process, 0, path, &size) &&
      _wcsicmp(path, expected.c_str()) == 0 &&
      (!parent || (GetProcessTimes(process, &created, &end, &kernel, &user) &&
                   GetProcessTimes(GetCurrentProcess(), &child, &end, &kernel, &user) &&
                   CompareFileTime(&created, &child) <= 0)) &&
      WaitForSingleObject(process, 0) == WAIT_TIMEOUT;
  CloseHandle(process);
  return ok;
}

bool writeAll(HANDLE pipe, const void* bytes, DWORD size) {
  DWORD sent = 0;
  return size > 4 && size <= kMax &&
      WriteFile(pipe, bytes, size, &sent, nullptr) && sent == size;
}
}  // namespace

#ifdef DEMO_SERVER
// The Store changes directories with every update. Keep the grant scoped
// to this package family, but still route and check peers by exact path.
std::wstring pairingValue() {
#ifdef AUTHPASS_MSIX
  wchar_t family[PACKAGE_FAMILY_NAME_MAX_LENGTH + 1]{};
  UINT32 size = ARRAYSIZE(family);
  if (GetCurrentPackageFamilyName(&size, family) != ERROR_SUCCESS) return {};
  return std::wstring(L"Pairing-") + family;
#else
  const auto id = directoryId();
  return id.empty() ? std::wstring{} : L"Pairing-" + id;
#endif
}

// Keep one pending listener. Nonblocking calls let the Flutter isolate
// observe disconnects during approval without blocking the window thread.
#define API extern "C" __declspec(dllexport)
namespace {
constexpr auto owner = L"AuthPassRegisteredPath";

bool readPath(HKEY key, const wchar_t* name, std::wstring& result) {
  wchar_t buffer[MAX_PATH]{};
  DWORD size = sizeof(buffer), type;
  const auto status = RegQueryValueExW(key, name, nullptr, &type,
                                      reinterpret_cast<BYTE*>(buffer), &size);
  if (status == ERROR_FILE_NOT_FOUND) return true;
  if (status != ERROR_SUCCESS || type != REG_SZ || size < 2 * sizeof(wchar_t) ||
      size % sizeof(wchar_t) || buffer[size / sizeof(wchar_t) - 1] != 0 ||
      size != (wcslen(buffer) + 1) * sizeof(wchar_t)) return false;
  result = buffer;
  return true;
}

bool missing(const std::wstring& path) {
  if (GetFileAttributesW(path.c_str()) != INVALID_FILE_ATTRIBUTES) return false;
  const DWORD error = GetLastError();
  return error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND;
}

bool stale(HKEY key, const std::wstring& old, bool firefox) {
  std::wstring recorded;
  if (!readPath(key, owner, recorded) || recorded != old ||
      old.size() < 4 || old.substr(1, 2) != L":\\" ||
      old.substr(old.rfind(L'\\') + 1) !=
          (firefox ? kFirefoxFile : L"app.authpass.demo.json")) return false;
  const UINT drive = GetDriveTypeW(old.substr(0, 3).c_str());
  if (drive != DRIVE_FIXED && drive != DRIVE_REMOVABLE) return false;
  return missing(old) && missing(old.substr(0, old.rfind(L'\\') + 1) +
                                (firefox ? kFirefoxBridge : L"authpass-bridge.exe"));
}

#ifdef AUTHPASS_MSIX
// Preserve the original value name for existing Chromium installations.
const wchar_t* privateOwner(bool firefox) {
  return firefox ? L"AuthPassFirefoxRegisteredPath" : owner;
}
#endif

// Chromium predates the ownership markers. Firefox registrations have
// always included one, and Store installations also record it privately.
bool ownsFirefoxHost(HKEY key, const std::wstring& file) {
  std::wstring marker;
  if (!readPath(key, owner, marker) || marker != file) return false;
#ifdef AUTHPASS_MSIX
  HKEY store{};
  if (RegOpenKeyExW(HKEY_CURRENT_USER, kStore, 0, KEY_QUERY_VALUE, &store) != ERROR_SUCCESS) return false;
  std::wstring last;
  const bool owned = readPath(store, privateOwner(true), last) && last == file;
  RegCloseKey(store);
  return owned;
#else
  return true;
#endif
}

bool writeHost(HKEY key, const std::wstring& file, [[maybe_unused]] bool firefox) {
  const auto data = reinterpret_cast<const BYTE*>(file.c_str());
  const auto size = static_cast<DWORD>((file.size() + 1) * sizeof(wchar_t));
  if (RegSetValueExW(key, nullptr, 0, REG_SZ, data, size) != ERROR_SUCCESS ||
      RegSetValueExW(key, owner, 0, REG_SZ, data, size) != ERROR_SUCCESS) return false;
#ifdef AUTHPASS_MSIX
  // Private to the package. The public marker alone cannot authorize an update.
  return RegSetKeyValueW(HKEY_CURRENT_USER, kStore, privateOwner(firefox),
                         REG_SZ, data, size) == ERROR_SUCCESS;
#else
  return true;
#endif
}

int updateHost(HKEY key, const std::wstring& file, int operation, bool firefox) {
  std::wstring previous;
  if (!readPath(key, nullptr, previous)) return 0;
  if (firefox && previous == file && !ownsFirefoxHost(key, file)) return 0;
  if (operation == 1) {
    if (previous.empty()) return 1;
    if (previous != file || RegDeleteValueW(key, L"") != ERROR_SUCCESS) return 0;
    RegDeleteValueW(key, owner);
#ifdef AUTHPASS_MSIX
    RegDeleteKeyValueW(HKEY_CURRENT_USER, kStore, privateOwner(firefox));
#endif
    return 1;
  }
  if (!previous.empty() && previous != file) {
    // Recheck the marker and both files after the user confirms repair.
    if (!stale(key, previous, firefox)) return 0;
    if (operation != 2) return 2;
  } else if (operation == 2) {
    return 0;
  }
  return writeHost(key, file, firefox) ? 1 : 0;
}
constexpr auto kHostKey = LR"(Software\Google\Chrome\NativeMessagingHosts\app.authpass.demo)";
constexpr auto kMozillaKey = LR"(Software\Mozilla\NativeMessagingHosts\app.authpass.demo)";

bool readable(const std::wstring& path) {
  HANDLE file = CreateFileW(path.c_str(), GENERIC_READ,
      FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
      OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return false;
  CloseHandle(file);
  return true;
}

bool hostFilesPresent(const std::wstring& file, bool firefox) {
  return readable(file) && readable(sibling(firefox ? kFirefoxBridge : L"authpass-bridge.exe"));
}
}  // namespace

#ifdef AUTHPASS_MSIX
// Refresh only an existing registration that still matches both records.
// One browser can be removed or replaced independently of the other.
static void refreshHost(HKEY store, bool firefox, const std::wstring& file) {
  std::wstring last;
  if (!readPath(store, privateOwner(firefox), last) || last.empty() || last == file) return;
  HKEY key{};
  if (RegOpenKeyExW(HKEY_CURRENT_USER, firefox ? kMozillaKey : kHostKey, 0,
                    KEY_QUERY_VALUE | KEY_SET_VALUE, &key) != ERROR_SUCCESS) return;
  std::wstring path, marker;
  if (readPath(key, nullptr, path) && path == last &&
      readPath(key, owner, marker) && marker == last) {
    writeHost(key, file, firefox);
  }
  RegCloseKey(key);
}

// Called once at startup. Windows 10 virtualizes even the browser key.
// Never create a registration on launch or take over a different installation.
API int prepareStore() {
  OSVERSIONINFOEXW os{};
  os.dwOSVersionInfoSize = sizeof(os);
  os.dwBuildNumber = 22000;
  if (!VerifyVersionInfoW(&os, VER_BUILDNUMBER,
          VerSetConditionMask(0, VER_BUILDNUMBER, VER_GREATER_EQUAL)) ||
      pairingValue().empty()) return 0;
  const auto file = sibling(L"app.authpass.demo.json");
  const auto mozilla = sibling(kFirefoxFile);
  const bool chromium = hostFilesPresent(file, false);
  const bool firefox = hostFilesPresent(mozilla, true);
  if (!chromium && !firefox) return 0;
  HKEY key{};
  if (RegOpenKeyExW(HKEY_CURRENT_USER, kStore, 0, KEY_QUERY_VALUE, &key) != ERROR_SUCCESS) return 1;
  if (chromium) refreshHost(key, false, file);
  if (firefox) refreshHost(key, true, mozilla);
  RegCloseKey(key);
  return 1;
}
#endif

namespace {
// Read only. 1 is this copy, 2 a stale copy that registerHost can repair,
// 3 no registration. 0 covers errors and an intact second installation.
int statusOfHost(bool firefox) {
  const auto file = sibling(firefox ? kFirefoxFile : L"app.authpass.demo.json");
  if (!hostFilesPresent(file, firefox)) return 0;
  HKEY key{};
  const auto status = RegOpenKeyExW(HKEY_CURRENT_USER, firefox ? kMozillaKey : kHostKey,
                                    0, KEY_QUERY_VALUE, &key);
  if (status == ERROR_FILE_NOT_FOUND) return 3;
  if (status != ERROR_SUCCESS) return 0;
  std::wstring previous;
  int result = 0;
  if (readPath(key, nullptr, previous)) {
    if (previous.empty()) {
      result = 3;
    } else if (previous == file) {
      if (!firefox || ownsFirefoxHost(key, file)) result = 1;
    } else if (stale(key, previous, firefox)) {
      result = 2;
    }
  }
  RegCloseKey(key);
  return result;
}

// 0 registers, 1 removes only this copy, 2 confirms a stale registration.
int changeHost(int operation, bool firefox) {
  if (operation < 0 || operation > 2) return 0;
  const bool remove = operation == 1;
  const auto file = sibling(firefox ? kFirefoxFile : L"app.authpass.demo.json");
  const auto path = firefox ? kMozillaKey : kHostKey;
  if (file.empty() || (!remove && !hostFilesPresent(file, firefox))) return 0;
  HKEY key{};
  DWORD disposition{};
  constexpr REGSAM access = KEY_QUERY_VALUE | KEY_SET_VALUE;
  if (remove) {
    auto status = RegOpenKeyExW(HKEY_CURRENT_USER, path, 0, access, &key);
    if (status == ERROR_FILE_NOT_FOUND) return 1;
    if (status != ERROR_SUCCESS) return 0;
  } else if (RegCreateKeyExW(HKEY_CURRENT_USER, path, 0, nullptr, 0, access,
                             nullptr, &key, &disposition) != ERROR_SUCCESS) {
    return 0;
  }
  const int result = updateHost(key, file, operation, firefox);
  RegCloseKey(key);
  return result;
}

}  // namespace

API int hostStatus() { return statusOfHost(false); }
API int registerHost(int operation) { return changeHost(operation, false); }
#ifdef AUTHPASS_FIREFOX
API int firefoxHostStatus() { return statusOfHost(true); }
API int registerFirefoxHost(int operation) { return changeHost(operation, true); }
#endif

API HANDLE listenPipe(int first) {
  static const auto name = pipeName();
  if (name.empty()) return nullptr;
  HANDLE pipe = CreateNamedPipeW(name.c_str(),
      PIPE_ACCESS_DUPLEX | (first ? FILE_FLAG_FIRST_PIPE_INSTANCE : 0),
      PIPE_TYPE_BYTE | PIPE_NOWAIT | PIPE_REJECT_REMOTE_CLIENTS,
      // AuthPass never waits for the reader, so a whole answer has to fit.
      8, kMax, kMax, 0, nullptr);
  return pipe == INVALID_HANDLE_VALUE ? nullptr : pipe;
}

API int trustedClient(HANDLE pipe) {
  ULONG pid;
  if (!GetNamedPipeClientProcessId(pipe, &pid)) return 0;
#ifdef AUTHPASS_FIREFOX
  if (matches(pid, sibling(kFirefoxBridge))) return 2;
#endif
  return matches(pid, sibling(L"authpass-bridge.exe")) ? 1 : 0;
}

API int acceptPipe(HANDLE pipe) {
  if (ConnectNamedPipe(pipe, nullptr)) return 0;  // Now listening.
  switch (GetLastError()) {
    case ERROR_PIPE_LISTENING: return 0;
    case ERROR_PIPE_CONNECTED: return trustedClient(pipe) ? 1 : -1;
    default: return -1;
  }
}

API int readPipe(HANDLE pipe, unsigned char* buffer) {
  DWORD available, received;
  if (!PeekNamedPipe(pipe, nullptr, 0, nullptr, &available, nullptr) ||
      available > kMax) return -1;
  if (!available) return 0;
  if (!ReadFile(pipe, buffer, available, &received, nullptr) || !received) return -1;
  return static_cast<int>(received);
}

API int replyPipe(HANDLE pipe, unsigned char* buffer, int size) {
  DWORD pending;
  return trustedClient(pipe) &&
      PeekNamedPipe(pipe, nullptr, 0, nullptr, &pending, nullptr) && !pending &&
      writeAll(pipe, buffer, size);
}

API void closePipe(HANDLE pipe) { CloseHandle(pipe); }

#else
namespace {
DWORD parentId(DWORD pid) {
  HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snapshot == INVALID_HANDLE_VALUE) return 0;
  DWORD parent = 0;
  PROCESSENTRY32W entry{};
  entry.dwSize = sizeof(entry);
  if (Process32FirstW(snapshot, &entry)) {
    do {
      if (entry.th32ProcessID == pid) {
        parent = entry.th32ParentProcessID;
        break;
      }
    } while (Process32NextW(snapshot, &entry));
  }
  CloseHandle(snapshot);
  return parent;
}

// Only system-wide stable installs. Never search PATH or accept a browser
// by filename alone. Keep in sync with DesktopBrowser.windowsExecutable.
bool trustedBrowser(DWORD pid) {
#ifdef AUTHPASS_FIREFOX
  return matches(pid, LR"(C:\Program Files\Mozilla Firefox\firefox.exe)", true);
#else
  return matches(pid, kChrome, true) ||
      matches(pid, LR"(C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe)", true) ||
      matches(pid, LR"(C:\Program Files\Microsoft\Edge\Application\msedge.exe)", true) ||
      matches(pid, LR"(C:\Program Files\BraveSoftware\Brave-Browser\Application\brave.exe)", true);
#endif
}

// The browser owns both named pipe servers even when its launch policy uses
// the system command processor. A shell alone is never a trusted caller.
bool browserPipes(HANDLE input, HANDLE output) {
  ULONG browser, writer;
  if (!GetNamedPipeServerProcessId(input, &browser) ||
      !GetNamedPipeServerProcessId(output, &writer) || browser != writer ||
      !trustedBrowser(browser)) return false;
  const DWORD parent = parentId(GetCurrentProcessId());
  if (parent == browser) return true;
  wchar_t directory[MAX_PATH];
  const UINT n = GetSystemDirectoryW(directory, MAX_PATH);
  return n && n < MAX_PATH &&
      matches(parent, std::wstring(directory) + L"\\cmd.exe", true) &&
      parentId(parent) == browser;
}

// The extension asks for this after a click, if nobody answers. AuthPass never
// gets this message.
constexpr char kStart[] = "{\"start\":true}";
constexpr char kStarted[] = "{\"started\":true}";

bool isStart(const BYTE* frame, DWORD size) {
  return size == 4 + sizeof(kStart) - 1 && !memcmp(frame + 4, kStart, sizeof(kStart) - 1);
}

// The process of this copy of AuthPass, also if it isn't ready yet.
DWORD running(const std::wstring& app) {
  HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snapshot == INVALID_HANDLE_VALUE) return 0;
  DWORD found = 0;
  PROCESSENTRY32W entry{};
  entry.dwSize = sizeof(entry);
  if (Process32FirstW(snapshot, &entry)) {
    do {
      if (!_wcsicmp(entry.szExeFile, L"authpass.exe") && matches(entry.th32ProcessID, app)) {
        found = entry.th32ProcessID;
      }
    } while (!found && Process32NextW(snapshot, &entry));
  }
  CloseHandle(snapshot);
  return found;
}

// AuthPass inherits nothing. Chrome waits as long as anybody has the pipe for
// the answer.
bool startApp() {
  const auto app = sibling(L"authpass.exe");
  const auto id = directoryId();
  if (app.empty() || id.empty()) return false;
  // Two clicks must not start two copies. Windows gives it back when this
  // program ends, and by then the first copy is there to be found.
  HANDLE mutex = CreateMutexW(nullptr, FALSE, (L"Local\\AuthPass-start-" + id).c_str());
  if (!mutex) return false;
  const DWORD turn = WaitForSingleObject(mutex, 5000);
  if (turn != WAIT_OBJECT_0 && turn != WAIT_ABANDONED) return false;
  DWORD pid = running(app);
  if (!pid) {
    std::wstring command = L"\"" + app + L"\"";
    STARTUPINFOW startup{};
    startup.cb = sizeof(startup);
    PROCESS_INFORMATION process{};
    if (!CreateProcessW(app.c_str(), command.data(), nullptr, nullptr, FALSE, 0, nullptr,
                        sibling(L"").c_str(), &startup, &process)) return false;
    pid = process.dwProcessId;
    CloseHandle(process.hThread);
    CloseHandle(process.hProcess);
  }
  AllowSetForegroundWindow(pid);
  return true;
}

bool empty(HANDLE input) {
  DWORD available;
  return PeekNamedPipe(input, nullptr, 0, nullptr, &available, nullptr) && !available;
}

// One little-endian Chrome frame. While waiting for the app, extra input
// or a closed Chrome port must withdraw the outstanding request.
DWORD readFrame(HANDLE from, BYTE* bytes, DWORD timeout, HANDLE watch = nullptr) {
  ULONGLONG deadline = GetTickCount64() + timeout;
  DWORD used = 0;
  while (GetTickCount64() < deadline) {
    DWORD available;
    if ((watch && !empty(watch)) ||
        !PeekNamedPipe(from, nullptr, 0, nullptr, &available, nullptr)) return 0;
    if (available > kMax - used) {
      // On Windows a close with an outstanding Chrome write can surface
      // as a transport failure instead of EOF. Discard a single, bounded
      // buffered write before exiting. Never wait for more or forward it.
      BYTE discard[4 * kMax];
      DWORD ignored;
      if (!watch && available <= sizeof(discard)) {
        ReadFile(from, discard, available, &ignored, nullptr);
      }
      return 0;
    }
    if (!available) {
      Sleep(5);
      continue;
    }
    DWORD count;
    if (!ReadFile(from, bytes + used, available, &count, nullptr) || !count) return 0;
    used += count;
    if (used < 4) continue;
    DWORD length;
    memcpy(&length, bytes, 4);
    if (!length || length > kMax - 4 || used > length + 4) return 0;
    if (used == length + 4) return used;
  }
  return 0;
}
}  // namespace

int wmain(int argc, wchar_t** argv) {
#ifdef AUTHPASS_FIREFOX
  const auto manifest = sibling(kFirefoxFile);
  if (argc != 3 || manifest.empty() || manifest != argv[1] ||
      wcscmp(argv[2], L"autofill@authpass.app")) return 64;
#else
  if ((argc != 2 && argc != 3) || wcscmp(argv[1], kOrigin)) return 64;
  if (argc == 3) {
    std::wstring arg(argv[2]);
    const std::wstring prefix = L"--parent-window=";
    if (arg.rfind(prefix, 0) != 0 || arg.size() == prefix.size() ||
        arg.find_first_not_of(L"0123456789", prefix.size()) != std::wstring::npos) return 64;
  }
#endif
  HANDLE input = GetStdHandle(STD_INPUT_HANDLE);
  HANDLE output = GetStdHandle(STD_OUTPUT_HANDLE);
  if (!browserPipes(input, output)) return 77;
  BYTE frame[kMax];
  DWORD request = readFrame(input, frame, 3000);
  if (!request) return 1;
  if (isStart(frame, request)) {
    if (!empty(input) || !browserPipes(input, output) || !startApp()) return 1;
    constexpr DWORD length = sizeof(kStarted) - 1;
    memcpy(frame, &length, 4);
    memcpy(frame + 4, kStarted, length);
    return writeAll(output, frame, 4 + length) ? 0 : 1;
  }
  const auto name = pipeName();
  if (name.empty()) return 1;
  HANDLE pipe = CreateFileW(name.c_str(), GENERIC_READ | GENERIC_WRITE, 0, nullptr,
      OPEN_EXISTING, SECURITY_SQOS_PRESENT | SECURITY_IDENTIFICATION, nullptr);
  if (pipe == INVALID_HANDLE_VALUE) return 1;
  ULONG server;
  if (!GetNamedPipeServerProcessId(pipe, &server) ||
      !matches(server, sibling(L"authpass.exe")) || !browserPipes(input, output) ||
      !empty(input)) return 1;
  // Chrome is in front when someone asks for a login, so only a process it
  // started may let AuthPass come forward. The server was verified above.
  AllowSetForegroundWindow(server);
  if (!writeAll(pipe, frame, request)) return 1;
  // AuthPass has its own limits. Saving a passkey can take minutes, and its
  // website has to get the answer.
  DWORD reply = readFrame(pipe, frame, 905000, input);
  return reply && empty(input) && browserPipes(input, output) &&
      writeAll(output, frame, reply) ? 0 : 1;
}
#endif
