#ifndef GLX_VISUAL_H_
#define GLX_VISUAL_H_

#include <gtk/gtk.h>

// Moves a toplevel that is not realized yet to the screen's RGBA visual when GDK could not create a
// GLX context on its default one. Leaves it alone everywhere else, and off X11. Embedded mode (an
// FlView inside an SWT shell) is not covered: that shell is realized before the bridge sees it.
void GlxVisualSelect(GtkWidget *window);

#endif // GLX_VISUAL_H_
