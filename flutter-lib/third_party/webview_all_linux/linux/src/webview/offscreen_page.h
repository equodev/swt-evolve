#ifndef WEBVIEW_ALL_LINUX_OFFSCREEN_PAGE_H_
#define WEBVIEW_ALL_LINUX_OFFSCREEN_PAGE_H_

#include "plugin/webview_all_linux_plugin_private.h"

// The page of a WebView, laid out in a window that is never on screen and drawn by Flutter as a texture.
struct OffscreenPage;

OffscreenPage *offscreen_page_new(LinuxWebView *webview);
void offscreen_page_free(OffscreenPage *page);
int64_t offscreen_page_texture_id(OffscreenPage *page);
// Shows the page at webview's frame in view, a Flutter view's surface, or hides it.
void offscreen_page_set_frame(OffscreenPage *page, GtkWidget *view);
void offscreen_page_set_background(OffscreenPage *page, const GdkRGBA *color);
void offscreen_page_pointer(OffscreenPage *page, FlValue *args);
void offscreen_page_set_focused(OffscreenPage *page, gboolean focused);

#endif // WEBVIEW_ALL_LINUX_OFFSCREEN_PAGE_H_
