package dev.equo.swt;

import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.ImageData;
import org.eclipse.swt.graphics.PaletteData;

import java.io.ByteArrayInputStream;
import java.nio.ByteBuffer;
import java.util.Arrays;

/**
 * The pixels the render side answers a read-back with (image_utils.dart {@code readBackBytes}): a
 * PNG, or, where renders are deeper than 8 bits a channel, the bytes SWT's PNG reader would take from
 * that image's PNG, already laid out as the ImageData it makes of them, which skips compressing and
 * decompressing it.
 */
public final class ReadBackPixels {

    /** Marks an answer laid out as SWT's rows (a PNG starts with 0x89). */
    static final int SWT_ROWS = 2;
    /** The mark, the width and height (big-endian int32s), and 1 when every pixel is opaque. */
    static final int HEADER = 10;

    private ReadBackPixels() {
    }

    /** The image in {@code length} bytes of {@code bytes} from {@code offset}. */
    public static ImageData decode(byte[] bytes, int offset, int length) {
        if (length >= HEADER && bytes[offset] == SWT_ROWS) return fromRows(bytes, offset, length);
        return new ImageData(new ByteArrayInputStream(bytes, offset, length));
    }

    /**
     * As SWT's PNG reader lays out an RGBA image: 24-bit RGB rows padded to 4 bytes, alpha apart. The
     * answer leaves the alpha out when all of it is 255.
     */
    static ImageData fromRows(byte[] bytes, int offset, int length) {
        ByteBuffer header = ByteBuffer.wrap(bytes, offset, HEADER);
        int width = header.getInt(offset + 1);
        int height = header.getInt(offset + 5);
        boolean opaque = bytes[offset + 9] == 1;
        if (width <= 0 || height <= 0) SWT.error(SWT.ERROR_INVALID_IMAGE);
        int bytesPerLine = (width * 3 + 3) / 4 * 4;
        long rgb = (long) bytesPerLine * height;
        if (length - HEADER != rgb + (opaque ? 0 : (long) width * height)) SWT.error(SWT.ERROR_INVALID_IMAGE);
        int from = offset + HEADER;
        byte[] data = Arrays.copyOfRange(bytes, from, from + (int) rgb);
        byte[] alpha;
        if (opaque) {
            alpha = new byte[width * height];
            Arrays.fill(alpha, (byte) 0xFF);
        } else {
            alpha = Arrays.copyOfRange(bytes, from + (int) rgb, from + (int) rgb + width * height);
        }
        ImageData image = new ImageData(width, height, 24, new PaletteData(0xFF0000, 0xFF00, 0xFF), 4, data);
        image.alphaData = alpha;
        image.type = SWT.IMAGE_PNG;
        return image;
    }
}
