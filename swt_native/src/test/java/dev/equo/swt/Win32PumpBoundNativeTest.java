package dev.equo.swt;

import static org.assertj.core.api.Assertions.assertThat;

import org.eclipse.swt.internal.Callback;
import org.eclipse.swt.internal.win32.OS;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledOnOs;

/**
 * An application empties the event queue with {@code while (display.readAndDispatch());}. A window
 * message can queue the next one, as a frame does while an animation runs, and then the thread's
 * queue never reads empty: a pump still has to return, and leave what is queued to the next one.
 */
@Tag("native-unit")
@EnabledOnOs(org.junit.jupiter.api.condition.OS.WINDOWS)
public class Win32PumpBoundNativeTest {

    private static final int AGAIN = OS.WM_APP + 1;
    private static final int SLOW = OS.WM_APP + 2;
    private static final int LAST = OS.WM_APP + 3;
    private static final long ARRIVING_MS = 3_000;
    private static final long PUMP_LIMIT_MS = 1_000;
    /** Far longer than a pump keeps taking messages. */
    private static final long SLOW_MS = 200;
    private static final int IDLE_WAIT_MS = 2_000;

    private long windowProc;
    private long stopAt;
    private int dispatched;
    private boolean lastDispatched;

    @Test
    void aPumpReturnsWhileEachMessageQueuesTheNext() {
        withWindow(hwnd -> {
            stopAt = System.nanoTime() + ARRIVING_MS * 1_000_000;
            OS.PostMessage(hwnd, AGAIN, 0, 0);

            long tookMs = millisOf(() -> FlutterNative.pump(0));
            int first = dispatched;
            FlutterNative.pump(0);

            assertThat(tookMs).as("ms one pump took").isLessThan(PUMP_LIMIT_MS);
            assertThat(first).as("messages the first pump dispatched").isPositive();
            assertThat(dispatched).as("messages dispatched after the next pump").isGreaterThan(first);
        });
    }

    /** Both messages are queued before the pump looks, so what it leaves is not new to the wait. */
    @Test
    void theIdleWaitReturnsAtOnceForWhatAPumpLeft() {
        withWindow(hwnd -> {
            OS.PostMessage(hwnd, SLOW, 0, 0);
            OS.PostMessage(hwnd, LAST, 0, 0);

            FlutterNative.pump(0);
            assertThat(lastDispatched).as("the pump took the message after the slow one").isFalse();
            long waitedMs = millisOf(() -> FlutterNative.waitEvents(0, IDLE_WAIT_MS));
            FlutterNative.pump(0);

            assertThat(waitedMs).as("ms the idle wait took").isLessThan(IDLE_WAIT_MS / 2);
            assertThat(lastDispatched).as("the next pump took it").isTrue();
        });
    }

    private static long millisOf(Runnable call) {
        long start = System.nanoTime();
        call.run();
        return (System.nanoTime() - start) / 1_000_000;
    }

    private interface WindowCheck {
        void run(long hwnd);
    }

    private void withWindow(WindowCheck check) {
        NativeRunner.loadOrAbort();
        long hwnd = OS.CreateWindowEx(0, "STATIC\0".toCharArray(), null, OS.WS_POPUP, 0, 0, 0, 0, 0, 0, 0, null);
        assertThat(hwnd).as("window created").isNotZero();
        Callback callback = new Callback(this, "windowProc", 4);
        try {
            windowProc = OS.SetWindowLongPtr(hwnd, OS.GWLP_WNDPROC, callback.getAddress());
            check.run(hwnd);
        } finally {
            OS.SetWindowLongPtr(hwnd, OS.GWLP_WNDPROC, windowProc);
            OS.DestroyWindow(hwnd);
            callback.dispose();
        }
    }

    long windowProc(long hwnd, long msg, long wParam, long lParam) throws InterruptedException {
        if (msg == AGAIN) {
            dispatched++;
            if (System.nanoTime() < stopAt) OS.PostMessage(hwnd, AGAIN, 0, 0);
            return 0;
        }
        if (msg == SLOW) {
            Thread.sleep(SLOW_MS);
            return 0;
        }
        if (msg == LAST) {
            lastDispatched = true;
            return 0;
        }
        return OS.CallWindowProc(windowProc, hwnd, (int) msg, wParam, lParam);
    }
}
