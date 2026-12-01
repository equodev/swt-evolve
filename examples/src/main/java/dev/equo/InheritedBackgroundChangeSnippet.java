package dev.equo;

import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Color;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.layout.GridLayout;
import org.eclipse.swt.widgets.Button;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Label;
import org.eclipse.swt.widgets.Shell;

/**
 * A tile whose background changes, inside a container with {@code INHERIT_DEFAULT}, holding a
 * Composite with no background of its own. The inner Composite shows the tile's colour, before and
 * after the change. "Darken" changes the tile's background and its Label's, but not the inner
 * Composite's.
 *
 * <p>{@code ./gradlew :examples:runWebExample -PmainClass=dev.equo.InheritedBackgroundChangeSnippet}
 */
public class InheritedBackgroundChangeSnippet {

    public static void main(String[] args) {
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("Inherited background change");
        shell.setLayout(new GridLayout(1, false));

        Color red = new Color(display, 139, 23, 23);
        Color darker = new Color(display, 114, 20, 22);

        Composite container = new Composite(shell, SWT.NONE);
        container.setBackgroundMode(SWT.INHERIT_DEFAULT);
        container.setBackground(display.getSystemColor(SWT.COLOR_WHITE));
        container.setLayout(new GridLayout(1, false));
        container.setLayoutData(new GridData(SWT.FILL, SWT.FILL, true, true));

        Composite tile = new Composite(container, SWT.NONE);
        tile.setLayout(new GridLayout(1, true));
        tile.setLayoutData(new GridData(SWT.FILL, SWT.FILL, true, true));
        tile.setBackground(red);

        Composite inner = new Composite(tile, SWT.NONE);
        inner.setBackgroundMode(SWT.INHERIT_DEFAULT);
        GridLayout innerLayout = new GridLayout(1, false);
        innerLayout.marginWidth = 40;
        innerLayout.marginHeight = 40;
        inner.setLayout(innerLayout);
        inner.setLayoutData(new GridData(SWT.FILL, SWT.FILL, true, true));

        Label label = new Label(inner, SWT.NONE);
        label.setText("Data Analysis");
        label.setForeground(display.getSystemColor(SWT.COLOR_WHITE));
        label.setBackground(red);

        Button darken = new Button(shell, SWT.TOGGLE);
        darken.setText("Darken");
        darken.addListener(SWT.Selection, e -> {
            Color c = darken.getSelection() ? darker : red;
            tile.setBackground(c);
            label.setBackground(c);
        });

        shell.setSize(500, 320);
        shell.open();
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        red.dispose();
        darker.dispose();
        display.dispose();
    }
}
