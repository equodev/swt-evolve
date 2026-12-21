#include "flutter_bridge.h"
#include "draw_on_arrival.h"
#include "egl_device.h"
#include "engine_vsync.h"
#include "glx_visual.h"
#include "motion_on_arrival.h"
#include "opaque_present.h"
#include "system_cursor.h"

#include <flutter_linux/flutter_linux.h>
#include <gdk/gdkx.h>
#include <gio/gio.h>
#include <glib-object.h>
#include <gtk/gtk.h>

#include <execinfo.h> // backtrace (EQUO_X_BACKTRACE diagnostic)
#include <cstring>    // strcmp
#include <dlfcn.h>    // dladdr
#include <filesystem> // std::filesystem
#include <fstream>    // std::ifstream
#include <map>
#include <stdlib.h>   // setenv
#include <string>     // std::string
#include <type_traits>
#include <vector>

// The webview_all Browser backend on Linux is WebKitGTK, which defaults to a
// hardware GL renderer (accelerated compositing / DMABUF). Now that the FlView
// is no longer destructively reparented (see the GtkOverlay note in
// InitializeFlutterWindow), WebKit's GL renderer normally works and composites
// correctly as an overlay child, so it is left enabled by default. Some
// embedded/X11 environments without DRI3 may still need it forced onto the
// software renderer — opt in at runtime with EQUO_WEBKIT_SOFTWARE=1 (no rebuild
// needed). Forced software rendering can itself make the overlaid webview paint
// black, which is why it is NOT the default. Runs at .so load, before any
// GTK/WebKit use.
__attribute__((constructor)) static void EquoConfigureWebKit() {
  const char* software = getenv("EQUO_WEBKIT_SOFTWARE");
  if (software != nullptr && software[0] == '1') {
    setenv("WEBKIT_DISABLE_COMPOSITING_MODE", "1", 1);
    setenv("WEBKIT_DISABLE_DMABUF_RENDERER", "1", 1);
  }
}

// Steps of the native side's start, in microseconds since the epoch (the clock the Java and Dart
// sides of the boot trace read), answered on the window channel's `bootTrace`. Only the first
// window's start is the boot; windows opened later record nothing.
static FlValue *g_boot_steps = nullptr;
static bool g_boot_recording = true;

static void boot_record(const char *name, gint64 start_us) {
  if (!g_boot_recording) return;
  if (g_boot_steps == nullptr) g_boot_steps = fl_value_new_list();
  FlValue *step = fl_value_new_map();
  fl_value_set_string_take(step, "name", fl_value_new_string(name));
  fl_value_set_string_take(step, "depth", fl_value_new_int(1));
  fl_value_set_string_take(step, "startUs", fl_value_new_int(start_us));
  fl_value_set_string_take(step, "endUs", fl_value_new_int(g_get_real_time()));
  fl_value_append_take(g_boot_steps, step);
}

template <typename F>
static auto boot_step(const char *name, F &&body) -> decltype(body()) {
  const gint64 start = g_get_real_time();
  if constexpr (std::is_void_v<decltype(body())>) {
    body();
    boot_record(name, start);
  } else {
    auto value = body();
    boot_record(name, start);
    return value;
  }
}

struct FlutterWindow {
  GtkWidget *view;
  GtkWidget *headless_window;  // Only used in headless mode
  GtkWidget *top_window;       // Desktop-native (100% Flutter) top-level window
  bool closed;                 // Set when the desktop-native window is closed by the user
  bool close_requested;        // Set when the user asked to close and the teardown was vetoed
  FlMethodChannel *window_channel;  // CSD window channel; top-level window only
  FlMethodChannel *a11y_channel;    // reports an assistive technology starting later; see WatchAssistiveTechnology
  // This window's view of the one engine, when it is not the Display's own window; -1 otherwise.
  int64_t shared_view_id = -1;
  std::string widget_name;
  int64_t widget_id = 0;
};

// The client is one engine, and every window a view of it: the Display's window starts it, and a
// shell's window of its own is a view of it (fl_view_new_for_engine).
static FlEngine *g_one_engine = nullptr;
static FlutterWindow *g_one_engine_window = nullptr;
// The registry's channel on that engine: `multiView` from Dart, `opened` and `closed` to it.
static FlMethodChannel *g_views_channel = nullptr;
static std::map<int64_t, FlutterWindow *> g_views;

static gchar *ViewChannelName(int64_t view_id) {
  return g_strdup_printf("dev.equo.swt/window/%ld", (long)view_id);
}

static FlValue *ViewEntry(FlutterWindow *w) {
  FlValue *entry = fl_value_new_map();
  g_autofree gchar *channel = ViewChannelName(w->shared_view_id);
  fl_value_set_string_take(entry, "viewId", fl_value_new_int(w->shared_view_id));
  fl_value_set_string_take(entry, "widgetName", fl_value_new_string(w->widget_name.c_str()));
  fl_value_set_string_take(entry, "widgetId", fl_value_new_int(w->widget_id));
  fl_value_set_string_take(entry, "channel", fl_value_new_string(channel));
  return entry;
}

static void views_method_call_handler(FlMethodChannel * /*channel*/, FlMethodCall *method_call,
                                      gpointer /*user_data*/) {
  g_autoptr(FlMethodResponse) response = nullptr;
  if (strcmp(fl_method_call_get_name(method_call), "multiView") != 0 || g_one_engine_window == nullptr) {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
    fl_method_call_respond(method_call, response, nullptr);
    return;
  }
  // Answered with the Display window's view, the engine's implicit one, and the windows already
  // opened as views.
  g_autoptr(FlValue) answer = fl_value_new_map();
  fl_value_set_string_take(answer, "primary",
                           fl_value_new_int(fl_view_get_id(FL_VIEW(g_one_engine_window->view))));
  FlValue *windows = fl_value_new_list();
  for (const auto &[id, w] : g_views) fl_value_append_take(windows, ViewEntry(w));
  fl_value_set_string_take(answer, "windows", windows);
  response = FL_METHOD_RESPONSE(fl_method_success_response_new(answer));
  fl_method_call_respond(method_call, response, nullptr);
}

extern "C" void DummyExportedFunction() {
  // This function exists solely to provide an address within the shared library.
}

// The external bundle (dev.equo.ewt.bundleDir) that supplies libapp.so, the assets and ICU; if empty, the one beside the bridge does.
static std::string g_bundle_override;

static std::string GetOwnLibraryPath() {
  Dl_info dl_info;
  void *address_in_so = reinterpret_cast<void *>(&DummyExportedFunction);
  if (dladdr(address_in_so, &dl_info) != 0) {
    if (dl_info.dli_fname != nullptr) {
      std::filesystem::path so_path(dl_info.dli_fname);
      return so_path.parent_path().parent_path().string();
    } else {
      g_printerr("Error: dli_fname is null\n");
    }
  } else {
    g_printerr("Error getting shared library info with dladdr\n");
  }
  return "";
}

std::string GetSharedLibraryPath() {
  return g_bundle_override.empty() ? GetOwnLibraryPath() : g_bundle_override;
}

// The builds of the webview_all plugin, in order of preference: against the system
// WebKitGTK 4.1, then 4.0 (the only one some distributions ship, such as RHEL 8). The 4.0 build
// is absent where the Linux bundle was built without its development files.
static const char *const kWebviewPlugins[] = {
    "libwebview_all_linux_plugin.so",
    "libwebview_all_linux_plugin_webkit40.so",
};

// The list an external bundle carries of the plugins it was built with, one Flutter plugin name per
// line (CMakeLists.txt writes it). Plugin `name` is lib<name>_plugin.so with the entry point
// <name>_plugin_register_with_registrar, as Flutter's plugin template names them.
static const char *const kBundlePluginList = "flutter_plugins.txt";

