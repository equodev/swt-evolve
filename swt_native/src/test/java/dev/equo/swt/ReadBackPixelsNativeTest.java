package dev.equo.swt;

import org.eclipse.swt.graphics.ImageData;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import javax.imageio.ImageIO;
import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import java.nio.ByteBuffer;
import java.util.Random;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Pixels read back without a PNG make the ImageData SWT's PNG reader makes of a PNG of them, field for
 * field: a reader of the image cannot tell which way it came.
 */
@Tag("native-unit")
class ReadBackPixelsNativeTest {

    @Test
    void rowsMakeWhatThePngOfTheirPixelsMakes() throws Exception {
        sameAsPng(false);
    }

    @Test
    void opaqueRowsWithoutTheirAlphaMakeWhatThePngOfTheirPixelsMakes() throws Exception {
        sameAsPng(true);
    }

    /** Random RGBA pixels, as the render side answers with them, against SWT reading a PNG of them. */
    private static void sameAsPng(boolean opaque) throws Exception {
        // An odd width, so rows are padded.
        int width = 7, height = 5;
        byte[] rgba = new byte[width * height * 4];
        new Random(3).nextBytes(rgba);
        if (opaque) for (int i = 3; i < rgba.length; i += 4) rgba[i] = (byte) 0xFF;
        BufferedImage straight = new BufferedImage(width, height, BufferedImage.TYPE_INT_ARGB);
        for (int y = 0; y < height; y++) {
            for (int x = 0; x < width; x++) {
                int i = (y * width + x) * 4;
                straight.setRGB(x, y, (rgba[i + 3] & 0xFF) << 24 | (rgba[i] & 0xFF) << 16 | (rgba[i + 1] & 0xFF) << 8 | rgba[i + 2] & 0xFF);
            }
        }
        ByteArrayOutputStream png = new ByteArrayOutputStream();
        ImageIO.write(straight, "png", png);
        ImageData fromPng = new ImageData(new java.io.ByteArrayInputStream(png.toByteArray()));

        int bytesPerLine = (width * 3 + 3) / 4 * 4;
        ByteBuffer answer = ByteBuffer.allocate(ReadBackPixels.HEADER + bytesPerLine * height + (opaque ? 0 : width * height));
        answer.put((byte) ReadBackPixels.SWT_ROWS).putInt(width).putInt(height).put((byte) (opaque ? 1 : 0));
        for (int y = 0; y < height; y++) {
            int row = ReadBackPixels.HEADER + y * bytesPerLine;
            for (int x = 0; x < width; x++) answer.put(row + x * 3, rgba, (y * width + x) * 4, 3);
        }
        if (!opaque) {
            int at = ReadBackPixels.HEADER + bytesPerLine * height;
            for (int p = 0; p < width * height; p++) answer.put(at + p, rgba[p * 4 + 3]);
        }
        // Not at the start of its array, as a comm buffer lends it.
        byte[] lent = new byte[3 + answer.capacity()];
        System.arraycopy(answer.array(), 0, lent, 3, answer.capacity());
        ImageData raw = ReadBackPixels.decode(lent, 3, answer.capacity());

        assertThat(raw.width).isEqualTo(fromPng.width);
        assertThat(raw.height).isEqualTo(fromPng.height);
        assertThat(raw.depth).isEqualTo(fromPng.depth);
        assertThat(raw.scanlinePad).isEqualTo(fromPng.scanlinePad);
        assertThat(raw.bytesPerLine).isEqualTo(fromPng.bytesPerLine);
        assertThat(raw.data).isEqualTo(fromPng.data);
        assertThat(raw.alphaData).isEqualTo(fromPng.alphaData);
        assertThat(raw.alpha).isEqualTo(fromPng.alpha);
        assertThat(raw.transparentPixel).isEqualTo(fromPng.transparentPixel);
        assertThat(raw.maskData).isEqualTo(fromPng.maskData);
        assertThat(raw.maskPad).isEqualTo(fromPng.maskPad);
        assertThat(raw.type).isEqualTo(fromPng.type);
        assertThat(raw.palette.isDirect).isEqualTo(fromPng.palette.isDirect);
        assertThat(raw.palette.redMask).isEqualTo(fromPng.palette.redMask);
        assertThat(raw.palette.greenMask).isEqualTo(fromPng.palette.greenMask);
        assertThat(raw.palette.blueMask).isEqualTo(fromPng.palette.blueMask);
    }

    @Test
    void aPngIsReadAsAPng() throws Exception {
        BufferedImage image = new BufferedImage(3, 2, BufferedImage.TYPE_INT_ARGB);
        image.setRGB(1, 1, 0x80FF0000);
        ByteArrayOutputStream png = new ByteArrayOutputStream();
        ImageIO.write(image, "png", png);
        byte[] bytes = png.toByteArray();
        ImageData read = ReadBackPixels.decode(bytes, 0, bytes.length);
        assertThat(read.width).isEqualTo(3);
        assertThat(read.getAlpha(1, 1)).isEqualTo(0x80);
        assertThat(read.getPixel(1, 1)).isEqualTo(0xFF0000);
    }
}
