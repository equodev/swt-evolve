package org.eclipse.swt.widgets;

import dev.equo.swt.BootTrace;
import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.FlutterNative;
import dev.equo.swt.ShellWindow;
import dev.equo.swt.comm.CommService;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Color;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.graphics.Rectangle;

/**
 * Native-window surface for a Display-level bridge ("desktop-native", 100% Flutter): the whole
 * Dart-backed SWT tree is rendered by one Flutter view hosted in a native top-level window
 * (NSWindow / Win32 FlutterWindow / GtkWindow) instead of a browser. Nothing from the original
 * native SWT is involved — the Display and all its widgets are Dart Java classes, exactly as in the
 * web case; only the transport differs.
 *
 * <p>It reuses everything {@link DisplayBridge} provides (one comm per Display, the
 * {@code Display/{id}/ClientReady} handshake, serialization, shell tracking) and swaps the
 * transport: rather than starting a {@code WebFlutterServer} and opening a browser, it asks the
 * native bridge to create the window and host a Flutter view that connects back over the comm port.
 *
 * <p>OS-agnostic: the per-OS native specifics (creating the window, running the event loop) live in
 * {@code flutter_bridge.swift} / {@code flutter_bridge.cpp} / {@code flutter_bridge.cc}. The per-OS
 * Java-side native init (shared with the web surface) is done once via {@link DisplayBridgePlatform}, whose
 * concrete lives in each web-OS source set.
 */
public class DeskDisplayBridge extends DisplayBridge {

    /** Native window/controller handle returned by {@link dev.equo.swt.FlutterNative#initialize}. */
    private long windowContext;

    /**
     * True once the user closed the native window (pump reported it gone). We stop pumping/waiting on
     * it, but deliberately keep {@link #windowContext} non-zero so {@link #destroyDisplay()} still
     * calls {@link FlutterNative#dispose} to shut the Flutter engine down cleanly. Skipping that
     * (the previous behaviour) left the engine running and crashed the process on teardown with
     * "mutex lock failed" (SIGABRT) on the platforms whose engine shutdown lives in dispose().
     */
    private boolean windowClosed;

    /**
     * Height of the chrome the render side draws inside the window's own content area -- the CSD
     * title strip. The window's content is not the shell's client area when one is drawn, so the
     * shell starts this far below the window origin. The client reports it with every viewport it
     * sends, so it follows whatever the render side actually draws.
     */
    private int clientTopInset;

    /**
     * True only while the shell close that {@link #onWindowCloseRequested} asked for is running.
     * The window follows an <em>accepted close gesture</em>, never the mere absence of shells: an
     * application that disposes a splash before opening its real shell leaves no top-level shell for
     * an instant, and tearing the window down there strands the app with no window at all.
     */
    private boolean closingOnRequest;

    /** The client reports that had arrived when {@link #placeWindow} last placed the window. */
    private long reportsWhenPlaced;

    /**
     * Screen origin of the window's content, as last pushed by {@link #forwardWindowBounds}. The main
     * shell is slaved to (0, 0, viewport) once the client reports in, so this is the only place Java
     * keeps where that shell really is on screen. (0, 0) until the app positions the window itself.
     */
    private Point windowOrigin = new Point(0, 0);

    /** Whether a client has reported the real monitor yet; until then {@code display.bounds} is a placeholder. */
    private boolean monitorReported;

    /** Whether the window has been sized to the unsized main shell it first showed. */
    private boolean windowSizedToUnsizedShell;

    /** The last real viewport the window reported, or null until it reports one. */
    private Rectangle windowViewport;

    /**
     * The shell the window's geometry was last settled with: sized to the viewport, or the one whose
     * own resize was forwarded to the window. A main shell other than this one has just taken the
     * window over.
     */
    private Shell windowShell;

    /**
     * Whether the UI thread is running a turn, armed for its idle wait, or woken from it. Only an
     * armed wait needs a wake posted, and one is enough: a running turn sees new work when it next
     * arms ({@code DartDisplay.sleep} arms before it checks for pending work), and every extra wake
     * is an OS event the next pump dispatches, each closing an AppKit transaction the window server
     * has to process.
     */
    private final java.util.concurrent.atomic.AtomicInteger waitState = new java.util.concurrent.atomic.AtomicInteger(RUNNING);

    private static final int RUNNING = 0;
    private static final int ARMED = 1;
    private static final int WOKEN = 2;

    DeskDisplayBridge(DartDisplay display) {
        super(display);
        // The native window is the client; never fall back to a browser/chromium launch.
        ConfigFlags.setMode(ConfigFlags.MODE_DESKTOP);
        try (BootTrace.Span span = BootTrace.span("platform.init")) {
            DisplayBridgePlatform.init();
        }
    }

    /** Creates the native window for the given Display and wires the comm handshake. */
    @Override
    protected void start(DartDisplay display) {
        registerDisplayClientReady(display);
        registerDisplayKeyEvents(display);
        registerDisplayFullScreen(display);

        long displayId = display.getApi().hashCode();

        // The default Display bounds (1920x1080) is just a placeholder; create the window at a sane
        // size and let the ClientReady handshake correct Display bounds to the real viewport size.
        Rectangle b = display.bounds;
        int width = (b != null && b.width > 0 && b.width <= 2560) ? b.width : 1280;
        int height = (b != null && b.height > 0 && b.height <= 1600) ? b.height : 800;

        // Logical pixels, not converted: the client has not reported its monitor yet, so the UI
        // scale is unknown here, and the shell is fitted to whatever viewport the window reports.
        windowContext = openNativeWindow(0, displayId, "Display", width, height);
    }

    @Override
    protected CommService createComm() {
        return newComm();
    }

    /** Opens one native top-level window hosting a Flutter client rooted at {@code widgetName/id}.
     *  Seam: tests stand a window in without JNI. */
    protected long openNativeWindow(long owner, long widgetId, String widgetName, int width, int height) {
        // Paint the window with the real widget background (matching the embedded path); passing 0
        // here would make the Flutter theme render a pure-black background.
        Color bg = forDisplay.getApi().getSystemColor(SWT.COLOR_WIDGET_BACKGROUND);
        int backgroundColor = (bg.getRed() << 16) | (bg.getGreen() << 8) | bg.getBlue();
        String theme;
        try (BootTrace.Span span = BootTrace.span("windowTheme")) {
            theme = Config.windowTheme(forDisplay.systemAppearance);
        }
        int port;
        try (BootTrace.Span span = BootTrace.span("comm.port")) {
            port = comm().getPort();
        }
        try (BootTrace.Span span = BootTrace.span(BootTrace.enabled() ? "FlutterNative.initialize " + widgetName : null)) {
            return FlutterNative.initialize(port, owner, widgetId, widgetName, theme,
                    backgroundColor, backgroundColor, width, height);
        }
    }

