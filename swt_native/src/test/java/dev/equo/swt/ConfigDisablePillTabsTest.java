package dev.equo.swt;

import dev.equo.swt.harness.WireFrames;
import dev.equo.swt.harness.WireValues;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/** {@code -Dswt.evolve.disable_pill_tabs}: pill tabs stay on unless it is set to true. */
class ConfigDisablePillTabsTest {

    private static final String PROPERTY = "swt.evolve.disable_pill_tabs";

    private ConfigFlags savedFlags;

    @AfterEach
    void clearProperty() {
        System.clearProperty(PROPERTY);
        if (savedFlags != null)
            Config.setConfigFlags(savedFlags);
    }

    @Test
    void offUnlessSetToTrue() {
        assertThat(loaded().disable_pill_tabs).isFalse();

        System.setProperty(PROPERTY, "true");
        assertThat(loaded().disable_pill_tabs).isTrue();
    }

    @Test
    void theFlagTravelsToTheClient() throws Exception {
        ConfigFlags flags = new ConfigFlags();
        flags.disable_pill_tabs = true;

        Map<String, Object> described = WireFrames.describe(flags);

        assertThat(WireValues.find(described, m -> Boolean.TRUE.equals(m.get("disable_pill_tabs")))).isNotEmpty();
    }

    private ConfigFlags loaded() {
        ConfigFlags previous = Config.setConfigFlags(null);
        if (savedFlags == null)
            savedFlags = previous;
        return Config.getConfigFlags();
    }
}
