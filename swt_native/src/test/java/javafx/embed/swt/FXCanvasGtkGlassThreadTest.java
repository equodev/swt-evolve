package javafx.embed.swt;

import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * On a Linux desktop the SWT thread runs the process's GTK main loop, so JavaFX's Gtk Glass must run
 * on that thread: on a thread of its own it runs a second loop on the same main context and the
 * application hangs.
 */
public class FXCanvasGtkGlassThreadTest {

    @Test
    void aLinuxDesktopRunsGlassOnTheSwtThread() {
        assertThat(FXCanvas.gtkGlassSharesSwtThread("Linux", true)).isTrue();
    }

    @Test
    void theWebSurfaceLeavesGlassOnItsOwnThread() {
        assertThat(FXCanvas.gtkGlassSharesSwtThread("Linux", false)).isFalse();
    }

    @Test
    void otherDesktopsLeaveGlassOnItsOwnThread() {
        assertThat(FXCanvas.gtkGlassSharesSwtThread("Windows 11", true)).isFalse();
        assertThat(FXCanvas.gtkGlassSharesSwtThread("Mac OS X", true)).isFalse();
    }
}
