#include "webview/offscreen_page.h"

#include "common/method_channel_utils.h"
#include "webview/webview_internal.h"

#include <epoxy/gl.h>

#include <algorithm>
#include <cstring>
#include <mutex>
#include <vector>

namespace {

// The newest frame of a page. The GTK thread draws it, the raster thread uploads it.
struct Frame {
  std::mutex lock;
  cairo_surface_t *image = nullptr;
  cairo_rectangle_int_t dirty = {0, 0, 0, 0};
  GLuint name = 0;
  int texture_width = 0;
  int texture_height = 0;

  ~Frame() {
    if (image != nullptr) cairo_surface_destroy(image);
  }
};

} // namespace

G_DECLARE_FINAL_TYPE(PageTexture, page_texture, PAGE, TEXTURE, FlTextureGL)

struct ClosedPages;

struct _PageTexture {
  FlTextureGL parent_instance;
  Frame *frame;
  ClosedPages *closed;
  guint64 closed_seen;  // the pages closed by this one's last upload, or by its creation
};

G_DEFINE_TYPE(PageTexture, page_texture, fl_texture_gl_get_type())

// The textures of an engine's closed pages, oldest first. The raster thread may be using one when its page closes, and
// only that thread has the GL context to delete it in.
struct ClosedPages {
  struct Entry {
    PageTexture *texture;
    guint64 number;
  };
  std::mutex lock;
  std::vector<Entry> pages;
  guint64 count = 0;  // of all the pages closed so far

  ~ClosedPages() {
    for (const Entry &page : pages) g_object_unref(page.texture);
  }
};

static ClosedPages *closed_pages(FlTextureRegistrar *registrar) {
  auto *closed = static_cast<ClosedPages *>(g_object_get_data(G_OBJECT(registrar), "closed-pages"));
  if (closed == nullptr) {
    closed = new ClosedPages();
    g_object_set_data_full(G_OBJECT(registrar), "closed-pages", closed,
                           [](gpointer data) { delete static_cast<ClosedPages *>(data); });
  }
  return closed;
}

static PageTexture *page_texture_new(FlTextureRegistrar *registrar) {
  auto *self = PAGE_TEXTURE(g_object_new(page_texture_get_type(), nullptr));
  self->closed = closed_pages(registrar);
  std::lock_guard<std::mutex> guard(self->closed->lock);
  self->closed_seen = self->closed->count;
  return self;
}

// Takes over the caller's reference to an unregistered texture.
static void page_texture_close(PageTexture *self) {
  {
    std::lock_guard<std::mutex> guard(self->frame->lock);
    g_clear_pointer(&self->frame->image, cairo_surface_destroy);
  }
  std::lock_guard<std::mutex> guard(self->closed->lock);
  self->closed->pages.push_back({self, ++self->closed->count});
}

// On the raster thread. A page closed since this texture's last upload may be in the frame being drawn: it waits for
// the next one.
static void delete_closed_pages(PageTexture *self) {
  std::vector<ClosedPages::Entry> done;
  {
    std::lock_guard<std::mutex> guard(self->closed->lock);
    auto &pages = self->closed->pages;
    auto end = pages.begin();
    while (end != pages.end() && end->number <= self->closed_seen) ++end;
    done.assign(pages.begin(), end);
    pages.erase(pages.begin(), end);
    self->closed_seen = self->closed->count;
  }
  for (const ClosedPages::Entry &page : done) {
    if (page.texture->frame->name != 0) glDeleteTextures(1, &page.texture->frame->name);
    g_object_unref(page.texture);
  }
}