// dlopens the first build in `files` that loads from `lib_dir` and registers it with `view` as
// `plugin_name`. On failure, `errors` says why for each build tried.
static bool RegisterBundledPlugin(FlView *view, const std::string &lib_dir, const std::vector<std::string> &files,
                                  const std::string &entry_point, const char *plugin_name, std::string *errors) {
  void *handle = nullptr;
  for (const std::string &plugin : files) {
    std::string plugin_path = lib_dir + plugin;
    *errors += errors->empty() ? "" : "; ";
    if (!std::filesystem::exists(plugin_path)) {
      *errors += plugin_path + ": not found";
      continue;
    }
    // Local, for every plugin, so what a plugin links (the webview plugin's WebKitGTK) stays out of
    // the global symbol scope: a JavaFX WebView loaded later carries its own WebKit, and any of its
    // symbols bound to the system one aborts it in WebKit's allocator. Registration only needs the
    // entry point, which is looked up through the handle.
    handle = dlopen(plugin_path.c_str(), RTLD_NOW | RTLD_LOCAL);
    if (handle != nullptr)
      break;
    *errors += dlerror();
  }
  if (handle == nullptr)
    return false;
  using RegisterFn = void (*)(FlPluginRegistrar *);
  RegisterFn register_with_registrar = reinterpret_cast<RegisterFn>(dlsym(handle, entry_point.c_str()));
  if (register_with_registrar == nullptr) {
    *errors += std::string("missing register entry point: ") + dlerror();
    return false;
  }
  g_autoptr(FlPluginRegistrar) registrar =
      fl_plugin_registry_get_registrar_for_plugin(FL_PLUGIN_REGISTRY(view), plugin_name);
  register_with_registrar(registrar);
  return true;
}

// Registers the plugins an external bundle adds to the bridge's own: those its list names and the
// bridge does not ship. A plugin the bridge ships still comes from beside the bridge, whatever the
// bundle has of it, so a bundle built without it or with another build of it does not change it.
static void RegisterExternalBundlePlugins(FlView *view, const std::string &own_lib_dir) {
  if (g_bundle_override.empty())
    return;
  std::string lib_dir = g_bundle_override + "/bundle/lib/";
  std::ifstream list(lib_dir + kBundlePluginList);
  std::string name;
  while (std::getline(list, name)) {
    if (!name.empty() && name.back() == '\r')
      name.pop_back();
    if (name.empty())
      continue;
    std::string file = "lib" + name + "_plugin.so";
    if (std::filesystem::exists(own_lib_dir + file))
      continue;
    std::string errors;
    if (!RegisterBundledPlugin(view, lib_dir, {file}, name + "_plugin_register_with_registrar", name.c_str(),
                               &errors))
      g_warning("Evolve: plugin %s of the external bundle not loaded (%s)", name.c_str(), errors.c_str());
  }
}

// Registers the plugins. They are dlopen'd here rather than linked (generated_plugin_registrant is
// not compiled in), so no WebKitGTK is required to start: if no build of webview_all loads, the
// Browser is inactive and the app keeps running.
static void EquoRegisterPlugins(FlView *view) {
  std::string lib_dir = GetOwnLibraryPath() + "/bundle/lib/";
  std::string errors;
  if (!RegisterBundledPlugin(view, lib_dir, {std::begin(kWebviewPlugins), std::end(kWebviewPlugins)},
                             "webview_all_linux_plugin_register_with_registrar", "WebviewAllLinuxPlugin", &errors)) {
    g_warning("Evolve: Browser unavailable - webview plugin not loaded (%s). "
              "Desktop mode continues without Browser support.", errors.c_str());
  }
  RegisterExternalBundlePlugins(view, lib_dir);
}

// The UI isolate gets a thread of its own. On the platform thread every task the engine posts it (a
// frame from Java, a frame request) waits a GLib timeout of at least one millisecond
// (FlTaskRunner), and runs only while Java pumps the loop.
static FlDartProject *NewDartProject(gboolean impeller_enabled) {
  FlDartProject *project = fl_dart_project_new();
  fl_dart_project_set_ui_thread_policy(project, FL_UI_THREAD_POLICY_RUN_ON_SEPARATE_THREAD);
  // Java picks the renderer (on a software-GL stack Skia, through Flutter's software renderer
  // selected by Java_dev_equo_swt_LinuxRenderer_Select; else Impeller); honour its choice here.
  fl_dart_project_set_enable_impeller(project, impeller_enabled);
  return project;
}

// The entrypoint argument that tells Dart its isolate has a thread of its own (getUiThreadOwn): the
// engine then queues keys and pointer events in the order GTK delivered them.
static char kUiThreadOwnArg[] = "ui-thread=own";

// The entrypoint argument that tells Dart no assistive technology is listening (getFollowPlatformSemantics):
// the engine asks for the semantics tree on every start, since GTK cannot tell it whether one is,
// and keeping that tree costs every frame.
static char kA11yOffArg[] = "a11y=off";

// Whether an assistive technology listens on the accessibility bus, read the way browsers read it on
// Linux. False when no session bus or accessibility bus is running (it is not started for the
// question) or it does not answer: no assistive technology can reach the application then either.
static bool AssistiveTechnologyActive() {
  g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  if (bus == nullptr) return false;
  for (const char *property : {"IsEnabled", "ScreenReaderEnabled"}) {
    g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
        bus, "org.a11y.Bus", "/org/a11y/bus", "org.freedesktop.DBus.Properties", "Get",
        g_variant_new("(ss)", "org.a11y.Status", property), G_VARIANT_TYPE("(v)"),
        G_DBUS_CALL_FLAGS_NO_AUTO_START, 200, nullptr, nullptr);
    if (reply == nullptr) continue;
    g_autoptr(GVariant) value = nullptr;
    g_variant_get(reply, "(v)", &value);
    if (g_variant_is_of_type(value, G_VARIANT_TYPE_BOOLEAN) && g_variant_get_boolean(value))
      return true;
  }
  return false;
}

// The accessibility channels of the windows that started with a11y=off: an assistive technology that
// starts (or stops) after them is reported on each, so Dart builds the semantics tree from then on.
static GList *g_a11y_channels = nullptr;

static void OnA11yStatusChanged(GDBusConnection *connection, const gchar *sender, const gchar *path,
                                const gchar *interface, const gchar *signal, GVariant *parameters,
                                gpointer user_data) {
  g_autoptr(FlValue) listening = fl_value_new_bool(AssistiveTechnologyActive());
  for (GList *l = g_a11y_channels; l != nullptr; l = l->next)
    fl_method_channel_invoke_method(FL_METHOD_CHANNEL(l->data), "assistiveTechnology", listening,
                                    nullptr, nullptr, nullptr);
}

// Subscribes once, on the first window, to the accessibility bus's status changes. The bus is not
// started for it; one that starts later is not watched.
static void WatchAssistiveTechnology() {
  static bool watching = false;
  if (watching) return;
  watching = true;
  GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  if (bus == nullptr) return;
  g_dbus_connection_signal_subscribe(bus, "org.a11y.Bus", "org.freedesktop.DBus.Properties",
                                     "PropertiesChanged", "/org/a11y/bus", "org.a11y.Status",
                                     G_DBUS_SIGNAL_FLAGS_NONE, OnA11yStatusChanged, nullptr, nullptr);
}

static void ReleaseA11yChannel(FlutterWindow *w) {
  if (w->a11y_channel == nullptr) return;
  g_a11y_channels = g_list_remove(g_a11y_channels, w->a11y_channel);
  g_clear_object(&w->a11y_channel);
}

