package org.eclipse.swt.graphics;

import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.BatchEntries;
import dev.equo.swt.harness.GcFrames;
import dev.equo.swt.harness.RecordingBridge;
import dev.equo.swt.harness.WireValues;
import org.eclipse.swt.SWT;
import org.eclipse.swt.widgets.Canvas;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Control;
import org.eclipse.swt.widgets.DartMocks;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * {@code swt.evolve.canvas_keep_data_colors_<Class>} turns per control class whether a themed GC
 * keeps the hue of the application's saturated fills. Each GC carries the decision for the control
 * it draws on, whatever the global flag says, or none when no listed class covers it.
 */
@Tag("native-unit")
class GCKeepDataColorsNativeTest {

    static class Grid extends Canvas {
        Grid(Composite parent) {
            super(parent, SWT.NONE);
        }
    }

    static class FrozenGrid extends Grid {
        FrozenGrid(Composite parent) {
            super(parent);
        }
    }

    static class Chart extends Composite {
        Chart(Composite parent) {
            super(parent, SWT.NONE);
        }
    }

    private ConfigFlags savedFlags;
    private RecordingBridge bridge;
    private Display display;
    private Shell shell;

    @BeforeEach
    void setUp() {
        savedFlags = Config.getConfigFlags();
        bridge = new RecordingBridge();
        FlutterBridge.set(bridge);
        display = DartMocks.dartDisplay();
        shell = DartMocks.dartShell(display);
    }

    @AfterEach
    void tearDown() {
        Config.setConfigFlags(savedFlags);
        FlutterBridge.set(null);
    }

    @ParameterizedTest
    @ValueSource(booleans = {true, false})
    void a_listed_class_decides_either_way_whatever_the_global_flag(boolean global) {
        flags(global, Map.of(Grid.class.getName(), false, Chart.class.getName(), true));
        Composite unlisted = new Composite(shell, SWT.NONE);

        assertThat(keeps(new Grid(shell))).isFalse();
        assertThat(keeps(new Chart(shell))).isTrue();
        assertThat(keeps(unlisted))
                .as("an unlisted control is left to the global flag")
                .isNull();
    }

    @ParameterizedTest
    @ValueSource(booleans = {true, false})
    void the_nearest_listed_class_wins(boolean inner) {
        flags(true, Map.of(Grid.class.getName(), !inner, Chart.class.getName(), inner));
        Grid grid = new Grid(shell);
        Chart chart = new Chart(grid);
        Composite cell = new Composite(chart, SWT.NONE);

        assertThat(keeps(chart)).isEqualTo(inner);
        assertThat(keeps(cell))
                .as("a bare control follows the nearest listed one containing it")
                .isEqualTo(inner);
        assertThat(keeps(grid)).isEqualTo(!inner);
    }

    @ParameterizedTest
    @ValueSource(booleans = {true, false})
    void a_subclass_of_a_listed_class_follows_it(boolean value) {
        flags(!value, Map.of(Grid.class.getName(), value));

        assertThat(keeps(new FrozenGrid(shell))).isEqualTo(value);
    }

    @ParameterizedTest
    @ValueSource(booleans = {true, false})
    void a_gc_on_an_image_follows_the_global_flag(boolean global) {
        flags(global, Map.of(Image.class.getName(), !global, Canvas.class.getName(), !global));
        Image image = new Image(display, 4, 4);
        GC gc = new GC(image);
        try {
            assertThat(((VGC) ((DartGC) gc.getImpl()).getValue()).getKeepDataColors()).isNull();
        } finally {
            gc.dispose();
            image.dispose();
        }
    }

    @ParameterizedTest
    @ValueSource(booleans = {true, false})
    void an_explicit_value_travels_and_no_decision_stays_off_the_wire(boolean value) {
        flags(!value, Map.of(Grid.class.getName(), value));
        Grid grid = new Grid(shell);
        Composite unlisted = new Composite(shell, SWT.NONE);

        assertThat(WireValues.find(sent(grid), m -> Boolean.valueOf(value).equals(m.get("keepDataColors")))).isNotEmpty();
        assertThat(WireValues.containsText(sent(unlisted), "keepDataColors")).isFalse();
    }

    private static void flags(boolean global, Map<String, Boolean> byClass) {
        ConfigFlags flags = new ConfigFlags();
        flags.canvas_keep_data_colors = global;
        flags.canvas_keep_data_colors_by_class = byClass;
        Config.setConfigFlags(flags);
    }

    private static Boolean keeps(Control control) {
        GC gc = new GC(control);
        try {
            return ((VGC) ((DartGC) gc.getImpl()).getValue()).getKeepDataColors();
        } finally {
            gc.dispose();
        }
    }

    /** What a GC on {@code control} sends: its state, with what it drew. */
    private List<Object> sent(Control control) {
        bridge.comm.sent.clear();
        GC gc = new GC(control);
        gc.drawLine(0, 0, 1, 1);
        gc.dispose();
        return BatchEntries.of(bridge.comm.sent).stream().map(GcFrames.Entry::value).toList();
    }
}
