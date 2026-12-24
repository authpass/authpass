#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <wincrypt.h>
#include <dpapi.h>
#include <wtsapi32.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Security.Credentials.UI.h>
#include <UserConsentVerifierInterop.h>
#include <atomic>
#include <mutex>
#include <string>
#include "identity.h"

std::wstring pairingValue();

#define API extern "C" __declspec(dllexport)
namespace {
using namespace winrt::Windows::Security::Credentials::UI;
using Verification = winrt::Windows::Foundation::IAsyncOperation<UserConsentVerificationResult>;
constexpr DWORD kLimit = 4096;
const std::wstring& valueName() {
  static const auto name = pairingValue();
  return name;
}
std::mutex verificationMutex;
Verification pending{nullptr};
std::atomic<int> epoch{0};
std::atomic<int> cancelled{0};
HWND owner{};
HWND previous{};
HWND monitorWindow{};

BOOL CALLBACK findWindow(HWND window, LPARAM) {
  DWORD pid;
  wchar_t name[128];
  GetWindowThreadProcessId(window, &pid);
  if (pid != GetCurrentProcessId() || !GetClassNameW(window, name, 128) ||
      wcscmp(name, L"FLUTTER_RUNNER_WIN32_WINDOW")) return TRUE;
  owner = window;
  return FALSE;
}

LRESULT CALLBACK events(HWND window, UINT msg, WPARAM w, LPARAM l) {
  if ((msg == WM_WTSSESSION_CHANGE &&
       (w == WTS_SESSION_LOCK || w == WTS_CONSOLE_DISCONNECT ||
        w == WTS_REMOTE_DISCONNECT || w == WTS_SESSION_LOGOFF)) ||
      (msg == WM_POWERBROADCAST &&
       (w == PBT_APMSUSPEND || w == PBT_APMRESUMEAUTOMATIC))) {
    ++epoch;
  }
  return DefWindowProcW(window, msg, w, l);
}

// Flutter's raster and UI thread assignments can vary. Own the message
// loop rather than subclassing a window from another thread.
DWORD WINAPI monitor(void*) {
  WNDCLASSW cls{};
  cls.lpfnWndProc = events;
  cls.hInstance = GetModuleHandleW(nullptr);
  cls.lpszClassName = L"AuthPassChromeSession";
  if (!RegisterClassW(&cls)) return 1;
  HWND window = CreateWindowW(cls.lpszClassName, L"", WS_POPUP, 0, 0, 0, 0,
                              nullptr, nullptr, cls.hInstance, nullptr);
  if (!window || !WTSRegisterSessionNotification(window, NOTIFY_FOR_THIS_SESSION)) return 1;
  monitorWindow = window;
  ++epoch;
  MSG msg;
  while (GetMessageW(&msg, nullptr, 0, 0) > 0) DispatchMessageW(&msg);
  ExitProcess(1);
}

LSTATUS store(const BYTE* data, DWORD size) {
  if (valueName().empty()) return ERROR_INVALID_NAME;
  return RegSetKeyValueW(HKEY_CURRENT_USER, kStore, valueName().c_str(), REG_BINARY, data, size);
}

DATA_BLOB entropy() {
  static const auto binding = std::wstring(kOrigin) + valueName();
  return {static_cast<DWORD>(binding.size() * sizeof(wchar_t)),
          reinterpret_cast<BYTE*>(const_cast<wchar_t*>(binding.data()))};
}
}  // namespace

API int startMonitor() {
  EnumWindows(findWindow, 0);
  if (!owner) return 0;
  HANDLE thread = CreateThread(nullptr, 0, monitor, nullptr, 0, nullptr);
  if (!thread) return 0;
  CloseHandle(thread);
  return 1;
}

API int sessionEpoch() { return epoch.load(); }
// Exercise the notification handler without changing the VM session.
API void notifyLock() {
  SendMessageW(monitorWindow, WM_WTSSESSION_CHANGE, WTS_SESSION_LOCK, 0);
}
API ULONGLONG elapsed() { return GetTickCount64(); }

// Remembers the window that a request came from.
API void noteFront() {
  const HWND front = GetForegroundWindow();
  // A request can ask twice, first to unlock and then to choose.
  if (front && front != owner) previous = front;
}

// Works only because the helper Chrome started hands over its right to
// change the front window. Otherwise Windows just flashes the taskbar.
API void activate() {
  noteFront();
  if (IsIconic(owner)) ShowWindowAsync(owner, SW_RESTORE);
  if (!SetForegroundWindow(owner)) {
    FLASHWINFO info{sizeof(FLASHWINFO), owner, FLASHW_TRAY, 3, 0};
    FlashWindowEx(&info);
  }
}

