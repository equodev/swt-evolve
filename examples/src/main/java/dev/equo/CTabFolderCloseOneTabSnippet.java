package dev.equo;

import dev.equo.swt.Config;
import org.eclipse.swt.SWT;
import org.eclipse.swt.custom.CTabFolder;
import org.eclipse.swt.custom.CTabItem;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.layout.GridLayout;
import org.eclipse.swt.widgets.*;

/**
 * A CTabFolder whose tabs each show a close button. A click or a double-click on one tab's close
 * button must close that tab and no other: the status line lists every tab disposed, so a gesture
 * that also takes the tab to its right shows two names there.
 */
public class CTabFolderCloseOneTabSnippet {
    public static void main(String[] args) {
        Config.useEquo(CTabFolder.class);
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("CTabFolder close one tab");
        shell.setLayout(new GridLayout());

        Label status = new Label(shell, SWT.NONE);
        status.setLayoutData(new GridData(SWT.FILL, SWT.TOP, true, false));
        status.setText("Closed: (none)");

        CTabFolder folder = new CTabFolder(shell, SWT.BORDER | SWT.CLOSE);
        folder.setLayoutData(new GridData(SWT.FILL, SWT.FILL, true, true));

        String[] names = {"Editor One", "Editor Two", "Editor Three", "Editor Four", "Editor Five"};
        for (String name : names) {
            CTabItem item = new CTabItem(folder, SWT.CLOSE);
            item.setText(name);
            Text text = new Text(folder, SWT.MULTI);
            text.setText("Content of " + name);
            item.setControl(text);
            item.addListener(SWT.Dispose, e -> {
                if (status.isDisposed()) return;
                String closed = status.getText().replace("Closed: (none)", "Closed:");
                status.setText(closed + " [" + name + "]");
            });
        }
        folder.setSelection(0);

        shell.setSize(600, 300);
        shell.open();
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        display.dispose();
    }
}