static gboolean page_texture_populate(FlTextureGL *texture, uint32_t *target, uint32_t *name,
                                      uint32_t *width, uint32_t *height, GError **) {
  delete_closed_pages(PAGE_TEXTURE(texture));
  Frame *frame = PAGE_TEXTURE(texture)->frame;
  std::lock_guard<std::mutex> guard(frame->lock);
  // One transparent pixel until the page is drawn.
  static const unsigned char blank[4] = {0, 0, 0, 0};
  const bool drawn = frame->image != nullptr;
  const int w = drawn ? cairo_image_surface_get_width(frame->image) : 1;
  const int h = drawn ? cairo_image_surface_get_height(frame->image) : 1;
  const int stride = drawn ? cairo_image_surface_get_stride(frame->image) : 4;
  const unsigned char *data = drawn ? cairo_image_surface_get_data(frame->image) : blank;
  static const bool desktop = epoxy_is_desktop_gl();
  const GLint internal = desktop ? GL_RGBA8 : GL_BGRA_EXT;
  if (frame->name == 0) {
    glGenTextures(1, &frame->name);
    glBindTexture(GL_TEXTURE_2D, frame->name);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
  } else {
    glBindTexture(GL_TEXTURE_2D, frame->name);
  }
  glPixelStorei(GL_UNPACK_ROW_LENGTH, stride / 4);
  if (frame->texture_width != w || frame->texture_height != h) {
    glTexImage2D(GL_TEXTURE_2D, 0, internal, w, h, 0, GL_BGRA, GL_UNSIGNED_BYTE, data);
    frame->texture_width = w;
    frame->texture_height = h;
  } else if (frame->dirty.width > 0) {
    const cairo_rectangle_int_t &d = frame->dirty;
    glTexSubImage2D(GL_TEXTURE_2D, 0, d.x, d.y, d.width, d.height, GL_BGRA, GL_UNSIGNED_BYTE,
                    data + static_cast<gsize>(d.y) * stride + static_cast<gsize>(d.x) * 4);
  }
  glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
  frame->dirty = {0, 0, 0, 0};
  *target = GL_TEXTURE_2D;
  *name = frame->name;
  *width = w;
  *height = h;
  return TRUE;
}

static void page_texture_finalize(GObject *object) {
  delete PAGE_TEXTURE(object)->frame;
  G_OBJECT_CLASS(page_texture_parent_class)->finalize(object);
}

static void page_texture_class_init(PageTextureClass *klass) {
  FL_TEXTURE_GL_CLASS(klass)->populate = page_texture_populate;
  G_OBJECT_CLASS(klass)->finalize = page_texture_finalize;
}

static void page_texture_init(PageTexture *self) { self->frame = new Frame(); }

// Never shown: lists the page for a screen reader in the window it is seen in.
G_DECLARE_FINAL_TYPE(PageEntry, page_entry, PAGE, ENTRY, GtkWidget)

struct _PageEntry {
  GtkWidget parent_instance;
  GtkWidget *web_view;
};

G_DEFINE_TYPE(PageEntry, page_entry, GTK_TYPE_WIDGET)

static AtkObject *page_entry_get_accessible(GtkWidget *widget) {
  return gtk_widget_get_accessible(PAGE_ENTRY(widget)->web_view);
}

static void page_entry_finalize(GObject *object) {
  g_object_unref(PAGE_ENTRY(object)->web_view);
  G_OBJECT_CLASS(page_entry_parent_class)->finalize(object);
}

static void page_entry_class_init(PageEntryClass *klass) {
  GTK_WIDGET_CLASS(klass)->get_accessible = page_entry_get_accessible;
  G_OBJECT_CLASS(klass)->finalize = page_entry_finalize;
}

static void page_entry_init(PageEntry *self) {
  gtk_widget_set_has_window(GTK_WIDGET(self), FALSE);
  gtk_widget_set_no_show_all(GTK_WIDGET(self), TRUE);
}

struct OffscreenPage {
  LinuxWebView *webview = nullptr;
  GtkWidget *window = nullptr;
  GtkWidget *entry = nullptr;  // in view's window
  PageTexture *texture = nullptr;
  FlTextureRegistrar *registrar = nullptr;
  GtkWidget *view = nullptr;      // the Flutter surface the page is drawn in
  GtkWidget *toplevel = nullptr;  // its window, while the page is focused
  gboolean focused = FALSE;
  gboolean pointer_inside = FALSE;
  gboolean drag_inside = FALSE;
  GdkEvent *last_press = nullptr;
  guint32 event_time = 0;  // of the last event view got
  guint32 press_time = 0;  // of the last press view got
  gboolean has_document = FALSE;
  GdkRGBA background = {1, 1, 1, 1};  // of the page, once it has a document
};

