package org.eclipse.swt.graphics;

import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.PixelsAnswer;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.SWTException;
import org.eclipse.swt.widgets.DartMocks;
import org.eclipse.swt.widgets.Display;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicReference;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.junit.jupiter.api.Assumptions.assumeTrue;

/** What {@link DartImage} does when it is driven directly rather than through the dual-run API tests. */
@Tag("native-unit")
class ImageImplementationNativeTest {

    private Display display;

    @BeforeEach
    void setUp() {
        FlutterBridge.set(new RecordingBridge());
        display = DartMocks.dartDisplay();
    }

    @AfterEach
    void tearDown() {
        FlutterBridge.set(null);
    }

    private static DartImage impl(Image image) {
        return (DartImage) image.getImpl();
    }

    private static ImageData direct(int width, int height) {
        return new ImageData(width, height, 24, new PaletteData(0xFF0000, 0xFF00, 0xFF));
    }

    private static void completeLater(CompletableFuture<Void> future) {
        new Thread(() -> {
            try {
                Thread.sleep(20);
            } catch (InterruptedException ignored) {
            }
            future.complete(null);
        }).start();
    }

    @Test
    @DisplayName("an image made without pixels is Dart-backed, has no size, and takes pixels later")
    void imageWithoutPixels() {
        Image image = new Image(display);

        assertThat(image.getImpl()).isInstanceOf(DartImage.class);
        assertThat(impl(image)._wireWidth()).isZero();
        assertThat(impl(image)._wireHeight()).isZero();
        assertThat(image.getBounds()).isEqualTo(new Rectangle(0, 0, -1, -1));
        assertThat(image.getBackground()).as("no pixels, no transparent pixel").isNull();
        image.setBackground(new Color(display, 1, 2, 3));
        assertThat(image.getBackground()).isNull();

        impl(image)._updateImageData(direct(3, 2));

        assertThat(impl(image)._wireWidth()).isEqualTo(3);
        assertThat(impl(image)._wireHeight()).isEqualTo(2);
        assertThat(image.getBounds()).isEqualTo(new Rectangle(0, 0, 3, 2));
    }

    @Test
    @DisplayName("an implementation built without its API object creates one, once, bound to itself")
    void implementationWithoutApiCreatesOne() {
        DartImage impl = new DartImage(display, 3, 3, null);

        Image api = impl.getApi();

        assertThat(api.getImpl()).isSameAs(impl);
        assertThat(impl.getApi()).isSameAs(api);
    }

    @Test
    @DisplayName("a GC asks the image for its context without data, and a context handle is released")
    void gcContextWithoutData() {
        Image image = new Image(display, 3, 3);

        assertThat(image.internal_new_GC(null)).isZero();
        image.internal_dispose_GC(0, null);
        image.internal_dispose_GC(1, null);
        GCData data = new GCData();
        data.style = SWT.RIGHT_TO_LEFT;
        image.internal_new_GC(data);
        assertThat(data.style).isEqualTo(SWT.RIGHT_TO_LEFT);
        assertThat(data.image).isSameAs(image);
        image.dispose();
    }

    @Test
    @DisplayName("the remote render an image is drawn from is replaced, not duplicated, by a new one")
    void remoteRefIsReplaced() {
        Image image = new Image(display, 2, 2);

        impl(image)._setRemoteRef(1L);
        impl(image)._setRemoteRef(1L);
        assertThat(impl(image)._remoteRef()).isEqualTo(1L);
        impl(image)._setRemoteRef(2L);
        assertThat(impl(image)._remoteRef()).isEqualTo(2L);
        image.dispose();
    }

    @Test
    @DisplayName("a render that is not pending has nothing to cancel, and a pending one is completed")
    void cancelRender() {
        Image image = new Image(display, 2, 2);
        impl(image).cancelRenderFuture();
        CompletableFuture<Void> done = CompletableFuture.completedFuture(null);
        impl(image)._pendingRenderFuture(done);
        impl(image).cancelRenderFuture();
        CompletableFuture<Void> pending = new CompletableFuture<>();
        impl(image)._pendingRenderFuture(pending);

        impl(image).cancelRenderFuture();

        assertThat(pending).isDone();
        CompletableFuture<Void> elsewhere = new CompletableFuture<>();
        impl(image)._pendingRenderFuture(elsewhere);
        Thread other = new Thread(impl(image)::cancelRenderFuture);
        other.start();
        try {
            other.join(5000);
        } catch (InterruptedException e) {
            throw new AssertionError(e);
        }
        assertThat(elsewhere).as("cancelled off the UI thread, where there is no display to wake").isDone();
        image.dispose();
    }

