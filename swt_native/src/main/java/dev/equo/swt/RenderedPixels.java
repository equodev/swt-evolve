package dev.equo.swt;

import org.eclipse.swt.graphics.Device;
import org.eclipse.swt.graphics.ImageData;
import org.eclipse.swt.widgets.Display;

import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * The pixels the render side sent back for an image a GC drew, by what the image shows: the key of
 * its starting pixels and of what was drawn on them (see {@code GCImageDrawer#contentKey}), at the
 * scale it was rasterised at. Reading an image that shows the same again takes them from here
 * instead of asking the render side to draw them again, which blocks the UI thread for a round trip.
 * The same ops on the same start rasterise to the same pixels, so what is returned is what the round
 * trip would have returned.
 *
 * <p>One per Display, as each Display has its own render side; least recently used out first.
 */
public final class RenderedPixels {

    private static final String KEY = RenderedPixels.class.getName();
    /** The pixel bytes held in all, across entries. */
    static final long MAX_BYTES = 4L << 20;

    private final LinkedHashMap<Long, ImageData> byContent = new LinkedHashMap<>(64, 0.75f, true);
    private long bytes;
    private long hits;
    private long misses;
    private final boolean keeps;

    private RenderedPixels(boolean keeps) {
        this.keeps = keeps;
    }

    /** The cache of {@code device}'s render side; one that keeps nothing when it has none (a printer). */
    public static RenderedPixels of(Device device) {
        if (!(device instanceof Display) || device.isDisposed()) return new RenderedPixels(false);
        Display display = (Display) device;
        Object held = display.getData(KEY);
        if (held instanceof RenderedPixels) return (RenderedPixels) held;
        RenderedPixels created = new RenderedPixels(true);
        display.setData(KEY, created);
        return created;
    }

    /** {@code contentKey} at the scale renders are rasterised at now; 0 when the content is unnamed. */
    public static long key(long contentKey) {
        if (contentKey == 0) return 0;
        long key = Fnv.ofLong(Fnv.ofLong(Fnv.EMPTY, contentKey), Double.doubleToLongBits(Config.rasterScale()));
        return key == 0 ? 1 : key;
    }

    /** A copy of the pixels held for {@code key}, or null. */
    public ImageData get(long key) {
        if (key == 0) return null;
        ImageData held = byContent.get(key);
        if (held == null) {
            misses++;
            return null;
        }
        hits++;
        return (ImageData) held.clone();
    }

    /** The pixels held for {@code key}, else what {@code read} answers, which is then held for it. */
    public ImageData getOrRead(long key, java.util.function.Supplier<ImageData> read) {
        ImageData held = get(key);
        if (held != null) return held;
        ImageData pixels = read.get();
        put(key, pixels);
        return pixels;
    }

    /** Holds a copy of {@code pixels} as what {@code key} shows; nothing when {@code pixels} is null. */
    public void put(long key, ImageData pixels) {
        if (!keeps || key == 0 || pixels == null || pixels.data == null) return;
        long size = sizeOf(pixels);
        if (size > MAX_BYTES / 8) return;
        ImageData previous = byContent.put(key, (ImageData) pixels.clone());
        if (previous != null) bytes -= sizeOf(previous);
        bytes += size;
        Iterator<Map.Entry<Long, ImageData>> oldest = byContent.entrySet().iterator();
        while (bytes > MAX_BYTES && oldest.hasNext()) {
            bytes -= sizeOf(oldest.next().getValue());
            oldest.remove();
        }
    }

    public long hits() {
        return hits;
    }

    public long misses() {
        return misses;
    }

    int size() {
        return byContent.size();
    }

    long bytes() {
        return bytes;
    }

    private static long sizeOf(ImageData d) {
        return (long) d.data.length + (d.alphaData == null ? 0 : d.alphaData.length) + (d.maskData == null ? 0 : d.maskData.length);
    }
}