uintptr_t InitializeFlutterWindow(jint port, void *parentWnd, jlong widget_id,
                                  const char *widget_name, const char *theme, jint background_color, jint parent_background_color,
                                  jboolean impeller_enabled) {
  FlDartProject *project = NewDartProject(impeller_enabled);
  std::string base_path = GetSharedLibraryPath();
  // AOT (release) ships libapp.so; a --debug (JIT) build has no libapp.so and runs the kernel from
  // flutter_assets instead — which also brings up the Dart VM Service for DTD/MCP introspection.
  // Only point the engine at an AOT library when one is actually present.
  std::string aot_path = base_path + "/bundle/lib/libapp.so";
  if (g_file_test(aot_path.c_str(), G_FILE_TEST_EXISTS))
    fl_dart_project_set_aot_library_path(project, aot_path.c_str());
  fl_dart_project_set_assets_path(
      project, (gchar *)(base_path + "/bundle/data/flutter_assets/").c_str());
  fl_dart_project_set_icu_data_path(
      project, (gchar *)(base_path + "/bundle/data/icudtl.dat").c_str());
  char port_c[256];
  sprintf(port_c, "%d", port);
  char widget_id_c[256];
  sprintf(widget_id_c, "%ld", widget_id);

  char background_color_c[256];
  sprintf(background_color_c, "%d", background_color);

  char parent_background_color_c[256];
  sprintf(parent_background_color_c, "%d", parent_background_color);

  char *args[8];
  args[0] = port_c;
  args[1] = widget_id_c;
  args[2] = (char *)widget_name;
  args[3] = (char *)theme;
  args[4] = background_color_c;
  args[5] = parent_background_color_c;
  args[6] = kUiThreadOwnArg;
  args[7] = 0;

  fl_dart_project_set_dart_entrypoint_arguments(project, args);

  FlutterWindow *widget_context = new FlutterWindow;
  widget_context->headless_window = nullptr;
  widget_context->top_window = nullptr;
  widget_context->closed = false;
  widget_context->window_channel = nullptr;
  widget_context->a11y_channel = nullptr;

  // Headless mode: create a hidden window to host Flutter
  if (!parentWnd) {
    if (!gtk_init_check(nullptr, nullptr)) {
      g_printerr("Failed to initialize GTK\n");
      return 0;
    }

    GtkWidget *window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_default_size(GTK_WINDOW(window), 1280, 720);
    GlxVisualSelect(window);
    gtk_widget_realize(window);

    EglDeviceInstall();
    FlView *view = fl_view_new(project);
    GtkWidget *view_widget = GTK_WIDGET(view);

    gtk_container_add(GTK_CONTAINER(window), view_widget);
    gtk_widget_show(view_widget);

    // Directly allocate size to the view (triggers size-allocate signal to Flutter engine)
    GtkAllocation allocation = {0, 0, 1280, 720};
    gtk_widget_size_allocate(view_widget, &allocation);

    widget_context->view = view_widget;
    widget_context->headless_window = window;

    g_print("Flutter headless initialized with window: %p, view: %p\n", window, view_widget);

    EquoRegisterPlugins(view);

    // Pump events to propagate size to Flutter engine
//    while (gtk_events_pending()) {
//      gtk_main_iteration();
//    }

    return (uintptr_t)widget_context;
  }

  // Embedded mode: use provided parent
  GtkWidget *parent_widget = GTK_WIDGET(parentWnd);

  EglDeviceInstall();
  FlView *view = fl_view_new(project);
  GtkWidget *view_widget = GTK_WIDGET(view);
  GtkWidget *parent_top = gtk_widget_get_toplevel(parent_widget);
  EngineVsyncInstall(fl_view_get_engine(view), GTK_IS_WINDOW(parent_top) ? parent_top : parent_widget);
  SystemCursorInstall(view);

  // Pre-wrap the FlView in a GtkOverlay and embed THAT into the SWT composite.
  // The webview_all (WebKitGTK) plugin's ensure_overlay() needs the FlView to
  // live inside a GtkOverlay; when it doesn't, the plugin destructively
  // reparents the already-realized FlView (gtk_container_remove + re-add),
  // which recreates its GdkWindow and invalidates Flutter's live GL context —
  // the X server then aborts the process with GLX BadAccess on
  // glXMakeContextCurrent (request_code 151, minor_code 26). By providing the
  // overlay up front, the plugin takes its non-destructive "parent is already
  // an overlay" path and the context survives.
  GtkWidget *overlay = gtk_overlay_new();
  gtk_widget_set_hexpand(view_widget, TRUE);
  gtk_widget_set_vexpand(view_widget, TRUE);
  gtk_container_add(GTK_CONTAINER(overlay), view_widget);
  gtk_widget_show(view_widget);
  gtk_widget_show(overlay);

  // The overlay is the widget the Java side reparents into the SWT container.
  widget_context->view = overlay;

  g_print("Flutter initialized with parent: %p, overlay: %p, view: %p\n",
          parent_widget, overlay, view_widget);

  // Register plugins
  EquoRegisterPlugins(view);

  return (uintptr_t)widget_context;
}

// =================================================================================================
// Desktop-native (100% Flutter) display window + the unified FlutterNative JNI surface.
//
// Hosts the ENTIRE Dart-backed SWT tree in one native top-level GTK window: a single FlView fills a
// GtkWindow and connects back over the comm port, rendering the whole Display like the web client.
// The same JNI entry points serve both an embedded view and this top-level window; the context is a
// FlutterWindow* either way, and top_window != null selects the window behaviour.
// =================================================================================================

// "delete-event" handler: the user asked to close the top-level window. Returning TRUE vetoes GTK's
// default handler, which would destroy the window outright — SWT.Close must run while the window is
// still up, or a doit = false veto has nothing to keep and an exit confirmation nothing to render
// into. Flag it for pump(); the window is destroyed later, from the shell-dispose path.
static gboolean on_display_window_delete(GtkWidget * /*widget*/, GdkEvent * /*event*/, gpointer data) {
  FlutterWindow *ctx = static_cast<FlutterWindow *>(data);
  if (ctx) {
    ctx->close_requested = true;
  }
  return TRUE;
}

// X error handling, so that tearing one window down does not end the process.
//
// Closing a detached window that had been drawn into raises BadAccess on glXMakeContextCurrent, and
// GDK's default handler answers any X error by exiting -- so closing one window closed the whole
// application. The call is Flutter's own: its FlView unrealize handler makes the view's GL context
// current to release its resources (gtk_widget_unrealize -> fl_view -> gdk_gl_context_make_current),
// and GLX answers BadAccess when the context is already current on another thread, which is where
// the engine's raster thread holds it. Those resources belong to a view that is going away, so the
// error is about work that no longer matters -- but only this one is, which is why the match below
// is exact rather than "ignore X errors while closing". Everything else still goes to GDK.
//
// Set EQUO_X_BACKTRACE=1 (with GDK_SYNCHRONIZE=1, or the trace names whatever ran next) to print a
// native backtrace for every X error, which is how the call above was identified.
static int (*equo_previous_x_handler)(::Display *, XErrorEvent *) = nullptr;
static int equo_glx_major_opcode = -1;

// GLX's X_GLXMakeContextCurrent, named here because its header is not among the runner's includes.
static const int kGlxMakeContextCurrent = 26;

static int equo_x_error_handler(::Display *dpy, XErrorEvent *e) {
  if (getenv("EQUO_X_BACKTRACE") != nullptr) {
    char msg[256];
    XGetErrorText(dpy, e->error_code, msg, sizeof(msg));
    fprintf(stderr, "\n[equo-x] %s  (error_code=%d request_code=%d minor_code=%d)\n", msg,
            e->error_code, e->request_code, e->minor_code);
    void *frames[64];
    backtrace_symbols_fd(frames, backtrace(frames, 64), 2);
    fflush(stderr);
  }
  const bool glx_make_current_denied = e->error_code == BadAccess &&
                                       e->request_code == equo_glx_major_opcode &&
                                       e->minor_code == kGlxMakeContextCurrent;
  if (glx_make_current_denied) {
    static bool reported = false;
    if (!reported) {
      reported = true;
      g_warning("Ignoring BadAccess on glXMakeContextCurrent: a Flutter view released its GL "
                "resources while its engine still held the context. This happens when a window is "
                "closed, and is fatal only because the default handler exits.");
    }
    return 0;
  }
  return equo_previous_x_handler != nullptr ? equo_previous_x_handler(dpy, e) : 0;
}

