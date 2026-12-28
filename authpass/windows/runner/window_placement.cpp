#include "window_placement.h"

#include <flutter_windows.h>

#include <algorithm>

namespace window_placement {

namespace {

constexpr wchar_t kKey[] = L"Software\\design.codeux\\authpass";
constexpr wchar_t kValue[] = L"WindowPlacement";

// With the frame, in logical pixels. Still fits a quarter of a Full HD screen,
// where Windows can snap it to.
constexpr int kSmallestWidth = 416;
constexpr int kSmallestHeight = 500;

int Scale(int logical, HWND window) {
  return MulDiv(logical, FlutterDesktopGetDpiForHWND(window), 96);
}

// Moves the window into the nearest screen, and makes it smaller if it has to.
RECT Fit(RECT rect) {
  MONITORINFO monitor = {sizeof(monitor)};
  if (!GetMonitorInfo(MonitorFromRect(&rect, MONITOR_DEFAULTTONEAREST),
                      &monitor)) {
    return rect;
  }
  // A WINDOWPLACEMENT doesn't count a taskbar at the left or at the top.
  const RECT& work = monitor.rcWork;
  const LONG left = monitor.rcMonitor.left;
  const LONG top = monitor.rcMonitor.top;
  const LONG right = left + work.right - work.left;
  const LONG bottom = top + work.bottom - work.top;

  const LONG width = std::min(rect.right - rect.left, right - left);
  const LONG height = std::min(rect.bottom - rect.top, bottom - top);
  rect.left = std::clamp(rect.left, left, right - width);
  rect.top = std::clamp(rect.top, top, bottom - height);
  rect.right = rect.left + width;
  rect.bottom = rect.top + height;
  return rect;
}

}  // namespace

std::optional<WINDOWPLACEMENT> Load() {
#ifdef AUTHPASS_PORTABLE
  return std::nullopt;
#else
  WINDOWPLACEMENT placement = {};
  DWORD size = sizeof(placement);
  if (RegGetValueW(HKEY_CURRENT_USER, kKey, kValue, RRF_RT_REG_BINARY, nullptr,
                   &placement, &size) != ERROR_SUCCESS ||
      size != sizeof(placement) || placement.length != sizeof(placement) ||
      IsRectEmpty(&placement.rcNormalPosition)) {
    return std::nullopt;
  }
  // Never start minimized.
  const bool maximized = placement.showCmd == SW_SHOWMAXIMIZED ||
                         (placement.showCmd == SW_SHOWMINIMIZED &&
                          (placement.flags & WPF_RESTORETOMAXIMIZED) != 0);
  placement.showCmd = maximized ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL;
  placement.flags = 0;
  placement.rcNormalPosition = Fit(placement.rcNormalPosition);
  return placement;
#endif
}

void Show(HWND window, const std::optional<WINDOWPLACEMENT>& saved, int width,
          int height) {
  WINDOWPLACEMENT placement = {sizeof(placement)};
  if (saved) {
    placement = *saved;
  } else {
    GetWindowPlacement(window, &placement);
    RECT& rect = placement.rcNormalPosition;
    rect.right = rect.left + Scale(width, window);
    rect.bottom = rect.top + Scale(height, window);
    rect = Fit(rect);
    placement.showCmd = SW_SHOWNORMAL;
  }
  SetWindowPlacement(window, &placement);
  // Whoever starts AuthPass can ask Windows to hide its first window.
  if (!IsWindowVisible(window)) {
    ShowWindow(window, placement.showCmd);
  }
}

void Save(HWND window) {
#ifndef AUTHPASS_PORTABLE
  WINDOWPLACEMENT placement = {sizeof(placement)};
  if (GetWindowPlacement(window, &placement)) {
    RegSetKeyValueW(HKEY_CURRENT_USER, kKey, kValue, REG_BINARY, &placement,
                    sizeof(placement));
  }
#endif
}

void LimitSize(HWND window, MINMAXINFO* info) {
  info->ptMinTrackSize.x = Scale(kSmallestWidth, window);
  info->ptMinTrackSize.y = Scale(kSmallestHeight, window);
}

}  // namespace window_placement
