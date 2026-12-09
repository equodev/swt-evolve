// GDK 3.24 makes a window's GLX context only from an fbconfig on the window's own visual
// (find_fbconfig_for_visual). Some GLX implementations have none for the default depth-24 visual but
// do for the depth-32 RGBA one, and the window stays black; such a window is moved to the RGBA visual.
// NVIDIA's render offload has none for either, only for visuals of its own: the window then takes one
// of those, of the default visual's depth and colour layout.

#include "glx_visual.h"

#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <dlfcn.h>
#include <gdk/gdkx.h>

namespace {

typedef struct __GLXFBConfigRec *GLXFBConfig;

constexpr int kGlxDoublebuffer = 5;
constexpr int kGlxRedSize = 8;
constexpr int kGlxGreenSize = 9;
constexpr int kGlxBlueSize = 10;
constexpr int kGlxAlphaSize = 11;
constexpr int kGlxDrawableType = 0x8010;
constexpr int kGlxRenderType = 0x8011;
constexpr int kGlxWindowBit = 0x1;
constexpr int kGlxRgbaBit = 0x1;
constexpr int kGlxDontCare = -1;

struct Glx {
  GLXFBConfig *(*ChooseFBConfig)(::Display *, int, const int *, int *);
  XVisualInfo *(*GetVisualFromFBConfig)(::Display *, GLXFBConfig);
  int (*Free)(void *);
};

bool LoadGlx(Glx &glx) {
  void *gl = dlopen("libGL.so.1", RTLD_NOW | RTLD_LOCAL);
  void *x11 = dlopen("libX11.so.6", RTLD_NOW | RTLD_LOCAL);
  if (gl == nullptr || x11 == nullptr) return false;
  glx.ChooseFBConfig = reinterpret_cast<decltype(glx.ChooseFBConfig)>(dlsym(gl, "glXChooseFBConfig"));
  glx.GetVisualFromFBConfig =
      reinterpret_cast<decltype(glx.GetVisualFromFBConfig)>(dlsym(gl, "glXGetVisualFromFBConfig"));
  glx.Free = reinterpret_cast<decltype(glx.Free)>(dlsym(x11, "XFree"));
  return glx.ChooseFBConfig != nullptr && glx.GetVisualFromFBConfig != nullptr && glx.Free != nullptr;
}

// Whether GDK finds an fbconfig for a window on this visual: the attributes GDK asks for (alpha only
// for the screen's RGBA visual), then a config whose visual is this one.
bool GdkHasFbconfig(const Glx &glx, ::Display *dpy, int screen, VisualID visual, bool rgba) {
  const int attribs[] = {kGlxDrawableType, kGlxWindowBit, kGlxRenderType, kGlxRgbaBit,
                         kGlxDoublebuffer, 1, kGlxRedSize, 1, kGlxGreenSize, 1, kGlxBlueSize, 1,
                         kGlxAlphaSize, rgba ? 1 : kGlxDontCare, 0};
  int count = 0;
  GLXFBConfig *configs = glx.ChooseFBConfig(dpy, screen, attribs, &count);
  if (configs == nullptr) return false;
  bool found = false;
  for (int i = 0; i < count && !found; i++) {
    XVisualInfo *info = glx.GetVisualFromFBConfig(dpy, configs[i]);
    if (info == nullptr) continue;
    found = info->visualid == visual;
    glx.Free(info);
  }
  glx.Free(configs);
  return found;
}

// A visual GLX has an fbconfig for that GDK also knows, laid out as |like| is, or null.
GdkVisual *VisualWithFbconfig(const Glx &glx, ::Display *dpy, int screen_number, GdkScreen *screen, GdkVisual *like) {
  const int attribs[] = {kGlxDrawableType, kGlxWindowBit, kGlxRenderType, kGlxRgbaBit,
                         kGlxDoublebuffer, 1, kGlxRedSize, 1, kGlxGreenSize, 1, kGlxBlueSize, 1, 0};
  guint32 red = 0;
  gdk_visual_get_red_pixel_details(like, &red, nullptr, nullptr);
  int count = 0;
  GLXFBConfig *configs = glx.ChooseFBConfig(dpy, screen_number, attribs, &count);
  if (configs == nullptr) return nullptr;
  GdkVisual *found = nullptr;
  for (int i = 0; i < count && found == nullptr; i++) {
    XVisualInfo *info = glx.GetVisualFromFBConfig(dpy, configs[i]);
    if (info == nullptr) continue;
    if (info->c_class == TrueColor && info->depth == gdk_visual_get_depth(like) && info->red_mask == red) {
      found = gdk_x11_screen_lookup_visual(screen, info->visualid);
    }
    glx.Free(info);
  }
  glx.Free(configs);
  return found;
}

VisualID XVisualId(GdkVisual *visual) { return XVisualIDFromVisual(gdk_x11_visual_get_xvisual(visual)); }

} // namespace

void GlxVisualSelect(GtkWidget *window) {
  GdkScreen *screen = gtk_widget_get_screen(window);
  if (!GDK_IS_X11_SCREEN(screen)) return;
  GdkVisual *current = gtk_widget_get_visual(window);
  GdkVisual *rgba = gdk_screen_get_rgba_visual(screen);
  if (current == nullptr || rgba == nullptr || rgba == current) return;
  static Glx glx;
  static const bool loaded = LoadGlx(glx);
  if (!loaded) return;
  ::Display *dpy = GDK_SCREEN_XDISPLAY(screen);
  int number = gdk_x11_screen_get_screen_number(screen);
  // Computed for the first window: every Flutter toplevel starts on the same default visual and screen.
  static const bool current_has = GdkHasFbconfig(glx, dpy, number, XVisualId(current), false);
  static const bool rgba_has = !current_has && GdkHasFbconfig(glx, dpy, number, XVisualId(rgba), true);
  if (current_has) return;
  static GdkVisual *const other = rgba_has ? nullptr : VisualWithFbconfig(glx, dpy, number, screen, current);
  if (!rgba_has && other == nullptr) return;
  GdkVisual *chosen = rgba_has ? rgba : other;
  static bool reported = false;
  if (!reported) {
    g_printerr("Evolve: GLX has no config for visual 0x%lx; Flutter windows use the %s visual 0x%lx\n",
               XVisualId(current), rgba_has ? "RGBA" : "default-depth", XVisualId(chosen));
    reported = true;
  }
  gtk_widget_set_visual(window, chosen);
}
