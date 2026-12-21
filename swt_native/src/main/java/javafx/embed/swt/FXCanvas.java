package javafx.embed.swt;

import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.IntConsumer;
import java.util.function.IntSupplier;

import org.eclipse.swt.SWT;
import org.eclipse.swt.events.KeyEvent;
import org.eclipse.swt.events.MouseEvent;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.ImageData;
import org.eclipse.swt.graphics.PaletteData;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.graphics.Rectangle;
import org.eclipse.swt.widgets.Canvas;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Display;

import javafx.application.Platform;
import javafx.geometry.Rectangle2D;
import javafx.scene.Scene;
import javafx.scene.SnapshotParameters;
import javafx.scene.image.PixelFormat;
import javafx.scene.image.WritableImage;
import javafx.scene.transform.Scale;

import com.sun.javafx.cursor.CursorFrame;
import com.sun.javafx.embed.AbstractEvents;
import com.sun.javafx.embed.EmbeddedSceneInterface;
import com.sun.javafx.embed.EmbeddedStageInterface;
import com.sun.javafx.embed.HostInterface;
import com.sun.javafx.stage.EmbeddedWindow;

/**
 * SWT Evolve reimplementation of {@code javafx.embed.swt.FXCanvas} — the
 * SWT&lt;-&gt;JavaFX bridge.
 *
 * <p>Upstream OpenJFX's {@code FXCanvas} hosts a JavaFX {@link Scene} inside a
 * native SWT control: it drives the JavaFX <em>embedded-scene</em> contract
 * ({@link HostInterface} / {@link EmbeddedSceneInterface}), pulls the rendered
 * pixels, and blits them onto the SWT control via an SWT {@code PaintListener} +
 * {@code GC.drawImage}. Input is forwarded by reading SWT mouse/key events and
 * calling {@code scenePeer.mouseEvent(...)} / {@code keyEvent(...)}.</p>
 *
 * <p>SWT Evolve renders SWT through Flutter rather than native widgets, but it
 * faithfully implements the SWT API surface this class relies on:
 * {@code addPaintListener} delivers a {@code GC} whose {@code drawImage} is piped
 * to the Flutter canvas overlay, and Flutter pointer/key events are delivered
 * back as SWT mouse/key events. So the upstream rendering/input strategy works
 * unchanged here — the JavaFX scene is rendered off-screen and its pixels appear
 * on the Evolve canvas.</p>
 *
 * <h2>How this differs from upstream</h2>
 * <ul>
 *   <li><b>No window, whichever Glass backend.</b> Nothing here ever opens one: the
 *       scene is rasterised into an image by {@link Scene#snapshot}, never onto a
 *       screen, and all this canvas takes from Glass is the JavaFX thread and its
 *       pulses. So the host's own backend (Win/Gtk) serves, and Prism picks its own
 *       pipeline. Monocle/Headless is the <em>exception</em>, not the default — it does
 *       not ship with {@code javafx.graphics} and is absent from most host
 *       applications. It is asked for only where the host's backend cannot work at
 *       all: macOS, whose Glass seizes the main thread SWT runs its loop on, and a
 *       machine with no display server. See {@code needsMonocle()}. On Linux it is also
 *       taken wherever the host carries it; without it, on a desktop, Gtk Glass runs on
 *       the SWT thread, as upstream, since that thread already runs the process's GTK
 *       main loop. See {@code gtkGlassSharesSwtThread}.</li>
 *   <li><b>snapshot() rendering.</b> Under headless Monocle the embedded scene's
 *       {@code repaint()}/{@code getPixels()} pulse does not deliver frames, so we
 *       render with the synchronous {@link Scene#snapshot} API instead and cache
 *       the latest frame. The {@link EmbeddedWindow}/scene is still used for
 *       <em>input</em> forwarding and lifecycle. A snapshot is requested after
 *       scene set, resize, and every forwarded input event; when it completes the
 *       canvas is redrawn and {@link #paintControl} blits the cached frame.</li>
 *   <li><b>SWT-thread scene access.</b> Host applications build and mutate the JavaFX scene graph
 *       from the SWT thread, exactly as upstream {@code FXCanvas} allows by running JavaFX on that
 *       thread. Once a scene is hosted this canvas honours that contract by switching JavaFX to its
 *       single-thread model — the SWT thread becomes JavaFX's user thread, the separate Monocle
 *       thread is quiesced, and the SWT thread drains JavaFX's deferred-runnable queue itself — so
 *       scene-graph mutations on the SWT thread are legal, {@code Platform.runLater} still runs (on
 *       the SWT thread, as upstream), and this canvas renders from the SWT thread too. See
 *       {@link #adoptSwtThreadAsFxUserThread()}. (Amends ADR-019.)</li>
 *   <li><b>Pop-up windows on SWT shells.</b> A ComboBox list, a ContextMenu or a Tooltip opens
 *       a window of its own, which the headless backend never shows. Each is drawn on an SWT shell
 *       placed where JavaFX placed it, and takes pointer input there. See {@link FXCanvasPopups}.</li>
 * </ul>
 *
 * <p>Scope: a single interactive scene and its pop-up windows, with pointer + key forwarding,
 * resize, lifecycle and HiDPI rasterisation. IME and DnD are follow-ups.</p>
 */
public class FXCanvas extends Canvas {

    private static final AtomicBoolean TOOLKIT_STARTED = new AtomicBoolean(false);
    private static final AtomicBoolean UNAVAILABLE_WARNED = new AtomicBoolean(false);

    // Once a scene is hosted, JavaFX is switched to the upstream single-thread model — the SWT
    // Display thread becomes the FX user thread, the separate Monocle thread is quiesced, and the
    // SWT thread drains JavaFX's deferred-runnable queue itself (see FxPump). See
    // adoptSwtThreadAsFxUserThread(). Process-wide and idempotent: JavaFX has one toolkit and one
    // Toolkit.fxUserThread per JVM, so this is a global switch, not a per-canvas one.
    private static final AtomicBoolean SWT_THREAD_ADOPTED = new AtomicBoolean(false);
    // Releases the parked Monocle thread and the thread-owner fields it saved, so adoption is
    // reversible at JVM shutdown (and in tests). Set once, when adoption parks that thread.
    private static volatile java.util.concurrent.CountDownLatch monocleParkRelease;
    private static volatile Object parkedFxUserThread;    // the Monocle thread, restored on release
    private static volatile Object parkedGlassEventThread; // ditto, the glass event-thread owner

    // While adopted, the SWT thread services JavaFX's deferred-runnable queue by reposting a drain to
    // the Display. Held so release() can cancel it; null when not adopted or no Display drives it (a
    // Display-less test drives the drain directly via drainFxRunnables()). SWT-thread only.
    private static volatile Display pumpDisplay;
    private static volatile Runnable pumpTick;
    // How often the SWT thread drains queued FX runnables (Platform.runLater work, animation pulses)
    // while adopted. A frame's worth: responsive to runLater without busying the loop when idle.
    private static final int FX_PUMP_INTERVAL_MS = 16;

    // Created on demand, NOT in a field initializer. Instantiating it defines HostContainer,
    // which implements com.sun.javafx.embed.HostInterface — and a host that loads JavaFX into
    // its own ModuleLayer (e(fx)clipse does) never exports com.sun.javafx.* to this unnamed
    // module, so that definition throws IllegalAccessError. Eagerly, that error escaped from
    // `new FXCanvas(...)` and took down the host application's startup; an optional bridge must
    // not be able to do that. Deferred and guarded, an unreachable JavaFX degrades this canvas
    // to a blank one instead. See fxHostUnavailable / ensureHost().
    private HostContainer hostContainer;

    // Set once we know JavaFX can't be driven from here. Everything that would touch the FX
    // toolkit checks it, so a degraded canvas never throws.
    private boolean fxHostUnavailable;

    private volatile EmbeddedWindow stage;
    private volatile Scene scene;

    private volatile EmbeddedStageInterface stagePeer;
    private volatile EmbeddedSceneInterface scenePeer;

    // The shells that draw the pop-up windows the scene opens, where the headless backend runs
    // JavaFX. SWT-thread only.
    private FXCanvasPopups popups;

    // Where the embedded stage was last told it sits on the display, so JavaFX's screen coordinates
    // are the display's: a pop-up is placed from them. SWT-thread only.
    private EmbeddedStageInterface locatedPeer;
    private int stageX;
    private int stageY;

    // Latest rendered frame (ARGB, row-major), produced on the FX thread by a
    // snapshot and consumed on the SWT thread by paintControl. Guarded by 'this'.
    // Its size is in pixels, the canvas's (pWidth/pHeight) in points: they differ on a scaled display.
    // Package-private so FXCanvasPixelDensityNativeTest can read the frame's pixels.
    int[] framePixels;
    int frameWidth;
    int frameHeight;

    private int pWidth;
    private int pHeight;

    private final AtomicBoolean snapshotPending = new AtomicBoolean(false);

    // SWT buttons currently held down (bitmask of SWT.BUTTON1/2/3), tracked across
    // MouseDown/MouseUp so a MouseMove can be classified as a drag — Evolve omits the
    // button bits from a move's stateMask. SWT-thread only.
    private int buttonsDown;

