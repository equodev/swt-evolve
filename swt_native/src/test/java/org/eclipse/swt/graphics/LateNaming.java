package org.eclipse.swt.graphics;

import org.eclipse.swt.widgets.DartDisplay;
import org.eclipse.swt.widgets.Display;

import java.util.Queue;
import java.util.concurrent.ConcurrentLinkedQueue;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.function.Supplier;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.when;

/**
 * Gives a mocked display what naming an image after its files are indexed needs: its
 * {@link LateImageNames}, and an {@code asyncExec} whose tasks the test runs itself.
 */
final class LateNaming {

    private final Queue<Runnable> posted = new ConcurrentLinkedQueue<>();

    static LateNaming on(Display display) {
        LateNaming naming = new LateNaming();
        DartDisplay impl = (DartDisplay) display.getImpl();
        LateImageNames late = new LateImageNames(impl);
        when(impl._lateImageNames()).thenReturn(late);
        when(impl.getApi()).thenReturn(display);
        doAnswer(call -> naming.posted.add(call.getArgument(0))).when(impl).asyncExec(any());
        return naming;
    }

    /** Waits for the indexes asked for so far, then runs what was posted to the display for them. */
    void runWhenIndexed() throws Exception {
        awaitIndexed();
        for (Runnable task; (task = posted.poll()) != null; ) {
            task.run();
        }
    }

    /** Waits until every index asked for so far is built and whoever waited for one has been told. */
    static void awaitIndexed() throws Exception {
        BundledImageNames.INDEXER.submit(() -> { }).get(30, TimeUnit.SECONDS);
    }

    /** The name once every index that could give it is built, or null. */
    static String nameOnceIndexed(ImageData data, Class<?>[] creators, Supplier<BundledImageNames.SvgRasterizer> rasterizer) throws Exception {
        CountDownLatch indexed = new CountDownLatch(1);
        String name = BundledImageNames.nameSoFar(data, creators, rasterizer, () -> indexed::countDown);
        if (name != null) {
            return name;
        }
        awaitIndexed();
        return BundledImageNames.nameSoFar(data, creators, rasterizer, null);
    }
}
