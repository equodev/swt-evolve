package org.eclipse.swt.widgets;

import dev.equo.swt.BootTrace;
import dev.equo.swt.BrowserSurfaces;
import dev.equo.swt.ClientPlatform;
import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.comm.CommService;
import dev.equo.swt.ShellWindow;
import dev.equo.swt.WindowBridge;
import dev.equo.swt.WindowPolicy;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.graphics.Rectangle;

/**
 * Base for every <em>Display-level</em> bridge: the variants where the entire Dart-backed SWT tree
 * (DartDisplay, DartShell, …) is rendered by a single Flutter surface that talks back over one
 * comm per {@link Display}, rather than one embedded Flutter view per native widget.
 *
 * <p>It owns everything the surfaces share — the per-Display comm, the {@code Display/{id}/ClientReady}
 * handshake, serialization to Flutter, shell tracking, focus, and the {@link #of}/{@link #initForDisplay}
 * dispatch. The two concrete surfaces differ only in <em>where</em> the Flutter view lives and how its
 * event loop is driven:
 * <ul>
 *   <li>a browser, through the {@link dev.equo.swt.BrowserSurface} the build includes;</li>
 *   <li>{@link DeskDisplayBridge} — one native top-level window.</li>
 * </ul>
 * Those differences are the {@code abstract}/overridable hooks below: {@link #start},
 * {@link #onUpdate}, {@link #sleep}, {@link #destroyDisplay}, and the {@link WindowBridge} window ops.
 */
public abstract class DisplayBridge extends FlutterBridge implements WindowBridge {

    static {
        FlutterBridge.setEventClock(DisplayBridge::stampEventTime);
    }

    /**
     * The time of the last event the display's client sent, in milliseconds, as SWT's {@code getLastEventTime}
     * answers it on a native toolkit: the time of the OS event behind whatever is being handled, which every event
     * sent without a time of its own is stamped with. Before any has arrived, the clock.
     */
    static int lastEventTime(DartDisplay display) {
        int t = display.lastEventTime;
        return t != 0 ? t : (int) (System.nanoTime() / 1_000_000L);
    }

    /**
     * Stamps an event arriving from the display's client. Never the same time as the one before: Eclipse takes a
     * command triggered at the time of the previous one for a repeat and drops it. Kept per display, since one JVM
     * can serve several sessions.
     */
    private static void stampEventTime(Display display) {
        if (display == null || !(display.getImpl() instanceof DartDisplay))
            return;
        DartDisplay impl = (DartDisplay) display.getImpl();
        synchronized (impl) {
            int now = (int) (System.nanoTime() / 1_000_000L);
            int last = impl.lastEventTime;
            impl.lastEventTime = now - last > 0 ? now : last + 1;
        }
    }

    protected DartDisplay forDisplay;
    private DartControl focused = null;
    /** Last control the client was asked to focus, so one focus move is not sent twice: a single
     *  {@code Control.forceFocus()} reaches {@link #setFocus} again through the shell's restoreFocus. */
    private DartControl focusRequested = null;

    /**
     * Above zero while a key the client forwarded is dispatched. A focus Java moves then -- a command
     * bound to the key opening a field, as Find does -- comes from no gesture the client saw, so the
     * client's keys follow it once the key is handled ({@link #focusAfterKey}).
     */
    private int keyDownsDispatching;

    /**
     * Where Java moved the focus while a key was dispatched. Only where it ends up is sent: Find focuses
     * its field, loses it while it hides the overlay, then focuses it again, and the client sent each
     * move answered the first while the others were on their way.
     */
    private DartControl focusAfterKey;
    /** Last control the client was told holds the focus, on its own channel or in the Display state. */
    private DartControl focusHolderSent = null;

    /**
     * The controls the client was asked to focus and has not reported back yet, oldest first.
     *
     * <p>The client reports its focus as it changes, so a report can already be in flight when Java
     * asks for a different control: one naming the control the client had before the request, or one
     * answering an earlier request this one replaced (a dialog closing hands the focus back to an
     * editor, then the editor it opened takes it). Applying either moves the focus straight back off
     * the control just asked for.
     */
    private final java.util.ArrayDeque<DartControl> unansweredFocusRequests = new java.util.ArrayDeque<>();
    /** The number of the last focus request sent, which the client echoes once it has received it. */
    private long focusRequestSeq;
    /** The control the client last reported focused, whether or not the report was applied. */
    private DartControl clientReportedFocus = null;
    /** What the client had last reported focused when the oldest unanswered request went out: a report
     *  older than every request can name only this control. */
    private DartControl clientFocusAtRequest = null;
    /** The control of a request the client echoed but has not reported focused yet: it applies a request
     *  a frame after receiving it, so that report can still cross a newer request. */
    private DartControl echoedUnreported = null;
    /** One comm (and one surface) per Display, unlike the embedded bridge's shared static comm. */
    private CommService comm;

    /**
     * Set while applying a client-reported viewport to the shells. The resulting {@code shell.setBounds()}
     * must then NOT be echoed back to the OS window as a resize command — that round-trip (window resize
     * &rarr; ClientReady &rarr; shell resize &rarr; window resize) is the desktop/Chromium resize loop.
     * Single-threaded: only ever read/written on the Display's UI thread.
     */
    protected boolean applyingClientBounds;

    /**
     * Shells hosted in a window of their own, in open order. Empty under the default single-window
     * policy, which is what keeps every question below off the normal path.
     */
    private final java.util.LinkedHashMap<Shell, ShellWindow> shellWindows =
            new java.util.LinkedHashMap<>();

    /** Whether a client has reported its viewport yet; until then the Display's bounds are a default.
     *  Display thread only. */
    private boolean clientViewportApplied;

    /** {@code Event.detail} of the bounds a client reports once it has first drawn a shell. */
    public static final int INITIAL_CLIENT_BOUNDS = 1;

    /** Shown shells moved by {@link #repositionShells} whose initial client bounds have not arrived
     *  yet. Display thread only. */
    private final java.util.Set<Shell> repositionedShells =
            java.util.Collections.newSetFromMap(new java.util.WeakHashMap<>());

    /** Integer centering, {@code (outer - inner) / 2}, leaves the odd pixel on either side. */
    private static final int CENTERING_SLACK = 1;

    protected DisplayBridge(DartDisplay display) {
        this.forDisplay = display;
        System.setProperty("dev.equo.swt.desktop", "false");
    }

    @Override
    protected CommService comm() {
        if (comm == null) {
            try (BootTrace.Span span = BootTrace.span("comm.new")) {
                comm = createComm();
            }
        }
        return comm;
    }

    /** The comm this Display's client talks through, made on first use. */
    protected CommService createComm() {
        return newComm();
    }

    /** True when the tree should be rendered in a native top-level window instead of a browser. */
    static boolean isDesktopMode() {
        return ConfigFlags.isDesktopMode();
    }

    /**
     * The Display's bounds until a client reports its monitor: an application sizes its first window
     * from them. The primary screen where the OS answers, else a placeholder.
     */
    static Rectangle initialBounds() {
        Rectangle screen = isDesktopMode() ? DisplayBridgePlatform.primaryScreen() : null;
        return screen != null ? screen : new Rectangle(0, 0, 1920, 1080);
    }

    /** Whether the main window can be made translucent: a desktop window on an OS that supports it. */
    public static boolean supportsTranslucentWindow() {
        return isDesktopMode() && DisplayBridgePlatform.supportsTranslucentWindow();
    }

    /**
     * Starts a desktop Display's bridge as soon as the Display can paint its window background, before
     * the rest of {@code Display.init()}: the native window and its engine are created on this thread,
     * and the engine then starts Dart on its own threads while the Display is finished here. A browser
     * surface starts its page when the Display opens it instead.
     */
    public static void startEarly(DartDisplay display) {
        if (!isDesktopMode()) return;
        initForDisplay(display);
        adoptWindowSystemZoom(display);
    }

    /**
     * Takes the primary monitor's zoom from the window system, where it answers, instead of assuming
     * 100 % until the client reports. What starts meanwhile reads it: JavaFX's Gtk Glass sets GDK's
     * window scale from it, for every window of the process.
     */
    private static void adoptWindowSystemZoom(DartDisplay display) {
        MonitorInfo[] monitors = display.displayBridge == null ? null : display.displayBridge.windowSystemMonitors();
        if (monitors == null || monitors[0].zoom <= 0) return;
        int zoom = monitors[0].zoom;
        display.applyClientDeviceZoom(zoom);
        dev.equo.swt.Config.setClientDeviceZoom(zoom);
    }

    /**
     * Creates and starts the Display-level bridge. Called once during {@code Display.init()}; a bridge
     * {@link #startEarly} already started is returned as it is. Picks
     * the native-window surface under {@code -Ddev.equo.swt.mode=desktop}, otherwise the browser
     * surface, which a build without one reports as not available.
     */
    public static DisplayBridge initForDisplay(DartDisplay display) {
        // A test/bench harness may inject its own bridge (FlutterBridge.set) before the Display is
        // created; it then owns the comm/server/browser and every widget already routes through it.
        // Creating a per-Display bridge here would double-boot a second server. Skip it; leaving
        // displayBridge null is safe — all its uses are null-guarded.
        if (FlutterBridge.injected() != null) return null;
        if (display.displayBridge != null) return display.displayBridge;
        try (BootTrace.Span span = BootTrace.span("display.bridge")) {
            DisplayBridge bridge;
            try (BootTrace.Span ctor = BootTrace.span("bridge.new")) {
                bridge = isDesktopMode()
                        ? new DeskDisplayBridge(display)
                        : (DisplayBridge) BrowserSurfaces.require().newDisplayBridge(display.getApi());
            }
            display.setBridge(bridge);
            try (BootTrace.Span start = BootTrace.span("bridge.start")) {
                bridge.start(display);
            }
            FlutterBridge.setDisplayGcCommResolver(DisplayBridge::sharedCommFor);
            return bridge;
        }
    }

    // comm() is safe to hand out before the client connects — the comm layer buffers pre-connect
    // sends and flushes them on connect (see sendDisplayUpdate); the caller's own onReady() gates
    // anything that actually needs the client to be listening.
    private static CommService sharedCommFor(Display display) {
        if (!(display.getImpl() instanceof DartDisplay)) {
            return null;
        }
        DartDisplay dd = (DartDisplay) display.getImpl();
        if (dd.displayBridge == null) {
            return null;
        }
        DisplayBridge db = dd.displayBridge;
        return !display.isDisposed() ? db.comm() : null;
    }

    /**
     * {@link Display#getCursorLocation()}: where the OS pointer is when the surface can read it,
     * otherwise the last position the client reported.
     */
    static Point cursorLocation(DartDisplay display) {
        Point os = display.displayBridge == null ? null : display.displayBridge.cursorLocation();
        Point location = os != null ? os : display.cursorLocation;
        return new Point(location.x, location.y);
    }

    /**
     * {@link Display#setCursorLocation(int, int)}: moves the OS pointer when the surface can, whose
     * move then reaches the control under it as natively. Otherwise posts the MouseMove itself.
     */
    static void setCursorLocation(DartDisplay display, int x, int y) {
        display.cursorLocation = new Point(x, y);
        if (display.displayBridge != null && display.displayBridge.moveCursor(x, y)) {
            DisplayInput.pointerMoved(display.getApi(), x, y);
            return;
        }
        Event move = new Event();
        move.type = SWT.MouseMove;
        move.x = x;
        move.y = y;
        display.post(move);
    }

    /**
     * {@link Display#getMonitors()}: the window system's monitors, the primary first, or the Display's
     * bounds at the Display's zoom as the only one where they cannot be read. Each has its own handle,
     * which is what {@link Monitor#equals} compares.
     */
    static Monitor[] monitors(DartDisplay display) {
        MonitorInfo[] infos = display.displayBridge == null ? null : display.displayBridge.windowSystemMonitors();
        if (infos == null) {
            infos = new MonitorInfo[] { new MonitorInfo(display.bounds, display.bounds, display.getDeviceZoom()) };
        }
        Monitor[] monitors = new Monitor[infos.length];
        for (int i = 0; i < monitors.length; i++) {
            Rectangle bounds = infos[i].bounds, client = infos[i].clientArea;
            Monitor m = new Monitor();
            m.handle = i + 1;
            m.x = bounds.x;
            m.y = bounds.y;
            m.width = bounds.width;
            m.height = bounds.height;
            m.clientX = client.x;
            m.clientY = client.y;
            m.clientWidth = client.width;
            m.clientHeight = client.height;
            DartDisplay.setMonitorZoom(m, infos[i].zoom);
            monitors[i] = m;
        }
        return monitors;
    }

    /** A window system's monitor: its bounds and client area in SWT coordinates, and its zoom in percent. */
    static final class MonitorInfo {
        final Rectangle bounds;
        final Rectangle clientArea;
        final int zoom;

        MonitorInfo(Rectangle bounds, Rectangle clientArea, int zoom) {
            this.bounds = bounds;
            this.clientArea = clientArea;
            this.zoom = zoom;
        }
    }

    /**
     * The window system's monitors, the primary first; null when this surface cannot read them. A
     * browser client's screens are not the server's.
     */
    protected MonitorInfo[] windowSystemMonitors() {
        return null;
    }

    /**
     * Where the OS pointer is, in SWT coordinates, or null when this surface cannot read it. A browser
     * client's pointer is not the server's, so only the desktop-native surface answers.
     */
    public Point cursorLocation() {
        return null;
    }

    /** Moves the OS pointer to an SWT screen coordinate; whether it moved. A browser client's pointer cannot be moved. */
    protected boolean moveCursor(int x, int y) {
        return false;
    }

    /** Whether a mouse button is held: a Tracker opened by a drag leaves the pointer where it is. */
    static boolean pointerButtonDown(DartDisplay display) {
        return display.displayBridge != null && display.displayBridge.pointerButtonDown();
    }

    /** Whether the OS reports a mouse button held; false when this surface cannot read it. */
    public boolean pointerButtonDown() {
        return false;
    }

    /** Starts the surface for the Display (web server + browser, or native window). */
    protected abstract void start(DartDisplay display);

    /**
     * Returns the display-level bridge for the given widget's display. Called from
     * {@code DartWidget.register()} for every control; also registers top-level shells with the display.
     */
    public static FlutterBridge of(DartWidget widget) {
        // A test/bench harness may inject a global bridge (FlutterBridge.set) that owns the comm;
        // every widget routes through it instead of the per-Display bridge.
        FlutterBridge injected = injected();
        if (widget instanceof DartControl) {
            DartControl dartControl = (DartControl) widget;
            Display display = dartControl._display();
            if (display != null) {
                DartDisplay dartDisplay = (DartDisplay) display.getImpl();
                if (widget instanceof DartShell) {
                    DartShell dartShell = (DartShell) widget;
                    dartDisplay.addShell((Shell) dartShell.getApi());
                    if (injected == null) {
                        DisplayBridge surface = dartDisplay.displayBridge;
                        boolean unsized = dartShell.parent == null
                                || (dartShell.bounds.width == 0 && dartShell.bounds.height == 0);
                        if (surface == null) {
                            // A harness that clears the bridge once the Display exists: nothing draws it.
                            if (dartShell.parent == null) dartShell.bounds = dartDisplay.bounds;
                            else if (unsized) dartShell.bounds = defaultBounds(dartDisplay.bounds, dartShell);
                        } else if (unsized) {
                            surface.sizeNewShell(dartShell);
                        }
                    }
                }
                if (injected != null) return injected;
                return dartDisplay.displayBridge;
            }
        }
        if (injected != null) return injected;
        return null;
    }

    /**
     * Shells still at the size {@link #sizeNewShell} gave them: the application has not set their
     * bounds. Display thread only.
     */
    private final java.util.Set<Shell> unsizedShells =
            java.util.Collections.newSetFromMap(new java.util.WeakHashMap<>());

