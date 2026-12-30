#include "passkey_channel.h"

#include <flutter/standard_method_codec.h>
#include <shellapi.h>

#include <string>
#include <utility>
#include <vector>

#include "passkey_logo.h"

namespace passkeys {
namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

constexpr UINT kEvents = WM_APP + 71;

template <typename T>
T Get(const EncodableMap& map, const char* key) {
  const auto found = map.find(EncodableValue(key));
  if (found != map.end()) {
    if (const auto value = std::get_if<T>(&found->second)) {
      return *value;
    }
  }
  return T();
}

EncodableValue Map(const Request& request) {
  EncodableList algorithms;
  for (const int64_t algorithm : request.algorithms) {
    algorithms.push_back(EncodableValue(algorithm));
  }
  EncodableList credentials;
  for (const Bytes& id : request.credentials) {
    credentials.push_back(EncodableValue(id));
  }
  return EncodableValue(EncodableMap{
      {EncodableValue("id"), EncodableValue(request.id)},
      {EncodableValue("new"), EncodableValue(request.is_new)},
      {EncodableValue("site"), EncodableValue(request.site)},
      {EncodableValue("username"), EncodableValue(request.username)},
      {EncodableValue("userHandle"), EncodableValue(request.user_handle)},
      {EncodableValue("clientDataHash"),
       EncodableValue(request.client_data_hash)},
      {EncodableValue("algorithms"), EncodableValue(std::move(algorithms))},
      {EncodableValue("credentials"), EncodableValue(std::move(credentials))},
  });
}

const char* Name(Verification verification) {
  switch (verification) {
    case Verification::kVerified:
      return "verified";
    case Verification::kCancelled:
      return "cancelled";
    case Verification::kFailed:
      break;
  }
  return "failed";
}

// Browsers turn these into what a site gets.
HRESULT Reason(const std::string& name) {
  if (name == "registered") {
    return NTE_EXISTS;
  }
  if (name == "notFound") {
    return NTE_NOT_FOUND;
  }
  if (name == "notSupported") {
    // NTE_NOT_SUPPORTED would be a ConstraintError.
    return NTE_INVALID_PARAMETER;
  }
  return NTE_USER_CANCELLED;
}

const char* State(const Api& api) {
  AUTHENTICATOR_STATE state = AuthenticatorState_Disabled;
  const HRESULT result = api.state(kProvider, &state);
  if (result == NTE_NOT_FOUND) {
    return "off";
  }
  if (FAILED(result)) {
    return "unknown";
  }
  return state == AuthenticatorState_Enabled ? "on" : "waiting";
}

void AddText(Bytes& bytes, const std::string& text) {
  bytes.push_back(static_cast<uint8_t>(0x60 + text.size()));  // Up to 23 bytes.
  bytes.insert(bytes.end(), text.begin(), text.end());
}

// authenticatorGetInfo of CTAP 2.1, in CBOR.
Bytes AuthenticatorInfo() {
  Bytes info = {0xA5, 0x01, 0x82};
  AddText(info, "FIDO_2_0");
  AddText(info, "FIDO_2_1");
  info.insert(info.end(), {0x03, 0x50});
  info.insert(info.end(), 16, 0);  // AuthPass doesn't tell sites its AAGUID.
  info.insert(info.end(), {0x04, 0xA3});
  for (const char* option : {"rk", "up", "uv"}) {
    AddText(info, option);
    info.push_back(0xF5);
  }
  info.insert(info.end(), {0x09, 0x81});
  AddText(info, "internal");
  info.insert(info.end(), {0x0A, 0x81, 0xA2});
  AddText(info, "alg");
  info.push_back(0x26);  // ES256
  AddText(info, "type");
  AddText(info, "public-key");
  return info;
}

// Windows leaves it turned off until the user turns it on in its settings.
bool Register(const Api& api) {
  const Bytes info = AuthenticatorInfo();
  const WEBAUTHN_PLUGIN_ADD_AUTHENTICATOR_OPTIONS options = {
      kProviderName, kProvider, L"authpass.app",
      kLogo,         kLogo,     static_cast<DWORD>(info.size()),
      info.data(),   0,         nullptr};
  PWEBAUTHN_PLUGIN_ADD_AUTHENTICATOR_RESPONSE response = nullptr;
  const HRESULT result = api.add(&options, &response);
  if (response != nullptr) {
    api.free_add(response);
  }
  return SUCCEEDED(result);
}

// Replaces the list which Windows and browsers show.
bool Publish(const Api& api, const EncodableList& passkeys) {
  struct Texts {
    std::wstring site;
    std::wstring username;
    Bytes id;
    Bytes user;
  };
  std::vector<Texts> texts;
  texts.reserve(passkeys.size());
  for (const auto& value : passkeys) {
    if (const auto passkey = std::get_if<EncodableMap>(&value)) {
      texts.push_back({ToWide(Get<std::string>(*passkey, "site")),
                       ToWide(Get<std::string>(*passkey, "username")),
                       Get<Bytes>(*passkey, "credentialId"),
                       Get<Bytes>(*passkey, "userHandle")});
    }
  }
  std::vector<WEBAUTHN_PLUGIN_CREDENTIAL_DETAILS> details;
  details.reserve(texts.size());
  for (const Texts& item : texts) {
    details.push_back({static_cast<DWORD>(item.id.size()), item.id.data(),
                       item.site.c_str(), item.site.c_str(),
                       static_cast<DWORD>(item.user.size()), item.user.data(),
                       item.username.c_str(), item.username.c_str()});
  }
  const HRESULT removed = api.remove_credentials(kProvider);
  if (FAILED(removed) && removed != NTE_NOT_FOUND) {
    return false;
  }
  return details.empty() ||
         SUCCEEDED(api.add_credentials(
             kProvider, static_cast<DWORD>(details.size()), details.data()));
}

}  // namespace

