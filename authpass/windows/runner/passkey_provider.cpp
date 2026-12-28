#include "passkey_provider.h"

#include <appmodel.h>
#include <bcrypt.h>
#include <ncrypt.h>
#include <objbase.h>
#include <shellapi.h>

#include <chrono>
#include <cwchar>
#include <thread>
#include <type_traits>
#include <utility>

namespace passkeys {
namespace {

// A request has a few hundred bytes for each passkey the site lists.
constexpr DWORD kLargestRequest = 256 * 1024;

// Opening a vault can take a while, and most sites give up earlier.
constexpr auto kLongestRequest = std::chrono::minutes(15);

// How long a process without a window waits for more after Windows started it.
constexpr DWORD kIdle = 10 * 1000;

Bytes Copy(const BYTE* data, DWORD size) {
  return data == nullptr ? Bytes() : Bytes(data, data + size);
}

std::string FromUtf8(const Bytes& bytes) {
  return std::string(bytes.begin(), bytes.end());
}

template <typename Read>
Bytes ReadKey(const Api& api, Read read) {
  DWORD size = 0;
  PBYTE key = nullptr;
  if (FAILED(read(kProvider, &size, &key)) || key == nullptr) {
    return {};
  }
  Bytes result = Copy(key, size);
  api.free_key(key);
  return result;
}

std::vector<Bytes> CredentialIds(const WEBAUTHN_CREDENTIAL_LIST& list) {
  std::vector<Bytes> ids;
  for (DWORD i = 0; i < list.cCredentials; i++) {
    if (const auto credential = list.ppCredentials[i]) {
      ids.push_back(Copy(credential->pbId, credential->cbId));
    }
  }
  return ids;
}

// Some programs ask without a person, to find out which passkeys exist.
bool IsSilent(const WEBAUTHN_CTAPCBOR_AUTHENTICATOR_OPTIONS* options) {
  return options != nullptr && options->lUp < 0;
}

}  // namespace

std::string ToUtf8(const wchar_t* text) {
  if (text == nullptr || *text == 0) {
    return {};
  }
  const int length = static_cast<int>(wcslen(text));
  const int size = WideCharToMultiByte(CP_UTF8, 0, text, length, nullptr, 0,
                                       nullptr, nullptr);
  std::string result(size, 0);
  WideCharToMultiByte(CP_UTF8, 0, text, length, result.data(), size, nullptr,
                      nullptr);
  return result;
}

std::wstring ToWide(const std::string& text) {
  if (text.empty()) {
    return {};
  }
  const int length = static_cast<int>(text.size());
  const int size =
      MultiByteToWideChar(CP_UTF8, 0, text.data(), length, nullptr, 0);
  std::wstring result(size, 0);
  MultiByteToWideChar(CP_UTF8, 0, text.data(), length, result.data(), size);
  return result;
}

const Api* Api::Load() {
  static const Api* const loaded = []() -> const Api* {
    UINT32 length = 0;
    if (GetCurrentPackageFullName(&length, nullptr) ==
        APPMODEL_ERROR_NO_PACKAGE) {
      return nullptr;
    }
    const HMODULE library =
        LoadLibraryExW(L"webauthn.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (library == nullptr) {
      return nullptr;
    }
    static Api api = {};
    bool complete = true;
    const auto find = [&](auto& function, const char* name) {
      function = reinterpret_cast<std::remove_reference_t<decltype(function)>>(
          reinterpret_cast<void*>(GetProcAddress(library, name)));
      complete = complete && function != nullptr;
    };
    find(api.add, "WebAuthNPluginAddAuthenticator");
    find(api.free_add, "WebAuthNPluginFreeAddAuthenticatorResponse");
    find(api.remove, "WebAuthNPluginRemoveAuthenticator");
    find(api.state, "WebAuthNPluginGetAuthenticatorState");
    find(api.add_credentials, "WebAuthNPluginAuthenticatorAddCredentials");
    find(api.remove_credentials,
         "WebAuthNPluginAuthenticatorRemoveAllCredentials");
    find(api.request_key, "WebAuthNPluginGetOperationSigningPublicKey");
    find(api.user_key, "WebAuthNPluginGetUserVerificationPublicKey");
    find(api.free_key, "WebAuthNPluginFreePublicKeyResponse");
    find(api.verify_user, "WebAuthNPluginPerformUserVerification");
    find(api.free_verification, "WebAuthNPluginFreeUserVerificationResponse");
    find(api.decode_create, "WebAuthNDecodeMakeCredentialRequest");
    find(api.free_create, "WebAuthNFreeDecodedMakeCredentialRequest");
    find(api.encode_create, "WebAuthNEncodeMakeCredentialResponse");
    find(api.decode_sign_in, "WebAuthNDecodeGetAssertionRequest");
    find(api.free_sign_in, "WebAuthNFreeDecodedGetAssertionRequest");
    find(api.encode_sign_in, "WebAuthNEncodeGetAssertionResponse");
    return complete ? &api : nullptr;
  }();
  return loaded;
}

bool IsSignedBy(const Bytes& key, const Bytes& data, const uint8_t* signature,
                DWORD size) {
  if (key.size() < sizeof(BCRYPT_KEY_BLOB) || signature == nullptr ||
      size == 0) {
    return false;
  }
  uint8_t hash[32];
  if (!BCRYPT_SUCCESS(BCryptHash(BCRYPT_SHA256_ALG_HANDLE, nullptr, 0,
                                 const_cast<PUCHAR>(data.data()),
                                 static_cast<ULONG>(data.size()), hash,
                                 sizeof(hash)))) {
    return false;
  }
  NCRYPT_PROV_HANDLE storage = 0;
  if (NCryptOpenStorageProvider(&storage, nullptr, 0) != ERROR_SUCCESS) {
    return false;
  }
  bool valid = false;
  NCRYPT_KEY_HANDLE handle = 0;
  if (NCryptImportKey(storage, 0, BCRYPT_PUBLIC_KEY_BLOB, nullptr, &handle,
                      const_cast<PBYTE>(key.data()),
                      static_cast<DWORD>(key.size()), 0) == ERROR_SUCCESS) {
    BCRYPT_PSS_PADDING_INFO padding = {BCRYPT_SHA256_ALGORITHM, 32};
    const bool rsa = reinterpret_cast<const BCRYPT_KEY_BLOB*>(key.data())
                         ->Magic == BCRYPT_RSAPUBLIC_MAGIC;
    valid = NCryptVerifySignature(
                handle, rsa ? &padding : nullptr, hash, sizeof(hash),
                const_cast<PBYTE>(signature), size,
                rsa ? BCRYPT_PAD_PSS : 0) == ERROR_SUCCESS;
    NCryptFreeObject(handle);
  }
  NCryptFreeObject(storage);
  return valid;
}

HRESULT Provider::Decode(const Bytes& encoded, Request* request) const {
  const auto size = static_cast<DWORD>(encoded.size());
  if (request->is_new) {
    PWEBAUTHN_CTAPCBOR_MAKE_CREDENTIAL_REQUEST decoded = nullptr;
    const HRESULT result = api_.decode_create(size, encoded.data(), &decoded);
    if (FAILED(result) || decoded == nullptr) {
      return FAILED(result) ? result : E_INVALIDARG;
    }
    const bool silent = IsSilent(decoded->pAuthenticatorOptions);
    request->site = FromUtf8(Copy(decoded->pbRpId, decoded->cbRpId));
    request->client_data_hash =
        Copy(decoded->pbClientDataHash, decoded->cbClientDataHash);
    if (const auto user = decoded->pUserInformation) {
      request->username = ToUtf8(user->pwszName);
      request->user_handle = Copy(user->pbId, user->cbId);
    }
    const auto& parameters = decoded->WebAuthNCredentialParameters;
    for (DWORD i = 0; i < parameters.cCredentialParameters; i++) {
      request->algorithms.push_back(parameters.pCredentialParameters[i].lAlg);
    }
    request->credentials = CredentialIds(decoded->CredentialList);
    api_.free_create(decoded);
    if (silent) {
      return NTE_NOT_SUPPORTED;
    }
  } else {
    PWEBAUTHN_CTAPCBOR_GET_ASSERTION_REQUEST decoded = nullptr;
    const HRESULT result = api_.decode_sign_in(size, encoded.data(), &decoded);
    if (FAILED(result) || decoded == nullptr) {
      return FAILED(result) ? result : E_INVALIDARG;
    }
    const bool silent = IsSilent(decoded->pAuthenticatorOptions);
    request->site = FromUtf8(Copy(decoded->pbRpId, decoded->cbRpId));
    request->client_data_hash =
        Copy(decoded->pbClientDataHash, decoded->cbClientDataHash);
    request->credentials = CredentialIds(decoded->CredentialList);
    api_.free_sign_in(decoded);
    if (silent) {
      return NTE_NOT_SUPPORTED;
    }
  }
  return request->site.empty() || request->client_data_hash.size() != 32
             ? E_INVALIDARG
             : S_OK;
}

HRESULT Provider::Encode(const Request& request, Answer& answer,
                         PWEBAUTHN_PLUGIN_OPERATION_RESPONSE response) const {
  DWORD size = 0;
  BYTE* encoded = nullptr;
  HRESULT result;
  if (request.is_new) {
    WEBAUTHN_CREDENTIAL_ATTESTATION attestation = {};
    attestation.dwVersion = WEBAUTHN_CREDENTIAL_ATTESTATION_CURRENT_VERSION;
    attestation.pwszFormatType = WEBAUTHN_ATTESTATION_TYPE_NONE;
    attestation.cbAuthenticatorData =
        static_cast<DWORD>(answer.authenticator_data.size());
    attestation.pbAuthenticatorData = answer.authenticator_data.data();
    result = api_.encode_create(&attestation, &size, &encoded);
  } else {
    const std::wstring username = ToWide(answer.username);
    WEBAUTHN_USER_ENTITY_INFORMATION user = {};
    user.dwVersion = WEBAUTHN_USER_ENTITY_INFORMATION_CURRENT_VERSION;
    user.cbId = static_cast<DWORD>(answer.user_handle.size());
    user.pbId = answer.user_handle.data();
    user.pwszName = username.empty() ? nullptr : username.c_str();
    WEBAUTHN_CTAPCBOR_GET_ASSERTION_RESPONSE assertion = {};
    auto& data = assertion.WebAuthNAssertion;
    data.dwVersion = WEBAUTHN_ASSERTION_CURRENT_VERSION;
    data.Credential.dwVersion = WEBAUTHN_CREDENTIAL_CURRENT_VERSION;
    data.Credential.cbId = static_cast<DWORD>(answer.credential_id.size());
    data.Credential.pbId = answer.credential_id.data();
    data.Credential.pwszCredentialType = WEBAUTHN_CREDENTIAL_TYPE_PUBLIC_KEY;
    data.cbAuthenticatorData =
        static_cast<DWORD>(answer.authenticator_data.size());
    data.pbAuthenticatorData = answer.authenticator_data.data();
    data.cbSignature = static_cast<DWORD>(answer.signature.size());
    data.pbSignature = answer.signature.data();
    data.cbUserId = user.cbId;
    data.pbUserId = user.pbId;
    assertion.pUserInformation = &user;
    assertion.dwNumberOfCredentials = 1;
    result = api_.encode_sign_in(&assertion, &size, &encoded);
  }
  if (FAILED(result) || encoded == nullptr) {
    return FAILED(result) ? result : E_FAIL;
  }
  // COM frees it.
  response->cbEncodedResponse = size;
  response->pbEncodedResponse = encoded;
  return S_OK;
}

Verification Provider::AskWindowsHello(const Operation& operation) const {
  // Before the question, as this can create the key.
  const Bytes key = ReadKey(api_, api_.user_key);
  if (key.empty()) {
    return Verification::kFailed;
  }
  const WEBAUTHN_PLUGIN_USER_VERIFICATION_REQUEST question = {
      operation.window, operation.transaction, operation.username.c_str(),
      operation.hint.c_str()};
  DWORD size = 0;
  PBYTE signature = nullptr;
  const HRESULT result = api_.verify_user(&question, &size, &signature);
  // Only the signature proves that somebody was there.
  const bool valid = SUCCEEDED(result) && IsSignedBy(key, operation.encoded,
                                                     signature, size);
  if (signature != nullptr) {
    api_.free_verification(signature);
  }
  return valid ? Verification::kVerified
         : result == NTE_USER_CANCELLED ||
                 result == HRESULT_FROM_WIN32(ERROR_CANCELLED)
             ? Verification::kCancelled
             : Verification::kFailed;
}

HRESULT Provider::Perform(PCWEBAUTHN_PLUGIN_OPERATION_REQUEST request,
                          PWEBAUTHN_PLUGIN_OPERATION_RESPONSE response,
                          bool is_new) {
  if (response == nullptr) {
    return E_POINTER;
  }
  *response = {};
  if (request == nullptr || request->pbEncodedRequest == nullptr ||
      request->cbEncodedRequest == 0 ||
      request->cbEncodedRequest > kLargestRequest) {
    return E_INVALIDARG;
  }
  if (request->requestType != WEBAUTHN_PLUGIN_REQUEST_TYPE_CTAP2_CBOR) {
    return NTE_NOT_SUPPORTED;
  }
  auto operation = std::make_shared<Operation>();
  operation->encoded =
      Copy(request->pbEncodedRequest, request->cbEncodedRequest);
  // Every program of the user can call this class. Only Windows can sign, and
  // it has checked which site a browser asks for.
  if (!IsSignedBy(ReadKey(api_, api_.request_key), operation->encoded,
                  request->pbRequestSignature, request->cbRequestSignature)) {
    return NTE_BAD_SIGNATURE;
  }
  operation->request.is_new = is_new;
  const HRESULT decoded = Decode(operation->encoded, &operation->request);
  if (FAILED(decoded)) {
    return decoded;
  }
  operation->transaction = request->transactionId;
  operation->caller = request->hWnd;

  std::unique_lock<std::mutex> lock(mutex_);
  if (closed_) {
    return NTE_USER_CANCELLED;
  }
  // One that is over can still wait for Windows Hello.
  if (current_ && !current_->done) {
    return HRESULT_FROM_WIN32(ERROR_BUSY);
  }
  operation->request.id = ++last_id_;
  current_ = operation;
  Event asked = {Event::Kind::kRequest, last_id_};
  asked.request = operation->request;
  events_.push_back(std::move(asked));
  lock.unlock();
  Notify();
  lock.lock();

  const int id = operation->request.id;
  const auto deadline = std::chrono::steady_clock::now() + kLongestRequest;
  while (!operation->done) {
    if (operation->wants_verification) {
      operation->wants_verification = false;
      const Operation question = *operation;
      lock.unlock();
      const Verification outcome = AskWindowsHello(question);
      lock.lock();
      if (operation->done) {
        break;
      }
      operation->verified = outcome == Verification::kVerified;
      Event verified = {Event::Kind::kVerification, id};
      verified.verification = outcome;
      events_.push_back(std::move(verified));
      lock.unlock();
      Notify();
      lock.lock();
    } else if (changed_.wait_until(lock, deadline) ==
                   std::cv_status::timeout &&
               !operation->done) {
      operation->done = true;
      operation->result = HRESULT_FROM_WIN32(ERROR_TIMEOUT);
      events_.push_back({Event::Kind::kCancelled, id});
    }
  }
  if (current_ == operation) {
    current_.reset();
  }
  // Close waits for this.
  changed_.notify_all();
  lock.unlock();
  Notify();
  return FAILED(operation->result)
             ? operation->result
             : Encode(operation->request, operation->answer, response);
}

HRESULT Provider::Cancel(const GUID& transaction) {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!current_ || current_->done || current_->transaction != transaction) {
      return NTE_NOT_FOUND;
    }
    current_->done = true;
    current_->result = NTE_USER_CANCELLED;
    events_.push_back({Event::Kind::kCancelled, current_->request.id});
  }
  changed_.notify_all();
  Notify();
  return S_OK;
}