// GTK's main thread and the engine's raster thread (GLX/EGL) share GDK's X connection. libX11 before
// 1.8 locks only the displays opened after XInitThreads, so it runs at load: Java loads this library
// before GTK opens its display (DisplayBridgePlatform.init). libX11 1.8 and later call it themselves.
__attribute__((constructor)) static void InitXThreads() {
  XInitThreads();
}

static void InstallXErrorHandler() {
  static bool installed = false;
  if (installed) return;
  installed = true;
  ::Display *dpy = gdk_x11_get_default_xdisplay();
  int first_event = 0, first_error = 0;
  if (dpy == nullptr ||
      !XQueryExtension(dpy, "GLX", &equo_glx_major_opcode, &first_event, &first_error)) {
    // Without GLX there is nothing to tolerate, so leave the default handler alone rather than
    // install one matching on a request code that could not be resolved.
    equo_glx_major_opcode = -1;
    return;
  }
  equo_previous_x_handler = XSetErrorHandler(equo_x_error_handler);
}

// Destroys a toplevel from the GTK main loop rather than from the caller; see Dispose for why.
static gboolean destroy_window_idle(gpointer data) {
  GtkWidget *window = GTK_WIDGET(data);
  if (GTK_IS_WIDGET(window)) {
    // Its view releases the engine's GL resources with the engine's EGL context current, which
    // GDK's GLX one would refuse: see createDisplayWindow.
    gdk_gl_context_clear_current();
    gtk_widget_destroy(window);
    EglReleaseCurrent();
  }
  return G_SOURCE_REMOVE;
}

// "destroy" handler: the window really is gone. Flag it so pump() reports back.
static void on_display_window_destroy(GtkWidget * /*widget*/, gpointer data) {
  FlutterWindow *ctx = static_cast<FlutterWindow *>(data);
  if (ctx) {
    ctx->closed = true;
    // The GTK widgets are gone now; avoid dangling pointers from later calls.
    ctx->top_window = nullptr;
    ctx->view = nullptr;
  }
}

// Maps a CSD edge name (see CsdResizeEdges in csd_scaffold.dart) to the GDK edge that starts
// the matching window-manager resize drag. Returns false for an unknown edge.
static bool gdk_edge_for_name(const gchar *name, GdkWindowEdge *out) {
  if (name == nullptr) return false;
  if (strcmp(name, "LEFT") == 0) { *out = GDK_WINDOW_EDGE_WEST; return true; }
  if (strcmp(name, "RIGHT") == 0) { *out = GDK_WINDOW_EDGE_EAST; return true; }
  if (strcmp(name, "TOP") == 0) { *out = GDK_WINDOW_EDGE_NORTH; return true; }
  if (strcmp(name, "BOTTOM") == 0) { *out = GDK_WINDOW_EDGE_SOUTH; return true; }
  if (strcmp(name, "TOP_LEFT") == 0) { *out = GDK_WINDOW_EDGE_NORTH_WEST; return true; }
  if (strcmp(name, "TOP_RIGHT") == 0) { *out = GDK_WINDOW_EDGE_NORTH_EAST; return true; }
  if (strcmp(name, "BOTTOM_LEFT") == 0) { *out = GDK_WINDOW_EDGE_SOUTH_WEST; return true; }
  if (strcmp(name, "BOTTOM_RIGHT") == 0) { *out = GDK_WINDOW_EDGE_SOUTH_EAST; return true; }
  return false;
}

// Current pointer position in root coordinates — what the GTK move/resize drag APIs expect as
// the grab origin.
static void pointer_root_position(GtkWindow *win, gint *root_x, gint *root_y) {
  *root_x = 0;
  *root_y = 0;
  GdkDisplay *display = gtk_widget_get_display(GTK_WIDGET(win));
  if (display == nullptr) return;
  GdkSeat *seat = gdk_display_get_default_seat(display);
  if (seat == nullptr) return;
  GdkDevice *pointer = gdk_seat_get_pointer(seat);
  if (pointer == nullptr) return;
  gdk_device_get_position(pointer, nullptr, root_x, root_y);
}

// Handles the Client-Side-Decorations window channel (dev.equo.swt/window) the Flutter-drawn
// title bar drives: its minimize/maximize/close buttons and its drag and resize handles. The
// desktop counterpart of the browser's injected `window.equo.*`.
static void window_method_call_handler(FlMethodChannel * /*channel*/,
                                       FlMethodCall *method_call, gpointer user_data) {
  FlutterWindow *ctx = static_cast<FlutterWindow *>(user_data);
  const gchar *method = fl_method_call_get_name(method_call);
  g_autoptr(FlMethodResponse) response = nullptr;

  if (strcmp(method, "bootTrace") == 0) {
    g_autoptr(FlValue) steps = g_boot_steps != nullptr ? fl_value_ref(g_boot_steps) : fl_value_new_list();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(steps));
    fl_method_call_respond(method_call, response, nullptr);
    return;
  }

  GtkWindow *win = (ctx != nullptr && ctx->top_window != nullptr && GTK_IS_WINDOW(ctx->top_window))
                       ? GTK_WINDOW(ctx->top_window)
                       : nullptr;
  if (win == nullptr) {
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
    fl_method_call_respond(method_call, response, nullptr);
    return;
  }

  if (strcmp(method, "minimize") == 0) {
    gtk_window_iconify(win);
  } else if (strcmp(method, "maximize") == 0) {
    gtk_window_maximize(win);
  } else if (strcmp(method, "restore") == 0) {
    gtk_window_unmaximize(win);
  } else if (strcmp(method, "close") == 0) {
    // Emits "delete-event", which is vetoed, so pump() reports -2 — the CSD button asks SWT to
    // close exactly as a window-manager close does, and a doit = false listener keeps the window.
    gtk_window_close(win);
  } else if (strcmp(method, "beginMove") == 0) {
    // Hands the drag to the window manager, as dragging a server-side title bar would. Unlike
    // Windows/macOS this returns immediately — the WM owns the drag from here.
    gint root_x = 0, root_y = 0;
    pointer_root_position(win, &root_x, &root_y);
    gtk_window_begin_move_drag(win, GDK_BUTTON_PRIMARY, root_x, root_y,
                               gtk_get_current_event_time());
  } else if (strcmp(method, "beginResize") == 0) {
    GdkWindowEdge edge;
    FlValue *args = fl_method_call_get_args(method_call);
    const gchar *edge_name = nullptr;
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue *value = fl_value_lookup_string(args, "edge");
      if (value != nullptr && fl_value_get_type(value) == FL_VALUE_TYPE_STRING) {
        edge_name = fl_value_get_string(value);
      }
    }
    if (gdk_edge_for_name(edge_name, &edge)) {
      gint root_x = 0, root_y = 0;
      pointer_root_position(win, &root_x, &root_y);
      gtk_window_begin_resize_drag(win, edge, GDK_BUTTON_PRIMARY, root_x, root_y,
                                   gtk_get_current_event_time());
    }
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
    fl_method_call_respond(method_call, response, nullptr);
    return;
  }

  response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  fl_method_call_respond(method_call, response, nullptr);
}

// The CSD title-bar glyphs lighten when the window is inactive, mirroring a server-side one.
static void on_display_window_active(GObject *object, GParamSpec * /*pspec*/, gpointer data) {
  FlutterWindow *ctx = static_cast<FlutterWindow *>(data);
  if (ctx == nullptr || ctx->window_channel == nullptr) return;
  gboolean active = gtk_window_is_active(GTK_WINDOW(object));
  g_autoptr(FlValue) args = fl_value_new_bool(active);
  fl_method_channel_invoke_method(ctx->window_channel, "active", args, nullptr, nullptr, nullptr);
}