// Returns to the window that was in front before the request, unless the
// person has already switched to another one.
API void dismiss() {
  const HWND front = GetForegroundWindow();
  if (previous && IsWindow(previous) && (!front || front == owner)) {
    SetForegroundWindow(previous);
  }
  previous = nullptr;
}

// Synchronous calls on a worker isolate only. No UI thread waits on WinRT.
// 0 is an explicit absent device / no enrollment. Errors are not absence.
API int hello(int token, const wchar_t* reason) noexcept {
  try {
    winrt::init_apartment(winrt::apartment_type::multi_threaded);
    struct Apartment { ~Apartment() { winrt::uninit_apartment(); } } apartment;
    const auto state = UserConsentVerifier::CheckAvailabilityAsync().get();
    if (!reason) {
      if (state == UserConsentVerifierAvailability::DeviceNotPresent ||
          state == UserConsentVerifierAvailability::NotConfiguredForUser) return 0;
      return state == UserConsentVerifierAvailability::Available ? 1 : -1;
    }
    if (state != UserConsentVerifierAvailability::Available) return -1;
    auto factory = winrt::get_activation_factory<UserConsentVerifier, IUserConsentVerifierInterop>();
    winrt::hstring message(reason);
    Verification operation{nullptr};
    {
      std::scoped_lock lock(verificationMutex);
      if (pending || cancelled >= token) return -1;
      winrt::check_hresult(factory->RequestVerificationForWindowAsync(
          owner, reinterpret_cast<HSTRING>(winrt::get_abi(message)),
          winrt::guid_of<Verification>(), winrt::put_abi(operation)));
      pending = operation;
    }
    bool verified = false;
    try {
      verified = operation.get() == UserConsentVerificationResult::Verified;
    } catch (...) {}
    std::scoped_lock lock(verificationMutex);
    pending = nullptr;
    return verified && cancelled < token ? 1 : -1;
  } catch (...) { return -1; }
}

API void cancelHello(int token) noexcept {
  std::scoped_lock lock(verificationMutex);
  cancelled = token;
  try {
    if (pending) pending.Cancel();
  } catch (...) {}
}

// One current-user DPAPI record per installation. Never fall back to the
// unscoped preview grant, even when upgrading in place.
// Registry value replacement avoids partial files and plaintext staging.
API int remember(BYTE* data, DWORD size) {
  if (!size || size > kLimit) return 0;
  DATA_BLOB input{size, data}, output{}, salt = entropy();
  if (!CryptProtectData(&input, nullptr, &salt, nullptr, nullptr,
                        CRYPTPROTECT_UI_FORBIDDEN, &output)) return 0;
  const auto status = store(output.pbData, output.cbData);
  LocalFree(output.pbData);
  return status == ERROR_SUCCESS;
}

API int restore(BYTE* buffer) {
  if (valueName().empty()) return -1;
  BYTE encrypted[8192];
  DWORD size = sizeof(encrypted);
  auto status = RegGetValueW(HKEY_CURRENT_USER, kStore, valueName().c_str(), RRF_RT_REG_BINARY,
                             nullptr, encrypted, &size);
  if (status == ERROR_FILE_NOT_FOUND || status == ERROR_PATH_NOT_FOUND) return 0;
  if (status != ERROR_SUCCESS || !size) return -1;
  DATA_BLOB input{size, encrypted}, output{}, salt = entropy();
  if (!CryptUnprotectData(&input, nullptr, &salt, nullptr, nullptr,
                          CRYPTPROTECT_UI_FORBIDDEN, &output)) return -1;
  const int count = output.cbData && output.cbData <= kLimit ?
      static_cast<int>(output.cbData) : -1;
  if (count > 0) memcpy(buffer, output.pbData, output.cbData);
  SecureZeroMemory(output.pbData, output.cbData);
  LocalFree(output.pbData);
  return count;
}

API int forget(int failDelete) {
  // Overwrite the grant first. An interrupted or failed deletion must
  // restore as an error requiring explicit reset, never as the old grant.
  const BYTE revoked = 0;
  if (store(&revoked, 1) != ERROR_SUCCESS || failDelete) return 0;
  return RegDeleteKeyValueW(HKEY_CURRENT_USER, kStore, valueName().c_str()) == ERROR_SUCCESS;
}
