// On an X server without DRI3 the engine's X11 EGL display is Mesa's llvmpipe, so every frame is
// rasterized on the CPU. The engine renders surfaceless, so when an EGL device renders on a GPU it is
// handed that device's display instead, through its libepoxy GOT entries (engine_got.h).

#include "egl_device.h"

#include "engine_got.h"

#include <epoxy/egl.h>
#include <epoxy/gl.h>
#include <glib.h>

#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

namespace {

EGLDisplay g_device_display = EGL_NO_DISPLAY;

bool Software(const std::string &renderer) {
  return renderer.find("llvmpipe") != std::string::npos || renderer.find("softpipe") != std::string::npos ||
         renderer.find("swrast") != std::string::npos;
}

// The GL renderer of an EGL display, read from a throwaway ES2 context made current with no surface,
// or empty when no such context can be made. Whatever was current on this thread is current again after.
std::string Renderer(EGLDisplay display) {
  if (display == EGL_NO_DISPLAY) return "";
  EGLint major = 0, minor = 0;
  if (!eglInitialize(display, &major, &minor)) return "";
  if (!epoxy_has_egl_extension(display, "EGL_KHR_surfaceless_context")) return "";
  EGLenum previous_api = eglQueryAPI();
  eglBindAPI(EGL_OPENGL_ES_API);
  const EGLint config_attribs[] = {EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT, EGL_SURFACE_TYPE, 0, EGL_NONE};
  EGLConfig config;
  EGLint count = 0;
  if (!eglChooseConfig(display, config_attribs, &config, 1, &count) || count == 0) return "";
  const EGLint context_attribs[] = {EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE};
  EGLContext context = eglCreateContext(display, config, EGL_NO_CONTEXT, context_attribs);
  if (context == EGL_NO_CONTEXT) return "";
  EGLDisplay previous_display = eglGetCurrentDisplay();
  EGLContext previous_context = eglGetCurrentContext();
  EGLSurface previous_draw = eglGetCurrentSurface(EGL_DRAW), previous_read = eglGetCurrentSurface(EGL_READ);
  std::string renderer;
  if (eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, context)) {
    const auto *name = reinterpret_cast<const char *>(glGetString(GL_RENDERER));
    if (name != nullptr) renderer = name;
  }
  if (previous_context != EGL_NO_CONTEXT) {
    eglMakeCurrent(previous_display, previous_draw, previous_read, previous_context);
  } else {
    eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
  }
  eglDestroyContext(display, context);
  eglBindAPI(previous_api);
  return renderer;
}

// The first EGL device display that renders on a GPU, when |x11| renders in software.
EGLDisplay PickDevice(EGLDisplay x11) {
  const char *keep = getenv("EQUO_ENGINE_EGL_X11");
  if (keep != nullptr && strcmp(keep, "1") == 0) return EGL_NO_DISPLAY;
  // Software rendering asked for on purpose stays in software.
  const char *software = getenv("LIBGL_ALWAYS_SOFTWARE");
  if (software != nullptr && strcmp(software, "1") == 0) return EGL_NO_DISPLAY;
  std::string x11_renderer = Renderer(x11);
  if (x11_renderer.empty()) {
    g_debug("Evolve: the X11 EGL display's renderer could not be read; Flutter keeps it");
    return EGL_NO_DISPLAY;
  }
  if (!Software(x11_renderer)) return EGL_NO_DISPLAY;
  if (!epoxy_has_egl_extension(EGL_NO_DISPLAY, "EGL_EXT_device_enumeration") ||
      !epoxy_has_egl_extension(EGL_NO_DISPLAY, "EGL_EXT_platform_device")) {
    return EGL_NO_DISPLAY;
  }
  EGLint count = 0;
  if (!eglQueryDevicesEXT(0, nullptr, &count) || count <= 0) return EGL_NO_DISPLAY;
  std::vector<EGLDeviceEXT> devices(count);
  if (!eglQueryDevicesEXT(count, devices.data(), &count)) return EGL_NO_DISPLAY;
  for (EGLint i = 0; i < count; i++) {
    EGLDisplay display = eglGetPlatformDisplayEXT(EGL_PLATFORM_DEVICE_EXT, devices[i], nullptr);
    std::string renderer = Renderer(display);
    if (!renderer.empty() && !Software(renderer)) {
      g_printerr("Evolve: the X11 EGL display renders with %s; Flutter renders with %s (EGL device %d)\n",
                 x11_renderer.c_str(), renderer.c_str(), i);
      return display;
    }
    if (display != EGL_NO_DISPLAY) eglTerminate(display);
  }
  return EGL_NO_DISPLAY;
}

EGLDisplay GetPlatformDisplay(EGLenum platform, void *native_display, const EGLint *attribs) {
  EGLDisplay display = eglGetPlatformDisplayEXT(platform, native_display, attribs);
  if (platform != EGL_PLATFORM_X11_KHR) return display;
  static std::once_flag picked;
  std::call_once(picked, [display] { g_device_display = PickDevice(display); });
  return g_device_display != EGL_NO_DISPLAY ? g_device_display : display;
}

EGLBoolean ChooseConfig(EGLDisplay display, const EGLint *attribs, EGLConfig *configs, EGLint size,
                        EGLint *count) {
  if (display != g_device_display || display == EGL_NO_DISPLAY) {
    return eglChooseConfig(display, attribs, configs, size, count);
  }
  std::vector<EGLint> any_surface;
  bool has_surface_type = false;
  for (const EGLint *a = attribs; a != nullptr && a[0] != EGL_NONE; a += 2) {
    any_surface.push_back(a[0]);
    any_surface.push_back(a[0] == EGL_SURFACE_TYPE ? 0 : a[1]);
    has_surface_type |= a[0] == EGL_SURFACE_TYPE;
  }
  // EGL_SURFACE_TYPE defaults to EGL_WINDOW_BIT, which no device config has.
  if (!has_surface_type) {
    any_surface.push_back(EGL_SURFACE_TYPE);
    any_surface.push_back(0);
  }
  any_surface.push_back(EGL_NONE);
  return eglChooseConfig(display, any_surface.data(), configs, size, count);
}

PFNEGLGETPLATFORMDISPLAYEXTPROC g_get_platform_display = GetPlatformDisplay;
PFNEGLCHOOSECONFIGPROC g_choose_config = ChooseConfig;

} // namespace

bool EglDeviceInstall() {
  // eglChooseConfig first: until a device display is handed out it passes every call through, so a
  // failed second patch leaves the engine as it was.
  static const bool installed = [] {
    bool ok = EngineGotPatch("epoxy_eglChooseConfig", reinterpret_cast<void *>(&g_choose_config)) > 0 &&
              EngineGotPatch("epoxy_eglGetPlatformDisplayEXT", reinterpret_cast<void *>(&g_get_platform_display)) > 0;
    if (!ok) g_warning("Evolve: the engine's EGL entry points were not found; it keeps its X11 EGL display");
    return ok;
  }();
  return installed;
}

void EglReleaseCurrent() {
  EGLDisplay display = eglGetCurrentDisplay();
  if (display != EGL_NO_DISPLAY) eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
}
