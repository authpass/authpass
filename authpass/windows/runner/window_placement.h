#ifndef RUNNER_WINDOW_PLACEMENT_H_
#define RUNNER_WINDOW_PLACEMENT_H_

#include <windows.h>

#include <optional>

// Remembers the size and position of the window, and whether it was maximized,
// in the registry of the user. The portable version doesn't, as it must not
// leave anything behind on a computer.
namespace window_placement {

// How the window was left, moved so that it fits the screens there are now.
// The window has to be created there: on a screen with another scaling, Windows
// would change its size otherwise.
std::optional<WINDOWPLACEMENT> Load();

// Shows a new window as in |saved|. Without it, only the size is ours, in
// logical pixels, and Windows has chosen the position.
void Show(HWND window, const std::optional<WINDOWPLACEMENT>& saved, int width,
          int height);

void Save(HWND window);

// Answers WM_GETMINMAXINFO.
void LimitSize(HWND window, MINMAXINFO* info);

}  // namespace window_placement

#endif  // RUNNER_WINDOW_PLACEMENT_H_
