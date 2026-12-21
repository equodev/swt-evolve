package org.eclipse.swt.widgets;

import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import org.eclipse.swt.graphics.Color;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * The background an application sets on its shell is its own ground: where the application's colours
 * are painted, the session's variant follows it.
 */
@Tag("native-unit")
class AppGroundFollowsShellNativeTest {

    private ConfigFlags savedFlags;
    private Display display;
    private DartDisplay impl;

    @BeforeEach
    void setUp() {
        savedFlags = Config.getConfigFlags();
        ConfigFlags flags = new ConfigFlags();
        flags.force_theme = "dark";
        flags.use_swt_colors = true;
        Config.setConfigFlags(flags);
        RecordingDisplayBridge.install(RecordingDisplayBridge::new);
        display = Display.getCurrent();
        impl = (DartDisplay) display.getImpl();
    }

    @AfterEach
    void tearDown() {
        if (display != null && !display.isDisposed()) display.dispose();
        FlutterBridge.set(null);
        Config.setConfigFlags(savedFlags);
    }

    @Test
    void aLightGroundOnTheShellTurnsTheSessionLight() {
        Shell shell = new Shell(display);
        assertThat(impl.darkTheme()).as("the application's variant").isTrue();

        shell.setBackground(new Color(display, 0xF5, 0xF6, 0xF8));

        assertThat(impl.darkTheme()).isFalse();
        assertThat(Config.clientProperties(impl.systemAppearance).force_theme).isEqualTo("light");
        assertThat(Config.getConfigFlags().force_theme).as("the flags every session shares").isEqualTo("dark");
    }
}
