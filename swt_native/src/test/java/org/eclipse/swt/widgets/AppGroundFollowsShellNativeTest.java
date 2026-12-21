package org.eclipse.swt.widgets;

import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingComm;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Color;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;
import static org.eclipse.swt.widgets.RecordingDisplayBridge.drainEventLoop;

/**
 * The background an application sets on its shell is its own ground: where the application's colours
 * are painted, the session's variant follows it, the controls the application left uncoloured are sent
 * again for that variant's defaults, and the client is sent the flags it paints with.
 */
@Tag("native-unit")
class AppGroundFollowsShellNativeTest {

    private ConfigFlags savedFlags;
    private ThemeRecordingBridge bridge;
    private Display display;
    private DartDisplay impl;

    @BeforeEach
    void setUp() {
        savedFlags = Config.getConfigFlags();
        ConfigFlags flags = new ConfigFlags();
        flags.force_theme = "dark";
        flags.use_swt_colors = true;
        Config.setConfigFlags(flags);
        bridge = RecordingDisplayBridge.install(ThemeRecordingBridge::new);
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

        shell.setBackground(light());

        assertThat(impl.darkTheme()).isFalse();
        assertThat(Config.clientProperties(impl.systemAppearance).force_theme).isEqualTo("light");
        assertThat(Config.getConfigFlags().force_theme).as("the flags every session shares").isEqualTo("dark");
    }

    @Test
    void aThemedSystemColourGroundIsNotTheApplicationsAndItsOwnColourStillIs() {
        Shell shell = new Shell(display);
        // JFace's TitleAreaDialog fills the composite directly in the dialog shell with a system colour.
        Composite banner = new Composite(shell, SWT.NONE);

        banner.setBackground(display.getSystemColor(SWT.COLOR_LIST_BACKGROUND));
        shell.setBackground(display.getSystemColor(SWT.COLOR_WIDGET_BACKGROUND));

        assertThat(impl.darkTheme()).as("a system colour is the theme's value, not the application's").isTrue();

        shell.setBackground(light());

        assertThat(impl.darkTheme()).as("the application's own ground is still the first").isFalse();
    }

    @Test
    void theUncolouredChildrenAreSentAgainAndTheClientIsSentTheVariant() {
        clientReady();
        Shell shell = new Shell(display);
        Composite top = new Composite(shell, SWT.NONE);
        // Beside the ground, not on it: the ground's own inheritors are sent again by setBackground itself.
        Label beside = new Label(shell, SWT.NONE);
        shell.open();
        drainEventLoop(display);
        bridge.comm.sent.clear();
        bridge.themesSent.clear();

        top.setBackground(light());

        assertThat(bridge.themesSent).as("told once the application's own call is done").isEmpty();
        drainEventLoop(display);
        assertThat(bridge.themesSent).isNotEmpty().containsOnly("light");
        assertThat(bridge.comm.sent).as("an uncoloured control is sent again, for the variant's defaults")
                .anyMatch(f -> f.event.startsWith("Label/" + beside.hashCode()));
    }

    @Test
    void theDisplaysOwnRecordCarriesTheGroundsVariant() {
        clientReady();
        Shell shell = new Shell(display);
        shell.setBackground(light());
        shell.open();
        drainEventLoop(display);

        assertThat(DialogPresentation.flagsFor(display).force_theme).as("the flags the Display's record is built from").isEqualTo("light");
        Map<String, Object> config = configSent();
        assertThat(config.get("force_theme")).as("the client applies the Display's record after the properties, and on every flush").isEqualTo("light");
        assertThat(Config.getConfigFlags().force_theme).as("the flags every session shares").isEqualTo("dark");
    }

    /** The {@code config} of the last Display record sent. */
    @SuppressWarnings("unchecked")
    private Map<String, Object> configSent() {
        Map<String, Object> state = Map.of();
        for (RecordingComm.Frame frame : bridge.comm.sent) {
            if (frame.event.equals("Display/" + display.hashCode()) && frame.state().containsKey("config")) state = frame.state();
        }
        assertThat(state).as("no Display record carrying flags was sent").isNotEmpty();
        return (Map<String, Object>) state.get("config");
    }

    private Color light() {
        return new Color(display, 0xF5, 0xF6, 0xF8);
    }

    /** A client on a dark system connects: widgets are flushed to it from here on. */
    private void clientReady() {
        ClientReadyPayload p = new ClientReadyPayload();
        p.wireFingerprint = dev.equo.swt.WireTable.FINGERPRINT;
        p.width = 1280;
        p.height = 800;
        p.isFirst = true;
        p.appearance = "dark";
        bridge.comm.fireContaining("Display/" + display.hashCode() + "/ClientReady", p);
        drainEventLoop(display);
    }

    /** Records the variant of each set of flags the bridge sends its client. */
    static final class ThemeRecordingBridge extends RecordingDisplayBridge {
        final List<String> themesSent = new ArrayList<>();

        ThemeRecordingBridge(DartDisplay display) {
            super(display);
        }

        @Override
        protected ConfigFlags swtEvolveProperties() {
            ConfigFlags flags = super.swtEvolveProperties();
            themesSent.add(flags.force_theme);
            return flags;
        }
    }
}
