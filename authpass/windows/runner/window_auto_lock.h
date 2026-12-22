#ifndef RUNNER_WINDOW_AUTO_LOCK_H_
#define RUNNER_WINDOW_AUTO_LOCK_H_

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>

// Listens only while the main app has a Dart handler installed.
class WindowAutoLock {
 public:
  WindowAutoLock(HWND window, HWND view, flutter::BinaryMessenger* messenger);
  ~WindowAutoLock();

  void HandleMessage(UINT message, WPARAM event);

 private:
  void RegisterSession();
  void Stop();
  void Shield(const char* method);
  void ResizeCover();
  void Uncover();

  HWND window_;
  HWND view_;
  HWND cover_ = nullptr;
  flutter::MethodChannel<flutter::EncodableValue> channel_;
  bool listening_ = false;
  bool registered_ = false;
  bool sleeping_ = false;
  // Only the latest reply may uncover this window, even across a restart.
  struct PendingFrame {};
  std::shared_ptr<PendingFrame> pending_;
};

#endif  // RUNNER_WINDOW_AUTO_LOCK_H_
