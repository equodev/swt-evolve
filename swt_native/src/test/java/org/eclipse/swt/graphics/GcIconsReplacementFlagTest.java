package org.eclipse.swt.graphics;

import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

/** The bundled icon set reaches GC-drawn and decorated images unless an application turns it off. */
class GcIconsReplacementFlagTest {

    private static final String PROPERTY = "swt.evolve.gc_icons_replacement";

    private ConfigFlags savedFlags;
    private String savedProperty;

    @BeforeEach
    void setUp() {
        savedFlags = Config.setConfigFlags(null);
        savedProperty = System.getProperty(PROPERTY);
        System.clearProperty(PROPERTY);
    }

    @AfterEach
    void tearDown() {
        if (savedProperty == null) System.clearProperty(PROPERTY);
        else System.setProperty(PROPERTY, savedProperty);
        Config.setConfigFlags(savedFlags);
    }

    @Test
    void itIsOnWithoutTheProperty() {
        assertThat(Config.getConfigFlags().gc_icons_replacement).isTrue();
    }

    @Test
    void anAppTurnsItOffBySettingThePropertyToFalse() {
        System.setProperty(PROPERTY, "false");

        assertThat(Config.getConfigFlags().gc_icons_replacement).isFalse();
    }
}
