package org.eclipse.swt.widgets;

import dev.equo.swt.Config;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.Serializer;
import dev.equo.swt.harness.RecordingBridge;
import dev.equo.swt.harness.WireFrames;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Color;
import org.eclipse.swt.graphics.Image;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.Arguments;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.MethodSource;

import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Function;
import java.util.stream.Stream;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * A Composite with no background of its own shows its parent's background. When the parent's
 * background changes, the background the client holds for that Composite must not stay the old one.
 */
@ExtendWith(Mocks.class)
class InheritedBackgroundResendTest {

    private static final int CLIENT = 1;

    private RecordingBridge bridge;

    /** What the client holds per channel: every record's properties, merged in the order they came. */
    private final Map<String, Map<String, Object>> client = new HashMap<>();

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
        Serializer.enterConnection(CLIENT);
    }

    @AfterEach
    void tearDown() {
        Serializer.exitConnection();
        FlutterBridge.set(null);
    }

    /**
     * container (white, mode {@code containerMode}) > tile (red, mode {@code tileMode}) > inner
     * Composite (INHERIT_DEFAULT, no background) > Label. {@code container = INHERIT_DEFAULT, tile =
     * INHERIT_NONE} is a typical start-page tile. Natively, the first ancestor with a mode other
     * than INHERIT_NONE decides: with one, the inner shows the tile's colour, also after it changes.
     * With none, the inner shows its own default background.
     */
    @ParameterizedTest(name = "container {0}, tile {1}")
    @CsvSource({
            "INHERIT_DEFAULT, INHERIT_NONE",
            "INHERIT_DEFAULT, INHERIT_DEFAULT",
            "INHERIT_DEFAULT, INHERIT_FORCE",
            "INHERIT_FORCE, INHERIT_NONE",
            "INHERIT_FORCE, INHERIT_DEFAULT",
            "INHERIT_FORCE, INHERIT_FORCE",
            "INHERIT_NONE, INHERIT_DEFAULT",
            "INHERIT_NONE, INHERIT_FORCE",
    })
    @DisplayName("a background-less Composite under an inheriting ancestor follows its parent's background change")
    void childWithoutBackgroundFollowsParent(String containerMode, String tileMode) {
        Tile t = new Tile(mode(containerMode), mode(tileMode));
        deliver(t.tile);
        assertThat(t.inner.getBackground()).as("inner.getBackground() before the change").isEqualTo(t.red);
        assertThat(heldBackground(t.inner)).as("inner's background before the change").isEqualTo(wire(t.red));

        t.darken();
        deliver(t.tile);

        assertThat(heldBackground(t.tile)).as("tile's background after the change").isEqualTo(wire(t.darker));
        assertThat(t.inner.getBackground()).as("inner.getBackground() after the change").isEqualTo(t.darker);
        assertThat(heldBackground(t.inner)).as("inner's background after the change").isEqualTo(wire(t.darker));
    }

    @Test
    @DisplayName("a background-less Composite with no inheriting ancestor shows the default background, not its parent's")
    void childWithoutInheritingAncestorAnswersDefault() {
        Tile t = new Tile(SWT.INHERIT_NONE, SWT.INHERIT_NONE);
        Color bare = new Composite(Mocks.shell(), SWT.NONE).getBackground();
        deliver(t.tile);
        assertThat(t.inner.getBackground()).as("inner.getBackground() before the change").isEqualTo(bare);
        assertThat(heldBackground(t.inner)).as("inner's background before the change").isNull();
        t.darken();
        deliver(t.tile);
        assertThat(t.inner.getBackground()).as("inner.getBackground() after the change").isEqualTo(bare);
        assertThat(heldBackground(t.inner)).as("inner's background after the change").isNull();
    }

    /** Natively, under an INHERIT_DEFAULT parent only controls without a ground of their own show its background. */
    static Stream<Arguments> branches() {
        return Stream.of(
                branch("PUSH Button", p -> new Button(p, SWT.PUSH), false),
                branch("CHECK Button", p -> new Button(p, SWT.CHECK), true),
                branch("RADIO Button", p -> new Button(p, SWT.RADIO), true),
                branch("READ_ONLY Text", p -> new Text(p, SWT.READ_ONLY), true),
                branch("READ_ONLY BORDER Text", p -> new Text(p, SWT.READ_ONLY | SWT.BORDER), false),
                branch("BORDER Text", p -> new Text(p, SWT.BORDER), false),
                branch("NONE Text", p -> new Text(p, SWT.NONE), false),
                branch("Table", p -> new Table(p, SWT.NONE), false),
                branch("Tree", p -> new Tree(p, SWT.NONE), false),
                branch("Combo", p -> new Combo(p, SWT.NONE), false),
                branch("Label", p -> new Label(p, SWT.NONE), true),
                branch("Composite", p -> new Composite(p, SWT.NONE), true),
                branch("V_SCROLL Composite", p -> new Composite(p, SWT.V_SCROLL), false),
                branch("Group", p -> new Group(p, SWT.NONE), true),
                branch("Canvas", p -> new Canvas(p, SWT.NONE), true),
                branch("Link", p -> new Link(p, SWT.NONE), true),
                branch("Scale", p -> new Scale(p, SWT.NONE), true),
                branch("Sash", p -> new Sash(p, SWT.NONE), true),
                branch("ToolBar", p -> new ToolBar(p, SWT.NONE), true),
                branch("DateTime", p -> new DateTime(p, SWT.NONE), false),
                branch("Spinner", p -> new Spinner(p, SWT.NONE), false),
                branch("TabFolder", p -> new TabFolder(p, SWT.NONE), false),
                branch("ProgressBar", p -> new ProgressBar(p, SWT.NONE), false),
                branch("Slider", p -> new Slider(p, SWT.NONE), false),
                branch("List", p -> new org.eclipse.swt.widgets.List(p, SWT.NONE), false));
    }

    private static Arguments branch(String name, Function<Composite, Control> create, boolean takesParent) {
        return Arguments.of(name, create, takesParent);
    }

    @ParameterizedTest(name = "{0}")
    @MethodSource("branches")
    @DisplayName("under an INHERIT_DEFAULT parent a control takes its background only when it has no ground of its own")
    void inheritDefaultBranch(String name, Function<Composite, Control> create, boolean takesParent) {
        Shell shell = Mocks.shell();
        Color red = new Color(shell.getDisplay(), 139, 23, 23);
        Composite parent = new Composite(shell, SWT.NONE);
        parent.setBackgroundMode(SWT.INHERIT_DEFAULT);
        parent.setBackground(red);
        Control control = create.apply(parent);
        Color own = create.apply(new Composite(shell, SWT.NONE)).getBackground();
        deliver(parent);

        if (takesParent) {
            assertThat(control.getBackground()).as("getBackground()").isEqualTo(red);
            assertThat(heldBackground(control)).as("held background").isEqualTo(wire(red));
        } else {
            assertThat(control.getBackground()).as("getBackground()").isEqualTo(own);
            assertThat(heldBackground(control)).as("held background").isNull();
        }
    }

    @Test
    @DisplayName("under INHERIT_FORCE a push button takes its parent's background")
    void inheritForcePushButton() {
        Shell shell = Mocks.shell();
        Color red = new Color(shell.getDisplay(), 139, 23, 23);
        Composite parent = new Composite(shell, SWT.NONE);
        parent.setBackgroundMode(SWT.INHERIT_FORCE);
        parent.setBackground(red);
        Button push = new Button(parent, SWT.PUSH);
        deliver(parent);
        assertThat(push.getBackground()).isEqualTo(red);
        assertThat(heldBackground(push)).isEqualTo(wire(red));
    }

    /** tile (red, INHERIT_NONE) > inner (INHERIT_DEFAULT, no background) > grand, all delivered. */
    @Test
    @DisplayName("an ancestor's background mode changed on a delivered tree re-sends the descendants' background")
    void modeChangeResendsDescendants() {
        Shell shell = Mocks.shell();
        Color red = new Color(shell.getDisplay(), 139, 23, 23);
        Composite container = new Composite(shell, SWT.NONE);
        Composite tile = new Composite(container, SWT.NONE);
        tile.setBackground(red);
        Composite inner = new Composite(tile, SWT.NONE);
        inner.setBackgroundMode(SWT.INHERIT_DEFAULT);
        Composite grand = new Composite(inner, SWT.NONE);
        Color bare = new Composite(shell, SWT.NONE).getBackground();
        deliver(container);
        assertThat(inner.getBackground()).as("inner before").isEqualTo(bare);
        assertThat(grand.getBackground()).as("grand before").isEqualTo(bare);

        tile.setBackgroundMode(SWT.INHERIT_DEFAULT);
        deliver(container);
        assertThat(inner.getBackground()).as("inner under DEFAULT").isEqualTo(red);
        assertThat(grand.getBackground()).as("grand under DEFAULT").isEqualTo(red);
        assertThat(heldBackground(inner)).as("inner's held background under DEFAULT").isEqualTo(wire(red));
        assertThat(heldBackground(grand)).as("grand's held background under DEFAULT").isEqualTo(wire(red));

        tile.setBackgroundMode(SWT.INHERIT_NONE);
        deliver(container);
        assertThat(inner.getBackground()).as("inner under NONE again").isEqualTo(bare);
        assertThat(grand.getBackground()).as("grand under NONE again").isEqualTo(bare);
        assertThat(heldBackground(inner)).as("inner's held background under NONE again").isNull();
        assertThat(heldBackground(grand)).as("grand's held background under NONE again").isNull();
    }

    /** container (red, INHERIT_FORCE) > tile (no background) > inner. */
    @Test
    @DisplayName("a background image set on a delivered tile and cleared again re-sends what its descendants show")
    void backgroundImageResendsDescendants() {
        Shell shell = Mocks.shell();
        Color red = new Color(shell.getDisplay(), 139, 23, 23);
        Composite container = new Composite(shell, SWT.NONE);
        container.setBackgroundMode(SWT.INHERIT_FORCE);
        container.setBackground(red);
        Composite tile = new Composite(container, SWT.NONE);
        Composite inner = new Composite(tile, SWT.NONE);
        Color bare = new Composite(shell, SWT.NONE).getBackground();
        deliver(container);
        assertThat(heldBackground(inner)).as("inner's held background before").isEqualTo(wire(red));

        Image image = new Image(shell.getDisplay(), 4, 4);
        tile.setBackgroundImage(image);
        deliver(container);
        assertThat(tile.getBackground()).as("tile with the image").isEqualTo(bare);
        assertThat(inner.getBackground()).as("inner under the image").isEqualTo(bare);
        assertThat(heldBackground(inner)).as("inner's held background under the image").isNull();

        tile.setBackgroundImage(null);
        deliver(container);
        assertThat(tile.getBackground()).as("tile without the image").isEqualTo(red);
        assertThat(inner.getBackground()).as("inner without the image").isEqualTo(red);
        assertThat(heldBackground(inner)).as("inner's held background without the image").isEqualTo(wire(red));
        image.dispose();
    }

    /** tile (red, INHERIT_FORCE) > owned (blue) > under; tile > label (own red); tile > bare; tile > pictured (image) > underPicture. */
    @Test
    @DisplayName("a parent's background change re-sends no descendant that shows a background of its own")
    void ownBackgroundEndsTheResend() {
        Shell shell = Mocks.shell();
        Color red = new Color(shell.getDisplay(), 139, 23, 23);
        Color darker = new Color(shell.getDisplay(), 114, 20, 22);
        Color blue = new Color(shell.getDisplay(), 20, 40, 160);
        Composite tile = new Composite(shell, SWT.NONE);
        tile.setBackgroundMode(SWT.INHERIT_FORCE);
        tile.setBackground(red);
        Composite owned = new Composite(tile, SWT.NONE);
        owned.setBackground(blue);
        Composite under = new Composite(owned, SWT.NONE);
        Label label = new Label(tile, SWT.NONE);
        label.setBackground(red);
        Composite bare = new Composite(tile, SWT.NONE);
        Composite pictured = new Composite(tile, SWT.NONE);
        Image image = new Image(shell.getDisplay(), 4, 4);
        pictured.setBackgroundImage(image);
        Composite underPicture = new Composite(pictured, SWT.NONE);
        Color plain = new Composite(shell, SWT.NONE).getBackground();
        deliver(tile);

        tile.setBackground(darker);

        assertThat(bridge.dirtied).as("queued after the tile's change")
                .contains(bare.getImpl())
                .doesNotContain(owned.getImpl(), under.getImpl(), label.getImpl(), pictured.getImpl(), underPicture.getImpl());
        assertThat(owned.getBackground()).isEqualTo(blue);
        assertThat(under.getBackground()).isEqualTo(blue);
        assertThat(label.getBackground()).isEqualTo(red);
        assertThat(pictured.getBackground()).isEqualTo(plain);
        assertThat(underPicture.getBackground()).isEqualTo(plain);
        image.dispose();
    }

    private static int mode(String name) {
        switch (name) {
            case "INHERIT_NONE": return SWT.INHERIT_NONE;
            case "INHERIT_DEFAULT": return SWT.INHERIT_DEFAULT;
            case "INHERIT_FORCE": return SWT.INHERIT_FORCE;
            default: throw new IllegalArgumentException(name);
        }
    }

    /** A start-page tile: a coloured Composite holding a background-less Composite and a Label. */
    private static final class Tile {
        final Composite container;
        final Composite tile;
        final Composite inner;
        final Label label;
        final Color red;
        final Color darker;

        Tile(int containerMode, int tileMode) {
            Shell shell = Mocks.shell();
            red = new Color(shell.getDisplay(), 139, 23, 23);
            darker = new Color(shell.getDisplay(), 114, 20, 22);
            container = new Composite(shell, SWT.NONE);
            container.setBackgroundMode(containerMode);
            container.setBackground(shell.getDisplay().getSystemColor(SWT.COLOR_WHITE));
            tile = new Composite(container, SWT.NONE);
            tile.setBackgroundMode(tileMode);
            tile.setBackground(red);
            inner = new Composite(tile, SWT.NONE);
            inner.setBackgroundMode(SWT.INHERIT_DEFAULT);
            label = new Label(inner, SWT.NONE);
            label.setBackground(red);
        }

        /** What the tile's hover does: the tile and its Label change colour, the inner is not touched. */
        void darken() {
            tile.setBackground(darker);
            label.setBackground(darker);
        }
    }

    private Object heldBackground(Widget widget) {
        Map<String, Object> held = client.get(channelOf(widget));
        assertThat(held).as("the client holds %s", widget).isNotNull();
        return held.get("background");
    }

    /** How a colour reads on the wire, taken from a Label that has it as its own background. */
    private Object wire(Color color) {
        Label probe = new Label(Mocks.shell(), SWT.NONE);
        probe.setBackground(color);
        Object value = null;
        for (WireFrames.Record r : frameOf(probe)) if (r.channel().equals(channelOf(probe))) value = r.state().get("background");
        probe.dispose();
        assertThat(value).as("wire form of %s", color).isNotNull();
        return value;
    }

    private static String channelOf(Widget widget) {
        return widget.getClass().getSimpleName() + "/" + widget.hashCode();
    }

    /**
     * Writes what a flush sends, {@code widget}'s tree and every widget queued since the last
     * delivery, and applies it to {@link #client}.
     */
    private void deliver(Widget widget) {
        Serializer.Tape tape = new Serializer.Tape(CLIENT);
        List<WireFrames.Record> frame;
        try {
            tape.describe((DartWidget) widget.getImpl());
            for (Object queued : bridge.dirtied) {
                DartWidget impl = (DartWidget) queued;
                // The mocked shell has no value to describe.
                if (impl.getValue() != null) tape.describeQueued(impl);
            }
            bridge.dirtied.clear();
            frame = WireFrames.records(tape.frame().payload());
        } finally {
            tape.release();
        }
        for (WireFrames.Record r : frame) {
            Map<String, Object> held = client.computeIfAbsent(r.channel(), k -> new HashMap<>());
            if (!r.state().containsKey("_d")) held.clear();
            for (Map.Entry<String, Object> e : r.state().entrySet()) {
                if (e.getKey().startsWith("_")) continue;
                held.put(e.getKey(), e.getValue());
            }
            @SuppressWarnings("unchecked")
            List<String> changed = (List<String>) r.state().get("_d");
            if (changed != null) for (String key : changed) if (!r.state().containsKey(key)) held.remove(key);
        }
    }

    /** The frame a flush writes for {@code widget}, credited as delivered. */
    private static List<WireFrames.Record> frameOf(Widget widget) {
        Serializer.Tape tape = new Serializer.Tape(CLIENT);
        try {
            tape.describe((DartWidget) widget.getImpl());
            return WireFrames.records(tape.frame().payload());
        } finally {
            tape.release();
        }
    }
}
