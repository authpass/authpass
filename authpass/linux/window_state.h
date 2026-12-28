#ifndef FLUTTER_WINDOW_STATE_H_
#define FLUTTER_WINDOW_STATE_H_

#include <gtk/gtk.h>

/**
 * window_state_remember:
 * @window: a window which isn't shown yet.
 * @width: the width for the first time.
 * @height: the height for the first time.
 *
 * Opens @window with the size it was left with, maximized if it was, and saves
 * both when it closes. The desktop chooses the position, as Wayland doesn't
 * tell it to apps.
 */
void window_state_remember(GtkWindow* window, gint width, gint height);

#endif  // FLUTTER_WINDOW_STATE_H_
