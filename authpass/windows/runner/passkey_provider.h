#ifndef RUNNER_PASSKEY_PROVIDER_H_
#define RUNNER_PASSKEY_PROVIDER_H_

#include <windows.h>

#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <vector>

#include "webauthn/webauthn.h"
#include "webauthn/webauthnplugin.h"
#include "webauthn/pluginauthenticator.h"

// AuthPass as a passkey provider of Windows 11. Nothing in here knows Flutter,
// see passkey_channel.h.
//
// Never log anything about a request or an answer.
namespace passkeys {

using Bytes = std::vector<uint8_t>;

// Windows remembers these IDs. Match standalone.xml and manifest.dart.
#ifdef AUTHPASS_STANDALONE
constexpr CLSID kProvider = {
    0x6d4cdd86, 0x0588, 0x43e2, {0x8e, 0x67, 0x17, 0x80, 0x5b, 0x04, 0x92, 0xad}};
constexpr wchar_t kProviderName[] = L"AuthPass (Standalone)";
#else
constexpr CLSID kProvider = {
    0xbf919d9e, 0x6a6e, 0x4c78, {0xb6, 0x8e, 0xd9, 0xd0, 0xf3, 0x64, 0x74, 0x4a}};
constexpr wchar_t kProviderName[] = L"AuthPass";
#endif

std::string ToUtf8(const wchar_t* text);
std::wstring ToWide(const std::string& text);

// The functions of webauthn.dll. Only a new Windows 11 has all of them.
struct Api {
  decltype(&WebAuthNPluginAddAuthenticator) add;
  decltype(&WebAuthNPluginFreeAddAuthenticatorResponse) free_add;
  decltype(&WebAuthNPluginRemoveAuthenticator) remove;
  decltype(&WebAuthNPluginGetAuthenticatorState) state;
  decltype(&WebAuthNPluginAuthenticatorAddCredentials) add_credentials;
  decltype(&WebAuthNPluginAuthenticatorRemoveAllCredentials) remove_credentials;
  decltype(&WebAuthNPluginGetOperationSigningPublicKey) request_key;
  decltype(&WebAuthNPluginGetUserVerificationPublicKey) user_key;
  decltype(&WebAuthNPluginFreePublicKeyResponse) free_key;
  decltype(&WebAuthNPluginPerformUserVerification) verify_user;
  decltype(&WebAuthNPluginFreeUserVerificationResponse) free_verification;
  decltype(&WebAuthNDecodeMakeCredentialRequest) decode_create;
  decltype(&WebAuthNFreeDecodedMakeCredentialRequest) free_create;
  decltype(&WebAuthNEncodeMakeCredentialResponse) encode_create;
  decltype(&WebAuthNDecodeGetAssertionRequest) decode_sign_in;
  decltype(&WebAuthNFreeDecodedGetAssertionRequest) free_sign_in;
  decltype(&WebAuthNEncodeGetAssertionResponse) encode_sign_in;

  // Null if this Windows or this kind of installation has no providers.
  static const Api* Load();
};

struct Request {
  int id = 0;
  bool is_new = false;
  std::string site;
  // Only for a new passkey.
  std::string username;
  Bytes user_handle;
  std::vector<int64_t> algorithms;
  // Windows built the client data itself.
  Bytes client_data_hash;
  // Those the site excludes for a new passkey, or accepts for signing in.
  std::vector<Bytes> credentials;
};

struct Answer {
  Bytes authenticator_data;
  // Only for signing in.
  Bytes credential_id;
  Bytes signature;
  Bytes user_handle;
  std::string username;
};

enum class Verification { kVerified, kCancelled, kFailed };

// What happened to a request, for the thread of the window.
struct Event {
  enum class Kind { kRequest, kVerification, kCancelled };
  Kind kind;
  int id = 0;
  Request request;
  Verification verification = Verification::kFailed;
};

// Holds the one request that is being answered.
//
// Windows calls Create, SignIn and Cancel on threads of COM, and the first two
// return only once there is an answer. Everything else is for the thread of
// the window.
class Provider {
 public:
  explicit Provider(const Api& api) : api_(api) {}

