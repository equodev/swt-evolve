package javafx.embed.swt;

import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.BatchEntries;
import dev.equo.swt.harness.RecordingBridge;
import javafx.application.Platform;
import javafx.geometry.Bounds;
import javafx.geometry.Insets;
import javafx.geometry.Pos;
import javafx.scene.Scene;
import javafx.scene.control.ComboBox;
import javafx.scene.control.ContextMenu;
import javafx.scene.control.Label;
import javafx.scene.control.MenuItem;
import javafx.scene.layout.VBox;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.Rectangle;
import org.eclipse.swt.widgets.Control;
import org.eclipse.swt.widgets.DartMocks;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Event;
import org.eclipse.swt.widgets.Listener;
import org.eclipse.swt.widgets.Shell;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.DisabledOnOs;
import org.junit.jupiter.api.condition.OS;

import java.util.List;
import java.util.Queue;
import java.util.concurrent.ConcurrentLinkedQueue;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.within;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.when;

/**
 * The pop-up windows a hosted scene opens — a ComboBox list, a ContextMenu — open a window of their
 * own, which the headless backend never shows. Each has to be drawn on the display where JavaFX
 * placed it, and take the pointer there, or a JavaFX combo cannot be changed and a JavaFX context
 * menu cannot be used.
 */
@Tag("native-unit")
// OpenJFX publishes no win-aarch64 jars in any version (nor linux-aarch64 for 21.x).
@DisabledOnOs(value = { OS.LINUX, OS.WINDOWS }, architectures = "aarch64")
class FXCanvasPopupWindowNativeTest {

    private static final int CANVAS_X = 30;
    private static final int CANVAS_Y = 40;
    private static final int CANVAS_W = 320;
    private static final int CANVAS_H = 200;

    private RecordingBridge bridge;
    private FXCanvas canvas;

    @BeforeAll
    static void startToolkit() throws InterruptedException {
        System.setProperty("glass.platform", "Monocle");
        System.setProperty("monocle.platform", "Headless");
        System.setProperty("prism.order", "sw");
        System.setProperty("prism.vsync", "false");
        Platform.setImplicitExit(false);
        CountDownLatch up = new CountDownLatch(1);
        try {
            Platform.startup(up::countDown);
        } catch (IllegalStateException alreadyStarted) {
            up.countDown();
        }
        assertThat(up.await(20, TimeUnit.SECONDS)).as("JavaFX toolkit started").isTrue();
    }

    @AfterAll
    static void release() {
        FXCanvas.releaseSwtThreadAdoption();
    }

    @BeforeEach
    void setUp() {
        bridge = new RecordingBridge();
        FlutterBridge.set(bridge);
        Display display = DartMocks.dartDisplay();
        doAnswer(invocation -> {
            ((Runnable) invocation.getArgument(0)).run();
            return null;
        }).when(display.getImpl()).asyncExec(any(Runnable.class));
        // A shown shell asks the display for its siblings; this mock display holds none.
        when(display.getImpl().getShells()).thenReturn(new Shell[0]);
        Shell shell = DartMocks.dartShell(display);
        canvas = new FXCanvas(shell, SWT.NONE);
        canvas.setBounds(CANVAS_X, CANVAS_Y, CANVAS_W, CANVAS_H);
    }

    @AfterEach
    void tearDown() throws InterruptedException {
        canvas.setScene(null);
        settle();
        FlutterBridge.set(null);
    }

    @Test
    @DisplayName("a context menu is drawn where it was shown, and its item runs on a click")
    void aContextMenuIsDrawnWhereItWasShownAndTakesTheClick() throws InterruptedException {
        Label pin = new Label("P500");
        MenuItem item = new MenuItem("Set function: GPIO");
        item.setOnAction(e -> pin.setText("P500: GPIO"));
        ContextMenu menu = new ContextMenu(item);
        show(pin);

        menu.show(pin, 200, 150);
        settle();

        assertThat(menu.isShowing()).as("JavaFX shows the menu").isTrue();
        List<Shell> shells = canvas.popupShells();
        assertThat(shells).as("one shell draws the menu").hasSize(1);
        Shell shell = shells.get(0);
        assertThat(shell.getVisible()).as("the menu's shell is shown").isTrue();
        Rectangle b = shell.getBounds();
        assertThat(b.x).as("the menu's left edge sits at the point it was shown at").isCloseTo(200, within(1));
        assertThat(b.y).as("the menu's top edge sits at the point it was shown at").isCloseTo(150, within(1));
        assertThat(b.width).as("the menu's width, without its shadow").isGreaterThan(60).isLessThan(250);
        assertThat(b.height).as("one item's height, without its shadow").isGreaterThan(15).isLessThan(60);
        assertThat(paint(shell)).as("the menu's shell paints the menu").isTrue();

        click(shell, b.width / 2, b.height / 2);
        settle();

        assertThat(pin.getText()).as("the item's action ran").isEqualTo("P500: GPIO");
        assertThat(menu.isShowing()).as("the menu closed").isFalse();
        assertThat(canvas.popupShells()).as("its shell went with it").isEmpty();
        assertThat(shell.isDisposed()).isTrue();
    }

