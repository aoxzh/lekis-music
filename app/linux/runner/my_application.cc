#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <gio/gio.h>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GtkWindow* window;
  FlView* view;
  FlMethodChannel* drop_channel;
  FlMethodChannel* open_audio_channel;
  FlMethodChannel* window_channel;
  GtkCssProvider* window_css_provider;
  GPtrArray* pending_open_files;
  gboolean open_audio_dart_ready;
  gboolean integrated_chrome;
};

static void present_existing_window(MyApplication* self) {
  if (self->window == nullptr) {
    return;
  }
  gtk_widget_show(GTK_WIDGET(self->window));
  gtk_window_deiconify(self->window);
  gtk_window_present(self->window);
}

static void deliver_open_audio_paths(MyApplication* self, GPtrArray* paths) {
  if (paths == nullptr || paths->len == 0) {
    return;
  }
  if (self->open_audio_dart_ready && self->open_audio_channel != nullptr) {
    g_autoptr(FlValue) list = fl_value_new_list();
    for (guint i = 0; i < paths->len; ++i) {
      const gchar* path = static_cast<const gchar*>(g_ptr_array_index(paths, i));
      if (path != nullptr && path[0] != '\0') {
        fl_value_append_take(list, fl_value_new_string(path));
      }
    }
    if (fl_value_get_length(list) > 0) {
      fl_method_channel_invoke_method(self->open_audio_channel,
                                      "onOpenAudioFiles", list, nullptr,
                                      nullptr, nullptr);
    }
    return;
  }
  if (self->pending_open_files == nullptr) {
    self->pending_open_files = g_ptr_array_new_with_free_func(g_free);
  }
  for (guint i = 0; i < paths->len; ++i) {
    const gchar* path = static_cast<const gchar*>(g_ptr_array_index(paths, i));
    if (path != nullptr && path[0] != '\0') {
      g_ptr_array_add(self->pending_open_files, g_strdup(path));
    }
  }
}