void Provider::OnEvent(std::function<void()> callback) {
  std::lock_guard<std::mutex> lock(mutex_);
  callback_ = std::move(callback);
}

void Provider::Notify() {
  std::function<void()> callback;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    if (events_.empty()) {
      return;
    }
    callback = callback_;
  }
  if (callback) {
    callback();
  }
}

std::vector<Event> Provider::TakeEvents() {
  std::lock_guard<std::mutex> lock(mutex_);
  return std::exchange(events_, {});
}

Provider::Operation* Provider::Find(int id) {
  return current_ && !current_->done && current_->request.id == id
             ? current_.get()
             : nullptr;
}

bool Provider::Verify(int id, HWND window, const std::string& username,
                      const std::string& hint) {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    Operation* const operation = Find(id);
    if (operation == nullptr) {
      return false;
    }
    operation->verified = false;
    operation->window = window;
    operation->username = ToWide(username);
    operation->hint = ToWide(hint);
    operation->wants_verification = true;
  }
  changed_.notify_all();
  return true;
}

bool Provider::Finish(int id, Answer answer) {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    Operation* const operation = Find(id);
    if (operation == nullptr || !operation->verified) {
      return false;
    }
    operation->answer = std::move(answer);
    operation->result = S_OK;
    operation->done = true;
  }
  changed_.notify_all();
  return true;
}

