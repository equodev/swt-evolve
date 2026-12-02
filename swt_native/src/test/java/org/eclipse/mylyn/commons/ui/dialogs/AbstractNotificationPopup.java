package org.eclipse.mylyn.commons.ui.dialogs;

import org.eclipse.jface.window.Window;
import org.eclipse.swt.SWT;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;

/**
 * Stands in for Mylyn's notification popup, which is known by its class name. Built with its arguments: its shell's
 * parent is a shell of its own that is never shown, styled {@code NO_TRIM | ON_TOP | NO_FOCUS | TOOL}; it fades in
 * and out through the shell's alpha.
 */
public abstract class AbstractNotificationPopup extends Window {

    protected AbstractNotificationPopup(Display display) {
        this(display, SWT.NO_TRIM | SWT.ON_TOP | SWT.NO_FOCUS | SWT.TOOL);
    }

    protected AbstractNotificationPopup(Display display, int style) {
        super(new Shell(display));
        setShellStyle(style);
    }

    /** The parent JFace's {@code Window} creates the shell with. */
    public Shell parent() {
        return getParentShell();
    }

    /** The style JFace's {@code Window} creates the shell with. */
    public int shellStyle() {
        return getShellStyle();
    }
}
