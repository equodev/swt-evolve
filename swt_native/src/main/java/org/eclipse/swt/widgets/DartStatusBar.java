package org.eclipse.swt.widgets;

import dev.equo.swt.Config;
import dev.equo.swt.e4.TrimBarMargins;
import dev.equo.swt.size.MenuSizes;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.graphics.Rectangle;

public class DartStatusBar extends DartComposite {

    public DartStatusBar(Composite parent, int style, Composite composite) {
        super(parent, style, composite);
    }

    /**
     * The trim side is only a guess at construction time when the Shell carries no e4 model -- e4
     * assigns the layout field after the constructor returns, so the side is classified by
     * elimination and a window with no bottom trim makes every trim built after the toolbar look
     * like the bottom one. Its real side is authoritative here (the field is populated by layout
     * time).
     */
    private boolean isSideRail() {
        int side = Config.trimSide(getApi().getParent(), getApi());
        return side == SWT.LEFT || side == SWT.RIGHT;
    }

    /**
     * Centres each contribution on the bar's height when they all sit on one line: the trim layout
     * puts them at its own top margin, which leaves the slack all below them.
     */
    @Override
    public void updateLayout(boolean all) {
        if (isSideRail()) {
            super.updateLayout(all);
            return;
        }
        // Decided before the pass, which lays out on the client area this answer gives; the Shell
        // follows once the pass is done, so its trim layout does not run inside this one.
        boolean held = holdsMenu;
        holdsMenu = takesMenu();
        layOutClearOfMenu(all);
        centreOnOneLine();
        if (holdsMenu != held) {
            // Before the move the strip held the menu, or only the window controls if any.
            Decorations host = menuHost();
            int strip = !held || Sizes.hostsWindowControls(host) ? Sizes.menuStripHeight() : 0;
            Sizes.menuStripChanged(host, Sizes.menuPlace(held, strip));
        }
    }

    private void centreOnOneLine() {
        int height = getClientArea().height;
        java.util.List<Control> laid = new java.util.ArrayList<>();
        for (Control child : _getChildren()) {
            if (child == null) continue;
            Rectangle cb = child.getBounds();
            if (cb.height <= 0) continue;
            for (Control other : laid) {
                Rectangle ob = other.getBounds();
                if (cb.y >= ob.y + ob.height || ob.y >= cb.y + cb.height) return;
            }
            laid.add(child);
        }
        for (Control child : laid) {
            Rectangle cb = child.getBounds();
            int y = Math.max(0, (height - cb.height) / 2);
            if (cb.y != y) child.setBounds(cb.x, y, cb.width, cb.height);
        }
    }

    /** Room the client's menu button takes at the bar's left end: the button and a gap before the first contribution. */
    static final int MENU_BUTTON_ROOM = MenuSizes.VERTICAL_MENU_BUTTON_WIDTH + 8;

    /** Whether this bar holds the Shell's menu, as of its last layout. */
    private boolean holdsMenu;

    private Decorations menuHost() {
        return parent instanceof Decorations ? (Decorations) parent : null;
    }

    private boolean takesMenu() {
        Decorations host = menuHost();
        return host != null && Sizes.statusBarTakingMenu(host) == getApi() && Sizes.menuInStatusBar(host)
                && !isSideRail();
    }

    /**
     * Lays this bar out again when the Shell's menu moved onto it or off it with nothing on the bar
     * changing, as when the main toolbar shows or hides. Called by {@link Sizes#menuStripChanged}.
     */
    void followMenu() {
        if (takesMenu() == holdsMenu) return;
        holdsMenu = !holdsMenu;
        if (layout != null) {
            markLayout(false, false);
            updateLayout(false);
        }
    }

    /** Width kept free at the right end for the optional controls the bar draws with the menu button. */
    private static int controlsRoom() {
        dev.equo.swt.ConfigFlags flags = Config.getConfigFlags();
        boolean csdOverlay = flags != null && "overlay".equals(flags.csd_placement);
        return csdOverlay ? 0 : DartMainToolbar.optionalControlsWidth();
    }

    /** Between the menu button at the left end and the optional controls at the right end, while the bar holds the menu. */
    @Override
    public Rectangle getClientArea() {
        Rectangle area = super.getClientArea();
        if (!holdsMenu) return area;
        int width = Math.max(0, area.width - MENU_BUTTON_ROOM - controlsRoom());
        return new Rectangle(area.x + MENU_BUTTON_ROOM, area.y, width, area.height);
    }

    /**
     * Runs the bar's layout clear of the menu button and the optional controls. e4's TrimBarLayout
     * places from the bar's bounds rather than its client area, so its margins take the room for
     * the pass.
     */
    private void layOutClearOfMenu(boolean all) {
        int right = holdsMenu ? controlsRoom() : 0;
        if (!holdsMenu || !TrimBarMargins.add(layout, MENU_BUTTON_ROOM, right)) {
            super.updateLayout(all);
            return;
        }
        try {
            super.updateLayout(all);
        } finally {
            TrimBarMargins.add(layout, -MENU_BUTTON_ROOM, -right);
        }
    }

    @Override
    public void setVisible(boolean visible) {
        Decorations host = menuHost();
        int before = host != null ? Sizes.menuPlace(host) : 0;
        super.setVisible(visible);
        Sizes.menuStripChanged(host, before);
    }

    @Override
    void releaseParent() {
        super.releaseParent();
        if (holdsMenu) Sizes.resendMenuStrip(menuHost());
    }

    @Override
    public Point computeSize(int wHint, int hHint, boolean changed) {
        // A bar's width reported from a side slot is taken off the client area once per rail, which
        // leaves the window body nothing to lay out in.
        if (isSideRail()) return DartSideBar.railSize(this);
        return statusSize(this, wHint, hHint, changed);
    }

    /**
     * Size of a bottom trim bar: as tall as its layout needs for the contributions on it, as a
     * native status line is. The layout is asked even when its answer is not used: e4's
     * TrimBarLayout caches the lines it wraps the bar into and rebuilds them only when computeSize
     * flushes, so skipping the call keeps the lines of the first, wider pass and lays every
     * contribution past the current width out of sight. Without a width hint there is nothing to
     * wrap against: the layout would put each contribution on a line of its own, so it is asked
     * for one line. Shared with {@link DartMainToolbar}, which can land on the bottom trim.
     */
    static Point statusSize(DartComposite bar, int wHint, int hHint, boolean changed) {
        if (bar.layout == null) return new Point(1650, FALLBACK_HEIGHT);
        int width = wHint != SWT.DEFAULT ? wHint : UNCONSTRAINED_WIDTH;
        int height = bar.layout.computeSize(bar.getApi(), width, hHint, changed).y;
        return new Point(1650, height > 0 ? height : FALLBACK_HEIGHT);
    }

    /** A width no trim bar can exceed: asks the layout for a single line. */
    private static final int UNCONSTRAINED_WIDTH = 1 << 14;

    /** The height of a bar with no layout to ask, or one that reports no height. */
    private static final int FALLBACK_HEIGHT = 36;
}
