#include "plugin/webview_all_linux_plugin_private.h"

#include <cstring>

namespace {

constexpr const gchar* kFlutterViewOverlayKey = "webview_all_linux_overlay";
constexpr const gchar *kFlutterInputWidgetKey =
    "webview_all_linux_flutter_input_widget";

GtkWidget *find_flutter_input_widget(GtkWidget *widget) {
  if (widget == nullptr) {
    return nullptr;
  }
  if (GTK_IS_EVENT_BOX(widget)) {
    return widget;
  }
  if (!GTK_IS_CONTAINER(widget)) {
    return nullptr;
  }

  GList *children = gtk_container_get_children(GTK_CONTAINER(widget));
  GtkWidget *result = nullptr;
  for (GList *item = children; item != nullptr && result == nullptr;
       item = item->next) {
    result = find_flutter_input_widget(GTK_WIDGET(item->data));
  }
  g_list_free(children);
  return result;
}

// Flutter registers Linux plugins after the runner realizes FlView. Reparenting
// FlView at that point destroys the GL surface used by the engine. Install the
// overlay inside FlView when the runner first parents it instead, which happens
// before realization in the standard Flutter runner.
gboolean flutter_view_parent_set_emission_hook(
    GSignalInvocationHint*,
    guint parameter_count,
    const GValue* parameters,
    gpointer) {
  if (parameter_count == 0) {
    return TRUE;
  }

  GObject* instance = G_OBJECT(g_value_get_object(&parameters[0]));
  if (instance == nullptr || !FL_IS_VIEW(instance)) {
    return TRUE;
  }

  GtkWidget* view_widget = GTK_WIDGET(instance);
  GtkWidget* parent = gtk_widget_get_parent(view_widget);
  if (parent != nullptr && GTK_IS_OVERLAY(parent)) {
    // Preserve runners that already wrap FlView in a GtkOverlay. The plugin
    // registration path will detect and reuse this parent.
    return TRUE;
  }
  if (g_object_get_data(instance, kFlutterViewOverlayKey) != nullptr) {
    return TRUE;
  }
  if (gtk_widget_get_realized(view_widget)) {
    g_warning(
        "webview_all_linux could not install its GtkOverlay before FlView "
        "was realized.");
    return TRUE;
  }

  GList* children = gtk_container_get_children(GTK_CONTAINER(view_widget));
  if (children == nullptr || children->next != nullptr) {
    g_warning(
        "webview_all_linux expected an unrealized FlView with one child.");
    g_list_free(children);
    return TRUE;
  }

  GtkWidget* flutter_content = GTK_WIDGET(children->data);
  g_object_ref(flutter_content);
  gtk_container_remove(GTK_CONTAINER(view_widget), flutter_content);

  GtkWidget* overlay = gtk_overlay_new();
  gtk_widget_set_hexpand(overlay, TRUE);
  gtk_widget_set_vexpand(overlay, TRUE);
  gtk_container_add(GTK_CONTAINER(overlay), flutter_content);
  gtk_container_add(GTK_CONTAINER(view_widget), overlay);
  gtk_widget_show(overlay);
  g_object_set_data_full(instance, kFlutterViewOverlayKey,
                         g_object_ref(overlay), g_object_unref);
  g_object_set_data_full(instance, kFlutterInputWidgetKey,
                         g_object_ref(flutter_content), g_object_unref);

  g_object_unref(flutter_content);
  g_list_free(children);
  return TRUE;
}

__attribute__((constructor)) void install_flutter_view_overlay_hook() {
  gpointer widget_class = g_type_class_ref(GTK_TYPE_WIDGET);
  const guint signal_id = g_signal_lookup("parent-set", GTK_TYPE_WIDGET);
  if (signal_id != 0) {
    g_signal_add_emission_hook(signal_id, 0,
                               flutter_view_parent_set_emission_hook, nullptr,
                               nullptr);
  }
  g_type_class_unref(widget_class);
}

}  // namespace

static void update_host_input_region(LinuxViewHost *host);

static gboolean update_host_input_region_idle_cb(gpointer user_data) {
  LinuxViewHost *host = static_cast<LinuxViewHost *>(user_data);
  host->input_region_update_source_id = 0;
  update_host_input_region(host);
  return G_SOURCE_REMOVE;
}

static void schedule_host_input_region_update(LinuxViewHost *host) {
  if (host == nullptr || host->plugin->disposing ||
      host->input_region_update_source_id != 0) {
    return;
  }
  host->input_region_update_source_id = g_idle_add_full(
      G_PRIORITY_DEFAULT_IDLE, update_host_input_region_idle_cb, host,
      nullptr);
}

static void flutter_view_size_allocate_cb(GtkWidget* widget,
                                          GtkAllocation* allocation,
                                          gpointer user_data) {
  schedule_host_input_region_update(static_cast<LinuxViewHost *>(user_data));
}

