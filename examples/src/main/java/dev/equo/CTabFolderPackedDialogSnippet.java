package dev.equo;

import static org.eclipse.swt.events.SelectionListener.widgetSelectedAdapter;

import org.eclipse.swt.SWT;
import org.eclipse.swt.custom.CTabFolder;
import org.eclipse.swt.custom.CTabItem;
import org.eclipse.swt.layout.FillLayout;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.layout.GridLayout;
import org.eclipse.swt.layout.RowLayout;
import org.eclipse.swt.widgets.Button;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;
import org.eclipse.swt.widgets.Text;

/**
 * A dialog packed around a CTabFolder while its narrow tab is selected: it opens wide enough for the
 * other tab, whose page ends in a button.
 */
public class CTabFolderPackedDialogSnippet {
    public static void main(String[] args) {
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("CTabFolderPackedDialogSnippet");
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
        parent.setLayout(new RowLayout());
        Button open = new Button(parent, SWT.PUSH);
        open.setText("Open Packed Dialog");
        open.addSelectionListener(widgetSelectedAdapter(e -> openDialog(parent.getShell())));
    }

    private static void openDialog(Shell parent) {
        Shell dialog = new Shell(parent, SWT.DIALOG_TRIM);
        dialog.setText("Packed dialog");
        dialog.setLayout(new FillLayout());
        CTabFolder folder = new CTabFolder(dialog, SWT.NONE);
        page(folder, "Main", 150, "Browse");
        page(folder, "Startup", 450, "Move Down");
        folder.setSelection(0);
        dialog.pack();
        dialog.open();
    }

    private static void page(CTabFolder folder, String title, int textWidth, String button) {
        Composite page = new Composite(folder, SWT.NONE);
        page.setLayout(new GridLayout(2, false));
        Text text = new Text(page, SWT.BORDER);
        // Not grabbing, so a page too narrow cuts the button off instead of shrinking the text.
        GridData data = new GridData(SWT.FILL, SWT.CENTER, false, false);
        data.widthHint = textWidth;
        text.setLayoutData(data);
        new Button(page, SWT.PUSH).setText(button);
        CTabItem item = new CTabItem(folder, SWT.NONE);
        item.setText(title);
        item.setControl(page);
    }
}
