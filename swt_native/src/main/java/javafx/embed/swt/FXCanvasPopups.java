package javafx.embed.swt;

import java.util.ArrayList;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.Supplier;

import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.graphics.Rectangle;
import org.eclipse.swt.layout.FillLayout;
import org.eclipse.swt.widgets.Canvas;
import org.eclipse.swt.widgets.Control;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Event;
import org.eclipse.swt.widgets.Listener;
import org.eclipse.swt.widgets.Shell;

import javafx.beans.InvalidationListener;
import javafx.collections.ListChangeListener;
import javafx.event.EventType;
import javafx.scene.Parent;
import javafx.scene.Scene;
import javafx.scene.input.MouseButton;
import javafx.scene.input.MouseEvent;
import javafx.scene.paint.Color;
import javafx.stage.PopupWindow;
import javafx.stage.Window;

/**
 * Draws the pop-up windows a hosted scene opens — a ComboBox list, a ContextMenu, a Tooltip — and
 * forwards pointer input to them.
 *
 * <p>Upstream each of those is a native top-level window. On the headless Glass backend this canvas
 * runs JavaFX on, the window exists only on an invisible screen, so each one gets an SWT shell of
 * its own here, placed where JavaFX placed the window and painted from a snapshot of its scene. A
 * shell rather than a drawing inside the canvas, because a pop-up routinely extends past the edge of
 * the canvas that opened it.</p>
 *
 * <p>Every pop-up's window, scene and shell are touched on the SWT thread while it owns JavaFX (see
 * {@link FXCanvas#runAsFxUserThread}): inline once the SWT thread is JavaFX's user thread for good,
 * otherwise with the JavaFX thread parked for the duration. What JavaFX reports on its own thread
 * (a window opened, moved, repainted) only queues that work on the display.</p>
 */
final class FXCanvasPopups {

    private static final int OPAQUE = 0xFF;
    // How long to wait before retrying work the JavaFX thread was too busy to hand over.
    private static final int RETRY_MS = 50;

    private final FXCanvas canvas;
    private final Display display;
    private final Supplier<Window> owner;
    private final Runnable ungrab;
    private final Map<Window, PopupShell> shells = new IdentityHashMap<>();
    private final ListChangeListener<Window> windowsListener = change -> scheduleSync();
    private final AtomicBoolean syncPending = new AtomicBoolean();
    private final Listener outsideClick = this::onDisplayMouseDown;
    private Display filterDisplay;
    private volatile boolean disposed;

    /**
     * Created on the SWT thread; starts following JavaFX's windows once {@link #attach()} runs.
     *
     * @param owner  the canvas's embedded window: the root owner of every pop-up drawn here
     * @param ungrab tells JavaFX the pointer went down outside its windows, so auto-hiding pop-ups close
     */
    FXCanvasPopups(FXCanvas canvas, Supplier<Window> owner, Runnable ungrab) {
        this.canvas = canvas;
        this.display = canvas.getDisplay();
        this.owner = owner;
        this.ungrab = ungrab;
    }

    /** Starts following JavaFX's windows. Runs on the thread that owns JavaFX. */
    void attach() {
        if (!disposed) {
            Window.getWindows().addListener(windowsListener);
            scheduleSync();
        }
    }

    /** Queues {@link #sync()} on the display; callable from either thread. */
    private void scheduleSync() {
        if (disposed || !syncPending.compareAndSet(false, true)) {
            return;
        }
        onDisplay(() -> {
            syncPending.set(false);
            if (!asFxOwner(this::sync)) {
                retryLater(this::scheduleSync);
            }
        });
    }

    /** Requeues work that could not take JavaFX over, so a closed pop-up's shell does not linger. */
    private void retryLater(Runnable work) {
        if (!disposed && !display.isDisposed()) {
            display.timerExec(RETRY_MS, work);
        }
    }

    private void onDisplay(Runnable work) {
        if (!display.isDisposed()) {
            display.asyncExec(work);
        }
    }