static void open_audio_method_call_cb(FlMethodChannel* /*channel*/,
                                      FlMethodCall* method_call,
                                      gpointer user_data) {
  auto* self = MY_APPLICATION(user_data);
  const gchar* method = fl_method_call_get_name(method_call);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (g_strcmp0(method, "getInitialFiles") == 0) {
    self->open_audio_dart_ready = TRUE;
    g_autoptr(FlValue) list = fl_value_new_list();
    if (self->pending_open_files != nullptr) {
      for (guint i = 0; i < self->pending_open_files->len; ++i) {
        const gchar* path = static_cast<const gchar*>(
            g_ptr_array_index(self->pending_open_files, i));
        if (path != nullptr && path[0] != '\0') {
          fl_value_append_take(list, fl_value_new_string(path));
        }
      }
      g_ptr_array_set_size(self->pending_open_files, 0);
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(list));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(method_call, response, nullptr);
}

static gboolean is_tiling_desktop_token(const gchar* token) {
  static const char* const kTilingWms[] = {
      "i3",         "sway",      "hyprland", "bspwm",    "dwm",
      "awesome",    "river",     "qtile",    "xmonad",   "herbstluftwm",
      "leftwm",     "niri",      "ratpoison", "spectrwm",
  };
  for (gsize i = 0; i < G_N_ELEMENTS(kTilingWms); ++i) {
    if (g_strcmp0(token, kTilingWms[i]) == 0) {
      return TRUE;
    }
  }
  return FALSE;
}

static gboolean env_is_truthy(const gchar* value) {
  if (value == nullptr) {
    return FALSE;
  }
  g_autofree gchar* trimmed = g_strdup(value);
  g_strstrip(trimmed);
  return g_ascii_strcasecmp(trimmed, "1") == 0 ||
         g_ascii_strcasecmp(trimmed, "true") == 0 ||
         g_ascii_strcasecmp(trimmed, "yes") == 0;
}

static gboolean env_is_falsy(const gchar* value) {
  if (value == nullptr) {
    return FALSE;
  }
  g_autofree gchar* trimmed = g_strdup(value);
  g_strstrip(trimmed);
  return g_ascii_strcasecmp(trimmed, "0") == 0 ||
         g_ascii_strcasecmp(trimmed, "false") == 0 ||
         g_ascii_strcasecmp(trimmed, "no") == 0;
}

// Decides whether to hide the native GTK titlebar in favor of Lekis's
// integrated Flutter desktop chrome. Mirrors
// `shouldUseLinuxIntegratedChrome()` in `linux_window_chrome.dart`.
static gboolean should_use_integrated_chrome() {
  if (env_is_truthy(g_getenv("LEKIS_NATIVE_TITLEBAR"))) {
    return FALSE;
  }
  const gchar* csd_override = g_getenv("LEKIS_LINUX_CSD");
  if (env_is_falsy(csd_override)) {
    return FALSE;
  }
  if (env_is_truthy(csd_override)) {
    return TRUE;
  }

  static const char* const kTilingEnvVars[] = {
      "SWAYSOCK",
      "HYPRLAND_INSTANCE_SIGNATURE",
      "I3SOCK",
  };
  for (gsize i = 0; i < G_N_ELEMENTS(kTilingEnvVars); ++i) {
    const gchar* v = g_getenv(kTilingEnvVars[i]);
    if (v != nullptr && v[0] != '\0') {
      return FALSE;
    }
  }

  static const char* const kDesktopEnvVars[] = {
      "XDG_CURRENT_DESKTOP",
      "XDG_SESSION_DESKTOP",
      "DESKTOP_SESSION",
  };
  for (gsize i = 0; i < G_N_ELEMENTS(kDesktopEnvVars); ++i) {
    const gchar* raw = g_getenv(kDesktopEnvVars[i]);
    if (raw == nullptr || raw[0] == '\0') {
      continue;
    }
    gchar** parts = g_strsplit(raw, ":", -1);
    gboolean is_tiling = FALSE;
    for (int j = 0; parts != nullptr && parts[j] != nullptr; ++j) {
      g_autofree gchar* lowered = g_ascii_strdown(parts[j], -1);
      g_strstrip(lowered);
      if (is_tiling_desktop_token(lowered)) {
        is_tiling = TRUE;
        break;
      }
    }
    g_strfreev(parts);
    if (is_tiling) {
      return FALSE;
    }
  }
  return TRUE;
}

// Keeps the GTK window background, Flutter view clear color, and native GTK
// theme preference aligned with Lekis's Moonlit-Indigo palette to eliminate
// white startup flashes and jarring light-mode native dialogs/chrome.
static void apply_window_appearance(MyApplication* self, gboolean dark) {
  GtkSettings* settings = gtk_settings_get_default();
  if (settings != nullptr) {
    g_object_set(G_OBJECT(settings), "gtk-application-prefer-dark-theme",
                 dark ? TRUE : FALSE, nullptr);
  }

  const gchar* bg_hex = dark ? "#08070F" : "#F8F7FC";
  if (self->view != nullptr) {
    GdkRGBA background_color;
    gdk_rgba_parse(&background_color, bg_hex);
    fl_view_set_background_color(self->view, &background_color);
  }

  if (self->window != nullptr) {
    if (self->window_css_provider == nullptr) {
      self->window_css_provider = gtk_css_provider_new();
      gtk_style_context_add_provider(
          gtk_widget_get_style_context(GTK_WIDGET(self->window)),
          GTK_STYLE_PROVIDER(self->window_css_provider),
          GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
    }
    g_autofree gchar* css =
        g_strdup_printf("window { background-color: %s; }", bg_hex);
    gtk_css_provider_load_from_data(self->window_css_provider, css, -1,
                                    nullptr);
  }
}

static gboolean bus_name_has_owner(GDBusConnection* bus, const gchar* name) {
  g_autoptr(GError) error = nullptr;
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      bus, "org.freedesktop.DBus", "/org/freedesktop/DBus",
      "org.freedesktop.DBus", "NameHasOwner", g_variant_new("(s)", name),
      G_VARIANT_TYPE("(b)"), G_DBUS_CALL_FLAGS_NONE, 200, nullptr, &error);
  if (reply == nullptr) {
    return FALSE;
  }
  gboolean has_owner = FALSE;
  g_variant_get(reply, "(b)", &has_owner);
  return has_owner;
}

static gboolean status_notifier_watcher_has_host(GDBusConnection* bus,
                                                 const gchar* watcher) {
  if (!bus_name_has_owner(bus, watcher)) {
    return FALSE;
  }
  g_autoptr(GError) error = nullptr;
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      bus, watcher, "/StatusNotifierWatcher",
      "org.freedesktop.DBus.Properties", "Get",
      g_variant_new("(ss)", watcher, "IsStatusNotifierHostRegistered"),
      G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NONE, 200, nullptr, &error);
  if (reply == nullptr) {
    // Minimal watchers may omit IsStatusNotifierHostRegistered.
    return TRUE;
  }
  g_autoptr(GVariant) boxed = nullptr;
  g_variant_get(reply, "(v)", &boxed);
  if (boxed != nullptr &&
      g_variant_is_of_type(boxed, G_VARIANT_TYPE_BOOLEAN)) {
    return g_variant_get_boolean(boxed);
  }
  return TRUE;
}