    /**
     * The native window is pull-driven: its OS event loop only advances while {@code DartDisplay.sleep()}
     * blocks in {@link #sleep(int)} ({@code FlutterNative.waitEvents}) and {@link #onUpdate()} pumps it.
     * So the idle wait must go through the bridge rather than parking on the wake permit.
     */
    @Override
    public boolean needsPump() {
        return true;
    }

    /**
     * Pumps the native window's event loop. Driven from {@code DartDisplay.readAndDispatch()}. The
     * window reports two different things: a close the user <em>asked</em> for, which SWT still gets to
     * refuse ({@link #onWindowCloseRequested}), and a window that is already gone, which it can only
     * be told about ({@link #onWindowClosed}).
     */
    @Override
    public void onUpdate() {
        if (!hasNativeWindow()) {
            return;
        }
        super.onUpdate();
        if (boundShell == null || boundShell.isDisposed())
            bindWindowView();
        // Until the window shows a shell, its geometry is no shell's to adopt: the first one shown
        // gives the window its own (placeWindowForFirstShownShell).
        if (shownAShell) {
            Shell main = mainShell(forDisplay);
            fitShellTakingOverWindow(main);
            applyWindowOrigin(main, mainWindowOrigin());
        }
        if (windowsDue()) {
            long start = System.nanoTime();
            pumpWindows(true);
            windowsPumpedAt = System.nanoTime();
            windowsPumpTook = windowsPumpedAt - start;
        }
        sendOpenedDocuments();
    }

    /** When {@link #onUpdate} last finished pumping the windows, and how long that took, in nanoseconds. */
    private long windowsPumpedAt = System.nanoTime();
    private long windowsPumpTook;

    /**
     * Whether this turn pumps the windows. A turn runs one {@code asyncExec} runnable at most, and a
     * pump lasts up to a frame while the windows keep having one to draw: an application that empties
     * its queue with {@code while (display.readAndDispatch());} would pay a frame per runnable. So
     * while runnables are queued they get, after each pump, at least as long as it took.
     */
    private boolean windowsDue() {
        return forDisplay.synchronizer == null
                || ((DartSynchronizer) forDisplay.synchronizer.getImpl()).isMessagesEmpty()
                || System.nanoTime() - windowsPumpedAt >= windowsPumpTook;
    }

    /** Each file the OS asked to open goes to the application as {@code SWT.OpenDocument}, as natively. */
    private void sendOpenedDocuments() {
        String[] paths = takeOpenedDocuments();
        if (paths == null) return;
        for (String path : paths) {
            if (forDisplay == null || forDisplay.getApi().isDisposed()) return;
            Event event = new Event();
            event.text = path;
            forDisplay.sendEvent(SWT.OpenDocument, event);
        }
    }

    /** Seam: tests hand files in without JNI. A Display without a window of its own is asked for none. */
    protected String[] takeOpenedDocuments() {
        return windowContext != 0 ? FlutterNative.takeOpenedDocuments() : null;
    }

    /** The windows' event loops only: no shell bounds or origin sync, and a close is only queued. */
    @Override
    public void pumpEngineOnly() {
        if (hasNativeWindow())
            pumpWindows(false);
    }

    private void pumpWindows(boolean syncShellOrigins) {
        // A turn that found work instead of waiting left the wait armed.
        waitState.set(RUNNING);
        int status = pumpWindow();
        if (status == FlutterNative.PUMP_CLOSE_REQUESTED) {
            onWindowCloseRequested();
        } else if (status < 0) {
            onWindowClosed();
        }
        pumpShellWindows(syncShellOrigins);
    }

    // ---- one native window per detached shell (see WindowPolicy) ----------------------------------

    /** The detached-shell windows, pumped alongside the Display's own. */
    private final java.util.List<NativeShellWindow> shellWindowsToPump = new java.util.ArrayList<>();

    @Override
    protected boolean keepsMainShellOrigin() {
        // The window has a real place on screen, and applyWindowOrigin keeps the shell told of it.
        return true;
    }

    @Override
    protected boolean supportsShellWindows() {
        return hasNativeWindow();
    }

    /**
     * Once the Display's client has reported. A shell's window is a view of the Display window's
     * engine, which the client names to the runner before its first report: a window opened earlier
     * would find no engine to be a view of.
     */
    @Override
    protected boolean shellWindowsCanOpen() {
        return clientReady.isDone();
    }

    @Override
    protected ShellWindow createShellWindow(Shell shell) {
        Rectangle bounds = shell.getBounds();
        int width = bounds.width > 0 ? bounds.width : 640;
        int height = bounds.height > 0 ? bounds.height : 480;
        long owner = ownerWindowContext(shell);
        long context = openNativeWindow(owner, shell.hashCode(), "Shell", Config.swtToLogical(width),
                Config.swtToLogical(height));
        if (context == 0) return null;
        NativeShellWindow window = new NativeShellWindow(shell, context);
        window.owner = owner;
        shellWindowsToPump.add(window);
        // The window gets the bounds the shell restores to; a shell never placed is cascaded.
        Rectangle normal = restoredBounds(shell, bounds);
        Rectangle placed = (normal.x != 0 || normal.y != 0) ? normal : cascade(normal);
        window.setBounds(placed);
        if (!shell.getMaximized() && !shell.getFullScreen()) shell.setLocation(placed.x, placed.y);
        // Always set, even empty: the window was created titled with the client's widget name.
        String title = shell.getText();
        window.setTitle(title == null ? "" : title);
        bindShellWindowView(shell, context);
        return window;
    }

    /**
     * Where a maximized shell goes back to when it is restored: the bounds it had before it was
     * maximized, as native SWT keeps them, not the screen it fills now.
     */
    private static Rectangle restoredBounds(Shell shell, Rectangle bounds) {
        if (!shell.getMaximized()) return bounds;
        Rectangle normal = ((ImplShell) shell.getImpl())._normalBounds();
        if (normal == null) normal = new Rectangle(0, 0, 0, 0);
        return new Rectangle(normal.x, normal.y,
                normal.width > 0 ? normal.width : 640, normal.height > 0 ? normal.height : 480);
    }

    // Every native call a detached window makes goes through one of these, so a test can stand a
    // window in behind a fake handle without any of them reaching JNI.

    /** Hands the window's view to its shell, so an application reaching for a handle finds one. */
    protected void bindShellWindowView(Shell shell, long context) {
        DisplayBridgePlatform.bindWindowView(shell, FlutterNative.getView(context));
    }

    /**
     * The shell's own window when it has one, else the one its nearest windowed ancestor is drawn
     * into, else the Display's.
     */
    @Override
    public long nativeWindowHandle(Object shell) {
        NativeShellWindow window = nearestWindow(shell instanceof Shell ? (Shell) shell : null);
        if (window != null) return window.view();
        return hasNativeWindow() ? mainWindowView() : 0;
    }

