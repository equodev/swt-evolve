package org.eclipse.swt.widgets;

import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import org.eclipse.swt.graphics.DeviceData;
import org.eclipse.swt.internal.DPIUtil;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.util.Arrays;

import static org.assertj.core.api.Assertions.assertThat;
import static org.eclipse.swt.widgets.DeskMonitorsTest.SIDE_BY_SIDE;
import static org.eclipse.swt.widgets.DeskMonitorsTest.displayWith;
import static org.eclipse.swt.widgets.DeskMonitorsTest.monitorsAnswering;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.Mockito.doCallRealMethod;
import static org.mockito.Mockito.mock;

/**
 * Each monitor of a desktop Display has its own zoom, and the primary one's is in force from the
 * Display's creation: what starts before the client reports, as JavaFX does, scales by it.
 */
class DeskMonitorZoomTest {

    private static final int[] ONE_AT_200 = {0, 0, 1536, 960, 0, 0, 1536, 928, 200};

    /** A DeskDisplayBridge switches the JVM to desktop mode as it is made. */
    private final String modeBefore = ConfigFlags.mode();
    private final int zoomBefore = DPIUtil.getDeviceZoom();

    @BeforeEach
    void forgetTheClientsReport() {
        Config.resetClientDeviceZoom();
    }

    @AfterEach
    void restoreModeAndZoom() {
        if (modeBefore == null) System.clearProperty(ConfigFlags.MODE_PROPERTY);
        else ConfigFlags.setMode(modeBefore);
        DPIUtil.setDeviceZoom(zoomBefore);
        Config.setClientDeviceZoom(100);
    }

    @Test
    void each_monitor_has_its_own_zoom() {
        DartDisplay display = displayWith(monitorsAnswering(SIDE_BY_SIDE));

        assertThat(Arrays.stream(display.getMonitors()).map(Monitor::getZoom)).containsExactly(100, 200);
        assertThat(display.getPrimaryMonitor().getZoom()).isEqualTo(100);
    }

    @Test
    void without_the_window_systems_answer_the_monitor_has_the_zoom_the_client_reported() {
        DartDisplay display = displayWith(monitorsAnswering(null));
        doCallRealMethod().when(display).getDeviceZoom();
        display.deviceZoom = 200;

        assertThat(Arrays.stream(display.getMonitors()).map(Monitor::getZoom)).containsExactly(200);
        assertThat(display.getPrimaryMonitor().getZoom()).isEqualTo(200);
    }

    @Test
    void the_window_systems_zoom_is_in_force_before_the_client_reports() {
        DartDisplay display = displayWith(monitorsAnswering(ONE_AT_200));
        doCallRealMethod().when(display).getDeviceZoom();
        doCallRealMethod().when(display).applyClientDeviceZoom(anyInt());

        DisplayBridge.startEarly(display);

        assertThat(display.getDeviceZoom()).isEqualTo(200);
        assertThat(System.getProperty("org.eclipse.swt.internal.deviceZoom")).isEqualTo("200");
        assertThat(Config.uiScale()).isEqualTo(1.0);
    }

    /** The superclass constructor calls init(), so the zoom is set before this class's fields are initialized. */
    @Test
    void the_zoom_a_display_is_given_in_init_outlives_its_constructor() {
        DartDisplay display = new DartDisplay(null, mock(Display.class)) {
            @Override
            public void create(DeviceData data) {
            }

            @Override
            public void init() {
                displayBridge = monitorsAnswering(ONE_AT_200);
                DisplayBridge.startEarly(this);
            }
        };

        assertThat(display.getDeviceZoom()).isEqualTo(200);
    }
}
