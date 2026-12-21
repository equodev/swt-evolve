package org.eclipse.swt.widgets;

import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.SystemAppearance;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Color;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * The background an application sets on a composite directly in a shell is its own ground: where the
 * application's colours are painted, the session's variant follows it, so the uncoloured controls on
 * that ground take the defaults that read on it. A ground deeper in the tree is a panel's, not the
 * application's, and nothing follows without {@code use_swt_colors}.
 */
@Tag("native-unit")
@ExtendWith(Mocks.class)
class AppGroundFollowsTopControlTest {

    private ConfigFlags savedFlags;
    private ConfigFlags flags;
    private SystemAppearance session;
    private DartDisplay display;

    @BeforeEach
    void setUp() {
        FlutterBridge.set(new RecordingBridge());
        savedFlags = Config.getConfigFlags();
        flags = new ConfigFlags();
        flags.force_theme = "dark";
        flags.use_swt_colors = true;
        Config.setConfigFlags(flags);
        session = new SystemAppearance();
        display = (DartDisplay) Mocks.display().getImpl();
        display.systemAppearance = session;
    }

    @AfterEach
    void tearDown() {
        display.systemAppearance = null;
        Config.setConfigFlags(savedFlags);
        FlutterBridge.set(null);
    }

    @Test
    void aLightGroundOnATopCompositeTurnsTheSessionLight() {
        Composite top = new Composite(Mocks.shell(), SWT.NONE);

        top.setBackground(light());

        assertThat(Config.darkTheme(session)).isFalse();
        assertThat(Config.clientProperties(session).force_theme).isEqualTo("light");
        assertThat(Config.getConfigFlags().force_theme).as("the flags every session shares").isEqualTo("dark");
    }

    @Test
    void aGroundDeeperInTheTreeIsNotTheApplications() {
        Composite top = new Composite(Mocks.shell(), SWT.NONE);
        Composite panel = new Composite(top, SWT.NONE);

        panel.setBackground(light());

        assertThat(Config.darkTheme(session)).isTrue();
    }

    @Test
    void aGroundOnATopControlThatIsNoCompositeIsNotTheApplications() {
        Text field = new Text(Mocks.shell(), SWT.BORDER);

        field.setBackground(light());

        assertThat(Config.darkTheme(session)).isTrue();
    }

    @Test
    void withoutUseSwtColorsTheGroundIsLeftToTheTheme() {
        flags.use_swt_colors = false;
        Composite top = new Composite(Mocks.shell(), SWT.NONE);

        top.setBackground(light());

        assertThat(Config.darkTheme(session)).isTrue();
    }

    @Test
    void clearingTheBackgroundSetsNoGround() {
        Composite top = new Composite(Mocks.shell(), SWT.NONE);

        top.setBackground(null);

        assertThat(Config.darkTheme(session)).isTrue();
    }

    private static Color light() {
        return new Color(Mocks.display(), 0xF5, 0xF6, 0xF8);
    }
}