    // Whether the embedded JavaFX stage has been activated (focused). The scene's focus
    // owner (e.g. a TextField) only shows a caret / accepts typing while the stage is
    // focused. Activated once the canvas size is known. FX-thread only.
    private boolean stageActivated;

    // Repaints driven by JavaFX's own animation pulses (e.g. a TextField caret blink), so
    // animations run without needing a mouse/key event. The listener snapshots SYNCHRONOUSLY
    // (never via Platform.runLater) — a runLater would itself trigger another pulse and spin a
    // self-sustaining loop even when idle. With no active animation no pulse fires, so this
    // stays idle. FX-thread only.
    private final Runnable pulseListener = this::onScenePulse;
    private Scene pulseScene;
    private long lastPulseSnapshotNanos;
    private boolean inSnapshot;

    // Cap pulse-driven snapshots (~30 fps). An active animation pulses at ~60 fps, but a caret
    // blink / typical transition needs far less and each snapshot is a full software render.
    static final long PULSE_MIN_INTERVAL_NANOS = 33_000_000L;

    public FXCanvas(Composite parent, int style) {
        super(parent, style);
        // Stays in the constructor: paintControl posts to the FX thread, and a paint can
        // arrive before the first setScene(), so the toolkit has to be up by then. Guarded
        // because JavaFX may be absent entirely (the javafx.* imports are optional).
        try {
            startToolkit(getDisplay());
        } catch (Throwable t) {
            fxHostUnavailable = true;
            warnUnavailable(t);
        }
        installAwtDispatchMerge();

        addPaintListener(this::paintControl);
        addListener(SWT.Dispose, e -> dispose0());

        // Input forwarding — Evolve delivers these SWT events from Flutter.
        addListener(SWT.MouseDown, e -> {
            MouseEvent me = new MouseEvent(e);
            buttonsDown |= swtButtonMask(me.button);
            // Take SWT keyboard focus so KeyDown/KeyUp are delivered here and can be
            // forwarded to the focused JavaFX node (e.g. a TextField).
            forceFocus();
            sendMouseEventToFX(me, AbstractEvents.MOUSEEVENT_PRESSED);
            requestSnapshot();
        });
        addListener(SWT.MouseUp, e -> {
            MouseEvent me = new MouseEvent(e);
            buttonsDown &= ~swtButtonMask(me.button);
            sendMouseEventToFX(me, AbstractEvents.MOUSEEVENT_RELEASED);
            requestSnapshot();
        });
        addListener(SWT.MouseMove, e -> {
            // Evolve does not carry the pressed-button bits in a MouseMove's stateMask, so a
            // drag would otherwise look like a plain move and controls like Slider/ScrollBar
            // wouldn't track. Classify from the button state we track on MouseDown/MouseUp.
            MouseEvent me = new MouseEvent(e);
            sendMouseEventToFX(me, buttonsDown != 0
                    ? AbstractEvents.MOUSEEVENT_DRAGGED : AbstractEvents.MOUSEEVENT_MOVED);
            requestSnapshot();
        });
        addListener(SWT.MouseEnter, e -> { sendMouseEventToFX(new MouseEvent(e), AbstractEvents.MOUSEEVENT_ENTERED); requestSnapshot(); });
        addListener(SWT.MouseExit, e -> { sendMouseEventToFX(new MouseEvent(e), AbstractEvents.MOUSEEVENT_EXITED); requestSnapshot(); });
        addListener(SWT.MouseDoubleClick, e -> { sendMouseEventToFX(new MouseEvent(e), AbstractEvents.MOUSEEVENT_PRESSED); requestSnapshot(); });
        addListener(SWT.KeyDown, e -> { sendKeyEventToFX(new KeyEvent(e), SWT.KeyDown); requestSnapshot(); });
        addListener(SWT.KeyUp, e -> { sendKeyEventToFX(new KeyEvent(e), SWT.KeyUp); requestSnapshot(); });
    }

    // Canvas/Composite already allow subclassing; keep explicit for clarity.
    @Override
    protected void checkSubclass() {
    }

    /**
     * Sets the JavaFX scene hosted by this canvas. Mirrors upstream
     * {@code FXCanvas.setScene}: the embedded stage is created lazily on the FX
     * application thread and bound to this host.
     */
    public void setScene(final Scene newScene) {
        checkWidget();
        this.scene = newScene;
        if (!ensureHost()) {
            // Degraded: the scene is kept so getScene() stays coherent, but nothing is
            // handed to JavaFX and the canvas renders nothing.
            return;
        }
        // Switch to the SWT-thread single-thread model BEFORE the embedded window exists, so that
        // once setScene returns the host can keep building and mutating the scene graph on the SWT
        // thread (the upstream FXCanvas contract) without tripping checkFxUserThread. Fail-closed: if
        // adoption is unavailable the work below still runs, on the separate FX thread, as before.
        if (newScene != null && adoptSwtThreadAsFxUserThread()) {
            // Parking the Monocle thread stopped it draining Platform.runLater; the SWT thread now
            // drives that drain so the host's (and JavaFX's own) deferred work keeps running.
            startFxPump(getDisplaySafe());
        }
        if (popups != null && newScene == null) {
            popups.dispose();
            popups = null;
        }
        // Pop-up windows are native windows on every backend but the headless one, which shows none.
        FXCanvasPopups attachPopups = null;
        if (popups == null && newScene != null && needsMonocle() && monocleAvailable() && FxDispatch.READY) {
            popups = attachPopups = new FXCanvasPopups(this, () -> stage, () -> {
                EmbeddedStageInterface peer = stagePeer;
                if (peer != null) {
                    peer.focusUngrab();
                }
            });
        }
        final FXCanvasPopups toAttach = attachPopups;
        runOnFxThread(() -> {
            if (pulseScene != null) {
                pulseScene.removePostLayoutPulseListener(pulseListener);
                pulseScene = null;
            }
            if (stage == null && newScene != null) {
                stage = new EmbeddedWindow(hostContainer);
                stage.show();
            }
            if (stage != null) {
                stage.setScene(newScene);
            }
            if (stage != null && newScene == null) {
                stage.hide();
                stage = null;
            }
            if (toAttach != null) {
                toAttach.attach();
            }
            if (newScene != null) {
                // Repaint on the scene's own animation pulses (caret blink, transitions).
                newScene.addPostLayoutPulseListener(pulseListener);
                pulseScene = newScene;
                snapshotNow();
            }
        });
    }

    public Scene getScene() {
        checkWidget();
        return scene;
    }

    /**
     * Requests a fresh render of the hosted scene. Call this after changing the
     * scene from <em>outside</em> the canvas's own input path — e.g. an SWT control
     * (on the SWT thread) or app code mutating a JavaFX node — so the change appears
     * without needing a mouse/key event over the canvas.
     *
     * <p>This canvas renders headlessly and only re-snapshots on forwarded input
     * (and scene-set/resize); under the headless toolkit there is no reliable
     * per-frame "scene changed" callback, and snapshotting on every JavaFX pulse
     * spins a render loop even when idle. So programmatic edits explicitly ask for a
     * frame here. Coalesced and thread-safe; the actual render runs on the FX thread.
     * Redundant calls are cheap — an unchanged frame is rendered but not repainted.</p>
     *
     * <p>JavaFX animations (e.g. a focused TextField's caret blink) repaint on their own via
     * the scene's animation pulses — see {@link #onScenePulse}; this is only for changes that
     * don't go through input or an animation.</p>
     */
    public void refresh() {
        requestSnapshot();
    }

    /**
     * Post-layout pulse callback. JavaFX fires pulses while a scene animates (caret blink,
     * transitions); repaint on those — throttled to ~30 fps — so animations are visible without
     * a mouse/key event. Snapshots synchronously: routing through {@link #requestSnapshot} (a
     * {@code Platform.runLater}) would re-trigger a pulse and spin a self-sustaining loop even
     * when idle. When nothing animates, no pulse fires and this never runs.
     */
    private void onScenePulse() {
        long now = System.nanoTime();
        if (now - lastPulseSnapshotNanos < PULSE_MIN_INTERVAL_NANOS) {
            return;
        }
        lastPulseSnapshotNanos = now;
        snapshotNow();
    }

    // ---- JavaFX toolkit bootstrap (headless / offscreen) -------------------

    /**
     * Creates the {@link HostContainer} on first use, and reports whether this canvas can
     * drive JavaFX at all.
     *
     * <p>This is the single place {@code HostContainer} is instantiated, which matters: that
     * instantiation is what forces the JVM to define a class implementing
     * {@code com.sun.javafx.embed.HostInterface}. When the host application loads JavaFX into
     * its own {@code ModuleLayer} — e(fx)clipse's {@code FXClassLoader} does — {@code
     * javafx.graphics} exports its {@code com.sun.javafx.*} packages to that layer only, never
     * to this bundle's unnamed module, and the definition fails with {@link IllegalAccessError}.
     * Command-line {@code --add-exports} does not help: it only applies to the boot layer.</p>
     *
     * <p>Rather than let that escape and abort the host application's startup, we record it and
     * degrade: the canvas stays blank and every FX-touching path becomes a no-op.</p>
     *
     * @return {@code true} if the JavaFX embedding internals are reachable
     */
    private boolean ensureHost() {
        if (hostContainer != null) {
            return true;
        }
        if (fxHostUnavailable) {
            return false;
        }
        openFxInternals();
        try {
            hostContainer = new HostContainer();
            return true;
        } catch (Throwable t) {
            fxHostUnavailable = true;
            warnUnavailable(t);
            return false;
        }
    }

