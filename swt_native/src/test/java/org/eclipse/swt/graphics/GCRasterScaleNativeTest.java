package org.eclipse.swt.graphics;

import dev.equo.swt.Config;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.GcFrames;
import dev.equo.swt.harness.RecordingBridge;
import dev.equo.swt.harness.WireValues;
import org.eclipse.swt.SWT;
import org.eclipse.swt.widgets.Canvas;
import org.eclipse.swt.widgets.DartMocks;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Label;
import org.eclipse.swt.widgets.Shell;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import java.io.ByteArrayOutputStream;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doAnswer;

/**
 * At a raster scale above 1 an off-screen image holds more pixels than the application's coordinates:
 * it is drawn in its own units, and what crosses to Flutter is its pixels. A blit of it, a GC on it
 * and a copy into it all translate between the two.
 */
@Tag("native-unit")
class GCRasterScaleNativeTest {

    private RecordingBridge bridge;
    private Display display;
    private Canvas canvas;
    private String autoScale;

    @BeforeEach
    void setUp() {
        autoScale = System.clearProperty("swt.autoScale");
        Config.setClientDeviceZoom(200);
        bridge = new RecordingBridge();
        FlutterBridge.set(bridge);
        display = DartMocks.dartDisplay();
        doAnswer(invocation -> {
            ((Runnable) invocation.getArgument(0)).run();
            return null;
        }).when(display.getImpl()).asyncExec(any(Runnable.class));
        Shell shell = DartMocks.dartShell(display);
        canvas = new Canvas(shell, SWT.NONE);
        canvas.setBounds(0, 0, 100, 100);
    }

    @AfterEach
    void tearDown() {
        FlutterBridge.set(null);
        Config.setClientDeviceZoom(100);
        if (autoScale != null)
            System.setProperty("swt.autoScale", autoScale);
    }

    /** Whether a nine-argument drawImage went out with {@code area} after its image. */
    private boolean blitted(Object... area) {
        return GcFrames.argsOf(bridge.comm.sent, "drawImageImageintintintintintintintint").stream()
                .anyMatch(args -> WireValues.same(args.subList(1, args.size()), java.util.Arrays.asList(area)));
    }

    @Test
    @DisplayName("an off-screen image holds its pixels at the raster scale and answers in its own units")
    void scratchBufferAtTheRasterScale() {
        Image image = new Image(display, 10, 10);
        DartImage impl = (DartImage) image.getImpl();

        assertThat(impl._logicalWidth()).isEqualTo(10);
        assertThat(impl._wireWidth()).isEqualTo(20);
        assertThat(image.getBounds()).isEqualTo(new Rectangle(0, 0, 10, 10));
        assertThat(image.getImageData(200).width).isEqualTo(20);
        GC gc = new GC(image);
        assertThat(((DartGC) gc.getImpl()).wireBufferScale()).isEqualTo(2f);
        gc.dispose();
        image.dispose();
    }

    @Test
    @DisplayName("a Label's image painted with a GC sends the size the application made it beside its pixel count")
    void gcPaintedImageSendsItsOwnSize() {
        Image image = new Image(display, 50, 40);
        GC gc = new GC(image);
        gc.fillRectangle(0, 0, 50, 40);
        gc.dispose();
        Label label = new Label(canvas.getShell(), SWT.NONE);
        label.setImage(image);

        VImage sent = ((DartImage) label.getImage().getImpl()).getValue();
        assertThat(new int[] { sent.getWidth(), sent.getHeight() }).as("the buffer's pixels").containsExactly(100, 80);
        assertThat(new int[] { sent.getLogicalWidth(), sent.getLogicalHeight() }).as("the image's size").containsExactly(50, 40);
        image.dispose();
    }