  HRESULT Create(PCWEBAUTHN_PLUGIN_OPERATION_REQUEST request,
                 PWEBAUTHN_PLUGIN_OPERATION_RESPONSE response) {
    return Perform(request, response, true);
  }
  HRESULT SignIn(PCWEBAUTHN_PLUGIN_OPERATION_REQUEST request,
                 PWEBAUTHN_PLUGIN_OPERATION_RESPONSE response) {
    return Perform(request, response, false);
  }
  HRESULT Cancel(const GUID& transaction);
  PLUGIN_LOCK_STATUS LockStatus() const {
    return is_open_ ? PluginUnlocked : PluginLocked;
  }

  // Called on any thread when TakeEvents has something new.
  void OnEvent(std::function<void()> callback);
  std::vector<Event> TakeEvents();

  // Whether a vault is open.
  void SetOpen(bool open) { is_open_ = open; }

  // Asks Windows Hello. The outcome comes as an event.
  bool Verify(int id, HWND window, const std::string& username,
              const std::string& hint);

  // Gives the answer to Windows. False if nobody waits for it any more, or if
  // Windows Hello did not confirm the user for this request.
  bool Finish(int id, Answer answer);

  // Ends a request with an error, such as NTE_USER_CANCELLED.
  bool Refuse(int id, HRESULT reason);

  // The window of the program that asks.
  HWND CallerWindow(int id);

  // Ends what is still waiting, and refuses everything from now on.
  void Close();

 private:
  struct Operation {
    Request request;
    GUID transaction = {};
    HWND caller = nullptr;
    Bytes encoded;
    bool verified = false;
    // What Verify asked for.
    bool wants_verification = false;
    HWND window = nullptr;
    std::wstring username;
    std::wstring hint;
    bool done = false;
    HRESULT result = E_FAIL;
    Answer answer;
  };

  HRESULT Perform(PCWEBAUTHN_PLUGIN_OPERATION_REQUEST request,
                  PWEBAUTHN_PLUGIN_OPERATION_RESPONSE response, bool is_new);
  HRESULT Decode(const Bytes& encoded, Request* request) const;
  HRESULT Encode(const Request& request, Answer& answer,
                 PWEBAUTHN_PLUGIN_OPERATION_RESPONSE response) const;
  Verification AskWindowsHello(const Operation& operation) const;
  Operation* Find(int id);
  void Notify();

  const Api& api_;
  std::atomic<bool> is_open_{false};

  std::mutex mutex_;
  std::condition_variable changed_;
  std::shared_ptr<Operation> current_;
  std::vector<Event> events_;
  std::function<void()> callback_;
  int last_id_ = 0;
  bool closed_ = false;
};

// Whether [key], a BCRYPT_PUBLIC_KEY_BLOB, signed the SHA-256 hash of [data].
bool IsSignedBy(const Bytes& key, const Bytes& data, const uint8_t* signature,
                DWORD size);

// Offers a Provider to COM until the process ends.
class Server {
 public:
  // Does nothing without a package, or before Windows has the API.
  static Server* Start();

  // Whether COM started this process, instead of a person.
  static bool StartedByWindows();

  // Waits for a request after COM started this process. False if Windows only
  // wanted to know whether AuthPass is locked, and it can end again.
  bool WaitForRequest();

  Provider& provider() { return provider_; }
  const Api& api() const { return provider_api_; }

  void Stop();

 private:
  explicit Server(const Api& api) : provider_api_(api), provider_(api) {}

  const Api& provider_api_;
  Provider provider_;
  HANDLE stop_ = nullptr;
};

}  // namespace passkeys

#endif  // RUNNER_PASSKEY_PROVIDER_H_