    /** Packages {@code HostContainer} and the embedded-stage plumbing need to reach. */
    private static final String[] FX_EMBED_PACKAGES = {
        "com.sun.javafx.embed",
        "com.sun.javafx.cursor",
        "com.sun.javafx.stage",
        "com.sun.javafx.application",
        "com.sun.javafx.tk",
        "com.sun.javafx.scene",
    };

    // Packages the SWT-thread input dispatch reaches by *deep* reflection — reading the
    // private Toolkit.fxUserThread, the private Application.eventThread and the protected
    // GlassScene.sceneListener. setAccessible on a non-public member of a named module needs the
    // package opened, not merely exported. Both thread fields are repointed together: Scene's mouse
    // processing gates on Toolkit.checkFxUserThread AND com.sun.glass.ui.Application.checkEventThread,
    // which read *different* static fields, so pointing only one still throws on the other.
    // com.sun.glass.ui.monocle holds the runnable queue FxPump drains: left closed, the SWT thread
    // is never adopted and a host's own JavaFX calls from an SWT listener fail the thread check.
    private static final String[] FX_DISPATCH_OPEN_PACKAGES = {
        "com.sun.javafx.tk",
        "com.sun.javafx.tk.quantum",
        "com.sun.glass.ui",
        "com.sun.glass.ui.monocle",
    };

    // Longest the SWT thread will wait for the JavaFX thread to reach the parking point before an
    // input event gives up and falls back to the async peer path. The FX thread is idle between
    // pulses, so it parks in well under a frame; this is only a safety valve against a wedged one.
    private static final long FX_PARK_TIMEOUT_MS = 2000L;

    private static final java.util.concurrent.atomic.AtomicBoolean FX_OPEN_TRIED =
            new java.util.concurrent.atomic.AtomicBoolean();

    /**
     * Adds the embedding packages of the host's {@code javafx.graphics} to this bundle's module, so
     * that defining {@code HostContainer implements HostInterface} passes the JVM's access check.
     *
     * <p>Command-line {@code --add-exports} cannot do this: it is applied to the boot layer, while a
     * host like e(fx)clipse builds its own {@code ModuleLayer} at runtime. Mutating the {@code Module}
     * object works whatever layer it lives in — but {@code Module.addExports} is caller-sensitive, so
     * we go through {@code implAddExports}, which needs {@code java.lang} opened to us. That one flag
     * <em>does</em> work from the command line, because {@code java.base} is always in the boot
     * layer:</p>
     *
     * <pre>--add-opens=java.base/java.lang=ALL-UNNAMED</pre>
     *
     * <p>Without it this is a no-op and the canvas degrades to blank exactly as before.</p>
     */
    private static void openFxInternals() {
        if (!FX_OPEN_TRIED.compareAndSet(false, true)) {
            return;
        }
        try {
            Module fx = Platform.class.getModule();
            Module self = FXCanvas.class.getModule();
            // JavaFX on the classpath lands in the unnamed module, where no access control applies.
            if (!fx.isNamed()) {
                return;
            }
            java.lang.reflect.Method implAddExports =
                    Module.class.getDeclaredMethod("implAddExports", String.class, Module.class);
            implAddExports.setAccessible(true);
            for (String pkg : FX_EMBED_PACKAGES) {
                if (fx.getPackages().contains(pkg) && !fx.isExported(pkg, self)) {
                    implAddExports.invoke(fx, pkg, self);
                }
            }
            java.lang.reflect.Method implAddOpens =
                    Module.class.getDeclaredMethod("implAddOpens", String.class, Module.class);
            implAddOpens.setAccessible(true);
            for (String pkg : FX_DISPATCH_OPEN_PACKAGES) {
                if (fx.getPackages().contains(pkg) && !fx.isOpen(pkg, self)) {
                    implAddOpens.invoke(fx, pkg, self);
                }
            }
        } catch (Throwable t) {
            // Left closed — ensureHost() will report the blank canvas with the real cause.
            System.err.println("[FXCanvas] could not open JavaFX internals to this bundle "
                    + "(add --add-opens=java.base/java.lang=ALL-UNNAMED to enable): " + t);
        }
    }

    /** Explains the blank canvas once per JVM — otherwise it is undiagnosable. */
    private static void warnUnavailable(Throwable cause) {
        if (UNAVAILABLE_WARNED.compareAndSet(false, true)) {
            System.err.println("[FXCanvas] JavaFX embedding disabled — this canvas will stay blank. "
                    + "The JavaFX internals (com.sun.javafx.*) are not reachable from this bundle, "
                    + "which happens when the host application loads JavaFX into its own ModuleLayer. "
                    + "Cause: " + cause);
        }
    }

    private static void startToolkit(Display display) {
        if (!TOOLKIT_STARTED.compareAndSet(false, true)) {
            return;
        }
        // The host's own Glass backend is the normal path. Nothing here ever opens a
        // window: the scene is rasterised into an image by snapshot(), never onto a
        // screen, so Win/Mac/Gtk all serve — all this canvas takes from Glass is the
        // JavaFX thread and its pulses.
        //
        // Monocle is the exception, for a machine with no display at all to talk to.
        // It does not ship with javafx.graphics — only a separate artifact carries it —
        // so it is absent from practically every host application, and naming it
        // unconditionally made Glass resolve com.sun.glass.ui.monocle.MonoclePlatformFactory,
        // fail, and hand back a null factory, leaving every canvas in the product blank.
        //
        // Anywhere this reads the machine wrong, -Dglass.platform on the command line still
        // wins — every write below is set-if-absent.
        if (needsMonocle() && monocleAvailable()) {
            setIfAbsent("glass.platform", "Monocle");
            setIfAbsent("monocle.platform", "Headless");
            // Nothing is going to hand a headless Glass a GPU, so the software pipeline is
            // the only one that can serve. With a real backend, let Prism choose (d3d/es2,
            // falling back to sw by itself where there is no usable device).
            setIfAbsent("prism.order", "sw");
            // A pop-up window is moved back inside the screen it would overflow, and the headless
            // screen is 1280x800 unless told otherwise: on a larger display every pop-up past that
            // edge would open away from what it belongs to.
            setIfAbsent("headless.geometry", headlessGeometry(display == null ? null : display.getBounds()));
        } else if (gtkGlassSharesSwtThread(System.getProperty("os.name", ""), dev.equo.swt.ConfigFlags.isDesktopMode())) {
            shareGtkWithGlass();
            keepWindowScale(FXCanvas::startPlatform, FXCanvas::windowSystemZoom, dev.equo.swt.FlutterNative::setWindowSystemZoom);
            return;
        }
        startPlatform();
    }

    private static void startPlatform() {
        setIfAbsent("prism.vsync", "false");
        try {
            Platform.startup(() -> {});
        } catch (IllegalStateException alreadyStarted) {
            // Toolkit already running — fine.
        }
    }

    /**
     * Whether the host's own Glass backend cannot drive this canvas, so the headless one is
     * the only candidate left.
     *
     * <p><b>macOS.</b> Glass there adopts the <em>main</em> thread as the JavaFX application
     * thread — the same thread SWT runs its event loop on — and offers no alternative. That
     * loop is pure Java: {@code DartDisplay.readAndDispatch()} runs timers, paints and async
     * messages and then parks in {@code sleep()} on a semaphore, so it never services the
     * native run loop Glass posts to and no {@code Platform.runLater} ever runs. Measured on a
     * live application: the main thread renamed "JavaFX Application Thread" and parked in
     * {@code DartDisplay.sleep}, with not a single frame drawn. It is the same dead end that
     * {@code javafx.embed.isEventThread=true} leads to, reached without asking for it.</p>
     *
     * <p><b>No display server.</b> A CI worker has nothing for a native backend to talk to.</p>
     */
    /**
     * Claims the AWT dispatch slot for the SWT thread, which is what upstream {@code FXCanvas}
     * achieves by running JavaFX on that thread and what a host in single-UI-thread mode relies
     * on.
     *
     * <p>Evolve keeps JavaFX on its own thread except on a Linux desktop without Monocle, where it
     * shares the SWT thread (see {@link #gtkGlassSharesSwtThread(String, boolean)}). Elsewhere
     * running it on the SWT thread is a measured dead end: Glass posts to a native run loop this
     * display never services (see {@link #needsMonocle()}). But a host's AWT/SWT bridge does not
     * ask where JavaFX runs; it asks
     * {@code SwingUtilities.isEventDispatchThread()}, and on that answer it chooses between
     * running its work inline on the SWT thread and posting it to whichever thread the dispatcher
     * names. Measured in a host RCP product: answered "no", it posts to the JavaFX thread, that
     * work calls {@code Display.syncExec}, and the SWT thread is already blocked waiting for it —
     * a cycle with no monitors, so nothing reports a deadlock.
     *
     * <p>The two questions are separable, so this answers only the second one.
     *
     * <p><b>Why here and not earlier.</b> A host may issue an unguarded
     * {@code SwingUtilities.invokeAndWait} from the SWT thread before any of this exists —
     * measured, one does, to push its own {@code EventQueue} — and that call throws outright
     * ({@code EventQueue.java:1353}) once the SWT thread answers as the dispatch thread. Upstream
     * is safe from it because its dispatcher arrives with the first {@code FXCanvas}, after such
     * set-up has run. Installing here inherits that ordering rather than inventing one.
     *
     * <p>Gated on the host asking for a single UI thread, so an ordinary SWT/JavaFX application
     * neither loads AWT nor has its dispatch redirected. Fails closed.
     */
    private void installAwtDispatchMerge() {
        if (fxHostUnavailable || !Boolean.getBoolean("javafx.embed.singleThread")) {
            return;
        }
        try {
            dev.equo.swt.awt.EvolveSwingHost.installDispatchMergeOn(getDisplay());
        } catch (Throwable notInstallable) {
            // An absent interop API leaves AWT dispatching however it would by default.
        }
    }

