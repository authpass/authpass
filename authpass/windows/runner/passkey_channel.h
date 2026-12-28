#ifndef RUNNER_PASSKEY_CHANNEL_H_
#define RUNNER_PASSKEY_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>

#include "passkey_provider.h"

namespace passkeys {

// Connects a Provider with lib/autofill/windows_passkeys.dart. Only for the
// thread of the window.
class Channel {
 public:
  // [server] is null where AuthPass can't provide passkeys.
  Channel(flutter::BinaryMessenger* messenger, HWND window, Server* server);
  ~Channel();

  // Whether [message] was for this channel.
  bool HandleMessage(UINT message);

 private:
  using Result = std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>;

  void Handle(const flutter::MethodCall<flutter::EncodableValue>& call,
              Result result);
  void SendEvents();
  void Show();
  // Goes back to the program that asked, unless the person already went on.
  void Leave(int id);

  HWND window_;
  Server* server_;
  bool listening_ = false;
  flutter::MethodChannel<flutter::EncodableValue> channel_;
};

}  // namespace passkeys

#endif  // RUNNER_PASSKEY_CHANNEL_H_
