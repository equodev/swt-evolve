package org.eclipse.swt.graphics;

import dev.equo.swt.Config;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.delivery.DeliveryAudit;
import dev.equo.swt.harness.GcFrames;
import dev.equo.swt.harness.RecordingBridge;
import dev.equo.swt.harness.WireValues;
import dev.equo.swt.spi.FlutterBridgeSpi;
import org.eclipse.swt.SWT;
import org.eclipse.swt.widgets.Canvas;
import org.eclipse.swt.widgets.DartMocks;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Label;
import org.eclipse.swt.widgets.Shell;
import org.eclipse.swt.widgets.ToolBar;
import org.eclipse.swt.widgets.ToolItem;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doAnswer;

/**
 * Which picture of its provider an image is drawn from: the one for the zoom the UI is drawn at, asked
 * for once and only when it is drawn, while the image keeps its size in points.
 */
@Tag("native-unit")
class DevicePictureNativeTest {

    private static final int RED = 0xFF0000;

    private final List<Integer> asked = new ArrayList<>();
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

    /** A red square of 16 points. */
    private static ImageData square(int zoom) {
        int size = 16 * zoom / 100;
        ImageData data = new ImageData(size, size, 24, new PaletteData(0xFF0000, 0xFF00, 0xFF));
        for (int y = 0; y < size; y++)
            for (int x = 0; x < size; x++)
                data.setPixel(x, y, RED);
        return data;
    }

    private Image provided() {
        return new Image(display, (ImageDataProvider) zoom -> {
            asked.add(zoom);
            return square(zoom);
        });
    }

    private void draw(Image image) {
        GC gc = new GC(canvas);
        gc.drawImage(image, 5, 6);
        gc.dispose();
    }

    private boolean blitted(Object... area) {
        return GcFrames.argsOf(bridge.comm.sent, "drawImageImageintintintintintintintint").stream()
                .anyMatch(args -> WireValues.same(args.subList(1, args.size()), Arrays.asList(area)));
    }

    /** Width and height in pixels, then the size in points where it is another. */
    private static int[] sent(Image image) {
        VImage value = ((DartImage) image.getImpl()).getValue();
        return new int[] {value.getWidth(), value.getHeight(), value.getLogicalWidth(), value.getLogicalHeight()};
    }

    @Test
    @DisplayName("the provider is asked for the zoom in use when the image is first drawn, and once")
    void askedOnceAndOnlyWhenDrawn() {
        Image image = provided();
        assertThat(asked).as("made").containsExactly(100);
        draw(image);
        draw(image);
        assertThat(asked).as("drawn twice").containsExactly(100, 200);
        image.dispose();
    }

    @Test
    @DisplayName("a provider with nothing for the zoom is asked for it once")
    void aMissingPictureIsAskedForOnce() {
        Image image = new Image(display, (ImageDataProvider) zoom -> {
            asked.add(zoom);
            return zoom == 100 ? square(100) : null;
        });
        draw(image);
        draw(image);
        assertThat(asked).containsExactly(100, 200);
        assertThat(sent(image)).containsExactly(16, 16, 0, 0);
        image.dispose();
    }

    @Test
    @DisplayName("at 100% an image is drawn from the picture it holds, and the provider is asked for no other")
    void nothingChangesAt100() {
        Config.setClientDeviceZoom(100);
        Image image = provided();
        bridge.comm.sent.clear();
        draw(image);
        assertThat(asked).containsExactly(100);
        assertThat(sent(image)).containsExactly(16, 16, 0, 0);
        assertThat(GcFrames.argsOf(bridge.comm.sent, "drawImageImageintint")).as("a plain draw").hasSize(1);
        assertThat(GcFrames.argsOf(bridge.comm.sent, "drawImageImageintintintintintintintint")).as("no scaled one").isEmpty();
        image.dispose();
    }

    @Test
    @DisplayName("the image keeps its size and its 100% data at any zoom")
    void sizeAndDataStay() {
        for (int zoom : new int[] {90, 100, 125, 150, 200, 300}) {
            Config.setClientDeviceZoom(zoom);
            Image image = provided();
            draw(image);
            assertThat(image.getBounds()).as("bounds at " + zoom).isEqualTo(new Rectangle(0, 0, 16, 16));
            assertThat(image.getImageData().width).as("data at " + zoom).isEqualTo(16);
            assertThat(sent(image)[0]).as("pixels sent at " + zoom).isEqualTo(16 * zoom / 100);
            image.dispose();
        }
    }

    @Test
    @DisplayName("part of an image at a fractional zoom stays within its pixels")
    void partOfAnImageAtAFractionalZoom() {
        Config.setClientDeviceZoom(125);
        Image image = provided();
        GC gc = new GC(canvas);
        bridge.comm.sent.clear();
        gc.drawImage(image, 2, 0, 14, 16, 0, 0, 14, 16);
        gc.dispose();
        assertThat(blitted(3, 0, 17, 20, 0, 0, 14, 16)).as("up to pixel 20 of 20").isTrue();
        image.dispose();
    }

