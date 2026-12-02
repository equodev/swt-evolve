package dev.equo;

import org.eclipse.swt.SWT;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.layout.GridLayout;
import org.eclipse.swt.widgets.Button;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Label;
import org.eclipse.swt.widgets.Shell;

/**
 * Toggle buttons in a row of push buttons, the way a view's own button bar lays them out: icon-only
 * toggles, one with an icon and text, one with text only, then icon-only push buttons. Each row is
 * shown enabled, with a toggle already on, and disabled. Off, a toggle has the push button's look;
 * on, it stays pressed.
 */
public class IconToggleRowSnippet {
    private static final int[] TOGGLE_ICONS = {SWT.ICON_INFORMATION, SWT.ICON_WARNING, SWT.ICON_QUESTION, SWT.ICON_WORKING};
    private static final int[] PUSH_ICONS = {SWT.ICON_ERROR, SWT.ICON_INFORMATION, SWT.ICON_WARNING};

    public static void main(String[] args) {
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("IconToggleRowSnippet");
        shell.setLayout(new GridLayout(1, false));

        row(shell, "Enabled", true, false);
        row(shell, "One toggle starts on", true, true);
        row(shell, "Disabled", false, true);

        shell.setSize(560, 260);
        shell.open();
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        display.dispose();
    }

    private static void row(Shell shell, String title, boolean enabled, boolean firstOn) {
        Display display = shell.getDisplay();
        new Label(shell, SWT.NONE).setText(title);
        Composite bar = new Composite(shell, SWT.NONE);
        bar.setLayout(new GridLayout(TOGGLE_ICONS.length + 1 + PUSH_ICONS.length, false));
        bar.setLayoutData(new GridData(SWT.FILL, SWT.CENTER, true, false));
        for (int i = 0; i < TOGGLE_ICONS.length; i++) {
            Button toggle = new Button(bar, SWT.TOGGLE);
            toggle.setImage(display.getSystemImage(TOGGLE_ICONS[i]));
            if (i == 1) toggle.setText("Edit");
            toggle.setToolTipText("Toggle " + (i + 1));
            toggle.setSelection(firstOn && i == 0);
            toggle.setEnabled(enabled);
        }
        Button textToggle = new Button(bar, SWT.TOGGLE);
        textToggle.setText("Text only");
        textToggle.setEnabled(enabled);
        for (int i = 0; i < PUSH_ICONS.length; i++) {
            Button push = new Button(bar, SWT.PUSH);
            push.setImage(display.getSystemImage(PUSH_ICONS[i]));
            push.setToolTipText("Push " + (i + 1));
            push.setEnabled(enabled);
        }
    }
}
