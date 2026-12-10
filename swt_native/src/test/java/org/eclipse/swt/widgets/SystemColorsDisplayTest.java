package org.eclipse.swt.widgets;

import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.graphics.RGB;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;

/**
 * An Evolve Display on a recording bridge whose theme name and light/dark variant a test sets with
 * {@link #configure}; the configuration it found is restored after each test.
 */
abstract class SystemColorsDisplayTest {

    private ConfigFlags savedFlags;
    private String savedThemeName;
    private String savedForceTheme;
    Display display;

    @BeforeAll
    static void useEquo() {
        Config.forceEquo();
    }

    @AfterAll
    static void reset() {
        Config.defaultToEclipse();
    }

    @BeforeEach
    void setUpDisplay() {
        savedFlags = Config.getConfigFlags();
        savedThemeName = System.getProperty("swt.evolve.theme_name");
        savedForceTheme = System.getProperty("swt.evolve.force_theme");
        FlutterBridge.set(new RecordingBridge());
        display = new Display();
    }

    @AfterEach
    void tearDownDisplay() {
        if (!display.isDisposed()) display.dispose();
        FlutterBridge.set(null);
        restore("swt.evolve.theme_name", savedThemeName);
        restore("swt.evolve.force_theme", savedForceTheme);
        Config.setConfigFlags(savedFlags);
    }

    /** Sets the named theme ({@code null} for none) and the variant ({@code "light"} or {@code "dark"}). */
    static void configure(String themeName, String mode) {
        restore("swt.evolve.theme_name", themeName);
        System.setProperty("swt.evolve.force_theme", mode);
        Config.setConfigFlags(null);
    }

    private static void restore(String property, String value) {
        if (value == null) System.clearProperty(property);
        else System.setProperty(property, value);
    }

    RGB rgb(int id) {
        return display.getSystemColor(id).getRGB();
    }
}
