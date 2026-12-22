#include "window_auto_lock.h"

#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>
#include <wtsapi32.h>

namespace {
using Value = flutter::EncodableValue;
}

WindowAutoLock::WindowAutoLock(HWND window, HWND view,
                               flutter::BinaryMessenger* messenger)
    : window_(window),
      view_(view),
      channel_(messenger, "app.authpass/auto_lock",
               &flutter::StandardMethodCodec::GetInstance()) {
  channel_.SetMethodCallHandler(
      [this](const flutter::MethodCall<Value>& call,
             std::unique_ptr<flutter::MethodResult<Value>> result) {
        if (call.method_name() == "start") {
          listening_ = true;
          RegisterSession();
          result->Success();
        } else if (call.method_name() == "stop") {
          Stop();
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
}

WindowAutoLock::~WindowAutoLock() {
  channel_.SetMethodCallHandler(nullptr);
  Stop();
}

void WindowAutoLock::RegisterSession() {
  // Remote Desktop Services can still be starting at sign-in. Retry on
  // activation and keep handling power broadcasts even if WTS is unavailable.
  if (!registered_) {
    registered_ =
        WTSRegisterSessionNotification(window_, NOTIFY_FOR_THIS_SESSION) != FALSE;
    if (!registered_) {
      OutputDebugStringW(L"AuthPass: session notifications unavailable.\n");
    }
  }
}

void WindowAutoLock::Stop() {
  listening_ = false;
  sleeping_ = false;
  if (registered_) {
    WTSUnRegisterSessionNotification(window_);
    registered_ = false;
  }
  Uncover();
}

void WindowAutoLock::HandleMessage(UINT message, WPARAM event) {
  if (!listening_) {
    return;
  }
  switch (message) {
    case WM_WTSSESSION_CHANGE:
      switch (event) {
        case WTS_SESSION_LOCK:
        case WTS_CONSOLE_DISCONNECT:
        case WTS_REMOTE_DISCONNECT:
          Shield("lock");
          break;
        case WTS_SESSION_UNLOCK:
        case WTS_CONSOLE_CONNECT:
        case WTS_REMOTE_CONNECT:
          Shield("check");
          break;
      }
      break;
    case WM_POWERBROADCAST:
      switch (event) {
        case PBT_APMSUSPEND:
          sleeping_ = true;
          Shield("sleep");
          break;
        case PBT_APMRESUMEAUTOMATIC:
        case PBT_APMRESUMECRITICAL: {
          const bool missed_suspend = !sleeping_;
          sleeping_ = false;
          Shield(missed_suspend ? "sleep" : "check");
          break;
        }
        case PBT_APMRESUMESUSPEND:
          // Usually follows the automatic resume when the user returns.
          sleeping_ = false;
          Shield("check");
          break;
      }
      break;
    case WM_ACTIVATE:
      if (LOWORD(event) != WA_INACTIVE) {
        RegisterSession();
        Shield("check");
      }
      break;
    case WM_SIZE:
      ResizeCover();
      break;
  }
}

void WindowAutoLock::ResizeCover() {
  if (cover_) {
    RECT bounds{};
    GetClientRect(window_, &bounds);
    SetWindowPos(cover_, HWND_TOP, 0, 0, bounds.right, bounds.bottom,
                 SWP_NOACTIVATE | SWP_SHOWWINDOW);
    UpdateWindow(cover_);
  }
}

void WindowAutoLock::Shield(const char* method) {
  if (!cover_) {
    // Keep Flutter rendering underneath the opaque sibling during suspension.
    cover_ = CreateWindowExW(0, L"STATIC", L"AuthPass privacy cover",
                             WS_CHILD | SS_BLACKRECT | SS_NOTIFY, 0, 0, 0, 0,
                             window_, nullptr, GetModuleHandle(nullptr), nullptr);
    ResizeCover();
    if (cover_) {
      EnableWindow(view_, FALSE);
    }
  }
  pending_ = std::make_shared<PendingFrame>();
  std::weak_ptr<PendingFrame> token = pending_;
  channel_.InvokeMethod(
      method, nullptr,
      std::make_unique<flutter::MethodResultFunctions<Value>>(
          [this, token](const Value* reply) {
            const bool* ready = reply ? std::get_if<bool>(reply) : nullptr;
            if (!token.expired() && ready && *ready && !sleeping_) {
              Uncover();
            }
          }, nullptr, nullptr));
}

void WindowAutoLock::Uncover() {
  pending_.reset();
  if (cover_) {
    HWND cover = cover_;
    cover_ = nullptr;
    DestroyWindow(cover);
    EnableWindow(view_, TRUE);
    if (GetActiveWindow() == window_) {
      SetFocus(view_);
    }
  }
}
