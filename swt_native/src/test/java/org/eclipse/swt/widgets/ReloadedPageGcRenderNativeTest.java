package org.eclipse.swt.widgets;

import dev.equo.swt.FlutterBridge;
import dev.equo.swt.WireTable;
import dev.equo.swt.harness.RecordingComm;
import org.eclipse.swt.graphics.Color;
import org.eclipse.swt.graphics.DartImage;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.Image;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.nio.ByteBuffer;
import java.util.Arrays;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

/** A page opened again on a running application is handed the small GC renders the page before it drew. */
class ReloadedPageGcRenderNativeTest {

    private static final byte[] ANSWER = {0, (byte) 0x89, 'P', 'N', 'G', 1, 2, 3};

    private boolean bootstrapped;
    private Display display;

    @BeforeEach
    void setUp() {
        bootstrapped = FlutterBridge.displayBootstrapped;
    }

    @AfterEach
    void tearDown() {
        if (display != null && !display.isDisposed()) display.dispose();
        FlutterBridge.setDisplayGcCommResolver(null);
        FlutterBridge.displayBootstrapped = bootstrapped;
        FlutterBridge.set(null);
    }

    @Test
    void aReloadedPageIsHandedTheRenderUnderTheRefItIsSent() {
        RecordingDisplayBridge bridge = RecordingDisplayBridge.install(RecordingDisplayBridge::new);
        display = Display.getCurrent();
        FlutterBridge.displayBootstrapped = true;
        FlutterBridge.setDisplayGcCommResolver(d -> bridge.comm);
        clientReady(bridge);

        Image swatch = new Image(display, 16, 16);
        GC gc = new GC(swatch);
        gc.setBackground(new Color(display, 255, 0, 0));
        gc.fillRectangle(0, 0, 16, 16);
        gc.dispose();
        Long ref = ((DartImage) swatch.getImpl())._remoteRef();
        assertThat(ref).as("the GC's drawing never became a render").isNotNull();

        awaitSent(bridge.comm, "Image/requestPixels");
        bridge.comm.fireContaining("Image/" + ref + "/", ANSWER);

        bridge.comm.sent.clear();
        clientReady(bridge);

        List<RecordingComm.Frame> restored = bridge.comm.sent.stream()
                .filter(f -> f.event.equals("Image/restoreRender")).toList();
        assertThat(restored).as("the reloaded page was not handed the render").hasSize(1);
        byte[] payload = restored.get(0).bytes;
        assertThat(ByteBuffer.wrap(payload).getLong()).isEqualTo(ref);
        assertThat(Arrays.copyOfRange(payload, 8, payload.length)).isEqualTo(ANSWER);
        swatch.dispose();
    }

    /** A page connects (or reloads): it holds nothing. */
    private void clientReady(RecordingDisplayBridge bridge) {
        ClientReadyPayload p = new ClientReadyPayload();
        p.wireFingerprint = WireTable.FINGERPRINT;
        p.width = 1280;
        p.height = 800;
        p.isFirst = true;
        bridge.comm.fireContaining("Display/" + display.hashCode() + "/ClientReady", p);
        RecordingDisplayBridge.drainEventLoop(display);
    }

    /** Runs the event loop until {@code event} is sent, for the timer that reads a render back. */
    private void awaitSent(RecordingComm comm, String event) {
        boolean[] late = {false};
        Runnable deadline = () -> late[0] = true;
        display.timerExec(5000, deadline);
        while (comm.sent.stream().noneMatch(f -> f.event.equals(event)) && !late[0]) {
            if (!display.readAndDispatch()) display.sleep();
        }
        display.timerExec(-1, deadline);
        assertThat(comm.sent).as("the render was never read back").anyMatch(f -> f.event.equals(event));
    }
}
