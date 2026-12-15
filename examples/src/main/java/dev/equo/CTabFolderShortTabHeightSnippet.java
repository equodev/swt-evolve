package dev.equo;

import org.eclipse.swt.SWT;
import org.eclipse.swt.custom.CTabFolder;
import org.eclipse.swt.custom.CTabItem;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.layout.FillLayout;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;
import org.eclipse.swt.widgets.Text;

/**
 * View stacks whose tab height is fixed below the height a tab takes by itself, as a workbench's
 * stylesheet fixes it: one with its tabs on top, one with them at the bottom. Icon, label and close
 * button sit in the middle of each tab.
 */
public class CTabFolderShortTabHeightSnippet {
    public static void main(String[] args) {
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("CTabFolderShortTabHeightSnippet");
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
        parent.setLayout(new FillLayout(SWT.VERTICAL));
        Image icon = new Image(parent.getDisplay(), 16, 16);
        GC gc = new GC(icon);
        gc.setBackground(parent.getDisplay().getSystemColor(SWT.COLOR_DARK_BLUE));
        gc.fillRectangle(0, 0, 16, 16);
        gc.dispose();
        parent.addDisposeListener(e -> icon.dispose());

        stack(parent, SWT.TOP, icon, "Outline", "Problems");
        stack(parent, SWT.BOTTOM, icon, "Console", "Tasks");
    }

    private static void stack(Composite parent, int position, Image icon, String... labels) {
        CTabFolder folder = new CTabFolder(parent, SWT.BORDER | SWT.CLOSE | position);
        folder.setTabHeight(22);
        for (String label : labels) {
            CTabItem item = new CTabItem(folder, SWT.NONE);
            item.setText(label);
            item.setImage(icon);
            Text body = new Text(folder, SWT.MULTI);
            body.setText("Content for " + label);
            item.setControl(body);
        }
        folder.setSelection(0);
    }
}