    @Test
    @DisplayName("a render that fails while it is waited for ends the wait")
    void failedRenderEndsTheWait() {
        Image image = new Image(display, 2, 2);
        CompletableFuture<Void> failing = new CompletableFuture<>();
        impl(image)._pendingRenderFuture(failing);
        new Thread(() -> {
            try {
                Thread.sleep(20);
            } catch (InterruptedException ignored) {
            }
            failing.completeExceptionally(new IllegalStateException("render failed"));
        }).start();

        assertThat(image.getImageData().width).isEqualTo(2);
        image.dispose();
    }

    @Test
    @DisplayName("a render that already finished is not waited for")
    void finishedRenderIsNotWaitedFor() {
        Image image = new Image(display, 2, 2);
        impl(image)._pendingRenderFuture(CompletableFuture.completedFuture(null));

        assertThat(image.getImageData().width).isEqualTo(2);
        image.dispose();
    }

    /**
     * Pixels are read back from {@code getImageData(int)}, an overload SWT has from 3.106; below it
     * {@code getImageData()} answers from the image's own buffer and asks the render side nothing.
     */
    private static boolean readsBackTheRenderSide() {
        try {
            Image.class.getMethod("getImageData", int.class);
            return true;
        } catch (NoSuchMethodException e) {
            return false;
        }
    }

    @Test
    @DisplayName("pixels the render side kept are fetched on read; an empty answer is an IO error, garbage is dropped")
    void remotePixels() {
        assumeTrue(readsBackTheRenderSide(), "this SWT release answers from the buffer only");
        Image image = new Image(display, 2, 2);
        impl(image)._adoptRemoteRender(5L, answering(new byte[] {1, 2, 3}));
        assertThat(image.getImageData().width).as("undecodable pixels leave the buffer as it was").isEqualTo(2);

        impl(image)._adoptRemoteRender(6L, answering(new byte[0]));
        assertThatThrownBy(image::getImageData)
                .isInstanceOfSatisfying(SWTException.class, e -> assertThat(e.code).isEqualTo(SWT.ERROR_IO));
        impl(image)._adoptRemoteRender(8L, answering(null));
        assertThatThrownBy(image::getImageData)
                .isInstanceOfSatisfying(SWTException.class, e -> assertThat(e.code).isEqualTo(SWT.ERROR_IO));
        impl(image)._adoptRemoteRender(9L, null);
        assertThat(image.getImageData().width).as("no comm to ask, the buffer stands").isEqualTo(2);
        impl(image)._adoptRemoteRender(null, answering(new byte[0]));
        assertThat(image.getImageData().width).as("no render to ask for").isEqualTo(2);
        image.dispose();
    }

    @Test
    @DisplayName("a copy has the pixels the render side kept for its source")
    void copyFetchesTheSourcesRemotePixels() {
        ImageData blue = new ImageData(2, 2, 24, new PaletteData(0xFF0000, 0xFF00, 0xFF));
        for (int x = 0; x < 2; x++)
            for (int y = 0; y < 2; y++)
                blue.setPixel(x, y, 0xFF);
        ImageLoader loader = new ImageLoader();
        loader.data = new ImageData[] {blue};
        java.io.ByteArrayOutputStream png = new java.io.ByteArrayOutputStream();
        loader.save(png, SWT.IMAGE_PNG);

        Image source = new Image(display, 2, 2);
        impl(source)._adoptRemoteRender(5L, answering(png.toByteArray()));
        Image copy = new Image(display, source, SWT.IMAGE_COPY);

        ImageData data = copy.getImageData();
        assertThat(data.palette.getRGB(data.getPixel(1, 1))).isEqualTo(new RGB(0, 0, 255));
        copy.dispose();
        source.dispose();
    }

