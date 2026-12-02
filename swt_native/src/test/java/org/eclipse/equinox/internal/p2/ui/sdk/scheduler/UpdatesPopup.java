package org.eclipse.equinox.internal.p2.ui.sdk.scheduler;

import org.eclipse.jface.dialogs.PopupDialog;
import org.eclipse.swt.SWT;
import org.eclipse.swt.widgets.Shell;

/**
 * Stands in for p2's "Updates Available" popup, which is known by its class name. Built with p2's arguments: a
 * plain {@code SWT.RESIZE} shell that does not take focus and persists its size and location.
 */
public class UpdatesPopup extends PopupDialog {

    public UpdatesPopup(Shell parent) {
        super(parent, SWT.RESIZE, false, true, true, false, false, "Updates Available", null);
    }

    /** The style JFace's {@code Window} creates the shell with. */
    public int shellStyle() {
        return getShellStyle();
    }
}
