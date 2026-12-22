#include "plugin/webview_all_linux_plugin_private.h"

namespace {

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

FlView *find_flutter_view(GtkWidget *widget, gint64 view_id) {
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

FlView *flutter_view_for(WebviewAllLinuxPlugin *self, gint64 view_id) {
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

}  // namespace

GtkWidget *flutter_view_surface(WebviewAllLinuxPlugin *self, gint64 view_id) {
  FlView *view = flutter_view_for(self, view_id);
  return view != nullptr ? find_flutter_input_widget(GTK_WIDGET(view)) : nullptr;
}