// A crossing that is not the pointer moving through the view. A window manager restacking or
// focusing the window on a click reports the pointer leaving and re-entering it while the button is
// still down, and the view would hand both on as a MouseExit and MouseEnter on every click. Dropped
// by the rule native SWT applies (Control.gtk_enter_notify_event / gtk_leave_notify_event): a
// crossing counts only when no button is held -- a held button is SWT's implicit capture -- and only
// when it is a normal one or the end of a grab. Only crossings on a Flutter view are filtered; a
// GTK dialog in the same process gets every one. Cocoa and Win32 report no crossing on such a click,
// so the other runners need no counterpart.
static bool IsOnFlView(GdkWindow *window) {
  gpointer data = nullptr;
  if (window != nullptr) gdk_window_get_user_data(window, &data);
  return data != nullptr && GTK_IS_WIDGET(data) &&
         gtk_widget_get_ancestor(GTK_WIDGET(data), fl_view_get_type()) != nullptr;
}

static void DropCapturedCrossings(GdkEvent *event, gpointer) {
  if ((event->type == GDK_ENTER_NOTIFY || event->type == GDK_LEAVE_NOTIFY) &&
      IsOnFlView(event->crossing.window)) {
    const GdkEventCrossing *crossing = &event->crossing;
    const guint buttons = GDK_BUTTON1_MASK | GDK_BUTTON2_MASK | GDK_BUTTON3_MASK;
    if (crossing->mode != GDK_CROSSING_NORMAL && crossing->mode != GDK_CROSSING_UNGRAB) return;
    if ((crossing->state & buttons) != 0) return;
  }
  gtk_main_do_event(event);
}

// Creates a visible top-level GtkWindow hosting one FlView for the whole Display.
FlutterWindow *createDisplayWindow(int port, int64_t displayId, const char *widget_name,
                                   const char *theme, int backgroundColor, int width, int height,
                                   bool csdEnabled, gboolean impeller_enabled) {
  const gint64 project_start = g_get_real_time();
  FlDartProject *project = NewDartProject(impeller_enabled);
  std::string base_path = GetSharedLibraryPath();
  // See note above: skip the AOT library in --debug (JIT) builds so the engine runs the kernel
  // from flutter_assets and exposes the Dart VM Service.
  std::string aot_path = base_path + "/bundle/lib/libapp.so";
  if (g_file_test(aot_path.c_str(), G_FILE_TEST_EXISTS))
    fl_dart_project_set_aot_library_path(project, aot_path.c_str());
  fl_dart_project_set_assets_path(project, (gchar *)(base_path + "/bundle/data/flutter_assets/").c_str());
  fl_dart_project_set_icu_data_path(project, (gchar *)(base_path + "/bundle/data/icudtl.dat").c_str());

  char port_c[256];
  sprintf(port_c, "%d", port);
  char id_c[256];
  sprintf(id_c, "%ld", (long)displayId);
  char bg_c[256];
  sprintf(bg_c, "%d", backgroundColor);

  // Same arg layout as the embedded path: [port, id, name, theme, bg, parentBg, uiThread], then
  // a11y=off when no assistive technology listens.
  const bool assistive = boot_step("AssistiveTechnologyActive", [] { return AssistiveTechnologyActive(); });
  // A shell's window is a view of the one engine, whose Dart side is running and connected already.
  const bool shares_engine = strcmp(widget_name, "Shell") == 0 && g_one_engine != nullptr;
  char *args[9];
  args[0] = port_c;
  args[1] = id_c;
  args[2] = (char *)widget_name;
  args[3] = (char *)theme;
  args[4] = bg_c;
  args[5] = bg_c;
  args[6] = kUiThreadOwnArg;
  args[7] = assistive ? 0 : kA11yOffArg;
  args[8] = 0;
  fl_dart_project_set_dart_entrypoint_arguments(project, args);
  boot_record("FlDartProject", project_start);

  if (!boot_step("gtk_init", [] { return gtk_init_check(nullptr, nullptr); })) {
    g_printerr("Failed to initialize GTK\n");
    return nullptr;
  }
  InstallXErrorHandler();
  // Replaces GTK's own handler, which the filter hands every event on to; nothing else in this
  // process installs one. Once per process, however many windows the Display opens.
  static bool crossing_filter_installed = false;
  if (!crossing_filter_installed) {
    gdk_event_handler_set(DropCapturedCrossings, nullptr, nullptr);
    crossing_filter_installed = true;
  }

  FlutterWindow *ctx = new FlutterWindow;
  ctx->headless_window = nullptr;
  ctx->top_window = nullptr;
  ctx->view = nullptr;
  ctx->closed = false;
  ctx->close_requested = false;
  ctx->window_channel = nullptr;
  ctx->a11y_channel = nullptr;
  ctx->widget_name = widget_name;
  ctx->widget_id = displayId;

  GtkWidget *window = boot_step("gtk_window_new", [] { return gtk_window_new(GTK_WINDOW_TOPLEVEL); });
  GlxVisualSelect(window);
  gtk_window_set_title(GTK_WINDOW(window), widget_name);
  gtk_window_set_default_size(GTK_WINDOW(window), width, height);
  // Client-Side Decorations: when Flutter draws this window's title bar (csd_scaffold.dart) the
  // window manager must not add its own, and resizing is driven by the Flutter edge handles that
  // call back in through the CSD channel's beginResize. With CSD off nothing would draw a
  // replacement, so the WM decoration has to stay.
  gtk_window_set_decorated(GTK_WINDOW(window), csdEnabled ? FALSE : TRUE);
  g_signal_connect(window, "delete-event", G_CALLBACK(on_display_window_delete), ctx);
  g_signal_connect(window, "destroy", G_CALLBACK(on_display_window_destroy), ctx);
  g_signal_connect(window, "notify::is-active", G_CALLBACK(on_display_window_active), ctx);

  // The Display's window starts the engine with its implicit view; a shell's window is another view
  // of that engine, which is removable when the window closes (an implicit view is not).
  boot_step("EglDeviceInstall", [] { return EglDeviceInstall(); });
  FlView *view;
  if (shares_engine) {
    view = fl_view_new_for_engine(g_one_engine);
    g_object_unref(project);
  } else {
    view = boot_step("fl_view_new", [&] { return fl_view_new(project); });
  }
  GtkWidget *view_widget = GTK_WIDGET(view);
  // Once per engine, before it starts.
  if (!shares_engine)
    boot_step("EngineVsyncInstall", [&] { return EngineVsyncInstall(fl_view_get_engine(view), window); });
  // SWT cursors Flutter names differently, as GTK's SWT shows them (system_cursor.h).
  boot_step("SystemCursorInstall", [&] { return SystemCursorInstall(view); });
  // Flutter paints this window whole: its frames are drawn as they arrive (draw_on_arrival.cc).
  boot_step("DrawOnArrivalInstall", [&] { return DrawOnArrivalInstall(window); });
  // And the pointer's motion reaches it as it arrives (motion_on_arrival.cc).
  boot_step("MotionOnArrivalInstall", [] { return MotionOnArrivalInstall(); });
  // And GDK keeps reading events while its frame clock waits to paint (motion_on_arrival.h).
  boot_step("EventsUnpausedInstall", [&] { return EventsUnpausedInstall(window); });

  // Pre-wrap the FlView in a GtkOverlay, exactly as the embedded path does: otherwise
  // webview_all's ensure_overlay() destructively reparents the realized FlView when a
  // Browser is created, invalidating Flutter's GL context and aborting the process with
  // GLX BadAccess on glXMakeContextCurrent. See InitializeFlutterWindow for the details.
  GtkWidget *overlay = gtk_overlay_new();
  gtk_widget_set_hexpand(view_widget, TRUE);
  gtk_widget_set_vexpand(view_widget, TRUE);
  gtk_container_add(GTK_CONTAINER(overlay), view_widget);
  gtk_container_add(GTK_CONTAINER(window), overlay);
  // Flutter paints this window whole: present its frames opaque (opaque_present.cc).
  boot_step("OpaquePresentInstall", [] { return OpaquePresentInstall(); });
  // Realizing a view of a running engine makes the engine's EGL context current on this thread, and
  // a thread has one GL API current at a time (libglvnd). So GDK's GLX context, which stays current
  // between frames (opaque_present.cc), is released before, and the EGL context after, as the engine
  // does itself only for its implicit view. GDK binds its own again on the next frame.
  if (shares_engine) gdk_gl_context_clear_current();
  boot_step("gtk_widget_show_all", [&] { gtk_widget_show_all(window); });
  if (shares_engine) EglReleaseCurrent();

  ctx->view = view_widget;
  ctx->top_window = window;

  // Plugins register once per engine.
  if (!shares_engine) boot_step("RegisterPlugins", [&] { EquoRegisterPlugins(view); });

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlBinaryMessenger *messenger = fl_engine_get_binary_messenger(fl_view_get_engine(view));
  if (shares_engine) {
    ctx->shared_view_id = fl_view_get_id(view);
    g_autofree gchar *name = ViewChannelName(ctx->shared_view_id);
    ctx->window_channel = fl_method_channel_new(messenger, name, FL_METHOD_CODEC(codec));
  } else {
    ctx->window_channel = fl_method_channel_new(messenger, "dev.equo.swt/window", FL_METHOD_CODEC(codec));
  }
  fl_method_channel_set_method_call_handler(ctx->window_channel, window_method_call_handler,
                                            ctx, nullptr);
  if (shares_engine) {
    g_views[ctx->shared_view_id] = ctx;
    g_autoptr(FlValue) entry = ViewEntry(ctx);
    if (g_views_channel != nullptr)
      fl_method_channel_invoke_method(g_views_channel, "opened", entry, nullptr, nullptr, nullptr);
  } else if (strcmp(widget_name, "Display") == 0 && g_one_engine == nullptr) {
    g_one_engine = fl_view_get_engine(view);
    g_one_engine_window = ctx;
    g_views_channel = fl_method_channel_new(messenger, "dev.equo.swt/views", FL_METHOD_CODEC(codec));
    fl_method_channel_set_method_call_handler(g_views_channel, views_method_call_handler, nullptr,
                                              nullptr);
  }
  if (!assistive && !shares_engine) {
    ctx->a11y_channel = fl_method_channel_new(
        fl_engine_get_binary_messenger(fl_view_get_engine(view)), "dev.equo.swt/accessibility",
        FL_METHOD_CODEC(codec));
    g_a11y_channels = g_list_prepend(g_a11y_channels, ctx->a11y_channel);
    WatchAssistiveTechnology();
  }
  g_boot_recording = false;
  g_print("FlutterNative.createDisplayWindow port:%d id:%ld name:%s %dx%d\n",
          port, (long)displayId, widget_name, width, height);
  return ctx;
}

