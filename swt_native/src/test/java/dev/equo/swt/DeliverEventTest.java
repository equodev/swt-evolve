package dev.equo.swt;

import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.widgets.Button;
import org.eclipse.swt.widgets.Canvas;
import org.eclipse.swt.widgets.Control;
import org.eclipse.swt.widgets.DartWidget;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Event;
import org.eclipse.swt.widgets.Mocks;
import org.eclipse.swt.widgets.Shell;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.TimeUnit;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/** An event a program delivers reaches the application prepared as one the client sent. */
class DeliverEventTest {

    /** Hands one event to the bridge: as the client does, or through {@link FlutterBridge#deliverEvent}. */
    private interface Door {
        void send(Control control, String channel, Event event);
    }

    private final Door client = (control, channel, event) ->
            bridge().comm.fireContaining(FlutterBridge.event(impl(control), channel), event);
    private final Door program = (control, channel, event) ->
            FlutterBridge.deliverEvent(impl(control), channel, event);

    private RecordingBridge bridge;
    private Display display;
    private Shell shell;
    private Canvas canvas;
    private Button button;
    private final List<String> heard = new ArrayList<>();
    private final List<Integer> times = new ArrayList<>();

    @BeforeAll
    static void useEquo() {
        Config.forceEquo();
    }

    @AfterAll
    static void reset() {
        Config.defaultToEclipse();
    }

    @BeforeEach
    void setUp() {
        bridge = new RecordingBridge();
        FlutterBridge.set(bridge);
        display = new Display();
        shell = new Shell(display);
        shell.setBounds(0, 0, 300, 300);
        canvas = new Canvas(shell, SWT.NONE);
        canvas.setBounds(0, 0, 200, 100);
        button = new Button(shell, SWT.CHECK);
        button.setBounds(0, 100, 200, 30);
        canvas.addListener(SWT.MouseMove, e -> heard.add("move " + e.y));
        canvas.addListener(SWT.MouseDown, e -> {
            heard.add("down " + e.y);
            times.add(e.time);
        });
        canvas.addListener(SWT.KeyDown, e -> heard.add("key " + (int) e.character));
        button.addListener(SWT.Selection, e -> heard.add("selection " + button.getSelection()));
        shell.open();
        drain();
        heard.clear();
    }

    @AfterEach
    void tearDown() {
        if (display != null && !display.isDisposed()) display.dispose();
        FlutterBridge.set(null);
    }

    private RecordingBridge bridge() {
        return bridge;
    }

    private static DartWidget impl(Control control) {
        return (DartWidget) control.getImpl();
    }

    private void drain() {
        while (display.readAndDispatch()) {
        }
    }

    private static Event at(int y) {
        Event e = new Event();
        e.y = y;
        e.button = 1;
        return e;
    }

    private static Event ctrlS() {
        Event e = new Event();
        e.keyCode = 's';
        e.character = 's';
        e.stateMask = SWT.CTRL;
        return e;
    }

    private static int now() {
        return (int) (System.nanoTime() / 1_000_000L);
    }

    @Test
    void theListenerSeesTheTimeOfTheDeliveryNotOfTheClientsLastEvent() throws Exception {
        client.send(canvas, "Mouse/MouseDown", at(1));
        drain();
        Thread.sleep(50);

        int before = now();
        program.send(canvas, "Mouse/MouseDown", at(2));
        int after = now();
        drain();

        assertThat(heard).containsExactly("down 1", "down 2");
        assertThat(times.get(1)).isBetween(before, after);
    }

    @Test
    void aCtrlChordCarriesItsControlCharacter() {
        onLinux(() -> program.send(canvas, "Key/KeyDown", ctrlS()));
        drain();

        assertThat(heard).containsExactly("key 19");
    }

    @Test
    void theApplicationHearsTheSameFromTheClientAndFromAProgram() {
        List<String> fromClient = heardFrom(client);
        button.setSelection(false);
        List<String> fromProgram = heardFrom(program);

        assertThat(fromClient)
                .containsExactly("move 2", "down 2", "move 3", "key 19", "selection true");
        assertThat(fromProgram).isEqualTo(fromClient);
    }

    private List<String> heardFrom(Door door) {
        heard.clear();
        door.send(canvas, "MouseMove/MouseMove", at(1));
        door.send(canvas, "MouseMove/MouseMove", at(2));
        door.send(canvas, "Mouse/MouseDown", at(2));
        door.send(canvas, "MouseMove/MouseMove", at(3));
        onLinux(() -> door.send(canvas, "Key/KeyDown", ctrlS()));
        door.send(button, "Selection/Selection", null);
        drain();
        return new ArrayList<>(heard);
    }

    @Test
    void anotherThreadMayDeliverAndTheListenersRunOnTheDisplaysThread() throws Exception {
        List<Thread> ranOn = new ArrayList<>();
        canvas.addListener(SWT.MouseDown, e -> ranOn.add(Thread.currentThread()));

        Thread other = new Thread(() -> program.send(canvas, "Mouse/MouseDown", at(1)));
        other.start();
        other.join();
        assertThat(ranOn).as("nothing runs before the display's turn").isEmpty();
        drain();

        assertThat(ranOn).containsExactly(display.getThread());
    }

    @Test
    void nothingIsDeliveredToADisposedWidget() {
        DartWidget disposed = impl(canvas);
        canvas.dispose();

        FlutterBridge.deliverEvent(disposed, "Mouse/MouseDown", at(1));
        drain();

        assertThat(heard).isEmpty();
    }

    @Test
    void aChannelTheWidgetDoesNotTakeIsRefused() {
        assertThatThrownBy(() -> program.send(button, "Tree/Expand", new Event()))
                .isInstanceOf(IllegalArgumentException.class)
                .hasMessageContaining("Tree/Expand");
        drain();

        assertThat(heard).isEmpty();
    }

    /** Cocoa keeps a chord's own character; GTK and Win32 report the control character. */
    private static void onLinux(Runnable run) {
        String saved = System.getProperty("os.name");
        System.setProperty("os.name", "Linux");
        try {
            run.run();
        } finally {
            System.setProperty("os.name", saved);
        }
    }

    /** What logs is chosen once per JVM, so the debug log is read from a JVM of its own. */
    @Test
    void theDebugLogShowsTheEvent() throws Exception {
        String java = System.getProperty("java.home") + File.separator + "bin" + File.separator + "java";
        Process process = new ProcessBuilder(java,
                "-cp", System.getProperty("java.class.path"),
                "-Ddev.equo.swt.loadLibrary=false",
                "-Ddev.equo.swt.debug=true",
                "-XX:+EnableDynamicAgentLoading",
                Debugged.class.getName())
                .redirectErrorStream(true)
                .start();
        boolean exited = process.waitFor(2, TimeUnit.MINUTES);
        String output = new String(process.getInputStream().readAllBytes(), StandardCharsets.UTF_8);
        if (!exited) process.destroyForcibly();

        assertThat(exited).as("the run finished").isTrue();
        assertThat(process.exitValue()).as(output).isZero();
        assertThat(output).containsPattern("recv: Button/-?\\d+/Selection/Selection: Event \\{.* x=4321 ");
    }

    static final class Debugged {
        public static void main(String[] args) {
            try {
                Config.forceEquo();
                FlutterBridge.set(new RecordingBridge());
                Button button = new Button(Mocks.shell(), SWT.PUSH);
                Event event = new Event();
                event.x = 4321;
                FlutterBridge.deliverEvent(impl(button), "Selection/Selection", event);
                System.exit(0);
            } catch (Throwable t) {
                t.printStackTrace(System.out);
                System.exit(1);
            }
        }
    }
}
