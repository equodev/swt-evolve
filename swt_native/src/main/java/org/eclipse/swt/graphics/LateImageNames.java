package org.eclipse.swt.graphics;

import dev.equo.swt.FlutterBridge;
import org.eclipse.swt.SWTException;
import org.eclipse.swt.widgets.DartDisplay;
import org.eclipse.swt.widgets.Display;

import java.util.Collections;
import java.util.IdentityHashMap;
import java.util.Set;

/**
 * A display's images that were shown before the bundled files that could name them were indexed
 * ({@link BundledImageNames}). Each is named once its indexes are built, and the widgets that show it
 * are described to the client again, so the icon pack replaces it there as it would have had the name
 * been known in time. Used on the display's thread only.
 */
public final class LateImageNames {

    private final DartDisplay display;
    private final Set<Image> waiting = Collections.newSetFromMap(new IdentityHashMap<>());
    private final Set<Image> named = Collections.newSetFromMap(new IdentityHashMap<>());

    public LateImageNames(DartDisplay display) {
        this.display = display;
    }

    /**
     * {@code display}'s, or those of the display of the calling thread when it is null, as for an
     * image drawn on another image; null where Evolve renders no display.
     */
    static LateImageNames of(Display display) {
        Display shown = display != null ? display : Display.getCurrent();
        return shown != null && shown.getImpl() instanceof DartDisplay ? ((DartDisplay) shown.getImpl())._lateImageNames() : null;
    }

    /**
     * What to run, on any thread, once the indexes that could name {@code image} are built; null for
     * an image already waiting for them.
     */
    Runnable whenIndexed(Image image) {
        if (!waiting.add(image)) {
            return null;
        }
        return () -> {
            try {
                display.asyncExec(() -> name(image));
            } catch (SWTException e) {
                // The display is gone, and its images with it.
            }
        };
    }

    private void name(Image image) {
        waiting.remove(image);
        if (image.isDisposed() || !GraphicsUtils.nameFromItsCreators(image, null)) {
            return;
        }
        // Images wait for the same indexes in groups, and each is named by a task of its own: the
        // pass over the widgets that the first of them posts runs after the last, and serves the group.
        named.add(image);
        display.asyncExec(this::showNamed);
    }

    private void showNamed() {
        Set<Image> shown = Collections.newSetFromMap(new IdentityHashMap<>());
        shown.addAll(named);
        named.clear();
        shown.removeIf(Image::isDisposed);
        FlutterBridge.showAgain(display.getApi(), shown);
    }
}
