package dev.equo.internal;

import dev.equo.swt.Config;
import org.eclipse.jface.dialogs.IDialogConstants;
import org.eclipse.jface.dialogs.InputDialog;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.layout.GridLayout;
import org.eclipse.swt.widgets.*;

/**
 * Two lists, each with a "+" tool item that opens an input dialog. The dialog remembers its last
 * value the way an InputDialog subclass with dialog settings does: JFace focuses, empties and
 * selects the field, then the subclass puts the previous dialog's value in it before the dialog
 * opens. The second dialog therefore opens holding the first one's value.
 *
 * Add a value to "Compiler", then to "Linker", selecting all and typing as soon as the dialog
 * appears. The console prints every change of the field and the value read at OK.
 */
public class InputDialogInitialValueSnippet {
    static String remembered;
    static final long START = System.nanoTime();

    public static void main(String[] args) {
        Config.useEquo(Text.class);
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("InputDialogInitialValueSnippet");
        shell.setLayout(new GridLayout(2, true));
        addList(shell, "Compiler");
        addList(shell, "Linker");
        shell.setSize(520, 300);
        shell.open();
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        display.dispose();
    }

    static void addList(Composite parent, String name) {
        Group group = new Group(parent, SWT.NONE);
        group.setText(name);
        group.setLayoutData(new GridData(SWT.FILL, SWT.FILL, true, true));
        group.setLayout(new GridLayout(1, false));
        ToolBar bar = new ToolBar(group, SWT.FLAT);
        ToolItem add = new ToolItem(bar, SWT.PUSH);
        add.setText("+");
        List list = new List(group, SWT.BORDER);
        list.setLayoutData(new GridData(SWT.FILL, SWT.FILL, true, true));
        add.addListener(SWT.Selection, e -> {
            RememberingInputDialog dialog = new RememberingInputDialog(parent.getShell());
            if (dialog.open() == IDialogConstants.OK_ID) {
                log("OK " + name + " value=\"" + dialog.getValue() + "\"");
                list.add(dialog.getValue());
            }
        });
    }

    static class RememberingInputDialog extends InputDialog {
        RememberingInputDialog(Shell parent) {
            super(parent, "Enter Value", "Value:", "", null);
        }

        @Override
        protected Control createContents(Composite parent) {
            Control contents = super.createContents(parent);
            Text text = getText();
            text.addListener(SWT.Modify, e -> {
                Point sel = text.getSelection();
                log("modify text=\"" + text.getText() + "\" selection=" + sel.x + ".." + sel.y);
            });
            if (remembered != null) {
                log("setText remembered=\"" + remembered + "\"");
                text.setText(remembered);
            }
            return contents;
        }

        @Override
        public boolean close() {
            if (getReturnCode() == IDialogConstants.OK_ID) remembered = getValue();
            return super.close();
        }
    }

    static void log(String message) {
        System.out.println(String.format("[%6d ms] %s", (System.nanoTime() - START) / 1_000_000, message));
    }
}