    @Test
    @DisplayName("an image showing what an earlier one showed takes its pixels without asking the render side again")
    void samePixelsAreNotAskedTwice() {
        assumeTrue(readsBackTheRenderSide(), "this SWT release answers from the buffer only");
        ImageData blue = new ImageData(2, 2, 24, new PaletteData(0xFF0000, 0xFF00, 0xFF));
        for (int x = 0; x < 2; x++)
            for (int y = 0; y < 2; y++)
                blue.setPixel(x, y, 0xFF);
        ImageLoader loader = new ImageLoader();
        loader.data = new ImageData[] {blue};
        java.io.ByteArrayOutputStream png = new java.io.ByteArrayOutputStream();
        loader.save(png, SWT.IMAGE_PNG);
        long key = 0x5EED_0001L;

        Image first = new Image(display, 2, 2);
        dev.equo.swt.harness.RecordingComm firstComm = (dev.equo.swt.harness.RecordingComm) answering(png.toByteArray());
        impl(first)._adoptRemoteRender(11L, firstComm, key);
        ImageData read = first.getImageData();
        assertThat(firstComm.messages()).as("the first read asks").isEqualTo(1);

        Image second = new Image(display, 2, 2);
        dev.equo.swt.harness.RecordingComm secondComm = (dev.equo.swt.harness.RecordingComm) answering(new byte[0]);
        impl(second)._adoptRemoteRender(12L, secondComm, key);
        ImageData again = second.getImageData();
        assertThat(secondComm.messages()).as("the same content is not asked for again").isZero();
        assertThat(again.data).isEqualTo(read.data);
        again.setPixel(0, 0, 0);
        assertThat(second.getImageData().getPixel(0, 0)).as("each read is a copy").isEqualTo(read.getPixel(0, 0));

        Image other = new Image(display, 2, 2);
        dev.equo.swt.harness.RecordingComm otherComm = (dev.equo.swt.harness.RecordingComm) answering(png.toByteArray());
        impl(other)._adoptRemoteRender(13L, otherComm, key + 1);
        other.getImageData();
        assertThat(otherComm.messages()).as("other content is asked for").isEqualTo(1);

        Image unnamed = new Image(display, 2, 2);
        dev.equo.swt.harness.RecordingComm unnamedComm = (dev.equo.swt.harness.RecordingComm) answering(png.toByteArray());
        impl(unnamed)._adoptRemoteRender(14L, unnamedComm, 0);
        unnamed.getImageData();
        assertThat(unnamedComm.messages()).as("a render that is not named is always asked for").isEqualTo(1);
        first.dispose();
        second.dispose();
        other.dispose();
        unnamed.dispose();
    }

    @Test
    @DisplayName("a copy waits for a render of its source in flight")
    void copyWaitsForTheSourcesRenderInFlight() {
        Image source = new Image(display, 2, 2);
        CompletableFuture<Void> render = new CompletableFuture<>();
        impl(source)._pendingRenderFuture(render);
        completeLater(render);
        Image copy = new Image(display, source, SWT.IMAGE_COPY);

        assertThat(render).isDone();
        copy.dispose();
        source.dispose();
    }

    private static dev.equo.swt.comm.CommService answering(byte[] answer) {
        return new dev.equo.swt.harness.RecordingComm() {
            @Override
            @SuppressWarnings("unchecked")
            public void send(String eventName, byte[] payload) {
                super.send(eventName, payload);
                long ref = java.nio.ByteBuffer.wrap(payload).getLong();
                java.util.function.Consumer<byte[]> handler = (java.util.function.Consumer<byte[]>) handlers.get("Image/" + ref + "/pixelsResult");
                if (handler != null)
                    handler.accept(PixelsAnswer.of(answer));
            }
        };
    }

    @Test
    @DisplayName("reading pixels waits for a render in flight, in a browser and on the desktop")
    void readWaitsForARenderInFlight() {
        assumeTrue(readsBackTheRenderSide(), "this SWT release answers from the buffer only");
        Image image = new Image(display, 2, 2);
        CompletableFuture<Void> web = new CompletableFuture<>();
        impl(image)._pendingRenderFuture(web);
        completeLater(web);
        assertThat(image.getImageData().width).isEqualTo(2);
        assertThat(web).isDone();

        String mode = ConfigFlags.mode();
        ConfigFlags.setMode(ConfigFlags.MODE_DESKTOP);
        try {
            CompletableFuture<Void> desktop = new CompletableFuture<>();
            impl(image)._pendingRenderFuture(desktop);
            completeLater(desktop);
            assertThat(image.getImageData().width).isEqualTo(2);
            assertThat(desktop).isDone();
        } finally {
            if (mode == null)
                System.clearProperty(ConfigFlags.MODE_PROPERTY);
            else
                ConfigFlags.setMode(mode);
        }
        image.dispose();
    }