// The engine reads FLUTTER_LINUX_RENDERER when it starts; a value already in the environment wins,
// so a user's own choice stays.
extern "C" JNIEXPORT void JNICALL
Java_dev_equo_swt_LinuxRenderer_Select(JNIEnv *env, jclass cls, jstring renderer) {
  if (renderer == nullptr) return;
  const char *value = env->GetStringUTFChars(renderer, nullptr);
  if (value == nullptr) return;
  setenv("FLUTTER_LINUX_RENDERER", value, 0);
  env->ReleaseStringUTFChars(renderer, value);
}

// =================================================================================================
// JNI entry points (dev.equo.swt.FlutterNative). One set of functions for both surface kinds.
// =================================================================================================

extern "C" JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_SetBundleDir(JNIEnv *env, jclass cls, jstring dir) {
  if (dir == nullptr) {
    g_bundle_override.clear();
    return;
  }
  const char *c = env->GetStringUTFChars(dir, nullptr);
  g_bundle_override = (c != nullptr) ? std::string(c) : std::string();
  if (c != nullptr) env->ReleaseStringUTFChars(dir, c);
}

JNIEXPORT jlong JNICALL
Java_dev_equo_swt_FlutterNative_Initialize(JNIEnv *env, jclass cls, jint port, jlong parent,
                                           jlong widget_id, jstring widget_name, jstring theme,
                                           jint background_color, jint parent_background_color,
                                           jint width, jint height, jboolean csd_enabled,
                                           jboolean impeller_enabled) {
  const char *name = env->GetStringUTFChars(widget_name, NULL);
  const char *th = env->GetStringUTFChars(theme, NULL);
  FlutterWindow *w;
  if (width > 0 && height > 0) {
    w = createDisplayWindow(port, widget_id, name, th, background_color, width, height,
                            csd_enabled == JNI_TRUE, impeller_enabled);
  } else {
    w = reinterpret_cast<FlutterWindow *>(
        InitializeFlutterWindow(port, (void *)parent, widget_id, name, th, background_color, parent_background_color, impeller_enabled));
  }
  env->ReleaseStringUTFChars(widget_name, name);
  env->ReleaseStringUTFChars(theme, th);
  return (jlong)w;
}

JNIEXPORT jlong JNICALL
Java_dev_equo_swt_FlutterNative_GetView(JNIEnv *env, jclass cls, jlong context) {
  FlutterWindow *w = reinterpret_cast<FlutterWindow *>(context);
  return (jlong)(w ? w->view : nullptr);
}

// A shell window whose view is waiting for Dart to stop drawing into it. Destroying the view while
// the engine still presents a frame to it clears a mutex the raster thread holds, which aborts.
struct ClosingView {
  GtkWidget *window;
  int pending;  // the "closed" answer and the timeout, whichever comes first destroys the window
};

static gboolean destroy_closed_view_idle(gpointer data) {
  destroy_window_idle(data);
  g_object_unref(data);
  return G_SOURCE_REMOVE;
}

// Shell windows still waiting, and the Display's window when it was closed while they were. Its
// view is the engine's implicit view, which Dart keeps drawing as long as a shell's view keeps the
// engine running, so it goes only after the last of them.
static int g_closing_views = 0;
static GtkWidget *g_display_window_after_views = nullptr;

static void ClosingViewDone(ClosingView *c) {
  if (c->window != nullptr) {
    g_idle_add(destroy_closed_view_idle, c->window);
    c->window = nullptr;
    if (--g_closing_views == 0 && g_display_window_after_views != nullptr) {
      g_idle_add(destroy_closed_view_idle, g_display_window_after_views);
      g_display_window_after_views = nullptr;
    }
  }
  if (--c->pending == 0) delete c;
}

static void on_view_closed_answered(GObject * /*channel*/, GAsyncResult * /*result*/, gpointer data) {
  ClosingViewDone(static_cast<ClosingView *>(data));
}

// Dart answers once two frames without the view are out; an engine that never answers still lets
// the window go.
static gboolean on_view_closed_timeout(gpointer data) {
  ClosingViewDone(static_cast<ClosingView *>(data));
  return G_SOURCE_REMOVE;
}

JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_Dispose(JNIEnv *env, jclass cls, jlong context) {
  FlutterWindow *w = reinterpret_cast<FlutterWindow *>(context);
  if (!w) return;
  const bool engine_window = w == g_one_engine_window;
  ClosingView *closing = nullptr;
  if (w->shared_view_id >= 0 && g_views.erase(w->shared_view_id) > 0 && g_views_channel != nullptr) {
    // Out of the app before its view leaves the engine.
    g_autoptr(FlValue) args = fl_value_new_map();
    fl_value_set_string_take(args, "viewId", fl_value_new_int(w->shared_view_id));
    if (w->top_window && GTK_IS_WIDGET(w->top_window)) {
      closing = new ClosingView{GTK_WIDGET(g_object_ref(w->top_window)), 2};
      g_closing_views++;
      fl_method_channel_invoke_method(g_views_channel, "closed", args, nullptr, on_view_closed_answered,
                                      closing);
      g_timeout_add(2000, on_view_closed_timeout, closing);
    } else {
      fl_method_channel_invoke_method(g_views_channel, "closed", args, nullptr, nullptr, nullptr);
    }
  }
  if (engine_window) {
    // The engine goes with this window. Java closes the shells' windows, its views, first.
    g_views.clear();
    if (g_views_channel != nullptr) {
      fl_method_channel_set_method_call_handler(g_views_channel, nullptr, nullptr, nullptr);
      g_clear_object(&g_views_channel);
    }
    g_one_engine = nullptr;
    g_one_engine_window = nullptr;
  }
  if (w->window_channel) {
    fl_method_channel_set_method_call_handler(w->window_channel, nullptr, nullptr, nullptr);
    g_clear_object(&w->window_channel);
  }
  ReleaseA11yChannel(w);
  if (w->top_window) {
    EngineHoldAtExit();
    // window surface: destroying the toplevel destroys the FlView, and the Display's window shuts
    // the engine down with it. A shell's window is a view of that engine, which the engine removes.
    //
    // Destroyed from the main loop rather than inline, because inline can be inside the engine's own
    // dispatch: a shell closed by a button *inside* it arrives as a platform message from the
    // engine. The handlers carry this struct, which is freed at the end of this call, so they are
    // disconnected first -- the destroy they would answer now happens later.
    //
    // Destroying the view raises BadAccess on glXMakeContextCurrent from inside Flutter's own
    // unrealize handler for any window that had been drawn into: see equo_x_error_handler.
    if (GTK_IS_WIDGET(w->top_window)) {
      g_signal_handlers_disconnect_by_data(w->top_window, w);
      gtk_widget_hide(w->top_window);
      if (engine_window && g_closing_views > 0)
        g_display_window_after_views = GTK_WIDGET(g_object_ref(w->top_window));
      else if (closing == nullptr)
        g_idle_add(destroy_window_idle, w->top_window);
    }
  } else {
    // embedded surface: detach the view from its SWT parent (keeping it alive).
    if (w->headless_window && GTK_IS_WIDGET(w->headless_window)) {
    } else if (w->view && GTK_IS_WIDGET(w->view)) {
      GtkWidget *parent = gtk_widget_get_parent(w->view);
      if (parent && GTK_IS_CONTAINER(parent)) {
        g_object_ref(w->view);
        gtk_container_remove(GTK_CONTAINER(parent), w->view);
      }
    }
  }
  delete w;
}

JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_SetBounds(JNIEnv *env, jclass cls, jlong context, jint x, jint y,
                                          jint width, jint height, jint vx, jint vy, jint vwidth,
                                          jint vheight) {
  FlutterWindow *w = reinterpret_cast<FlutterWindow *>(context);
  if (!w) return;
  if (w->top_window && GTK_IS_WINDOW(w->top_window)) {
    // (x, y) is the content's top-left, like on every other platform. GTK's default gravity
    // would place the decorated frame there instead, one title bar off. Wayland ignores window
    // positioning altogether; the size still applies.
    gtk_window_set_gravity(GTK_WINDOW(w->top_window), GDK_GRAVITY_STATIC);
    gtk_window_move(GTK_WINDOW(w->top_window), x, y);
    gtk_window_resize(GTK_WINDOW(w->top_window), width, height);
  } else if (w->view) {
    gtk_widget_set_size_request(w->view, vwidth, vheight);
  }
}

// Dispatches up to |maxMessages| pending GTK events (all of them when it is not positive), as the
// macOS and Windows bridges pump their OS loop: the engine's vsync and window events arrive there.
JNIEXPORT jint JNICALL
Java_dev_equo_swt_FlutterNative_PumpMessages(JNIEnv *env, jclass cls, jint maxMessages) {
  int count = 0;
  EngineTraceBegin("Equo::PumpMessages");
  while ((maxMessages <= 0 || count < maxMessages) && gtk_events_pending()) {
    gtk_main_iteration_do(FALSE);
    count++;
  }
  OpaquePresentRelease();
  EngineTraceEnd("Equo::PumpMessages");
  return count;
}

// The longest one Pump call dispatches for: about one frame at 60 Hz.
static constexpr gint64 kPumpBudgetUs = 16000;

// Pumps a window surface's event loop. Returns -2 once per user close gesture (the window is still
// up — "delete-event" was vetoed) and -1 once the window is really gone. Both are FlutterNative's
// pump contract; -2 is PUMP_CLOSE_REQUESTED there. The struct outlives a -1: Java keeps the handle
// and still asks it things until it calls Dispose, which frees it.
JNIEXPORT jint JNICALL
Java_dev_equo_swt_FlutterNative_Pump(JNIEnv *env, jclass cls, jlong context) {
  FlutterWindow *ctx = reinterpret_cast<FlutterWindow *>(context);
  int count = 0;
  EngineTraceBegin("Equo::Pump");
  // Bounded in time: an event can queue another (a frame drawn here can make the next one ready), and
  // then the queue never reads empty and the application's readAndDispatch loop never gets control back.
  // What is left is taken by the next call; an idle WaitEvents takes it at once.
  const gint64 deadline = g_get_monotonic_time() + kPumpBudgetUs;
  while (gtk_events_pending()) {
    gtk_main_iteration_do(FALSE);
    count++;
    if (ctx && ctx->closed) {
      break;
    }
    if (g_get_monotonic_time() >= deadline) {
      break;
    }
  }
  OpaquePresentRelease();
  EngineTraceEnd("Equo::Pump");
  if (ctx && ctx->closed) {
    if (ctx->window_channel) {
      fl_method_channel_set_method_call_handler(ctx->window_channel, nullptr, nullptr, nullptr);
      g_clear_object(&ctx->window_channel);
    }
    ReleaseA11yChannel(ctx);
    return -1;
  }
  if (ctx && ctx->close_requested) {
    ctx->close_requested = false;
    return -2;
  }
  return count;
}

// Blocks until an event is available or up to |millis| ms, then dispatches what's ready (idle sleep).
JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_WaitEvents(JNIEnv *env, jclass cls, jlong context, jint millis) {
  FlutterWindow *ctx = reinterpret_cast<FlutterWindow *>(context);
  if (ctx && ctx->closed) {
    return;
  }
  GMainContext *mc = g_main_context_default();
  GSource *timeout = g_timeout_source_new(millis < 0 ? 0 : (guint)millis);
  g_source_set_callback(
      timeout, [](gpointer) -> gboolean { return G_SOURCE_REMOVE; }, nullptr, nullptr);
  g_source_attach(timeout, mc);
  EngineTraceBegin("Equo::Wait");
  g_main_context_iteration(mc, TRUE);
  OpaquePresentRelease();
  EngineTraceEnd("Equo::Wait");
  g_source_destroy(timeout);
  g_source_unref(timeout);
}

// Ends a WaitEvents in progress from another thread — the SWT wake permit is a Java semaphore the
// GTK wait cannot observe. g_main_context_wakeup is the thread-safe half of the GLib API and is what
// native SWT's Display#wake calls.
JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_Wake(JNIEnv *env, jclass cls, jlong context) {
  g_main_context_wakeup(g_main_context_default());
}

JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_SetTitle(JNIEnv *env, jclass cls, jlong context, jstring title) {
  FlutterWindow *w = reinterpret_cast<FlutterWindow *>(context);
  const char *t = env->GetStringUTFChars(title, NULL);
  if (w && w->top_window && GTK_IS_WINDOW(w->top_window)) {
    gtk_window_set_title(GTK_WINDOW(w->top_window), t ? t : "");
  }
  env->ReleaseStringUTFChars(title, t);
}

// A toplevel's origin as last read from the server, until the window is configured, mapped,
// unmapped or realized again: on X11 gdk_window_get_origin is a round trip (XTranslateCoordinates),
// and Java asks on every turn of its event loop, so the GTK thread waited on the X server each time.
// A toplevel only moves by a ConfigureNotify (the window manager sends one for a move of its
// frame), which GTK reports as configure-event.
struct OriginCache {
  bool valid;
  gint x, y;
};

