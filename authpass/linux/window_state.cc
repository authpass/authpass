#include "window_state.h"

static const gchar* const kGroup = "Window";
static const gchar* const kWidth = "Width";
static const gchar* const kHeight = "Height";
static const gchar* const kMaximized = "Maximized";

typedef struct {
  gint width;
  gint height;
  gboolean is_maximized;
  // Opens maximized, but isn't yet.
  gboolean awaits_maximized;
} WindowState;

static gchar* get_file_name() {
  return g_build_filename(g_get_user_config_dir(), "authpass", "window.ini",
                          nullptr);
}

static void load(WindowState* state) {
  g_autofree gchar* file_name = get_file_name();
  g_autoptr(GKeyFile) file = g_key_file_new();
  if (!g_key_file_load_from_file(file, file_name, G_KEY_FILE_NONE, nullptr)) {
    return;
  }
  // Whatever is missing or unreadable is 0.
  gint width = g_key_file_get_integer(file, kGroup, kWidth, nullptr);
  gint height = g_key_file_get_integer(file, kGroup, kHeight, nullptr);
  if (width > 0 && height > 0) {
    state->width = width;
    state->height = height;
  }
  state->is_maximized =
      g_key_file_get_boolean(file, kGroup, kMaximized, nullptr);
}

static void save(const WindowState* state) {
  g_autoptr(GKeyFile) file = g_key_file_new();
  g_key_file_set_integer(file, kGroup, kWidth, state->width);
  g_key_file_set_integer(file, kGroup, kHeight, state->height);
  g_key_file_set_boolean(file, kGroup, kMaximized, state->is_maximized);

  g_autofree gchar* file_name = get_file_name();
  g_autofree gchar* folder = g_path_get_dirname(file_name);
  g_mkdir_with_parents(folder, 0700);
  g_autoptr(GError) error = nullptr;
  if (!g_key_file_save_to_file(file, file_name, &error)) {
    g_warning("Failed to save the window size: %s", error->message);
  }
}

static void on_size_allocate(GtkWidget* widget, GdkRectangle* allocation,
                             gpointer user_data) {
  WindowState* state = static_cast<WindowState*>(user_data);
  GdkWindow* gdk_window = gtk_widget_get_window(widget);
  if (gdk_window == nullptr) {
    return;
  }
  const int now = gdk_window_get_state(gdk_window);
  // While a window opens maximized, GNOME says for a moment that it isn't. Its
  // size is wrong then, and would grow with each start.
  if ((now & GDK_WINDOW_STATE_MAXIMIZED) != 0) {
    state->awaits_maximized = FALSE;
  }
  // Only the size it goes back to.
  const int chosen_by_desktop =
      GDK_WINDOW_STATE_MAXIMIZED | GDK_WINDOW_STATE_FULLSCREEN |
      GDK_WINDOW_STATE_TILED | GDK_WINDOW_STATE_TOP_TILED |
      GDK_WINDOW_STATE_RIGHT_TILED | GDK_WINDOW_STATE_BOTTOM_TILED |
      GDK_WINDOW_STATE_LEFT_TILED;
  if (!state->awaits_maximized && (now & chosen_by_desktop) == 0) {
    gtk_window_get_size(GTK_WINDOW(widget), &state->width, &state->height);
  }
}

static gboolean on_window_state_event(GtkWidget* widget,
                                      GdkEventWindowState* event,
                                      gpointer user_data) {
  WindowState* state = static_cast<WindowState*>(user_data);
  state->is_maximized =
      (event->new_window_state & GDK_WINDOW_STATE_MAXIMIZED) != 0;
  return FALSE;
}

static void on_destroy(GtkWidget* widget, gpointer user_data) {
  save(static_cast<WindowState*>(user_data));
}

void window_state_remember(GtkWindow* window, gint width, gint height) {
  WindowState* state = g_new0(WindowState, 1);
  state->width = width;
  state->height = height;
  load(state);
  // Belongs to the window from here on.
  g_object_set_data_full(G_OBJECT(window), "authpass-window-state", state,
                         g_free);

  gtk_window_set_default_size(window, state->width, state->height);
  if (state->is_maximized) {
    state->awaits_maximized = TRUE;
    gtk_window_maximize(window);
  }

  g_signal_connect(window, "size-allocate", G_CALLBACK(on_size_allocate),
                   state);
  g_signal_connect(window, "window-state-event",
                   G_CALLBACK(on_window_state_event), state);
  g_signal_connect(window, "destroy", G_CALLBACK(on_destroy), state);
}