    /** Runs {@code work} on this (SWT) thread as JavaFX's user thread; false if JavaFX could not be taken over. */
    private static boolean asFxOwner(Runnable work) {
        return FXCanvas.runAsFxUserThread(work);
    }

    /** The shells currently standing in for this canvas's pop-up windows, in no particular order. */
    List<Shell> shells() {
        List<Shell> out = new ArrayList<>();
        for (PopupShell p : shells.values()) {
            out.add(p.shell);
        }
        return out;
    }

    void dispose() {
        if (disposed) {
            return;
        }
        disposed = true;
        List<PopupShell> open = new ArrayList<>(shells.values());
        shells.clear();
        Runnable detach = () -> {
            Window.getWindows().removeListener(windowsListener);
            for (PopupShell p : open) {
                p.detach();
            }
        };
        // The listener sits on a JVM-wide list: left behind, it would keep this canvas reachable.
        if (!asFxOwner(detach)) {
            javafx.application.Platform.runLater(detach);
        }
        for (PopupShell p : open) {
            p.close();
        }
        updateOutsideClickFilter();
    }

    /** Opens a shell for each showing pop-up of this canvas and closes those whose window went away. */
    private void sync() {
        if (disposed || canvas.isDisposed()) {
            return;
        }
        Window root = owner.get();
        Map<Window, Boolean> live = new IdentityHashMap<>();
        for (Window w : Window.getWindows()) {
            if (root != null && w != root && w.isShowing() && rootOwner(w) == root) {
                live.put(w, Boolean.TRUE);
            }
        }
        for (Window w : new ArrayList<>(shells.keySet())) {
            if (!live.containsKey(w)) {
                PopupShell gone = shells.remove(w);
                gone.detach();
                gone.close();
            }
        }
        for (Window w : live.keySet()) {
            if (!shells.containsKey(w)) {
                shells.put(w, new PopupShell(w));
            }
        }
        updateOutsideClickFilter();
    }

    private static Window rootOwner(Window w) {
        Window current = w;
        while (current instanceof PopupWindow && ((PopupWindow) current).getOwnerWindow() != null) {
            current = ((PopupWindow) current).getOwnerWindow();
        }
        return current;
    }

    /**
     * A press outside the canvas and outside every pop-up shell is a press outside JavaFX's windows,
     * which natively closes the auto-hiding pop-ups. A press on the canvas needs nothing: JavaFX
     * sees it in the owner scene and closes them itself.
     */
    private void onDisplayMouseDown(Event e) {
        if (!(e.widget instanceof Control) || e.widget.isDisposed()) {
            return;
        }
        Control control = (Control) e.widget;
        if (control == canvas) {
            return;
        }
        Shell clicked = control.getShell();
        for (PopupShell p : shells.values()) {
            if (p.shell == clicked) {
                return;
            }
        }
        ungrab.run();
    }

    private void updateOutsideClickFilter() {
        boolean wanted = !disposed && !shells.isEmpty();
        if (wanted && filterDisplay == null) {
            Display d = canvas.getDisplay();
            d.addFilter(SWT.MouseDown, outsideClick);
            filterDisplay = d;
        } else if (!wanted && filterDisplay != null) {
            if (!filterDisplay.isDisposed()) {
                filterDisplay.removeFilter(SWT.MouseDown, outsideClick);
            }
            filterDisplay = null;
        }
    }

    /** One pop-up window, drawn by and taking input through an SWT shell of its own. */
    private final class PopupShell {
        final Window window;
        final Shell shell;
        final Canvas surface;
        private final InvalidationListener geometry = o -> requestRender();
        private final Runnable pulse = this::onPulse;
        private Scene pulseScene;
        private long lastPulseNanos;
        private final AtomicBoolean renderPending = new AtomicBoolean();
        private volatile boolean closed;
        private boolean rendering;

        // The opaque part of the window's scene, which is what the shell shows: the drop shadow
        // around a pop-up's content is translucent, and a shell has no translucent surroundings to
        // draw it on. Pixel arrays are in pixels, the offsets in scene points.
        private int[] framePixels;
        private int frameWidth;
        private int frameHeight;
        private double cropX;
        private double cropY;
        private int buttonsDown;