static constexpr char kOriginCacheKey[] = "dev.equo.swt.origin";

static gboolean ForgetOrigin(GtkWidget *widget, GdkEvent *, gpointer data) {
  static_cast<OriginCache *>(data)->valid = false;
  return FALSE;
}

static void ForgetOriginOn(GtkWidget *widget, gpointer data) {
  static_cast<OriginCache *>(data)->valid = false;
}

static OriginCache *OriginCacheOf(GtkWidget *window) {
  auto *cache = static_cast<OriginCache *>(g_object_get_data(G_OBJECT(window), kOriginCacheKey));
  if (cache != nullptr) return cache;
  cache = g_new0(OriginCache, 1);
  g_object_set_data_full(G_OBJECT(window), kOriginCacheKey, cache, g_free);
  g_signal_connect(window, "configure-event", G_CALLBACK(ForgetOrigin), cache);
  g_signal_connect(window, "map-event", G_CALLBACK(ForgetOrigin), cache);
  g_signal_connect(window, "unmap-event", G_CALLBACK(ForgetOrigin), cache);
  g_signal_connect(window, "realize", G_CALLBACK(ForgetOriginOn), cache);
  g_signal_connect(window, "unrealize", G_CALLBACK(ForgetOriginOn), cache);
  return cache;
}

// The window's CONTENT origin in screen coordinates, packed (x << 32) | (y & 0xFFFFFFFF), or
// LLONG_MIN when it cannot be told.
JNIEXPORT jlong JNICALL
Java_dev_equo_swt_FlutterNative_GetOrigin(JNIEnv *env, jclass cls, jlong context) {
  FlutterWindow *w = reinterpret_cast<FlutterWindow *>(context);
  if (!w || !w->top_window || !GTK_IS_WIDGET(w->top_window)) return LLONG_MIN;
  GdkWindow *gdk = gtk_widget_get_window(w->top_window);
  if (!gdk) return LLONG_MIN;
  OriginCache *cache = OriginCacheOf(w->top_window);
  if (!cache->valid) {
    gdk_window_get_origin(gdk, &cache->x, &cache->y);
    // Not kept before the window is shown: until it is mapped no configure-event tells of a move.
    cache->valid = gtk_widget_get_mapped(w->top_window);
  }
  return (static_cast<jlong>(cache->x) << 32)
         | (static_cast<jlong>(static_cast<guint32>(cache->y)));
}

// Every monitor's geometry then its work area, as x, y, width, height, then the scale GDK draws it
// at in percent, the primary first; null when GDK knows of none. In the application pixels
// gdk_window_get_origin reports, so a window's origin and the monitors it sits on compare directly.
JNIEXPORT jintArray JNICALL
Java_dev_equo_swt_FlutterNative_GetMonitors(JNIEnv *env, jclass cls) {
  GdkDisplay *display = gdk_display_get_default();
  if (!display) return nullptr;
  const int count = gdk_display_get_n_monitors(display);
  if (count <= 0) return nullptr;
  GdkMonitor *primary = gdk_display_get_primary_monitor(display);
  if (!primary) primary = gdk_display_get_monitor(display, 0);
  std::vector<jint> areas;
  auto add = [&areas](GdkMonitor *monitor) {
    GdkRectangle bounds, work;
    gdk_monitor_get_geometry(monitor, &bounds);
    gdk_monitor_get_workarea(monitor, &work);
    areas.insert(areas.end(), {bounds.x, bounds.y, bounds.width, bounds.height,
                               work.x, work.y, work.width, work.height,
                               gdk_monitor_get_scale_factor(monitor) * 100});
  };
  if (primary) add(primary);
  for (int i = 0; i < count; i++) {
    GdkMonitor *monitor = gdk_display_get_monitor(display, i);
    if (monitor && monitor != primary) add(monitor);
  }
  jintArray result = env->NewIntArray(static_cast<jsize>(areas.size()));
  if (!result) return nullptr;
  env->SetIntArrayRegion(result, 0, static_cast<jsize>(areas.size()), areas.data());
  return result;
}

// Sets GDK's window scale, which only its X11 backend lets an application change.
JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_SetWindowSystemZoom(JNIEnv *env, jclass cls, jint zoom) {
  GdkDisplay *display = gdk_display_get_default();
  if (!display || !GDK_IS_X11_DISPLAY(display) || zoom < 100) return;
  gdk_x11_display_set_window_scale(display, zoom / 100);
}

// The work area, and reading or moving the pointer, are asked of the Windows runner only; here they
// answer FlutterNative's "unknown".
JNIEXPORT jint JNICALL
Java_dev_equo_swt_FlutterNative_GetWorkAreaTop(JNIEnv *env, jclass cls, jlong context, jint x, jint y,
                                               jint width, jint height) {
  return INT_MIN;
}

JNIEXPORT jlong JNICALL
Java_dev_equo_swt_FlutterNative_GetCursorLocation(JNIEnv *env, jclass cls) {
  return LLONG_MIN;
}

JNIEXPORT jboolean JNICALL
Java_dev_equo_swt_FlutterNative_SetCursorLocation(JNIEnv *env, jclass cls, jint x, jint y) {
  return JNI_FALSE;
}

// Files to open reach a GTK application on its command line, not as events: there are none here.
JNIEXPORT jobjectArray JNICALL
Java_dev_equo_swt_FlutterNative_TakeOpenedDocuments(JNIEnv *env, jclass cls) {
  return nullptr;
}

// Whether the window holds the keyboard focus the OS grants. GTK tracks this per toplevel, so it
// answers for a window that is merely visible as well as one the user is working in.
JNIEXPORT jboolean JNICALL
Java_dev_equo_swt_FlutterNative_IsActive(JNIEnv *env, jclass cls, jlong context) {
  FlutterWindow *w = reinterpret_cast<FlutterWindow *>(context);
  if (!w || !w->top_window || !GTK_IS_WINDOW(w->top_window)) return JNI_FALSE;
  return gtk_window_is_active(GTK_WINDOW(w->top_window)) ? JNI_TRUE : JNI_FALSE;
}

// Hide, never destroy: a shell is hidden and re-shown freely during a layout, and rebuilding the
// window each time would cost a new engine and lose the window's position.
JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_SetVisible(JNIEnv *env, jclass cls, jlong context, jboolean visible) {
  FlutterWindow *w = reinterpret_cast<FlutterWindow *>(context);
  if (!w || !w->top_window || !GTK_IS_WIDGET(w->top_window)) return;
  if (visible) {
    gtk_widget_show(w->top_window);
  } else {
    gtk_widget_hide(w->top_window);
  }
}

// GTK windows are not given an owner yet: Initialize ignores it as well.
JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_SetOwner(JNIEnv *env, jclass cls, jlong context, jlong owner) {}

// state: 0 = restore/normal, 1 = maximized, 2 = minimized, 3 = fullscreen.
JNIEXPORT void JNICALL
Java_dev_equo_swt_FlutterNative_SetState(JNIEnv *env, jclass cls, jlong context, jint state) {
  FlutterWindow *w = reinterpret_cast<FlutterWindow *>(context);
  if (!w || !w->top_window || !GTK_IS_WINDOW(w->top_window)) return;
  GtkWindow *win = GTK_WINDOW(w->top_window);
  switch (state) {
    case 1:
      gtk_window_maximize(win);
      gtk_window_deiconify(win);
      break;
    case 2:
      gtk_window_iconify(win);
      break;
    case 3:
      gtk_window_fullscreen(win);
      gtk_window_deiconify(win);
      break;
    default:
      gtk_window_unfullscreen(win);
      gtk_window_unmaximize(win);
      gtk_window_deiconify(win);
      break;
  }
}
