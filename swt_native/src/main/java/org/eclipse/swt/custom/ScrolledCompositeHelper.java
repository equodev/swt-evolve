package org.eclipse.swt.custom;

import org.eclipse.swt.graphics.DartGC;
import org.eclipse.swt.graphics.FontMetrics;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.widgets.ScrollBar;
import org.eclipse.swt.widgets.Scrollable;

/**
 * Logic of {@code DartScrolledComposite} and its layout kept out of the generated classes: the generator strips
 * every call on a {@code GC} from the Dart implementations, and the scroll bars' increments are measured with one.
 */
public class ScrolledCompositeHelper {

    private ScrolledCompositeHelper() {
    }

    /** Runs {@code change}, then names the origin when the layout it ran moved the content. */
    public static void keepOrigin(DartScrolledComposite sc, Runnable change) {
        org.eclipse.swt.graphics.Point origin = sc.getValue().getOrigin();
        change.run();
        dev.equo.swt.ChangeMarks.ifChanged(sc, VScrolledComposite.ORIGIN, origin, self -> self.getValue().getOrigin());
    }

    /**
     * Names the origin with a request to move the view when the user scrolled it since: the client moves to the
     * origin it was last sent, and a scroll by the user is never sent back to it.
     */
    static void nameOrigin(DartScrolledComposite sc) {
        if (!sc.scrolledByUser) return;
        sc.scrolledByUser = false;
        // Marked here: a mark in the recipe is made only when the value differs, and this one is the same.
        sc.getValue().markDirty(VScrolledComposite.ORIGIN);
    }

    /** The origin the client is sent: a content disposed under the composite has none, as no content has. */
    public static org.eclipse.swt.graphics.Point wireOrigin(DartScrolledComposite sc) {
        org.eclipse.swt.widgets.Control content = sc.content;
        if (content == null || content.isDisposed()) return new org.eclipse.swt.graphics.Point(0, 0);
        return sc.getOrigin();
    }

    /** Whether {@code parent} shows its scroll bars with nothing to scroll too ({@code setAlwaysShowScrollBars}). */
    public static boolean alwaysShowsBars(Scrollable parent) {
        return parent instanceof ScrolledComposite
                && ((DartScrolledComposite) ((ScrolledComposite) parent).getImpl()).alwaysShowScroll;
    }

    /** Sets the bars' increments to the composite font's average character width and line height. */
    public static void setIncrements(ScrolledComposite sc, ScrollBar hBar, ScrollBar vBar) {
        if (hBar == null && vBar == null) return;
        GC gc = new GC(sc);
        // Measurement only: disposing it must not announce a paint cycle to Flutter. Only DartScrolledCompositeLayout
        // calls this, and every GC of that backend is a DartGC.
        ((DartGC) gc.getImpl()).silentDispose = true;
        try {
            FontMetrics metrics = gc.getFontMetrics();
            if (hBar != null) hBar.setIncrement(metrics.getAverageCharWidth());
            if (vBar != null) vBar.setIncrement(metrics.getHeight());
        } finally {
            gc.dispose();
        }
    }
}
