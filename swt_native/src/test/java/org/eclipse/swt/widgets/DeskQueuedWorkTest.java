package org.eclipse.swt.widgets;

import dev.equo.swt.ConfigFlags;
import dev.equo.swt.DesktopAppearanceStub;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.comm.CommService;
import dev.equo.swt.harness.NoopBridge;
import dev.equo.swt.harness.RecordingComm;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * An application empties its {@code asyncExec} queue with {@code while (display.readAndDispatch());}
 * while its windows keep having a frame to draw, so every pump of them takes about a frame.
 */
class DeskQueuedWorkTest {

    private static final long PUMP_NANOS = 20_000_000L;

    private Display display;
    private String savedMode;
    private DesktopAppearanceStub desktop;
    private BusyWindowBridge bridge;

    @AfterEach
    void tearDown() {
        if (bridge != null) bridge.open = false;
        if (display != null && !display.isDisposed()) display.dispose();
        FlutterBridge.set(null);
        if (desktop != null) desktop.close();
        if (savedMode == null) System.clearProperty(ConfigFlags.MODE_PROPERTY);
        else System.setProperty(ConfigFlags.MODE_PROPERTY, savedMode);
    }

    private void busyDisplay() {
        savedMode = System.getProperty(ConfigFlags.MODE_PROPERTY);
        desktop = new DesktopAppearanceStub("light");
        ConfigFlags.setMode(ConfigFlags.MODE_DESKTOP);
        FlutterBridge.set(new NoopBridge());
        display = new Display();
        FlutterBridge.set(null);
        DartDisplay dd = (DartDisplay) display.getImpl();
        bridge = new BusyWindowBridge(dd);
        dd.setBridge(bridge);
        bridge.start(dd);
        while (display.readAndDispatch()) {}
        bridge.pumps = 0;
    }

    @Test
    void aQueueOfShortRunnablesDoesNotPayAPumpForEach() {
        busyDisplay();
        int[] ran = {0};
        for (int i = 0; i < 300; i++) display.asyncExec(() -> ran[0]++);

        while (display.readAndDispatch()) {}

        assertThat(ran[0]).as("runnables run").isEqualTo(300);
        assertThat(bridge.pumps).as("pumps while they ran").isLessThan(60);
    }

    @Test
    void theWindowsArePumpedBetweenRunnablesThatTakeLongerThanAPump() {
        busyDisplay();
        for (int i = 0; i < 5; i++) display.asyncExec(() -> spin(2 * PUMP_NANOS));

        while (display.readAndDispatch()) {}

        assertThat(bridge.pumps).as("pumps while they ran").isGreaterThanOrEqualTo(5);
    }

    @Test
    void theWindowsArePumpedEachTurnWithNothingQueued() {
        busyDisplay();

        for (int i = 0; i < 4; i++) display.readAndDispatch();

        assertThat(bridge.pumps).as("pumps in four idle turns").isEqualTo(4);
    }

    private static void spin(long nanos) {
        long start = System.nanoTime();
        while (System.nanoTime() - start < nanos) Thread.onSpinWait();
    }

    /** A bridge whose window always has a frame to draw. */
    private static final class BusyWindowBridge extends DeskDisplayBridge {
        final RecordingComm comm = new RecordingComm();
        boolean open = true;
        int pumps;

        BusyWindowBridge(DartDisplay display) {
            super(display);
        }

        @Override
        protected CommService comm() {
            return comm;
        }

        @Override
        protected void start(DartDisplay display) {
        }

        @Override
        protected boolean hasNativeWindow() {
            return open;
        }

        @Override
        protected int pumpWindow() {
            pumps++;
            spin(PUMP_NANOS);
            return 0;
        }
    }
}
