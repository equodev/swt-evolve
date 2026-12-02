package org.eclipse.swt.graphics;

import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.widgets.Canvas;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.ControlHelper;
import org.eclipse.swt.widgets.DartControl;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * A control that paints through an off-screen Image (Eclipse Forms' FormText, double-buffered
 * canvases) draws its content with a GC on that Image, then copies the Image onto the event's GC. What
 * the Image GC draws is the control's content, so it takes the control's
 * {@code disable_swt_canvas_colors_<Class>} decision, as the event's GC does.
 */
class ImageGCThemedForPaintNativeTest {

    static class Buffered extends Canvas {
        Buffered(Composite parent) {
            super(parent, SWT.NONE);
        }
    }

    private ConfigFlags savedFlags;
    private Display display;
    private Shell shell;

    @BeforeEach
    void setUp() {
        Config.forceEquo();
        savedFlags = Config.getConfigFlags();
        FlutterBridge.set(new RecordingBridge());
        display = new Display();
        shell = new Shell(display);
        shell.setSize(300, 200);
    }

    @AfterEach
    void tearDown() {
        if (display != null && !display.isDisposed())
            display.dispose();
        Config.setConfigFlags(savedFlags);
        FlutterBridge.set(null);
        Config.defaultToEclipse();
    }

    @Test
    void an_image_gc_opened_in_the_paint_of_a_listed_canvas_follows_it() {
        byClass(Map.of(Buffered.class.getName(), true));

        assertThat(imageGcThemedInPaintOf(new Buffered(shell))).containsExactly(true);
    }

    @Test
    void an_image_gc_opened_in_the_paint_of_an_unlisted_canvas_carries_no_decision() {
        byClass(Map.of(Buffered.class.getName(), true));

        assertThat(imageGcThemedInPaintOf(new Canvas(shell, SWT.NONE))).containsExactly((Boolean) null);
    }

    @Test
    void an_image_gc_opened_outside_a_paint_carries_no_decision() {
        byClass(Map.of(Buffered.class.getName(), true));
        new Buffered(shell);
        Image image = new Image(display, 10, 10);
        GC gc = new GC(image);
        try {
            assertThat(themed(gc)).isNull();
        } finally {
            gc.dispose();
            image.dispose();
        }
    }

    @Test
    void the_decision_is_the_one_of_the_paint_the_gc_was_opened_in() {
        byClass(Map.of(Buffered.class.getName(), true));
        Buffered buffered = new Buffered(shell);
        buffered.setBounds(0, 0, 100, 40);
        Image image = new Image(display, 10, 10);
        List<GC> opened = new ArrayList<>();
        buffered.addPaintListener(e -> opened.add(new GC(image)));
        ControlHelper.paint((DartControl) buffered.getImpl());
        pump();
        try {
            assertThat(opened).hasSize(1);
            assertThat(themed(opened.get(0))).as("read once the paint has ended").isTrue();
        } finally {
            opened.forEach(GC::dispose);
            image.dispose();
        }
    }

    private List<Boolean> imageGcThemedInPaintOf(Canvas canvas) {
        canvas.setBounds(0, 0, 100, 40);
        pump();
        List<Boolean> themed = new ArrayList<>();
        canvas.addPaintListener(e -> {
            Image image = new Image(display, 10, 10);
            GC gc = new GC(image);
            themed.add(themed(gc));
            gc.dispose();
            e.gc.drawImage(image, 0, 0);
            image.dispose();
        });
        ControlHelper.paint((DartControl) canvas.getImpl());
        pump();
        return themed;
    }

    private void pump() {
        while (display.readAndDispatch()) {
        }
    }

    private static void byClass(Map<String, Boolean> byClass) {
        ConfigFlags flags = new ConfigFlags();
        flags.disable_swt_canvas_colors_by_class = byClass;
        Config.setConfigFlags(flags);
    }

    private static Boolean themed(GC gc) {
        return ((VGC) ((DartGC) gc.getImpl()).getValue()).getThemedCanvas();
    }
}