    /**
     * Gives a new shell the application has not sized the size native SWT creates it at, and sends it
     * sized: a shell sent unsized is drawn at a placeholder size, which the client then reports back
     * as the shell's own. Before any client has reported, the monitor is a placeholder, so
     * {@link #resizeUnsizedShells} applies it again from the real one.
     */
    void sizeNewShell(DartShell shell) {
        shell.bounds = defaultBounds(forDisplay.bounds, shell);
        shell.laidOut = true;
        unsizedShells.add(shell.getApi());
    }

    /** Native SWT's default size on {@code monitor}: a top-level shell centered on it, a dialog where it is. */
    private static Rectangle defaultBounds(Rectangle monitor, DartShell shell) {
        Point size = newShellSize(monitor, shell);
        if (shell.parent != null) return new Rectangle(shell.bounds.x, shell.bounds.y, size.x, size.y);
        return new Rectangle(monitor.x + (monitor.width - size.x) / 2, monitor.y + (monitor.height - size.y) / 2,
                size.x, size.y);
    }

    /**
     * A shell made around the launcher's window has that window's size, which the launcher made the
     * size of its splash image: the image the workbench sets as the shell's background.
     */
    private static Point newShellSize(Rectangle monitor, DartShell shell) {
        org.eclipse.swt.graphics.Image image = shell.backgroundImage;
        if (image != null && !image.isDisposed() && NativeWindowShells.wraps(shell.getApi())) {
            Rectangle size = image.getBounds();
            return new Point(size.width, size.height);
        }
        return DisplayBridgePlatform.defaultShellSize(monitor, shell);
    }

    /** Whether {@code shell} still has the size it was created with, the application never having set one. */
    protected boolean isUnsized(Shell shell) {
        return unsizedShells.contains(shell);
    }

    /** The application set {@code control}'s bounds: if it is a shell, it is no longer unsized. */
    protected void noteBoundsSet(DartControl control) {
        if (!applyingClientBounds && control instanceof DartShell) unsizedShells.remove(((DartShell) control).getApi());
    }

    /** Re-applies the default size on the now real monitor ({@code display.bounds}) to the shells nobody has sized. */
    protected void resizeUnsizedShells(DartDisplay display) {
        applyClientBounds(() -> {
            for (Shell shell : new java.util.ArrayList<>(unsizedShells)) resizeUnsized(display, shell);
        });
    }

    private void resizeUnsized(DartDisplay display, Shell shell) {
        if (shell.isDisposed()) return;
        Rectangle sized = defaultBounds(display.bounds, (DartShell) shell.getImpl());
        if (!sized.equals(shell.getBounds())) shell.setBounds(sized);
    }

    /**
     * Registers a text handler on this Display's comm for the channel numbered {@code channel} of the
     * widget of type {@code type} numbered {@code id}. Used by widget-less surfaces (Dialog/MessageBox)
     * that have no bridge of their own but belong to a Display.
     */
    public void onChannel(int type, long id, int channel, java.util.function.Consumer<String> cb) {
        comm().on(type, id, channel, String.class, cb);
    }

    /** Removes a handler registered via {@link #onChannel}. */
    public void offChannel(int type, long id, int channel) {
        comm().remove(type, id, channel);
    }

    /** Sends {@code args} on a channel {@link #onChannel} names, the way back to the surface's client. */
    public void sendOnChannel(int type, long id, int channel, Object args) {
        try {
            serializeAndSend(type, id, channel, args);
        } catch (java.io.IOException e) {
            e.printStackTrace();
        }
    }

    /**
     * Wires the {@code Display/{id}/ClientReady} handler that fires when the Flutter client (browser
     * or native window) has rendered the Display: syncs the Display bounds to the reported viewport
     * size, completes {@link #clientReady}, pushes the swt.evolve properties and the first update.
     */
    protected void registerDisplayClientReady(DartDisplay display) {
        try (BootTrace.Span span = BootTrace.span("bridge.registerClientReady")) {
            long displayId = display.getApi().hashCode();
            relayoutWhenUiScaleSettles(display);
            // Queued ahead of everything else the client is sent: what it draws before its ClientReady,
            // a GC's paint included, is measured with these flags on this side.
            broadcastSwtEvolveProperties();
            registerClientReadyHandler(display, displayId);
            registerFocusRequestSeen(display);
        }
    }

    /**
     * The client received focus request {@code seq}. The channel is ordered, so every focus report
     * read before this was sent before the client knew of the request, and every one after it is
     * newer. Queued on the Display thread like those reports, so it lands between the same two.
     */
    private void registerFocusRequestSeen(DartDisplay display) {
        comm().on(0, 0, dev.equo.swt.WireTable.CHANNEL_SWT_EVOLVE_FOCUS_SEEN, java.util.Map.class, seen -> {
            Display api = display.getApi();
            Object seq = seen == null ? null : seen.get("seq");
            if (api == null || api.isDisposed() || !(seq instanceof Number))
                return;
            long answered = ((Number) seq).longValue();
            api.asyncExec(() -> {
                if (answered == focusRequestSeq) {
                    DartControl latest = unansweredFocusRequests.peekLast();
                    echoedUnreported = latest != clientReportedFocus ? latest : null;
                    unansweredFocusRequests.clear();
                }
            });
        });
    }

    /**
     * Lays the shells out again once the client has reported its monitor.
     *
     * <p>The widget tree is built before that report arrives, so anything that measured text on the
     * way up did so at a scale that has since changed — and a layout is computed once and kept. Text
     * is *painted* from the current scale, so type comes out the right size inside line boxes broken
     * for the old one: a paragraph that wraps early and leaves a gutter. Measured at
     * `swt.autoScale=150`: the first four extents of a wrapped paragraph came back at dpiScale
     * 1.3333, the zoom arrived four lines later, and every later extent read 0.8889 — correct, and
     * too late to affect where the lines had already been broken.
     */
    private void relayoutWhenUiScaleSettles(DartDisplay display) {
        dev.equo.swt.Config.addUiScaleListener(() -> {
            Display api = display.getApi();
            if (api == null || api.isDisposed()) return;
            try {
                api.asyncExec(() -> {
                    if (api.isDisposed()) return;
                    for (Shell shell : api.getShells()) {
                        if (shell.isDisposed()) continue;
                        // The menu strip is sized at the monitor's scale (Sizes.menuStripHeight).
                        if (shell.getImpl() instanceof DartDecorations)
                            ((DartDecorations) shell.getImpl()).getValue().markDirty(VDecorations.MENU_STRIP_HEIGHT);
                        shell.layout(true, true);
                        shell.redraw();
                    }
                });
            } catch (org.eclipse.swt.SWTException disposed) {
                // The display went away between the check and asyncExec.
            }
        });
    }

    /** The client reports received so far, counted on arrival; applying one waits for the Display thread. */
    private final java.util.concurrent.atomic.AtomicLong clientReportsReceived = new java.util.concurrent.atomic.AtomicLong();

    /** The arrival number of the client report being applied, or of the last one applied. */
    protected long reportBeingApplied;

    /** How many client reports had arrived by now: a later {@link #reportBeingApplied} arrived after this. */
    protected long clientReportsReceived() {
        return clientReportsReceived.get();
    }

    /** The viewport of the newest client report received, which may not be applied yet. */
    private volatile Rectangle newestReportedViewport;

    /** The size the window last reported, from the report being applied or a newer one; null before any. */
    protected Rectangle newestReportedViewport() {
        return newestReportedViewport;
    }

    @Override
    protected dev.equo.swt.ConfigFlags swtEvolveProperties() {
        return dev.equo.swt.Config.clientProperties(forDisplay != null ? forDisplay.systemAppearance : null);
    }

    private void registerClientReadyHandler(DartDisplay display, long displayId) {
        // Completing clientReady + pushing swt.evolve.properties on the first ClientReady is handled
        // by the shared FlutterBridge.onClientReady template; here we only do the Display-specific
        // work: sync Display bounds to the reported viewport and push the (first/next) update.
        onClientReady(dev.equo.swt.WireTable.TYPE_DISPLAY, displayId, ClientReadyPayload.class, (p, first) -> {
            if (p == null) return;
            display.clientPlatform = p.targetPlatform;
            display.systemAppearance.report(p.appearance);
            DisplayHelper.clientReady(display.getApi(), p.targetPlatform);
            if (p.targetPlatform != null) {
                // Display data is the Display thread's: written from the comm thread, it races the
                // Display's own writes to the same arrays.
                Display api = display.getApi();
                Runnable publish = () -> {
                    if (!api.isDisposed())
                        api.setData(ClientPlatform.DISPLAY_DATA_KEY, ClientPlatform.of(api));
                };
                if (api.getThread() == Thread.currentThread()) {
                    publish.run();
                } else {
                    try {
                        api.asyncExec(publish);
                    } catch (org.eclipse.swt.SWTException disposed) {
                        // The display went away between the check and asyncExec.
                    }
                }
            }
            // A client that reconnects reporting p.isFirst=true — a fresh Flutter instance re-established
            // the socket (e.g. a browser refresh) but is NOT the bridge's first ClientReady — needs the
            // swt.evolve properties re-pushed, or its theme/config init is lost on refresh.
            if (!first && p.isFirst) broadcastSwtEvolveProperties();

            // A reconnecting client (e.g. a browser refresh re-establishing the socket and re-sending
            // ClientReady) cancels any pending tab-close — see the browser surface's onDisplayClientReady.
            onDisplayClientReady(first);

            newestReportedViewport = new Rectangle(0, 0, p.width, p.height);
            long received = clientReportsReceived.incrementAndGet();
            Display api = display.getApi();
            Runnable apply = () -> {
                BootTrace.Span span = first ? BootTrace.span("clientReady applied on the UI thread") : null;
                try {
                    reportBeingApplied = received;
                    // A refreshed page draws every shell from the bounds held here, so no report it sends is stale.
                    if (!first && p.isFirst) repositionedShells.clear();
                    display.applyClientTouchEnabled(p.touchEnabled);
                    int uiZoomBefore = dev.equo.swt.Config.publishedUiZoom(), drawnZoomBefore = dev.equo.swt.Config.uiZoom();
                    display.applyClientDeviceZoom(p.zoom);
                    // After applyClientDeviceZoom, not before: the scale it publishes is the UI zoom over
                    // this one, and the UI zoom is what that call just derived.
                    dev.equo.swt.Config.setClientDeviceZoom(p.zoom);
                    // The client reports the monitor's zoom; swt.autoScale turns that into the zoom the UI
                    // is drawn at, and only this side knows the result. Hand it back whenever it moves, or
                    // the render layer keeps drawing at the monitor's zoom while SWT measures at this one.
                    if (dev.equo.swt.Config.publishedUiZoom() != uiZoomBefore) {
                        broadcastSwtEvolveProperties();
                    }
                    if (dev.equo.swt.Config.uiZoom() != drawnZoomBefore) dev.equo.swt.FlutterBridge.showAtNewZoom(api);
                    display.applyClientLocale(p.locale);
                    applyClientInsetTop(p.insetTop);
                    boolean changed = applyClientViewport(display,
                            new Rectangle(0, 0, p.width, p.height), monitorOf(p), p.isFirst);
                    // Only for a client that holds nothing (first ClientReady, or a page refresh): a
                    // viewport change resizes shells, which travel on their own; the Display has no bounds.
                    if (first || p.isFirst) {
                        // A refreshed page holds none of the GC renders it is about to be sent the refs of.
                        if (!first) dev.equo.swt.RenderCopies.restore(api);
                        displaySent.forget();
                        displayPopupsSent.forget();
                        sendDisplayUpdate(display);
                    }
                } finally {
                    if (span != null) {
                        span.close();
                        BootTrace.freeze();
                    }
                }
            };
            // applyClientViewport touches shells (setBounds/layout) so it must run on the Display thread.
            // In production this handler runs on the comm (WebSocket) thread: a syncExec would block it
            // until the Display thread services the runnable, but the idle E4 workbench parks the Display
            // thread inside the native event pump, so it would block forever (a leaked comm thread, and
            // the shell never sized to the viewport). Post async instead — the buffered pre-connect
            // Display state has already given Flutter its first frame, so the loop is live and drains it
            // promptly. When ALREADY on the Display thread (unit tests drive ClientReady inline), run it
            // synchronously so the resize is observable immediately.
            if (api.getThread() == Thread.currentThread()) apply.run();
            else if (first || p.isFirst) api.asyncExec(apply);
            // A window dragged faster than it is laid out is laid out at the size it has reached.
            else if (pendingViewport.getAndSet(apply) == null) api.asyncExec(() -> {
                Runnable latest = pendingViewport.getAndSet(null);
                if (latest != null) latest.run();
            });
        });
    }

    /** The newest resize report waiting for the Display thread; a report replaces the one it overtook. */
    private final java.util.concurrent.atomic.AtomicReference<Runnable> pendingViewport =
            new java.util.concurrent.atomic.AtomicReference<>();

    public void writeClipboardText(String text) {
        writeSystemClipboardText(text);
    }

    /** The JVM's own clipboard, for a Display with no bridge of its own (a test harness injects one). */
    public static void writeSystemClipboardText(String text) {
        try {
            SystemClipboard.write(text);
        } catch (LinkageError noDesktopModule) {
        }
    }

    /** Null when there is no text or it cannot be read. */
    public String readClipboardText() {
        try {
            return SystemClipboard.read();
        } catch (LinkageError noDesktopModule) {
            return null;
        }
    }

    /**
     * Wires the top-level key channel for the whole-tree model. Flutter captures every keystroke
     * once at the Display root (see {@code display_evolve.dart}) and posts it here; we route it to
     * the currently focused control so it flows through the normal SWT dispatch: the Display filter
     * chain (e.g. Eclipse's command key bindings, installed via {@code Display.addFilter(SWT.KeyDown,
     * …)}) and then the focused control's own KeyDown/KeyUp listeners. This is the single generic
     * path that replaces the per-control forwarders while a Display is rendered.
     *
     * <p>A key arriving here was forwarded by nothing else — the client suppresses this channel for
     * exactly the keystrokes a focused editor forwards on its own (see {@code key_forwarding.dart})
     * — so every arrival is dispatched, whatever the focused control's type.
     */
    protected void registerDisplayKeyEvents(DartDisplay display) {
        long displayId = display.getApi().hashCode();
        comm().on(dev.equo.swt.WireTable.TYPE_DISPLAY, displayId, dev.equo.swt.WireTable.CHANNEL_KEY_KEY_DOWN, Event.class,
                ev -> routeKeyToFocused(display, org.eclipse.swt.SWT.KeyDown, ev));
        comm().on(dev.equo.swt.WireTable.TYPE_DISPLAY, displayId, dev.equo.swt.WireTable.CHANNEL_KEY_KEY_UP, Event.class,
                ev -> routeKeyToFocused(display, org.eclipse.swt.SWT.KeyUp, ev));
        // The Menu key has no SWT key code: natively it reaches the control as a context-menu
        // request, never as a KeyDown.
        comm().on(dev.equo.swt.WireTable.TYPE_DISPLAY, displayId, dev.equo.swt.WireTable.CHANNEL_MENU_KEY, Event.class, ev -> {
            Display api = display.getApi();
            if (api == null || api.isDisposed())
                return;
            api.asyncExec(() -> {
                if (api.isDisposed())
                    return;
                Control focus = api.getFocusControl();
                if (focus != null && !focus.isDisposed() && focus.getImpl() instanceof DartControl)
                    ControlHelper.showMenuFromKeyboard((DartControl) focus.getImpl());
            });
        });
    }

