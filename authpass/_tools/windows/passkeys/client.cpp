// Calls the installed AuthPass from outside, as Windows does, but also as any
// other program could. See check.ps1.
#include <windows.h>

#include <objbase.h>

#include <cstdio>

#include "passkey_provider.h"

int main() {
  if (FAILED(CoInitializeEx(nullptr, COINIT_MULTITHREADED))) {
    return 1;
  }
  IPluginAuthenticator* provider = nullptr;
  HRESULT result = CoCreateInstance(
      passkeys::kProvider, nullptr, CLSCTX_LOCAL_SERVER,
      __uuidof(IPluginAuthenticator), reinterpret_cast<void**>(&provider));
  printf("start=0x%08lX\n", result);
  if (FAILED(result)) {
    return 1;
  }
  PLUGIN_LOCK_STATUS status = PluginUnlocked;
  result = provider->GetLockStatus(&status);
  printf("status=0x%08lX %s\n", result,
         status == PluginLocked ? "locked" : "unlocked");
  const bool locked = SUCCEEDED(result) && status == PluginLocked;

  // Without the signature of Windows.
  BYTE signature[96] = {1};
  BYTE encoded[] = {0xA0};
  WEBAUTHN_PLUGIN_OPERATION_REQUEST request = {};
  request.requestType = WEBAUTHN_PLUGIN_REQUEST_TYPE_CTAP2_CBOR;
  request.cbRequestSignature = sizeof(signature);
  request.pbRequestSignature = signature;
  request.cbEncodedRequest = sizeof(encoded);
  request.pbEncodedRequest = encoded;
  WEBAUTHN_PLUGIN_OPERATION_RESPONSE response = {};
  const HRESULT sign_in = provider->GetAssertion(&request, &response);
  const HRESULT create = provider->MakeCredential(&request, &response);
  printf("unsigned=0x%08lX 0x%08lX\n", sign_in, create);
  provider->Release();
  CoUninitialize();
  return locked && sign_in == NTE_BAD_SIGNATURE && create == NTE_BAD_SIGNATURE
             ? 0
             : 1;
}
