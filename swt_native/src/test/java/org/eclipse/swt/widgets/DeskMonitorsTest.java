package org.eclipse.swt.widgets;

import dev.equo.swt.ConfigFlags;
import org.eclipse.swt.graphics.Rectangle;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

import java.util.Arrays;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.doCallRealMethod;
import static org.mockito.Mockito.mock;

/**
 * A desktop Display lists the monitors the window system has, where they are. A popup kept inside
 * "its" monitor, as JFace's content assist keeps its proposal list, otherwise lands on the wrong
 * one's edge when the window is on a monitor that does not start at (0, 0).
 */
class DeskMonitorsTest {

    /** A DeskDisplayBridge switches the JVM to desktop mode as it is made; the tests after these must not run in it. */
    private final String modeBefore = ConfigFlags.mode();

    @AfterEach
    void restoreMode() {
        if (modeBefore == null) System.clearProperty(ConfigFlags.MODE_PROPERTY);
        else ConfigFlags.setMode(modeBefore);
    }

    /**
     * Two 1920x1080 monitors side by side, each with a 40-pixel panel at the bottom, the left one
     * primary at 100 %, the right one at 200 %.
     */
    static final int[] SIDE_BY_SIDE = {
            0, 0, 1920, 1080, 0, 0, 1920, 1040, 100,
            1920, 0, 1920, 1080, 1920, 0, 1920, 1040, 200,
    };

    static DeskDisplayBridge monitorsAnswering(int[] logical) {
        return new DeskDisplayBridge(null) {
            @Override
            protected int[] nativeMonitors() {
                return logical;
            }
        };
    }

    /** The real monitor queries of a Display whose window is 1920x1080 and whose bridge is {@code bridge}. */
    static DartDisplay displayWith(DisplayBridge bridge) {
        DartDisplay display = mock(DartDisplay.class);
        display.bounds = new Rectangle(0, 0, 1920, 1080);
        display.displayBridge = bridge;
        doCallRealMethod().when(display).getMonitors();
        doCallRealMethod().when(display).getPrimaryMonitor();
        doCallRealMethod().when(display).getBounds();
        return display;
    }

    @Test
    void a_monitor_right_of_the_primary_is_listed_where_it_is() {
        DartDisplay display = displayWith(monitorsAnswering(SIDE_BY_SIDE));

        Monitor[] monitors = display.getMonitors();

        assertThat(Arrays.stream(monitors).map(Monitor::getBounds))
                .containsExactly(new Rectangle(0, 0, 1920, 1080), new Rectangle(1920, 0, 1920, 1080));
        assertThat(monitors[1].getClientArea()).isEqualTo(new Rectangle(1920, 0, 1920, 1040));
    }

    @Test
    void only_the_primary_monitor_equals_the_primary_monitor() {
        DartDisplay display = displayWith(monitorsAnswering(SIDE_BY_SIDE));

        Monitor[] monitors = display.getMonitors();

        assertThat(monitors[0]).isEqualTo(display.getPrimaryMonitor());
        assertThat(monitors[1]).isNotEqualTo(display.getPrimaryMonitor());
    }

    @Test
    void the_primary_monitor_is_the_one_the_window_system_names() {
        int[] primaryOnTheRight = {
                1920, 0, 1920, 1080, 1920, 0, 1920, 1040, 100,
                0, 0, 1920, 1080, 0, 0, 1920, 1040, 100,
        };
        DartDisplay display = displayWith(monitorsAnswering(primaryOnTheRight));

        assertThat(display.getPrimaryMonitor().getBounds()).isEqualTo(new Rectangle(1920, 0, 1920, 1080));
        assertThat(display.getPrimaryMonitor().getClientArea()).isEqualTo(new Rectangle(1920, 0, 1920, 1040));
    }

    @Test
    void without_the_window_systems_answer_the_display_bounds_stand_for_the_monitor() {
        DartDisplay display = displayWith(monitorsAnswering(null));
        Rectangle bounds = display.getBounds();

        assertThat(Arrays.stream(display.getMonitors()).map(Monitor::getBounds)).containsExactly(bounds);
        assertThat(display.getPrimaryMonitor().getClientArea()).isEqualTo(bounds);
    }
}