static gboolean has_status_notifier_watcher() {
  g_autoptr(GError) error = nullptr;
  g_autoptr(GDBusConnection) bus =
      g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, &error);
  if (bus == nullptr) {
    return FALSE;
  }
  return status_notifier_watcher_has_host(bus,
                                          "org.kde.StatusNotifierWatcher") ||
         status_notifier_watcher_has_host(
             bus, "com.canonical.StatusNotifierWatcher");
}

static void window_method_call_cb(FlMethodChannel* /*channel*/,
                                  FlMethodCall* method_call,
                                  gpointer user_data) {
  auto* self = MY_APPLICATION(user_data);
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);
  g_autoptr(FlMethodResponse) response = nullptr;

  if (g_strcmp0(method, "setWindowTitle") == 0) {
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_STRING) {
      const gchar* title = fl_value_get_string(args);
      if (title != nullptr && title[0] != '\0' && self->window != nullptr) {
        gtk_window_set_title(self->window, title);
      }
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "setDarkCaption") == 0) {
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_BOOL) {
      apply_window_appearance(self, fl_value_get_bool(args) ? TRUE : FALSE);
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "isIntegratedChrome") == 0) {
    g_autoptr(FlValue) result =
        fl_value_new_bool(self->integrated_chrome != FALSE);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (g_strcmp0(method, "isStatusNotifierAvailable") == 0) {
    g_autoptr(FlValue) result =
        fl_value_new_bool(has_status_notifier_watcher() != FALSE);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (g_strcmp0(method, "closeWindow") == 0) {
    if (self->window != nullptr) {
      gtk_window_close(self->window);
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(method_call, response, nullptr);
}

static void on_window_destroy(GtkWidget* /*widget*/, gpointer user_data) {
  auto* self = MY_APPLICATION(user_data);
  self->window = nullptr;
  self->view = nullptr;
  self->open_audio_dart_ready = FALSE;
  g_clear_object(&self->drop_channel);
  g_clear_object(&self->open_audio_channel);
  g_clear_object(&self->window_channel);
  g_clear_object(&self->window_css_provider);
}

static void on_drag_data_received(GtkWidget* /*widget*/,
                                  GdkDragContext* context,
                                  gint /*x*/,
                                  gint /*y*/,
                                  GtkSelectionData* selection_data,
                                  guint /*info*/,
                                  guint time,
                                  gpointer user_data) {
  auto* self = MY_APPLICATION(user_data);
  gboolean success = FALSE;
  if (self->drop_channel != nullptr && selection_data != nullptr) {
    gchar** uris = gtk_selection_data_get_uris(selection_data);
    if (uris != nullptr) {
      g_autoptr(FlValue) list = fl_value_new_list();
      for (int i = 0; uris[i] != nullptr; ++i) {
        g_autofree gchar* path = g_filename_from_uri(uris[i], nullptr, nullptr);
        if (path != nullptr && path[0] != '\0') {
          fl_value_append_take(list, fl_value_new_string(path));
        }
      }
      g_strfreev(uris);
      if (fl_value_get_length(list) > 0) {
        fl_method_channel_invoke_method(self->drop_channel, "onFilesDropped",
                                        list, nullptr, nullptr, nullptr);
        success = TRUE;
      }
    }
  }
  gtk_drag_finish(context, success, FALSE, time);
}

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* /*self*/, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Workaround for upstream Flutter 3.50 Linux/Wayland mixed-DPI bug
// (flutter/flutter#196476): FlViewRendererSubsurface caches the Wayland
// buffer scale once on subsurface creation and does not update it on
// notify::scale-factor, causing content to render at 1/4 window area on an
// external monitor with a different scale. Re-realizing the internal renderer
// recreates the subsurface at the current scale while blocking FlView's own
// "realize" handler so the engine is not started a second time. No-op on X11
// or non-subsurface renderers.
static void find_subsurface_renderer(GtkWidget* widget, gpointer found) {
  auto** target = static_cast<GtkWidget**>(found);
  if (*target != nullptr) {
    return;
  }
  if (g_strcmp0(G_OBJECT_TYPE_NAME(widget), "FlViewRendererSubsurface") == 0) {
    *target = widget;
  } else if (GTK_IS_CONTAINER(widget)) {
    gtk_container_forall(GTK_CONTAINER(widget), find_subsurface_renderer,
                         found);
  }
}

static void view_scale_changed_cb(GObject* view,
                                  GParamSpec* /*pspec*/,
                                  gpointer /*user_data*/) {
  GtkWidget* renderer = nullptr;
  find_subsurface_renderer(GTK_WIDGET(view), &renderer);
  if (renderer == nullptr || !gtk_widget_get_realized(renderer)) {
    return;
  }
  const GSignalMatchType match =
      static_cast<GSignalMatchType>(G_SIGNAL_MATCH_ID | G_SIGNAL_MATCH_DATA);
  const guint realize = g_signal_lookup("realize", GTK_TYPE_WIDGET);
  const gboolean mapped = gtk_widget_get_mapped(renderer);
  g_signal_handlers_block_matched(renderer, match, realize, 0, nullptr, nullptr,
                                  view);
  gtk_widget_unrealize(renderer);
  gtk_widget_realize(renderer);
  g_signal_handlers_unblock_matched(renderer, match, realize, 0, nullptr,
                                    nullptr, view);
  if (mapped) {
    gtk_widget_map(renderer);
  }
}

// Picks the initial window title from the desktop locale so Chinese desktops
// see "月兔音乐" and English / other desktops see "Lekis Music".
static const char* localized_app_title() {
  const char* const* langs = g_get_language_names();
  if (langs != nullptr) {
    for (int i = 0; langs[i] != nullptr; ++i) {
      if (g_str_has_prefix(langs[i], "zh")) {
        return "月兔音乐";
      }
      if (g_str_has_prefix(langs[i], "en")) {
        return "Lekis Music";
      }
    }
  }
  return "Lekis Music";
}

// Impeller's OpenGLESSDF backend segfaults under software rendering (Mesa
// llvmpipe / Xvfb / headless sandboxes). Fall back to Skia when software
// rendering is active or no hardware GPU render node is available, while
// keeping Impeller enabled on hardware-accelerated Linux desktops.
static gboolean should_enable_impeller() {
  const char* force_disable = g_getenv("LEKIS_DISABLE_IMPELLER");
  if (force_disable != nullptr && g_strcmp0(force_disable, "1") == 0) {
    return FALSE;
  }
  const char* sw = g_getenv("LIBGL_ALWAYS_SOFTWARE");
  if (sw != nullptr && g_strcmp0(sw, "0") != 0 && sw[0] != '\0') {
    return FALSE;
  }
  if (g_file_test("/dev/nvidia0", G_FILE_TEST_EXISTS)) {
    return TRUE;
  }
  GDir* dri = g_dir_open("/dev/dri", 0, nullptr);
  if (dri == nullptr) {
    return FALSE;
  }
  gboolean has_render_node = FALSE;
  const char* entry = nullptr;
  while ((entry = g_dir_read_name(dri)) != nullptr) {
    if (g_str_has_prefix(entry, "renderD")) {
      has_render_node = TRUE;
      break;
    }
  }
  g_dir_close(dri);
  return has_render_node;
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  if (self->window != nullptr) {
    present_existing_window(self);
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;
  g_signal_connect(window, "destroy", G_CALLBACK(on_window_destroy), self);
  gtk_window_set_default_size(window, 1280, 720);
  gtk_window_set_title(window, localized_app_title());
  self->integrated_chrome = should_use_integrated_chrome();
  if (self->integrated_chrome) {
    gtk_window_set_decorated(window, FALSE);
  }

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_enable_impeller(project, should_enable_impeller());
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  self->view = view;
  apply_window_appearance(self, TRUE);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  g_signal_connect_after(view, "notify::scale-factor",
                         G_CALLBACK(view_scale_changed_cb), nullptr);

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  FlBinaryMessenger* messenger =
      fl_engine_get_binary_messenger(fl_view_get_engine(view));

  g_autoptr(FlStandardMethodCodec) drop_codec = fl_standard_method_codec_new();
  self->drop_channel = fl_method_channel_new(
      messenger, "lekis/drop", FL_METHOD_CODEC(drop_codec));

  g_autoptr(FlStandardMethodCodec) open_codec = fl_standard_method_codec_new();
  self->open_audio_channel = fl_method_channel_new(
      messenger, "dev.lekis/open_audio", FL_METHOD_CODEC(open_codec));
  fl_method_channel_set_method_call_handler(
      self->open_audio_channel, open_audio_method_call_cb, self, nullptr);

  g_autoptr(FlStandardMethodCodec) window_codec =
      fl_standard_method_codec_new();
  self->window_channel = fl_method_channel_new(
      messenger, "lekis/window", FL_METHOD_CODEC(window_codec));
  fl_method_channel_set_method_call_handler(
      self->window_channel, window_method_call_cb, self, nullptr);

  static GtkTargetEntry drop_targets[] = {
      {const_cast<gchar*>("text/uri-list"), 0, 0},
  };
  gtk_drag_dest_set(GTK_WIDGET(view), GTK_DEST_DEFAULT_ALL, drop_targets, 1,
                    GDK_ACTION_COPY);
  g_signal_connect(view, "drag-data-received",
                   G_CALLBACK(on_drag_data_received), self);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::open (desktop file-manager / D-Bus Open activation).
static void my_application_open(GApplication* application,
                                GFile** files,
                                gint n_files,
                                const gchar* /*hint*/) {
  MyApplication* self = MY_APPLICATION(application);
  g_autoptr(GPtrArray) paths = g_ptr_array_new_with_free_func(g_free);
  for (gint i = 0; i < n_files; ++i) {
    if (files[i] == nullptr) continue;
    gchar* path = g_file_get_path(files[i]);
    if (path != nullptr && path[0] != '\0') {
      g_ptr_array_add(paths, path);
    } else {
      g_free(path);
    }
  }
  if (self->window == nullptr) {
    my_application_activate(application);
  } else {
    present_existing_window(self);
  }
  deliver_open_audio_paths(self, paths);
}

// Implements GApplication::command_line (primary and remote single-instance launches).
static gint my_application_command_line(
    GApplication* application,
    GApplicationCommandLine* command_line) {
  MyApplication* self = MY_APPLICATION(application);
  gint argc = 0;
  gchar** argv = g_application_command_line_get_arguments(command_line, &argc);

  g_autoptr(GPtrArray) open_paths = g_ptr_array_new_with_free_func(g_free);
  for (gint i = 1; i < argc; ++i) {
    const gchar* arg = argv[i];
    if (arg == nullptr || arg[0] == '\0' || arg[0] == '-') {
      continue;
    }
    g_autoptr(GFile) file =
        g_application_command_line_create_file_for_arg(command_line, arg);
    gchar* path = (file != nullptr) ? g_file_get_path(file) : nullptr;
    if (path != nullptr && path[0] != '\0') {
      g_ptr_array_add(open_paths, path);
    } else {
      g_free(path);
      g_ptr_array_add(open_paths, g_strdup(arg));
    }
  }

  if (self->window == nullptr) {
    g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
    if (argc > 1) {
      self->dart_entrypoint_arguments = g_strdupv(argv + 1);
    }
    my_application_activate(application);
  } else {
    present_existing_window(self);
  }
  deliver_open_audio_paths(self, open_paths);

  g_strfreev(argv);
  return 0;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_pointer(&self->pending_open_files, g_ptr_array_unref);
  g_clear_object(&self->drop_channel);
  g_clear_object(&self->open_audio_channel);
  g_clear_object(&self->window_channel);
  g_clear_object(&self->window_css_provider);
  self->view = nullptr;
  self->window = nullptr;
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->open = my_application_open;
  G_APPLICATION_CLASS(klass)->command_line = my_application_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {
  self->pending_open_files = g_ptr_array_new_with_free_func(g_free);
}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(
      my_application_get_type(), "application-id", APPLICATION_ID, "flags",
      static_cast<GApplicationFlags>(G_APPLICATION_HANDLES_COMMAND_LINE |
                                     G_APPLICATION_HANDLES_OPEN),
      nullptr));
}