    /**
     * Wires full screen between the main shell and its host window. {@code WinFullScreen} /
     * {@code WinExitFullScreen} are requests from the client-drawn window controls (the macOS green
     * traffic light) and drive the window through the main shell's {@code setFullScreen}.
     * {@code WinDidEnterFullScreen} / {@code WinDidExitFullScreen} report a change the window made on
     * its own (the OS, accessibility tools), which only updates the shell. Either way the client is told
     * the resulting state, so its controls follow.
     */
    protected void registerDisplayFullScreen(DartDisplay display) {
        long id = display.getApi().hashCode();
        int type = dev.equo.swt.WireTable.TYPE_DISPLAY;
        comm().on(type, id, dev.equo.swt.WireTable.CHANNEL_WIN_FULL_SCREEN, String.class,
                s -> onMainShellFullScreen(display, true, false));
        comm().on(type, id, dev.equo.swt.WireTable.CHANNEL_WIN_EXIT_FULL_SCREEN, String.class,
                s -> onMainShellFullScreen(display, false, false));
        comm().on(type, id, dev.equo.swt.WireTable.CHANNEL_WIN_DID_ENTER_FULL_SCREEN, String.class,
                s -> onMainShellFullScreen(display, true, true));
        comm().on(type, id, dev.equo.swt.WireTable.CHANNEL_WIN_DID_EXIT_FULL_SCREEN, String.class,
                s -> onMainShellFullScreen(display, false, true));
    }

    private void onMainShellFullScreen(DartDisplay display, boolean fullScreen, boolean fromWindow) {
        Display api = display.getApi();
        if (api == null || api.isDisposed())
            return;
        api.asyncExec(() -> {
            if (fromWindow)
                reportedWindowFullScreen = fullScreen;
            Shell shell = mainShell(display);
            if (shell == null || shell.isDisposed())
                return;
            if (fromWindow)
                applyClientBounds(() -> shell.setFullScreen(fullScreen));
            else
                shell.setFullScreen(fullScreen);
            publishFullScreen(display);
        });
    }

    /** The full-screen state the host window last reported on its own, or {@code null} before any. */
    private Boolean reportedWindowFullScreen;

    /** The full-screen state last sent to the client, so a repeat is not re-sent. */
    private Boolean publishedFullScreen;

    /**
     * Whether the host window is in full screen right now, or {@code null} when this surface cannot
     * ask it. The base answer is the last state the window reported through the client.
     */
    protected Boolean hostWindowFullScreen() {
        return reportedWindowFullScreen;
    }

    /** Tells the client whether the main shell is in full screen, when that changed. */
    protected void publishFullScreen(DartDisplay display) {
        if (display == null || display.getApi() == null || display.getApi().isDisposed())
            return;
        Shell shell = mainShell(display);
        if (shell == null || shell.isDisposed())
            return;
        boolean fullScreen = shell.getFullScreen();
        if (publishedFullScreen != null && publishedFullScreen == fullScreen)
            return;
        publishedFullScreen = fullScreen;
        sendDisplayGate(display, dev.equo.swt.WireTable.CHANNEL_WIN_FULL_SCREEN_STATE, "fullScreen", fullScreen);
    }

    private void routeKeyToFocused(DartDisplay display, int type, Event ev) {
        Display api = display.getApi();
        if (api == null || api.isDisposed())
            return;
        if (ClientPlatform.isMac(api))
            ControlHelper.applyClientModifier(ev);
        ControlHelper.applyControlCharacter(ev);
        // Arrives on the comm thread; hop to the Display thread like every other inbound event.
        api.asyncExec(() -> {
            if (api.isDisposed())
                return;
            // A release while a pop-up is open goes to no control, as natively, where the pop-up's keyboard
            // grab takes it. The pop-up is open here from the setVisible that asked for it, so a release
            // that overtakes the client's menu is not delivered either; the client reports the menu
            // hidden before the release of the key that closed it, which then reaches the control.
            if (type == org.eclipse.swt.SWT.KeyUp && popupOpen(display))
                return;
            // A shown pop-up owns the keyboard, as natively: Escape takes it down and goes no further.
            // The key comes here when the client's menu has not taken the focus yet, the gesture that
            // opened it having been answered before the menu was built.
            boolean closedPopup = type == org.eclipse.swt.SWT.KeyDown && ev.keyCode == org.eclipse.swt.SWT.ESC
                    && closeShownPopup(display);
            Control focus = api.getFocusControl();
            boolean dartFocus = focus != null && !focus.isDisposed() && focus.getImpl() instanceof DartControl;
            if (ControlHelper.capturedKey(api, type, ev)) {
                // The focus control's client holds the keystroke for a verdict it would otherwise get below.
                if (dartFocus && type == org.eclipse.swt.SWT.KeyDown && focus.isListening(org.eclipse.swt.SWT.KeyDown)
                        && !ControlHelper.isModifierKey(ev.keyCode))
                    dev.equo.swt.FlutterBridge.send((DartControl) focus.getImpl(), dev.equo.swt.WireTable.CHANNEL_KEY_VERDICT,
                            dev.equo.swt.Java8.map("doit", false));
                return;
            }
            if (!dartFocus)
                return;
            DartControl dc = (DartControl) focus.getImpl();
            if (type == org.eclipse.swt.SWT.KeyDown) {
                boolean vetoable = focus.isListening(org.eclipse.swt.SWT.KeyDown);
                ControlHelper.RoutedKey routed;
                keyDownsDispatching++;
                try {
                    routed = closedPopup ? null : ControlHelper.routeKeyDown(dc, ev);
                } finally {
                    keyDownsDispatching--;
                }
                DartControl moved = focusAfterKey;
                focusAfterKey = null;
                if (moved != null && moved == focused)
                    requestClientFocus(moved, true);
                // A modifier press edits nothing, so the client holds no proposal for it to answer.
                if (vetoable && !ControlHelper.isModifierKey(ev.keyCode)) {
                    dev.equo.swt.FlutterBridge.send(dc, dev.equo.swt.WireTable.CHANNEL_KEY_VERDICT,
                            dev.equo.swt.Java8.map("doit", routed != null && routed.delivered && routed.keyDoit));
                }
                // The client traverses at Display level, so the verdict goes there, not to the control.
                if (ControlHelper.isGatedTraversal(ev)) {
                    sendDisplayGate(display, dev.equo.swt.WireTable.CHANNEL_TRAVERSE_VERDICT, "doit", routed != null && routed.traverseDoit);
                }
            } else {
                ControlHelper.routeKeyUp(dc, ev);
            }
        });
    }

    /** Whether a pop-up menu is open, or asked to open: from setVisible(true) until it is hidden. */
    private static boolean popupOpen(DartDisplay display) {
        Menu[] popups = display.popups;
        if (popups == null)
            return false;
        for (Menu menu : popups) {
            if (menu != null && !menu.isDisposed())
                return true;
        }
        return false;
    }

    /** Takes down the pop-up shown last, as the client does when Escape reaches its menu; false if none is shown. */
    private static boolean closeShownPopup(DartDisplay display) {
        Menu[] popups = display.popups;
        if (popups == null)
            return false;
        for (int i = popups.length - 1; i >= 0; i--) {
            Menu menu = popups[i];
            if (menu != null && !menu.isDisposed() && display.isPopupAlreadyShown(menu)) {
                MenuHelper.onClientHid((DartMenu) menu.getImpl(), new Event());
                return true;
            }
        }
        return false;
    }

    /**
     * Hook fired on every {@code Display/{id}/ClientReady}, before the viewport sync. No-op here; the
     * web surface overrides it to cancel a deferred tab-close when a refreshed client reconnects.
     * {@code first} is whether this was the first (bridge-completing) ClientReady.
     */
    protected void onDisplayClientReady(boolean first) {}

    /** The reported monitor rectangle (origin 0,0), or {@code null} when the client didn't report one. */
    private static Rectangle monitorOf(ClientReadyPayload p) {
        return (p.displayWidth > 0 && p.displayHeight > 0)
                ? new Rectangle(0, 0, p.displayWidth, p.displayHeight)
                : null;
    }

    /** The chrome the client draws above the app content, as it reports it. Only a surface whose
     *  window has its own screen position needs it. */
    protected void applyClientInsetTop(int insetTop) {
    }

    /**
     * Apply a client-reported geometry. Web surface (the default here): the browser viewport
     * <em>is</em> the Display, so sync {@code display.bounds} to the viewport and slave the
     * display-tracking main shell(s) to it (the reported {@code monitor} is ignored — on web the
     * viewport is the monitor). The shell resize is flagged (see {@link #applyingClientBounds}) so it
     * is not echoed back to the window. Returns whether anything changed — a no-op repeat must not
     * re-push, or it would feed the resize loop. The desktop surface overrides this (there the Display
     * is the {@code monitor}, governed independently of the window — see {@code DeskDisplayBridge}).
     */
    protected boolean applyClientViewport(DartDisplay display, Rectangle viewport, Rectangle monitor, boolean isFirst) {
        if (!isFirst && display.bounds.equals(viewport)) {
            return false; // idempotent: same viewport as before — no churn, no echo
        }
        java.util.Map<Shell, Rectangle> placedOnDefault = clientViewportApplied ? null : shellBounds(display);
        Rectangle defaultBounds = display.bounds;
        boolean firstReport = !clientViewportApplied;
        clientViewportApplied = true;
        display.bounds = viewport;
        if (firstReport) resizeUnsizedShells(display);
        applyClientBounds(() -> resizeMainShells(display, viewport));
        if (placedOnDefault != null) repositionShells(display, placedOnDefault, defaultBounds);
        return true;
    }

    private static java.util.Map<Shell, Rectangle> shellBounds(DartDisplay display) {
        java.util.Map<Shell, Rectangle> bounds = new java.util.LinkedHashMap<>();
        for (Shell shell : display._shells()) {
            if (shell != null && !shell.isDisposed()) bounds.put(shell, shell.getBounds());
        }
        return bounds;
    }

    /**
     * Moves the shells placed before any client reported its viewport, so against the Display's default
     * bounds. A shell centered on its reference is centered on that reference's new bounds: the
     * reference is its parent shell, or the Display when there is none or nothing has sized the
     * parent. Any other shell keeps its position, moved only as far as needed to stay inside the
     * viewport. A shell placed outside its reference is left alone.
     */
    private void repositionShells(DartDisplay display, java.util.Map<Shell, Rectangle> placed, Rectangle defaultBounds) {
        Shell main = mainShell(display);
        Rectangle viewport = display.bounds;
        for (java.util.Map.Entry<Shell, Rectangle> entry : placed.entrySet()) {
            Shell shell = entry.getKey();
            if (shell.isDisposed() || shell == main || shellWindows.containsKey(shell)) continue;
            Rectangle at = entry.getValue();
            Shell parent = shell.getParent() instanceof Shell ? (Shell) shell.getParent() : null;
            boolean inParent = parent != null && !parent.isDisposed() && placed.containsKey(parent)
                    && !isUnsized(parent);
            Rectangle before = inParent ? placed.get(parent) : defaultBounds;
            Rectangle after = inParent ? parent.getBounds() : viewport;
            if (before.equals(after) || !before.contains(at.x, at.y)) continue;
            int x = inside(recentered(at.x, at.width, before.x, before.width, after.x, after.width),
                    at.width, viewport.x, viewport.width);
            int y = inside(recentered(at.y, at.height, before.y, before.height, after.y, after.height),
                    at.height, viewport.y, viewport.height);
            if (x == at.x && y == at.y) continue;
            boolean unsized = isUnsized(shell);
            shell.setLocation(x, y);
            // Placing it on the viewport is not the application sizing it.
            if (unsized) unsizedShells.add(shell);
            // The client draws only shown shells, so only those can have been drawn from the old position.
            if (shell.getVisible()) repositionedShells.add(shell);
        }
    }

    /**
     * Whether the position in a client's report of {@code shell}'s bounds is to be ignored: the report
     * it makes once it has first drawn a shell {@link #repositionShells} moved, which it may have drawn
     * from the position before the move. Its size still applies.
     */
    public boolean ignoresClientPosition(Shell shell, int detail) {
        return detail == INITIAL_CLIENT_BOUNDS && repositionedShells.remove(shell);
    }

    /** {@code pos} on one axis: centered in {@code [newStart, newStart+newLength)} when it was centered
     *  in {@code [start, start+length)}, unchanged otherwise. */
    private static int recentered(int pos, int size, int start, int length, int newStart, int newLength) {
        int lead = pos - start;
        int trail = start + length - pos - size;
        return Math.abs(lead - trail) <= CENTERING_SLACK ? newStart + (newLength - size) / 2 : pos;
    }

    /** {@code pos} moved only as far as needed for {@code size} to fit in {@code [min, min+span)}. */
    private static int inside(int pos, int size, int min, int span) {
        return Math.max(min, Math.min(pos, min + span - size));
    }

    /**
     * Runs {@code apply} (which resizes shells) with the window-echo suppressed. SWT's
     * {@code setBounds} leaves full screen, which is right for an application call but not for
     * geometry the window reports, so the main shell keeps the full-screen state the window is in.
     */
    protected void applyClientBounds(Runnable apply) {
        boolean previous = applyingClientBounds;
        Shell main = previous || forDisplay == null ? null : mainShell(forDisplay);
        boolean wasFullScreen = main != null && !main.isDisposed() && main.getFullScreen();
        applyingClientBounds = true;
        try {
            apply.run();
            if (main != null && !main.isDisposed()) {
                Boolean host = hostWindowFullScreen();
                boolean fullScreen = host != null ? host : wasFullScreen;
                if (main.getFullScreen() != fullScreen)
                    main.setFullScreen(fullScreen);
            }
        } finally {
            applyingClientBounds = previous;
        }
        if (main != null)
            publishFullScreen(forDisplay);
    }

    /**
     * The Display's entry in the shared dirty set. Equal by (bridge, display) so repeated
     * enrolments of the same Display collapse to one entry, which is what lets several state
     * changes in a turn produce one frame once these stop being flushed on the spot.
     */
    private static final class DisplayFlush implements FlutterBridge.DirtyState {

        private final DisplayBridge bridge;
        private final DartDisplay display;

        DisplayFlush(DisplayBridge bridge, DartDisplay display) {
            this.bridge = bridge;
            this.display = display;
        }

        @Override
        public boolean equals(Object o) {
            if (this == o) return true;
            if (!(o instanceof DisplayFlush)) return false;
            DisplayFlush other = (DisplayFlush) o;
            return bridge == other.bridge && display == other.display;
        }

        @Override
        public int hashCode() {
            return System.identityHashCode(bridge) * 31 + System.identityHashCode(display);
        }

        @Override
        public boolean isStale() {
            Display api = display.getApi();
            return api == null || api.isDisposed();
        }

        @Override
        public void flush() {
            bridge.pushDisplayState(display);
        }
    }

    /**
     * Marks the Display as having state to send, then sends it.
     *
     * <p>The immediate flush keeps every caller's timing exactly as it was; the enrolment is the
     * point, putting the Display in the same dirty set as everything else so it inherits the
     * per-property delivery being built there rather than needing its own copy of it. Dropping the
     * flush is what later lets a turn's worth of changes coalesce into one frame — a separate
     * change, because it moves when a client learns, and some callers push and then block.
     */
    public void sendDisplayUpdate(DartDisplay display) {
        FlutterBridge.dirty(new DisplayFlush(this, display));
        FlutterBridge.flushDirtyStates();
    }