    @Test
    @DisplayName("an interrupted read stops waiting and keeps the interrupt; off the UI thread it does not wait")
    void readThatDoesNotWait() throws Exception {
        Image image = new Image(display, 2, 2);
        impl(image)._pendingRenderFuture(new CompletableFuture<>());
        Thread.currentThread().interrupt();
        try {
            assertThat(image.getImageData().width).isEqualTo(2);
            assertThat(Thread.currentThread().isInterrupted()).isTrue();
        } finally {
            Thread.interrupted();
        }
        AtomicReference<ImageData> read = new AtomicReference<>();
        Thread other = new Thread(() -> read.set(image.getImageData()));
        other.start();
        other.join(5000);
        assertThat(read.get().width).isEqualTo(2);
        image.dispose();
    }

    @Test
    @DisplayName("images from two file providers are not equal, even of the same file")
    void equalityByFileProvider() throws Exception {
        File png = File.createTempFile("imageimpl", ".png");
        png.deleteOnExit();
        ImageLoader loader = new ImageLoader();
        loader.data = new ImageData[] {direct(2, 2)};
        loader.save(png.getAbsolutePath(), SWT.IMAGE_PNG);
        Image fileA = new Image(display, (ImageFileNameProvider) zoom -> zoom == 100 ? png.getAbsolutePath() : null);
        Image fileB = new Image(display, (ImageFileNameProvider) zoom -> zoom == 100 ? png.getAbsolutePath() : null);

        assertThat(fileA).isNotEqualTo(fileB);
        fileA.dispose();
        fileB.dispose();
    }

    @Test
    @DisplayName("an image read from a stream sends its pixels to the client")
    void streamPixelsReachTheWire() {
        ByteArrayOutputStream png = new ByteArrayOutputStream();
        ImageLoader loader = new ImageLoader();
        loader.data = new ImageData[] {direct(2, 2)};
        loader.save(png, SWT.IMAGE_PNG);
        Image image = new Image(display, new ByteArrayInputStream(png.toByteArray()));

        assertThat(((DartImage) image.getImpl())._imageDataForWire()).isNotNull();
        image.dispose();
    }

    @Test
    @DisplayName("a GC on a copy starts from the copied pixels, a GC on a new image from none")
    void aGcOnACopyKeepsItsPixelsOnTheWire() {
        Image blank = new Image(display, 4, 4);
        Image copy = new Image(display, blank, SWT.IMAGE_COPY);
        ((DartImage) blank.getImpl())._renderOwnsPixels();
        ((DartImage) copy.getImpl())._renderOwnsPixels();

        assertThat(((DartImage) blank.getImpl())._imageDataForWire()).isNull();
        assertThat(((DartImage) copy.getImpl())._imageDataForWire()).isNotNull();
        blank.dispose();
        copy.dispose();
    }

    @Test
    @DisplayName("once a GC binds an image, it no longer holds its allocated blank buffer")
    void aBoundImageDropsItsScratchBuffer() {
        Image image = new Image(display, 4, 4);
        assertThat(impl(image).scratchBuffer).isNotNull();

        impl(image)._renderOwnsPixels();

        assertThat(impl(image).scratchBuffer).isNull();
        assertThat(impl(image)._imageDataForWire()).isNull();
        image.dispose();
    }

    @Test
    @DisplayName("images built from different sources are not equal")
    void equalityBySource() {
        Image fromProvider = new Image(display, (ImageDataProvider) zoom -> direct(2, 2));
        Image plain = new Image(display, 2, 2);

        assertThat(fromProvider).isNotEqualTo(plain);
        assertThat(plain).isNotEqualTo(fromProvider);
        plain.dispose();
        fromProvider.dispose();
    }

    // SWT 3.106 (build 4763) copies the provider into a flagged image and compares only the providers,
    // natively too, so there a gray copy equals its source.
    @Test
    @DisplayName("a style flag tells a copy from the image it was made of")
    void equalityByStyleFlag() {
        assumeTrue(SWT.getVersion() != 4763);
        Image fromProvider = new Image(display, (ImageDataProvider) zoom -> direct(2, 2));
        Image gray = new Image(display, fromProvider, SWT.IMAGE_GRAY);

        assertThat(gray).isNotEqualTo(fromProvider);
        gray.dispose();
        fromProvider.dispose();
    }
}