    /**
     * The strip included. Not {@link #windowBoundsFor(Rectangle, int)}, which moves a window being placed
     * down to the top of the work area: this shell is already where its window was placed.
     */
    @Override
    public Rectangle ownWindowBounds(Object shell) {
        Rectangle bounds = super.ownWindowBounds(shell);
        if (bounds == null) return null;
        int inset = nearestWindow((Shell) shell).insetTop;
        return new Rectangle(bounds.x, bounds.y - inset, bounds.width, bounds.height + inset);
    }

    /**
     * The window a detached shell's window is owned by, the way a native child shell is owned by its
     * parent's: the one its parent is drawn into. 0 for a parentless shell.
     */
    private long ownerWindowContext(Shell shell) {
        Composite parent = shell.getParent();
        if (parent == null) return 0;
        NativeShellWindow window = nearestWindow(parent);
        return window != null ? window.context : mainWindowContext();
    }

    /** The live window {@code start} is drawn in, null for the Display's. */
    private NativeShellWindow nearestWindow(Composite start) {
        Object root = windowOf(start);
        if (!(root instanceof Shell) || !(((Shell) root).getImpl() instanceof DartShell)) return null;
        ShellWindow window = shellWindowFor((DartShell) ((Shell) root).getImpl());
        return window instanceof NativeShellWindow && window.isAlive() ? (NativeShellWindow) window : null;
    }

    /**
     * Re-owns a detached shell's window when the window its parent is drawn into changed since it
     * opened: the parent got a window of its own later, or lost the one it had.
     */
    @Override
    protected void refreshShellWindowOwner(Shell shell, ShellWindow window) {
        if (!(window instanceof NativeShellWindow) || !window.isAlive()) return;
        NativeShellWindow nativeWindow = (NativeShellWindow) window;
        long owner = ownerWindowContext(shell);
        if (owner == nativeWindow.owner) return;
        nativeWindow.owner = owner;
        setShellWindowOwner(nativeWindow.context, owner);
    }

    protected long shellWindowView(long context) {
        return FlutterNative.getView(context);
    }

    protected long mainWindowView() {
        return FlutterNative.getView(windowContext);
    }

    protected long mainWindowContext() {
        return windowContext;
    }

    protected int pumpShellWindow(long context) {
        return FlutterNative.pump(context);
    }

    protected void disposeShellWindow(long context) {
        FlutterNative.dispose(context);
    }

    protected void setShellWindowTitle(long context, String title) {
        FlutterNative.setTitle(context, title);
    }

    protected void setShellWindowBounds(long context, Rectangle b) {
        // Same rule as the Display's own window: a shell that has not been laid out yet carries a
        // placeholder size, and a window shrunk to a pixel never reports a viewport worth having, so
        // nothing ever corrects it. Move it, but keep the size it already has.
        if (b.width <= 1 || b.height <= 1) {
            Rectangle w = toWindowUnits(b);
            placeNativeWindow(context, new Rectangle(w.x, w.y, 0, 0));
            return;
        }
        placeNativeWindow(context, toWindowUnits(b));
    }

    /**
     * Seam: places and sizes a native window, in the window system's logical pixels; tests record
     * the rectangle instead.
     */
    protected void placeNativeWindow(long context, Rectangle w) {
        FlutterNative.setBounds(context, w.x, w.y, w.width, w.height, w.x, w.y, w.width, w.height);
    }

    /**
     * A rectangle in SWT units, in the window system's logical pixels. Its edges are converted rather
     * than its size, so two windows that touch in SWT units still touch on screen.
     */
    static Rectangle toWindowUnits(Rectangle swt) {
        int x = Config.swtToLogical(swt.x);
        int y = Config.swtToLogical(swt.y);
        return new Rectangle(x, y,
                Config.swtToLogical(swt.x + swt.width) - x, Config.swtToLogical(swt.y + swt.height) - y);
    }

    protected void setShellWindowState(long context, int state) {
        FlutterNative.setState(context, state);
    }

    protected void setShellWindowOwner(long context, long owner) {
        FlutterNative.setOwner(context, owner);
    }

    /** Test seam: shows or hides a detached window without taking it down. */
    protected void setShellWindowVisible(long context, boolean visible) {
        FlutterNative.setVisible(context, visible);
    }

    /** Where the Display's own window sits, or null when there is none (headless tests). */
    protected org.eclipse.swt.graphics.Point mainWindowOrigin() {
        return hasNativeWindow() ? shellWindowOrigin(windowContext) : null;
    }

    /**
     * Where a window's SHELL sits on screen, or null when it cannot be told: the window's content
     * origin moved down past the chrome the render side draws above the shell. Callers turn this into
     * shell bounds, and a shell whose origin ignored the strip put every screen coordinate derived
     * from it a strip-height too high -- far enough that a click aimed at a control by its own
     * toDisplay landed outside it.
     */
    protected org.eclipse.swt.graphics.Point shellWindowOrigin(long context) {
        long packed = nativeOrigin(context);
        if (packed == FlutterNative.ORIGIN_UNKNOWN) return null;
        return new org.eclipse.swt.graphics.Point(
                Config.logicalToSwt(FlutterNative.originX(packed)),
                Config.logicalToSwt(FlutterNative.originY(packed)) + clientTopInset);
    }

    /** Seam: tests stand in a window origin without JNI. */
    protected long nativeOrigin(long context) {
        return FlutterNative.getOrigin(context);
    }

    /** Whether the native library answers {@link FlutterNative#getMonitors}; only Linux's does. */
    private boolean canAskMonitors = true;

    /** Asked of the runner: ClientReady reports the size of the window's monitor but not where it is. */
    @Override
    protected MonitorInfo[] windowSystemMonitors() {
        if (!canAskMonitors) return null;
        int[] logical;
        try {
            logical = nativeMonitors();
        } catch (UnsatisfiedLinkError notInThisRunner) {
            canAskMonitors = false;
            return null;
        }
        int each = FlutterNative.MONITOR_VALUES;
        if (logical == null || logical.length == 0 || logical.length % each != 0) return null;
        MonitorInfo[] monitors = new MonitorInfo[logical.length / each];
        for (int i = 0; i < monitors.length; i++) {
            int at = i * each;
            monitors[i] = new MonitorInfo(swtRectangle(logical, at), swtRectangle(logical, at + 4), logical[at + 8]);
        }
        return monitors;
    }

    /** The logical x, y, width, height that start at {@code at}, in SWT coordinates. */
    private static Rectangle swtRectangle(int[] logical, int at) {
        return new Rectangle(Config.logicalToSwt(logical[at]), Config.logicalToSwt(logical[at + 1]),
                Config.logicalToSwt(logical[at + 2]), Config.logicalToSwt(logical[at + 3]));
    }

    /** Seam: tests stand in the OS's monitors without JNI. */
    protected int[] nativeMonitors() {
        return FlutterNative.getMonitors();
    }

    @Override
    public Point cursorLocation() {
        Point logical = DisplayBridgePlatform.cursorLocation();
        return logical == null ? null : new Point(Config.logicalToSwt(logical.x), Config.logicalToSwt(logical.y));
    }

