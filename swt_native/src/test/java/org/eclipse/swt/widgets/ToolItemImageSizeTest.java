package org.eclipse.swt.widgets;

import dev.equo.swt.Config;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.Point;
import org.junit.jupiter.api.*;

import static org.assertj.core.api.Assertions.assertThat;

/** A ToolItem is measured from its own image, as the platform measures it, whatever icons are in use. */
@Tag("native-unit")
class ToolItemImageSizeTest {

    private static final int PAD_W = 7;
    private static final int PAD_H = 6;
    private static final int ARROW = 15;

    @BeforeAll
    static void useEquo() {
        Config.forceEquo();
    }

    @AfterAll
    static void reset() {
        Config.defaultToEclipse();
    }

    @BeforeEach
    void setUp() {
        FlutterBridge.set(new RecordingBridge());
    }

    @AfterEach
    void tearDown() {
        FlutterBridge.set(null);
    }

    private static Point barSize(int style, int imageSize) {
        ToolBar bar = new ToolBar(DartMocks.dartShell(), SWT.HORIZONTAL);
        ToolItem item = new ToolItem(bar, style);
        item.setImage(new Image(DartMocks.dartDisplay(), imageSize, imageSize));
        return bar.computeSize(SWT.DEFAULT, SWT.DEFAULT);
    }

    @Test
    void an_item_is_measured_from_its_image() {
        assertThat(barSize(SWT.PUSH, 16)).isEqualTo(new Point(16 + PAD_W, 16 + PAD_H));
        assertThat(barSize(SWT.PUSH, 24)).isEqualTo(new Point(24 + PAD_W, 24 + PAD_H));
        assertThat(barSize(SWT.DROP_DOWN, 16)).as("a drop-down keeps its arrow's room")
                .isEqualTo(new Point(16 + PAD_W + ARROW, 16 + PAD_H));
    }

    @Test
    void a_bigger_image_makes_the_item_taller() {
        ToolBar bar = new ToolBar(DartMocks.dartShell(), SWT.HORIZONTAL);
        ToolItem item = new ToolItem(bar, SWT.PUSH);
        item.setImage(new Image(DartMocks.dartDisplay(), 16, 16));
        int small = item.getBounds().height;

        item.setImage(new Image(DartMocks.dartDisplay(), 48, 48));

        assertThat(item.getBounds().height).isEqualTo(small + 48 - 16);
    }
}
