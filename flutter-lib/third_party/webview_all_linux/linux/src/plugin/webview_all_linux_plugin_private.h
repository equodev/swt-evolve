#ifndef WEBVIEW_ALL_LINUX_PLUGIN_PRIVATE_H_
#define WEBVIEW_ALL_LINUX_PLUGIN_PRIVATE_H_

#include "webview_all_linux/webview_all_linux_plugin.h"

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>
#include <webkit2/webkit2.h>

constexpr const gchar *kLinuxWebViewInstanceKey = "webview_all_linux_instance";

class DownloadPolicy;

// One Flutter view the WebViews of the engine can be shown in: each window of a multi-view engine
// is a view of its own, with its own overlay and input surface.
typedef struct {
  WebviewAllLinuxPlugin *plugin;
  GtkWidget *flutter_view;
  GtkOverlay *overlay;
  GtkWidget *flutter_input_widget;
  guint input_region_update_source_id;
} LinuxViewHost;

struct _WebviewAllLinuxPlugin {
  GObject parent_instance;

  FlPluginRegistrar *registrar;
  FlMethodChannel *root_channel;
  // FlView widget -> LinuxViewHost.
  GHashTable *hosts;
  GHashTable *webviews;
  gint next_webview_id;
  gboolean disposing;
};

typedef struct {
  WebviewAllLinuxPlugin *plugin;
  // The view the WebView is shown in; null until its first frame.
  LinuxViewHost *host;
  gint id;
  WebKitUserContentManager *content_manager;
  WebKitWebView *web_view;
  GtkWidget *clip_container;
  // Whether clip_container is out of any view, held by a reference of its own.
  gboolean clip_container_orphaned;
  FlMethodChannel *method_channel;
  FlEventChannel *event_channel;
  gboolean event_listening;
  GHashTable *pending_nav_decisions;
  GHashTable *pending_auth_requests;
  GHashTable *pending_permission_requests;
  GHashTable *pending_script_dialogs;
  GHashTable *pending_tls_errors;
  GHashTable *pending_request_timeouts;
  GHashTable *js_channel_signal_ids;
  GHashTable *js_channels;
  GHashTable *user_scripts;
  GPtrArray *user_script_order;
  gint next_request_id;
  gboolean console_enabled;
  gboolean scroll_enabled;
  gboolean java_script_alert_dialog_enabled;
  gboolean java_script_confirm_dialog_enabled;
  gboolean java_script_prompt_dialog_enabled;
  gboolean vertical_scrollbar_enabled;
  gboolean horizontal_scrollbar_enabled;
  gboolean zoom_enabled;
  DownloadPolicy *download_policy;
  gint media_playback_requires_user_gesture;
  const gchar *over_scroll_behavior;
  gint frame_x;
  gint frame_y;
  gint frame_width;
  gint frame_height;
  gint clip_x;
  gint clip_y;
  gint clip_width;
  gint clip_height;
  gint64 frame_sequence;
  gboolean visible;
  double last_scroll_x;
  double last_scroll_y;
} LinuxWebView;

typedef struct {
  LinuxWebView *webview;
  gchar *name;
} JavaScriptChannelHandlerData;

typedef struct {
  GTlsCertificate *certificate;
  gchar *host;
  gchar *uri;
} PendingTlsError;

typedef struct {
  WebKitPolicyDecision *decision;
  gchar *uri;
  gboolean open_in_place;
} PendingNavigationDecision;

LinuxWebView *create_linux_webview(WebviewAllLinuxPlugin *self);
void destroy_linux_webview(gpointer data);
void root_method_call_cb(FlMethodChannel *channel, FlMethodCall *method_call,
                         gpointer user_data);
// The host of the Flutter view [view_id] (FlView ids), or of the registrar's view for a negative id.
LinuxViewHost *ensure_view_host(WebviewAllLinuxPlugin *self, gint64 view_id);
void schedule_flutter_view_input_region_update(WebviewAllLinuxPlugin *self);
void detach_linux_webview_host(WebviewAllLinuxPlugin *self);
void release_linux_webview_focus(LinuxWebView *webview);
void cancel_pending_request_timeout(LinuxWebView *webview, gint request_id);

#endif // WEBVIEW_ALL_LINUX_PLUGIN_PRIVATE_H_