    void pushDisplayState(DartDisplay display) {
        // NOTE: no `clientReady` gate here. A Display update produced before the Flutter client has
        // connected (e.g. the E4 workbench shows its top-level Shell during startup, long before the
        // native window's Flutter engine connects) must still be serialized and sent — the comm layer
        // BUFFERS pre-connect frames and flushes them on connect (AbstractBinaryCommService). Skipping
        // it here left the client with no shells until a post-connect re-push, but that re-push runs on
        // the comm thread and needs the UI thread, which the idle E4 workbench traps inside the native
        // event pump — so the window stayed blank. Buffering the pre-connect state avoids that race and
        // gives Flutter content the moment it connects (which also keeps its runloop live).
        try {
            // Before the value is built: what it names as windowed has to be the windows that exist.
            java.util.Set<Shell> leftOwnWindow = syncShellWindows();
            // Before the Display's own record names one of them as its main shell.
            emptyRecordsOfClosedWindows();
            VDisplay vd = VDisplay.of(display);
            vd.activeShellId = publishedActiveShell = activeShellId();
            vd.mainShellId = publishedMainShell = mainShellId(display);
            vd.windowedShellIds = windowedShellIds();
            forgetPopupsNoLongerShown(vd);
            vd.focusHolderId = liveId(focusHolderSent = focused);
            VShellPopups popups = new VShellPopups();
            popups.shellId = vd.id;
            popups.popups = vd.popups;
            FlutterBridge.writeTape(comm(), tape -> {
                tape.describeHolder("Display", vd.id, VDisplay.WIRE_KEYS, vd::writeWire, displaySent);
                tape.describeHolder("DisplayPopups", vd.id, VShellPopups.WIRE_KEYS, popups::writeWire, displayPopupsSent);
            });
            syncWindowShells();
            syncShellPopups();
            syncDisplayWindow(display, leftOwnWindow);
            FlutterBridge.displayBootstrapped = true;
        } catch (Exception e) {
            e.printStackTrace();
        }
    }

    /** What the client was last told by the Display's record and by its popups' record. */
    private final dev.equo.swt.Serializer.HolderSent displaySent = new dev.equo.swt.Serializer.HolderSent();
    private final dev.equo.swt.Serializer.HolderSent displayPopupsSent = new dev.equo.swt.Serializer.HolderSent();

    /** The popups and tooltips the last Display update listed: the ones on screen. */
    private final java.util.Set<Widget> publishedPopups =
            java.util.Collections.newSetFromMap(new java.util.IdentityHashMap<>());

    /**
     * The Display lists a popup or tooltip only while it is shown, and the client lets go of one the
     * moment it is no longer listed, with everything under it, unless a control it holds names it as
     * its menu. One that was only hidden is still alive here, so what it was sent is forgotten too,
     * or showing it again would name it to a client that no longer holds it.
     */
    private void forgetPopupsNoLongerShown(VDisplay vd) {
        java.util.Set<Widget> shown = java.util.Collections.newSetFromMap(new java.util.IdentityHashMap<>());
        if (vd.popups != null) java.util.Collections.addAll(shown, vd.popups);
        if (vd.tooltips != null) java.util.Collections.addAll(shown, vd.tooltips);
        int connection = comm() == null ? 0 : comm().connectionId();
        synchronized (publishedPopups) {
            for (Widget gone : publishedPopups) {
                if (!shown.contains(gone) && !gone.isDisposed() && !heldByItsControl(gone, connection)) {
                    forgetSubtree(gone, heldByNothingElse(gone));
                }
            }
            publishedPopups.clear();
            publishedPopups.addAll(shown);
        }
    }

    /**
     * Whether the client holds {@code popup} as the menu of a control it holds, which keeps it, and
     * everything under it, when the Display stops listing it. A control whose menu changed since it
     * was last sent may still name another one there.
     */
    private static boolean heldByItsControl(Widget popup, int connection) {
        if (!(popup instanceof Menu) || !(popup.getImpl() instanceof DartMenu)) return false;
        Control owner = ((DartMenu) popup.getImpl()).ownerControl;
        if (owner == null || owner.isDisposed() || !(owner.getImpl() instanceof DartControl)) return false;
        DartControl control = (DartControl) owner.getImpl();
        VControl value = control.getValue();
        return control.menu == popup && value != null && value.sentSeq(connection) != 0
                && !value.changedKeys().contains(VControl.MENU);
    }

    /** Whether only the Display's list held {@code popup} on the client: a menu no control or item names. */
    private static boolean heldByNothingElse(Widget popup) {
        if (!(popup.getImpl() instanceof DartMenu)) return false;
        DartMenu menu = (DartMenu) popup.getImpl();
        return menu.ownerControl == null && menu.cascade == null;
    }

    /**
     * Forgets what was sent of {@code widget} and of what hangs under it: a menu's items and their
     * cascades. A subtree the client {@code letGo} of is not sent what changed in it either: it is
     * described whole the next time it is named.
     */
    private static void forgetSubtree(Widget widget, boolean letGo) {
        if (widget.getImpl() instanceof DartWidget) {
            DartWidget impl = (DartWidget) widget.getImpl();
            dev.equo.swt.Serializer.forgetDelivery(impl.getValue());
            if (letGo) FlutterBridge.letGo(impl);
        }
        if (widget instanceof Menu) {
            for (MenuItem item : ((Menu) widget).getItems()) {
                forgetSubtree(item, letGo);
            }
        } else if (widget instanceof MenuItem) {
            Menu cascade = ((MenuItem) widget).getMenu();
            if (cascade != null && !cascade.isDisposed()) forgetSubtree(cascade, letGo);
        }
    }

    /** Brings the Display's own window in line with the shell now drawn in it. Nothing to do on a
     *  surface whose Display window is not one the bridge controls.
     *
     *  @param leftOwnWindow the live shells whose own window this pass closed */
    protected void syncDisplayWindow(DartDisplay display, java.util.Set<Shell> leftOwnWindow) {
    }

    /** Slave the main shell to {@code viewport} (wrapped by the caller in {@link #applyClientBounds}
     *  so the setBounds isn't echoed to the window). Slaved regardless of origin — the Eclipse
     *  workbench opens non-origin, which an earlier atOrigin-only guard skipped. Only touch it when
     *  the geometry differs, so a no-op repeat doesn't feed the resize loop. */
    protected void resizeMainShells(DartDisplay display, Rectangle viewport) {
        Shell shell = mainShell(display);
        if (shell == null || shell.isDisposed()) {
            return;
        }
        Rectangle shellBounds = shell.getBounds();
        int x = keepsMainShellOrigin() && shellBounds != null ? shellBounds.x : 0;
        int y = keepsMainShellOrigin() && shellBounds != null ? shellBounds.y : 0;
        boolean matchesViewport =
                shellBounds != null
                        && shellBounds.width == viewport.width
                        && shellBounds.height == viewport.height;
        if (!matchesViewport) {
            shell.setBounds(x, y, viewport.width, viewport.height);
        }
    }

    /** The top-level, display-tracking shell that drives (and is slaved to) the viewport, or null.
     *  Prefers a shell laid out with the e4 main window's layout, then the first visible trackable
     *  shell, then the first trackable one. Visibility outranks construction order because a pre-e4
     *  workbench creates a top-level shell it never shows ahead of its window.
     *
     *  <p>A hidden holder yields the window to a visible window-eligible top-level, which keeps it
     *  until it is hidden itself, or else to the dialog over it the surface lends the window to
     *  ({@link #dialogLentTheWindow}). */
    protected Shell mainShell(DartDisplay display) {
        if (displayWindowTaker != null) {
            if (!displayWindowTaker.isDisposed() && displayWindowTaker.getVisible()) {
                return displayWindowTaker;
            }
            displayWindowTaker = null;
        }
        Shell holder = shellHoldingDisplayWindow(display);
        if (holder != null && holder.getVisible()) {
            return holder;
        }
        for (Shell shell : trackableShells(display)) {
            if (shell.getVisible() && windowEligible(shell)) {
                displayWindowTaker = shell;
                return shell;
            }
        }
        Shell lent = holder != null ? dialogLentTheWindow(display, holder) : null;
        return lent != null ? lent : holder;
    }

    /** The visible dialog over the hidden {@code holder} drawn in the Display's window in its place,
     *  or null. None here: in the page the main shell is stretched to the viewport, a dialog is not. */
    protected Shell dialogLentTheWindow(DartDisplay display, Shell holder) {
        return null;
    }

    /** The shell that took the Display's window from a hidden holder, while it is still visible. */
    private Shell displayWindowTaker;

    private java.util.List<Shell> trackableShells(DartDisplay display) {
        java.util.List<Shell> trackable = new java.util.ArrayList<>();
        for (Shell shell : display._shells()) {
            if (shell != null && !shell.isDisposed() && shouldTrackDisplayBounds(shell)) {
                trackable.add(shell);
            }
        }
        return trackable;
    }

    private Shell shellHoldingDisplayWindow(DartDisplay display) {
        Shell firstVisible = null;
        Shell firstTrackable = null;
        for (Shell shell : trackableShells(display)) {
            // A shell already hosted in a window of its own drives that window, never this one.
            // Asked as a fact rather than through the policy, which would ask back who is main.
            if (shellWindows.containsKey(shell)) {
                continue;
            }
            if (dev.equo.swt.Config.isMainShellLayout(shell.getLayout())) {
                return shell;
            }
            if (firstVisible == null && shell.getVisible()) {
                firstVisible = shell;
            }
            if (firstTrackable == null) {
                firstTrackable = shell;
            }
        }
        return firstVisible != null ? firstVisible : firstTrackable;
    }

    /** Whether {@code shell} is the one {@link #mainShell} returns — the single shell that drives
     *  (and is slaved to) the native/host window. */
    protected boolean isMainShell(DartDisplay display, Shell shell) {
        return shell != null && !shell.isDisposed() && shell == mainShell(display);
    }

    @Override
    public Boolean hostsAsMainShell(Shell shell) {
        return forDisplay != null && isMainShell(forDisplay, shell);
    }

    @Override
    public boolean rootsAWindow(Object shell) {
        if (!(shell instanceof Shell)) return false;
        Shell s = (Shell) shell;
        return hostsAsMainShell(s) || isShellWindowed(s);
    }

    private static final int MODAL_MASK = SWT.PRIMARY_MODAL | SWT.APPLICATION_MODAL | SWT.SYSTEM_MODAL;

    /**
     * Activates the window under a dragging pointer when it is one drawn inside this one.
     *
     * <p>The workbench resolves a drop by asking its windows in the order they were last activated,
     * which on a desktop is the order they are stacked in. A window drawn inside this one stays in
     * front of the main shell whatever was activated last, so a drag that started in the main shell
     * was resolved against it even over a window drawn on top, and nothing could be dropped there.
     * Activating the window the pointer is over keeps that order the order the user sees.
     */
    public void activateInlineWindowAt(Point point) {
        DartDisplay display = forDisplay;
        if (display == null || point == null)
            return;
        Shell[] shells = display.shellsInDrawOrder();
        // The drag started in the active shell; a pane of another window is not stacked over it.
        Object window = windowOf(display.getActiveShell());
        // Drawn in this order, so the last one containing the point is the one in front.
        for (int i = shells.length - 1; i >= 0; i--) {
            Shell shell = shells[i];
            if (shell.isDisposed() || !shell.isVisible() || isMainShell(display, shell)
                    || shellWindows.containsKey(shell) || windowOf(shell) != window)
                continue;
            int style = shell.getStyle();
            boolean titled = (style & SWT.NO_TRIM) == 0 && (style & (SWT.TITLE | SWT.CLOSE)) != 0;
            if (!titled || (style & SWT.ON_TOP) != 0 || (style & MODAL_MASK) != 0)
                continue;
            if (!shell.getBounds().contains(point))
                continue;
            if (display.getActiveShell() != shell)
                shell.setActive();
            return;
        }
    }

    /** {@link #mainShell} as the client sees it: its id, or 0 when it is not among the shells
     *  {@link VDisplay#of} sends (only visible shells are serialized, so an invisible one would
     *  name a shell the client does not have). */
    private long mainShellId(DartDisplay display) {
        Shell shell = mainShell(display);
        return (shell != null && !shell.isDisposed() && shell.getVisible()) ? shell.hashCode() : 0;
    }

    protected boolean shouldTrackDisplayBounds(Shell shell) {
        if (shell.getParent() != null) {
            return false;
        }
        // The launcher's splash is on screen in its own window; it is never the application's main shell.
        if (NativeWindowShells.drawnByItsOwnWindow(shell)) {
            return false;
        }
        String text = shell.getText();
        if (text != null && text.contains("limbo")) {
            return false;
        }
        int style = shell.getStyle();
        int modalMask = org.eclipse.swt.SWT.PRIMARY_MODAL
                | org.eclipse.swt.SWT.APPLICATION_MODAL
                | org.eclipse.swt.SWT.SYSTEM_MODAL;
        if ((style & modalMask) != 0) {
            return false;
        }
        if ((style & org.eclipse.swt.SWT.TOOL) != 0) {
            return false;
        }
        // Plain browser only: a lone shell with no resize trim (e.g. a fixed-size login/splash
        // screen) isn't meant to track the browser viewport -- it renders at its own declared
        // size via the floating shell chrome instead of being stretched to fill the page.
        // Desktop and the Chromium standalone surface always have a real OS/CEF window framing
        // the app, so every shell there still fills it regardless of trim.
        if (!ConfigFlags.isDesktopMode() && !ConfigFlags.isChromiumMode()
                && (style & org.eclipse.swt.SWT.RESIZE) == 0) {
            return false;
        }
        return true;
    }

    // ---- shells hosted in a window of their own (see WindowPolicy) --------------------------------

    /** Whether this surface can host a shell in a window of its own. */
    protected boolean supportsShellWindows() {
        return false;
    }

    /**
     * Whether a window opened now would have a client to draw it. Asked again on every sync, so a
     * shell that has to wait gets its window on the first sync after this turns true.
     */
    protected boolean shellWindowsCanOpen() {
        return true;
    }

    /** Creates the window hosting {@code shell}, or null when the surface could not. */
    protected ShellWindow createShellWindow(Shell shell) {
        return null;
    }

    /** Keeps the owner of {@code shell}'s window in line with where its parent is drawn now. */
    protected void refreshShellWindowOwner(Shell shell, ShellWindow window) {
    }

    /** Whether {@code shell} is one {@link WindowPolicy} puts in a window of its own. */
    protected boolean ownsWindow(Shell shell) {
        if (forDisplay != null && DialogPresentation.drawnInParent(shell, mainShell(forDisplay))) return false;
        return windowEligible(shell) && !isMainShell(forDisplay, shell);
    }

    /** Whether {@code shell} may have a window of its own, whichever shell is the main one. Asks
     *  nothing of {@link #mainShell}, which calls it. */
    protected boolean windowEligible(Shell shell) {
        return !lostWindows.contains(shell) && WindowPolicy.ownsWindow(shell, false);
    }

    /** The window {@code control}'s shell has of its own, or null when it is drawn inside another. */
    protected ShellWindow shellWindowFor(DartControl control) {
        if (!(control instanceof DartShell)) return null;
        return shellWindows.get((Shell) ((DartShell) control).getApi());
    }

    /** Test seam: the shells currently hosted in a window of their own, in open order. */
    protected java.util.Set<Shell> windowedShells() {
        return java.util.Collections.unmodifiableSet(shellWindows.keySet());
    }

