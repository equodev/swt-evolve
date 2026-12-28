package dev.equo.swt;

import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.ImageData;
import org.eclipse.swt.graphics.ImageDataProvider;
import org.eclipse.swt.graphics.PaletteData;
import org.eclipse.swt.graphics.GraphicsUtils;
import org.eclipse.swt.widgets.DartMocks;
import org.eclipse.swt.widgets.Display;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

/** When two images of one frame are sent as one. */
@Tag("native-unit")
class ImageContentKeyNativeTest {

    private String autoScale;

    @BeforeEach
    void setUp() {
        autoScale = System.clearProperty("swt.autoScale");
        Config.setClientDeviceZoom(200);
    }

    @AfterEach
    void tearDown() {
        Config.setClientDeviceZoom(100);
        if (autoScale != null) System.setProperty("swt.autoScale", autoScale);
    }

    private static ImageData square(int size) {
        return new ImageData(size, size, 24, new PaletteData(0xFF0000, 0xFF00, 0xFF));
    }

    @Test
    @DisplayName("the same pixels at another size in points are another image")
    void sizeInPointsTellsImagesApart() {
        Display display = DartMocks.dartDisplay();
        Image large = new Image(display, square(32));
        Image dense = new Image(display, (ImageDataProvider) zoom -> square(16 * zoom / 100));
        Image twin = new Image(display, (ImageDataProvider) zoom -> square(16 * zoom / 100));
        GraphicsUtils.copyImage(display, dense);
        GraphicsUtils.copyImage(display, twin);

        assertThat(Serializer.wireContentKey(dense)).isEqualTo(Serializer.wireContentKey(twin))
                .isNotEqualTo(Serializer.wireContentKey(large));
        large.dispose();
        dense.dispose();
        twin.dispose();
    }
}
