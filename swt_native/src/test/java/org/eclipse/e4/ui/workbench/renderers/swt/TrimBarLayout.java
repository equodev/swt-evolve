package org.eclipse.e4.ui.workbench.renderers.swt;

import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.graphics.Rectangle;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Control;
import org.eclipse.swt.widgets.Layout;

/**
 * Stand-in for e4's trim bar layout, under its name, for the part the Dart status bar depends on:
 * it places the contributions in a row from its own margins across the bar's bounds, not its client area.
 */
public class TrimBarLayout extends Layout {

    public int marginLeft = 0;
    public int marginRight = 0;

    public TrimBarLayout(boolean horizontal) {
    }

    @Override
    protected Point computeSize(Composite composite, int wHint, int hHint, boolean flushCache) {
        int width = marginLeft + marginRight;
        int height = 0;
        for (Control child : composite.getChildren()) {
            Point size = child.computeSize(SWT.DEFAULT, SWT.DEFAULT);
            width += size.x;
            height = Math.max(height, size.y);
        }
        return new Point(width, height);
    }

    @Override
    protected void layout(Composite composite, boolean flushCache) {
        Rectangle bounds = composite.getBounds();
        int x = marginLeft;
        for (Control child : composite.getChildren()) {
            Point size = child.computeSize(SWT.DEFAULT, SWT.DEFAULT);
            child.setBounds(x, 0, size.x, bounds.height);
            x += size.x;
        }
    }
}
