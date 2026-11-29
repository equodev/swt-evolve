package dev.equo;

import org.eclipse.swt.SWT;
import org.eclipse.swt.layout.FillLayout;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Label;
import org.eclipse.swt.widgets.MessageBox;
import org.eclipse.swt.widgets.Shell;

/**
 * A MessageBox asked at startup on a Shell that is never opened, before any other Shell exists, as an
 * application asks which workspace to use. The answer is then shown in a Shell of its own.
 */
public class StartupMessageBoxSnippet {
    public static void main(String[] args) {
        Display display = new Display();
        int answer = ask(display);

        Shell shell = new Shell(display);
        shell.setText("StartupMessageBoxSnippet");
        showAnswer(shell, answer);
        shell.setSize(400, 300);
        shell.open();
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        display.dispose();
    }

    /**
     * Asks the box on a Shell that is never opened, once the event that built this is over, then
     * shows the answer in {@code parent}; the gallery hosts it too.
     */
    public static void build(Composite parent) {
        parent.getDisplay().asyncExec(() -> {
            if (parent.isDisposed()) return;
            showAnswer(parent, ask(parent.getDisplay()));
            parent.layout(true, true);
        });
    }

    private static int ask(Display display) {
        Shell owner = new Shell(display, SWT.ON_TOP);
        owner.setText("Startup");
        MessageBox box = new MessageBox(owner, SWT.ICON_WARNING | SWT.YES | SWT.NO);
        box.setText("Workspace in use");
        box.setMessage("The workspace is in use. Open another one?");
        int answer = box.open();
        owner.dispose();
        return answer;
    }

    private static void showAnswer(Composite parent, int answer) {
        parent.setLayout(new FillLayout());
        new Label(parent, SWT.NONE).setText(answer == SWT.YES ? "Answered Yes" : "Answered No");
    }
}