        PopupShell(Window window) {
            this.window = window;
            shell = new Shell(canvas.getShell(), SWT.NO_TRIM | SWT.ON_TOP | SWT.TOOL | SWT.NO_FOCUS);
            shell.setLayout(new FillLayout());
            surface = new Canvas(shell, SWT.NO_BACKGROUND | SWT.NO_FOCUS);
            surface.addPaintListener(e -> paint(e.gc));
            surface.addListener(SWT.MouseDown, e -> {
                buttonsDown |= FXCanvas.swtButtonMask(e.button);
                forward(e, MouseEvent.MOUSE_PRESSED);
            });
            surface.addListener(SWT.MouseUp, e -> {
                buttonsDown &= ~FXCanvas.swtButtonMask(e.button);
                forward(e, MouseEvent.MOUSE_RELEASED);
            });
            surface.addListener(SWT.MouseMove, e -> forward(e,
                    buttonsDown != 0 ? MouseEvent.MOUSE_DRAGGED : MouseEvent.MOUSE_MOVED));
            surface.addListener(SWT.MouseEnter, e -> forward(e, MouseEvent.MOUSE_ENTERED));
            surface.addListener(SWT.MouseExit, e -> forward(e, MouseEvent.MOUSE_EXITED));
            window.xProperty().addListener(geometry);
            window.yProperty().addListener(geometry);
            window.widthProperty().addListener(geometry);
            window.heightProperty().addListener(geometry);
            pulseScene = window.getScene();
            if (pulseScene != null) {
                pulseScene.addPostLayoutPulseListener(pulse);
            }
            render();
        }

        /** Stops listening to the window. Runs on the thread that owns JavaFX. */
        void detach() {
            window.xProperty().removeListener(geometry);
            window.yProperty().removeListener(geometry);
            window.widthProperty().removeListener(geometry);
            window.heightProperty().removeListener(geometry);
            if (pulseScene != null) {
                pulseScene.removePostLayoutPulseListener(pulse);
                pulseScene = null;
            }
        }

        void close() {
            closed = true;
            if (!shell.isDisposed()) {
                shell.dispose();
            }
        }

        private void onPulse() {
            long now = System.nanoTime();
            if (now - lastPulseNanos < FXCanvas.PULSE_MIN_INTERVAL_NANOS) {
                return;
            }
            lastPulseNanos = now;
            requestRender();
        }

        /** Queues {@link #render()} on the display; callable from either thread. */
        private void requestRender() {
            if (closed || !renderPending.compareAndSet(false, true)) {
                return;
            }
            onDisplay(() -> {
                renderPending.set(false);
                if (!closed && !asFxOwner(this::render)) {
                    retryLater(this::requestRender);
                }
            });
        }

        /**
         * Snapshots the window's scene, crops it to its opaque content and fits the shell to that.
         * Runs on the SWT thread while it owns JavaFX.
         */
        void render() {
            Scene s = window.getScene();
            if (s == null || shell.isDisposed() || rendering || !window.isShowing()) {
                return;
            }
            Parent root = s.getRoot();
            int w = (int) Math.ceil(s.getWidth());
            int h = (int) Math.ceil(s.getHeight());
            if (root == null || w <= 0 || h <= 0) {
                return;
            }
            rendering = true;
            double scale = dev.equo.swt.Config.rasterScale();
            int pw = FXCanvas.pixelExtent(w, scale);
            int ph = FXCanvas.pixelExtent(h, scale);
            int[] px;
            try {
                px = FXCanvas.snapshotArgb(s, Color.TRANSPARENT, w, h, scale);
            } catch (Throwable t) {
                System.err.println("[FXCanvas] pop-up snapshot failed: " + t);
                return;
            } finally {
                rendering = false;
            }
            int[] crop = opaqueBounds(px, pw, ph);
            if (crop == null) {
                shell.setVisible(false);
                return;
            }
            int cx = crop[0], cy = crop[1], cw = crop[2], ch = crop[3];
            int[] cropped = new int[cw * ch];
            for (int row = 0; row < ch; row++) {
                int src = (cy + row) * pw + cx;
                for (int col = 0; col < cw; col++) {
                    cropped[row * cw + col] = overWhite(px[src + col]);
                }
            }
            framePixels = cropped;
            frameWidth = cw;
            frameHeight = ch;
            cropX = cx / scale;
            cropY = cy / scale;
            shell.setBounds(
                    (int) Math.round(window.getX() + cropX),
                    (int) Math.round(window.getY() + cropY),
                    Math.max(1, (int) Math.round(cw / scale)),
                    Math.max(1, (int) Math.round(ch / scale)));
            if (!shell.getVisible()) {
                shell.setVisible(true);
            }
            surface.redraw();
        }

