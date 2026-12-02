package dev.equo.swt;

import dev.equo.swt.harness.WireFrames;
import dev.equo.swt.harness.WireValues;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * {@code -Dswt.evolve.canvas_keep_data_colors}, on unless set to false, and its per-class
 * {@code canvas_keep_data_colors_<Class>}, keyed by the application's class name as written.
 */
class ConfigKeepDataColorsTest {

    private static final String GLOBAL = "swt.evolve.canvas_keep_data_colors";
    private static final String GRID = Config.CANVAS_KEEP_DATA_COLORS_BY_CLASS + "a.Grid";
    private static final String RAMP = Config.CANVAS_KEEP_DATA_COLORS_BY_CLASS + "b.Ramp$1";
    private static final String BLANK = Config.CANVAS_KEEP_DATA_COLORS_BY_CLASS + "c.Blank";

    private ConfigFlags savedFlags;

    @AfterEach
    void clearProperties() {
        System.clearProperty(GLOBAL);
        System.clearProperty(GRID);
        System.clearProperty(RAMP);
        System.clearProperty(BLANK);
        if (savedFlags != null)
            Config.setConfigFlags(savedFlags);
    }

    @Test
    void onUnlessSetToFalse() {
        assertThat(loaded().canvas_keep_data_colors).isTrue();

        System.setProperty(GLOBAL, "false");
        assertThat(loaded().canvas_keep_data_colors).isFalse();
    }

    @Test
    void eachClassKeepsItsValueAndItsCase() {
        System.setProperty(GRID, "false");
        System.setProperty(RAMP, "true");
        System.setProperty(BLANK, " ");

        assertThat(loaded().canvas_keep_data_colors_by_class)
                .containsExactly(Map.entry("a.Grid", false), Map.entry("b.Ramp$1", true));
    }

    @Test
    void theGlobalFlagIsNotAClass() {
        System.setProperty(GLOBAL, "false");

        assertThat(loaded().canvas_keep_data_colors_by_class).isNull();
    }

    @Test
    void theGlobalFlagTravelsAndTheMapStaysInJava() throws Exception {
        ConfigFlags flags = new ConfigFlags();
        flags.canvas_keep_data_colors = false;
        flags.canvas_keep_data_colors_by_class = Map.of("a.Grid", true);

        Map<String, Object> described = WireFrames.describe(flags);

        assertThat(WireValues.find(described, m -> Boolean.FALSE.equals(m.get("canvas_keep_data_colors")))).isNotEmpty();
        assertThat(WireValues.containsText(described, "canvas_keep_data_colors_by_class"))
                .as("the client gets the outcome per GC, never the application's class names")
                .isFalse();
        assertThat(WireValues.containsText(described, "a.Grid")).isFalse();
    }

    private ConfigFlags loaded() {
        ConfigFlags previous = Config.setConfigFlags(null);
        if (savedFlags == null)
            savedFlags = previous;
        return Config.getConfigFlags();
    }
}
