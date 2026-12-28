// Finds out whether Windows accepts AuthPass as a passkey provider, and which
// kind of package that needs. It answers no passkey request: whoever asks gets
// a refusal. See README.md.
//
//   passkey_probe.exe check <log>    registers, looks at the result, removes it
//   passkey_probe.exe start <log>    starts it from outside, as Windows would
//   passkey_probe.exe -Serve         how Windows starts it for a request

#include <windows.h>
#include <appmodel.h>
#include <objbase.h>

#include <cstdio>
#include <cstring>
#include <string>
#include <thread>
#include <vector>

#include "webauthn.h"
#include "webauthnplugin.h"
#include "pluginauthenticator.h"

namespace {

// The same id is in AppxManifest.xml. Only for this probe, not for AuthPass.
constexpr CLSID kProvider = {
    0x5b0f1d1c, 0x2a7e, 0x4c58, {0x9a, 0x41, 0x6d, 0x0e, 0x8f, 0x27, 0xb3, 0x94}};

FILE* output = stdout;

void Line(const char* name, const std::string& value) {
  fprintf(output, "%s=%s\n", name, value.c_str());
  fflush(output);
}

std::string Hex(HRESULT result) {
  char text[16];
  snprintf(text, sizeof(text), "0x%08lX", static_cast<unsigned long>(result));
  return text;
}

template <typename Function>
Function Find(HMODULE library, const char* name) {
  const auto found = reinterpret_cast<Function>(GetProcAddress(library, name));
  if (!found) {
    Line("missing", name);
  }
  return found;
}
#define FIND(name) const auto name##_ = Find<decltype(&name)>(library, #name)

class Provider final : public IPluginAuthenticator {
 public:
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void** result) override {
    if (!result) {
      return E_POINTER;
    }
    if (id == __uuidof(IUnknown) || id == __uuidof(IPluginAuthenticator)) {
      *result = static_cast<IPluginAuthenticator*>(this);
      AddRef();
      return S_OK;
    }
    *result = nullptr;
    return E_NOINTERFACE;
  }
  // There is one for the whole process, which ends by itself.
  ULONG STDMETHODCALLTYPE AddRef() override { return 2; }
  ULONG STDMETHODCALLTYPE Release() override { return 1; }

  HRESULT STDMETHODCALLTYPE MakeCredential(
      PCWEBAUTHN_PLUGIN_OPERATION_REQUEST,
      PWEBAUTHN_PLUGIN_OPERATION_RESPONSE response) override {
    return Refuse(response);
  }
  HRESULT STDMETHODCALLTYPE GetAssertion(
      PCWEBAUTHN_PLUGIN_OPERATION_REQUEST,
      PWEBAUTHN_PLUGIN_OPERATION_RESPONSE response) override {
    return Refuse(response);
  }
  HRESULT STDMETHODCALLTYPE CancelOperation(
      PCWEBAUTHN_PLUGIN_CANCEL_OPERATION_REQUEST) override {
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE GetLockStatus(PLUGIN_LOCK_STATUS* status) override {
    if (!status) {
      return E_POINTER;
    }
    *status = PluginLocked;
    return S_OK;
  }

 private:
  static HRESULT Refuse(PWEBAUTHN_PLUGIN_OPERATION_RESPONSE response) {
    if (response) {
      *response = {};
    }
    return NTE_USER_CANCELLED;
  }
};

class Factory final : public IClassFactory {
 public:
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void** result) override {
    if (!result) {
      return E_POINTER;
    }
    if (id == __uuidof(IUnknown) || id == __uuidof(IClassFactory)) {
      *result = static_cast<IClassFactory*>(this);
      AddRef();
      return S_OK;
    }
    *result = nullptr;
    return E_NOINTERFACE;
  }
  ULONG STDMETHODCALLTYPE AddRef() override { return 2; }
  ULONG STDMETHODCALLTYPE Release() override { return 1; }
  HRESULT STDMETHODCALLTYPE CreateInstance(IUnknown* outer, REFIID id,
                                           void** result) override {
    if (outer) {
      return CLASS_E_NOAGGREGATION;
    }
    static Provider provider;
    return provider.QueryInterface(id, result);
  }
  HRESULT STDMETHODCALLTYPE LockServer(BOOL) override { return S_OK; }
};

