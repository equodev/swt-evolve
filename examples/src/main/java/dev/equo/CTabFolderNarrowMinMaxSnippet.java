package dev.equo;

import org.eclipse.swt.custom.CTabFolder;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;

/**
 * {@link CTabFolderNarrowSnippet} with the minimize and maximize buttons shown, which take their
 * width from the tab row as in SWT.
 */
public class CTabFolderNarrowMinMaxSnippet {
    public static void main(String[] args) {
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("CTabFolderNarrowMinMaxSnippet");
        build(shell);
        shell.setSize(400, 300);
        shell.open();
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        display.dispose();
    }

    /** The snippet's content in {@code parent}; the gallery hosts it too. */
    public static void build(Composite parent) {
        CTabFolder folder = CTabFolderNarrowSnippet.createFolder(parent);
        folder.setMinimizeVisible(true);
        folder.setMaximizeVisible(true);
    }
}
