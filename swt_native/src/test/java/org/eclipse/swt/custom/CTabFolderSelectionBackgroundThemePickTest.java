package org.eclipse.swt.custom;

import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.TestThemeSystemColors;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Color;
import org.eclipse.swt.graphics.RGB;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;
import org.eclipse.swt.widgets.ThemedSystemColors;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * A theme pick as e4 runs it: the CSS engine resets the folder (selection background back to the
 * default) before the system colours move to the new variant.
 */
class CTabFolderSelectionBackgroundThemePickTest {

    private static final RGB WHITE = new RGB(255, 255, 255);
    private static final RGB BLACK = new RGB(0, 0, 0);

    private ConfigFlags savedFlags;
    private String savedForceTheme;
    private String savedThemeName;
    private RecordingBridge bridge;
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
        System.clearProperty("swt.evolve.theme_name");
        variant("dark");
        bridge = new RecordingBridge();
        FlutterBridge.set(bridge);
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
    void the_default_selection_background_follows_a_light_then_dark_pick() {
        Shell shell = new Shell(display);
        CTabFolder folder = new CTabFolder(shell, SWT.NONE);
        new CTabItem(folder, SWT.NONE).setText("a");
        folder.setSelection(0);
        RGB dark = rgb(folder);

        // light pick: reset, the light CSS's white, then the system colours move
        folder.setSelectionBackground((Color) null);
        folder.setSelectionBackground(new Color(display, WHITE));
        pick("light");
        assertThat(rgb(folder)).isEqualTo(WHITE);

        // dark pick: reset, no selection background in the dark CSS, then the system colours move
        VCTabFolder value = ((DartCTabFolder) folder.getImpl()).getValue();
        value.clearDirty();
        folder.setSelectionBackground((Color) null);
        pick("dark");

        assertThat(rgb(folder)).isEqualTo(dark);
        assertThat(value.changedNames()).as("sent again").contains("selectionBackground");
    }

    @Test
    void the_default_selection_foreground_follows_a_light_then_dark_pick() {
        Shell shell = new Shell(display);
        CTabFolder folder = new CTabFolder(shell, SWT.NONE);
        new CTabItem(folder, SWT.NONE).setText("a");
        folder.setSelection(0);
        VCTabFolder value = ((DartCTabFolder) folder.getImpl()).getValue();
        RGB dark = value.getSelectionForeground().getRGB();

        folder.setSelectionForeground((Color) null);
        folder.setSelectionForeground(new Color(display, BLACK));
        pick("light");

        value.clearDirty();
        folder.setSelectionForeground((Color) null);
        pick("dark");

        assertThat(value.getSelectionForeground().getRGB()).isEqualTo(dark);
        assertThat(value.changedNames()).as("sent again").contains("selectionForeground");
    }

    @Test
    void the_default_selection_background_follows_a_dark_to_dark_pick() {
        Shell shell = new Shell(display);
        CTabFolder folder = new CTabFolder(shell, SWT.NONE);
        new CTabItem(folder, SWT.NONE).setText("a");
        folder.setSelection(0);
        VCTabFolder value = ((DartCTabFolder) folder.getImpl()).getValue();

        // a dark theme whose palette sets its own list background
        value.clearDirty();
        folder.setSelectionBackground((Color) null);
        System.setProperty("swt.evolve.theme_name", TestThemeSystemColors.DARK_GROUND_THEME_NAME);
        pick("dark");

        assertThat(rgb(folder)).isEqualTo(TestThemeSystemColors.DARK_LIST_BACKGROUND);
        assertThat(value.changedNames()).as("sent again").contains("selectionBackground");
    }

    @Test
    void a_pick_that_moves_no_system_colour_does_not_send_the_selection_colours_again() {
        Shell shell = new Shell(display);
        CTabFolder folder = new CTabFolder(shell, SWT.NONE);
        new CTabItem(folder, SWT.NONE).setText("a");
        folder.setSelection(0);
        VCTabFolder value = ((DartCTabFolder) folder.getImpl()).getValue();

        value.clearDirty();
        folder.setSelectionBackground((Color) null);
        folder.setSelectionForeground((Color) null);
        pick("dark");

        assertThat(value.changedNames()).doesNotContain("selectionBackground", "selectionForeground");
    }

    private void pick(String mode) {
        variant(mode);
        ThemedSystemColors.followVariant(display);
    }

    private static void variant(String mode) {
        System.setProperty("swt.evolve.force_theme", mode);
        Config.setConfigFlags(null);
    }

    private static RGB rgb(CTabFolder folder) {
        return ((DartCTabFolder) folder.getImpl()).getValue().getSelectionBackground().getRGB();
    }
}