    @Test
    @DisplayName("a combo's list opens under the combo, and picking an entry changes the combo")
    void aComboListOpensUnderTheComboAndTakesTheChoice() throws InterruptedException {
        ComboBox<String> frequency = new ComboBox<>();
        frequency.getItems().addAll("32 MHz", "16 MHz", "8 MHz");
        frequency.getSelectionModel().select(0);
        show(frequency);
        hover();

        frequency.show();
        settle();

        List<Shell> shells = canvas.popupShells();
        assertThat(shells).as("one shell draws the list").hasSize(1);
        Rectangle b = shells.get(0).getBounds();
        Bounds combo = frequency.localToScreen(frequency.getLayoutBounds());
        javafx.geometry.Point2D inScene = frequency.localToScene(0, 0);
        assertThat(combo.getMinX()).as("JavaFX's screen is the display")
                .isCloseTo(CANVAS_X + inScene.getX(), within(0.01));
        assertThat(combo.getMinY()).isCloseTo(CANVAS_Y + inScene.getY(), within(0.01));
        assertThat(b.x).as("the list is aligned with the combo").isCloseTo((int) Math.round(combo.getMinX()), within(2));
        assertThat(b.y).as("the list opens under the combo")
                .isCloseTo((int) Math.round(combo.getMaxY()), within(3));
        assertThat(b.height).as("the list shows its three entries").isGreaterThan(3 * 15);

        int rowHeight = b.height / 3;
        click(shells.get(0), b.width / 2, rowHeight + rowHeight / 2);
        settle();

        assertThat(frequency.getValue()).as("the second entry was picked").isEqualTo("16 MHz");
        assertThat(frequency.isShowing()).as("the list closed").isFalse();
        assertThat(canvas.popupShells()).isEmpty();
    }

    @Test
    @DisplayName("with JavaFX on a thread of its own, a context menu is drawn and its item runs on a click")
    void aContextMenuWorksWhileJavaFxKeepsItsOwnThread() throws InterruptedException {
        Queue<Runnable> posted = new ConcurrentLinkedQueue<>();
        doAnswer(invocation -> {
            posted.add(invocation.getArgument(0));
            return null;
        }).when(canvas.getDisplay().getImpl()).asyncExec(any(Runnable.class));
        Label pin = new Label("P500");
        MenuItem item = new MenuItem("Set function: GPIO");
        item.setOnAction(e -> pin.setText("P500: GPIO"));
        ContextMenu menu = new ContextMenu(item);
        show(pin);
        runPosted(posted);
        // A host whose JavaFX this canvas cannot take over keeps JavaFX on its own thread.
        FXCanvas.releaseSwtThreadAdoption();

        Platform.runLater(() -> menu.show(pin, 200, 150));
        pumpUntil(posted, () -> !canvas.popupShells().isEmpty());

        List<Shell> shells = canvas.popupShells();
        assertThat(shells).as("one shell draws the menu").hasSize(1);
        Rectangle b = shells.get(0).getBounds();
        assertThat(b.x).isCloseTo(200, within(1));
        assertThat(b.y).isCloseTo(150, within(1));

        click(shells.get(0), b.width / 2, b.height / 2);
        pumpUntil(posted, () -> canvas.popupShells().isEmpty());

        assertThat(pin.getText()).as("the item's action ran").isEqualTo("P500: GPIO");
        assertThat(menu.isShowing()).as("the menu closed").isFalse();
    }