namespace {

GtkWidget *web_widget(OffscreenPage *page) { return GTK_WIDGET(page->webview->web_view); }

// Draws the page into the frame's image instead of its window, where it would have to be read back.
gboolean draw_cb(GtkWidget *widget, cairo_t *cr, gpointer user_data) {
  auto *page = static_cast<OffscreenPage *>(user_data);
  const int scale = gtk_widget_get_scale_factor(widget);
  const int width = gtk_widget_get_allocated_width(widget) * scale;
  const int height = gtk_widget_get_allocated_height(widget) * scale;
  if (width <= 0 || height <= 0) return TRUE;
  cairo_rectangle_int_t clip;
  Frame *frame = page->texture->frame;
  {
    std::lock_guard<std::mutex> guard(frame->lock);
    bool whole = false;
    if (frame->image == nullptr || cairo_image_surface_get_width(frame->image) != width ||
        cairo_image_surface_get_height(frame->image) != height) {
      if (frame->image != nullptr) cairo_surface_destroy(frame->image);
      frame->image = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width, height);
      cairo_surface_set_device_scale(frame->image, scale, scale);
      whole = true;
    }
    if (!gdk_cairo_get_clip_rectangle(cr, &clip) || whole) clip = {0, 0, width / scale, height / scale};
    cairo_t *image_cr = cairo_create(frame->image);
    gdk_cairo_rectangle(image_cr, &clip);
    cairo_clip(image_cr);
    GTK_WIDGET_GET_CLASS(widget)->draw(widget, image_cr);
    cairo_destroy(image_cr);
    cairo_surface_flush(frame->image);
    cairo_rectangle_int_t bounds = {0, 0, width, height};
    cairo_rectangle_int_t drawn = {clip.x * scale, clip.y * scale, clip.width * scale, clip.height * scale};
    gdk_rectangle_intersect(&drawn, &bounds, &drawn);
    if (frame->dirty.width > 0) {
      gdk_rectangle_union(&frame->dirty, &drawn, &frame->dirty);
    } else {
      frame->dirty = drawn;
    }
  }
  fl_texture_registrar_mark_texture_frame_available(page->registrar, FL_TEXTURE(page->texture));
  return TRUE;
}

// Where the page is, for what WebKit places on the screen itself: a <select> list, a context menu, an input
// method's candidates.
void to_embedder_cb(GdkWindow *, double x, double y, double *embedder_x, double *embedder_y, gpointer user_data) {
  auto *page = static_cast<OffscreenPage *>(user_data);
  *embedder_x = x + page->webview->frame_x;
  *embedder_y = y + page->webview->frame_y;
}

void from_embedder_cb(GdkWindow *, double embedder_x, double embedder_y, double *x, double *y, gpointer user_data) {
  auto *page = static_cast<OffscreenPage *>(user_data);
  *x = embedder_x - page->webview->frame_x;
  *y = embedder_y - page->webview->frame_y;
}

void show_cursor(OffscreenPage *page) {
  GdkWindow *window = gtk_widget_get_window(web_widget(page));
  if (!page->pointer_inside || window == nullptr || page->view == nullptr) return;
  GdkWindow *shown = gtk_widget_get_window(gtk_widget_get_toplevel(page->view));
  if (shown != nullptr) gdk_window_set_cursor(shown, gdk_window_get_cursor(window));
}

void web_view_realize_cb(GtkWidget *widget, gpointer user_data) {
  g_signal_connect_swapped(gtk_widget_get_window(widget), "notify::cursor", G_CALLBACK(show_cursor), user_data);
}

// The page's tooltip, shown by the Flutter surface the pointer is really over.
gboolean query_tooltip_cb(GtkWidget *, gint x, gint y, gboolean keyboard, GtkTooltip *tooltip, gpointer user_data) {
  auto *page = static_cast<OffscreenPage *>(user_data);
  if (!page->pointer_inside) return FALSE;
  gboolean shown = FALSE;
  g_signal_emit_by_name(web_widget(page), "query-tooltip", x - page->webview->frame_x, y - page->webview->frame_y,
                        keyboard, tooltip, &shown);
  const GdkRectangle here = {x, y, 1, 1};
  if (shown) gtk_tooltip_set_tip_area(tooltip, &here);
  return shown;
}

// The display server's own time, which GTK compares with later events' and grabs with. Dart's is another clock.
gboolean view_event_cb(GtkWidget *, GdkEvent *event, gpointer user_data) {
  auto *page = static_cast<OffscreenPage *>(user_data);
  const guint32 time = gdk_event_get_time(event);
  if (time != GDK_CURRENT_TIME) page->event_time = time;
  if (event->type == GDK_BUTTON_PRESS) page->press_time = time;
  return FALSE;
}

