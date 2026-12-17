package dev.equo.internal;

import org.eclipse.swt.SWT;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.layout.GridLayout;
import org.eclipse.swt.widgets.*;

/**
 * Window &gt; Show View is filled on every SWT.Show with new items, as a dynamic JFace contribution
 * (the workbench's view short list) is: the items of the previous showing are disposed. Picking
 * Other... must reach its new item and count it in the label, however slowly the Show is answered.
 */
public class MenuDynamicCascadeSnippet {
    public static void main(String[] args) {
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("Dynamic cascade");
        shell.setLayout(new GridLayout());
        Label picks = new Label(shell, SWT.NONE);
        picks.setText("Other... picked 0 times");
        picks.setLayoutData(new GridData(SWT.FILL, SWT.TOP, true, false));

        Menu bar = new Menu(shell, SWT.BAR);
        shell.setMenuBar(bar);
        MenuItem window = new MenuItem(bar, SWT.CASCADE);
        window.setText("&Window");
        Menu windowMenu = new Menu(shell, SWT.DROP_DOWN);
        window.setMenu(windowMenu);
        MenuItem showView = new MenuItem(windowMenu, SWT.CASCADE);
        showView.setText("Show &View");
        Menu views = new Menu(shell, SWT.DROP_DOWN);
        showView.setMenu(views);
        new MenuItem(windowMenu, SWT.PUSH).setText("&Preferences");

        int[] count = {0};
        views.addListener(SWT.Show, e -> {
            for (MenuItem item : views.getItems()) item.dispose();
            for (String name : new String[] {"Console", "Outline", "Problems"}) {
                new MenuItem(views, SWT.PUSH).setText(name);
            }
            new MenuItem(views, SWT.SEPARATOR);
            MenuItem other = new MenuItem(views, SWT.PUSH);
            other.setText("&Other...");
            other.addListener(SWT.Selection, s -> picks.setText("Other... picked " + ++count[0] + " times"));
        });

        shell.setSize(500, 300);
        shell.open();
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        display.dispose();
    }
}