static void flutter_view_layout_changed_cb(GtkWidget *widget,
                                           gpointer user_data) {
  schedule_host_input_region_update(static_cast<LinuxViewHost *>(user_data));
}

static gboolean overlay_get_child_position_cb(GtkOverlay *overlay,
                                              GtkWidget *widget,
                                              GtkAllocation *allocation,
                                              gpointer user_data) {
  LinuxWebView *webview = static_cast<LinuxWebView *>(
      g_object_get_data(G_OBJECT(widget), kLinuxWebViewInstanceKey));
  LinuxViewHost *host = static_cast<LinuxViewHost *>(user_data);
  if (webview == nullptr || webview->host != host) {
    return FALSE;
  }

  gint clip_x = webview->clip_x;
  gint clip_y = webview->clip_y;
  if (host->flutter_view != nullptr &&
      gtk_widget_get_parent(host->flutter_view) == GTK_WIDGET(overlay)) {
    GtkAllocation flutter_view_allocation;
    gtk_widget_get_allocation(host->flutter_view, &flutter_view_allocation);
    clip_x = static_cast<gint>(
        CLAMP(static_cast<gint64>(clip_x) + flutter_view_allocation.x,
              static_cast<gint64>(G_MININT), static_cast<gint64>(G_MAXINT)));
    clip_y = static_cast<gint>(
        CLAMP(static_cast<gint64>(clip_y) + flutter_view_allocation.y,
              static_cast<gint64>(G_MININT), static_cast<gint64>(G_MAXINT)));
  }

  allocation->x = clip_x;
  allocation->y = clip_y;
  allocation->width = webview->clip_width;
  allocation->height = webview->clip_height;
  return TRUE;
}

static void restore_host_input_region(LinuxViewHost *host) {
  if (host->flutter_input_widget == nullptr ||
      !gtk_widget_get_realized(host->flutter_input_widget) ||
      !gtk_widget_get_has_window(host->flutter_input_widget)) {
    return;
  }
  gtk_widget_input_shape_combine_region(host->flutter_input_widget, nullptr);
}

template <typename WidgetType>
static void clear_weak_widget_pointer(WidgetType **widget, gpointer data) {
  if (*widget == nullptr) {
    return;
  }
  g_signal_handlers_disconnect_by_data(*widget, data);
  g_object_remove_weak_pointer(G_OBJECT(*widget),
                               reinterpret_cast<gpointer *>(widget));
  *widget = nullptr;
}

// Forgets [host]: its WebViews are shown again only once a frame names a view.
static void free_view_host(LinuxViewHost *host) {
  if (host->input_region_update_source_id != 0) {
    g_source_remove(host->input_region_update_source_id);
    host->input_region_update_source_id = 0;
  }
  restore_host_input_region(host);
  if (host->plugin->webviews != nullptr) {
    GHashTableIter iter;
    gpointer value = nullptr;
    g_hash_table_iter_init(&iter, host->plugin->webviews);
    while (g_hash_table_iter_next(&iter, nullptr, &value)) {
      LinuxWebView *webview = static_cast<LinuxWebView *>(value);
      if (webview == nullptr || webview->host != host) {
        continue;
      }
      // The view's window is going away while the WebView may still be shown in another one:
      // its widgets leave the view rather than be destroyed with it.
      GtkWidget *container = webview->clip_container;
      if (container != nullptr && !webview->clip_container_orphaned &&
          gtk_widget_get_parent(container) != nullptr) {
        g_object_ref(container);
        gtk_container_remove(
            GTK_CONTAINER(gtk_widget_get_parent(container)), container);
        webview->clip_container_orphaned = TRUE;
      }
      webview->host = nullptr;
    }
  }
  clear_weak_widget_pointer(&host->flutter_input_widget, host);
  clear_weak_widget_pointer(&host->flutter_view, host);
  clear_weak_widget_pointer(&host->overlay, host);
  g_free(host);
}

static void overlay_destroy_cb(GtkWidget *widget, gpointer user_data) {
  LinuxViewHost *host = static_cast<LinuxViewHost *>(user_data);
  WebviewAllLinuxPlugin *self = host->plugin;
  GHashTableIter iter;
  gpointer value = nullptr;
  g_hash_table_iter_init(&iter, self->hosts);
  while (g_hash_table_iter_next(&iter, nullptr, &value)) {
    if (value == host) {
      g_hash_table_iter_remove(&iter);
      break;
    }
  }
  free_view_host(host);
}

