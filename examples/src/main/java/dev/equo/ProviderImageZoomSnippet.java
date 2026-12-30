package dev.equo;

import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.ImageData;
import org.eclipse.swt.graphics.ImageDataProvider;
import org.eclipse.swt.graphics.PaletteData;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.layout.GridLayout;
import org.eclipse.swt.widgets.Canvas;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Label;
import org.eclipse.swt.widgets.Shell;

/**
 * An image whose {@code ImageDataProvider} has one picture for 100 % and another for higher zooms, on a
 * {@code Label} and drawn by a {@code Canvas}, and a second {@code Label} whose provider answers with the
 * same 200 % pixels at every zoom, as an application's image cache does.
 *
 * <pre>
 * ./gradlew :examples:runWebExample -PmainClass=dev.equo.ProviderImageZoomSnippet
 * </pre>
 *
 * <p>What to look at: both squares are red on a 100 % monitor and blue on a 200 % one, at the same size.
 * The green square is as large as them on either.
 */
public class ProviderImageZoomSnippet {

    private static final int SIZE = 32;

    public static void main(String[] args) {
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("Provider image at the zoom");
        build(shell);
        shell.setSize(200, 200);
        shell.open();
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        display.dispose();
    }

    /** The snippet's content in {@code parent}; the gallery hosts it too. */
    public static void build(Composite parent) {
        parent.setLayout(new GridLayout(2, false));
        Image image = new Image(parent.getDisplay(), (ImageDataProvider) zoom -> square(zoom, zoom == 100 ? 0xFF0000 : 0x0000FF));

        new Label(parent, SWT.NONE).setImage(image);

        Canvas canvas = new Canvas(parent, SWT.NONE);
        canvas.setLayoutData(new GridData(SIZE, SIZE));
        canvas.addPaintListener(e -> e.gc.drawImage(image, 0, 0));

        Image source = new Image(parent.getDisplay(), (ImageDataProvider) zoom -> square(zoom, 0x00FF00));
        ImageData cached = source.getImageData(200);
        source.dispose();
        Image fromCache = new Image(parent.getDisplay(), (ImageDataProvider) zoom -> cached);
        new Label(parent, SWT.NONE).setImage(fromCache);

        canvas.addDisposeListener(e -> {
            image.dispose();
            fromCache.dispose();
        });
    }

    private static ImageData square(int zoom, int colour) {
        int pixels = SIZE * zoom / 100;
        ImageData data = new ImageData(pixels, pixels, 24, new PaletteData(0xFF0000, 0xFF00, 0xFF));
        for (int y = 0; y < pixels; y++) {
            for (int x = 0; x < pixels; x++) data.setPixel(x, y, colour);
        }
        return data;
    }
}
