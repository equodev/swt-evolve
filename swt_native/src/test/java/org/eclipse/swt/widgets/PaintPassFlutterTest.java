package org.eclipse.swt.widgets;

import dev.equo.swt.Config;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import dev.equo.swt.harness.RecordingComm;
import org.eclipse.swt.SWT;
import org.eclipse.swt.SWTException;
import org.eclipse.swt.layout.FillLayout;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/** The Paints a turn asks for run in one pass and reach the client in one message. */
@Tag("flutter-it")
class PaintPassFlutterTest {

    private RecordingBridge bridge;
    private Display display;
    private Shell shell;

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
    }

    @AfterEach
    void tearDown() {
        if (display != null && !display.isDisposed())
            display.dispose();
        FlutterBridge.set(null);
    }

    private void drain() {
        while (display.readAndDispatch()) {
        }
    }

    private Canvas canvas(int x) {
        Canvas c = new Canvas(shell, SWT.NONE);
        c.setBounds(x, 0, 100, 100);
        return c;
    }

    @Test
    void aControlRedrawnFromAnothersPaintIsPaintedInTheSamePassAndMessage() {
        // As a ruler follows the text it numbers.
        Canvas text = canvas(0), ruler = canvas(150);
        int[] rulerPaints = { 0 };
        text.addListener(SWT.Paint, e -> {
            e.gc.drawLine(0, 0, 50, 10);
            ruler.redraw();
        });
        ruler.addListener(SWT.Paint, e -> {
            rulerPaints[0]++;
            e.gc.drawLine(0, 0, 10, 50);
        });
        shell.open();
        drain();
        rulerPaints[0] = 0;
        int before = bridge.comm.messages.get();

        text.redraw();
        drain();

        assertThat(rulerPaints[0]).as("the ruler painted once").isEqualTo(1);
        assertThat(bridge.comm.messages.get() - before).as("the text's and the ruler's paints, one message").isEqualTo(1);
    }

    @Test
    void aControlCreatedBehindQueuedRunnablesReachesTheClientAlreadyPainted() {
        // Eclipse Forms' Section sets its header image from its first Paint, and the client styles
        // what the control holds by that image: shown before that Paint, it changes style a moment later.
        shell.open();
        drain();
        for (int i = 0; i < 8; i++) display.asyncExec(() -> {
        });
        int[] paints = { 0 };
        Canvas c = paintedCanvas(paints);

        assertThat(paintsAtFirstSend(c, paints, bridge.comm.sent.size()))
                .as("Paints run by the turn the control first went out").isEqualTo(1);
    }

    @Test
    void aMessageToAControlNotSentYetWaitsForItsFirstPaint() {
        shell.open();
        drain();
        int[] paints = { 0 };
        Canvas c = paintedCanvas(paints);
        String channel = "/" + c.hashCode();
        int sentBefore = bridge.comm.sent.size();

        FlutterBridge.send((DartWidget) c.getImpl(), dev.equo.swt.WireTable.CHANNEL_ACTIVATION,
                dev.equo.swt.Java8.map("active", true));

        assertThat(paintsAtFirstSend(c, paints, sentBefore))
                .as("Paints run by the time the control first went out").isEqualTo(1);
        drain();
        assertThat(framesOn(sentBefore, name -> name.endsWith(channel + "/activation")))
                .as("the message still reaches the client").isEqualTo(1);
    }

    /** Whether {@code event} is on {@code channel}, a widget's, and not on one whose id only starts with the same digits. */
    private static boolean addresses(String event, String channel) {
        return event.endsWith(channel) || event.contains(channel + "/");
    }

    /** Leaves the event loop's flush to a pending pass as often as it may be, so the next one runs it. */
    private void useUpTheTurnsLeftToThePass() {
        for (int i = 0; i < 3; i++) FlutterBridge.updateFrame();
    }

    @Test
    void aFailureNoHandlerTakesLeavesAPassRunByTheFlushAsTheEventLoopThrowsIt() {
        shell.open();
        drain();
        RuntimeException failure = new IllegalStateException("send");
        paintedCanvas(new int[1]);
        FlutterBridge.sendAfterRecords(() -> {
            throw failure;
        });
        useUpTheTurnsLeftToThePass();

        assertThatThrownBy(FlutterBridge::updateFrame).isInstanceOfSatisfying(SWTException.class, e -> {
            assertThat(e.code).isEqualTo(SWT.ERROR_FAILED_EXEC);
            assertThat(e.throwable).isSameAs(failure);
        });
    }

    @Test
    void aPassRunByTheFlushPaintsAtTheBoundsADeferredLayoutGives() {
        shell.open();
        drain();
        Composite host = new Composite(shell, SWT.NONE);
        host.setBounds(0, 0, 200, 200);
        Canvas c = new Canvas(host, SWT.NONE);
        c.setBounds(0, 0, 10, 10);
        List<Integer> widths = new ArrayList<>();
        c.addListener(SWT.Paint, e -> widths.add(c.getSize().x));
        c.redraw();
        host.setLayout(new FillLayout());
        host.layout(null, SWT.DEFER);
        useUpTheTurnsLeftToThePass();

        FlutterBridge.updateFrame();

        assertThat(widths).containsExactly(200);
    }

    @Test
    void aFlushThatMustRunNoApplicationCodePaintsNothing() {
        shell.open();
        drain();
        int[] paints = { 0 };
        Canvas c = paintedCanvas(paints);
        int sentBefore = bridge.comm.sent.size();

        for (int i = 0; i < 10; i++) FlutterBridge.updateFrameWithoutPainting();

        assertThat(paints[0]).as("Paints run inside the wait").isZero();
        assertThat(framesOn(sentBefore, name -> addresses(name, "/" + c.hashCode())))
                .as("the records go ahead of the pass").isPositive();
        drain();
        assertThat(paints[0]).as("the event loop still runs the pass").isEqualTo(1);
    }

    @Test
    void aMessageHeldForAClientNotReadyYetFollowsItsControlsRecord() {
        display.dispose();
        bridge = RecordingBridge.awaitingClient();
        FlutterBridge.set(bridge);
        display = new Display();
        shell = new Shell(display);
        shell.setBounds(0, 0, 300, 300);
        shell.open();
        Canvas c = paintedCanvas(new int[1]);
        // Hidden, so it is described in a record of its own rather than with its parent.
        c.setVisible(false);
        FlutterBridge.send((DartWidget) c.getImpl(), dev.equo.swt.WireTable.CHANNEL_ACTIVATION,
                dev.equo.swt.Java8.map("active", true));
        drain();
        String channel = "/" + c.hashCode();
        assertThat(framesOn(0, name -> name.endsWith(channel + "/activation")))
                .as("the message before the client can have the control").isZero();

        bridge.clientConnects();
        drain();

        List<String> about = channelsSince(0).stream()
                .filter(e -> e.equals("Canvas" + channel) || e.endsWith(channel + "/activation"))
                .collect(java.util.stream.Collectors.toList());
        assertThat(about).containsExactly("Canvas" + channel, "Canvas" + channel + "/activation");
    }

    @Test
    void aHeldSendThatFailsDoesNotStopTheOthers() {
        shell.open();
        drain();
        paintedCanvas(new int[1]);
        RuntimeException failure = new IllegalStateException("send");
        boolean[] ran = { false };
        FlutterBridge.sendAfterRecords(() -> {
            throw failure;
        });
        FlutterBridge.sendAfterRecords(() -> ran[0] = true);

        assertThatThrownBy(FlutterBridge::update).isSameAs(failure);

        assertThat(ran[0]).isTrue();
    }

    @Test
    void aSendMadeByAPaintFollowsTheOnesHeldBeforeThePass() {
        shell.open();
        drain();
        List<String> sends = new ArrayList<>();
        repaintedWith(0, () -> FlutterBridge.sendAfterRecords(() -> sends.add("from the paint")));
        FlutterBridge.sendAfterRecords(() -> sends.add("before the pass"));

        drain();

        assertThat(sends).containsExactly("before the pass", "from the paint");
    }

    @Test
    void aMessageToAControlFollowsTheOneHeldForItOnceItsRecordIsSent() {
        shell.open();
        drain();
        Canvas c = paintedCanvas(new int[1]);
        // Hidden, so it is described in a record of its own rather than with its parent.
        c.setVisible(false);
        DartWidget control = (DartWidget) c.getImpl();
        repaintedWith(150, () -> {
            FlutterBridge.update();
            assertThat(FlutterBridge.isQueued(control)).as("still waiting for the flush").isFalse();
            FlutterBridge.send(control, dev.equo.swt.WireTable.CHANNEL_MENU_VERDICT, dev.equo.swt.Java8.map("doit", true));
        });
        int sentBefore = bridge.comm.sent.size();
        FlutterBridge.send(control, dev.equo.swt.WireTable.CHANNEL_ACTIVATION, dev.equo.swt.Java8.map("active", true));

        drain();

        String channel = "Canvas/" + c.hashCode() + "/";
        assertThat(channelsSince(sentBefore).stream().filter(e -> e.startsWith(channel))
                .collect(java.util.stream.Collectors.toList()))
                .containsExactly(channel + "activation", channel + "menu/verdict");
    }

    @Test
    void aSendMadeByAPaintLeavesTheControlsStillToPaintOutOfTheClient() {
        shell.open();
        drain();
        repaintedWith(0, () -> FlutterBridge.sendAfterRecords(() -> {
        }));
        int[] paints = { 0 };
        int sentBefore = bridge.comm.sent.size();
        Canvas c = new Canvas(shell, SWT.NONE);
        c.setBounds(150, 0, 100, 100);
        int[] sentAtPaint = { -1 };
        c.addListener(SWT.Paint, e -> {
            paints[0]++;
            sentAtPaint[0] = (int) framesOn(sentBefore, name -> addresses(name, "/" + c.hashCode()));
        });
        c.redraw();

        drain();

        assertThat(paints[0]).isEqualTo(1);
        assertThat(sentAtPaint[0]).as("frames about the control before its first Paint").isZero();
    }

    @Test
    void aSendMadeInAnEventLoopAPaintRunsDoesNotWaitForThatPaintToEnd() {
        // A dialog opened from a paint listener: what it focuses has to reach the client while it is open.
        shell.open();
        drain();
        boolean[] sent = { false };
        boolean[] sentInTheLoop = { false };
        repaintedWith(0, () -> {
            FlutterBridge.sendAfterRecords(() -> sent[0] = true);
            display.readAndDispatch();
            sentInTheLoop[0] = sent[0];
        });

        drain();

        assertThat(sentInTheLoop[0]).isTrue();
    }

    @Test
    void aControlIsSkinnedBeforeAPassRunByTheFlushPaintsIt() {
        shell.open();
        drain();
        List<String> events = new ArrayList<>();
        display.addListener(SWT.Skin, e -> events.add("skin"));
        Canvas c = canvas(0);
        c.addListener(SWT.Paint, e -> events.add("paint"));
        c.redraw();
        useUpTheTurnsLeftToThePass();

        FlutterBridge.updateFrame();

        assertThat(events).containsExactly("skin", "paint");
    }

    @Test
    void aSendThatFailsBehindRecordsSentLaterIsReported() {
        display.dispose();
        bridge = RecordingBridge.awaitingClient();
        FlutterBridge.set(bridge);
        display = new Display();
        shell = new Shell(display);
        shell.open();
        paintedCanvas(new int[1]);
        RuntimeException failure = new IllegalStateException("send");
        FlutterBridge.sendAfterRecords(() -> {
            throw failure;
        });
        drain();
        List<Throwable> reported = new ArrayList<>();
        dev.equo.swt.spi.FlutterBridgeSpi.registerFailureListener((where, e) -> reported.add(e));
        try {
            bridge.clientConnects();
            drain();
        } finally {
            dev.equo.swt.spi.FlutterBridgeSpi.registerFailureListener((where, e) -> {
            });
        }

        assertThat(reported).containsExactly(failure);
    }

    /** The channels sent on since {@code from}, in order, those inside a batch included. */
    private List<String> channelsSince(int from) {
        List<String> channels = new ArrayList<>();
        for (RecordingComm.Frame f : bridge.comm.sent.subList(from, bridge.comm.sent.size())) {
            if (dev.equo.swt.comm.MessageBatch.EVENT.equals(f.event))
                channels.addAll(dev.equo.swt.harness.GcFrames.channels(List.of(f)));
            else
                channels.add(f.event);
        }
        return channels;
    }

    /** The frames sent since {@code from} on a channel {@code named} accepts, those inside a batch included. */
    private long framesOn(int from, java.util.function.Predicate<String> named) {
        return channelsSince(from).stream().filter(named).count();
    }

    /** Has the next pass paint a Canvas at {@code x} that runs {@code onPaint}. */
    private void repaintedWith(int x, Runnable onPaint) {
        Canvas c = canvas(x);
        c.addListener(SWT.Paint, e -> onPaint.run());
        c.redraw();
    }

    /** A Canvas created this turn whose listener counts its Paints in {@code paints}. */
    private Canvas paintedCanvas(int[] paints) {
        Canvas c = new Canvas(shell, SWT.NONE);
        c.addListener(SWT.Paint, e -> {
            paints[0]++;
            e.gc.drawLine(0, 0, 10, 10);
        });
        c.setBounds(0, 0, 100, 100);
        return c;
    }

    /** How many Paints {@code c} had when its first frame after {@code sentBefore} went out, a turn at a time; -1 if none did. */
    private int paintsAtFirstSend(Canvas c, int[] paints, int sentBefore) {
        String channel = "/" + c.hashCode();
        for (int i = 0; i < 20; i++) {
            if (bridge.comm.sent.subList(sentBefore, bridge.comm.sent.size()).stream().anyMatch(f -> addresses(f.event, channel)))
                return paints[0];
            display.readAndDispatch();
        }
        return -1;
    }

    @Test
    void aControlThatRedrawsItselfWhilePaintingIsPaintedAgainInTheNextPass() {
        // A pass never runs a control twice, so it ends.
        Canvas c = canvas(0);
        int[] paints = { 0 };
        c.addListener(SWT.Paint, e -> {
            paints[0]++;
            e.gc.drawLine(0, 0, paints[0], 10);
            if (paints[0] % 2 == 1) c.redraw();
        });
        shell.open();
        drain();
        paints[0] = 0;
        int before = bridge.comm.messages.get();

        c.redraw();
        drain();

        assertThat(paints[0]).as("painted, then once more in the next pass").isEqualTo(2);
        assertThat(bridge.comm.messages.get() - before).as("a message per pass").isEqualTo(2);
    }
}