    @Override
    protected boolean moveCursor(int x, int y) {
        return DisplayBridgePlatform.moveCursor(Config.swtToLogical(x), Config.swtToLogical(y));
    }

    @Override
    public boolean pointerButtonDown() {
        return DisplayBridgePlatform.pointerButtonDown();
    }



    /** How many unplaced windows have been cascaded so far; see {@link #cascade}. */
    private int cascaded;

    /** Step between cascaded windows, and how many before starting over near the origin again. */
    private static final int CASCADE_STEP = 28;
    private static final int CASCADE_WRAP = 8;

    /** A staggered position for a window the application never placed, near the Display's own. */
    private Rectangle cascade(Rectangle size) {
        int step = (cascaded++ % CASCADE_WRAP) * CASCADE_STEP;
        Rectangle origin = forDisplay == null ? null : mainShellBoundsOrNull();
        int x = (origin == null ? 80 : origin.x + 60) + step;
        int y = (origin == null ? 80 : origin.y + 60) + step;
        return new Rectangle(x, y, size.width, size.height);
    }

    private Rectangle mainShellBoundsOrNull() {
        Shell main = mainShell(forDisplay);
        return (main == null || main.isDisposed()) ? null : main.getBounds();
    }

    /** Round-robin cursor over {@link #shellWindowsToPump}; see {@link #pumpShellWindows}. */
    private int nextShellWindowToPump;

    /**
     * Advances <em>one</em> detached shell's window per pass, in turn.
     *
     * <p>A pump is not per-window work: it drains the process-wide event queue and then spins the
     * main run loop for a couple of milliseconds so the engines — which share the platform thread —
     * get time to build a frame. One call gives every window that time. Calling it once per window
     * drains an already-empty queue again and pays the spin again, so the cost of an event-loop turn
     * grew with the number of open windows and the whole application slowed down as more were
     * opened. Taking them in turn keeps that cost flat.
     *
     * <p>What <em>is</em> per-window is the close status, and that is the only reason each window
     * still has to be asked at all. Learning it a few passes late is not observable: the loop turns
     * continuously, and a close gesture is answered on the next pass either way.
     */
    private void pumpShellWindows(boolean syncShellOrigin) {
        shellWindowsToPump.removeIf(window -> !window.isAlive());
        if (shellWindowsToPump.isEmpty()) {
            nextShellWindowToPump = 0;
            return;
        }
        if (nextShellWindowToPump >= shellWindowsToPump.size()) nextShellWindowToPump = 0;
        NativeShellWindow window = shellWindowsToPump.get(nextShellWindowToPump++);

        // One window per pass, the same budget the pump already works to: a window the user moved
        // reports its new origin on the next turn, the same freshness a close gets.
        if (syncShellOrigin) applyWindowOrigin(window.shell, window.origin());

        int status = window.pump();
        if (status == FlutterNative.PUMP_CLOSE_REQUESTED) {
            closeShellFromWindow(window.shell);
        } else if (status < 0) {
            // The window is already gone. Report it as such and let the registry react, which is
            // the one place that knows what losing a window means for the shell that was in it.
            window.markGone();
            shellWindowsToPump.remove(window);
            if (forDisplay != null) sendDisplayUpdate(forDisplay);
        }
    }

    /**
     * The user asked a detached shell's window to close and the runner vetoed the OS teardown, so
     * that window is still up. Same contract as the Display's own window, one shell out:
     * {@code SWT.Close} while there is still something to render into, on the shell or on the active
     * one drawn inside its window, and the window follows only if the shell is actually disposed.
     */
    private void closeShellFromWindow(Shell shell) {
        Display api = forDisplay == null ? null : forDisplay.getApi();
        if (api == null || api.isDisposed()) return;
        api.asyncExec(() -> {
            if (api.isDisposed() || shell.isDisposed()) return;
            Shell inline = activeInlineShellToClose(api, shell, shell);
            (inline != null ? inline : shell).close();
        });
    }

    /** Test seam: opens a window without JNI. */
    protected NativeShellWindow newShellWindow(Shell shell, long context) {
        return new NativeShellWindow(shell, context);
    }

    /** A detached shell's native top-level window. */
    protected class NativeShellWindow implements ShellWindow {
        final Shell shell;
        private long context;
        /** The context of the window that owns this one, 0 for none. */
        private long owner;
        private boolean gone;
        /** A window is created showing, and is only told when that changes. */
        private boolean shown = true;
        /** Height of the chrome this window's client draws above the shell, as it last reported it. */
        private int insetTop;
        /** The bounds the application last gave the shell, which no client report has touched. */
        private Rectangle requested;

        NativeShellWindow(Shell shell, long context) {
            this.shell = shell;
            this.context = context;
        }

        int pump() {
            return pumpShellWindow(context);
        }

        boolean isActive() {
            return !gone && context != 0 && windowActive(context);
        }

        long view() {
            return shellWindowView(context);
        }

        void markGone() {
            gone = true;
        }

        @Override
        public boolean isAlive() {
            return context != 0 && !gone;
        }

        @Override
        public void setTitle(String title) {
            if (isAlive()) setShellWindowTitle(context, title);
        }

        @Override
        public void setBounds(Rectangle bounds) {
            requested = bounds;
            if (isAlive()) setShellWindowBounds(context, windowBoundsFor(bounds, insetTop));
        }

        @Override
        public void setState(int state) {
            if (isAlive()) setShellWindowState(context, state);
        }

        @Override
        public org.eclipse.swt.graphics.Point origin() {
            org.eclipse.swt.graphics.Point origin = isAlive() ? shellWindowOrigin(context) : null;
            // shellWindowOrigin moves past the Display window's strip; this window has its own.
            return origin == null ? null
                    : new org.eclipse.swt.graphics.Point(origin.x, origin.y - clientTopInset + insetTop);
        }

        @Override
        public void setVisible(boolean visible) {
            // Asked on every pass, so only a change crosses JNI.
            if (visible == shown || !isAlive()) return;
            shown = visible;
            setShellWindowVisible(context, visible);
            if (visible) reapplyWindowState(context, shell);
        }

        @Override
        public void close() {
            if (context == 0) return;
            // Dispose whether or not the OS already took the window down: that shuts the window's
            // own Flutter engine, which is what a bare close leaves running.
            disposeShellWindow(context);
            context = 0;
            shellWindowsToPump.remove(this);
        }
    }

    /** Pumps the native window once. Seam for tests to script what the window reports. */
    protected int pumpWindow() {
        return FlutterNative.pump(windowContext);
    }

    /**
     * The {@link #sleep(int)} wait ends on any wake, so the cap only bounds a wake that never reaches the OS loop
     * (Windows posts it to the thread that last waited, and before the first wait there is none).
     */
    @Override
    public int parkCapMillis() {
        return hasNativeWindow() ? 1000 : super.parkCapMillis();
    }

    /** The UI thread is about to wait: from here a wake has to reach the OS loop. */
    @Override
    public void armWake() {
        waitState.set(ARMED);
    }