    private static boolean needsMonocle() {
        String os = System.getProperty("os.name", "").toLowerCase(java.util.Locale.ROOT);
        if (os.contains("mac")) {
            return true;
        }
        if (os.startsWith("windows")) {
            return false;
        }
        // Linux: Monocle wherever the host carries it. Without it, the Gtk backend serves only on
        // the desktop, where it shares the SWT thread (see gtkGlassSharesSwtThread).
        return true;
    }

    /** Sets Glass Gtk up to run in the process whose GTK this canvas's desktop window already uses. */
    static void shareGtkWithGlass() {
        // The SWT thread already runs the process's GTK main loop. Glass Gtk on a thread of its
        // own would run a second loop on the same default main context, and the two block each
        // other; on the SWT thread, as upstream FXCanvas runs it, SWT's loop dispatches its work.
        setIfAbsent("javafx.embed.isEventThread", "true");
        // Upstream FXCanvas declares itself so. Some vendors' JavaFX builds then set GDK's window scale
        // to SWT's device zoom instead of 1, so it never changes; OpenJFX's own ignores the type, and
        // keepWindowScale puts the scale back.
        setIfAbsent("com.sun.javafx.application.type", "FXCanvas");
    }

    /**
     * Runs {@code start}, then gives the window system back the zoom it had. OpenJFX's Gtk Glass sets
     * GDK's window scale to 1 as it starts, for every window of the process, before
     * {@code Platform.startup} returns on the SWT thread.
     *
     * @param zoom    the zoom in percent, 0 when unknown
     */
    static void keepWindowScale(Runnable start, IntSupplier zoom, IntConsumer setZoom) {
        int before = zoom.getAsInt();
        try {
            start.run();
        } finally {
            if (before > 0 && zoom.getAsInt() != before) setZoom.accept(before);
        }
    }

    /** The primary monitor's zoom in percent, 0 when the runner cannot tell. */
    private static int windowSystemZoom() {
        int[] monitors = dev.equo.swt.FlutterNative.getMonitors();
        return monitors == null || monitors.length < dev.equo.swt.FlutterNative.MONITOR_VALUES
                ? 0 : monitors[dev.equo.swt.FlutterNative.MONITOR_VALUES - 1];
    }

    /**
     * Whether JavaFX's Gtk Glass has to run on the SWT thread: true on a Linux desktop, whose SWT
     * thread runs the process's GTK main loop.
     */
    static boolean gtkGlassSharesSwtThread(String osName, boolean desktopMode) {
        return desktopMode && osName.toLowerCase(java.util.Locale.ROOT).startsWith("linux");
    }

    /**
     * Whether this JavaFX carries the headless Monocle Glass platform.
     *
     * <p>Probed through the loader that defined {@code javafx.application.Platform}, because
     * that is the loader Glass itself resolves the platform factory with — under OSGi, or when
     * the host loads JavaFX into its own {@code ModuleLayer}, it is not this bundle's.</p>
     */
    private static boolean monocleAvailable() {
        try {
            Class.forName("com.sun.glass.ui.monocle.MonoclePlatformFactory", false,
                    Platform.class.getClassLoader());
            return true;
        } catch (Throwable notThere) {
            return false;
        }
    }

    // Large enough that a browser resized after start-up still fits, without paying for a screen
    // buffer the size of every monitor ever made: the headless screen holds one, 4 bytes a pixel.
    private static final int MIN_HEADLESS_WIDTH = 2560;
    private static final int MIN_HEADLESS_HEIGHT = 1600;

    /** The headless screen geometry ({@code WxH-depth}) that covers {@code displayBounds}. */
    static String headlessGeometry(Rectangle displayBounds) {
        int w = MIN_HEADLESS_WIDTH;
        int h = MIN_HEADLESS_HEIGHT;
        if (displayBounds != null) {
            w = Math.max(w, displayBounds.x + displayBounds.width);
            h = Math.max(h, displayBounds.y + displayBounds.height);
        }
        return w + "x" + h + "-32";
    }

    private static void setIfAbsent(String key, String value) {
        if (System.getProperty(key) == null) {
            System.setProperty(key, value);
        }
    }

    // ---- Rendering: snapshot on FX thread, blit on SWT thread --------------

    /** Coalesced request to (re)render the scene on the FX thread. */
    private void requestSnapshot() {
        if (scene == null || fxHostUnavailable) {
            return;
        }
        if (snapshotPending.compareAndSet(false, true)) {
            postToFxThread(() -> {
                snapshotPending.set(false);
                snapshotNow();
            });
        }
    }

    /** The pixels a canvas extent of {@code points} takes at {@code scale} pixels per point. */
    static int pixelExtent(int points, double scale) {
        return scale == 1.0 ? points : Math.max(1, (int) Math.round(points * scale));
    }

    /**
     * Rasterises {@code s} at {@code scale} pixels per point over a {@code w}x{@code h}-point area,
     * as ARGB pixels ({@link #pixelExtent} of each side). Must run on the FX thread.
     */
    static int[] snapshotArgb(Scene s, javafx.scene.paint.Paint fill, int w, int h, double scale) {
        int pw = pixelExtent(w, scale), ph = pixelExtent(h, scale);
        WritableImage img = new WritableImage(pw, ph);
        if (pw == w && ph == h && java.util.Objects.equals(fill, s.getFill())) {
            s.snapshot(img);
        } else {
            // Scene.snapshot() takes no transform, so the root is snapshotted instead, with the fill
            // behind it and a viewport (post-transform) pinned to the area.
            SnapshotParameters params = new SnapshotParameters();
            if (pw != w || ph != h) {
                params.setTransform(new Scale(scale, scale));
            }
            params.setViewport(new Rectangle2D(0, 0, pw, ph));
            params.setFill(fill);
            s.getRoot().snapshot(params, img);
        }
        int[] px = new int[pw * ph];
        img.getPixelReader().getPixels(0, 0, pw, ph, PixelFormat.getIntArgbInstance(), px, 0, pw);
        return px;
    }

    /** Draws an opaque ARGB frame of {@code pw}x{@code ph} pixels into {@code dw}x{@code dh} points of {@code gc}. */
    static void drawFrame(org.eclipse.swt.graphics.GC gc, Display display, int[] px, int pw, int ph, int dw, int dh) {
        // snapshot() returns ARGB; render as opaque RGB (alpha dropped).
        PaletteData palette = new PaletteData(0x00ff0000, 0x0000ff00, 0x000000ff);
        ImageData imageData = new ImageData(pw, ph, 32, palette);
        imageData.setPixels(0, 0, pw * ph, px, 0);
        Image image = new Image(display, imageData);
        try {
            gc.drawImage(image, 0, 0, pw, ph, 0, 0, dw, dh);
        } finally {
            image.dispose();
        }
    }

    /** Renders the current scene synchronously. Must run on the FX thread. */
    private void snapshotNow() {
        Scene s = scene;
        if (s == null) {
            return;
        }
        int w = pWidth, h = pHeight;
        if (w <= 0 || h <= 0) {
            return;
        }
        if (inSnapshot) {
            // Re-entrancy guard: snapshot() can itself fire a pulse, which would re-enter via
            // onScenePulse(). Bail rather than nest a render inside a render.
            return;
        }
        inSnapshot = true;
        try {
            // Force a CSS + layout pass at the current size before rendering. The
            // embedded scene's setSize() is asynchronous, so relying on it alone
            // can snapshot a stale (e.g. collapsed) layout; resizing the root and
            // applying CSS/layout here makes every frame correctly laid out.
            javafx.scene.Parent root = s.getRoot();
            if (root != null) {
                root.resize(w, h);
                root.applyCss();
                root.layout();
            }
            // The blit composites this frame at the pixel density the UI is drawn at, so a frame
            // taken at the point size would be magnified there and come out soft.
            double scale = root == null ? 1.0 : dev.equo.swt.Config.rasterScale();
            int pw = pixelExtent(w, scale), ph = pixelExtent(h, scale);
            int[] px = snapshotArgb(s, s.getFill(), w, h, scale);
            // Only repaint when the frame actually changed. Repainting on every
            // render would spam the SWT canvas with Paint events (and re-blits)
            // even when nothing on screen differs.
            boolean changed;
            synchronized (this) {
                changed = frameWidth != pw || frameHeight != ph
                        || framePixels == null || !java.util.Arrays.equals(framePixels, px);
                if (changed) {
                    framePixels = px;
                    frameWidth = pw;
                    frameHeight = ph;
                }
            }
            if (!changed) {
                return;
            }
            debugFrame(px, pw, ph);
        } catch (Throwable t) {
            // A failed render should never take down the host app.
            System.err.println("[FXCanvas] snapshot failed: " + t);
            return;
        } finally {
            inSnapshot = false;
        }
        Display display = getDisplaySafe();
        if (display != null) {
            display.asyncExec(() -> {
                if (!isDisposed()) {
                    redraw();
                }
            });
        }
    }