    /**
     * Brings the set of open windows in line with what the policy now says, opening one for every
     * eligible visible shell and closing the ones whose shell is gone, hidden or no longer eligible.
     *
     * <p>Driven from {@link #pushDisplayState}, so the ids the client is told about are the windows
     * that actually exist: a shell the client leaves out of its own stack must have a window to be
     * drawn in, or it would be rendered nowhere at all.
     *
     * @return the live shells whose window was closed because they no longer own one
     */
    private java.util.Set<Shell> syncShellWindows() {
        if (forDisplay == null) return java.util.Collections.emptySet();
        // Nothing can be eligible and nothing is open: the overwhelmingly common case, skipped whole.
        if (shellWindows.isEmpty() && (!supportsShellWindows() || WindowPolicy.isSingleWindow())) {
            return java.util.Collections.emptySet();
        }
        java.util.Set<Shell> leftOwnWindow =
                java.util.Collections.newSetFromMap(new java.util.IdentityHashMap<>());

        boolean changed = shellWindows.entrySet().removeIf(entry -> {
            Shell shell = entry.getKey();
            ShellWindow window = entry.getValue();
            if (!window.isAlive()) {
                onShellWindowLost(shell);
                return true;
            }
            if (shell.isDisposed() || !ownsWindow(shell)) {
                closeShellWindow(shell, window);
                if (!shell.isDisposed()) leftOwnWindow.add(shell);
                return true;
            }
            // Hidden is not gone. A toolkit hides and re-shows a shell while it lays out -- the
            // Eclipse workbench does it to a detached part -- and taking the window down for it
            // rebuilds the window on the next pass, since a window closed here is not recorded as
            // lost. That is an endless create/destroy cycle, one new engine per turn.
            window.setVisible(shell.getVisible());
            refreshShellWindowOwner(shell, window);
            return false;
        });

        if (!supportsShellWindows() || !shellWindowsCanOpen()) {
            if (changed) notifyShellWindowListeners();
            return leftOwnWindow;
        }
        for (Shell shell : forDisplay._shells()) {
            if (shell == null || shell.isDisposed() || !shell.getVisible()) continue;
            if (shellWindows.containsKey(shell) || !ownsWindow(shell)) continue;
            // Before the window opens: its client reports from its own thread as soon as its view has
            // metrics, while the engine is still being created.
            registerShellClientReady(shell);
            registerShellFullScreen(shell);
            ShellWindow window = null;
            try {
                window = createShellWindow(shell);
            } finally {
                if (window == null) offChannel(dev.equo.swt.WireTable.TYPE_SHELL, shell.hashCode(), dev.equo.swt.WireTable.CHANNEL_CLIENT_READY);
            }
            if (window == null) continue;
            shellWindows.put(shell, window);
            // setMaximized and friends only reach a window that exists, so a state set before open()
            // is applied here.
            int state = windowStateOf(shell);
            if (state != ShellWindow.STATE_NORMAL) window.setState(state);
            changed = true;
        }
        if (changed) notifyShellWindowListeners();
        return leftOwnWindow;
    }

    private final java.util.List<Runnable> shellWindowListeners = new java.util.ArrayList<>();

    @Override
    public void addShellWindowListener(Runnable listener) {
        shellWindowListeners.add(listener);
    }

    @Override
    public void removeShellWindowListener(Runnable listener) {
        shellWindowListeners.remove(listener);
    }

    /** Posted: {@link #syncShellWindows} runs inside a serialization flush, where coordinates are half-formed. */
    private void notifyShellWindowListeners() {
        Display api = forDisplay.getApi();
        if (shellWindowListeners.isEmpty() || api == null || api.isDisposed()) return;
        api.asyncExec(() -> new java.util.ArrayList<>(shellWindowListeners).forEach(Runnable::run));
    }

    /**
     * Teaches {@code shell} where its window actually is.
     *
     * <p>Applied under {@link #applyClientBounds} and only on a change, which is what keeps it from
     * being echoed straight back to the OS as a move -- the resize loop with a different axis.
     */
    protected void applyWindowOrigin(Shell shell, org.eclipse.swt.graphics.Point origin) {
        if (origin == null || shell == null || shell.isDisposed()) return;
        Rectangle bounds = shell.getBounds();
        if (bounds == null || (bounds.x == origin.x && bounds.y == origin.y)) return;
        applyClientBounds(() -> shell.setBounds(origin.x, origin.y, bounds.width, bounds.height));
    }

    /**
     * The shell last published as the main one. Read rather than recomputed: working it out walks
     * every shell and asks each for its layout, and this is reached from inside that very walk
     * (a coordinate conversion during serialization), where the answer would be half-formed -- which
     * is how the workbench shell came to be treated as detached and the application drew nothing.
     */
    private volatile long publishedMainShell;

    @Override
    public boolean rendersAsMainWindow(Object shell) {
        if (!(shell instanceof Shell)) return false;
        Shell s = (Shell) shell;
        return !s.isDisposed() && s.hashCode() == publishedMainShell && !isShellWindowed(s);
    }

    /**
     * Whether the main shell keeps its own origin when it is slaved to the viewport.
     *
     * <p>Only where a window has a position of its own to keep. A page has none -- it <em>is</em> the
     * viewport, and its main shell belongs at (0,0) -- while a desktop window sits wherever the OS
     * put it, and pinning its shell to the origin makes every screen coordinate derived from it (a
     * popup's location, a drag's drop target) wrong by exactly that distance.
     */
    protected boolean keepsMainShellOrigin() {
        return false;
    }

    @Override
    public Object windowOf(Object shell) {
        Composite current = shell instanceof Shell ? (Shell) shell : null;
        while (current instanceof Shell && !current.isDisposed()) {
            if (isShellWindowed((Shell) current) && (current == shell || drawsInlineShells((Shell) current))) return current;
            current = current.getParent();
        }
        return null;
    }

    /** A shell's window starts where the shell does and is the size its client reports for it. */
    @Override
    public Rectangle ownWindowBounds(Object shell) {
        if (!(shell instanceof Shell) || ((Shell) shell).isDisposed()) return null;
        ShellWindow window = shellWindows.get(shell);
        return window == null || !window.isAlive() ? null : ((Shell) shell).getBounds();
    }

    /** Not a window hidden with its shell, nor one on its way out: a shell drawn there would not be on screen. */
    private boolean drawsInlineShells(Shell windowed) {
        ShellWindow window = shellWindows.get(windowed);
        return windowed.getVisible() && (window == null || window.drawsInlineShells());
    }

    @Override
    public Object[] shellsInDrawOrder() {
        return forDisplay.shellsInDrawOrder();
    }

    /** Whether {@code shell} is drawn in a window of its own rather than inside the Display's. */
    boolean isShellWindowed(Shell shell) {
        return shellWindows.containsKey(shell);
    }

    /**
     * The shell a popup menu was opened over, or null when it cannot be told.
     *
     * <p>The control the menu was opened for, not {@link Menu#getParent()}: a popup's parent is the
     * Decorations it was constructed against, which for a menu shared between shells is not the one
     * it is currently showing over.
     */
    static Shell popupShell(Menu menu) {
        if (menu == null || menu.isDisposed() || !(menu.getImpl() instanceof DartMenu)) return null;
        Control owner = ((DartMenu) menu.getImpl()).findOwnerControl();
        if (owner != null && !owner.isDisposed()) return owner.getShell();
        Decorations parent = menu.getParent();
        return parent == null || parent.isDisposed() ? null : parent.getShell();
    }

    /** The popups a windowed shell has to draw itself, in Display order, or an empty array. */
    private Menu[] popupsFor(Shell shell) {
        Menu[] all = forDisplay == null ? null : forDisplay.popups;
        if (all == null) return new Menu[0];
        java.util.ArrayList<Menu> mine = new java.util.ArrayList<>();
        for (Menu menu : all) {
            if (menu != null && !menu.isDisposed() && windowOf(popupShell(menu)) == shell) mine.add(menu);
        }
        return mine.toArray(new Menu[0]);
    }

    /** The visible shells drawn inside {@code window}'s own window, bottom first, or an empty array. */
    private Shell[] shellsDrawnIn(Shell window) {
        java.util.ArrayList<Shell> drawn = new java.util.ArrayList<>();
        for (Shell shell : forDisplay.shellsInDrawOrder()) {
            if (shell != null && shell != window && !shell.isDisposed() && shell.getVisible()
                    && windowOf(shell) == window && !NativeWindowShells.drawnByItsOwnWindow(shell)) {
                drawn.add(shell);
            }
        }
        return drawn.toArray(new Shell[0]);
    }

    /** The shells a window was last told to draw inside it, and the active one it was told of. */
    private static final class SentShells {
        final java.util.List<Shell> shells;
        final long activeShellId;

        SentShells(java.util.List<Shell> shells, long activeShellId) {
            this.shells = shells;
            this.activeShellId = activeShellId;
        }
    }

    private final java.util.Map<Shell, SentShells> sentWindowShells = new java.util.IdentityHashMap<>();

    /** Hands every window of its own the shells drawn inside it. */
    private void syncWindowShells() {
        for (Shell window : shellWindows.keySet()) {
            if (!window.isDisposed()) syncWindowShells(window);
        }
    }

    private void syncWindowShells(Shell window) {
        java.util.List<Shell> shells = java.util.Arrays.asList(shellsDrawnIn(window));
        SentShells before = sentWindowShells.get(window);
        if (shells.isEmpty() && before == null) return;
        long active = shells.isEmpty() ? 0 : publishedActiveShell;
        if (before != null && before.activeShellId == active && before.shells.equals(shells)) return;
        sentWindowShells.put(window, new SentShells(shells, active));
        java.util.List<Widget> added = new java.util.ArrayList<>(shells);
        if (before != null) added.removeAll(before.shells);
        sendWindowShells(window, shells.toArray(new Shell[0]), active, added);
    }

    /**
     * Tells the client of {@code window} the shells it draws inside it, bottom first: that client never
     * listens to the Display, whose record has the Display's own client leave them out.
     */
    private void sendWindowShells(Shell window, Shell[] shells, long activeShellId, java.util.List<Widget> undelivered) {
        sendWindowRecord("WindowShells", window, new int[] { VDisplay.SHELLS, VDisplay.ACTIVE_SHELL_ID }, (w, key) -> {
            if (key == VDisplay.SHELLS) w.refs(shells);
            else w.write(activeShellId);
            return true;
        }, undelivered);
    }

    /**
     * Sends the window rooted at {@code window} a record of what it draws. {@code undelivered} is
     * described in full, not referenced: what the Display's client was already sent counts as
     * delivered, and this one, which has never seen it, cannot resolve a reference to it.
     */
    private void sendWindowRecord(String type, Shell window, int[] keys, dev.equo.swt.Serializer.KeyedWriter properties,
            java.util.List<? extends Widget> undelivered) {
        try {
            for (Widget widget : undelivered) {
                if (widget.getImpl() instanceof DartWidget) {
                    dev.equo.swt.Serializer.forgetDelivery(((DartWidget) widget.getImpl()).getValue());
                }
            }
            FlutterBridge.writeTape(comm(), tape -> tape.describeHolder(type, window.hashCode(), keys, properties));
        } catch (Exception e) {
            e.printStackTrace();
        }
    }

    /**
     * Frames are broadcast, so the Display's client holds the last record of each window too, and would
     * draw what it lists once that window's shell is drawn there.
     */
    private void emptyRecordsOfClosedWindows() {
        for (Shell window : new java.util.ArrayList<>(sentWindowShells.keySet())) {
            if (shellWindows.containsKey(window)) continue;
            boolean listed = !sentWindowShells.remove(window).shells.isEmpty();
            if (listed && !window.isDisposed()) sendWindowShells(window, new Shell[0], 0, java.util.Collections.emptyList());
        }
        for (Shell window : new java.util.ArrayList<>(sentShellPopups.keySet())) {
            if (shellWindows.containsKey(window)) continue;
            boolean listed = !sentShellPopups.remove(window).isEmpty();
            if (listed && !window.isDisposed()) sendShellPopups(window, new Menu[0], new ToolTip[0]);
        }
    }

    /** The tooltips a windowed shell has to draw itself, in Display order, or an empty array. */
    private ToolTip[] tooltipsFor(Shell shell) {
        java.util.ArrayList<ToolTip> mine = new java.util.ArrayList<>();
        for (ToolTip tip : forDisplay._activeTooltips()) {
            if (windowOf(tip.getParent()) == shell) mine.add(tip);
        }
        return mine.toArray(new ToolTip[0]);
    }

    /** What each windowed shell was last told its popups and tooltips were, so a settled set is not re-sent. */
    private final java.util.Map<Shell, java.util.List<Widget>> sentShellPopups =
            new java.util.IdentityHashMap<>();

    /**
     * Hands every windowed shell the popups and tooltips opened over it, on its own channel.
     *
     * <p>A popup is drawn by the client that owns the window it was opened over, and the shell's
     * client cannot learn of one any other way: popups hang off the Display, not off the shell's
     * widget tree, so nothing carries them into the shell's own frame. A tooltip does too.
     */
    private void syncShellPopups() {
        for (Shell shell : shellWindows.keySet()) {
            if (shell.isDisposed()) continue;
            Menu[] popups = popupsFor(shell);
            ToolTip[] tooltips = tooltipsFor(shell);
            java.util.List<Widget> shown = listOf(popups, tooltips);
            // Sent on every Display push otherwise, which is every frame — and a popup that is
            // still up is still in the list.
            if (shown.equals(sentShellPopups.get(shell))) continue;
            sentShellPopups.put(shell, shown);
            sendShellPopups(shell, popups, tooltips);
        }
    }

    private void sendShellPopups(Shell window, Menu[] popups, ToolTip[] tooltips) {
        VShellPopups payload = new VShellPopups();
        payload.shellId = window.hashCode();
        payload.popups = popups;
        payload.tooltips = tooltips;
        sendWindowRecord("ShellPopups", window, VShellPopups.WIRE_KEYS, payload::writeWire, listOf(popups, tooltips));
    }

    private static java.util.List<Widget> listOf(Menu[] popups, ToolTip[] tooltips) {
        java.util.List<Widget> shown = new java.util.ArrayList<>(popups.length + tooltips.length);
        java.util.Collections.addAll(shown, popups);
        java.util.Collections.addAll(shown, tooltips);
        return shown;
    }

    /**
     * Shells whose window went away on its own. Kept so the pass below does not hand the shell a
     * fresh window each time — reopening a window the user just closed is the one reaction that is
     * certainly wrong.
     */
    private final java.util.Set<Shell> lostWindows =
            java.util.Collections.newSetFromMap(new java.util.IdentityHashMap<>());

    /**
     * The window hosting {@code shell} is gone without this side asking — the user closed it, or the
     * OS took it down. The shell has nowhere left to be drawn, so it goes with it. Posted rather than
     * run here: this is reached from a serialization flush, which is no place to dispose a widget.
     */
    private void onShellWindowLost(Shell shell) {
        if (shell.isDisposed() || !lostWindows.add(shell)) return;
        Display api = forDisplay == null ? null : forDisplay.getApi();
        if (api == null || api.isDisposed()) return;
        api.asyncExec(() -> {
            if (shell.isDisposed()) return;
            shell.close();
            // A veto has nothing left to render into, so it cannot be honoured here.
            if (!shell.isDisposed()) shell.dispose();
        });
    }

    private void closeShellWindow(Shell shell, ShellWindow window) {
        if (!shell.isDisposed()) offChannel(dev.equo.swt.WireTable.TYPE_SHELL, shell.hashCode(), dev.equo.swt.WireTable.CHANNEL_CLIENT_READY);
        unregisterShellFullScreen(shell);
        window.close();
    }

    private static final int[] FULL_SCREEN_CHANNELS = {
            dev.equo.swt.WireTable.CHANNEL_WIN_FULL_SCREEN, dev.equo.swt.WireTable.CHANNEL_WIN_EXIT_FULL_SCREEN,
            dev.equo.swt.WireTable.CHANNEL_WIN_DID_ENTER_FULL_SCREEN, dev.equo.swt.WireTable.CHANNEL_WIN_DID_EXIT_FULL_SCREEN };

