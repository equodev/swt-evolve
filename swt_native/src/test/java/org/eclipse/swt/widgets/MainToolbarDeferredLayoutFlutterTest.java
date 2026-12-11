package org.eclipse.swt.widgets;

import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import dev.equo.swt.DecorationsAlign;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import dev.equo.swt.harness.RecordingComm;
import org.eclipse.e4.ui.workbench.renderers.swt.TrimBarLayout;
import org.eclipse.e4.ui.workbench.renderers.swt.TrimmedPartLayout;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Rectangle;
import org.eclipse.swt.layout.RowLayout;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * A contribution the workbench renders into the main toolbar after it was laid out asks for its
 * place with a deferred Shell layout ({@code requestLayout()}), which defers the layout to the Shell. When the Shell runs it,
 * the trim lays the new bar out among the others, as native SWT does, and the client is sent where
 * each bar now is.
 */
@Tag("flutter-it")
class MainToolbarDeferredLayoutFlutterTest {

    private ConfigFlags savedFlags;
    private Display display;
    private Shell shell;
    private Composite top;
    private RecordingBridge bridge;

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
        savedFlags = Config.getConfigFlags();
        ConfigFlags flags = savedFlags.copy();
        // The menu button at the bar's leading edge shifts every contribution right of the trim layout.
        flags.decorations_align = DecorationsAlign.VLEFT;
        flags.system_menu_bar = false;
        Config.setConfigFlags(flags);
        bridge = new RecordingBridge();
        FlutterBridge.set(bridge);
        display = new Display();
        shell = new Shell(display);
        Menu menuBar = new Menu(shell, SWT.BAR);
        new MenuItem(menuBar, SWT.CASCADE).setText("File");
        shell.setMenuBar(menuBar);
        TrimmedPartLayout trim = new TrimmedPartLayout();
        shell.setLayout(trim);
        top = trim.getTrimComposite(shell, SWT.TOP);
        top.setLayout(new TrimBarLayout(true));
        shell.setBounds(0, 0, 1200, 600);
        top.setBounds(0, 0, 1200, 40);
    }

    @AfterEach
    void tearDown() {
        if (display != null && !display.isDisposed())
            display.dispose();
        FlutterBridge.set(null);
        Config.setConfigFlags(savedFlags);
    }

    /** A contribution as the workbench renders one: a Composite holding its ToolBar. */
    private Composite contribution(String... items) {
        Composite wrapper = new Composite(top, SWT.NONE);
        wrapper.setLayout(new RowLayout());
        ToolBar bar = new ToolBar(wrapper, SWT.FLAT);
        for (String text : items)
            new ToolItem(bar, SWT.PUSH).setText(text);
        return wrapper;
    }

    private void drain() {
        while (display.readAndDispatch()) {
        }
    }

    /** The bounds the client holds for {@code widget}: the last ones a record sent it. */
    @SuppressWarnings("unchecked")
    private Map<String, Object> sentBounds(Widget widget) {
        String channel = "/" + widget.hashCode();
        Map<String, Object> bounds = null;
        for (RecordingComm.Frame frame : bridge.comm.sent) {
            if (frame.wire == 0 || !frame.event.endsWith(channel)) continue;
            Object b = frame.state().get("bounds");
            if (b != null) bounds = (Map<String, Object>) b;
        }
        return bounds;
    }

    private static Map<String, Object> asSent(Rectangle r) {
        return Map.of("x", r.x, "y", r.y, "width", r.width, "height", r.height);
    }

    @Test
    void a_bar_added_later_with_requestLayout_is_placed_between_its_neighbours() {
        Composite first = contribution("Save", "Undo");
        Composite last = contribution("Back", "Forward");
        top.layout(true);
        drain();

        Composite[] late = new Composite[1];
        display.asyncExec(() -> {
            late[0] = new Composite(top, SWT.NONE);
            late[0].setLayout(new RowLayout());
            ToolBar bar = new ToolBar(late[0], SWT.FLAT);
            // What Control.requestLayout() does, which SWT 3.103 lacks.
            shell.layout(new Control[] { bar }, SWT.DEFER);
            for (String text : new String[] { "Analysis", "Peaks", "Report" })
                new ToolItem(bar, SWT.PUSH).setText(text);
            late[0].moveBelow(first);
        });
        drain();

        Rectangle a = first.getBounds();
        Rectangle b = late[0].getBounds();
        Rectangle c = last.getBounds();
        assertThat(b.width).as("late bar width").isPositive();
        assertThat(b.x).as("late bar starts where the first one ends").isEqualTo(a.x + a.width);
        assertThat(c.x).as("the next bar moves past the late one").isEqualTo(b.x + b.width);
        for (Composite bar : new Composite[] { first, late[0], last })
            assertThat(sentBounds(bar)).as("what the client holds for " + bar).isEqualTo(asSent(bar.getBounds()));
    }
}