    private void paintControl(org.eclipse.swt.events.PaintEvent pe) {
        Rectangle area = getClientArea();
        int w = area.width;
        int h = area.height;
        if (w <= 0 || h <= 0) {
            return;
        }
        boolean resized = w != pWidth || h != pHeight;
        if (resized) {
            pWidth = w;
            pHeight = h;
            final int fw = w, fh = h;
            // Degraded: no toolkit to post to, and nothing to resize.
            if (fxHostUnavailable) {
                return;
            }
            runOnFxThread(() -> {
                if (stagePeer != null) {
                    stagePeer.setSize(fw, fh);
                    // setEmbeddedStage usually runs before the first paint (size still 0) and
                    // skips activation; activate now that the size is known, otherwise the scene
                    // stays unfocused — no caret and no typing in a TextField.
                    if (!stageActivated) {
                        stagePeer.setFocused(true, AbstractEvents.FOCUSEVENT_ACTIVATED);
                        stageActivated = true;
                    }
                }
                if (scenePeer != null) scenePeer.setSize(fw, fh);
                snapshotNow();
            });
        }

        final int[] px;
        final int pw, ph;
        synchronized (this) {
            px = framePixels;
            pw = frameWidth;
            ph = frameHeight;
        }
        if (px == null || pw <= 0 || ph <= 0) {
            return;
        }
        if (!resized) {
            // A zoom change that leaves the canvas size alone takes no frame by itself.
            double scale = dev.equo.swt.Config.rasterScale();
            if (pw != pixelExtent(w, scale) || ph != pixelExtent(h, scale)) {
                requestSnapshot();
            }
        }

        drawFrame(pe.gc, getDisplay(), px, pw, ph, pWidth, pHeight);
        if (DEBUG && drawCount++ < 3) {
            System.err.println("[FXCanvas] drawImage frame " + pw + "x" + ph + " -> " + pWidth + "x" + pHeight);
        }
    }

    // ---- Debug instrumentation (enable with -Dfxcanvas.debug=true) ----------

    private static final boolean DEBUG = "true".equals(System.getProperty("fxcanvas.debug"));
    private int drawCount;
    private int debugFrameCount;

    private void debugFrame(int[] argb, int w, int h) {
        if (!DEBUG || debugFrameCount++ > 8) {
            return;
        }
        try {
            java.awt.image.BufferedImage bi =
                    new java.awt.image.BufferedImage(w, h, java.awt.image.BufferedImage.TYPE_INT_RGB);
            bi.setRGB(0, 0, w, h, argb, 0, w);
            String path = System.getProperty("fxcanvas.debug.out",
                    System.getProperty("java.io.tmpdir") + "/fxcanvas_frame.png");
            javax.imageio.ImageIO.write(bi, "png", new java.io.File(path));
            System.err.println("[FXCanvas] wrote first in-process frame " + w + "x" + h + " to " + path);
        } catch (Throwable t) {
            System.err.println("[FXCanvas] debugFrame failed: " + t);
        }
    }

    private Display getDisplaySafe() {
        try {
            Display d = getDisplay();
            return (d == null || d.isDisposed()) ? null : d;
        } catch (Throwable t) {
            return null;
        }
    }

    // ---- Input translation --------------------------------------------------

    private void sendMouseEventToFX(MouseEvent me, int embedMouseType) {
        EmbeddedSceneInterface peer = scenePeer;
        if (peer == null) {
            return;
        }
        updateStageLocation();
        Point abs = toDisplay(me.x, me.y);
        int stateMask = me.stateMask;
        // Button-down state comes from buttonsDown (updated on MouseDown/MouseUp before this
        // call), not me.stateMask, which Evolve doesn't populate during a drag/move.
        boolean primaryDown = (buttonsDown & SWT.BUTTON1) != 0;
        boolean middleDown = (buttonsDown & SWT.BUTTON2) != 0;
        boolean secondaryDown = (buttonsDown & SWT.BUTTON3) != 0;
        int button = embedButton(me.button, embedMouseType);
        boolean shift = (stateMask & SWT.SHIFT) != 0;
        boolean control = (stateMask & SWT.CONTROL) != 0;
        boolean alt = (stateMask & SWT.ALT) != 0;
        boolean meta = (stateMask & SWT.COMMAND) != 0;
        // Press/release are the events that make Scene synthesise a MOUSE_CLICKED, so an
        // application's click handler fires here. Dispatch those on the SWT thread so a handler
        // that calls SWT/JFace — e.g. a link whose handler opens a JFace preference dialog — runs
        // on the display thread instead of the FX thread, where DartShell's constructor would
        // reject it with "Invalid thread access" (thrown to nowhere on the FX thread). Moves/drags
        // stay on the async peer path: they fire no such handler and run far more often, so their
        // per-event FX-thread parking cost is not worth paying. Any failure degrades to that same
        // async path — today's behaviour.
        boolean discrete = embedMouseType == AbstractEvents.MOUSEEVENT_PRESSED
                || embedMouseType == AbstractEvents.MOUSEEVENT_RELEASED;
        if (discrete && dispatchMouseOnSwtThread(peer, embedMouseType, button,
                primaryDown, middleDown, secondaryDown,
                me.x, me.y, abs.x, abs.y, shift, control, alt, meta)) {
            return;
        }
        peer.mouseEvent(embedMouseType, button,
                primaryDown, middleDown, secondaryDown,
                false, false,
                me.x, me.y, abs.x, abs.y,
                shift, control, alt, meta,
                secondaryDown);
    }

    /**
     * Tells the embedded stage where the canvas sits on the display. A pop-up is placed in screen
     * coordinates from its owner's window position, so without this every pop-up opens as though
     * the canvas were at the display's origin. Pointer events reach here before any press that can
     * open one, which keeps it current without listening to every ancestor's moves.
     */
    private void updateStageLocation() {
        EmbeddedStageInterface peer = stagePeer;
        if (peer == null) {
            return;
        }
        Point origin = toDisplay(0, 0);
        if (peer != locatedPeer || origin.x != stageX || origin.y != stageY) {
            locatedPeer = peer;
            stageX = origin.x;
            stageY = origin.y;
            peer.setLocation(origin.x, origin.y);
        }
    }

    /** The shells drawing this canvas's open pop-up windows. Package-visible for the tests. */
    java.util.List<org.eclipse.swt.widgets.Shell> popupShells() {
        return popups == null ? java.util.List.of() : popups.shells();
    }

    /**
     * The Glass-side listener a scene's input enters through ({@code GlassScene.sceneListener}), for
     * any scene with a window: the canvas's own or a pop-up's. Null if unreachable or not yet wired.
     */
    static Object sceneListenerOf(Scene scene) {
        if (scene == null || !FxDispatch.READY || FxDispatch.SCENE_PEER == null) {
            return null;
        }
        try {
            Object peer = FxDispatch.SCENE_PEER.invoke(null, scene);
            return peer == null || !FxDispatch.SCENE_LISTENER.getDeclaringClass().isInstance(peer)
                    ? null : FxDispatch.SCENE_LISTENER.get(peer);
        } catch (ReflectiveOperationException unreachable) {
            return null;
        }
    }

    /**
     * Dispatches a mouse event straight into the JavaFX scene on the calling SWT thread, bypassing
     * {@code EmbeddedScene.mouseEvent}'s {@code Platform.runLater} (which would defer it onto the
     * JavaFX thread). Reproduces that method's body against {@code GlassScene.sceneListener}.
     *
     * @return true if it dispatched; false if the FX internals are unreachable or the scene is not
     *         yet wired, so the caller must fall back to the async peer path.
     */
    private static boolean dispatchMouseOnSwtThread(EmbeddedSceneInterface peer, int embedMouseType,
            int button, boolean primaryDown, boolean middleDown, boolean secondaryDown,
            int x, int y, int xAbs, int yAbs,
            boolean shift, boolean control, boolean alt, boolean meta) {
        if (!FxDispatch.READY || !swtThreadDispatchAllowed(needsMonocle(), monocleAvailable())) {
            return false;
        }
        final Object sceneListener;
        try {
            sceneListener = FxDispatch.SCENE_LISTENER.get(peer);
        } catch (IllegalAccessException impossible) {
            return false;
        }
        if (sceneListener == null) {
            return false; // scene not wired yet — nothing to dispatch to
        }
        final Object eventType = AbstractEvents.mouseIDToFXEventID(embedMouseType);
        final Object fxButton = AbstractEvents.mouseButtonToFXMouseButton(button);
        return runAsFxUserThread(() -> invokeSceneMouse(sceneListener, eventType,
                x, y, xAbs, yAbs, fxButton, shift, control, alt, meta,
                primaryDown, middleDown, secondaryDown));
    }