    /**
     * Idle wait: block inside the native (Cocoa/GTK/Win32) event loop instead of {@code Thread.sleep}.
     * Keeps the SWT main thread parked in the OS event loop, so a click, key, or window event wakes
     * it immediately (no up-to-16ms input lag) and live window drag/resize stays smooth. The caller
     * bounds the wait by the next timer's deadline; asyncExec and dirty state end it through
     * {@link #wake()}.
     */
    @Override
    public void sleep(int millis) throws InterruptedException {
        if (hasNativeWindow()) {
            try {
                waitNativeWindow(millis);
            } finally {
                waitState.set(RUNNING);
            }
        } else {
            Thread.sleep(millis);
        }
    }

    /**
     * Posts into the OS event loop so {@link #sleep(int)} returns now. Work handed to the UI thread
     * from elsewhere — every Flutter event, since the comm thread delivers them with
     * {@code asyncExec} — otherwise waits out the deadline: SWT's wake permit is a Java semaphore,
     * and the native wait cannot see it.
     */
    @Override
    public void wake() {
        if (hasNativeWindow() && waitState.compareAndSet(ARMED, WOKEN)) {
            wakeNativeWindow();
        }
    }

    /** Waits in the OS event loop for up to {@code millis}. Seam: tests stand a window in without JNI. */
    protected void waitNativeWindow(int millis) {
        FlutterNative.waitEvents(windowContext, millis);
    }

    /** Posts the wake into the OS event loop. Seam: tests stand a window in without JNI. */
    protected void wakeNativeWindow() {
        FlutterNative.wake(windowContext);
    }

    /**
     * State dirtied off the UI thread has to interrupt the wait too, or the flush waits for it. The UI
     * thread itself is not waiting while it dirties state, and its next readAndDispatch flushes it.
     */
    @Override
    protected void wakeForDirty() {
        DartDisplay display = forDisplay;
        if (display != null && display.thread == Thread.currentThread())
            return;
        wake();
    }

    /**
     * The user asked the OS window to close (title-bar X, Alt+F4, Cmd+W) and the runner vetoed the OS
     * teardown, so the window is <em>still up</em>. Answer with SWT's contract on the main shell, or
     * on the active inline shell with a close button ({@link #activeInlineShellToClose}):
     * {@code Shell.close()} fires {@code SWT.Close} while there is still a window to render into, so an
     * application can put up "Save changes before exiting?" and keep everything alive with
     * {@code doit = false}. The window follows the gesture, not the shell count — it is torn down from
     * {@link #destroy} only if this close is accepted and disposes the shell.
     */
    private void onWindowCloseRequested() {
        DartDisplay display = forDisplay;
        if (display == null) {
            return;
        }
        Display api = display.getApi();
        if (api == null || api.isDisposed()) {
            return;
        }
        api.asyncExec(() -> {
            if (api.isDisposed()) {
                return;
            }
            Shell main = mainShell(display);
            if (main == null || main.isDisposed()) {
                return;
            }
            Shell inline = activeInlineShellToClose(api, main, null);
            closingOnRequest = true;
            try {
                (inline != null ? inline : main).close();
            } finally {
                closingOnRequest = false;
            }
        });
    }

    /**
     * The active shell other than {@code host} that is drawn inside the window {@code host} fills and
     * has a close button, or null. Natively such a shell has an OS window of its own, the one Alt+F4
     * or the taskbar's close asks; here it shares {@code host}'s window, so the request arrives there.
     *
     * @param window the shell rooting that window ({@link #windowOf}), null for the Display's
     */
    private Shell activeInlineShellToClose(Display api, Shell host, Shell window) {
        Shell active = api.getActiveShell();
        if (active == null) {
            // A window manager can take the OS focus from the window before it asks it to close.
            Control focus = api.getFocusControl();
            active = focus == null || focus.isDisposed() ? null : focus.getShell();
        }
        if (active == null || active == host || (active.getStyle() & SWT.CLOSE) == 0
                || windowOf(active) != window || NativeWindowShells.drawnByItsOwnWindow(active)) {
            return null;
        }
        return active;
    }

    private void onWindowClosed() {
        // Avoid re-entrancy: once we start closing, stop pumping the (now gone) window. Keep
        // windowContext non-zero so destroyDisplay() still shuts the engine down (see windowClosed).
        if (windowClosed) {
            return;
        }
        windowClosed = true;
        DartDisplay display = forDisplay;
        if (display == null) {
            return;
        }
        Display api = display.getApi();
        if (api == null || api.isDisposed()) {
            return;
        }
        api.asyncExec(() -> {
            if (api.isDisposed()) {
                return;
            }
            for (Shell shell : display._shells()) {
                if (shell != null && !shell.isDisposed() && shell.getParent() == null) {
                    shell.close();
                }
            }
        });
    }

    /**
     * Takes the window down once the close the user asked for has actually been accepted — the shell
     * is disposed and no other top-level shell is left to host. This is the only route by which a
     * user-driven close destroys the window: the gesture itself is just a request
     * ({@link #onWindowCloseRequested}), and a vetoed one must leave the window standing.
     *
     * <p>A shell disposed <em>outside</em> that flow never takes the window with it, however briefly
     * it leaves the Display with no top-level shell — a splash disposed before the real shell opens
     * is the case that matters, and destroying the window there leaves the application running with
     * no window it can ever show.
     */
    @Override
    public void destroy(DartWidget control) {
        super.destroy(control);
        if (closingOnRequest && control instanceof DartShell && hasNativeWindow()
                && forDisplay != null && mainShell(forDisplay) == null) {
            disposeNativeWindow();
        }
    }

    @Override
    public void destroyDisplay() {
        // A shell's window is a view of the main window's engine, so it goes before that engine does:
        // here, ahead of disposeNativeWindow(), rather than in the base class's call, which then finds
        // none left.
        closeShellWindows();
        disposeNativeWindow();
        super.destroyDisplay();
    }

    /** Shuts the native window and its Flutter engine down. Seam for tests to observe the teardown. */
    protected void disposeNativeWindow() {
        if (windowContext != 0) {
            FlutterNative.dispose(windowContext);
            windowContext = 0;
        }
    }

    @Override
    protected void applyClientInsetTop(int insetTop) {
        if (insetTop == clientTopInset)
            return;
        clientTopInset = insetTop;
        // A shell placed before the strip's height was known has a window that much too short.
        Shell main = forDisplay == null ? null : mainShell(forDisplay);
        if (main == null || main.getMaximized() || main.getFullScreen())
            return;
        Rectangle shell = main.getBounds();
        // Unless the window has been resized since the shell was sized: placing it from the shell would
        // undo that resize, and the viewport the window reported sizes the shell instead. The shell's
        // own size, and that size less the strip (the window this placement grows), are not resizes.
        Rectangle window = newestReportedViewport();
        boolean resizedElsewhere = window != null && window.width > 1 && window.height > 1
                && (window.width != shell.width
                    || window.height != shell.height && window.height != shell.height - insetTop);
        if (!resizedElsewhere)
            placeWindow(windowBoundsFor(shell));
    }