// Tab past the page's last field, or Shift+Tab past its first: the focus moves on in the Flutter view.
gboolean take_focus_cb(GtkWidget *, GtkDirectionType direction, gpointer user_data) {
  auto *page = static_cast<OffscreenPage *>(user_data);
  FlValue *event = fl_value_new_map();
  fl_value_set_string_take(event, "type", fl_value_new_string("takeFocus"));
  fl_value_set_string_take(event, "forward", fl_value_new_bool(direction != GTK_DIR_TAB_BACKWARD));
  send_event(page->webview, event);
  return TRUE;
}

// Whether the page is at a point of the view.
gboolean is_page_at(OffscreenPage *page, gint x, gint y) {
  const LinuxWebView *webview = page->webview;
  const GdkRectangle frame = {webview->frame_x, webview->frame_y, webview->frame_width, webview->frame_height};
  const GdkRectangle at = {x, y, 1, 1};
  return webview->visible && gdk_rectangle_intersect(&frame, &at, nullptr);
}

// What is dragged over the page reaches the view, a window on the screen, and is handed to the web view, which
// answers it through the drag's context.
void leave_drag(OffscreenPage *page, GdkDragContext *context, guint time) {
  if (!page->drag_inside) return;
  page->drag_inside = FALSE;
  g_signal_emit_by_name(web_widget(page), "drag-leave", context, time);
}

gboolean drag_motion_cb(GtkWidget *, GdkDragContext *context, gint x, gint y, guint time, gpointer user_data) {
  auto *page = static_cast<OffscreenPage *>(user_data);
  if (!is_page_at(page, x, y)) {
    leave_drag(page, context, time);
    return FALSE;
  }
  page->drag_inside = TRUE;
  gboolean handled = FALSE;
  g_signal_emit_by_name(web_widget(page), "drag-motion", context, x - page->webview->frame_x,
                        y - page->webview->frame_y, time, &handled);
  return handled;
}

void drag_leave_cb(GtkWidget *, GdkDragContext *context, guint time, gpointer user_data) {
  leave_drag(static_cast<OffscreenPage *>(user_data), context, time);
}

gboolean drag_drop_cb(GtkWidget *, GdkDragContext *context, gint x, gint y, guint time, gpointer user_data) {
  auto *page = static_cast<OffscreenPage *>(user_data);
  if (!is_page_at(page, x, y)) return FALSE;
  page->drag_inside = FALSE;
  gboolean handled = FALSE;
  g_signal_emit_by_name(web_widget(page), "drag-drop", context, x - page->webview->frame_x,
                        y - page->webview->frame_y, time, &handled);
  return handled;
}

// The runner puts every Flutter view in an overlay. In any other parent the page stays listed as a window.
void list_page(OffscreenPage *page) {
  GtkWidget *flutter_view = gtk_widget_get_ancestor(page->view, fl_view_get_type());
  GtkWidget *overlay = flutter_view != nullptr ? gtk_widget_get_parent(flutter_view) : nullptr;
  if (!GTK_IS_OVERLAY(overlay)) return;
  auto *entry = PAGE_ENTRY(g_object_new(page_entry_get_type(), nullptr));
  entry->web_view = GTK_WIDGET(g_object_ref(web_widget(page)));
  g_set_weak_pointer(&page->entry, GTK_WIDGET(entry));
  gtk_overlay_add_overlay(GTK_OVERLAY(overlay), page->entry);
  atk_object_set_parent(gtk_widget_get_accessible(web_widget(page)), gtk_widget_get_accessible(overlay));
  // GTK leaves a window with this role out of the application's.
  atk_object_set_role(gtk_widget_get_accessible(page->window), ATK_ROLE_REDUNDANT_OBJECT);
}

void leave_view(OffscreenPage *page) {
  if (page->entry != nullptr) gtk_widget_destroy(page->entry);
  if (page->view == nullptr) return;
  g_signal_handlers_disconnect_by_data(page->view, page);
  g_object_remove_weak_pointer(G_OBJECT(page->view), reinterpret_cast<gpointer *>(&page->view));
  page->view = nullptr;
}

void option_item_cb(GtkMenuItem *item, gpointer user_data) {
  auto *options = static_cast<WebKitOptionMenu *>(user_data);
  const guint index = GPOINTER_TO_UINT(g_object_get_data(G_OBJECT(item), "option"));
  webkit_option_menu_activate_item(options, index);
}