Channel::Channel(flutter::BinaryMessenger* messenger, HWND window,
                 Server* server)
    : window_(window),
      server_(server),
      channel_(messenger, "design.codeux.authpass/windows_passkeys",
               &flutter::StandardMethodCodec::GetInstance()) {
  channel_.SetMethodCallHandler([this](const auto& call, Result result) {
    Handle(call, std::move(result));
  });
  if (server_ != nullptr) {
    server_->provider().OnEvent(
        [window] { PostMessageW(window, kEvents, 0, 0); });
  }
}

Channel::~Channel() {
  channel_.SetMethodCallHandler(nullptr);
  if (server_ != nullptr) {
    server_->Stop();
  }
}

bool Channel::HandleMessage(UINT message) {
  if (message != kEvents) {
    return false;
  }
  SendEvents();
  return true;
}

void Channel::SendEvents() {
  // A request can be older than the app, which it started.
  if (!listening_) {
    return;
  }
  for (const Event& event : server_->provider().TakeEvents()) {
    switch (event.kind) {
      case Event::Kind::kRequest:
        channel_.InvokeMethod("request",
                              std::make_unique<EncodableValue>(Map(event.request)));
        break;
      case Event::Kind::kVerification:
        channel_.InvokeMethod(
            "checked", std::make_unique<EncodableValue>(EncodableMap{
                           {EncodableValue("id"), EncodableValue(event.id)},
                           {EncodableValue("outcome"),
                            EncodableValue(Name(event.verification))},
                       }));
        break;
      case Event::Kind::kCancelled:
        channel_.InvokeMethod("cancelled",
                              std::make_unique<EncodableValue>(event.id));
        break;
    }
  }
}

void Channel::Show() {
  if (IsIconic(window_)) {
    ShowWindow(window_, SW_RESTORE);
  }
  if (!SetForegroundWindow(window_)) {
    // Windows didn't let us, so point to the taskbar.
    FLASHWINFO info = {sizeof(FLASHWINFO), window_,
                       FLASHW_TRAY | FLASHW_TIMERNOFG, 0, 0};
    FlashWindowEx(&info);
  }
}

void Channel::Leave(int id) {
  const HWND caller = server_->provider().CallerWindow(id);
  if (caller != nullptr && IsWindow(caller) &&
      GetForegroundWindow() == window_) {
    SetForegroundWindow(caller);
  }
}

void Channel::Handle(const flutter::MethodCall<EncodableValue>& call,
                     Result result) {
  const std::string& method = call.method_name();
  if (server_ == nullptr) {
    if (method == "start") {
      result->Success(EncodableValue(false));
    } else {
      result->Error("unavailable");
    }
    return;
  }
  Provider& provider = server_->provider();
  const Api& api = server_->api();
  const auto map = std::get_if<EncodableMap>(call.arguments());
  const EncodableMap arguments = map == nullptr ? EncodableMap() : *map;
  const int id = Get<int32_t>(arguments, "id");

  if (method == "start") {
    listening_ = true;
    result->Success(EncodableValue(true));
    SendEvents();
  } else if (method == "state") {
    result->Success(EncodableValue(State(api)));
  } else if (method == "turnOn") {
    result->Success(EncodableValue(Register(api)));
  } else if (method == "turnOff") {
    api.remove_credentials(kProvider);
    result->Success(EncodableValue(SUCCEEDED(api.remove(kProvider))));
  } else if (method == "openSettings") {
    const auto opened = reinterpret_cast<INT_PTR>(
        ShellExecuteW(window_, L"open", L"ms-settings:passkeys-advancedoptions",
                      nullptr, nullptr, SW_SHOWNORMAL));
    result->Success(EncodableValue(opened > 32));
  } else if (method == "publish") {
    result->Success(EncodableValue(
        Publish(api, Get<EncodableList>(arguments, "passkeys"))));
  } else if (method == "setOpen") {
    provider.SetOpen(Get<bool>(arguments, "open"));
    result->Success();
  } else if (method == "show") {
    Show();
    result->Success();
  } else if (method == "verify") {
    result->Success(EncodableValue(
        provider.Verify(id, window_, Get<std::string>(arguments, "username"),
                        Get<std::string>(arguments, "hint"))));
  } else if (method == "finish") {
    Answer answer;
    answer.authenticator_data = Get<Bytes>(arguments, "authenticatorData");
    answer.credential_id = Get<Bytes>(arguments, "credentialId");
    answer.signature = Get<Bytes>(arguments, "signature");
    answer.user_handle = Get<Bytes>(arguments, "userHandle");
    answer.username = Get<std::string>(arguments, "username");
    Leave(id);
    result->Success(EncodableValue(provider.Finish(id, std::move(answer))));
  } else if (method == "refuse") {
    Leave(id);
    result->Success(EncodableValue(provider.Refuse(
        id, Reason(Get<std::string>(arguments, "reason")))));
  } else {
    result->NotImplemented();
  }
}

}  // namespace passkeys
