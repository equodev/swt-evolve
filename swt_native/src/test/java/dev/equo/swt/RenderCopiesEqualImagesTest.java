package dev.equo.swt;

import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.DartImage;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.ImageData;
import org.eclipse.swt.graphics.ImageDataProvider;
import org.eclipse.swt.graphics.PaletteData;
import org.eclipse.swt.widgets.DartDisplay;
import org.eclipse.swt.widgets.Display;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.doNothing;

/**
 * Images made from one provider are equal ({@link Image#equals}), and each shows a render of its own:
 * a reloaded page is handed every one.
 */
class RenderCopiesEqualImagesTest extends SerializeTestBase {

    private final ImageDataProvider provider = zoom -> new ImageData(16, 16, 24, new PaletteData(0xFF0000, 0xFF00, 0xFF));
    private final List<Runnable> timers = new ArrayList<>();
    private boolean bootstrapped;
    private RenderCopiesTest.Comm comm;
    private Display display;

    @BeforeEach
    void useARecordingDisplayComm() {
        bootstrapped = FlutterBridge.displayBootstrapped;
        FlutterBridge.displayBootstrapped = true;
        comm = new RenderCopiesTest.Comm();
        FlutterBridge.setDisplayGcCommResolver(d -> comm);
        display = (Display) org.eclipse.swt.widgets.Mocks.device();
        display.setData(RenderCopies.KEY, null);
        doAnswer(inv -> timers.add(inv.getArgument(1))).when((DartDisplay) display.getImpl()).timerExec(anyInt(), any());
    }

    @AfterEach
    void dropTheRecordingDisplayComm() {
        doNothing().when((DartDisplay) display.getImpl()).timerExec(anyInt(), any());
        display.setData(RenderCopies.KEY, null);
        FlutterBridge.setDisplayGcCommResolver(null);
        FlutterBridge.displayBootstrapped = bootstrapped;
    }

    @Test
    void images_of_one_provider_are_each_handed_over() {
        assertEachIsHandedOver(new Image(display, provider), new Image(display, provider));
    }

    @Test
    void an_image_and_its_copy_are_each_handed_over() {
        Image source = new Image(display, provider);
        assertEachIsHandedOver(source, new Image(display, source, SWT.IMAGE_COPY));
    }

    private void assertEachIsHandedOver(Image one, Image two) {
        assertThat(one).isEqualTo(two);
        long first = draw(one);
        long second = draw(two);

        timers.forEach(Runnable::run);
        RenderCopies.restore(display);

        assertThat(comm.restored).containsOnlyKeys(first, second);
        one.dispose();
        two.dispose();
    }

    private static long draw(Image image) {
        GC gc = new GC(image);
        gc.fillRectangle(0, 0, 16, 16);
        gc.dispose();
        Long ref = ((DartImage) image.getImpl())._remoteRef();
        assertThat(ref).as("the GC's drawing never became a render").isNotNull();
        return ref;
    }
}