int Serve() {
  static Factory factory;
  DWORD registration = 0;
  const HRESULT result =
      CoRegisterClassObject(kProvider, &factory, CLSCTX_LOCAL_SERVER,
                            REGCLS_MULTIPLEUSE, &registration);
  if (FAILED(result)) {
    return 1;
  }
  Sleep(60 * 1000);
  CoRevokeClassObject(registration);
  return 0;
}

void AppendText(std::vector<BYTE>& bytes, const char* text) {
  const size_t length = strlen(text);
  bytes.push_back(static_cast<BYTE>(0x60 + length));  // Shorter than 24 bytes.
  bytes.insert(bytes.end(), text, text + length);
}

// authenticatorGetInfo of CTAP 2.1, in CBOR.
std::vector<BYTE> AuthenticatorInfo() {
  std::vector<BYTE> info = {0xA5, 0x01, 0x82};
  AppendText(info, "FIDO_2_0");
  AppendText(info, "FIDO_2_1");
  info.insert(info.end(), {0x03, 0x50});
  info.insert(info.end(), 16, 0);  // AuthPass doesn't tell sites its AAGUID.
  info.insert(info.end(), {0x04, 0xA3});
  for (const char* option : {"rk", "up", "uv"}) {
    AppendText(info, option);
    info.push_back(0xF5);
  }
  info.insert(info.end(), {0x09, 0x81});
  AppendText(info, "internal");
  info.insert(info.end(), {0x0A, 0x81, 0xA2});
  AppendText(info, "alg");
  info.push_back(0x26);  // ES256
  AppendText(info, "type");
  AppendText(info, "public-key");
  return info;
}

void CheckStart() {
  IPluginAuthenticator* provider = nullptr;
  HRESULT result =
      CoCreateInstance(kProvider, nullptr, CLSCTX_LOCAL_SERVER,
                       __uuidof(IPluginAuthenticator),
                       reinterpret_cast<void**>(&provider));
  Line("com_start", Hex(result));
  if (FAILED(result)) {
    return;
  }
  PLUGIN_LOCK_STATUS status = PluginUnlocked;
  result = provider->GetLockStatus(&status);
  Line("com_call", Hex(result));
  Line("com_answer", status == PluginLocked ? "locked" : "unexpected");
  provider->Release();
}

