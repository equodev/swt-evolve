package dev.equo.swt;

import dev.equo.swt.comm.CommService;
import dev.equo.swt.harness.PixelsAnswer;
import org.eclipse.swt.graphics.Color;
import org.eclipse.swt.graphics.DartImage;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.GCHelper;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.widgets.DartDisplay;
import org.eclipse.swt.widgets.Display;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.lang.ref.WeakReference;
import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Consumer;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.doNothing;

/**
 * A GC render lives on the page that drew it, and this side keeps only its ref: a reloaded page is
 * sent the refs and held nothing under them, so every GC-drawn image came back blank. Its
 * pixels are read back once drawn and handed to the reloaded page under the same ref.
 */
class RenderCopiesTest extends SerializeTestBase {

    private boolean bootstrapped;
    private Comm comm;
    private Display display;
    private final List<Runnable> timers = new ArrayList<>();

    @BeforeEach
    void useARecordingDisplayComm() {
        bootstrapped = FlutterBridge.displayBootstrapped;
        FlutterBridge.displayBootstrapped = true;
        comm = new Comm();
        FlutterBridge.setDisplayGcCommResolver(d -> comm);
        display = (Display) org.eclipse.swt.widgets.Mocks.device();
        display.setData(RenderCopies.KEY, null);
        doAnswer(inv -> timers.add(inv.getArgument(1))).when(impl()).timerExec(anyInt(), any());
    }

    @AfterEach
    void dropTheRecordingDisplayComm() {
        doNothing().when(impl()).timerExec(anyInt(), any());
        display.setData(RenderCopies.KEY, null);
        FlutterBridge.setDisplayGcCommResolver(null);
        FlutterBridge.displayBootstrapped = bootstrapped;
    }

    @Test
    void a_small_gc_image_is_handed_to_a_reloaded_page_under_its_ref() {
        Image swatch = filled(16, 16, new Color(display, 255, 0, 0));
        long ref = refOf(swatch);

        runTimers();
        assertThat(comm.pixelRequests).as("the pixels were never read back").containsExactly(ref);

        RenderCopies.restore(display);
        assertThat(comm.restored).as("the reloaded page was not handed the render").containsOnlyKeys(ref);
        assertThat(comm.restored.get(ref)).as("the copy names the theme pick the render was drawn under").isEqualTo(Comm.answer(ref));
        swatch.dispose();
    }

    @Test
    void a_reloaded_page_is_handed_the_copies_again_on_the_next_reload() {
        Image swatch = filled(16, 16, new Color(display, 255, 0, 0));
        long ref = refOf(swatch);
        runTimers();

        RenderCopies.restore(display);
        comm.restored.clear();
        RenderCopies.restore(display);

        assertThat(comm.restored).containsOnlyKeys(ref);
        swatch.dispose();
    }

    @Test
    void an_image_redrawn_before_it_is_read_is_handed_over_as_it_ends_up() {
        Image swatch = filled(16, 16, new Color(display, 255, 0, 0));
        long first = refOf(swatch);
        GC again = new GC(swatch);
        again.drawLine(0, 0, 15, 15);
        again.dispose();
        long last = refOf(swatch);
        assertThat(last).isNotEqualTo(first);

        runTimers();
        RenderCopies.restore(display);

        assertThat(comm.pixelRequests).as("one read, of the render it shows").containsExactly(last);
        assertThat(comm.restored).containsOnlyKeys(last);
        swatch.dispose();
    }

    @Test
    void a_large_gc_image_is_handed_over_once_it_is_left_alone() {
        Image chart = filled(1920, 1080, new Color(display, 0, 0, 255));
        long ref = refOf(chart);

        runTimers();
        assertThat(comm.pixelRequests).as("it may still be being drawn").isEmpty();
        runTimers();
        RenderCopies.restore(display);

        assertThat(comm.pixelRequests).containsExactly(ref);
        assertThat(comm.restored).containsOnlyKeys(ref);
        assertThat(timers).as("nothing is left to read").isEmpty();
        chart.dispose();
    }

    @Test
    void a_large_image_redrawn_all_the_time_is_not_read_until_it_stops() {
        Image animation = filled(800, 600, new Color(display, 0, 0, 255));
        for (int frame = 0; frame < 5; frame++) {
            runTimers();
            GC gc = new GC(animation);
            gc.drawLine(0, 0, frame, frame);
            gc.dispose();
        }
        assertThat(comm.pixelRequests).isEmpty();

        runTimers();
        runTimers();

        assertThat(comm.pixelRequests).containsExactly(refOf(animation));
        animation.dispose();
    }