void option_menu_done_cb(GtkMenuShell *menu, gpointer user_data) {
  webkit_option_menu_close(static_cast<WebKitOptionMenu *>(user_data));
  // Destroyed once the signal is over.
  g_idle_add_full(G_PRIORITY_DEFAULT_IDLE, [](gpointer widget) -> gboolean {
    gtk_widget_destroy(GTK_WIDGET(widget));
    return G_SOURCE_REMOVE;
  }, g_object_ref(menu), g_object_unref);
}

// The page removed the element or went away. The menu's own end closes the options too, with the menu hidden by then.
void option_menu_close_cb(GtkMenuShell *menu) {
  if (gtk_widget_get_visible(GTK_WIDGET(menu))) gtk_menu_shell_cancel(menu);
}

// The list of a <select>. WebKit's own is placed only over a window on the screen.
gboolean show_option_menu_cb(WebKitWebView *, WebKitOptionMenu *options, GdkEvent *event, GdkRectangle *rect,
                             gpointer user_data) {
  auto *page = static_cast<OffscreenPage *>(user_data);
  if (page->view == nullptr || gtk_widget_get_window(page->view) == nullptr) return FALSE;
  GtkWidget *menu = gtk_menu_new();
  gtk_widget_set_size_request(menu, rect->width, -1);
  GtkWidget *selected = nullptr;
  for (guint i = 0; i < webkit_option_menu_get_n_items(options); i++) {
    WebKitOptionMenuItem *option = webkit_option_menu_get_item(options, i);
    const gchar *label = webkit_option_menu_item_get_label(option);
    GtkWidget *item = gtk_menu_item_new_with_label(label != nullptr ? label : "");
    gtk_widget_set_tooltip_text(item, webkit_option_menu_item_get_tooltip(option));
    gtk_widget_set_sensitive(item, webkit_option_menu_item_is_enabled(option) &&
                                       !webkit_option_menu_item_is_group_label(option));
    if (webkit_option_menu_item_is_selected(option)) selected = item;
    g_object_set_data(G_OBJECT(item), "option", GUINT_TO_POINTER(i));
    g_signal_connect_data(item, "activate", G_CALLBACK(option_item_cb), g_object_ref(options),
                          [](gpointer data, GClosure *) { g_object_unref(data); }, static_cast<GConnectFlags>(0));
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), item);
  }
  g_signal_connect_data(menu, "selection-done", G_CALLBACK(option_menu_done_cb), g_object_ref(options),
                        [](gpointer data, GClosure *) { g_object_unref(data); }, static_cast<GConnectFlags>(0));
  g_signal_connect_object(options, "close", G_CALLBACK(option_menu_close_cb), menu, G_CONNECT_SWAPPED);
  gtk_widget_show_all(menu);
  gtk_menu_attach_to_widget(GTK_MENU(menu), page->view, nullptr);
  GdkRectangle anchor = {rect->x + page->webview->frame_x, rect->y + page->webview->frame_y, rect->width,
                         rect->height};
  gtk_menu_popup_at_rect(GTK_MENU(menu), gtk_widget_get_window(page->view), &anchor, GDK_GRAVITY_SOUTH_WEST,
                         GDK_GRAVITY_NORTH_WEST, event != nullptr ? event : page->last_press);
  if (selected != nullptr) gtk_menu_shell_select_item(GTK_MENU_SHELL(menu), selected);
  return TRUE;
}

// The file, colour and print dialogs on the screen, by GTK's type name; WebKit's have no other mark.
std::vector<GtkWindow *> shown_dialogs() {
  std::vector<GtkWindow *> dialogs;
  GList *toplevels = gtk_window_list_toplevels();
  for (GList *item = toplevels; item != nullptr; item = item->next) {
    const gchar *type = G_OBJECT_TYPE_NAME(item->data);
    if (gtk_widget_get_visible(GTK_WIDGET(item->data)) &&
        (g_str_equal(type, "GtkFileChooserDialog") || g_str_equal(type, "GtkColorChooserDialog") ||
         g_str_equal(type, "GtkPrintUnixDialog"))) {
      dialogs.push_back(GTK_WINDOW(item->data));
    }
  }
  g_list_free(toplevels);
  return dialogs;
}

struct NewDialog {
  GtkWindow *parent;
  std::vector<GtkWindow *> others;  // open before it
};

