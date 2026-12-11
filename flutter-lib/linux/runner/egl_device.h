#ifndef EGL_DEVICE_H_
#define EGL_DEVICE_H_

// Gives the engine a GPU's EGL device display in place of its X11 one when the X11 display renders in
// software. Process-wide and idempotent; call it before the first FlView is created. Returns whether
// the engine's EGL calls are routed through it. EQUO_ENGINE_EGL_X11=1 or LIBGL_ALWAYS_SOFTWARE=1 keep
// the X11 display.
bool EglDeviceInstall();

// Releases whatever EGL context is current on this thread. A thread has one GL API current at a time
// (libglvnd), so GDK's GLX contexts cannot be made current here while one of the engine's is.
void EglReleaseCurrent();

#endif // EGL_DEVICE_H_
