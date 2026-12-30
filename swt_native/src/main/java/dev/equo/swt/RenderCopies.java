package dev.equo.swt;

import dev.equo.swt.comm.CommService;
import org.eclipse.swt.graphics.DartImage;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.widgets.Display;

import java.lang.ref.Reference;
import java.lang.ref.ReferenceQueue;
import java.lang.ref.WeakReference;
import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * The pixels of GC renders, read back after they are drawn, for a page that connects after
 * them. A render lives on the client that drew it and this side keeps only its ref
 * ({@link GCImageDrawer#endDrawCycle}), so a reloaded page is sent refs it holds nothing under and
 * draws every GC image blank. It is handed each copy under the render's own ref
 * ({@code Image/restoreRender}) before the Display is described to it again.
 *
 * <p>Web only: a desktop window is never reloaded. An image over {@link GCImageDrawer#MAX_KEYED_PIXELS}
 * pixels (a chart, a double buffer) is read only once it is left alone, a few at a time, since each
 * read holds the client's UI for some milliseconds. One over {@link #MAX_PIXELS}, or drawn when the
 * copies of large images already take {@link #MAX_LARGE_BYTES}, comes back blank after a reload.
 */
public final class RenderCopies {

    /** How long after a render is drawn its pixels are read: an image redrawn meanwhile is read once, as it ends up. */
    static final int READ_DELAY_MS = 500;

    /** The largest image read, a 4K one: the client encodes it on the thread it draws the UI on. */
    static final int MAX_PIXELS = 3840 * 2160;

    /** How many pixels of large images are read at a time, so many of them never hold the client at once. */
    static final int LARGE_PIXELS_PER_READ = 1920 * 1080;

    /** What the copies of one Display's large images may take. */
    static final int MAX_LARGE_BYTES = 32 << 20;

    /** The key a Display keeps its {@link Copies} under. */
    static final String KEY = RenderCopies.class.getName();

    /**
     * The render an image shows, and what the client answered when asked for its pixels: kept as it came,
     * for the client that is handed it ({@code ImageUtils.encodeRemoteImage}).
     */
    private static final class Copy {
        final long ref;
        final CommService comm;
        final long pixels;
        /** Whether a large render was still shown, not drawn over, at one read before this. */
        boolean leftAlone;
        boolean asked;
        volatile byte[] answer;

        Copy(long ref, CommService comm, long pixels) {
            this.ref = ref;
            this.comm = comm;
            this.pixels = pixels;
        }

        boolean large() {
            return pixels > GCImageDrawer.MAX_KEYED_PIXELS;
        }
    }

    /**
     * One Display's copies, kept in its data: each session has a Display of its own, and only the
     * Display's thread reads or writes them.
     */
    private static final class Copies {
        /** By image, the copy of the render it shows; an image let go of takes its copy with it. */
        final Map<ImageKey, Copy> byImage = new LinkedHashMap<>();
        private final ReferenceQueue<Image> letGo = new ReferenceQueue<>();
        boolean readScheduled;

        void put(Image image, Copy copy) {
            for (Reference<? extends Image> key; (key = letGo.poll()) != null; ) byImage.remove(key);
            byImage.put(new ImageKey(image, letGo), copy);
        }
    }

    /**
     * The image itself, held weakly: images made from one provider are equal ({@link Image#equals}),
     * and each shows a render of its own.
     */
    private static final class ImageKey extends WeakReference<Image> {
        private final int hash;

        ImageKey(Image image, ReferenceQueue<Image> letGo) {
            super(image, letGo);
            hash = System.identityHashCode(image);
        }

        @Override
        public int hashCode() {
            return hash;
        }

        @Override
        public boolean equals(Object other) {
            if (this == other) return true;
            Image image = get();
            return image != null && other instanceof ImageKey && ((ImageKey) other).get() == image;
        }
    }

    private RenderCopies() {
    }

    /** {@code image} now shows the render {@code ref}, drawn by {@code comm}'s client. */
    static void drawn(Image image, long ref, CommService comm) {
        if (ConfigFlags.isDesktopMode() || !(image.getImpl() instanceof DartImage) || !(image.getDevice() instanceof Display)) return;
        DartImage dart = (DartImage) image.getImpl();
        int width = dart._wireWidth(), height = dart._wireHeight();
        if (!readable(width, height)) return;
        Display display = (Display) image.getDevice();
        if (display.isDisposed()) return;
        Runnable record = () -> {
            if (display.isDisposed()) return;
            Copies copies = copiesOf(display);
            copies.put(image, new Copy(ref, comm, (long) width * height));
            scheduleRead(display, copies);
        };
        if (display.getThread() == Thread.currentThread()) record.run();
        else display.asyncExec(record);
    }

    private static void scheduleRead(Display display, Copies copies) {
        if (copies.readScheduled) return;
        copies.readScheduled = true;
        display.timerExec(READ_DELAY_MS, () -> readPending(display));
    }

    private static Copies copiesOf(Display display) {
        Object held = display.getData(KEY);
        if (held instanceof Copies) return (Copies) held;
        Copies copies = new Copies();
        display.setData(KEY, copies);
        return copies;
    }

    /** Whether an image of {@code width} x {@code height} has pixels to read, and not too many. */
    static boolean readable(int width, int height) {
        return width > 0 && height > 0 && (long) width * height <= MAX_PIXELS;
    }

    /**
     * Asks for the pixels of the renders not read yet: every small one, and of the large ones left
     * alone since the last read, {@link #LARGE_PIXELS_PER_READ} pixels or one image. Nothing waits
     * for the answer: it lands on the comm's thread, and a render replaced before it does is not kept.
     */
    private static void readPending(Display display) {
        if (display.isDisposed()) return;
        Copies copies = copiesOf(display);
        copies.readScheduled = false;
        copies.byImage.entrySet().removeIf(entry -> !shows(entry.getKey().get(), entry.getValue()));
        long largeBytes = 0;
        for (Copy copy : copies.byImage.values()) {
            byte[] answer = copy.answer;
            if (copy.large() && answer != null) largeBytes += answer.length;
        }
        long pixelsRead = 0;
        boolean more = false;
        for (Copy copy : new ArrayList<>(copies.byImage.values())) {
            if (copy.asked) continue;
            if (copy.large()) {
                if (largeBytes >= MAX_LARGE_BYTES) continue;
                if (!copy.leftAlone || pixelsRead > 0 && pixelsRead + copy.pixels > LARGE_PIXELS_PER_READ) {
                    copy.leftAlone = true;
                    more = true;
                    continue;
                }
                pixelsRead += copy.pixels;
            }
            ask(copy);
        }
        if (more) scheduleRead(display, copies);
    }

    private static void ask(Copy copy) {
        copy.asked = true;
        copy.comm.on(WireTable.TYPE_IMAGE, copy.ref, WireTable.CHANNEL_PIXELS_RESULT, byte[].class, answer -> {
            copy.comm.remove(WireTable.TYPE_IMAGE, copy.ref, WireTable.CHANNEL_PIXELS_RESULT);
            if (answer != null && answer.length > 0) copy.answer = answer;
        });
        copy.comm.send(0, 0, WireTable.CHANNEL_IMAGE_REQUEST_PIXELS, ByteBuffer.allocate(8).putLong(copy.ref).array());
    }

    /**
     * {@code answer} is what {@code comm}'s client answered for render {@code ref} to another reader
     * ({@code Image#getImageData()}). That reader's handler replaces the copy's own, so the answer
     * fills the copy too.
     */
    public static void read(Display display, CommService comm, long ref, byte[] answer) {
        if (display == null || display.isDisposed() || answer == null || answer.length == 0) return;
        Runnable fill = () -> {
            if (display.isDisposed() || !(display.getData(KEY) instanceof Copies)) return;
            for (Copy copy : ((Copies) display.getData(KEY)).byImage.values()) {
                if (copy.ref != ref || copy.comm != comm || copy.answer != null) continue;
                copy.asked = true;
                copy.answer = answer;
            }
        };
        if (display.getThread() == Thread.currentThread()) fill.run();
        else display.asyncExec(fill);
    }

    /**
     * Hands a client that has just connected, and holds no render, the copy of each one an image of
     * {@code display} still shows. A render not read before the client that drew it went cannot be
     * read any more, so its copy is dropped. On the Display's thread.
     */
    public static void restore(Display display) {
        Copies copies = copiesOf(display);
        for (ImageKey key : new ArrayList<>(copies.byImage.keySet())) {
            Copy copy = copies.byImage.get(key);
            if (copy == null) continue;
            byte[] answer = copy.answer;
            if (answer == null || !shows(key.get(), copy)) {
                copies.byImage.remove(key);
                // The client asked is gone and will not answer.
                if (answer == null && copy.asked) copy.comm.remove(WireTable.TYPE_IMAGE, copy.ref, WireTable.CHANNEL_PIXELS_RESULT);
                continue;
            }
            copy.comm.send(0, 0, WireTable.CHANNEL_IMAGE_RESTORE_RENDER,
                    ByteBuffer.allocate(8 + answer.length).putLong(copy.ref).put(answer).array());
        }
    }

    /** Whether {@code image} is live and still shows the render {@code copy} is of. */
    private static boolean shows(Image image, Copy copy) {
        if (image == null || image.isDisposed() || !(image.getImpl() instanceof DartImage)) return false;
        Long ref = ((DartImage) image.getImpl())._remoteRef();
        return ref != null && ref == copy.ref;
    }
}
