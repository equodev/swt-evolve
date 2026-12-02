package dev.equo;

import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Font;
import org.eclipse.swt.graphics.FontData;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.graphics.Rectangle;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.layout.GridLayout;
import org.eclipse.swt.layout.RowLayout;
import org.eclipse.swt.widgets.*;

/**
 * A notification popup built the way p2's "Updates Available" popup (a JFace {@code PopupDialog}) builds
 * it: a plain {@code SWT.RESIZE} Shell that does not take focus, in the bottom right of its window, with a title, a close tool item, a
 * message and a link, presented as a notification. "Open" shows it again; "Close" closes it from code.
 */
public class ShellNotificationSnippet {

    private static Shell popup;

    public static void main(String[] args) {
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("ShellNotificationSnippet");
        shell.setLayout(new RowLayout());
        shell.setSize(800, 500);

        Button open = new Button(shell, SWT.PUSH);
        open.setText("Open");
        open.addListener(SWT.Selection, e -> openPopup(shell));
        Button close = new Button(shell, SWT.PUSH);
        close.setText("Close");
        close.addListener(SWT.Selection, e -> {
            if (popup != null && !popup.isDisposed()) popup.close();
        });

        shell.open();
        openPopup(shell);
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        display.dispose();
    }

    private static void openPopup(Shell parent) {
        if (popup != null && !popup.isDisposed()) return;
        popup = new Shell(parent, SWT.RESIZE);
        popup.setText("Updates Available");
        // p2's popup is known by its class; this one asks for the same presentation.
        popup.setData("swt.evolve.presentation", "notification");
        GridLayout outer = new GridLayout();
        // Spaced as tightly as JFace's PopupDialog, which p2's popup is.
        outer.marginWidth = outer.marginHeight = 0;
        outer.verticalSpacing = 1;
        popup.setLayout(outer);

        Composite title = new Composite(popup, SWT.NONE);
        title.setLayoutData(new GridData(SWT.FILL, SWT.CENTER, true, false));
        GridLayout titleLayout = new GridLayout(2, false);
        titleLayout.marginWidth = titleLayout.marginHeight = 1;
        title.setLayout(titleLayout);
        Label heading = new Label(title, SWT.NONE);
        heading.setText("Updates Available");
        FontData fd = heading.getFont().getFontData()[0];
        Font bold = new Font(popup.getDisplay(), fd.getName(), fd.getHeight(), SWT.BOLD);
        heading.setFont(bold);
        popup.addListener(SWT.Dispose, e -> bold.dispose());
        heading.setLayoutData(new GridData(SWT.FILL, SWT.CENTER, true, false));
        ToolBar bar = new ToolBar(title, SWT.FLAT);
        bar.setLayoutData(new GridData(SWT.END, SWT.CENTER, false, false));
        ToolItem x = new ToolItem(bar, SWT.PUSH);
        x.setText("×");
        x.addListener(SWT.Selection, e -> popup.close());

        new Label(popup, SWT.SEPARATOR | SWT.HORIZONTAL).setLayoutData(new GridData(SWT.FILL, SWT.CENTER, true, false));

        Composite body = new Composite(popup, SWT.NONE);
        body.setLayoutData(new GridData(SWT.FILL, SWT.FILL, true, true));
        GridLayout bodyLayout = new GridLayout();
        bodyLayout.marginWidth = bodyLayout.marginHeight = 1;
        bodyLayout.verticalSpacing = 2;
        body.setLayout(bodyLayout);
        Label message = new Label(body, SWT.WRAP);
        message.setText("Updates are available for your software. Click to review and install them.");
        message.setLayoutData(new GridData(SWT.FILL, SWT.CENTER, true, false));
        message.addListener(SWT.MouseDown, e -> System.out.println("Message clicked"));
        Link remind = new Link(body, SWT.NONE);
        remind.setText("Set up <a>Reminder options</a>");
        remind.addListener(SWT.Selection, e -> System.out.println("Reminder options"));

        Point size = popup.computeSize(280, SWT.DEFAULT);
        Rectangle area = parent.getClientArea();
        Point origin = parent.toDisplay(area.x + area.width - size.x - 20, area.y + area.height - size.y - 20);
        popup.setBounds(origin.x, origin.y, size.x, size.y);
        popup.setVisible(true);
    }
}