int Check() {
  wchar_t package[PACKAGE_FULL_NAME_MAX_LENGTH + 1] = {};
  UINT32 length = ARRAYSIZE(package);
  const LONG identity = GetCurrentPackageFullName(&length, package);
  Line("package_identity", identity == ERROR_SUCCESS ? "yes" : "no");

  const HMODULE library =
      LoadLibraryExW(L"webauthn.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
  if (!library) {
    Line("webauthn", "not found");
    return 1;
  }
  FIND(WebAuthNGetApiVersionNumber);
  if (WebAuthNGetApiVersionNumber_) {
    Line("api_version", std::to_string(WebAuthNGetApiVersionNumber_()));
  }
  FIND(WebAuthNIsUserVerifyingPlatformAuthenticatorAvailable);
  if (WebAuthNIsUserVerifyingPlatformAuthenticatorAvailable_) {
    BOOL available = FALSE;
    const HRESULT result =
        WebAuthNIsUserVerifyingPlatformAuthenticatorAvailable_(&available);
    Line("hello", FAILED(result) ? Hex(result) : available ? "yes" : "no");
  }

  FIND(WebAuthNPluginAddAuthenticator);
  FIND(WebAuthNPluginFreeAddAuthenticatorResponse);
  FIND(WebAuthNPluginGetAuthenticatorState);
  FIND(WebAuthNPluginRemoveAuthenticator);
  FIND(WebAuthNPluginAuthenticatorAddCredentials);
  FIND(WebAuthNPluginAuthenticatorRemoveAllCredentials);
  Line("user_verification",
       GetProcAddress(library, "WebAuthNPluginPerformUserVerification") ? "yes"
                                                                        : "no");
  if (!WebAuthNPluginAddAuthenticator_ || !WebAuthNPluginRemoveAuthenticator_ ||
      !WebAuthNPluginFreeAddAuthenticatorResponse_) {
    Line("provider_api", "no");
    return 1;
  }
  Line("provider_api", "yes");

  const std::vector<BYTE> info = AuthenticatorInfo();
  const WEBAUTHN_PLUGIN_ADD_AUTHENTICATOR_OPTIONS options = {
      L"AuthPass Probe", kProvider, L"authpass.app", nullptr, nullptr,
      static_cast<DWORD>(info.size()), info.data(), 0, nullptr};
  PWEBAUTHN_PLUGIN_ADD_AUTHENTICATOR_RESPONSE response = nullptr;
  HRESULT result = WebAuthNPluginAddAuthenticator_(&options, &response);
  Line("add", Hex(result));
  if (FAILED(result)) {
    return 1;
  }
  Line("signing_key_bytes",
       std::to_string(response ? response->cbOpSignPubKey : 0));
  WebAuthNPluginFreeAddAuthenticatorResponse_(response);

  if (WebAuthNPluginGetAuthenticatorState_) {
    AUTHENTICATOR_STATE state = AuthenticatorState_Disabled;
    result = WebAuthNPluginGetAuthenticatorState_(kProvider, &state);
    Line("state", FAILED(result)                        ? Hex(result)
                  : state == AuthenticatorState_Enabled ? "enabled"
                                                        : "disabled");
  }
  if (WebAuthNPluginAuthenticatorAddCredentials_) {
    const BYTE id[16] = {1};
    const WEBAUTHN_PLUGIN_CREDENTIAL_DETAILS credential = {
        sizeof(id), id,     L"example.com", L"Example",
        sizeof(id), id,     L"somebody",    L"Somebody"};
    Line("add_credential", Hex(WebAuthNPluginAuthenticatorAddCredentials_(
                               kProvider, 1, &credential)));
  }
  if (WebAuthNPluginAuthenticatorRemoveAllCredentials_) {
    Line("remove_credentials",
         Hex(WebAuthNPluginAuthenticatorRemoveAllCredentials_(kProvider)));
  }
  result = WebAuthNPluginRemoveAuthenticator_(kProvider);
  Line("remove", Hex(result));
  return FAILED(result) ? 1 : 0;
}

}  // namespace

int wmain(int count, wchar_t** arguments) {
  const std::wstring mode = count > 1 ? arguments[1] : L"";
  // From the manifest. COM adds "-Embedding" after it.
  const bool serve = mode == L"-Serve";
  const bool start = mode == L"start";
  if (!serve && ((mode != L"check" && !start) || count != 3)) {
    fprintf(stderr, "Usage: passkey_probe check|start <log>\n");
    return 2;
  }
  if (!serve && _wfopen_s(&output, arguments[2], L"w") != 0) {
    return 2;
  }
  const HRESULT started = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  if (FAILED(started)) {
    return 2;
  }
  const int result = serve ? Serve() : start ? 0 : Check();
  if (start) {
    // COM waits up to two minutes for a program which doesn't start.
    std::thread attempt([] {
      if (SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED))) {
        CheckStart();
        CoUninitialize();
      }
    });
    if (WaitForSingleObject(attempt.native_handle(), 20 * 1000) != WAIT_OBJECT_0) {
      Line("com_start", "no answer in 20 seconds");
      Line("done", std::to_string(result));
      ExitProcess(result);
    }
    attempt.join();
  }
  if (!serve) {
    Line("done", std::to_string(result));
    fclose(output);
  }
  CoUninitialize();
  return result;
}
