package dev.equo.swt;

/**
 * The JNI boundary to the Flutter native bridge ({@code flutter_bridge.swift} /
 * {@code flutter_bridge.cpp} / {@code flutter_bridge.cc}), plus loading of that native library.
 *
 * <p>It is a plain static utility — <em>not</em> a base class — so both kinds of bridge can use it
 * by composition: {@link org.eclipse.swt.widgets.EmbeddedBridge} (one embedded Flutter view per
 * native SWT widget) and {@code DeskDisplayBridge} (one native top-level window hosting the whole
 * Dart Display). A "surface" is whichever the native side created; the same {@link #dispose},
 * {@link #setBounds}, {@link #pump} and friends operate on either, dispatching on its kind natively.
 */
public final class FlutterNative {

    static {
        if (!"false".equals(System.getProperty("dev.equo.swt.loadLibrary")))
            FlutterLibraryLoader.initialize();
    }

    private FlutterNative() {
    }

    /** Loads the native bridge, unless {@code -Ddev.equo.swt.loadLibrary=false}; a no-op once loaded. */
    public static void ensureLoaded() {
    }

    /**
     * {@link #pump} status: the user asked the window to close (title-bar X, Alt+F4, Cmd+W) and the
     * runner <em>vetoed</em> the OS teardown, so the window is still up. The bridge must answer with
     * SWT's close contract — {@code SWT.Close}, then dispose only if no listener set
     * {@code doit = false}. Reported once per gesture. Distinct from a negative status meaning the
     * window is already gone, which admits no veto.
     */
    public static final int PUMP_CLOSE_REQUESTED = -2;

    /**
     * Creates a Flutter surface and returns its native handle.
     * <ul>
     *   <li>{@code width > 0 && height > 0} → a top-level <b>window</b> hosting the whole Display
     *       (desktop-native). {@code parent} is the surface of the window that owns this one, or 0
     *       for an unowned window (the Win32 and Cocoa runners honour it); {@code widgetId} is the id of
     *       the Display or Shell the window is rooted at.</li>
     *   <li>otherwise → an <b>embedded</b> view inside {@code parent} (or an offscreen view if
     *       {@code parent == 0}, the limbo case).</li>
     * </ul>
     */
    public static long initialize(int port, long parent, long widgetId, String widgetName,
                                  String theme, int backgroundColor, int parentBackgroundColor,
                                  int width, int height) {
        // A frameless/undecorated window is only usable when Flutter draws the replacement
        // chrome, so the native side must not strip the OS one when CSD is off -- that would
        // leave a window with no title bar, no buttons and nothing to drag.
        boolean csdEnabled = !"false".equals(Config.getConfigFlags().csd_placement);
        boolean impeller = impellerEnabled();
        if (LinuxRenderer.enabled(isLinux(), impeller)) {
            LinuxRenderer.use();
        }
        return Initialize(port, parent, widgetId, widgetName, theme,
                backgroundColor, parentBackgroundColor, width, height, csdEnabled, impeller);
    }

    /** {@code -Ddev.equo.swt.impeller=true|false} forces the renderer either way (Windows and Linux). */
    public static final String IMPELLER_PROPERTY = "dev.equo.swt.impeller";

    /**
     * Whether the engines render with Impeller, which compiles its pipelines on every engine start,
     * on the UI thread. On Windows: on unless shells can get windows of their own (each starts an
     * engine). On Linux: on where there is a usable GPU, off (Skia) on a software GL stack where
     * Impeller would run its shaders on the CPU and the UI would crawl. The measuring engines follow
     * the same choice, so text is measured by the renderer that paints it. Forcing the Linux
     * software renderer ({@link LinuxRenderer#PROPERTY}) turns it off.
     */
    static boolean impellerEnabled() {
        boolean linux = isLinux();
        if (Boolean.TRUE.equals(LinuxRenderer.forced(linux))) {
            return false;
        }
        Boolean forced = flag(IMPELLER_PROPERTY);
        if (forced != null) {
            return forced;
        }
        return decideImpeller(linux, linux && SoftwareGl.present(), WindowPolicy.isSingleWindow());
    }

    /**
     * Pure renderer policy (package-private for the unit test). Windows and macOS keep the
     * single-window default they always had; Linux keeps Impeller where there is a usable GPU and
     * falls back to Skia only on a software GL stack. The {@code -D} override is handled by the
     * caller before this is reached.
     */
    static boolean decideImpeller(boolean linux, boolean softwareGl, boolean singleWindowDefault) {
        if (!linux) {
            return singleWindowDefault;
        }
        return !softwareGl;
    }

