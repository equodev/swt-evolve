package org.eclipse.swt.widgets;

import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Color;
import org.eclipse.swt.graphics.RGB;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

import static org.assertj.core.api.Assertions.assertThat;

/** The info (tooltip) colours and the system colours applications paint as fills follow the theme variant. */
class DisplayThemedFillSystemColorsTest {

    // The default theme's tooltip card: a tone apart from its surface (#FFFFFF, #1E1F22), and its text.
    private static final RGB LIGHT_INFO_BACKGROUND = new RGB(0xF6, 0xF6, 0xF6);
    private static final RGB LIGHT_INFO_FOREGROUND = new RGB(0x1F, 0x23, 0x28);
    private static final RGB DARK_INFO_BACKGROUND = new RGB(0x2C, 0x2D, 0x30);
    private static final RGB DARK_INFO_FOREGROUND = new RGB(0xE6, 0xE8, 0xEB);

    private ConfigFlags savedFlags;
    private String savedForceTheme;
    private String savedThemeName;
    private Display display;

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
        savedFlags = Config.getConfigFlags();
        savedForceTheme = System.getProperty("swt.evolve.force_theme");
        savedThemeName = System.getProperty("swt.evolve.theme_name");
        FlutterBridge.set(new RecordingBridge());
        display = new Display();
    }

    @AfterEach
    void tearDown() {
        if (!display.isDisposed()) display.dispose();
        FlutterBridge.set(null);
        if (savedForceTheme == null) System.clearProperty("swt.evolve.force_theme");
        else System.setProperty("swt.evolve.force_theme", savedForceTheme);
        if (savedThemeName == null) System.clearProperty("swt.evolve.theme_name");
        else System.setProperty("swt.evolve.theme_name", savedThemeName);
        Config.setConfigFlags(savedFlags);
    }

    @Test
    void the_info_pair_is_the_tooltip_card_in_both_variants() {
        // Evolve's own theme: a build's branding may make another one its default.
        System.setProperty("swt.evolve.theme_name", "standard");
        useVariant("light");
        assertThat(rgb(SWT.COLOR_INFO_BACKGROUND)).isEqualTo(LIGHT_INFO_BACKGROUND);
        assertThat(rgb(SWT.COLOR_INFO_FOREGROUND)).isEqualTo(LIGHT_INFO_FOREGROUND);
        useVariant("dark");
        ThemedSystemColors.followVariant(display);
        assertThat(rgb(SWT.COLOR_INFO_BACKGROUND)).isEqualTo(DARK_INFO_BACKGROUND);
        assertThat(rgb(SWT.COLOR_INFO_FOREGROUND)).isEqualTo(DARK_INFO_FOREGROUND);
    }

    @Test
    void the_light_variant_keeps_the_light_values() {
        useVariant("light");
        assertThat(rgb(SWT.COLOR_TITLE_INACTIVE_BACKGROUND)).isEqualTo(new RGB(192, 192, 192));
        assertThat(rgb(SWT.COLOR_TITLE_INACTIVE_BACKGROUND_GRADIENT)).isEqualTo(new RGB(213, 213, 213));
        assertThat(rgb(ThemedSystemColors.COLOR_TEXT_DISABLED_BACKGROUND)).isEqualTo(new RGB(240, 240, 240));
    }

    @Test
    void a_variant_switch_moves_the_instance_the_application_kept() {
        useVariant("light");
        Color info = display.getSystemColor(SWT.COLOR_INFO_BACKGROUND);
        useVariant("dark");
        ThemedSystemColors.followVariant(display);
        assertThat(luma(info.getRGB())).isLessThan(128);
    }

    @ParameterizedTest
    @ValueSource(ints = {SWT.COLOR_INFO_BACKGROUND, SWT.COLOR_TITLE_INACTIVE_BACKGROUND,
            SWT.COLOR_TITLE_INACTIVE_BACKGROUND_GRADIENT, ThemedSystemColors.COLOR_TEXT_DISABLED_BACKGROUND})
    void fill_colours_are_dark_in_the_dark_variant(int id) {
        useVariant("dark");
        assertThat(luma(rgb(id))).as("luma of system colour %d", id).isLessThan(128);
    }

    @Test
    void info_foreground_reads_on_info_background_in_the_dark_variant() {
        useVariant("dark");
        assertThat(luma(rgb(SWT.COLOR_INFO_FOREGROUND)) - luma(rgb(SWT.COLOR_INFO_BACKGROUND)))
                .isGreaterThan(96);
    }

    private static void useVariant(String variant) {
        System.setProperty("swt.evolve.force_theme", variant);
        Config.setConfigFlags(null);
    }

    private RGB rgb(int id) {
        return display.getSystemColor(id).getRGB();
    }

    private static int luma(RGB c) {
        return (299 * c.red + 587 * c.green + 114 * c.blue) / 1000;
    }
}