    /**
     * A window of its own drives its shell's full screen as the Display's window drives the main
     * shell's (see {@link #registerDisplayFullScreen}): its client addresses the window by the
     * shell's id, and is told the state the shell ends up in.
     */
    private void registerShellFullScreen(Shell shell) {
        long id = shell.hashCode();
        for (int channel : FULL_SCREEN_CHANNELS) {
            boolean fullScreen = channel == dev.equo.swt.WireTable.CHANNEL_WIN_FULL_SCREEN
                    || channel == dev.equo.swt.WireTable.CHANNEL_WIN_DID_ENTER_FULL_SCREEN;
            comm().on(dev.equo.swt.WireTable.TYPE_DISPLAY, id, channel, String.class,
                    s -> onShellFullScreen(shell, fullScreen));
        }
    }

    private void unregisterShellFullScreen(Shell shell) {
        for (int channel : FULL_SCREEN_CHANNELS)
            offChannel(dev.equo.swt.WireTable.TYPE_DISPLAY, shell.hashCode(), channel);
    }

    private void onShellFullScreen(Shell shell, boolean fullScreen) {
        Display api = forDisplay == null ? null : forDisplay.getApi();
        if (api == null || api.isDisposed()) return;
        api.asyncExec(() -> {
            if (shell.isDisposed()) return;
            shell.setFullScreen(fullScreen);
            publishShellFullScreen(shell);
        });
    }

    /** Tells a shell's own window whether the shell is in full screen, so its controls follow. */
    private void publishShellFullScreen(Shell shell) {
        try {
            serializeAndSend(dev.equo.swt.WireTable.TYPE_DISPLAY, shell.hashCode(),
                    dev.equo.swt.WireTable.CHANNEL_WIN_FULL_SCREEN_STATE,
                    dev.equo.swt.Java8.map("fullScreen", shell.getFullScreen()));
        } catch (java.io.IOException e) {
            e.printStackTrace();
        }
    }

    /** Takes down the window hosting {@code shell}, if it has one. */
    private void closeShellWindow(Shell shell) {
        ShellWindow window = shellWindows.remove(shell);
        if (window != null && window.isAlive()) closeShellWindow(shell, window);
        lostWindows.remove(shell);
    }

    /**
     * Wires the handshake for a shell rendered in its own window: that window reports its viewport,
     * and the shell is slaved to it exactly as the main shell is slaved to the Display's window.
     * The resize is flagged so it is not echoed back as a window resize — the same loop, one window out.
     */
    private void registerShellClientReady(Shell shell) {
        Display api = forDisplay.getApi();
        comm().on(dev.equo.swt.WireTable.TYPE_SHELL, shell.hashCode(), dev.equo.swt.WireTable.CHANNEL_CLIENT_READY, ClientReadyPayload.class, p -> {
            if (p == null) return;
            p.requireSameWireTable();
            Runnable apply = () -> {
                if (shell.isDisposed()) return;
                // A window of its own is a client of its own, and it has been sent nothing: it needs
                // the same configuration bootstrap the Display's client gets on its first
                // handshake, or it renders the whole shell against default theme and flags.
                broadcastSwtEvolveProperties();
                sendShellState(shell);
                // What was sent before this window connected only reached the clients already there.
                if (p.isFirst && sentWindowShells.remove(shell) != null)
                    syncWindowShells(shell);
                if (p.isFirst && sentShellPopups.remove(shell) != null)
                    syncShellPopups();
                if (p.isFirst && focused != null && focused == focusRequested && windowOf(shellOf(focused)) == shell)
                    sendFocusRequest(focused);
                if (p.width <= 0 || p.height <= 0) return;
                if (makeRoomForShellWindowInset(shell, p.insetTop)) return;
                Rectangle current = shell.getBounds();
                if (current.width == p.width && current.height == p.height) return;
                applyClientBounds(() -> shell.setBounds(current.x, current.y, p.width, p.height));
            };
            if (api.isDisposed()) return;
            if (api.getThread() == Thread.currentThread()) apply.run();
            else api.asyncExec(apply);
        });
    }

    /**
     * The client of {@code shell}'s own window draws {@code insetTop} of chrome above the shell.
     * Returns whether the window was resized to make room for it, in which case the size that
     * client just reported is stale and the shell keeps its own. No window chrome here.
     */
    protected boolean makeRoomForShellWindowInset(Shell shell, int insetTop) {
        return false;
    }

    /**
     * Describes {@code shell} in full on its own channel, for the client that draws it in a window
     * of its own.
     *
     * <p>That client is rooted at the shell and never listens on {@code Display/{id}}, so the
     * Display frame — the only thing a shell is normally delivered inside — reaches it and is
     * dropped. Nor does asking for a refresh help: a shell delivered only inside the Display has
     * never been sent on its own channel, so the flush still counts it as new and holds it back for
     * an ancestor to carry, and the ancestor is the one frame this client ignores. Left to either of
     * those, a detached window renders nothing at all.
     *
     * <p>Delivery is forgotten first so this is a description rather than a name: whatever the shell
     * was sent before went to the client drawing the Display, and means nothing to this one.
     */
    private void sendShellState(Shell shell) {
        if (!(shell.getImpl() instanceof DartShell)) return;
        DartShell impl = (DartShell) shell.getImpl();
        dev.equo.swt.Serializer.forgetDelivery(impl.getValue());
        FlutterBridge.writeTape(comm(), tape -> tape.describe(impl));
    }

    /**
     * The shells the client must leave out of the Display's own window because each is drawn in
     * another one. Null when there are none, so the common frame is unchanged.
     */
    private long[] windowedShellIds() {
        // Only on the desktop is a shell drawn by the native window it wraps.
        if (shellWindows.isEmpty() && !ConfigFlags.isDesktopMode()) return null;
        java.util.List<Shell> windowed = new java.util.ArrayList<>(shellWindows.keySet());
        if (forDisplay != null) {
            for (Shell shell : forDisplay._shells()) {
                boolean drawnInAnother = !isShellWindowed(shell) && windowOf(shell) != null;
                if (drawnInAnother || NativeWindowShells.drawnByItsOwnWindow(shell)) windowed.add(shell);
            }
        }
        long[] ids = new long[windowed.size()];
        int n = 0;
        for (Shell shell : windowed) {
            if (shell != null && !shell.isDisposed() && shell.getVisible()) ids[n++] = shell.hashCode();
        }
        if (n == 0) return null;
        return n == ids.length ? ids : java.util.Arrays.copyOf(ids, n);
    }

    /** Takes every extra window down. Called with the Display, before the surface itself goes. */
    protected void closeShellWindows() {
        for (java.util.Map.Entry<Shell, ShellWindow> entry : shellWindows.entrySet()) {
            if (entry.getValue().isAlive()) closeShellWindow(entry.getKey(), entry.getValue());
        }
        shellWindows.clear();
    }

    public String registerBrowserHtml(long browserId, String html) {
        return "";
    }

    @Override
    public void initFlutterView(Composite parent, DartControl control) {
        // Bridge is initialized at Display level in initForDisplay().
    }

    /**
     * Drives the surface's event loop once per {@code DartDisplay.readAndDispatch()}. The surfaces
     * that own an event loop (Chromium / native window) override this and pump it; both call up,
     * because the work below belongs to every surface that owns a window.
     */
    public void onUpdate() {
        // Where the menu bar belongs to the OS (macOS) it is outside the Flutter tree, so nothing
        // else carries a change to it: adding a menu is as invisible as removing one. Rate-limited,
        // and a no-op wherever the menu bar belongs in the window -- see MacMenuBar#sync.
        DisplayBridgePlatform.syncMenuBar();
        // Flags that change while the application runs reach the client as a settings change would:
        // a workspace naming another variant than the one it started in, as an Eclipse IDE's does
        // once chosen, or an application replacing them.
        int flagsChanges = dev.equo.swt.Config.flagsChanges();
        if (flagsChanges != flagsChangesFollowed) {
            flagsChangesFollowed = flagsChanges;
            broadcastSwtEvolveProperties();
            if (forDisplay != null) ThemedSystemColors.followVariant(forDisplay.getApi());
        }
    }

    /** The flags changes this Display's client and system colours already follow. */
    private int flagsChangesFollowed = dev.equo.swt.Config.flagsChanges();

    /**
     * Whether {@code DartDisplay.sleep()} must wait through {@link #sleep(int)} (capped, pump-driven)
     * rather than parking indefinitely on the wake permit. False by default (pure web is fully
     * event-driven); the surfaces that own a pull-driven event loop override it — the Chromium
     * standalone window and the desktop-native window
     * ({@link DeskDisplayBridge}, which blocks in the OS event loop).
     */
    public boolean needsPump() {
        return false;
    }

    /**
     * Advances the surface's own event loop once, and nothing else: unlike {@link #onUpdate()} it
     * syncs no shell bounds or menu bar, and a close the loop reports is only queued with asyncExec.
     * What {@link #awaitWithoutDispatch} pumps on a {@link #needsPump()} surface. No-op by default.
     */
    public void pumpEngineOnly() {
    }

    /**
     * Idle wait between event-loop turns, called from {@code DartDisplay.sleep()} when {@link
     * #needsPump()} is true. Parks the thread by default; the native-window surface overrides this to
     * block inside the OS event loop so input/window events wake it immediately (see
     * {@link DeskDisplayBridge}).
     */
    public void sleep(int millis) throws InterruptedException {
        Thread.sleep(millis);
    }

    /**
     * The longest {@link #sleep(int)} the event loop asks for. Short by default: a plain
     * {@code Thread.sleep} cannot be woken, so the cap is how soon queued work gets noticed.
     */
    public int parkCapMillis() {
        return 16;
    }

    /**
     * Called just before the event loop's last look for pending work ahead of {@link #sleep(int)}:
     * from here on, a {@link #wake()} has to end that sleep.
     */
    public void armWake() {
    }

    /**
     * Ends an idle {@link #sleep(int)} from another thread. Only a surface parked inside an OS event
     * loop needs it: SWT's wake signal is a Java semaphore, which that wait cannot observe, so the
     * wake has to reach the native loop itself. A surface that parks on the semaphore is already
     * woken by it, hence the no-op default.
     */
    public void wake() {
    }

    /**
     * Idle wait of a Display with no pump-driven surface, ended by its wake permit or after {@code
     * millis}. On the macOS main thread of a browser-surface run it waits in the main run loop
     * instead, which other threads rely on to run what they hand to the AppKit main thread: AWT's
     * first use blocks on it.
     */
    static void parkIdle(DartDisplay display, long millis) throws InterruptedException {
        if (!DisplayBridgePlatform.canParkInRunLoop()) {
            display._wakeSignal.tryAcquire(millis, java.util.concurrent.TimeUnit.MILLISECONDS);
            return;
        }
        // Set before the permit is checked, so a wake after that check sees it and ends the wait.
        display._parkedInRunLoop = true;
        try {
            if (!display._wakeSignal.tryAcquire())
                DisplayBridgePlatform.parkInRunLoop(millis);
        } finally {
            display._parkedInRunLoop = false;
        }
    }

    /** Ends a {@link #parkIdle} waiting in the run loop; the wake permit ends any other. */
    static void wakeIdle(DartDisplay display) {
        if (display._parkedInRunLoop)
            DisplayBridgePlatform.wakeRunLoop();
    }