    /**
     * Delivers a mouse event to a scene's Glass-side listener. Must run as JavaFX's user thread.
     * {@code eventType} and {@code fxButton} are a {@code MouseEvent} type and a {@code MouseButton}.
     */
    static void invokeSceneMouse(Object sceneListener, Object eventType,
            double x, double y, double xAbs, double yAbs, Object fxButton,
            boolean shift, boolean control, boolean alt, boolean meta,
            boolean primaryDown, boolean middleDown, boolean secondaryDown) {
        try {
            FxDispatch.MOUSE_EVENT.invoke(sceneListener, eventType, x, y, xAbs, yAbs,
                    fxButton, secondaryDown, false,
                    shift, control, alt, meta,
                    primaryDown, middleDown, secondaryDown, false, false);
        } catch (Throwable handlerFailed) {
            // A handler running on the FX thread throws to that thread's uncaught handler, never
            // to SWT's event loop. Preserve that: log, don't let it abort readAndDispatch.
            Throwable cause = handlerFailed instanceof java.lang.reflect.InvocationTargetException
                    ? handlerFailed.getCause() : handlerFailed;
            System.err.println("[FXCanvas] JavaFX mouse handler threw on the SWT thread: " + cause);
            cause.printStackTrace();
        }
    }

    /**
     * Whether a press/release may run its JavaFX handlers on the SWT thread. Not where Monocle is
     * expected but missing: the host's own Glass then runs JavaFX, and Glass Mac aborts the process
     * when a handler opens a pop-up window (a ComboBox list, a ContextMenu) off the AppKit main thread.
     */
    static boolean swtThreadDispatchAllowed(boolean needsMonocle, boolean monocleAvailable) {
        return !needsMonocle || monocleAvailable;
    }