    /** A boolean {@code -D} property: its value when set, null when absent or blank. */
    static Boolean flag(String property) {
        String value = System.getProperty(property);
        return value == null || value.trim().isEmpty() ? null : Boolean.valueOf(Boolean.parseBoolean(value.trim()));
    }

    static boolean isLinux() {
        return System.getProperty("os.name", "").toLowerCase(java.util.Locale.ROOT).contains("linux");
    }

    /** Native view handle of a surface: the embedded view, or a window's content view. */
    public static long getView(long context) {
        return GetView(context);
    }

    /** Disposes a surface — an embedded view or a top-level window. */
    public static void dispose(long context) {
        Dispose(context);
    }

    /**
     * Sets a surface's bounds. For an <b>embedded</b> surface {@code (x,y,w,h)} is the container and
     * {@code (vx,vy,vw,vh)} the hosted view (they differ only for CTabFolder). For a <b>window</b>
     * surface {@code (x,y,w,h)} is the window's <em>content</em> rect in screen points, top-left
     * origin on the primary screen, decorations excluded, on every platform; the view rect is
     * ignored. That is the origin {@code DeskDisplayBridge} reports for {@code toDisplay}.
     */
    public static void setBounds(long context, int x, int y, int w, int h,
                                 int vx, int vy, int vw, int vh) {
        SetBounds(context, x, y, w, h, vx, vy, vw, vh);
    }

    /** Pumps up to {@code maxMessages} from the native event loop (headless measurement path). */
    public static int pumpMessages(int maxMessages) {
        return PumpMessages(maxMessages);
    }

    /**
     * Pumps a window surface's event loop once (driven from the SWT event loop). Returns
     * {@link #PUMP_CLOSE_REQUESTED} when the user asked to close and the window is still up, and any
     * other negative value once the window is gone, so the bridge can shut the SWT side down. On
     * Windows and Linux it takes no new event after about a frame, so it can return with some still
     * queued for the next call.
     */
    public static int pump(long context) {
        return Pump(context);
    }

    /**
     * Blocks in a window surface's event loop until an event is available or up to {@code millis}
     * milliseconds elapse, without consuming it (the next {@link #pump} dispatches it). Lets the SWT
     * idle wait park inside the OS event loop so input/window events wake it instantly.
     */
    public static void waitEvents(long context, int millis) {
        WaitEvents(context, millis);
    }

    /**
     * Ends a {@link #waitEvents} early, by giving the OS loop something to return for: an
     * application-defined event on Cocoa, a context wakeup on GTK, a thread message on Win32 — what
     * native SWT's {@code Display#wake} posts. Callable from any thread, which is the whole point:
     * the UI thread is the one blocked inside the wait.
     */
    public static void wake(long context) {
        Wake(context);
    }

    /** Sets a window surface's title. No-op for an embedded surface. */
    public static void setTitle(long context, String title) {
        SetTitle(context, title);
    }

    /** Window state: {@code 0} = restore/normal, {@code 1} = maximized, {@code 2} = minimized, {@code 3} = fullscreen. */
    public static void setState(long context, int state) {
        SetState(context, state);
    }

    /**
     * Shows or hides the window, keeping it and its engine alive either way.
     *
     * <p>A hidden shell has to stop showing a window, but destroying it is the wrong answer: a
     * toolkit hides and re-shows a shell freely during a layout, and each round trip would cost a
     * window rebuild -- a new engine, a lost position, and a client that has to be described from
     * scratch.
     */
    public static void setVisible(long context, boolean visible) {
        SetVisible(context, visible);
    }

    /**
     * Re-owns a window surface: {@code owner} is the surface of the window that now owns it, as in
     * {@link #initialize}, or 0 for none. No-op for an embedded surface.
     */
    public static void setOwner(long context, long owner) {
        SetOwner(context, owner);
    }

    /** No window, or one whose position cannot be told. */
    /**
     * Whether this surface's window currently has keyboard focus from the OS, i.e. is the key or
     * foreground window. False for a surface with no window of its own.
     *
     * <p>A Display cannot answer {@code getActiveShell()} from its own state: a shell being visible
     * says nothing about whether the OS considers its window active, and treating the two as the
     * same makes {@code setFocus()} succeed on a window the user is not looking at.
     */
    public static boolean isActive(long context) {
        return IsActive(context);
    }

    public static final long ORIGIN_UNKNOWN = Long.MIN_VALUE;