    /**
     * The window a main shell's bounds call for: the shell is the area below the CSD strip (see
     * {@link #shellWindowOrigin}), so its window is that much taller and starts that much higher.
     * Sized to the shell alone, the window left the shell a strip-height short, and the next viewport
     * report shrank it -- whenever that report happened to arrive.
     *
     * <p>Native SWT puts a shell's title bar at the y it is given, so wherever that bar would show
     * on the screen, the strip does too: a window that would start above the top of the work area
     * starts at it, and the shell moves down below the strip, keeping its size. A shell a strip or
     * more above the top of the work area, whose title bar would be off it in native SWT too, is
     * left there. The native window places a framed window's caption by the same rule.
     */
    Rectangle windowBoundsFor(Rectangle shell) {
        return windowBoundsFor(shell, clientTopInset);
    }

    /** {@link #windowBoundsFor(Rectangle)} for a window whose client draws {@code inset} above the shell. */
    Rectangle windowBoundsFor(Rectangle shell, int inset) {
        if (shell == null || inset == 0) return shell;
        int y = shell.y - inset;
        int top = workAreaTop(new Rectangle(shell.x, y, shell.width, shell.height + inset));
        if (y < top && shell.y > top - inset) y = top;
        return new Rectangle(shell.x, y, shell.width, shell.height + inset);
    }

    @Override
    protected boolean makeRoomForShellWindowInset(Shell shell, int insetTop) {
        if (!(shell.getImpl() instanceof DartShell)) return false;
        ShellWindow window = shellWindowFor((DartShell) shell.getImpl());
        if (!(window instanceof NativeShellWindow) || !window.isAlive()) return false;
        NativeShellWindow nativeWindow = (NativeShellWindow) window;
        if (nativeWindow.insetTop == insetTop) return false;
        nativeWindow.insetTop = insetTop;
        // A maximized or full-screen window keeps its size, and the shell takes what is left of it.
        if (shell.getMaximized() || shell.getFullScreen()) return false;
        // A window's first report comes before it has this side's scale, so the shell may already
        // have been resized to a size measured in the wrong units: size from what the app asked for.
        Rectangle current = shell.getBounds();
        Rectangle size = nativeWindow.requested != null ? nativeWindow.requested : current;
        nativeWindow.setBounds(new Rectangle(current.x, current.y, size.width, size.height));
        if (current.width != size.width || current.height != size.height)
            applyClientBounds(() -> shell.setBounds(current.x, current.y, size.width, size.height));
        return true;
    }

    /** Whether the native library answers {@link FlutterNative#getWorkAreaTop}; only Windows' does. */
    private boolean canAskWorkArea = true;

    /**
     * Seam: the top of the work area of the monitor nearest {@code window}, in SWT units. 0 where
     * the window system cannot tell, which is the top of the Display's own bounds on this surface.
     */
    protected int workAreaTop(Rectangle window) {
        if (!canAskWorkArea || !hasWindowSurface()) return 0;
        Rectangle w = toWindowUnits(window);
        try {
            int top = FlutterNative.getWorkAreaTop(mainWindowContext(), w.x, w.y, w.width, w.height);
            return top == FlutterNative.WORK_AREA_UNKNOWN ? 0 : Config.logicalToSwt(top);
        } catch (UnsatisfiedLinkError notInThisRunner) {
            canAskWorkArea = false;
            return 0;
        }
    }

    /**
     * Desk semantics: the Display is the <em>monitor</em>, governed independently of the window. The
     * reported {@code monitor} drives {@code display.bounds} (so {@code Display}/{@code Monitor} report
     * the real screen), while the reported viewport drives the main <em>shell</em> only — the two are
     * never conflated (that conflation is the resize loop). The shell resize is flagged so it is not
     * echoed back to the OS window. Returns whether anything changed (a no-op repeat must not re-push).
     */
    @Override
    protected boolean applyClientViewport(DartDisplay display, Rectangle viewport, Rectangle monitor, boolean isFirst) {
        boolean changed = false;

        if (monitor != null && (!monitorReported || !display.bounds.equals(monitor))) {
            display.bounds = monitor; // the Display is the screen, not the window
            changed = true;
            if (!monitorReported) {
                monitorReported = true;
                resizeUnsizedShells(display);
            }
        }

        // Only reports received after the last placeWindow describe the current window size; the
        // window sends a new report once the placed size takes effect.
        if (reportBeingApplied <= reportsWhenPlaced) {
            return changed;
        }
        Shell main = mainShell(display);
        boolean realViewport = viewport.width > 1 && viewport.height > 1;
        if (realViewport) {
            windowViewport = viewport;
        }
        if (main != null) {
            Rectangle current = main.getBounds();
            // A window not sized yet reports a 1x1 viewport, and taking it as authoritative collapses
            // the shell to match -- after which nothing reports anything else. Until the window has a
            // real viewport the shell is the source of truth, so push its geometry out.
            if (!realViewport) {
                if (current != null && current.width > 1 && current.height > 1) {
                    placeWindow(windowBoundsFor(current));
                    changed = true;
                }
                return changed;
            }
            windowShell = main;
            // A main shell nobody sized opens its window at its own size, 5/8 of the real monitor, as a
            // native shell opens its window, instead of the size the window was created at before the
            // monitor was known.
            if (monitorReported && isUnsized(main) && !windowSizedToUnsizedShell) {
                windowSizedToUnsizedShell = true;
                Rectangle own = main.getBounds();
                if (own.width != viewport.width || own.height != viewport.height) {
                    placeWindow(windowBoundsFor(own));
                    return true;
                }
            }
            // Size only: where the shell is, is the window's business (applyWindowOrigin), not the
            // viewport's. Requiring (0,0) here treated any real position as "needs re-pinning".
            boolean shellMatches = current != null
                    && current.width == viewport.width && current.height == viewport.height;
            if (!shellMatches) {
                applyClientBounds(() -> resizeMainShells(display, viewport));
                changed = true;
            }
        }

        return changed;
    }

    /**
     * Fits a shell that takes the window over from another one -- a workbench replacing its window,
     * say -- to the window's viewport. The window keeps its size through the hand-over, so it never
     * reports the resize that would otherwise size the new shell.
     */
    private void fitShellTakingOverWindow(Shell main) {
        if (main == null || main == windowShell || windowViewport == null) {
            return;
        }
        windowShell = main;
        applyClientBounds(() -> resizeMainShells(forDisplay, windowViewport));
    }

    /**
     * Desk: the shell is independent of the monitor-sized Display, so (unlike the web surface) don't
     * grow it to display bounds on show — the main shell is sized to the window viewport by
     * {@link #applyClientViewport}. Just lay out and push.
     */
    @Override
    public void setVisible(DartControl control, boolean visible) {
        if (control instanceof DartShell) {
            if (visible) {
                ((Shell) ((DartShell) control).getApi()).layout(true, true);
            }
            sendDisplayUpdate(forDisplay);
        }
    }