    @Test
    @DisplayName("an image from files is drawn from its provider's file for the zoom")
    void fileNameProvider(@TempDir Path dir) {
        String at100 = write(dir, "icon.png", square(100)), at200 = write(dir, "icon@2x.png", square(200));
        Image image = new Image(display, (ImageFileNameProvider) zoom -> zoom == 100 ? at100 : zoom == 200 ? at200 : null);
        bridge.comm.sent.clear();
        draw(image);
        assertThat(blitted(0, 0, 32, 32, 5, 6, 16, 16)).isTrue();
        assertThat(image.getBounds()).isEqualTo(new Rectangle(0, 0, 16, 16));
        image.dispose();
    }

    @Test
    @DisplayName("an image from files with none for the zoom is drawn from its 100% one, and asked for once")
    void fileNameProviderWithoutAFileForTheZoom(@TempDir Path dir) {
        String at100 = write(dir, "icon.png", square(100));
        Image image = new Image(display, (ImageFileNameProvider) zoom -> {
            asked.add(zoom);
            return zoom == 100 ? at100 : null;
        });
        asked.clear();
        draw(image);
        draw(image);
        assertThat(asked).containsExactly(200);
        assertThat(sent(image)).containsExactly(16, 16, 0, 0);
        image.dispose();
    }

    private static String write(Path dir, String name, ImageData data) {
        ImageLoader loader = new ImageLoader();
        loader.data = new ImageData[] {data};
        String path = dir.resolve(name).toString();
        loader.save(path, SWT.IMAGE_PNG);
        return path;
    }

    @Test
    @DisplayName("a ToolItem's image and its gray copy are sent at the zoom's pixels")
    void toolItemAndGrayCopy() {
        ToolItem item = new ToolItem(new ToolBar(canvas.getShell(), SWT.NONE), SWT.PUSH);
        Image image = provided();
        Image gray = new Image(display, image, SWT.IMAGE_GRAY);
        item.setImage(image);
        item.setDisabledImage(gray);

        assertThat(sent(image)).containsExactly(32, 32, 16, 16);
        assertThat(sent(gray)).containsExactly(32, 32, 16, 16);
        ImageData pixels = ((DartImage) gray.getImpl()).getValue().getImageData();
        RGB shown = pixels.palette.getRGB(pixels.getPixel(20, 20));
        assertThat(shown.red).as("gray").isEqualTo(shown.green).isEqualTo(shown.blue);
        gray.dispose();
        image.dispose();
    }

    @Test
    @DisplayName("a zoom that changes while the application runs sends a shown image at the new one")
    void zoomChangesWhileRunning() {
        Config.setClientDeviceZoom(100);
        Label label = new Label(canvas.getShell(), SWT.NONE);
        Image image = provided();
        label.setImage(image);
        assertThat(sent(image)).containsExactly(16, 16, 0, 0);

        Config.setClientDeviceZoom(200);
        FlutterBridge.showAtNewZoom(display);
        assertThat(sent(image)).containsExactly(32, 32, 16, 16);

        Config.setClientDeviceZoom(100);
        FlutterBridge.showAtNewZoom(display);
        assertThat(sent(image)).containsExactly(16, 16, 0, 0);
        assertThat(asked).containsExactly(100, 200);
        image.dispose();
    }

    @Test
    @DisplayName("a provider that throws for the new zoom keeps neither its picture for the old one nor the other images from theirs")
    void aProviderThatThrowsAtTheNewZoom() {
        Image throwing = new Image(display, (ImageDataProvider) zoom -> {
            if (zoom == 125) throw new IllegalStateException("no picture at 125");
            return square(zoom);
        });
        Image other = provided();
        for (Image image : new Image[] {throwing, other, provided()})
            new Label(canvas.getShell(), SWT.NONE).setImage(image);
        assertThat(sent(throwing)).containsExactly(32, 32, 16, 16);
        List<Throwable> reported = new ArrayList<>();
        FlutterBridgeSpi.registerFailureListener((where, failure) -> reported.add(failure));
        boolean described;
        try (DeliveryAudit audit = DeliveryAudit.install()) {
            FlutterBridge.update().join();
            int before = audit.frames().size();
            Config.setClientDeviceZoom(125);
            FlutterBridge.showAtNewZoom(display);
            FlutterBridge.update().join();
            described = audit.frames().subList(before, audit.frames().size()).stream()
                    .anyMatch(frame -> frame.channel().equals("Image/" + throwing.hashCode()));
        } finally {
            FlutterBridgeSpi.registerFailureListener((where, failure) -> { });
        }

        assertThat(sent(throwing)).as("back to its 100% picture").containsExactly(16, 16, 0, 0);
        assertThat(described).as("and sent again, in place of the 200% one the client holds").isTrue();
        assertThat(sent(other)).as("the other image").containsExactly(20, 20, 16, 16);
        assertThat(reported).as("reported, once").singleElement().isInstanceOf(IllegalStateException.class);
    }

    @Test
    @DisplayName("an image the application draws on is shown from its own pixels, not its provider's")
    void drawnOnImage() {
        Image image = provided();
        draw(image);
        GC gc = new GC(image);
        assertThat(sent(image)).containsExactly(16, 16, 0, 0);
        assertThat(((DartGC) gc.getImpl()).wireBufferScale()).isEqualTo(1f);
        ((DartGC) gc.getImpl()).skipRenderOnDispose = true;
        gc.dispose();
        draw(image);
        assertThat(sent(image)).containsExactly(16, 16, 0, 0);
        image.dispose();
    }
}