    /**
     * Waits for {@code done}, at most {@code timeoutMillis}, without running application code: no
     * asyncExec, timer, paint or deferred event, as none runs inside a native call SWT answers
     * synchronously (an image's pixels, say). A JFace page caches its size the first time it is
     * asked, so a layout queued earlier and run inside the wait measures a half-built page. The
     * client's answers arrive on the comm thread; only a pump-driven surface needs its event loop
     * pumped for its engine to make progress, through {@link #pumpEngineOnly()}.
     */
    public static void awaitWithoutDispatch(Display api, java.util.concurrent.Future<?> done, int timeoutMillis) {
        if (api == null || api.isDisposed() || !(api.getImpl() instanceof DartDisplay))
            return;
        // What the client answers for may be held by a running paint pass for its one message.
        dev.equo.swt.FlutterBridge.sendHeldBeforeAwaiting();
        DartDisplay display = (DartDisplay) api.getImpl();
        DisplayBridge bridge = display.displayBridge;
        // Only the display's thread may drive its event loop.
        if (bridge == null || !bridge.needsPump() || display.thread != Thread.currentThread()) {
            try {
                done.get(timeoutMillis, java.util.concurrent.TimeUnit.MILLISECONDS);
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
            } catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException e) {
                // The caller reads whatever the image holds.
            }
            return;
        }
        long deadline = System.nanoTime() + timeoutMillis * 1_000_000L;
        while (!done.isDone() && !display.isDisposed()) {
            long left = (deadline - System.nanoTime()) / 1_000_000L;
            if (left <= 0)
                return;
            FlutterBridge.updateFrameWithoutPainting();
            bridge.pumpEngineOnly();
            try {
                // Armed before the last check, so an answer landing in between still ends the sleep.
                bridge.armWake();
                if (done.isDone())
                    return;
                bridge.sleep((int) Math.min(left, bridge.parkCapMillis()));
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                return;
            }
        }
    }

    @Override
    public void destroy(DartWidget control) {
        // Read before the references below forget the control.
        boolean releasesTheFocus = control == focused;
        super.destroy(control);
        if (focusRequested == control) focusRequested = null;
        unansweredFocusRequests.remove(control);
        if (lentToMenu == control) lentToMenu = null;
        if (echoedUnreported == control) echoedUnreported = null;
        if (clientActivated == control) clientActivated = null;
        if (focused == control) focused = null;
        if (focusHolderSent == control) focusHolderSent = null;
        if (control instanceof DartShell && forDisplay != null) {
            Shell shell = (Shell) ((DartShell) control).getApi();
            forDisplay.removeShell(shell);
            // Reached while the shell is being released, before isDisposed() flips: the sync inside
            // the push below would still find it visible and eligible, and leave its window standing
            // with nothing in it. This is the point that knows the shell is going.
            closeShellWindow(shell);
            if (shell == displayWindowTaker) displayWindowTaker = null;
            sendDisplayUpdate(forDisplay);
        } else if (releasesTheFocus && forDisplay != null) {
            focusParentOfReleased((DartControl) control);
        }
    }

    /**
     * Gives the focus of a released control to its nearest ancestor that is not being disposed, which
     * receives FocusIn, as on Win32: the parent Composite itself, or the shell for a control directly in
     * it. GTK hands it to a focusable sibling and Cocoa to no control, so Win32 decides (ADR-019).
     * The client never reports this move: the control is gone before its FocusOut would reach Java.
     * The control is not disposed yet, so the focus bookkeeping forgets it first; otherwise checkFocus
     * would still find it focused and the new focus's activation would send it Deactivate.
     */
    private void focusParentOfReleased(DartControl control) {
        Control api = control.getApi();
        Shell shell = api.getShell();
        Composite parent = api.getParent();
        while (parent != null && parent != shell && (parent.state & DartWidget.DISPOSE_SENT) != 0)
            parent = parent.getParent();
        if (parent == null || (parent.state & DartWidget.DISPOSE_SENT) != 0)
            return;
        if (forDisplay.currentFocusControl == api)
            forDisplay.currentFocusControl = null;
        if (forDisplay.focusControl == api)
            forDisplay.focusControl = null;
        DartShell shellImpl = (DartShell) shell.getImpl();
        if (shellImpl.lastActive == api)
            shellImpl.lastActive = null;
        setFocus((DartControl) parent.getImpl());
    }

    /** Tears down the Display's surface and comm. Subclasses override to add surface-specific cleanup. */
    public void destroyDisplay() {
        closeShellWindows();
        forgetHeldSends();
        if (comm != null) {
            comm.stop();
            comm = null;
        }
    }

    @Override
    public Object container(DartComposite parent) {
        return null;
    }

    /** Last {@link #activeShellId()} the client was told about, so a re-push only happens on a change. */
    private long publishedActiveShell;

    /**
     * The shell owning the focus control, or 0 when nothing holds focus. This is
     * {@code Display.getActiveShell()} without its "otherwise the newest visible shell" fallback:
     * that fallback would name a shell nobody activated, which is exactly the case this value exists
     * to rule out.
     */
    private long activeShellId() {
        Control focus = getFocused();
        if (focus == null || focus.isDisposed())
            return 0;
        Shell shell = focus.getShell();
        return (shell != null && !shell.isDisposed() && shell.getVisible()) ? shell.hashCode() : 0;
    }

    /**
     * Re-push the Display state when focus moves to another shell. A shell only takes keyboard focus
     * on the client once it is the active shell, and {@code Shell.open()} focuses into the new shell
     * <em>after</em> the display update that introduced it — without this the client would never hear
     * that the shell became active.
     */
    private boolean publishActiveShell() {
        if (forDisplay == null || activeShellId() == publishedActiveShell)
            return false;
        sendDisplayUpdate(forDisplay);
        publishMenuBar();
        return true;
    }

    /**
     * Hands the newly active shell's menu bar to the platform. {@code Shell.setMenuBar} only reaches
     * the Display while that shell is already the active one, which it is not yet when an
     * application builds its bar before {@code open()} — so on a platform whose menu bar is owned by
     * the OS (macOS) that first bar would never be published without this.
     *
     * <p>A shell with no menu bar of its own — every dialog — publishes nothing rather than a null:
     * on macOS the menu bar is the application's, not the window's, so it has to outlive whatever
     * dialog is in front of it.
     */
    private void publishMenuBar() {
        Shell active = forDisplay.getApi().getActiveShell();
        if (active == null || active.isDisposed())
            return;
        Menu bar = active.getMenuBar();
        if (bar != null && !bar.isDisposed())
            forDisplay.setMenuBar(bar);
    }

    /**
     * Publishes one boolean on {@code Display/{id}/<gate>}. The id must be the <em>API</em> Display's
     * hashCode: a DartDisplay is a DartDevice, so {@code FlutterBridge.id} falls through to the impl
     * object's hashCode and would address a channel the client never listens on.
     */
    private void sendDisplayGate(DartDisplay display, int gate, String key, boolean value) {
        if (display == null || display.getApi() == null)
            return;
        try {
            serializeAndSend(dev.equo.swt.WireTable.TYPE_DISPLAY, display.getApi().hashCode(), gate,
                    dev.equo.swt.Java8.map(key, value));
        } catch (java.io.IOException e) {
            e.printStackTrace();
        }
    }

    /** Gates armed per focus. Arming keeps the round trip off the path where no veto is possible. */
    private static final class FocusGate {
        /** The channel arming the gate: {@code key/vetoable}, {@code modify/vetoable}. */
        private final int vetoable;
        private final int eventType;
        private final Class<? extends DartControl> impl;

        FocusGate(int vetoable, int eventType, Class<? extends DartControl> impl) {
            this.vetoable = vetoable;
            this.eventType = eventType;
            this.impl = impl;
        }

        int vetoable() { return vetoable; }

        int eventType() { return eventType; }

        Class<? extends DartControl> impl() { return impl; }
    }

    private static final java.util.List<FocusGate> FOCUS_GATES = dev.equo.swt.Java8.list(
            new FocusGate(dev.equo.swt.WireTable.CHANNEL_KEY_VETOABLE, org.eclipse.swt.SWT.KeyDown, DartControl.class),
            new FocusGate(dev.equo.swt.WireTable.CHANNEL_MODIFY_VETOABLE, org.eclipse.swt.SWT.Verify, DartText.class));

    @Override
    public void clientFocused(DartControl widget) {
        // A disabled control never holds the focus in SWT, whichever node of it the client focused.
        Control api = widget == null ? null : widget.getApi();
        if (api != null && !api.isDisposed() && !api.isEnabled())
            return;
        clientReportedFocus = widget;
        if (api != null && !api.isDisposed() && declinesClientFocus(api))
            return;
        // The client reports the CCombo it focused; Java's focus is already on the CCombo's field.
        if (heldByItsField(widget))
            return;
        focusRequested = widget;
        DartControl target = org.eclipse.swt.custom.CComboHelper.focusTarget(widget);
        setFocus(target);
        // A FocusIn listener focused another control (a TreeCursor taking it back from its Tree): the
        // client's focus follows, as the native one does, or the next Tab starts from the wrong control.
        if (focused != target)
            requestClientFocus(focused, true);
        // The shell gives its focus back to its saved focus when the client clears it, so a focus
        // the user moved there must be the one saved, or the clear hands the keys to an older one.
        if (api != null && !api.isDisposed())
            ((DartDecorations) api.getShell().getImpl()).setSavedFocus(api);
    }

    @Override
    public void clientFocusedUnfocusable(DartControl widget) {
        // The client left the focus control, so the request back to it is a real move to send.
        focusRequested = null;
        // Natively the keys go to the focus control, not to a control nobody sees.
        requestClientFocus(focused, true);
    }

    @Override
    public boolean setActiveControl(DartControl control, int detail) {
        Shell shell = control.getApi().getShell();
        if (!(shell.getImpl() instanceof DartShell))
            return false;
        ((DartShell) shell.getImpl()).setActiveControl(control.getApi(), detail);
        return true;
    }

    @Override
    public void focusClient(DartControl widget) {
        sentBackTo = null;
        Shell shell = shellOf(widget);
        if (shell != null) {
            ClientFocus before = clientFocusByShell.get(shell);
            clientFocusByShell.put(shell, new ClientFocus(before == null ? null : before.reported.get(), widget));
        }
        requestClientFocus(widget, true);
    }

    /**
     * Whether a bare Canvas or Composite turns down the focus the client gave it. The client focuses
     * any empty surface it is pressed or tabbed onto; natively one takes the focus only while it hooks
     * key events (Composite's button-press and traversal both check hooksKeys), so one with no key
     * listener leaves it where it was, and none takes it with NO_FOCUS. A shell is a Canvas too, and
     * keeps its own; the native controls that extend Composite (Table, Spinner, TabFolder...) take
     * theirs regardless.
     */
    static boolean declinesClientFocus(Control api) {
        if (!ControlHelper.isBareSurface(api))
            return false;
        return (api.getStyle() & org.eclipse.swt.SWT.NO_FOCUS) != 0 || !((DartComposite) api.getImpl()).hooksKeys();
    }

    /** The shells in the order they last took the focus, the most recent last. */
    private final java.util.List<java.lang.ref.WeakReference<Shell>> activationOrder = new java.util.ArrayList<>();
    /** The shell focus was last in; kept when the focus is cleared, as a disposing shell's is. */
    private java.lang.ref.WeakReference<Shell> lastFocusShell = new java.lang.ref.WeakReference<>(null);

    /** Whether {@code shell} holds the activation: the focus was last in it. */
    public boolean isActiveShell(Shell shell) {
        return shell != null && lastFocusShell.get() == shell;
    }

    /**
     * The shell to return to when {@code shell} goes away, or null when it was not the active one:
     * the one active most recently before it that is neither going nor hidden, as a window manager does.
     * A shell going with it is disposed by then when it is a child, and has only sent its Dispose when
     * it is the parent being disposed.
     */
    public Shell shellToReturnTo(Shell shell) {
        if (!isActiveShell(shell))
            return null;
        for (int i = activationOrder.size() - 1; i >= 0; i--) {
            Shell before = activationOrder.get(i).get();
            if (before != null && before != shell && !before.isDisposed() && (before.state & DartWidget.DISPOSE_SENT) == 0
                    && before.isVisible())
                return before;
        }
        return null;
    }

    private void noteActivated(Shell shell) {
        activationOrder.removeIf(ref -> {
            Shell s = ref.get();
            return s == null || s == shell || s.isDisposed();
        });
        activationOrder.add(new java.lang.ref.WeakReference<>(shell));
    }

    /** The CCombo the control is, or is a part of (its field, arrow or list). */
    private static org.eclipse.swt.custom.CCombo cComboOf(DartControl control) {
        Control c = control == null ? null : control.getApi();
        while (c != null && !c.isDisposed()) {
            if (c instanceof org.eclipse.swt.custom.CCombo && c.getImpl() instanceof org.eclipse.swt.custom.DartCCombo)
                return (org.eclipse.swt.custom.CCombo) c;
            c = c.getParent();
        }
        return null;
    }

    private static Shell shellOf(DartControl control) {
        Control api = control == null ? null : control.getApi();
        return api == null || api.isDisposed() ? null : api.getShell();
    }

    @Override
    public boolean setFocus(DartControl widget) {
        Shell to = shellOf(widget);
        if (to != null && to != lastFocusShell.get())
            noteActivated(to);
        if (to != null)
            lastFocusShell = new java.lang.ref.WeakReference<>(to);
        org.eclipse.swt.custom.CCombo leftCombo = cComboOf(focused);
        boolean leavesCCombo = leftCombo != null && leftCombo != cComboOf(widget);
        if (leavesCCombo)
            org.eclipse.swt.custom.CComboHelper.focusLeft((org.eclipse.swt.custom.DartCCombo) leftCombo.getImpl());
        focused = widget;
        Control api = widget == null ? null : widget.getApi();
        boolean live = api != null && !api.isDisposed();
        if (live) {
            for (FocusGate gate : FOCUS_GATES) {
                if (gate.impl().isInstance(widget) && api.isListening(gate.eventType())) {
                    dev.equo.swt.FlutterBridge.send(widget, gate.vetoable(),
                            dev.equo.swt.Java8.map("value", true));
                }
            }
        }
        // Display-scoped, so it never hears the focus change: publish on every one, false included.
        if (forDisplay != null) {
            sendDisplayGate(forDisplay, dev.equo.swt.WireTable.CHANNEL_TRAVERSE_VETOABLE, "value",
                    live && ControlHelper.mayKeepTab(widget));
        }
        long previousActiveShellId = publishedActiveShell;
        boolean activeShellChanged = publishActiveShell();
        // Flutter's focus would otherwise stay on the CCombo, whose field reopens its list on an arrow key.
        // The client cannot tell which field a shell Java opened over the active one landed on (a popup's filter).
        if (activeShellChanged && live && api instanceof Text && !leavesCCombo
                && opensOver(api.getShell(), previousActiveShellId))
            requestActivatedShellFocus(widget);
        else if (keyDownsDispatching > 0)
            focusAfterKey = widget;
        else
            requestClientFocus(widget, leavesCCombo);
        publishFocusHolder(widget);
        if (forDisplay != null) {
            // A FocusIn listener focusing another control (a TreeCursor taking it back from its Tree)
            // moves it there and then, as Win32 and GTK do; getFocusControl() still names the control
            // whose FocusIn is being sent, which would hide the move.
            if (forDisplay.focusEvent == org.eclipse.swt.SWT.FocusIn && forDisplay.focusControl != null
                    && forDisplay.focusControl != api)
                forDisplay.focusControl = null;
            forDisplay.checkFocus();
        }
        return true;
    }

    /**
     * Tells the client which control is the focus control. A focus Java takes on its own does not move
     * the client's keyboard focus for an ordinary control (see {@link #requestClientFocus}), yet SWT
     * traverses from the focus control, so the client starts Tab from the one named here whenever its
     * own focus is not inside it. The Display state carries it too, so nothing is sent when a Display
     * push already did. Queued like a focus request: the control may not have been sent yet.
     */
    private static long liveId(DartControl widget) {
        Control api = widget == null ? null : widget.getApi();
        return api == null || api.isDisposed() ? 0 : FlutterBridge.id(widget);
    }

    private void publishFocusHolder(DartControl widget) {
        Control api = widget == null ? null : widget.getApi();
        if (api == null || api.isDisposed() || widget == focusHolderSent)
            return;
        focusHolderSent = widget;
        long id = FlutterBridge.id(widget);
        FlutterBridge.sendAfterRecords(() -> {
            try {
                serializeAndSend(0, 0, dev.equo.swt.WireTable.CHANNEL_SWT_EVOLVE_FOCUS_HOLDER, dev.equo.swt.Java8.map("id", id));
            } catch (java.io.IOException e) {
                e.printStackTrace();
            }
        });
    }

    /**
     * Moves the client's keyboard focus onto {@code widget}. Tracking the focus holder in Java is not
     * enough: the render side owns the real focus, so a control Java focuses on its own -- a JFace cell
     * editor activating on Add, a part activation -- would take no keystroke until the user clicked it.
     *
     * <p>The request goes out on one Display-wide channel rather than the control's own, and is queued
     * behind any pending widget flush. A control created in this same event-loop pass has not been sent
     * yet, and only exists client-side a frame after its parent's state push, so nothing addressed to it
     * directly could be received. The client holds the request until a control claims it.
     *
     * <p>A focus that started on the client comes back through here too (the FocusIn handler tracks
     * it the same way); the cell-editor guard below is what keeps that from re-pushing anything.
     */
    @Override
    public boolean staleFocusReport(DartControl widget) {
        boolean stale = reportPrecedesPendingRequest(widget);
        if (widget == echoedUnreported)
            echoedUnreported = null;
        clientReportedFocus = widget;
        boolean overtaken = widget == sentBackTo && focused != null && !hasFocus(widget);
        sentBackTo = null;
        return sendBackToFocusJavaMoved(widget) || overtaken || stale;
    }

    /**
     * What the client may hold the focus on in a shell, and whether it has deactivated that shell since:
     * the control it last reported, or the one {@link #focusClient} sent it to after that, which it may
     * focus without a report (a Tree) or not at all (a bare Canvas).
     */
    private static final class ClientFocus {
        private final java.lang.ref.WeakReference<DartControl> reported;
        private final java.lang.ref.WeakReference<DartControl> requested;
        private boolean deactivated;

        ClientFocus(DartControl reported, DartControl requested) {
            this.reported = new java.lang.ref.WeakReference<>(reported);
            this.requested = new java.lang.ref.WeakReference<>(requested);
        }

        boolean mayBeOn(DartControl control) {
            return reported.get() == control || requested.get() == control;
        }
    }

    private final java.util.Map<Shell, ClientFocus> clientFocusByShell = new java.util.WeakHashMap<>();

    /**
     * The control {@link #sendBackToFocusJavaMoved} sent the client to, until the client's next report. A
     * press on a tab moves Java's focus and sends the client nowhere, so the answer can come after it.
     */
    private DartControl sentBackTo;

    /**
     * Sends the client to the focus the shell saved when {@code widget} is only the control the client
     * held when the shell was deactivated, which it focuses again by itself when the shell returns, while
     * Java had moved the focus to another one. Answers whether it did, so the report is not applied.
     */
    private boolean sendBackToFocusJavaMoved(DartControl widget) {
        Shell shell = shellOf(widget);
        if (shell == null)
            return false;
        ClientFocus before = clientFocusByShell.put(shell, new ClientFocus(widget, null));
        if (before == null || !before.deactivated || !before.mayBeOn(widget))
            return false;
        Control saved = ((DartDecorations) shell.getImpl()).savedFocus;
        if (!ShellActivation.canRestoreFocusTo(saved) || saved == widget.getApi() || saved.getShell() != shell
                || org.eclipse.swt.custom.CComboHelper.focusedThroughField(saved, widget.getApi()))
            return false;
        sentBackTo = (DartControl) saved.getImpl();
        requestClientFocus(sentBackTo, true);
        return true;
    }

    /**
     * Whether a report of {@code widget} was sent before the client received the latest focus request,
     * so applying it would undo that request: it names the focus the client held before the requests
     * went out, or answers an earlier request this one replaced. Every such report is dropped, however
     * many were in flight. The requests stand until the client echoes the latest one, which it does
     * whether or not any control takes the focus, or until the requested control reports the focus.
     */
    private boolean reportPrecedesPendingRequest(DartControl widget) {
        DartControl latest = unansweredFocusRequests.peekLast();
        if (latest == null)
            return false;
        Control api = latest.getApi();
        if (widget == latest || api == null || api.isDisposed()) {
            unansweredFocusRequests.clear();
            return false;
        }
        if (unansweredFocusRequests.contains(widget)) {
            while (unansweredFocusRequests.pollFirst() != widget) {
            }
            clientFocusAtRequest = widget;
            return true;
        }
        // A control the client did not hold when the requests went out -- one built since, say -- is a
        // report that came after them, not one that crossed them.
        return widget == clientFocusAtRequest;
    }

    /**
     * Like {@link #requestClientFocus}, without the stale-report guard: a client already on the field
     * reports nothing, so the guard would drop the user's next move instead.
     */
    private void requestActivatedShellFocus(DartControl widget) {
        if (widget == focusRequested)
            return;
        focusRequested = widget;
        sendFocusRequest(widget);
    }

    /** Whether {@code shell} is a child of the shell that was active, as a popup opened from it is. */
    private static boolean opensOver(Shell shell, long previousActiveShellId) {
        Composite parent = shell.getParent();
        return previousActiveShellId != 0 && parent != null && !parent.isDisposed()
                && parent.getShell().hashCode() == previousActiveShellId;
    }

    /**
     * Moves the client's keyboard focus to {@code widget}. Unless {@code always}, a focus Java takes on
     * its own is pushed only where the client cannot reach it by itself:
     * <ul>
     * <li>a cell editor ({@link #isCellEditorControl}): it is created, placed and focused in one
     * event-loop pass, with no gesture of the user's to put the client's focus there;</li>
     * <li>a StyledText: an editor is focused by its part's activation, and without the client's focus
     * it shows no caret and composes no input;</li>
     * <li>the client's focus held by a hidden control of the same shell ({@link #clientFocusHiddenIn}):
     * keys typed there reach no field on screen.</li>
     * </ul>
     * A popup's filter, the Text a shell activation lands on, is pushed by
     * {@link #requestActivatedShellFocus}: the client hears which shell became active, never which field.
     */
    private void requestClientFocus(DartControl widget, boolean always) {
        Control api = widget == null ? null : widget.getApi();
        if (api == null || api.isDisposed())
            return;
        if (!always && !isCellEditorControl(api) && !(api instanceof org.eclipse.swt.custom.StyledText)
                && !clientFocusHiddenIn(api.getShell()))
            return;
        // Asked already, and either still on its way or answered by the client holding it. A request
        // the client answered elsewhere -- spent before the control could take it, or followed by the
        // user clicking away -- is asked again.
        if (widget == focusRequested
                && (widget == clientReportedFocus || unansweredFocusRequests.contains(widget)))
            return;
        focusRequested = widget;
        if (unansweredFocusRequests.isEmpty()) {
            clientFocusAtRequest = clientReportedFocus;
            if (echoedUnreported != null)
                unansweredFocusRequests.addLast(echoedUnreported);
            echoedUnreported = null;
        }
        unansweredFocusRequests.remove(widget);
        unansweredFocusRequests.addLast(widget);
        sendFocusRequest(widget);
    }

    /**
     * Whether the control the client holds the keys on is a hidden one of {@code shell}, as a wizard
     * page Next hid: keys typed there reach no field on screen, and no gesture of the user's can move
     * them off it, so any control Java focuses then is pushed to the client.
     */
    private boolean clientFocusHiddenIn(Shell shell) {
        Control held = clientReportedFocus == null ? null : clientReportedFocus.getApi();
        return held != null && !held.isDisposed() && held.getShell() == shell && !held.isVisible();
    }

    private void sendFocusRequest(DartControl widget) {
        long id = FlutterBridge.id(widget);
        long seq = ++focusRequestSeq;
        FlutterBridge.sendAfterRecords(() -> {
            try {
                // Display-wide: a focus request can name a control the client has not built yet.
                serializeAndSend(0, 0, dev.equo.swt.WireTable.CHANNEL_SWT_EVOLVE_FOCUS, dev.equo.swt.Java8.map("id", id, "seq", seq));
            } catch (java.io.IOException e) {
                e.printStackTrace();
            }
        });
    }

    /**
     * Whether {@code control} is the control a {@link org.eclipse.swt.custom.TableEditor} or
     * {@link org.eclipse.swt.custom.TreeEditor} just placed over a cell, or sits inside an owner-drawn
     * {@link Canvas} -- the way a custom-drawn grid places its inline editor over a cell it paints,
     * either directly or framed by Composites the editor creates over the cell. A shell is a
     * {@code Canvas} too, but its children are ordinary fields, so the search stops there.
     */
    private static boolean isCellEditorControl(Control control) {
        Composite parent = control.getParent();
        for (Composite ancestor = parent; ancestor != null && !(ancestor instanceof Decorations);
                ancestor = ancestor.getParent()) {
            if (ancestor instanceof Canvas)
                return true;
        }
        if (parent instanceof Table && ((Table) parent).getImpl() instanceof DartTable) {
            DartTable dartTable = (DartTable) ((Table) parent).getImpl();
            for (org.eclipse.swt.custom.TableEditor editor : dartTable._editors()) {
                if (editor != null && editor.getEditor() == control)
                    return true;
            }
        }
        if (parent instanceof Tree && ((Tree) parent).getImpl() instanceof DartTree) {
            DartTree dartTree = (DartTree) ((Tree) parent).getImpl();
            for (org.eclipse.swt.custom.TreeEditor editor : dartTree._editors()) {
                if (editor != null && editor.getEditor() == control)
                    return true;
            }
        }
        return false;
    }

    @Override
    public boolean hasFocus(DartControl widget) {
        return widget == focused || heldByItsField(widget);
    }

    /** Whether {@code widget} holds the focus through its field, as a CCombo does. */
    private boolean heldByItsField(DartControl widget) {
        return focused != null && widget != null
                && org.eclipse.swt.custom.CComboHelper.focusedThroughField(focused.getApi(), widget.getApi());
    }

    /** The shell whose Deactivate is being announced while another one takes the activation from it. */
    private Shell deactivating;

    Shell deactivating() {
        return deactivating;
    }

    /** Marks {@code shell} as being deactivated; answers the one marked before, to restore afterwards. */
    Shell markDeactivating(Shell shell) {
        Shell outer = deactivating;
        deactivating = shell;
        return outer;
    }

    /** A Tab Java let traverse, until the client reports the focus it moved, or the next key or press. */
    private boolean keyboardTraversal;

    @Override
    public void noteKeyboardTraversal() {
        keyboardTraversal = true;
        sentBackTo = null;
    }

    @Override
    public boolean takeKeyboardTraversal() {
        boolean pending = keyboardTraversal;
        keyboardTraversal = false;
        return pending;
    }

    /** Whether a Tab traversal still waits for the client's FocusIn, without clearing it. */
    boolean keyboardTraversalPending() {
        return keyboardTraversal;
    }

    /**
     * A press in an inactive shell activates it before its MouseDown, as the window manager does
     * natively; the client's own report of that activation comes later and is absorbed. An ON_TOP
     * popup shown without activation is activated by a press too, as Cocoa makes it key and Win32
     * answers WM_MOUSEACTIVATE, before the focus moves into it: a JFace hover closes on its editor's
     * FocusOut unless it is the active shell then. An ON_TOP NO_FOCUS shell is not activated.
     */
    @Override
    public void activateShellOnPress(DartControl control) {
        Shell shell = shellOf(control);
        int noActivation = org.eclipse.swt.SWT.ON_TOP | org.eclipse.swt.SWT.NO_FOCUS;
        if (shell == null || !(shell.getImpl() instanceof DartShell) || (shell.getStyle() & noActivation) == noActivation)
            return;
        if (shell.getDisplay().getActiveShell() != shell)
            shell.setActive();
    }

    /** The shell's setActiveControl, which the focus changes tracked here already go through. */
    @Override
    public boolean activate(DartControl control, int detail) {
        Control api = control.getApi();
        Shell shell = api.getShell();
        if (shell == null || shell.isDisposed() || !(shell.getImpl() instanceof DartShell))
            return false;
        ((DartShell) shell.getImpl()).setActiveControl(api, detail);
        return true;
    }

    /** The control that currently holds focus (Java-tracked; there is no OS focus on the web). */
    public org.eclipse.swt.widgets.Control getFocused() {
        return (focused != null && !focused.getApi().isDisposed()) ? focused.getApi() : null;
    }

    /** The shell the client last reported activating, so a cleared focus can be handed back to it. */
    private DartShell clientActivated;

    /** Remember the shell the client just activated. */
    public void noteClientActivated(DartShell shell) {
        clientActivated = shell;
    }

    /** Whether {@code shell} is the one the client last reported activating, and has not deactivated since. */
    public boolean isClientActivated(DartShell shell) {
        return clientActivated == shell;
    }

    /** Forget the shell the client just deactivated, unless another one has been activated since. */
    public void noteClientDeactivated(DartShell shell) {
        MenuHelper.forgetLoneAlt(shell.getDisplay());
        if (clientActivated == shell)
            clientActivated = null;
        ClientFocus held = clientFocusByShell.get(shell.getApi());
        if (held != null)
            held.deactivated = true;
    }

    /**
     * Clears the focus a shell the client deactivated still holds. The client's FocusOut for it is
     * handled later than a Deactivate listener's asyncExec, which natively already sees it gone.
     */
    public void releaseFocusOf(DartShell shell) {
        if (focused != null && !focused.getApi().isDisposed() && focused.getApi().getShell() == shell.getApi())
            clear(focused);
    }

    /** The client reports {@code widget} losing the focus. */
    public void clearFocus(DartControl widget) {
        // Sent before the FocusIn the client reported since (a TableCursor left for its Table): a FocusIn
        // listener that focused the control again (the cursor taking it back) outranks it.
        if (focused == widget && clientReportedFocus != null && clientReportedFocus != widget) {
            if (focusRequested == widget)
                focusRequested = null;
            return;
        }
        clear(widget);
    }

    /** The focus control the client's focus left for a shown popup menu, until the client reports a focus again. */
    private DartControl lentToMenu;

    @Override
    public boolean returnsMenuLoanAfterFocusMoved(DartControl widget) {
        boolean lent = widget == lentToMenu;
        lentToMenu = null;
        return lent && focused != null && focused != widget;
    }

    /** Clear the tracked focus if it points at the given control. */
    private void clear(DartControl widget) {
        if (focused == widget && popupMenuShown())
            lentToMenu = widget;
        // A shown popup menu takes the keyboard without moving the focus control, as natively.
        if (focused == widget && !popupMenuShown()) {
            focused = null;
            // The client reports a control losing the focus without reporting who took it, so the
            // clear can land after the activation that would have named the new holder. Leaving
            // nobody focused while a shell is active is a state SWT never reaches, and an
            // application that reads getFocusControl() to decide whether the focus left it acts on
            // it -- an autocomplete popup hides itself on the very click meant to pick from it.
            if (clientActivated != null && !clientActivated.getApi().isDisposed()
                    && clientActivated.getApi().getVisible()) {
                clientActivated._takeFocusHolder(true);
            }
            if (focused == null)
                publishActiveShell();
            if (forDisplay != null)
                forDisplay.checkFocus();
        }
        // The client moved focus off it, so focusing it again later is a real move to send.
        if (focusRequested == widget) {
            focusRequested = null;
        }
    }

    private boolean popupMenuShown() {
        if (forDisplay == null)
            return false;
        for (Menu menu : forDisplay.shownPopups) {
            if (menu != null && !menu.isDisposed())
                return true;
        }
        return false;
    }

    @Override
    public void setVisible(DartControl control, boolean visible) {
        if (control instanceof DartShell) {
            Shell shell = (Shell) ((DartShell) control).getApi();
            if (visible && forDisplay != null) {
                // Its size comes from the background image the workbench sets after making it.
                if (NativeWindowShells.wraps(shell) && isUnsized(shell)) {
                    applyClientBounds(() -> resizeUnsized(forDisplay, shell));
                }
                if (isMainShell(forDisplay, shell)) {
                    // Fill the viewport on show even if the shell opened at a stale, non-origin
                    // geometry persisted from a previous run (a maximized browser fires no resize).
                    applyClientBounds(() -> resizeMainShells(forDisplay, forDisplay.bounds));
                }
            }
            if (visible) {
                shell.layout(true, true);
            }
            sendDisplayUpdate(forDisplay);
        }
    }

    @Override
    public void reparent(DartControl control, Composite parent) {
    }

    @Override
    public void setZOrder(DartControl control, Control sibling, boolean above) {
    }

    // Window ops (WindowBridge). A shell in a window of its own is driven through that window on
    // every surface, so it is handled here; the Display's own window is the surface's business, and
    // the surfaces that have one override these and fall back to super for the rest.
    @Override
    public void setBounds(DartControl control, Rectangle bounds) {
        noteBoundsSet(control);
        // Applying a client-reported resize: the window already has this geometry, so echoing it
        // back fights the window manager -- the same loop the main shell avoids.
        if (applyingClientBounds || bounds == null) return;
        ShellWindow window = shellWindowFor(control);
        if (window == null) return;
        // A maximized or full-screen window takes its geometry from that state, not from the shell.
        Shell shell = (Shell) ((DartShell) control).getApi();
        if (shell.getMaximized() || shell.getFullScreen()) return;
        window.setBounds(bounds);
    }

    @Override
    public void setWindowMaximized(DartControl control, boolean maximized) {
        setShellWindowState(control, maximized, ShellWindow.STATE_MAXIMIZED);
    }

    @Override
    public void setWindowMinimized(DartControl control, boolean minimized) {
        ShellWindow window = shellWindowFor(control);
        // Un-minimizing gives back the state the shell still has, full screen or maximized.
        if (window != null) window.setState(windowStateOf((Shell) ((DartShell) control).getApi()));
    }

    @Override
    public void setWindowFullScreen(DartControl control, boolean fullScreen) {
        if (fullScreen) fillMonitorIfUnsized(control);
        if (control instanceof DartShell) Sizes.fullScreenChanged((Shell) ((DartShell) control).getApi());
        setShellWindowState(control, fullScreen, ShellWindow.STATE_FULLSCREEN);
        if (shellWindowFor(control) != null) publishShellFullScreen((Shell) ((DartShell) control).getApi());
    }

    /** A full-screen shell covers the monitor: one nobody sized is not left where it was centered. */
    protected void fillMonitorIfUnsized(DartControl control) {
        if (!(control instanceof DartShell) || !isUnsized(((DartShell) control).getApi())) return;
        Rectangle monitor = forDisplay.bounds;
        control.bounds = new Rectangle(monitor.x, monitor.y, monitor.width, monitor.height);
        control.getValue().markDirty(VControl.BOUNDS);
    }

    /** The window state {@code shell} asks for. */
    static int windowStateOf(Shell shell) {
        if (shell.getMinimized()) return ShellWindow.STATE_MINIMIZED;
        if (shell.getFullScreen()) return ShellWindow.STATE_FULLSCREEN;
        if (shell.getMaximized()) return ShellWindow.STATE_MAXIMIZED;
        return ShellWindow.STATE_NORMAL;
    }

    private void setShellWindowState(DartControl control, boolean on, int state) {
        ShellWindow window = shellWindowFor(control);
        if (window != null) window.setState(on ? state : ShellWindow.STATE_NORMAL);
    }

    @Override
    public void setWindowTitle(DartControl control, String title) {
        ShellWindow window = shellWindowFor(control);
        if (window != null) window.setTitle(title == null ? "" : title);
    }
}
