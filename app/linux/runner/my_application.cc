#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  FlMethodChannel* drop_channel;
};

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
static void first_frame_cb(MyApplication* self, FlView* view) {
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

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  gtk_window_set_default_size(window, 1280, 720);

  // If you want to use a header bar, uncomment the following lines.
  // Header bars are commonly used in GNOME based desktop environments and
  // allow additional widgets to be added to the title bar.
  // See https://docs.gtk.org/gtk3/class.HeaderBar.html
  // GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  // gtk_widget_show(GTK_WIDGET(header_bar));
  // gtk_header_bar_set_show_close_button(header_bar, TRUE);
  // gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

  gtk_window_set_title(window, localized_app_title());

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_enable_impeller(project, should_enable_impeller());
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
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

  g_autoptr(FlStandardMethodCodec) drop_codec = fl_standard_method_codec_new();
  self->drop_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "lekis/drop", FL_METHOD_CODEC(drop_codec));
  static GtkTargetEntry drop_targets[] = {
      {const_cast<gchar*>("text/uri-list"), 0, 0},
  };
  gtk_drag_dest_set(GTK_WIDGET(view), GTK_DEST_DEFAULT_ALL, drop_targets, 1,
                    GDK_ACTION_COPY);
  g_signal_connect(view, "drag-data-received",
                   G_CALLBACK(on_drag_data_received), self);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