// A file, colour or print dialog. WebKit opens its own right after this signal, with no parent when the page's window
// is not on the screen: it could end up behind the window the page is in.
gboolean give_dialog_parent_cb(WebKitWebView *, GObject *, gpointer user_data) {
  auto *page = static_cast<OffscreenPage *>(user_data);
  GtkWidget *toplevel = page->view != nullptr ? gtk_widget_get_toplevel(page->view) : nullptr;
  if (!GTK_IS_WINDOW(toplevel)) return FALSE;
  auto *opened = new NewDialog{GTK_WINDOW(g_object_ref(toplevel)), shown_dialogs()};
  for (GtkWindow *other : opened->others) g_object_ref(other);
  g_idle_add_full(G_PRIORITY_DEFAULT, [](gpointer data) -> gboolean {
    auto *opened = static_cast<NewDialog *>(data);
    for (GtkWindow *dialog : shown_dialogs()) {
      const auto &others = opened->others;
      if (std::find(others.begin(), others.end(), dialog) != others.end()) continue;
      if (gtk_window_get_transient_for(dialog) != nullptr) continue;
      gtk_window_set_transient_for(dialog, opened->parent);
      if (g_str_equal(G_OBJECT_TYPE_NAME(dialog), "GtkFileChooserDialog")) gtk_window_set_modal(dialog, TRUE);
    }
    return G_SOURCE_REMOVE;
  }, opened, [](gpointer data) {
    auto *opened = static_cast<NewDialog *>(data);
    for (GtkWindow *other : opened->others) g_object_unref(other);
    g_object_unref(opened->parent);
    delete opened;
  });
  return FALSE;
}

void load_changed_cb(WebKitWebView *web_view, WebKitLoadEvent event, gpointer user_data) {
  auto *page = static_cast<OffscreenPage *>(user_data);
  if (event != WEBKIT_LOAD_COMMITTED || page->has_document) return;
  page->has_document = TRUE;
  webkit_web_view_set_background_color(web_view, &page->background);
}

GdkEvent *new_event(OffscreenPage *page, GdkEventType type) {
  GdkEvent *event = gdk_event_new(type);
  event->any.window = GDK_WINDOW(g_object_ref(gtk_widget_get_window(web_widget(page))));
  return event;
}

// To the web view itself: GtkWindow's own handling of a focus change asks the X server about the window, which an
// offscreen one is not.
void send_focus(OffscreenPage *page, gboolean in) {
  GtkWidget *widget = web_widget(page);
  if (gtk_widget_get_window(widget) == nullptr || gtk_widget_has_focus(widget) == in) return;
  GdkEvent *event = new_event(page, GDK_FOCUS_CHANGE);
  event->focus_change.in = in;
  gtk_widget_send_focus_change(widget, event);
  gdk_event_free(event);
}

gboolean toplevel_key_cb(GtkWidget *, GdkEventKey *key, gpointer user_data) {
  auto *page = static_cast<OffscreenPage *>(user_data);
  GdkWindow *window = gtk_widget_get_window(web_widget(page));
  if (window == nullptr) return FALSE;
  GdkEvent *event = gdk_event_copy(reinterpret_cast<GdkEvent *>(key));
  g_set_object(&event->key.window, window);
  const gboolean handled = gtk_widget_event(web_widget(page), event);
  gdk_event_free(event);
  return handled;
}

void toplevel_active_cb(GtkWindow *toplevel, GParamSpec *, gpointer user_data) {
  send_focus(static_cast<OffscreenPage *>(user_data), gtk_window_is_active(toplevel));
}

guint modifiers(OffscreenPage *page, gint64 buttons) {
  guint state = gdk_keymap_get_modifier_state(gdk_keymap_get_for_display(gtk_widget_get_display(page->window)));
  if (buttons & 1) state |= GDK_BUTTON1_MASK;
  if (buttons & 2) state |= GDK_BUTTON3_MASK;
  if (buttons & 4) state |= GDK_BUTTON2_MASK;
  return state;
}

} // namespace

