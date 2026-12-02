package javafx.embed.swt;

import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Where JavaFX runs on the host's own Glass backend instead of the Monocle one Evolve expects,
 * press/release stay on the JavaFX thread: Glass Mac aborts the process when a handler run on the
 * SWT thread opens a pop-up window.
 */
public class FXCanvasSwtThreadDispatchGateTest {

    @Test
    void monocleExpectedButMissingKeepsHandlersOnTheJavaFxThread() {
        assertThat(FXCanvas.swtThreadDispatchAllowed(true, false)).isFalse();
    }

    @Test
    void monocleExpectedAndPresentDispatchesOnTheSwtThread() {
        assertThat(FXCanvas.swtThreadDispatchAllowed(true, true)).isTrue();
    }

    @Test
    void aHostGlassBackendByDesignDispatchesOnTheSwtThread() {
        assertThat(FXCanvas.swtThreadDispatchAllowed(false, false)).isTrue();
    }
}