    @Test
    void large_images_are_read_a_few_at_a_time() {
        List<Image> charts = new ArrayList<>();
        for (int i = 0; i < 3; i++) charts.add(filled(1920, 1080, new Color(display, 0, 0, 255)));

        runTimers();
        for (int read = 1; read <= 3; read++) {
            runTimers();
            assertThat(comm.pixelRequests).hasSize(read);
        }
        RenderCopies.restore(display);

        assertThat(comm.restored).hasSize(3);
        charts.forEach(Image::dispose);
    }

    @Test
    void the_copies_of_large_images_stay_within_their_bound() {
        comm.padding = RenderCopies.MAX_LARGE_BYTES / 2;
        List<Image> charts = new ArrayList<>();
        for (int i = 0; i < 3; i++) charts.add(filled(1920, 1080, new Color(display, 0, 0, 255)));

        for (int i = 0; i < 6; i++) runTimers();
        assertThat(comm.pixelRequests).as("the third would go over the bound").hasSize(2);
        assertThat(timers).as("nothing waits for room").isEmpty();

        charts.remove(0).dispose();
        Image next = filled(16, 16, new Color(display, 255, 0, 0));
        for (int i = 0; i < 3; i++) runTimers();
        assertThat(comm.pixelRequests).as("a disposed image makes room").hasSize(4);
        charts.forEach(Image::dispose);
        next.dispose();
    }

    @Test
    void an_image_with_no_pixels_or_past_the_largest_read_has_no_copy() {
        assertThat(RenderCopies.readable(1, 1)).isTrue();
        assertThat(RenderCopies.readable(3840, 2160)).as("at the limit").isTrue();
        assertThat(RenderCopies.readable(3841, 2160)).as("over the limit").isFalse();
        assertThat(RenderCopies.readable(1 << 16, 1 << 16)).as("a pixel count past an int").isFalse();
        // ImageData's size fields are public, so an application can leave one at 0.
        assertThat(RenderCopies.readable(0, 4)).as("no width").isFalse();
        assertThat(RenderCopies.readable(4, 0)).as("no height").isFalse();
    }

    @Test
    void an_image_is_small_up_to_the_limit_and_only_when_it_has_pixels() {
        assertThat(GCImageDrawer.keyedSize(128, 128)).as("at the limit").isTrue();
        assertThat(GCImageDrawer.keyedSize(129, 128)).as("over the limit").isFalse();
        assertThat(GCImageDrawer.keyedSize(1 << 16, 1 << 16)).as("a pixel count past an int").isFalse();
        // ImageData's size fields are public, so an application can leave one at 0.
        assertThat(GCImageDrawer.keyedSize(0, 4)).as("no width").isFalse();
        assertThat(GCImageDrawer.keyedSize(4, 0)).as("no height").isFalse();
    }

    @Test
    void a_disposed_image_is_not_handed_over() {
        Image swatch = filled(16, 16, new Color(display, 255, 0, 0));
        runTimers();
        swatch.dispose();

        RenderCopies.restore(display);

        assertThat(comm.restored).isEmpty();
    }

    @Test
    void a_render_whose_pixels_never_came_back_is_not_handed_over() {
        comm.answers = false;
        Image swatch = filled(16, 16, new Color(display, 255, 0, 0));
        runTimers();

        RenderCopies.restore(display);

        assertThat(comm.restored).isEmpty();
        swatch.dispose();
    }

    @Test
    void a_render_dropped_while_its_read_is_in_flight_stops_listening_for_the_answer() {
        comm.answers = false;
        Image swatch = filled(16, 16, new Color(display, 255, 0, 0));
        runTimers();

        RenderCopies.restore(display);

        assertThat(comm.handlers).as("the dropped render's pixel handler is still registered").isEmpty();
        swatch.dispose();
    }

