// Two targets for the synthetic Windows demo. Only Chrome launches the EXE.
// The DLL runs inside the Flutter demo and never opens a browser or database.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <tlhelp32.h>
#include <string>
#include <cstring>
#include "identity.h"

namespace {
constexpr DWORD kMax = 1024 + 4;

std::wstring sibling(const wchar_t* name) {
  wchar_t path[MAX_PATH];
  DWORD n = GetModuleFileNameW(nullptr, path, MAX_PATH);
  if (!n || n >= MAX_PATH) return {};
  std::wstring file(path);
  return file.substr(0, file.rfind(L'\\') + 1) + name;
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
// Keep one pending listener. Nonblocking calls let the Flutter isolate
// observe disconnects during approval without blocking the window thread.
#define API extern "C" __declspec(dllexport)
API HANDLE listenPipe(int first) {
  HANDLE pipe = CreateNamedPipeW(kPipe,
      PIPE_ACCESS_DUPLEX | (first ? FILE_FLAG_FIRST_PIPE_INSTANCE : 0),
      PIPE_TYPE_BYTE | PIPE_NOWAIT | PIPE_REJECT_REMOTE_CLIENTS,
      8, 4096, 4096, 0, nullptr);
  return pipe == INVALID_HANDLE_VALUE ? nullptr : pipe;
}

API int trustedClient(HANDLE pipe) {
  ULONG pid;
  return GetNamedPipeClientProcessId(pipe, &pid) &&
      matches(pid, sibling(L"authpass-bridge.exe"));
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
DWORD parentId() {
  HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snapshot == INVALID_HANDLE_VALUE) return 0;
  DWORD parent = 0;
  PROCESSENTRY32W entry{};
  entry.dwSize = sizeof(entry);
  if (Process32FirstW(snapshot, &entry)) {
    do {
      if (entry.th32ProcessID == GetCurrentProcessId()) {
        parent = entry.th32ParentProcessID;
        break;
      }
    } while (Process32NextW(snapshot, &entry));
  }
  CloseHandle(snapshot);
  return parent;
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
      BYTE discard[4096];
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
  if ((argc != 2 && argc != 3) || wcscmp(argv[1], kOrigin)) return 64;
  if (argc == 3) {
    std::wstring arg(argv[2]);
    const std::wstring prefix = L"--parent-window=";
    if (arg.rfind(prefix, 0) != 0 || arg.size() == prefix.size() ||
        arg.find_first_not_of(L"0123456789", prefix.size()) != std::wstring::npos) return 64;
  }
  // The VM installs Google-signed Chrome Stable machine-wide. Never
  // accept a shell, a user-supplied executable path or an executable basename.
  const DWORD parent = parentId();
  if (!matches(parent, kChrome, true)) return 77;
  HANDLE input = GetStdHandle(STD_INPUT_HANDLE);
  HANDLE output = GetStdHandle(STD_OUTPUT_HANDLE);
  if (GetFileType(input) != FILE_TYPE_PIPE || GetFileType(output) != FILE_TYPE_PIPE) return 1;
  BYTE frame[kMax];
  DWORD request = readFrame(input, frame, 3000);
  if (!request) return 1;
  HANDLE pipe = CreateFileW(kPipe, GENERIC_READ | GENERIC_WRITE, 0, nullptr,
      OPEN_EXISTING, SECURITY_SQOS_PRESENT | SECURITY_IDENTIFICATION, nullptr);
  if (pipe == INVALID_HANDLE_VALUE) return 1;
  ULONG server;
  if (!GetNamedPipeServerProcessId(pipe, &server) ||
      !matches(server, sibling(L"authpass.exe")) || !matches(parent, kChrome, true) ||
      !empty(input) || !writeAll(pipe, frame, request)) return 1;
  DWORD reply = readFrame(pipe, frame, 95000, input);
  return reply && empty(input) && writeAll(output, frame, reply) ? 0 : 1;
}
#endif