    /** The shell last shown in the Display's window, or null before one has been or once it is
     *  disposed. */
    private Shell shownShell;

    /** Whether any shell has been shown in the Display's window yet. */
    private boolean shownAShell;

    /** Whether the shell last shown in the Display's window was a dialog lent it (see {@link #mainShell}). */
    private boolean shownALentWindow;

    private boolean windowHidden;

    /**
     * A hidden holder lends the Display's window to a titled dialog shown over it that the policy
     * leaves in that window. Natively the dialog is a window of its own; drawn in a hidden window it
     * would be on no screen at all. That covers a login over a shell the application never shows,
     * opened before any workbench, and a dialog over a main shell hidden again.
     */
    @Override
    protected Shell dialogLentTheWindow(DartDisplay display, Shell holder) {
        for (Shell shell : display._shells()) {
            if (shell != null && !shell.isDisposed() && shell.getVisible() && shell.getParent() == holder
                    && (shell.getStyle() & SWT.TITLE) != 0 && !isShellWindowed(shell) && !windowEligible(shell)) {
                return shell;
            }
        }
        return null;
    }

    /** Only a dialog lent the window is a main shell with a parent. */
    private static boolean isLentTheWindow(Shell main) {
        return main.getParent() != null;
    }

    /** The window follows its main shell's title, and a shell arriving from a window of its own
     *  brings that window's geometry, as do a dialog lent the window and the shell after it: the
     *  window was never sized for either. A disposed holder never hides it. */
    @Override
    protected void syncDisplayWindow(DartDisplay display, java.util.Set<Shell> leftOwnWindow) {
        if (shownShell != null && shownShell.isDisposed()) shownShell = null;
        if (!hasNativeWindow()) return;
        syncLauncherSplash(display);
        Shell main = mainShell(display);
        if (main != null && !main.isDisposed() && main.getVisible() && main != shownShell) {
            boolean ownGeometry = isLentTheWindow(main) || shownALentWindow;
            if (shownAShell || ownGeometry) {
                setMainWindowTitle(main.getText());
                if (ownGeometry || leftOwnWindow.contains(main)) takeOverWindowGeometry(main);
            } else {
                placeWindowForFirstShownShell(main);
            }
            shownShell = main;
            shownAShell = true;
            shownALentWindow = isLentTheWindow(main);
        }
        ShownShells shown = shownShells(display);
        boolean drawsAShell = shown == ShownShells.DRAWN_IN_WINDOW;
        boolean holderHidden = shownShell != null && !shownShell.getVisible();
        // A launcher splash alone keeps the window off screen: the user sees it in its own window.
        boolean hide = !drawsAShell && (holderHidden || shown == ShownShells.ONLY_WRAPPED_WINDOWS);
        // Only an actual change crosses JNI. With nothing drawn and no hidden holder (its shell was
        // disposed), the window keeps whatever it shows: the next shell is about to fill it.
        boolean decided = hide || drawsAShell;
        if (decided && hide != windowHidden) {
            windowHidden = hide;
            setShellWindowVisible(windowContext, !hide);
            if (!hide) reapplyWindowState(windowContext, shownShell);
        }
    }

    /**
     * Whether the launcher's splash window is on screen, as {@link #syncLauncherSplash} last left it.
     * The launcher shows it before any shell wraps it.
     */
    private boolean launcherSplashShown = true;

    /**
     * Hides or shows the launcher's splash window with the shell that wraps it. The workbench hides
     * that shell before it prompts for a workspace, and natively hiding the shell hides the window;
     * left on screen, the splash covers the prompt. A disposed wrapper leaves the window to the
     * launcher, which takes it down itself.
     */
    private void syncLauncherSplash(DartDisplay display) {
        boolean wraps = false;
        boolean shown = false;
        for (Shell shell : display._shells()) {
            if (shell == null || shell.isDisposed() || !NativeWindowShells.drawnByItsOwnWindow(shell)) continue;
            wraps = true;
            shown |= shell.getVisible();
        }
        if (!wraps || shown == launcherSplashShown) return;
        launcherSplashShown = shown;
        showLauncherSplash(shown);
    }

    /** Seam: shows or hides the launcher's splash window. Tests record it. */
    protected void showLauncherSplash(boolean shown) {
        DisplayBridgePlatform.showLauncherSplash(shown);
    }

    /**
     * A window manager may drop a maximized or full-screen state requested while the window was
     * hidden, and map it at the last size it was given instead.
     */
    private void reapplyWindowState(long context, Shell shell) {
        if (shell == null || shell.isDisposed()) return;
        int state = windowStateOf(shell);
        if (fillsTheScreen(state)) setShellWindowState(context, state);
    }

    private static boolean fillsTheScreen(int state) {
        return state == ShellWindow.STATE_MAXIMIZED || state == ShellWindow.STATE_FULLSCREEN;
    }

    /** What the visible shells ask of the Display's window: one is drawn in it, none is but one
     *  wraps a native window its owner draws, or neither. */
    private enum ShownShells { DRAWN_IN_WINDOW, ONLY_WRAPPED_WINDOWS, NONE }

    private ShownShells shownShells(DartDisplay display) {
        boolean ownWindow = false;
        for (Shell shell : display._shells()) {
            if (shell == null || shell.isDisposed() || !shell.getVisible()) continue;
            if (NativeWindowShells.drawnByItsOwnWindow(shell)) ownWindow = true;
            else if (windowOf(shell) == null) return ShownShells.DRAWN_IN_WINDOW;
        }
        return ownWindow ? ShownShells.ONLY_WRAPPED_WINDOWS : ShownShells.NONE;
    }

    /**
     * The first shell shown in the window gets the window's geometry. Until then the window followed
     * whichever shell held it, and a holder that is never shown (a workbench parks one off screen)
     * would otherwise leave the window there, with the shell then pulled to where it lies.
     */
    private void placeWindowForFirstShownShell(Shell shell) {
        if (shell == windowShell || isUnsized(shell) || shell.getMaximized() || shell.getFullScreen()) return;
        windowShell = shell;
        placeWindow(windowBoundsFor(shell.getBounds()));
    }

    /** Moves and sizes the window to where {@code shell}'s own window was. */
    private void takeOverWindowGeometry(Shell shell) {
        int state = windowStateOf(shell);
        // A minimized shell taking the window over is shown restored: it is the one left to see.
        if (fillsTheScreen(state)) {
            setShellWindowState(windowContext, state);
            // A window already in that state reports no new size, and the shell still has the one
            // its own window gave it.
            fitShellTakingOverWindow(shell);
        } else {
            windowShell = shell;
            setShellWindowState(windowContext, ShellWindow.STATE_NORMAL);
            // The shell measures the client area of the window it leaves, so the window grows by the
            // strip the client draws above it (applyClientInsetTop) instead of the shell shrinking.
            placeWindow(windowBoundsFor(shell.getBounds()));
        }
        bindWindowView();
    }