    /**
     * Where the window's <em>content</em> starts on screen, packed as {@code (x << 32) | (y &
     * 0xFFFFFFFF)}, or {@link #ORIGIN_UNKNOWN}.
     *
     * <p>Content rather than frame, so the title bar is already accounted for: a window-local point
     * plus this origin is a screen point, with nothing left to correct.
     */
    public static long getOrigin(long context) {
        return GetOrigin(context);
    }

    /** The x of a {@link #getOrigin} result. */
    public static int originX(long packed) {
        return (int) (packed >> 32);
    }

    /** The y of a {@link #getOrigin} result. */
    public static int originY(long packed) {
        return (int) packed;
    }

    public static final int WORK_AREA_UNKNOWN = Integer.MIN_VALUE;

    /**
     * The top of the work area of the monitor nearest the window rect {@code (x, y, w, h)}, in the
     * units {@link #setBounds} takes, or {@link #WORK_AREA_UNKNOWN}. Windows runner only.
     */
    public static int getWorkAreaTop(long context, int x, int y, int w, int h) {
        return GetWorkAreaTop(context, x, y, w, h);
    }

    /** How many values {@link #getMonitors} answers for each monitor. */
    public static final int MONITOR_VALUES = 9;

    /**
     * {@link #MONITOR_VALUES} for every monitor, the primary first: its bounds then its work area,
     * each as x, y, width, height in the units {@link #getOrigin} answers in, then its zoom in
     * percent. Null when the runner cannot tell. Linux runner only.
     */
    public static int[] getMonitors() {
        return GetMonitors();
    }

    /**
     * Draws every window of the process at {@code zoom} percent, a multiple of 100 as
     * {@link #getMonitors} answers it. X11 on the Linux runner only.
     */
    public static void setWindowSystemZoom(int zoom) {
        SetWindowSystemZoom(zoom);
    }

    public static final long CURSOR_UNKNOWN = Long.MIN_VALUE;

    /**
     * Where the OS pointer is, packed as {@link #getOrigin} packs a point, or {@link
     * #CURSOR_UNKNOWN}. In the logical pixels of the monitor under it, the units windows on that
     * monitor are placed in. Windows runner only.
     */
    public static long getCursorLocation() {
        return GetCursorLocation();
    }

    /** Moves the OS pointer to a point in {@link #getCursorLocation}'s units. Windows runner only. */
    public static boolean setCursorLocation(int x, int y) {
        return SetCursorLocation(x, y);
    }

    /**
     * The files the OS asked the application to open since the last call (Finder's Open With, a file
     * dropped on the Dock icon), or null when there are none. macOS runner only.
     */
    public static String[] takeOpenedDocuments() {
        return TakeOpenedDocuments();
    }

    /**
     * Points the native bridge at an external app-bundle directory (the EWT-owned combined
     * bundle: {@code <dir>/lib/libapp.so} + {@code <dir>/data/flutter_assets}). Must be
     * called before the first {@link #initialize}. Passing null/absent restores the default
     * (bridge-relative) lookup used by standalone Evolve.
     */
    public static void setBundleDir(String bundleDir) {
        SetBundleDir(bundleDir);
    }

    private static native void SetVisible(long context, boolean visible);

    private static native void SetOwner(long context, long owner);

    private static native long GetOrigin(long context);

    private static native int GetWorkAreaTop(long context, int x, int y, int w, int h);

    private static native int[] GetMonitors();

    private static native void SetWindowSystemZoom(int zoom);

    private static native long GetCursorLocation();

    private static native boolean SetCursorLocation(int x, int y);

    private static native String[] TakeOpenedDocuments();

    private static native boolean IsActive(long context);


    private static native void SetBundleDir(String bundleDir);

    // ---- JNI peers (symbols exported by flutter_bridge.swift / .cpp / .cc) ----

    private static native long Initialize(int port, long parent, long widgetId, String widgetName,
                                           String theme, int backgroundColor, int parentBackgroundColor,
                                           int width, int height, boolean csdEnabled,
                                           boolean impellerEnabled);

    private static native long GetView(long context);

    private static native void Dispose(long context);

    private static native void SetBounds(long context, int x, int y, int w, int h,
                                          int vx, int vy, int vw, int vh);

    private static native int PumpMessages(int maxMessages);

    private static native int Pump(long context);

    private static native void WaitEvents(long context, int millis);

    private static native void Wake(long context);

    private static native void SetTitle(long context, String title);

    private static native void SetState(long context, int state);
}