bool Provider::Refuse(int id, HRESULT reason) {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    Operation* const operation = Find(id);
    if (operation == nullptr) {
      return false;
    }
    operation->result = FAILED(reason) ? reason : E_FAIL;
    operation->done = true;
  }
  changed_.notify_all();
  return true;
}

HWND Provider::CallerWindow(int id) {
  std::lock_guard<std::mutex> lock(mutex_);
  const Operation* const operation = Find(id);
  return operation == nullptr ? nullptr : operation->caller;
}

void Provider::Close() {
  std::unique_lock<std::mutex> lock(mutex_);
  closed_ = true;
  callback_ = nullptr;
  if (current_ && !current_->done) {
    current_->done = true;
    current_->result = NTE_USER_CANCELLED;
    changed_.notify_all();
  }
  // Otherwise Windows only sees a program that disappeared.
  changed_.wait_for(lock, std::chrono::seconds(1),
                    [this] { return current_ == nullptr; });
}

namespace {

// Tells WaitForRequest that Windows asked for something.
HANDLE called = nullptr;
HANDLE requested = nullptr;

// How many callers hold the authenticator.
std::atomic<long> references{0};

// Both classes exist once, until the process ends.
class Authenticator final : public IPluginAuthenticator {
 public:
  explicit Authenticator(Provider& provider) : provider_(provider) {}

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void** result) override {
    if (result == nullptr) {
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
  ULONG STDMETHODCALLTYPE AddRef() override {
    return static_cast<ULONG>(++references);
  }
  ULONG STDMETHODCALLTYPE Release() override {
    return static_cast<ULONG>(--references);
  }

  HRESULT STDMETHODCALLTYPE
  MakeCredential(PCWEBAUTHN_PLUGIN_OPERATION_REQUEST request,
                 PWEBAUTHN_PLUGIN_OPERATION_RESPONSE response) override {
    SetEvent(called);
    return provider_.Create(request, response);
  }
  HRESULT STDMETHODCALLTYPE
  GetAssertion(PCWEBAUTHN_PLUGIN_OPERATION_REQUEST request,
               PWEBAUTHN_PLUGIN_OPERATION_RESPONSE response) override {
    SetEvent(called);
    return provider_.SignIn(request, response);
  }
  HRESULT STDMETHODCALLTYPE CancelOperation(
      PCWEBAUTHN_PLUGIN_CANCEL_OPERATION_REQUEST request) override {
    SetEvent(called);
    return request == nullptr ? E_INVALIDARG
                              : provider_.Cancel(request->transactionId);
  }
  HRESULT STDMETHODCALLTYPE GetLockStatus(PLUGIN_LOCK_STATUS* status) override {
    SetEvent(called);
    if (status == nullptr) {
      return E_POINTER;
    }
    *status = provider_.LockStatus();
    return S_OK;
  }

 private:
  Provider& provider_;
};

class Factory final : public IClassFactory {
 public:
  explicit Factory(Provider& provider) : authenticator_(provider) {}

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void** result) override {
    if (result == nullptr) {
      return E_POINTER;
    }
    if (id == __uuidof(IUnknown) || id == __uuidof(IClassFactory)) {
      *result = static_cast<IClassFactory*>(this);
      return S_OK;
    }
    *result = nullptr;
    return E_NOINTERFACE;
  }
  ULONG STDMETHODCALLTYPE AddRef() override { return 2; }
  ULONG STDMETHODCALLTYPE Release() override { return 1; }
  HRESULT STDMETHODCALLTYPE CreateInstance(IUnknown* outer, REFIID id,
                                           void** result) override {
    return outer == nullptr ? authenticator_.QueryInterface(id, result)
                            : CLASS_E_NOAGGREGATION;
  }
  HRESULT STDMETHODCALLTYPE LockServer(BOOL) override { return S_OK; }

 private:
  Authenticator authenticator_;
};

}  // namespace

