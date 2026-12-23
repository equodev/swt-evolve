package dev.equo;

import dev.equo.swt.Config;
import org.eclipse.swt.SWT;
import org.eclipse.swt.custom.ScrolledComposite;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.layout.GridLayout;
import org.eclipse.swt.widgets.Button;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Label;
import org.eclipse.swt.widgets.ScrollBar;
import org.eclipse.swt.widgets.Shell;

/**
 * A ScrolledComposite whose content is taller than its view, as a preference page in a small dialog.
 * A wheel notch over it moves the vertical bar by lines of the bar's increment; the label shows the
 * bar's selection and increment, the origin and the bar's Selection events.
 */
public class ScrolledCompositeWheelSnippet {

    /** Pass {@code native} to run on the platform's own SWT, for comparison. */
    public static void main(String[] args) {
        if (args.length > 0 && args[0].equals("native")) Config.defaultToEclipse();
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("ScrolledCompositeWheelSnippet");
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
        parent.setLayout(new GridLayout());

        Label status = new Label(parent, SWT.NONE);
        status.setLayoutData(new GridData(SWT.FILL, SWT.CENTER, true, false));

        ScrolledComposite scrolled = new ScrolledComposite(parent, SWT.V_SCROLL | SWT.BORDER);
        GridData scrolledData = new GridData(SWT.FILL, SWT.FILL, true, true);
        scrolledData.heightHint = 200;
        scrolled.setLayoutData(scrolledData);
        Composite content = new Composite(scrolled, SWT.NONE);
        content.setLayout(new GridLayout(1, false));
        for (int i = 0; i < 30; i++) {
            new Label(content, SWT.NONE).setText("Row " + i + " of a page taller than its view");
        }
        new Button(content, SWT.PUSH).setText("Restore Defaults");
        scrolled.setContent(content);
        scrolled.setExpandHorizontal(true);
        scrolled.setExpandVertical(true);
        scrolled.setMinSize(content.computeSize(SWT.DEFAULT, SWT.DEFAULT));

        ScrollBar bar = scrolled.getVerticalBar();
        int[] events = {0};
        Runnable show = () -> status.setText("selection=" + bar.getSelection() + " increment="
                + bar.getIncrement() + " origin=" + scrolled.getOrigin().y + " events=" + events[0]);
        bar.addListener(SWT.Selection, e -> {
            events[0]++;
            show.run();
        });
        // The bar's increment is set when the ScrolledComposite lays out.
        parent.getDisplay().asyncExec(() -> {
            if (!status.isDisposed()) show.run();
        });
    }
}