OffscreenPage *offscreen_page_new(LinuxWebView *webview) {
  auto *page = new OffscreenPage();
  page->webview = webview;
  page->registrar = FL_TEXTURE_REGISTRAR(
      g_object_ref(fl_plugin_registrar_get_texture_registrar(webview->plugin->registrar)));
  page->texture = page_texture_new(page->registrar);
  fl_texture_registrar_register_texture(page->registrar, FL_TEXTURE(page->texture));
  page->window = gtk_offscreen_window_new();
  gtk_container_add(GTK_CONTAINER(page->window), GTK_WIDGET(webview->web_view));
  g_signal_connect(page->window, "focus", G_CALLBACK(take_focus_cb), page);
  g_signal_connect(webview->web_view, "draw", G_CALLBACK(draw_cb), page);
  g_signal_connect(webview->web_view, "show-option-menu", G_CALLBACK(show_option_menu_cb), page);
  g_signal_connect(webview->web_view, "run-file-chooser", G_CALLBACK(give_dialog_parent_cb), page);
  g_signal_connect(webview->web_view, "run-color-chooser", G_CALLBACK(give_dialog_parent_cb), page);
  g_signal_connect(webview->web_view, "print", G_CALLBACK(give_dialog_parent_cb), page);
  g_signal_connect_after(webview->web_view, "realize", G_CALLBACK(web_view_realize_cb), page);
  g_signal_connect(webview->web_view, "load-changed", G_CALLBACK(load_changed_cb), page);
  // Off the screen, WebKit draws a page with no document yet as opaque black, unless its background is transparent.
  const GdkRGBA transparent = {0, 0, 0, 0};
  webkit_web_view_set_background_color(webview->web_view, &transparent);
  return page;
}

void offscreen_page_set_background(OffscreenPage *page, const GdkRGBA *color) {
  page->background = *color;
  if (page->has_document) webkit_web_view_set_background_color(page->webview->web_view, color);
}

int64_t offscreen_page_texture_id(OffscreenPage *page) { return fl_texture_get_id(FL_TEXTURE(page->texture)); }

void offscreen_page_free(OffscreenPage *page) {
  offscreen_page_set_focused(page, FALSE);
  g_signal_handlers_disconnect_by_data(page->webview->web_view, page);
  leave_view(page);
  g_clear_pointer(&page->last_press, gdk_event_free);
  gtk_widget_destroy(page->window);
  fl_texture_registrar_unregister_texture(page->registrar, FL_TEXTURE(page->texture));
  page_texture_close(page->texture);
  g_object_unref(page->registrar);
  delete page;
}

void offscreen_page_set_frame(OffscreenPage *page, GtkWidget *view) {
  LinuxWebView *webview = page->webview;
  if (!webview->visible) {
    gtk_widget_hide(page->window);
    return;
  }
  GtkWidget *widget = web_widget(page);
  gtk_widget_set_size_request(widget, webview->frame_width, webview->frame_height);
  gtk_window_resize(GTK_WINDOW(page->window), webview->frame_width, webview->frame_height);
  gtk_widget_show(widget);
  gtk_widget_realize(page->window);
  GdkWindow *window = gtk_widget_get_window(page->window);
  if (page->view != view) {
    leave_view(page);
    page->view = view;
    gtk_widget_set_has_tooltip(view, TRUE);
    g_signal_connect(view, "event", G_CALLBACK(view_event_cb), page);
    if (gtk_drag_dest_get_target_list(view) == nullptr) {
      gtk_drag_dest_set(view, static_cast<GtkDestDefaults>(0), nullptr, 0,
                        static_cast<GdkDragAction>(GDK_ACTION_COPY | GDK_ACTION_MOVE | GDK_ACTION_LINK));
    }
    g_signal_connect(view, "drag-motion", G_CALLBACK(drag_motion_cb), page);
    g_signal_connect(view, "drag-leave", G_CALLBACK(drag_leave_cb), page);
    g_signal_connect(view, "drag-drop", G_CALLBACK(drag_drop_cb), page);
    g_signal_connect(view, "query-tooltip", G_CALLBACK(query_tooltip_cb), page);
    g_object_add_weak_pointer(G_OBJECT(view), reinterpret_cast<gpointer *>(&page->view));
    g_signal_handlers_disconnect_by_data(window, page);
    g_signal_connect(window, "to-embedder", G_CALLBACK(to_embedder_cb), page);
    g_signal_connect(window, "from-embedder", G_CALLBACK(from_embedder_cb), page);
    gdk_offscreen_window_set_embedder(window, gtk_widget_get_window(view));
    list_page(page);
  }
  gdk_window_geometry_changed(window);
  gtk_widget_show(page->window);
}