static LinuxViewHost *attach_linux_webview_host(WebviewAllLinuxPlugin *self,
                                                GtkWidget *view_widget,
                                                GtkOverlay *overlay,
                                                GtkWidget *input_widget) {
  LinuxViewHost *host = g_new0(LinuxViewHost, 1);
  host->plugin = self;
  host->flutter_view = view_widget;
  host->overlay = overlay;
  host->flutter_input_widget = input_widget;
  if (host->flutter_input_widget == nullptr) {
    g_warning(
        "webview_all_linux could not locate Flutter's GTK input widget; "
        "native GtkOverlay routing will be used without changing any parent "
        "window input region.");
  }

  g_object_add_weak_pointer(G_OBJECT(host->flutter_view),
                            reinterpret_cast<gpointer *>(&host->flutter_view));
  g_object_add_weak_pointer(G_OBJECT(host->overlay),
                            reinterpret_cast<gpointer *>(&host->overlay));
  if (host->flutter_input_widget != nullptr) {
    g_object_add_weak_pointer(
        G_OBJECT(host->flutter_input_widget),
        reinterpret_cast<gpointer *>(&host->flutter_input_widget));
  }

  g_signal_connect(host->flutter_view, "size-allocate",
                   G_CALLBACK(flutter_view_size_allocate_cb), host);
  g_signal_connect(host->overlay, "size-allocate",
                   G_CALLBACK(flutter_view_size_allocate_cb), host);
  g_signal_connect(host->overlay, "get-child-position",
                   G_CALLBACK(overlay_get_child_position_cb), host);
  g_signal_connect(host->overlay, "destroy", G_CALLBACK(overlay_destroy_cb),
                   host);
  if (host->flutter_input_widget != nullptr) {
    g_signal_connect(host->flutter_input_widget, "size-allocate",
                     G_CALLBACK(flutter_view_size_allocate_cb), host);
    g_signal_connect(host->flutter_input_widget, "realize",
                     G_CALLBACK(flutter_view_layout_changed_cb), host);
    g_signal_connect(host->flutter_input_widget, "map",
                     G_CALLBACK(flutter_view_layout_changed_cb), host);
  }
  g_hash_table_insert(self->hosts, view_widget, host);
  schedule_host_input_region_update(host);
  return host;
}

static FlView *find_flutter_view(GtkWidget *widget, gint64 view_id) {
  if (FL_IS_VIEW(widget)) {
    return fl_view_get_id(FL_VIEW(widget)) == view_id ? FL_VIEW(widget)
                                                      : nullptr;
  }
  if (!GTK_IS_CONTAINER(widget)) {
    return nullptr;
  }
  GList *children = gtk_container_get_children(GTK_CONTAINER(widget));
  FlView *result = nullptr;
  for (GList *item = children; item != nullptr && result == nullptr;
       item = item->next) {
    result = find_flutter_view(GTK_WIDGET(item->data), view_id);
  }
  g_list_free(children);
  return result;
}

static FlView *flutter_view_for(WebviewAllLinuxPlugin *self, gint64 view_id) {
  FlView *registrar_view = fl_plugin_registrar_get_view(self->registrar);
  if (view_id < 0 || (registrar_view != nullptr &&
                      fl_view_get_id(registrar_view) == view_id)) {
    return registrar_view;
  }
  GList *toplevels = gtk_window_list_toplevels();
  FlView *result = nullptr;
  for (GList *item = toplevels; item != nullptr && result == nullptr;
       item = item->next) {
    result = find_flutter_view(GTK_WIDGET(item->data), view_id);
  }
  g_list_free(toplevels);
  return result;
}

LinuxViewHost *ensure_view_host(WebviewAllLinuxPlugin *self, gint64 view_id) {
  FlView *view = flutter_view_for(self, view_id);
  if (view == nullptr) {
    return nullptr;
  }
  GtkWidget *view_widget = GTK_WIDGET(view);
  LinuxViewHost *existing = static_cast<LinuxViewHost *>(
      g_hash_table_lookup(self->hosts, view_widget));
  if (existing != nullptr) {
    return existing;
  }

  GtkOverlay* installed_overlay = GTK_OVERLAY(
      g_object_get_data(G_OBJECT(view_widget), kFlutterViewOverlayKey));
  if (installed_overlay != nullptr) {
    GtkWidget *input_widget = GTK_WIDGET(
        g_object_get_data(G_OBJECT(view_widget), kFlutterInputWidgetKey));
    if (input_widget == nullptr) {
      input_widget = find_flutter_input_widget(view_widget);
    }
    return attach_linux_webview_host(self, view_widget, installed_overlay,
                                     input_widget);
  }

  GtkWidget* parent = gtk_widget_get_parent(view_widget);
  if (parent != nullptr && GTK_IS_OVERLAY(parent)) {
    return attach_linux_webview_host(self, view_widget, GTK_OVERLAY(parent),
                                     find_flutter_input_widget(view_widget));
  }

  g_warning(
      "webview_all_linux requires its automatic GtkOverlay to be installed "
      "before FlView is realized.");
  return nullptr;
}