    private void setMainWindowTitle(String title) {
        setShellWindowTitle(windowContext, title == null ? "" : title);
    }

    /** Whether a live native top-level window backs this Display (false in headless tests, and once
     *  the user has closed the window — so window ops aren't forwarded to a closing/gone window). */
    protected boolean hasNativeWindow() {
        return hasWindowSurface() && !windowClosed;
    }

    /** Puts the native window in or out of full screen. Seam for tests to observe. */
    protected void forwardWindowFullScreen(boolean fullScreen) {
        setShellWindowState(windowContext, fullScreen ? ShellWindow.STATE_FULLSCREEN : ShellWindow.STATE_NORMAL);
    }

    /** Whether a native window surface was created at all. Seam: tests stand one in without JNI. */
    protected boolean hasWindowSurface() {
        return windowContext != 0;
    }

    /** {@link #forwardWindowBounds}, noting that the client reports already in predate the placing. */
    private void placeWindow(Rectangle bounds) {
        if (bounds.width > 1 && bounds.height > 1) reportsWhenPlaced = clientReportsReceived();
        forwardWindowBounds(bounds);
    }

    /** Pushes a genuine, user-/app-driven geometry to the native window. Seam for tests to observe. */
    protected void forwardWindowBounds(Rectangle bounds) {
        // A shell not laid out yet carries a placeholder size. A window collapsed to a pixel reports
        // no viewport, so the handshake that would correct it never runs: keep the size it has.
        if (bounds.width <= 1 || bounds.height <= 1) return;
        windowOrigin = new Point(bounds.x, bounds.y);
        placeNativeWindow(windowContext, toWindowUnits(bounds));
    }

    @Override
    public boolean hostsActiveWindow(Object shell) {
        if (!(shell instanceof Shell) || ((Shell) shell).isDisposed()) return false;
        // Each shell answers for the window it is drawn in.
        Object root = windowOf(shell);
        for (NativeShellWindow w : shellWindowsToPump) {
            if (w.shell == root) return w.isActive();
        }
        return hasNativeWindow() && windowActive(windowContext);
    }

    /**
     * Whether a bridge library old enough to predate {@link FlutterNative#isActive} is in use. Asked
     * once: the symbol does not appear while the process runs.
     */
    private static boolean canAskWhetherActive = true;

    /** Test seam: whether the OS gives this native window the keyboard focus. */
    protected boolean windowActive(long context) {
        if (!canAskWhetherActive)
            return true;
        try {
            return FlutterNative.isActive(context);
        } catch (UnsatisfiedLinkError builtBeforeThisQuestionExisted) {
            // Fail open, which is what the Display answered before it asked at all. Answering "not
            // active" instead would leave getActiveShell() permanently null against such a library,
            // and every caller that reads it -- dialog parenting, focus restoration -- would see no
            // active shell at all rather than an occasionally optimistic one.
            canAskWhetherActive = false;
            return true;
        }
    }

    @Override
    public Point getWindowOrigin(DartControl control) {
        // Nothing to add: a desk shell's bounds are already where it is on screen, because
        // applyWindowOrigin keeps them in step with the window the OS actually placed. The caller
        // sums the shell's bounds and this origin, so answering with the window position counts it
        // twice -- a control 20 px inside a shell at (100, 100) maps to 220 instead of 120, and every
        // screen coordinate derived from it (a popup's location, a drag's target, a hit test) is off
        // by a whole shell origin. The base class answers (0, 0) for a bridge whose shells are
        // positioned inside a viewport instead; this override exists only to say that desk is not one.
        return keepsMainShellOrigin() ? new Point(0, 0) : new Point(windowOrigin.x, windowOrigin.y);
    }

    /**
     * True when window operations on this control should drive the native top-level window: only for
     * the main top-level shell (never dialogs/tool/modal shells), mirroring the chromium case.
     */
    private boolean isMainWindow(DartControl control) {
        return hasNativeWindow()
                && control instanceof DartShell
                && isMainShell(forDisplay, (Shell) ((DartShell) control).getApi());
    }

    /** The Shell already given the window's view, so this is done once and not on every pass. */
    private Shell boundShell;

    /**
     * Hands the native window's view to the Shell filling it. Nothing on this backend does so
     * otherwise -- a Dart-backed Control has no native handle -- and an application reaching for it
     * gets an empty one, which silently swallows whatever it asks the window to do.
     */
    private void bindWindowView() {
        if (windowContext == 0 || windowClosed)
            return;
        Shell shell = mainShell(forDisplay);
        if (shell == null || shell.isDisposed())
            return;
        boundShell = shell;
        DisplayBridgePlatform.bindWindowView(shell, FlutterNative.getView(windowContext));
    }

    @Override
    public void setWindowTitle(DartControl control, String title) {
        if (isMainWindow(control)) {
            setMainWindowTitle(title);
            return;
        }
        super.setWindowTitle(control, title);
    }

    @Override
    public void setBounds(DartControl control, Rectangle bounds) {
        if (!isMainWindow(control)) {
            super.setBounds(control, bounds);
            return;
        }
        noteBoundsSet(control);
        if (bounds == null) {
            return;
        }
        // Geometry that came FROM the window must not be commanded back onto it -- that round trip is
        // the resize loop. The client is still told: it is what positions a popup.
        if (applyingClientBounds) {
            super.setBounds(control, bounds);
            return;
        }
        Shell shell = (Shell) ((DartShell) control).getApi();
        if (shell.getMaximized() || shell.getFullScreen()) {
            return;
        }
        windowShell = shell;
        placeWindow(windowBoundsFor(bounds));
    }

    @Override
    public void setWindowMaximized(DartControl control, boolean maximized) {
        if (isMainWindow(control)) {
            setShellWindowState(windowContext, maximized ? ShellWindow.STATE_MAXIMIZED : ShellWindow.STATE_NORMAL);
            return;
        }
        super.setWindowMaximized(control, maximized);
    }

    @Override
    public void setWindowMinimized(DartControl control, boolean minimized) {
        if (isMainWindow(control)) {
            setShellWindowState(windowContext, windowStateOf((Shell) ((DartShell) control).getApi()));
            return;
        }
        super.setWindowMinimized(control, minimized);
    }

    @Override
    public void setWindowFullScreen(DartControl control, boolean fullScreen) {
        if (fullScreen) fillMonitorIfUnsized(control);
        if (isMainWindow(control)) {
            Sizes.fullScreenChanged((Shell) ((DartShell) control).getApi());
            if (applyingClientBounds)
                return; // the state came from the window, so there is nothing to tell it
            forwardWindowFullScreen(fullScreen);
            publishFullScreen(forDisplay);
            return;
        }
        super.setWindowFullScreen(control, fullScreen);
    }
}
