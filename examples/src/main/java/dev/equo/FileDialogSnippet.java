package dev.equo;

import org.eclipse.swt.SWT;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.layout.GridLayout;
import org.eclipse.swt.widgets.*;

/**
 * The shape Eclipse's "Define a New Path Variable" and "Add External Web Browser" dialogs use:
 * a read-write Location field with File.../Folder... buttons that open the system chooser with
 * {@link SWT#SHEET} and write whatever comes back into the field (null meaning cancelled).
 *
 * <p>Deliberately no {@code Config.forceEquo()}: in the whole-tree build Config routes the two
 * choosers to the OS on purpose, and that native path is what this snippet exercises. In a browser
 * the choosers are Evolve's; the gallery hosts it for those.
 */
public class FileDialogSnippet {
    public static void main(String[] args) {
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("FileDialog");
        build(shell);

        shell.setSize(520, 140);
        shell.open();

        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        display.dispose();
    }

    public static void build(Composite parent) {
        Shell shell = parent.getShell();
        parent.setLayout(new GridLayout(3, false));

        new Label(parent, SWT.NONE).setText("Location:");
        Text location = new Text(parent, SWT.BORDER);
        location.setLayoutData(new GridData(SWT.FILL, SWT.CENTER, true, false));

        Composite buttons = new Composite(parent, SWT.NONE);
        buttons.setLayout(new GridLayout(2, true));

        Button file = new Button(buttons, SWT.PUSH);
        file.setText("File...");
        file.addListener(SWT.Selection, e -> {
            FileDialog dialog = new FileDialog(shell, SWT.SHEET);
            dialog.setText("Select file");
            dialog.setFilterPath(location.getText());
            String picked = dialog.open();
            System.out.println("FileDialog.open() -> " + picked);
            if (picked != null)
                location.setText(picked);
        });

        Button folder = new Button(buttons, SWT.PUSH);
        folder.setText("Folder...");
        folder.addListener(SWT.Selection, e -> {
            DirectoryDialog dialog = new DirectoryDialog(shell, SWT.SHEET);
            dialog.setText("Select folder");
            dialog.setFilterPath(location.getText());
            String picked = dialog.open();
            System.out.println("DirectoryDialog.open() -> " + picked);
            if (picked != null)
                location.setText(picked);
        });
    }
}
