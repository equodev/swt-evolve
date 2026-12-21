package javafx.embed.swt;

import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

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

    /** Some JavaFX builds keep GDK's window scale at SWT's device zoom only for an application of this type. */
    @Test
    void glassIsToldItRunsInsideAnFxCanvas() {
        String type = System.getProperty("com.sun.javafx.application.type");
        String eventThread = System.getProperty("javafx.embed.isEventThread");
        try {
            System.clearProperty("com.sun.javafx.application.type");
            System.clearProperty("javafx.embed.isEventThread");

            FXCanvas.shareGtkWithGlass();

            assertThat(System.getProperty("com.sun.javafx.application.type")).isEqualTo("FXCanvas");
            assertThat(System.getProperty("javafx.embed.isEventThread")).isEqualTo("true");
        } finally {
            restore("com.sun.javafx.application.type", type);
            restore("javafx.embed.isEventThread", eventThread);
        }
    }

    /** OpenJFX's Gtk Glass sets GDK's window scale to 1 whatever the application's type. */
    @Test
    void theWindowScaleGlassResetsIsPutBack() {
        AtomicInteger zoom = new AtomicInteger(200);

        FXCanvas.keepWindowScale(() -> zoom.set(100), zoom::get, zoom::set);

        assertThat(zoom).hasValue(200);
    }

    @Test
    void theWindowScaleIsPutBackWhenGlassFailsToStart() {
        AtomicInteger zoom = new AtomicInteger(200);

        assertThatThrownBy(() -> FXCanvas.keepWindowScale(() -> {
            zoom.set(100);
            throw new UnsupportedOperationException();
        }, zoom::get, zoom::set)).isInstanceOf(UnsupportedOperationException.class);

        assertThat(zoom).hasValue(200);
    }

    /** Setting it, even to the value it has, stops GDK following the desktop's own scale. */
    @Test
    void aWindowScaleThatDidNotChangeOrIsUnknownIsNotSet() {
        List<Integer> set = new ArrayList<>();

        FXCanvas.keepWindowScale(() -> {}, () -> 200, set::add);
        FXCanvas.keepWindowScale(() -> {}, () -> 0, set::add);

        assertThat(set).isEmpty();
    }

    private static void restore(String key, String value) {
        if (value == null) System.clearProperty(key);
        else System.setProperty(key, value);
    }
}
