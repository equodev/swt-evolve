package org.eclipse.swt.widgets;

import dev.equo.swt.Config;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.spi.FlutterBridgeSpi;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.ImageData;
import org.eclipse.swt.graphics.ImageDataProvider;
import org.eclipse.swt.graphics.PaletteData;
import org.eclipse.swt.graphics.Rectangle;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

/** A client's report of a new zoom, which runs the application's image providers, is applied whole. */
@Tag("native-unit")
class ClientZoomThrowingProviderNativeTest {

    private final List<Throwable> reported = new ArrayList<>();
    private RecordingDisplayBridge bridge;
    private Display display;
    private String autoScale;

    @BeforeEach
    void setUp() {
        autoScale = System.clearProperty("swt.autoScale");
        Config.setClientDeviceZoom(100);
        bridge = RecordingDisplayBridge.install(RecordingDisplayBridge::new);
        display = Display.getCurrent();
        FlutterBridgeSpi.registerFailureListener((where, failure) -> reported.add(failure));
    }

    @AfterEach
    void tearDown() {
        FlutterBridgeSpi.registerFailureListener((where, failure) -> { });
        if (display != null && !display.isDisposed()) display.dispose();
        FlutterBridge.set(null);
        Config.setClientDeviceZoom(100);
        if (autoScale != null) System.setProperty("swt.autoScale", autoScale);
    }

    @Test
    @DisplayName("a provider that throws for the new zoom does not keep the report's size from being applied")
    void theReportIsApplied() {
        clientReports(1000, 700, 100);
        IllegalStateException failure = new IllegalStateException("no picture at 200");
        Image image = new Image(display, (ImageDataProvider) zoom -> {
            if (zoom != 100) throw failure;
            return new ImageData(16, 16, 24, new PaletteData(0xFF0000, 0xFF00, 0xFF));
        });
        Label label = new Label(new Shell(display), SWT.NONE);
        label.setImage(image);

        clientReports(1280, 800, 200);

        assertThat(display.getBounds()).isEqualTo(new Rectangle(0, 0, 1280, 800));
        assertThat(reported).containsExactly(failure);
        image.dispose();
    }

    private void clientReports(int width, int height, int zoom) {
        ClientReadyPayload p = new ClientReadyPayload();
        p.wireFingerprint = dev.equo.swt.WireTable.FINGERPRINT;
        p.width = width;
        p.height = height;
        p.zoom = zoom;
        bridge.comm.fireContaining("Display/" + display.hashCode() + "/ClientReady", p);
        RecordingDisplayBridge.drainEventLoop(display);
    }
}
