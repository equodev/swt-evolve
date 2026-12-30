package dev.equo;

import org.eclipse.swt.SWT;
import org.eclipse.swt.events.MouseListener;
import org.eclipse.swt.graphics.Color;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.layout.FillLayout;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.layout.GridLayout;
import org.eclipse.swt.widgets.Canvas;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Control;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Label;
import org.eclipse.swt.widgets.Shell;

/**
 * A box of labels over a Canvas that draws, in a section with a background image, as an Eclipse Forms
 * section has. A click on its text fills the box with grey: the box, and its labels, but not the
 * Composite between them, which shows what it inherits. The text wraps in a label with room for
 * four lines of the font it was sized with.
 */
public class FilledBoxSnippet {
    private static final Color FILL = new Color(128, 128, 128);

    public static void main(String[] args) {
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("FilledBoxSnippet");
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
        parent.setLayout(new FillLayout());
        Canvas section = new Canvas(parent, SWT.NONE);
        section.setLayout(new GridLayout());
        Image tile = tile(parent.getDisplay());
        section.setBackgroundImage(tile);
        section.setBackgroundMode(SWT.INHERIT_DEFAULT);
        section.addDisposeListener(e -> tile.dispose());

        Canvas canvas = new Canvas(section, SWT.NONE);
        canvas.setLayoutData(new GridData(SWT.FILL, SWT.FILL, true, true));
        canvas.setBackground(parent.getDisplay().getSystemColor(SWT.COLOR_WHITE));
        canvas.setLayout(new GridLayout());
        canvas.addPaintListener(e -> e.gc.fillRectangle(canvas.getClientArea()));

        Composite box = new Composite(canvas, SWT.NONE);
        box.setBackgroundMode(SWT.INHERIT_FORCE);
        box.setLayout(noMargins());
        Composite content = new Composite(box, SWT.NONE);
        content.setLayout(new GridLayout(2, false));
        label(content, SWT.NONE, "M", 24, 20);
        Label text = label(content, SWT.WRAP, "m_queue0 Queue, Shared Data (m_que)", 99, 58);
        text.addMouseListener(MouseListener.mouseDownAdapter(e -> fill(box, content)));
    }

    private static GridLayout noMargins() {
        GridLayout layout = new GridLayout();
        layout.marginWidth = 0;
        layout.marginHeight = 0;
        return layout;
    }

    private static Label label(Composite parent, int style, String text, int width, int height) {
        Label label = new Label(parent, style);
        label.setText(text);
        label.setLayoutData(new GridData(width, height));
        return label;
    }

    private static void fill(Composite box, Composite content) {
        box.setBackground(FILL);
        for (Control label : content.getChildren()) {
            label.setBackground(FILL);
        }
    }

    private static Image tile(Display display) {
        Image tile = new Image(display, 1, 30);
        GC gc = new GC(tile);
        gc.setBackground(display.getSystemColor(SWT.COLOR_YELLOW));
        gc.fillRectangle(0, 0, 1, 30);
        gc.dispose();
        return tile;
    }
}