    @Test
    @DisplayName("the headless screen covers the whole display")
    void theHeadlessScreenCoversTheDisplay() {
        assertThat(FXCanvas.headlessGeometry(null)).isEqualTo("2560x1600-32");
        assertThat(FXCanvas.headlessGeometry(new Rectangle(0, 0, 1920, 1080))).isEqualTo("2560x1600-32");
        assertThat(FXCanvas.headlessGeometry(new Rectangle(0, 0, 3840, 2160))).isEqualTo("3840x2160-32");
        assertThat(FXCanvas.headlessGeometry(new Rectangle(2560, 0, 1920, 1200))).isEqualTo("4480x1600-32");
    }

    @Test
    @DisplayName("the opaque box of a frame leaves its translucent shadow out")
    void theOpaqueBoundsLeaveTheShadowOut() {
        int shadow = 0x40000000;
        int body = 0xFFF0F0F0;
        int[] frame = {
                shadow, shadow, shadow, shadow,
                shadow, body, body, shadow,
                shadow, body, body, shadow,
                shadow, shadow, shadow, shadow,
        };
        assertThat(FXCanvasPopups.opaqueBounds(frame, 4, 4)).containsExactly(1, 1, 2, 2);
        assertThat(FXCanvasPopups.opaqueBounds(new int[] {shadow, shadow}, 2, 1)).isNull();
    }

    private void show(javafx.scene.Node node) throws InterruptedException {
        VBox root = new VBox(16, node);
        root.setAlignment(Pos.TOP_LEFT);
        root.setPadding(new Insets(24));
        canvas.setScene(new Scene(root, CANVAS_W, CANVAS_H));
        settle();
        paintCanvas();
        settle();
    }

    /** A pointer crossing the canvas, which is how the canvas learns where it sits on the display. */
    private void hover() throws InterruptedException {
        Event e = new Event();
        e.widget = canvas;
        e.display = canvas.getDisplay();
        e.type = SWT.MouseMove;
        e.x = 5;
        e.y = 5;
        for (Listener l : canvas.getListeners(SWT.MouseMove)) {
            l.handleEvent(e);
        }
        settle();
    }

    private void click(Shell shell, int x, int y) {
        Control surface = shell.getChildren()[0];
        for (int type : new int[] {SWT.MouseMove, SWT.MouseDown, SWT.MouseUp}) {
            Event e = new Event();
            e.widget = surface;
            e.display = surface.getDisplay();
            e.type = type;
            e.x = x;
            e.y = y;
            e.button = type == SWT.MouseMove ? 0 : 1;
            for (Listener l : surface.getListeners(type)) {
                l.handleEvent(e);
            }
        }
    }

    private void paintCanvas() {
        dispatchPaint(canvas, CANVAS_W, CANVAS_H);
    }

    /** Paints the shell's surface; true if it drew anything. */
    private boolean paint(Shell shell) {
        Control surface = shell.getChildren()[0];
        Rectangle b = shell.getBounds();
        surface.setBounds(0, 0, b.width, b.height);
        bridge.comm.sent.clear();
        dispatchPaint(surface, b.width, b.height);
        return BatchEntries.of(bridge.comm.sent).stream()
                .anyMatch(entry -> entry.channel().startsWith("GC/") && entry.channel().contains("/drawImage"));
    }

    private static void dispatchPaint(Control control, int w, int h) {
        GC gc = new GC(control);
        try {
            Event e = new Event();
            e.gc = gc;
            e.width = w;
            e.height = h;
            e.widget = control;
            e.display = control.getDisplay();
            e.type = SWT.Paint;
            for (Listener listener : control.getListeners(SWT.Paint)) {
                listener.handleEvent(e);
            }
        } finally {
            gc.dispose();
        }
    }

    private static void runPosted(Queue<Runnable> posted) {
        Runnable r;
        while ((r = posted.poll()) != null) {
            r.run();
        }
    }

    /** Runs what was posted to the display, on this (the display's) thread, until {@code done} holds. */
    private static void pumpUntil(Queue<Runnable> posted, java.util.function.BooleanSupplier done)
            throws InterruptedException {
        long until = System.currentTimeMillis() + 5000;
        while (!done.getAsBoolean() && System.currentTimeMillis() < until) {
            runPosted(posted);
            Thread.sleep(5);
        }
        runPosted(posted);
    }

    /** Runs what JavaFX has queued (pulses, deferred work) on this thread, which owns JavaFX. */
    private static void settle() throws InterruptedException {
        long until = System.currentTimeMillis() + 150;
        while (System.currentTimeMillis() < until) {
            FXCanvas.drainFxRunnables();
            Thread.sleep(5);
        }
    }
}