    @Test
    @DisplayName("an image whose width and height are already its size sends no other size")
    void imageAtItsOwnSizeSendsNoLogicalSize() {
        Image loaded = new Image(display, new ImageData(50, 40, 24, new PaletteData(0xFF0000, 0xFF00, 0xFF)));
        VImage sent = ((DartImage) loaded.getImpl()).getValue();
        assertThat(new int[] { sent.getWidth(), sent.getHeight() }).containsExactly(50, 40);
        assertThat(new int[] { sent.getLogicalWidth(), sent.getLogicalHeight() }).containsExactly(0, 0);
        loaded.dispose();

        Config.setClientDeviceZoom(100);
        Image painted = new Image(display, 50, 40);
        sent = ((DartImage) painted.getImpl()).getValue();
        assertThat(new int[] { sent.getWidth(), sent.getHeight() }).containsExactly(50, 40);
        assertThat(new int[] { sent.getLogicalWidth(), sent.getLogicalHeight() }).containsExactly(0, 0);
        painted.dispose();
    }

    @Test
    @DisplayName("a copy of an off-screen image keeps its size and its pixels at the raster scale")
    void copyOfAScratchBufferKeepsItsSize() {
        Image source = new Image(display, 10, 8);
        Image copy = new Image(display, source, SWT.IMAGE_COPY);
        DartImage impl = (DartImage) copy.getImpl();

        assertThat(copy.getBounds()).isEqualTo(new Rectangle(0, 0, 10, 8));
        assertThat(impl._wireWidth()).isEqualTo(20);
        GC onCopy = new GC(copy);
        assertThat(((DartGC) onCopy.getImpl()).wireBufferScale()).as("a GC on the copy draws in its units").isEqualTo(2f);
        onCopy.dispose();

        GC gc = new GC(canvas);
        bridge.comm.sent.clear();
        gc.drawImage(copy, 0, 0);
        gc.dispose();
        assertThat(blitted(0, 0, 20, 16, 0, 0, 10, 8)).as("the copy blits at its own size").isTrue();
        copy.dispose();
        source.dispose();
    }

    @Test
    @DisplayName("a GC on an off-screen image whose width doesn't scale evenly still reaches its last pixel row")
    void gcCoversTheWholeBufferAtAFractionalScale() {
        Config.setClientDeviceZoom(160);
        // 9 x 1.6 = 14.4 pixels wide, rounded to 14; 100 x 1.6 = 160 pixels tall
        Image image = new Image(display, 9, 100);
        DartImage impl = (DartImage) image.getImpl();
        GC gc = new GC(image);
        DartGC dartGc = (DartGC) gc.getImpl();

        assertThat(Math.round(impl._logicalWidth() * dartGc.wireBufferScale())).isEqualTo(impl._wireWidth());
        assertThat(Math.round(impl._logicalHeight() * dartGc.wireBufferScaleY())).as("pixel rows a full-height fill reaches")
                .isEqualTo(impl._wireHeight());
        gc.dispose();
        image.dispose();
    }

    @Test
    @DisplayName("a GC on an off-screen image whose width keeps its pixel count still scales its rows")
    void gcScalesTheRowsWhenOnlyTheHeightGrows() {
        Config.setClientDeviceZoom(125);
        // 1 x 1.25 rounds back to 1 pixel wide; 10 x 1.25 = 12.5 rounds to 13 pixels tall
        Image image = new Image(display, 1, 10);
        DartImage impl = (DartImage) image.getImpl();
        GC gc = new GC(image);
        DartGC dartGc = (DartGC) gc.getImpl();

        assertThat(impl._wireWidth()).isEqualTo(1);
        assertThat(dartGc.wireBufferScale()).isEqualTo(1f);
        assertThat(Math.round(impl._logicalHeight() * dartGc.wireBufferScaleY())).as("pixel rows a full-height fill reaches")
                .isEqualTo(impl._wireHeight());
        gc.dispose();
        image.dispose();
    }