    /**
     * Runs {@code fxWork} on the calling SWT thread while JavaFX believes that thread is its
     * application thread — the single-threaded contract upstream FXCanvas gets from
     * {@code javafx.embed.isEventThread=true}. The real FX thread is parked for the duration so
     * nothing touches the scene graph or {@code Toolkit.fxUserThread} concurrently, then restored.
     *
     * <p>Reentrant: an event fired while a modal dialog opened by an earlier handler pumps its own
     * {@code readAndDispatch} loop on this thread runs inline — the FX thread is already parked up
     * the stack, and re-parking it would deadlock (it can't service a second park while blocked in
     * the first).</p>
     *
     * @return true if the work ran; false — caller must fall back to the async peer path — if the
     *         FX internals are unreachable, the toolkit is not running, or the FX thread could not
     *         be parked within {@link #FX_PARK_TIMEOUT_MS}.
     */
    // Package-visible (not private) so FXCanvasSwtThreadDispatchNativeTest can drive the real
    // repoint-and-park logic against a live toolkit without needing an SWT Display or scene peer.
    static boolean runAsFxUserThread(Runnable fxWork) {
        if (!FxDispatch.READY) {
            return false;
        }
        Thread swt = Thread.currentThread();
        try {
            if (FxDispatch.FX_USER_THREAD.get(null) == swt) {
                fxWork.run();
                return true;
            }
        } catch (IllegalAccessException impossible) {
            return false;
        }
        java.util.concurrent.CountDownLatch parked = new java.util.concurrent.CountDownLatch(1);
        java.util.concurrent.CountDownLatch release = new java.util.concurrent.CountDownLatch(1);
        try {
            Platform.runLater(() -> {
                parked.countDown();
                try {
                    release.await();
                } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                }
            });
        } catch (Throwable toolkitNotRunning) {
            return false;
        }
        try {
            if (!parked.await(FX_PARK_TIMEOUT_MS, java.util.concurrent.TimeUnit.MILLISECONDS)) {
                release.countDown(); // let the late parking runnable fall straight through
                return false;
            }
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            release.countDown();
            return false;
        }
        Object previousFx;
        Object previousGlass;
        try {
            previousFx = FxDispatch.FX_USER_THREAD.get(null);
            previousGlass = FxDispatch.GLASS_EVENT_THREAD.get(null);
            FxDispatch.FX_USER_THREAD.set(null, swt);
            FxDispatch.GLASS_EVENT_THREAD.set(null, swt);
        } catch (IllegalAccessException impossible) {
            release.countDown();
            return false;
        }
        try {
            fxWork.run();
            return true;
        } finally {
            try {
                FxDispatch.FX_USER_THREAD.set(null, previousFx);
                FxDispatch.GLASS_EVENT_THREAD.set(null, previousGlass);
            } catch (IllegalAccessException impossible) {
                // Restore failed; releasing the parked FX thread still matters more than a clean
                // pair of thread fields, and the next dispatch re-reads whatever they are now.
            }
            release.countDown();
        }
    }

    /**
     * Switches JavaFX to the upstream single-thread model: the calling (SWT Display) thread becomes
     * JavaFX's user thread and the SWT thread thereafter owns both the scene graph and JavaFX's
     * deferred-runnable queue — the contract upstream {@code FXCanvas} gives by running JavaFX on the
     * SWT thread outright. A host application can then build and mutate the scene graph from the SWT
     * thread, and {@code Platform.runLater} still runs (on the SWT thread).
     *
     * <p>Evolve otherwise renders JavaFX on its own Monocle thread (ADR-005/019). Here that thread is
     * parked on a latch so nothing touches the scene graph concurrently with the SWT thread. But a
     * parked thread also stops draining JavaFX's runnable queue, which would starve every
     * {@code Platform.runLater} the host (and JavaFX itself — animation, CSS, dialogs) issues. So the
     * SWT thread takes over that drain: {@link FxPump} reaches the headless toolkit's runnable queue
     * and {@link #drainFxRunnables()} runs its entries on the SWT thread, reposted each frame via the
     * Display (see {@link #startFxPump(Display)}). Queued animation pulses therefore run too — on the
     * SWT thread, as upstream. Both owner gates are repointed together — {@code Toolkit.fxUserThread}
     * and {@code com.sun.glass.ui.Application.eventThread} — for the reason ADR-019 documents.
     *
     * <p>Process-wide and idempotent: JavaFX has a single toolkit and a single
     * {@code Toolkit.fxUserThread} per JVM, so this is a one-time global switch. (A second SWT Display
     * thread in the same JVM cannot also own JavaFX — that is JavaFX's own single-thread constraint,
     * not one added here.) Fail-closed: if the FX internals or the toolkit's runnable queue are
     * unreachable, or the Monocle thread cannot be parked within {@link #FX_PARK_TIMEOUT_MS}, this
     * returns false and leaves the separate-FX-thread path in place — never a parked thread with no
     * drain, which would hang.
     *
     * <p>Package-visible so {@code FXCanvasSceneBuildOnSwtThreadNativeTest} can drive the real
     * park-and-repoint against a live headless toolkit with no SWT Display.
     *
     * @return true once the SWT thread owns the JavaFX scene graph
     */
    static boolean adoptSwtThreadAsFxUserThread() {
        if (SWT_THREAD_ADOPTED.get()) {
            return true;
        }
        // Only adopt where Monocle is the backend we actually started (Linux/macOS — needsMonocle()).
        // On a native Glass backend (Windows) the FX thread drains Platform.runLater itself, and
        // FxPump would resolve an inactive Monocle queue, not that backend's — so parking there would
        // starve the real queue and hang. Leave the separate-FX-thread path in place instead.
        if (!needsMonocle() || !monocleAvailable()) {
            return false;
        }
        // The pump is what keeps Platform.runLater alive once the Monocle thread is parked. Without a
        // reachable runnable queue to drain, parking would starve runLater — so refuse to adopt and
        // leave the separate-FX-thread path in place.
        if (!FxDispatch.READY || !FxPump.READY) {
            return false;
        }
        synchronized (SWT_THREAD_ADOPTED) {
            if (SWT_THREAD_ADOPTED.get()) {
                return true;
            }
            Thread swt = Thread.currentThread();
            // Same park handshake as runAsFxUserThread, run from the SWT thread (setScene is on it):
            // the still-live Monocle thread reaches the parking runnable and signals back in well under
            // a frame, so this bounded wait does not stall the UI thread; it fails closed on timeout.
            java.util.concurrent.CountDownLatch parked = new java.util.concurrent.CountDownLatch(1);
            java.util.concurrent.CountDownLatch release = new java.util.concurrent.CountDownLatch(1);
            try {
                Platform.runLater(() -> {
                    parked.countDown();
                    try {
                        release.await();
                    } catch (InterruptedException e) {
                        Thread.currentThread().interrupt();
                    }
                });
            } catch (Throwable toolkitNotRunning) {
                return false;
            }
            try {
                if (!parked.await(FX_PARK_TIMEOUT_MS, java.util.concurrent.TimeUnit.MILLISECONDS)) {
                    release.countDown(); // let the late parking runnable fall straight through
                    return false;
                }
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                release.countDown();
                return false;
            }
            try {
                parkedFxUserThread = FxDispatch.FX_USER_THREAD.get(null);
                parkedGlassEventThread = FxDispatch.GLASS_EVENT_THREAD.get(null);
                FxDispatch.FX_USER_THREAD.set(null, swt);
                FxDispatch.GLASS_EVENT_THREAD.set(null, swt);
            } catch (IllegalAccessException impossible) {
                release.countDown();
                return false;
            }
            monocleParkRelease = release;
            // A parked non-daemon FX thread must not keep the JVM from shutting down: release it as
            // the JVM exits so it can run to completion.
            try {
                Runtime.getRuntime().addShutdownHook(
                        new Thread(FXCanvas::releaseSwtThreadAdoption, "fxcanvas-monocle-unpark"));
            } catch (IllegalStateException alreadyShuttingDown) {
                // Nothing to keep alive if the JVM is already on its way down.
            }
            SWT_THREAD_ADOPTED.set(true);
            return true;
        }
    }

    /**
     * Starts the SWT-thread drain of JavaFX's deferred-runnable queue. While adopted the Monocle
     * thread is parked and no longer services that queue, so the SWT thread must — otherwise every
     * {@code Platform.runLater} (the host's, and JavaFX's own animation/CSS/dialog work) is lost. A
     * {@link Display#timerExec} reposts {@link #drainFxRunnables()} every {@link #FX_PUMP_INTERVAL_MS}
     * until adoption is released. No-op if already running or the toolkit is not adopted. Must be
     * called on the SWT thread.
     *
     * <p>A Display-less test needs no pump: it drives {@link #drainFxRunnables()} directly.
     */
    private static void startFxPump(Display display) {
        if (display == null || display.isDisposed() || !SWT_THREAD_ADOPTED.get()) {
            return;
        }
        if (pumpTick != null) {
            return; // already pumping
        }
        pumpDisplay = display;
        pumpTick = new Runnable() {
            @Override
            public void run() {
                if (!SWT_THREAD_ADOPTED.get() || display.isDisposed()) {
                    return;
                }
                drainFxRunnables();
                display.timerExec(FX_PUMP_INTERVAL_MS, this);
            }
        };
        display.timerExec(FX_PUMP_INTERVAL_MS, pumpTick);
    }

    /**
     * Runs every runnable currently queued on the headless toolkit's deferred-runnable queue, on the
     * calling (SWT) thread — the thread that now owns JavaFX. This is the drain that keeps
     * {@code Platform.runLater} working after the Monocle thread is parked. Non-blocking: it takes a
     * snapshot of what is queued now and stops, so a runnable that itself posts more does not spin the
     * drain; the next pump tick picks those up. Only entries queued at entry are drained, to bound a
     * single tick's work.
     *
     * <p>Package-visible so {@code FXCanvasSceneBuildOnSwtThreadNativeTest} can drive it with no
     * Display, proving {@code Platform.runLater} still runs after adoption.
     */
    static void drainFxRunnables() {
        if (!FxPump.READY) {
            return;
        }
        // Bound to what is queued at entry: reading the count once, then polling that many times,
        // keeps a tick finite even if drained runnables enqueue more (those run on the next tick).
        int budget = FxPump.queuedCount();
        for (int i = 0; i < budget; i++) {
            Runnable r = FxPump.poll();
            if (r == null) {
                break;
            }
            try {
                r.run();
            } catch (Throwable fxWorkThrew) {
                // A runLater body throws to the FX thread's uncaught handler upstream, never to the
                // host's loop. Preserve that: log, keep draining.
                System.err.println("[FXCanvas] queued JavaFX runnable threw on the SWT thread: " + fxWorkThrew);
                fxWorkThrew.printStackTrace();
            }
        }
    }

    /**
     * Reverses {@link #adoptSwtThreadAsFxUserThread()}: stops the SWT-thread pump, restores the
     * Monocle thread as JavaFX's owner and releases it from its park. Idempotent. Called from the
     * shutdown hook, and by tests so a sibling test sees a pristine toolkit.
     */
    static void releaseSwtThreadAdoption() {
        if (!SWT_THREAD_ADOPTED.compareAndSet(true, false)) {
            return;
        }
        Display d = pumpDisplay;
        Runnable tick = pumpTick;
        pumpTick = null;
        pumpDisplay = null;
        if (d != null && tick != null && !d.isDisposed()) {
            try {
                d.timerExec(-1, tick); // cancel the reposting drain
            } catch (Throwable ignored) {
                // A disposed/wrong-thread Display just means the pump is already dead.
            }
        }
        // Drain whatever is still queued before handing the queue back, so nothing posted during
        // adoption is stranded when the Monocle thread resumes owning it.
        drainFxRunnables();
        try {
            FxDispatch.FX_USER_THREAD.set(null, parkedFxUserThread);
            FxDispatch.GLASS_EVENT_THREAD.set(null, parkedGlassEventThread);
        } catch (IllegalAccessException impossible) {
            // Leave the fields as they are; releasing the parked thread matters more.
        }
        java.util.concurrent.CountDownLatch r = monocleParkRelease;
        if (r != null) {
            r.countDown();
        }
    }

    /**
     * Runs scene-graph work on the thread that owns the scene graph. Under the SWT-thread model
     * ({@link #adoptSwtThreadAsFxUserThread()}) that is the SWT thread — where every caller here
     * already runs — so the work runs inline; otherwise it is posted to the separate FX thread, as
     * before. (When not adopted the Monocle thread is live and services {@code Platform.runLater};
     * when adopted it is parked and would never run the posted work, which is exactly why adoption
     * moves this onto the SWT thread.)
     */
    private void runOnFxThread(Runnable fxWork) {
        if (SWT_THREAD_ADOPTED.get()) {
            fxWork.run();
        } else {
            Platform.runLater(fxWork);
        }
    }

    /**
     * Posts scene-graph work to run asynchronously on the owning thread — coalesced through the
     * Display onto the SWT thread under the SWT-thread model, or onto the separate FX thread
     * otherwise. Used where the work must be deferred/coalesced rather than run inline.
     */
    private void postToFxThread(Runnable fxWork) {
        if (SWT_THREAD_ADOPTED.get()) {
            Display d = getDisplaySafe();
            if (d != null) {
                d.asyncExec(fxWork);
            }
        } else {
            Platform.runLater(fxWork);
        }
    }

    /**
     * Reflective handles for SWT-thread input dispatch, resolved once. All optional: if any
     * JavaFX internal is unreachable (host loaded JavaFX into its own {@code ModuleLayer} and left
     * it closed, or a future JavaFX renamed a field), {@link #READY} stays false and dispatch
     * falls back to the async {@code EmbeddedScene} path — today's behaviour, never a hard failure.
     */
    static final class FxDispatch {
        static final boolean READY;
        static final java.lang.reflect.Field FX_USER_THREAD;  // static com.sun.javafx.tk.Toolkit.fxUserThread
        static final java.lang.reflect.Field GLASS_EVENT_THREAD; // static com.sun.glass.ui.Application.eventThread
        static final java.lang.reflect.Field SCENE_LISTENER;  // com.sun.javafx.tk.quantum.GlassScene.sceneListener
        static final java.lang.reflect.Method MOUSE_EVENT;    // com.sun.javafx.tk.TKSceneListener.mouseEvent(...)
        static final java.lang.reflect.Method SCENE_PEER;     // com.sun.javafx.scene.SceneHelper.getPeer(Scene); optional

        static {
            java.lang.reflect.Field userThread = null;
            java.lang.reflect.Field eventThread = null;
            java.lang.reflect.Field listener = null;
            java.lang.reflect.Method mouse = null;
            boolean ok = false;
            try {
                openFxInternals();
                Class<?> toolkit = Class.forName("com.sun.javafx.tk.Toolkit");
                userThread = toolkit.getDeclaredField("fxUserThread");
                userThread.setAccessible(true);
                Class<?> application = Class.forName("com.sun.glass.ui.Application");
                eventThread = application.getDeclaredField("eventThread");
                eventThread.setAccessible(true);
                Class<?> glassScene = Class.forName("com.sun.javafx.tk.quantum.GlassScene");
                listener = glassScene.getDeclaredField("sceneListener");
                listener.setAccessible(true);
                Class<?> tkSceneListener = Class.forName("com.sun.javafx.tk.TKSceneListener");
                mouse = tkSceneListener.getMethod("mouseEvent",
                        javafx.event.EventType.class,
                        double.class, double.class, double.class, double.class,
                        javafx.scene.input.MouseButton.class,
                        boolean.class, boolean.class,
                        boolean.class, boolean.class, boolean.class, boolean.class,
                        boolean.class, boolean.class, boolean.class, boolean.class, boolean.class);
                mouse.setAccessible(true);
                ok = true;
            } catch (Throwable unavailable) {
                // Left unresolved — dispatch degrades to the async peer path.
            }
            FX_USER_THREAD = userThread;
            GLASS_EVENT_THREAD = eventThread;
            SCENE_LISTENER = listener;
            MOUSE_EVENT = mouse;
            READY = ok;
            java.lang.reflect.Method scenePeer = null;
            try {
                scenePeer = Class.forName("com.sun.javafx.scene.SceneHelper").getMethod("getPeer", Scene.class);
            } catch (Throwable unavailable) {
                // Pop-up windows then take no pointer input; the canvas's own scene is unaffected.
            }
            SCENE_PEER = scenePeer;
        }

        private FxDispatch() {
        }
    }

    /**
     * Reflective access to the headless (Monocle) toolkit's deferred-runnable queue, so the SWT
     * thread can drain {@code Platform.runLater} work itself once the Monocle thread is parked. The
     * queue is {@code com.sun.glass.ui.monocle.RunnableQueue}, a FIFO of {@code Runnable} behind
     * {@code NativePlatform.getRunnableProcessor()}; {@code Platform.runLater} ends up calling
     * {@code RunnableProcessor.invokeLater} → {@code RunnableQueue.postRunnable}, which the Monocle
     * thread would normally drain in {@code RunnableProcessor.runLoop}.
     *
     * <p>All optional: resolved only when the host carries Monocle (the backend this canvas uses when
     * it adopts the SWT thread — see {@code needsMonocle()}). If any internal is unreachable (a host
     * running a different Glass backend, or a future JavaFX that renamed these), {@link #READY} stays
     * false, {@link FXCanvas#adoptSwtThreadAsFxUserThread()} refuses to adopt, and the separate-FX-
     * thread path stands — never a parked thread with no drain. The private array fields are read and
     * advanced under the queue's own monitor, matching how {@code RunnableQueue} guards itself, so the
     * still-running pulse timer can post concurrently without corrupting the ring.
     */
    private static final class FxPump {
        static final boolean READY;
        private static final Object QUEUE;        // com.sun.glass.ui.monocle.RunnableQueue instance
        private static final java.lang.reflect.Field RING;  // Runnable[] RunnableQueue.queue
        private static final java.lang.reflect.Field START; // int RunnableQueue.start
        private static final java.lang.reflect.Field COUNT;  // int RunnableQueue.count

        static {
            Object queue = null;
            java.lang.reflect.Field ring = null;
            java.lang.reflect.Field start = null;
            java.lang.reflect.Field count = null;
            boolean ok = false;
            try {
                openFxInternals();
                Class<?> factory = Class.forName("com.sun.glass.ui.monocle.NativePlatformFactory");
                java.lang.reflect.Method getPlatform = factory.getMethod("getNativePlatform");
                getPlatform.setAccessible(true);
                Object platform = getPlatform.invoke(null);
                // getRunnableProcessor() is declared on NativePlatform, the superclass of the concrete
                // headless platform the factory returns.
                java.lang.reflect.Field rpField =
                        Class.forName("com.sun.glass.ui.monocle.NativePlatform")
                                .getDeclaredField("runnableProcessor");
                rpField.setAccessible(true);
                Object processor = rpField.get(platform);
                java.lang.reflect.Field qField = processor.getClass().getDeclaredField("queue");
                qField.setAccessible(true);
                queue = qField.get(processor);
                Class<?> queueClass = queue.getClass();
                ring = queueClass.getDeclaredField("queue");
                start = queueClass.getDeclaredField("start");
                count = queueClass.getDeclaredField("count");
                ring.setAccessible(true);
                start.setAccessible(true);
                count.setAccessible(true);
                ok = true;
            } catch (Throwable unavailable) {
                // Left unresolved — adoption refuses and the separate-FX-thread path stands.
            }
            QUEUE = queue;
            RING = ring;
            START = start;
            COUNT = count;
            READY = ok;
        }

        /** How many runnables are queued right now. */
        static int queuedCount() {
            if (!READY) {
                return 0;
            }
            synchronized (QUEUE) {
                try {
                    return COUNT.getInt(QUEUE);
                } catch (IllegalAccessException impossible) {
                    return 0;
                }
            }
        }

        /** Removes and returns the head runnable, or null if the queue is empty. Non-blocking. */
        static Runnable poll() {
            if (!READY) {
                return null;
            }
            synchronized (QUEUE) {
                try {
                    int c = COUNT.getInt(QUEUE);
                    if (c == 0) {
                        return null;
                    }
                    Runnable[] ring = (Runnable[]) RING.get(QUEUE);
                    int s = START.getInt(QUEUE);
                    Runnable r = ring[s];
                    ring[s] = null;
                    int next = s + 1;
                    if (next >= ring.length) {
                        next -= ring.length;
                    }
                    START.setInt(QUEUE, next);
                    COUNT.setInt(QUEUE, c - 1);
                    return r;
                } catch (IllegalAccessException impossible) {
                    return null;
                }
            }
        }

        private FxPump() {
        }
    }

    static int swtButtonMask(int swtButton) {
        switch (swtButton) {
            case 1: return SWT.BUTTON1;
            case 2: return SWT.BUTTON2;
            case 3: return SWT.BUTTON3;
            default: return 0;
        }
    }

    private static int embedButton(int swtButton, int type) {
        if (type == AbstractEvents.MOUSEEVENT_MOVED || type == AbstractEvents.MOUSEEVENT_DRAGGED
                || type == AbstractEvents.MOUSEEVENT_ENTERED || type == AbstractEvents.MOUSEEVENT_EXITED) {
            return AbstractEvents.MOUSEEVENT_NONE_BUTTON;
        }
        switch (swtButton) {
            case 1: return AbstractEvents.MOUSEEVENT_PRIMARY_BUTTON;
            case 2: return AbstractEvents.MOUSEEVENT_MIDDLE_BUTTON;
            case 3: return AbstractEvents.MOUSEEVENT_SECONDARY_BUTTON;
            default: return AbstractEvents.MOUSEEVENT_NONE_BUTTON;
        }
    }

    private void sendKeyEventToFX(KeyEvent e, int swtType) {
        EmbeddedSceneInterface peer = scenePeer;
        if (peer == null) {
            return;
        }
        int modifiers = embedModifiers(e.stateMask);
        int embedType = swtType == SWT.KeyDown
                ? AbstractEvents.KEYEVENT_PRESSED
                : AbstractEvents.KEYEVENT_RELEASED;
        // Best-effort: precise SWT->FX key-code mapping is a follow-up. The TYPED
        // event below carries the actual character, which is what text input needs.
        peer.keyEvent(embedType, e.keyCode, new char[0], modifiers);
        if (swtType == SWT.KeyDown && e.character != '\0') {
            peer.keyEvent(AbstractEvents.KEYEVENT_TYPED, e.keyCode, new char[]{e.character}, modifiers);
        }
    }

    private static int embedModifiers(int stateMask) {
        int m = 0;
        if ((stateMask & SWT.SHIFT) != 0) m |= AbstractEvents.MODIFIER_SHIFT;
        if ((stateMask & SWT.CONTROL) != 0) m |= AbstractEvents.MODIFIER_CONTROL;
        if ((stateMask & SWT.ALT) != 0) m |= AbstractEvents.MODIFIER_ALT;
        if ((stateMask & SWT.COMMAND) != 0) m |= AbstractEvents.MODIFIER_META;
        return m;
    }

    // ---- Lifecycle ----------------------------------------------------------

    private void dispose0() {
        if (popups != null) {
            popups.dispose();
            popups = null;
        }
        final EmbeddedWindow s = stage;
        final Scene ps = pulseScene;
        stage = null;
        pulseScene = null;
        scene = null;
        scenePeer = null;
        stagePeer = null;
        if (s != null || ps != null) {
            runOnFxThread(() -> {
                try {
                    if (ps != null) ps.removePostLayoutPulseListener(pulseListener);
                    if (s != null) s.hide();
                } catch (Throwable ignored) {
                }
            });
        }
    }

    // ---- HostInterface ------------------------------------------------------

    private final class HostContainer implements HostInterface {

        @Override
        public void setEmbeddedStage(EmbeddedStageInterface embeddedStage) {
            stagePeer = embeddedStage;
            if (embeddedStage == null) {
                stageActivated = false;
                return;
            }
            if (pWidth > 0 && pHeight > 0) {
                embeddedStage.setSize(pWidth, pHeight);
                embeddedStage.setFocused(true, AbstractEvents.FOCUSEVENT_ACTIVATED);
                stageActivated = true;
            }
        }

        @Override
        public void setEmbeddedScene(EmbeddedSceneInterface embeddedScene) {
            scenePeer = embeddedScene;
            if (embeddedScene == null) {
                return;
            }
            embeddedScene.setPixelScaleFactors(1.0f, 1.0f);
            if (pWidth > 0 && pHeight > 0) {
                embeddedScene.setSize(pWidth, pHeight);
            }
        }

        @Override
        public boolean requestFocus() {
            Display display = getDisplaySafe();
            if (display == null) {
                return false;
            }
            display.asyncExec(() -> {
                if (!isDisposed()) {
                    forceFocus();
                }
            });
            return true;
        }

        @Override
        public boolean traverseFocusOut(boolean forward) {
            return true;
        }

        @Override
        public void setPreferredSize(int width, int height) {
        }

        @Override
        public void repaint() {
            requestSnapshot();
        }

        @Override
        public void setEnabled(boolean enabled) {
        }

        @Override
        public void setCursor(CursorFrame cursorFrame) {
        }

        @Override
        public boolean grabFocus() {
            return true;
        }

        @Override
        public void ungrabFocus() {
        }
    }
}