static void update_host_input_region(LinuxViewHost *host) {
  WebviewAllLinuxPlugin *self = host->plugin;
  if (self->disposing || host->flutter_input_widget == nullptr ||
      host->overlay == nullptr) {
    return;
  }

  GtkWidget *input_widget = host->flutter_input_widget;
  if (!gtk_widget_get_realized(input_widget) ||
      !gtk_widget_get_has_window(input_widget) ||
      gtk_widget_get_window(input_widget) == nullptr) {
    return;
  }
  const gint width = gtk_widget_get_allocated_width(input_widget);
  const gint height = gtk_widget_get_allocated_height(input_widget);
  if (width <= 0 || height <= 0) {
    return;
  }

  cairo_rectangle_int_t full_rect = {0, 0, width, height};
  cairo_region_t* region = cairo_region_create_rectangle(&full_rect);

  GHashTableIter iter;
  gpointer key = nullptr;
  gpointer value = nullptr;
  gboolean has_visible_webview = FALSE;
  g_hash_table_iter_init(&iter, self->webviews);
  while (g_hash_table_iter_next(&iter, &key, &value)) {
    LinuxWebView* webview = static_cast<LinuxWebView*>(value);
    if (webview == nullptr || webview->host != host || !webview->visible ||
        webview->clip_width <= 0 || webview->clip_height <= 0 ||
        webview->clip_container == nullptr ||
        !gtk_widget_get_mapped(webview->clip_container)) {
      continue;
    }

    // Flutter reports geometry in the logical coordinate space used by its
    // input surface. Using the stored clip also avoids punching an input hole
    // for the hidden portion of WebKit's full layout allocation.
    const gint translated_x = webview->clip_x;
    const gint translated_y = webview->clip_y;

    const gint clip_width = webview->clip_width;
    const gint clip_height = webview->clip_height;
    const gint left = MAX(0, translated_x);
    const gint top = MAX(0, translated_y);
    const gint64 translated_right =
        static_cast<gint64>(translated_x) + clip_width;
    const gint64 translated_bottom =
        static_cast<gint64>(translated_y) + clip_height;
    const gint right =
        static_cast<gint>(MIN(static_cast<gint64>(width), translated_right));
    const gint bottom =
        static_cast<gint>(MIN(static_cast<gint64>(height), translated_bottom));
    if (right <= left || bottom <= top) {
      continue;
    }

    cairo_rectangle_int_t webview_rect = {left, top, right - left,
                                          bottom - top};
    cairo_region_subtract_rectangle(region, &webview_rect);
    has_visible_webview = TRUE;
  }

  // Only the Flutter event surface is shaped. Shaping FlView's parent window
  // creates a hole in the entire application and can send clicks to another
  // application instead of the WebKit overlay.
  gtk_widget_input_shape_combine_region(input_widget,
                                        has_visible_webview ? region : nullptr);
  cairo_region_destroy(region);
}

void schedule_flutter_view_input_region_update(WebviewAllLinuxPlugin *self) {
  if (self == nullptr || self->disposing || self->hosts == nullptr) {
    return;
  }
  GHashTableIter iter;
  gpointer value = nullptr;
  g_hash_table_iter_init(&iter, self->hosts);
  while (g_hash_table_iter_next(&iter, nullptr, &value)) {
    schedule_host_input_region_update(static_cast<LinuxViewHost *>(value));
  }
}

void detach_linux_webview_host(WebviewAllLinuxPlugin *self) {
  if (self == nullptr || self->hosts == nullptr) {
    return;
  }
  GHashTableIter iter;
  gpointer value = nullptr;
  g_hash_table_iter_init(&iter, self->hosts);
  while (g_hash_table_iter_next(&iter, nullptr, &value)) {
    g_hash_table_iter_remove(&iter);
    free_view_host(static_cast<LinuxViewHost *>(value));
  }
}

void release_linux_webview_focus(LinuxWebView *webview) {
  if (webview == nullptr || webview->web_view == nullptr ||
      webview->host == nullptr || webview->host->flutter_view == nullptr) {
    return;
  }
  GtkWidget *webview_widget = GTK_WIDGET(webview->web_view);
  GtkWidget *toplevel = gtk_widget_get_toplevel(webview_widget);
  if (toplevel == nullptr || !GTK_IS_WINDOW(toplevel)) {
    return;
  }
  GtkWidget *focus = gtk_window_get_focus(GTK_WINDOW(toplevel));
  if (focus == webview_widget ||
      (focus != nullptr && gtk_widget_is_ancestor(focus, webview_widget))) {
    gtk_widget_grab_focus(webview->host->flutter_view);
  }
}
