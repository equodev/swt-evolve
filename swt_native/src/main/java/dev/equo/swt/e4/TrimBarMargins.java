package dev.equo.swt.e4;

import java.lang.reflect.Field;

/**
 * The margins of e4's TrimBarLayout, which is not on this fragment's classpath. The reflective
 * write sits in a package of its own so it cannot reach the widgets package's fields.
 */
public final class TrimBarMargins {

    private static final String TRIM_BAR_LAYOUT = "org.eclipse.e4.ui.workbench.renderers.swt.TrimBarLayout";

    private TrimBarMargins() {
    }

    /** Adds {@code left} and {@code right} to the layout's margins; false when it is not a TrimBarLayout. */
    public static boolean add(Object layout, int left, int right) {
        if (layout == null || !TRIM_BAR_LAYOUT.equals(layout.getClass().getName())) return false;
        try {
            Field marginLeft = layout.getClass().getField("marginLeft");
            Field marginRight = layout.getClass().getField("marginRight");
            int oldLeft = marginLeft.getInt(layout), oldRight = marginRight.getInt(layout);
            marginLeft.setInt(layout, oldLeft + left);
            marginRight.setInt(layout, oldRight + right);
            return true;
        } catch (ReflectiveOperationException | RuntimeException e) {
            return false;
        }
    }
}
