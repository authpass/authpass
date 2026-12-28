// Tests windows/runner/passkey_provider.cpp with the real encoding of Windows,
// but with made-up keys and without Windows Hello. See check.ps1.
#include "passkey_provider.h"

#include <bcrypt.h>
#include <combaseapi.h>
#include <ncrypt.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <future>
#include <thread>

using namespace passkeys;

namespace {

int failures = 0;
#define EXPECT(condition)                                     \
  do {                                                        \
    if (!(condition)) {                                       \
      failures++;                                             \
      printf("  line %d: expected %s\n", __LINE__, #condition); \
    }                                                         \
  } while (false)

// A P-384 key, as Windows 11 uses for its requests.
class Key {
 public:
  Key() {
    BCryptGenerateKeyPair(BCRYPT_ECDSA_P384_ALG_HANDLE, &key_, 384, 0);
    BCryptFinalizeKeyPair(key_, 0);
    ULONG size = 0;
    BCryptExportKey(key_, nullptr, BCRYPT_ECCPUBLIC_BLOB, nullptr, 0, &size, 0);
    blob.resize(size);
    BCryptExportKey(key_, nullptr, BCRYPT_ECCPUBLIC_BLOB, blob.data(), size,
                    &size, 0);
  }

  Bytes Sign(const Bytes& data) const {
    uint8_t hash[32];
    BCryptHash(BCRYPT_SHA256_ALG_HANDLE, nullptr, 0,
               const_cast<PUCHAR>(data.data()),
               static_cast<ULONG>(data.size()), hash, sizeof(hash));
    Bytes signature(96);
    ULONG size = 0;
    BCryptSignHash(key_, nullptr, hash, sizeof(hash), signature.data(),
                   static_cast<ULONG>(signature.size()), &size, 0);
    signature.resize(size);
    return signature;
  }

  Bytes blob;

 private:
  BCRYPT_KEY_HANDLE key_ = nullptr;
};

const Key* windows_key;
const Key* user_key;
// What Windows Hello does.
HRESULT hello = S_OK;
Bytes hello_signature;
std::atomic<int> hello_questions{0};
// Nobody answers while this is set.
HANDLE hello_blocks = nullptr;

HRESULT Give(const Bytes& data, DWORD* size, PBYTE* result) {
  *size = static_cast<DWORD>(data.size());
  *result = static_cast<PBYTE>(CoTaskMemAlloc(data.size() + 1));
  memcpy(*result, data.data(), data.size());
  return S_OK;
}
HRESULT WINAPI RequestKey(REFCLSID, DWORD* size, PBYTE* key) {
  return Give(windows_key->blob, size, key);
}
HRESULT WINAPI UserKey(REFCLSID, DWORD* size, PBYTE* key) {
  return Give(user_key->blob, size, key);
}
void WINAPI Free(PBYTE data) { CoTaskMemFree(data); }
HRESULT WINAPI AskUser(PCWEBAUTHN_PLUGIN_USER_VERIFICATION_REQUEST,
                       DWORD* size, PBYTE* signature) {
  hello_questions++;
  if (hello_blocks) {
    WaitForSingleObject(hello_blocks, 5000);
  }
  *size = 0;
  *signature = nullptr;
  return FAILED(hello) ? hello : Give(hello_signature, size, signature);
}

template <typename T>
bool Load(HMODULE library, T& function, const char* name) {
  function = reinterpret_cast<T>(
      reinterpret_cast<void*>(GetProcAddress(library, name)));
  if (function == nullptr) {
    printf("%s is missing\n", name);
  }
  return function != nullptr;
}

void Add(Bytes& bytes, const Bytes& more) {
  bytes.insert(bytes.end(), more.begin(), more.end());
}
void AddText(Bytes& bytes, const std::string& text) {
  bytes.push_back(static_cast<uint8_t>(0x60 + text.size()));
  bytes.insert(bytes.end(), text.begin(), text.end());
}
void AddBytes(Bytes& bytes, const Bytes& data) {
  bytes.push_back(0x58);
  bytes.push_back(static_cast<uint8_t>(data.size()));
  Add(bytes, data);
}
void AddCredential(Bytes& bytes, const Bytes& id) {
  Add(bytes, {0x81, 0xA2});
  AddText(bytes, "id");
  AddBytes(bytes, id);
  AddText(bytes, "type");
  AddText(bytes, "public-key");
}

const Bytes kHash(32, 7);
const Bytes kCredential(16, 9);

// authenticatorGetAssertion and authenticatorMakeCredential in CBOR.
Bytes SignInRequest(bool silent = false) {
  Bytes request = {static_cast<uint8_t>(silent ? 0xA4 : 0xA3), 0x01};
  AddText(request, "example.com");
  request.push_back(0x02);
  AddBytes(request, kHash);
  request.push_back(0x03);
  AddCredential(request, kCredential);
  if (silent) {
    Add(request, {0x05, 0xA1});
    AddText(request, "up");
    request.push_back(0xF4);
  }
  return request;
}
Bytes CreateRequest() {
  Bytes request = {0xA5, 0x01};
  AddBytes(request, kHash);
  Add(request, {0x02, 0xA2});
  AddText(request, "id");
  AddText(request, "example.com");
  AddText(request, "name");
  AddText(request, "Example");
  Add(request, {0x03, 0xA3});
  AddText(request, "id");
  AddBytes(request, {1, 2, 3});
  AddText(request, "name");
  AddText(request, "anna");
  AddText(request, "displayName");
  AddText(request, "Anna");
  Add(request, {0x04, 0x81, 0xA2});
  AddText(request, "alg");
  request.push_back(0x26);
  AddText(request, "type");
  AddText(request, "public-key");
  request.push_back(0x05);
  AddCredential(request, kCredential);
  return request;
}

struct Outcome {
  HRESULT result;
  Bytes response;
};

constexpr GUID kTransaction = {0x1, 0x2, 0x3, {4}};

Outcome Call(Provider& provider, Bytes encoded, Bytes signature, bool is_new) {
  WEBAUTHN_PLUGIN_OPERATION_REQUEST request = {};
  request.transactionId = kTransaction;
  request.requestType = WEBAUTHN_PLUGIN_REQUEST_TYPE_CTAP2_CBOR;
  request.cbRequestSignature = static_cast<DWORD>(signature.size());
  request.pbRequestSignature = signature.data();
  request.cbEncodedRequest = static_cast<DWORD>(encoded.size());
  request.pbEncodedRequest = encoded.data();
  WEBAUTHN_PLUGIN_OPERATION_RESPONSE response = {};
  const HRESULT result = is_new ? provider.Create(&request, &response)
                                : provider.SignIn(&request, &response);
  Outcome outcome = {result, {}};
  if (response.pbEncodedResponse != nullptr) {
    outcome.response.assign(
        response.pbEncodedResponse,
        response.pbEncodedResponse + response.cbEncodedResponse);
  }
  return outcome;
}

std::future<Outcome> Ask(Provider& provider, const Bytes& encoded,
                         bool is_new = false) {
  hello = S_OK;
  hello_signature = user_key->Sign(encoded);
  return std::async(std::launch::async, [&provider, encoded, is_new] {
    return Call(provider, encoded, windows_key->Sign(encoded), is_new);
  });
}

// Up to five seconds.
bool Next(Provider& provider, Event::Kind kind, Event* event) {
  static std::vector<Event> waiting;
  for (int i = 0; i < 500; i++) {
    for (Event& taken : provider.TakeEvents()) {
      waiting.push_back(std::move(taken));
    }
    if (!waiting.empty()) {
      *event = std::move(waiting.front());
      waiting.erase(waiting.begin());
      return event->kind == kind;
    }
    std::this_thread::sleep_for(std::chrono::milliseconds(10));
  }
  return false;
}

bool Contains(const Bytes& bytes, const Bytes& part) {
  return std::search(bytes.begin(), bytes.end(), part.begin(), part.end()) !=
         bytes.end();
}

Answer SignInAnswer() {
  Answer answer;
  answer.authenticator_data = Bytes(37, 0);
  answer.authenticator_data[32] = 0x1D;
  answer.credential_id = kCredential;
  answer.signature = Bytes(70, 5);
  answer.user_handle = {1, 2, 3};
  answer.username = "anna";
  return answer;
}

// Present, verified and with a made-up public key.
Answer CreateAnswer() {
  Answer answer;
  Bytes& data = answer.authenticator_data;
  data = Bytes(32, 0);
  Add(data, {0x5D, 0, 0, 0, 0});
  Add(data, Bytes(16, 0));
  Add(data, {0, 16});
  Add(data, kCredential);
  Add(data, {0xA5, 0x01, 0x02, 0x03, 0x26, 0x20, 0x01, 0x21, 0x58, 32});
  Add(data, Bytes(32, 1));
  Add(data, {0x22, 0x58, 32});
  Add(data, Bytes(32, 2));
  return answer;
}

void Test(const Api& api) {
  Event event;

  printf("only answers Windows\n");
  {
    Provider provider(api);
    const Bytes request = SignInRequest();
    EXPECT(Call(provider, request, {}, false).result == NTE_BAD_SIGNATURE);
    EXPECT(Call(provider, request, user_key->Sign(request), false).result ==
           NTE_BAD_SIGNATURE);
    EXPECT(Call(provider, request, windows_key->Sign(kHash), false).result ==
           NTE_BAD_SIGNATURE);
    EXPECT(Call(provider, {}, {}, false).result == E_INVALIDARG);
    EXPECT(provider.TakeEvents().empty());
  }

  printf("signs in after Windows Hello\n");
  {
    Provider provider(api);
    auto outcome = Ask(provider, SignInRequest());
    EXPECT(Next(provider, Event::Kind::kRequest, &event));
    const int id = event.id;
    EXPECT(!event.request.is_new);
    EXPECT(event.request.site == "example.com");
    EXPECT(event.request.client_data_hash == kHash);
    EXPECT(event.request.credentials == std::vector<Bytes>{kCredential});
    // Not before Windows Hello, and not for another request.
    EXPECT(!provider.Finish(id, SignInAnswer()));
    EXPECT(!provider.Verify(id + 1, nullptr, "anna", "hint"));
    EXPECT(provider.Verify(id, nullptr, "anna", "hint"));
    EXPECT(Next(provider, Event::Kind::kVerification, &event));
    EXPECT(event.verification == Verification::kVerified);
    // Another one has to wait.
    const Bytes second = SignInRequest();
    EXPECT(Call(provider, second, windows_key->Sign(second), false).result ==
           HRESULT_FROM_WIN32(ERROR_BUSY));
    EXPECT(provider.Finish(id, SignInAnswer()));
    EXPECT(!provider.Finish(id, SignInAnswer()));
    const Outcome result = outcome.get();
    EXPECT(result.result == S_OK);
    EXPECT(Contains(result.response, kCredential));
    EXPECT(Contains(result.response, Bytes(70, 5)));
    EXPECT(Contains(result.response, SignInAnswer().authenticator_data));
  }

  printf("creates a passkey after Windows Hello\n");
  {
    Provider provider(api);
    auto outcome = Ask(provider, CreateRequest(), true);
    EXPECT(Next(provider, Event::Kind::kRequest, &event));
    EXPECT(event.request.is_new);
    EXPECT(event.request.site == "example.com");
    EXPECT(event.request.username == "anna");
    EXPECT((event.request.user_handle == Bytes{1, 2, 3}));
    EXPECT(event.request.algorithms == std::vector<int64_t>{-7});
    EXPECT(event.request.client_data_hash == kHash);
    EXPECT(event.request.credentials == std::vector<Bytes>{kCredential});
    EXPECT(provider.Verify(event.id, nullptr, "anna", "hint"));
    EXPECT(Next(provider, Event::Kind::kVerification, &event));
    EXPECT(provider.Finish(event.id, CreateAnswer()));
    const Outcome result = outcome.get();
    EXPECT(result.result == S_OK);
    EXPECT(Contains(result.response, CreateAnswer().authenticator_data));
  }

  printf("only believes Windows Hello\n");
  {
    Provider provider(api);
    auto outcome = Ask(provider, SignInRequest());
    EXPECT(Next(provider, Event::Kind::kRequest, &event));
    const int id = event.id;
    const Bytes real = hello_signature;
    // Says yes, but for something else.
    for (const Bytes& signature :
         {Bytes(), user_key->Sign(kHash), windows_key->Sign(SignInRequest())}) {
      hello_signature = signature;
      EXPECT(provider.Verify(id, nullptr, "anna", "hint"));
      EXPECT(Next(provider, Event::Kind::kVerification, &event));
      EXPECT(event.verification == Verification::kFailed);
      EXPECT(!provider.Finish(id, SignInAnswer()));
    }
    hello = NTE_USER_CANCELLED;
    EXPECT(provider.Verify(id, nullptr, "anna", "hint"));
    EXPECT(Next(provider, Event::Kind::kVerification, &event));
    EXPECT(event.verification == Verification::kCancelled);
    EXPECT(!provider.Finish(id, SignInAnswer()));
    // A new question forgets the last answer.
    hello = S_OK;
    hello_signature = real;
    EXPECT(provider.Verify(id, nullptr, "anna", "hint"));
    EXPECT(Next(provider, Event::Kind::kVerification, &event));
    EXPECT(event.verification == Verification::kVerified);
    hello = E_FAIL;
    EXPECT(provider.Verify(id, nullptr, "anna", "hint"));
    EXPECT(!provider.Finish(id, SignInAnswer()));
    EXPECT(Next(provider, Event::Kind::kVerification, &event));
    EXPECT(provider.Refuse(id, NTE_NOT_FOUND));
    const Outcome result = outcome.get();
    EXPECT(result.result == NTE_NOT_FOUND);
    EXPECT(result.response.empty());
  }

  printf("stops when Windows cancels\n");
  {
    Provider provider(api);
    auto outcome = Ask(provider, SignInRequest());
    EXPECT(Next(provider, Event::Kind::kRequest, &event));
    const int id = event.id;
    EXPECT(provider.Cancel(GUID{}) == NTE_NOT_FOUND);
    EXPECT(provider.Cancel(kTransaction) == S_OK);
    EXPECT(outcome.get().result == NTE_USER_CANCELLED);
    EXPECT(Next(provider, Event::Kind::kCancelled, &event));
    EXPECT(event.id == id);
    EXPECT(!provider.Finish(id, SignInAnswer()));
    // The next one gets its own id.
    auto next = Ask(provider, SignInRequest());
    EXPECT(Next(provider, Event::Kind::kRequest, &event));
    EXPECT(event.id != id);
    provider.Close();
    EXPECT(next.get().result == NTE_USER_CANCELLED);
    const Bytes late = SignInRequest();
    EXPECT(Call(provider, late, windows_key->Sign(late), false).result ==
           NTE_USER_CANCELLED);
  }

  printf("goes on although Windows Hello still asks\n");
  {
    Provider provider(api);
    hello_blocks = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    const int before = hello_questions;
    auto first = Ask(provider, SignInRequest());
    EXPECT(Next(provider, Event::Kind::kRequest, &event));
    const int id = event.id;
    EXPECT(provider.Verify(id, nullptr, "anna", "hint"));
    while (hello_questions == before) {
      std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }
    EXPECT(provider.Refuse(id, NTE_USER_CANCELLED));
    auto second = Ask(provider, SignInRequest());
    EXPECT(Next(provider, Event::Kind::kRequest, &event));
    const int next = event.id;
    EXPECT(next != id);
    SetEvent(hello_blocks);
    EXPECT(first.get().result == NTE_USER_CANCELLED);
    hello_blocks = nullptr;
    // The late answer belongs to the first one.
    EXPECT(!provider.Finish(next, SignInAnswer()));
    EXPECT(provider.TakeEvents().empty());
    EXPECT(provider.Verify(next, nullptr, "anna", "hint"));
    EXPECT(Next(provider, Event::Kind::kVerification, &event));
    EXPECT(provider.Finish(next, SignInAnswer()));
    EXPECT(second.get().result == S_OK);
  }

  printf("refuses questions without a person, and broken ones\n");
  {
    Provider provider(api);
    const Bytes silent = SignInRequest(true);
    EXPECT(Call(provider, silent, windows_key->Sign(silent), false).result ==
           NTE_NOT_SUPPORTED);
    const Bytes broken = {0xA1, 0x01};
    EXPECT(FAILED(
        Call(provider, broken, windows_key->Sign(broken), false).result));
    EXPECT(
        FAILED(Call(provider, broken, windows_key->Sign(broken), true).result));
    EXPECT(provider.TakeEvents().empty());
    EXPECT(hello_questions > 0);
  }
}

}  // namespace

int main() {
  setvbuf(stdout, nullptr, _IONBF, 0);
  const HMODULE library =
      LoadLibraryExW(L"webauthn.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
  Api api = {};
  if (library == nullptr ||
      !Load(library, api.decode_create, "WebAuthNDecodeMakeCredentialRequest") ||
      !Load(library, api.free_create,
            "WebAuthNFreeDecodedMakeCredentialRequest") ||
      !Load(library, api.encode_create,
            "WebAuthNEncodeMakeCredentialResponse") ||
      !Load(library, api.decode_sign_in, "WebAuthNDecodeGetAssertionRequest") ||
      !Load(library, api.free_sign_in,
            "WebAuthNFreeDecodedGetAssertionRequest") ||
      !Load(library, api.encode_sign_in, "WebAuthNEncodeGetAssertionResponse")) {
    return 2;
  }
  const Key windows;
  const Key user;
  windows_key = &windows;
  user_key = &user;
  api.request_key = RequestKey;
  api.user_key = UserKey;
  api.free_key = Free;
  api.verify_user = AskUser;
  api.free_verification = Free;
  Test(api);
  printf(failures == 0 ? "All passed\n" : "%d failed\n", failures);
  return failures == 0 ? 0 : 1;
}