void offscreen_page_pointer(OffscreenPage *page, FlValue *args) {
  GtkWidget *widget = web_widget(page);
  if (gtk_widget_get_window(widget) == nullptr || page->view == nullptr) return;
  const gchar *type = map_lookup_string(args, "type");
  if (type == nullptr) return;
  const double x = map_lookup_double(args, "x", 0);
  const double y = map_lookup_double(args, "y", 0);
  const guint32 time = strcmp(type, "down") == 0 ? page->press_time : page->event_time;
  const guint state = modifiers(page, map_lookup_int(args, "buttons", 0));
  int root_x, root_y;
  gdk_window_get_root_coords(gtk_widget_get_window(widget), static_cast<int>(x), static_cast<int>(y), &root_x, &root_y);
  GdkEvent *event = nullptr;
  if (strcmp(type, "down") == 0 || strcmp(type, "up") == 0) {
    event = new_event(page, strcmp(type, "down") == 0 ? GDK_BUTTON_PRESS : GDK_BUTTON_RELEASE);
    event->button.button = map_lookup_int(args, "button", 1);
    event->button.x = x;
    event->button.y = y;
    event->button.x_root = root_x;
    event->button.y_root = root_y;
    event->button.time = time;
    event->button.state = state;
  } else if (strcmp(type, "move") == 0) {
    event = new_event(page, GDK_MOTION_NOTIFY);
    event->motion.x = x;
    event->motion.y = y;
    event->motion.x_root = root_x;
    event->motion.y_root = root_y;
    event->motion.time = time;
    event->motion.state = state;
  } else if (strcmp(type, "scroll") == 0) {
    event = new_event(page, GDK_SCROLL);
    event->scroll.direction = GDK_SCROLL_SMOOTH;
    event->scroll.delta_x = map_lookup_double(args, "dx", 0);
    event->scroll.delta_y = map_lookup_double(args, "dy", 0);
    event->scroll.is_stop = map_lookup_bool(args, "stop", FALSE);
    event->scroll.x = x;
    event->scroll.y = y;
    event->scroll.x_root = root_x;
    event->scroll.y_root = root_y;
    event->scroll.time = time;
    event->scroll.state = state;
  } else {
    page->pointer_inside = strcmp(type, "enter") == 0;
    event = new_event(page, page->pointer_inside ? GDK_ENTER_NOTIFY : GDK_LEAVE_NOTIFY);
    event->crossing.x = x;
    event->crossing.y = y;
    event->crossing.x_root = root_x;
    event->crossing.y_root = root_y;
    event->crossing.time = time;
    event->crossing.state = state;
    event->crossing.detail = GDK_NOTIFY_ANCESTOR;
    show_cursor(page);
  }
  gdk_event_set_device(event, gdk_seat_get_pointer(gdk_display_get_default_seat(gtk_widget_get_display(widget))));
  if (event->type == GDK_BUTTON_PRESS) {
    g_clear_pointer(&page->last_press, gdk_event_free);
    page->last_press = gdk_event_copy(event);
  }
  // Not gtk_main_do_event: a menu the press opened has the grab, and would take the release as a click outside it.
  gtk_widget_event(widget, event);
  gdk_event_free(event);
}

void offscreen_page_set_focused(OffscreenPage *page, gboolean focused) {
  if (page->focused == focused || (focused && page->view == nullptr)) return;
  page->focused = focused;
  if (focused) {
    page->toplevel = gtk_widget_get_toplevel(page->view);
    g_object_add_weak_pointer(G_OBJECT(page->toplevel), reinterpret_cast<gpointer *>(&page->toplevel));
    g_signal_connect(page->toplevel, "key-press-event", G_CALLBACK(toplevel_key_cb), page);
    g_signal_connect(page->toplevel, "key-release-event", G_CALLBACK(toplevel_key_cb), page);
    g_signal_connect(page->toplevel, "notify::is-active", G_CALLBACK(toplevel_active_cb), page);
    gtk_widget_grab_focus(web_widget(page));
  } else if (page->toplevel != nullptr) {
    g_signal_handlers_disconnect_by_data(page->toplevel, page);
    g_object_remove_weak_pointer(G_OBJECT(page->toplevel), reinterpret_cast<gpointer *>(&page->toplevel));
    page->toplevel = nullptr;
  }
  send_focus(page, focused);
}