    @Test
    void the_application_reading_a_render_meanwhile_fills_its_copy() {
        comm.answers = false;
        Image swatch = filled(16, 16, new Color(display, 255, 0, 0));
        long ref = refOf(swatch);
        runTimers();

        comm.answers = true;
        byte[] read = GCHelper.fetchRemotePixels(display, comm, ref, 1000);
        assertThat(read).isEqualTo(Comm.png(ref));
        RenderCopies.restore(display);

        assertThat(comm.restored).as("the application's read did not reach the render's copy").containsOnlyKeys(ref);
        assertThat(comm.restored.get(ref)).as("the copy names the theme pick the render was drawn under").isEqualTo(Comm.answer(ref));
        swatch.dispose();
    }

    @Test
    void an_image_let_go_of_takes_its_copy_with_it() throws InterruptedException {
        long ref = refOf(filled(16, 16, new Color(display, 255, 0, 0)));
        runTimers();
        WeakReference<byte[]> copy = comm.answered.get(ref);

        Image other = null;
        for (int i = 0; i < 50 && copy.get() != null; i++) {
            System.gc();
            Thread.sleep(20);
            other = filled(16, 16, new Color(display, 0, 0, 255));
        }

        assertThat(copy.get()).as("the copy of an image nothing holds").isNull();
        other.dispose();
    }

    /** The shared mock display's impl, which takes the stubs its Display delegates to. */
    private DartDisplay impl() {
        return (DartDisplay) display.getImpl();
    }

    private Image filled(int width, int height, Color color) {
        Image image = new Image(display, width, height);
        GC gc = new GC(image);
        gc.setBackground(color);
        gc.fillRectangle(0, 0, width, height);
        gc.dispose();
        return image;
    }

    private static long refOf(Image image) {
        Long ref = ((DartImage) image.getImpl())._remoteRef();
        assertThat(ref).as("the GC's drawing never became a render").isNotNull();
        return ref;
    }

    private void runTimers() {
        List<Runnable> due = new ArrayList<>(timers);
        timers.clear();
        due.forEach(Runnable::run);
    }

    /** Records the pixel requests and restores, and answers each request with a PNG naming its ref, drawn under a theme pick. */
    static final class Comm implements CommService {
        /** The answers sent, which only a copy holds on to. */
        final Map<Long, WeakReference<byte[]>> answered = new HashMap<>();
        final List<Long> pixelRequests = new ArrayList<>();
        final Map<Long, byte[]> restored = new HashMap<>();
        final Map<String, Consumer<?>> handlers = new HashMap<>();
        boolean answers = true;
        /** How many bytes each answer carries past its own. */
        int padding;

        /** Stands for the client's PNG of render {@code ref}. */
        static byte[] png(long ref) {
            return ("png of " + ref).getBytes(java.nio.charset.StandardCharsets.UTF_8);
        }

        /** The client's whole answer for render {@code ref}. */
        static byte[] answer(long ref) {
            return PixelsAnswer.of(png(ref), 1, 0.12, 0.13, 0.9);
        }

        @Override
        @SuppressWarnings("unchecked")
        public synchronized void send(int type, long id, int channel, byte[] payload) {
            if (channel == WireTable.CHANNEL_IMAGE_REQUEST_PIXELS) {
                long ref = ByteBuffer.wrap(payload).getLong();
                pixelRequests.add(ref);
                Consumer<Object> answer = (Consumer<Object>) handlers.get(name(WireTable.TYPE_IMAGE, ref, WireTable.CHANNEL_PIXELS_RESULT));
                if (answers && answer != null) {
                    byte[] sent = answer(ref);
                    if (padding > 0) sent = Arrays.copyOf(sent, sent.length + padding);
                    answered.put(ref, new WeakReference<>(sent));
                    answer.accept(sent);
                }
            } else if (channel == WireTable.CHANNEL_IMAGE_RESTORE_RENDER) {
                ByteBuffer frame = ByteBuffer.wrap(payload);
                restored.put(frame.getLong(), Arrays.copyOfRange(payload, 8, payload.length));
            }
        }

        @Override
        public void sendFrame(byte[] frame, int offset, int length) {
        }

        @Override
        public synchronized <T> void on(int type, long id, int channel, Class<T> cls, Consumer<T> callback) {
            handlers.put(name(type, id, channel), callback);
        }

        @Override
        public synchronized void remove(int type, long id, int channel) {
            handlers.remove(name(type, id, channel));
        }

        private static String name(int type, long id, int channel) {
            return type + "/" + id + "/" + channel;
        }

        @Override
        public int getPort() {
            return 0;
        }

        @Override
        public void stop() {
        }
    }
}