        private void paint(org.eclipse.swt.graphics.GC gc) {
            int[] px = framePixels;
            if (px == null) {
                return;
            }
            Rectangle area = surface.getClientArea();
            FXCanvas.drawFrame(gc, surface.getDisplay(), px, frameWidth, frameHeight, area.width, area.height);
        }

        /** Hands a pointer event over the shell to the pop-up's scene, as Glass would for its window. */
        private void forward(Event e, EventType<MouseEvent> type) {
            Point abs = surface.toDisplay(e.x, e.y);
            boolean primary = (buttonsDown & SWT.BUTTON1) != 0;
            boolean middle = (buttonsDown & SWT.BUTTON2) != 0;
            boolean secondary = (buttonsDown & SWT.BUTTON3) != 0;
            MouseButton button = type == MouseEvent.MOUSE_PRESSED || type == MouseEvent.MOUSE_RELEASED
                    ? fxButton(e.button) : MouseButton.NONE;
            double x = e.x + cropX;
            double y = e.y + cropY;
            boolean shift = (e.stateMask & SWT.SHIFT) != 0;
            boolean control = (e.stateMask & SWT.CONTROL) != 0;
            boolean alt = (e.stateMask & SWT.ALT) != 0;
            boolean meta = (e.stateMask & SWT.COMMAND) != 0;
            asFxOwner(() -> {
                Object sceneListener = FXCanvas.sceneListenerOf(window.getScene());
                if (sceneListener == null) {
                    return;
                }
                FXCanvas.invokeSceneMouse(sceneListener, type, x, y, abs.x, abs.y, button,
                        shift, control, alt, meta, primary, middle, secondary);
            });
            requestRender();
        }
    }

    /**
     * The bounding box {x, y, width, height} of the fully opaque pixels of an ARGB frame, or null if
     * there are none.
     */
    static int[] opaqueBounds(int[] argb, int width, int height) {
        int minX = width, minY = height, maxX = -1, maxY = -1;
        for (int y = 0; y < height; y++) {
            int row = y * width;
            for (int x = 0; x < width; x++) {
                if ((argb[row + x] >>> 24) == OPAQUE) {
                    if (x < minX) minX = x;
                    if (x > maxX) maxX = x;
                    if (y < minY) minY = y;
                    if (y > maxY) maxY = y;
                }
            }
        }
        return maxX < 0 ? null : new int[] {minX, minY, maxX - minX + 1, maxY - minY + 1};
    }

    /** An ARGB pixel composited over white, for the rounded corners inside the opaque box. */
    private static int overWhite(int argb) {
        int a = argb >>> 24;
        if (a == OPAQUE) {
            return argb;
        }
        int inv = OPAQUE - a;
        int r = (((argb >> 16) & 0xFF) * a + OPAQUE * inv) / OPAQUE;
        int g = (((argb >> 8) & 0xFF) * a + OPAQUE * inv) / OPAQUE;
        int b = ((argb & 0xFF) * a + OPAQUE * inv) / OPAQUE;
        return 0xFF000000 | (r << 16) | (g << 8) | b;
    }

    private static MouseButton fxButton(int swtButton) {
        switch (swtButton) {
            case 1: return MouseButton.PRIMARY;
            case 2: return MouseButton.MIDDLE;
            case 3: return MouseButton.SECONDARY;
            default: return MouseButton.NONE;
        }
    }
}
