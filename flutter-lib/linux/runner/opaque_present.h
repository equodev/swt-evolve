#ifndef OPAQUE_PRESENT_H_
#define OPAQUE_PRESENT_H_

// Hands GDK each Flutter frame as an opaque texture, for a window Flutter paints whole. Process-wide
// and idempotent. Returns whether frames are presented that way; when false, the engine presents as
// it always has. X11 only. See opaque_present.cc.
bool OpaquePresentInstall();

// Leaves no GL context of GDK's current on the GTK thread, for when the application gets control back.
// Application GL code saves whatever is current and restores it later, and may do that through an X
// connection of its own: the window is then presented to from two connections, and NVIDIA's offloaded
// swap waits forever for the one that got the other's event. A context of the application's is left alone.
void OpaquePresentRelease();

#endif // OPAQUE_PRESENT_H_