Server* Server::Start() {
  const Api* const api = Api::Load();
  if (api == nullptr) {
    return nullptr;
  }
  // Never freed, as a thread of COM can still use them when the process ends.
  static Server& server = *new Server(*api);
  static Factory& factory = *new Factory(server.provider_);
  called = CreateEventW(nullptr, FALSE, FALSE, nullptr);
  requested = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  server.stop_ = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  const HANDLE ready = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  server.provider_.OnEvent([] { SetEvent(requested); });
  // Not on the thread of the window, which has to go on while a request waits.
  std::thread([ready] {
    if (SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED))) {
      DWORD registration = 0;
      const HRESULT result =
          CoRegisterClassObject(kProvider, &factory, CLSCTX_LOCAL_SERVER,
                                REGCLS_MULTIPLEUSE, &registration);
      SetEvent(ready);
      WaitForSingleObject(server.stop_, INFINITE);
      if (SUCCEEDED(result)) {
        CoRevokeClassObject(registration);
      }
      CoUninitialize();
    }
    SetEvent(ready);
  }).detach();
  WaitForSingleObject(ready, 5000);
  return &server;
}

bool Server::StartedByWindows() {
  int count = 0;
  wchar_t** const arguments = CommandLineToArgvW(GetCommandLineW(), &count);
  if (arguments == nullptr) {
    return false;
  }
  const bool result =
      count > 1 && wcscmp(arguments[1], L"-PasskeyProvider") == 0;
  LocalFree(arguments);
  return result;
}

bool Server::WaitForRequest() {
  const HANDLE events[] = {requested, called};
  while (true) {
    switch (WaitForMultipleObjects(ARRAYSIZE(events), events, FALSE, kIdle)) {
      case WAIT_OBJECT_0:
        return true;
      case WAIT_OBJECT_0 + 1:
        break;
      default:
        if (references == 0) {
          return false;
        }
    }
  }
}

void Server::Stop() {
  provider_.Close();
  SetEvent(stop_);
}

}  // namespace passkeys