    @Test
    @DisplayName("a blit of an off-screen image sends its pixels into the area the application named")
    void blitSendsThePixels() {
        Image image = new Image(display, 10, 10);
        GC gc = new GC(canvas);
        bridge.comm.sent.clear();

        gc.drawImage(image, 5, 5);
        gc.drawImage(image, 0, 0, 5, 5, 0, 0, 5, 5);
        gc.dispose();

        assertThat(blitted(0, 0, 20, 20, 5, 5, 10, 10)).isTrue();
        assertThat(blitted(0, 0, 10, 10, 0, 0, 5, 5)).isTrue();
        image.dispose();
    }

    /** {@code size} pixels square at 100%. */
    private static ImageData square(int size, int zoom) {
        return new ImageData(size * zoom / 100, size * zoom / 100, 24, new PaletteData(0xFF0000, 0xFF00, 0xFF));
    }

    @Test
    @DisplayName("a provider image is drawn from the pixels its provider has for the device zoom")
    void providerImageIsDrawnAtTheDeviceZoom() {
        Image image = new Image(display, (ImageDataProvider) zoom -> square(16, zoom));
        GC gc = new GC(canvas);
        bridge.comm.sent.clear();

        gc.drawImage(image, 5, 6);
        gc.dispose();

        assertThat(image.getBounds()).as("its size in points").isEqualTo(new Rectangle(0, 0, 16, 16));
        assertThat(blitted(0, 0, 32, 32, 5, 6, 16, 16)).as("the 200% pixels, into 16 points").isTrue();
        image.dispose();
    }

    @Test
    @DisplayName("a Label's provider image sends the pixels its provider has for the device zoom")
    void providerImageOnAWidgetIsSentAtTheDeviceZoom() {
        Image image = new Image(display, (ImageDataProvider) zoom -> square(16, zoom));
        Label label = new Label(canvas.getShell(), SWT.NONE);
        label.setImage(image);

        VImage sent = ((DartImage) label.getImage().getImpl()).getValue();
        assertThat(new int[] { sent.getWidth(), sent.getHeight() }).as("the 200% pixels").containsExactly(32, 32);
        assertThat(new int[] { sent.getLogicalWidth(), sent.getLogicalHeight() }).as("the image's size").containsExactly(16, 16);
        image.dispose();
    }

    @Test
    @DisplayName("a provider with nothing for the device zoom is drawn from its 100% pixels")
    void providerWithoutTheDeviceZoom() {
        Image image = new Image(display, (ImageDataProvider) zoom -> zoom == 100 ? square(16, 100) : null);

        assertThat(image.getBounds()).isEqualTo(new Rectangle(0, 0, 16, 16));
        assertThat(((DartImage) image.getImpl())._wireWidth()).isEqualTo(16);
        image.dispose();
    }

    @Test
    @DisplayName("a copy into an off-screen image lands at its pixels")
    void copyIntoTheBuffer() throws Exception {
        Image image = new Image(display, 10, 10);
        GC gc = new GC(canvas);
        ImageData red = new ImageData(10, 10, 24, new PaletteData(0xFF0000, 0xFF00, 0xFF));
        for (int y = 0; y < 10; y++)
            for (int x = 0; x < 10; x++)
                red.setPixel(x, y, 0xFF0000);
        ImageLoader loader = new ImageLoader();
        loader.data = new ImageData[] {red};
        ByteArrayOutputStream png = new ByteArrayOutputStream();
        loader.save(png, SWT.IMAGE_PNG);
        Thread answer = new Thread(() -> {
            long deadline = System.currentTimeMillis() + 5000;
            while (System.currentTimeMillis() < deadline) {
                try {
                    bridge.comm.fireContaining("copyAreaImageintintResponse", png.toByteArray());
                    return;
                } catch (IllegalStateException notYet) {
                    Thread.onSpinWait();
                }
            }
        });
        answer.start();

        gc.copyArea(image, 0, 0);
        answer.join();

        ImageData pixels = image.getImageData(200);
        assertThat(pixels.width).isEqualTo(20);
        assertThat(pixels.palette.getRGB(pixels.getPixel(15, 15))).isEqualTo(new RGB(255, 0, 0));
        gc.dispose();
        image.dispose();
    }
}
