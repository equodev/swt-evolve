package dev.equo.swt.awt;

import java.awt.Frame;
import java.util.ArrayList;
import java.util.List;

import org.eclipse.swt.SWT;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.within;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

/**
 * The client sizes the frame of an island it draws. One it does not draw, in a tab that is not
 * selected, takes SWT's size as native {@code SWT_AWT}'s frame does: an application that placed
 * something for the size the island had places it again only when Swing says it was resized.
 */
class SwingIslandUndrawnSizeTest {

    private static final int WIDE = 1749;
    private static final int NARROW = 1408;
    private static final int HEIGHT = 1403;

    private final Frame frame = mock(Frame.class);
    private final int[] size = {0, 0};
    /** Every width the frame was given from SWT's side, in order. */
    private final List<Integer> widths = new ArrayList<>();
    private Display display;
    private Composite tab;
    private Composite island;

    @BeforeEach
    void setUp() {
        FlutterBridge.set(new RecordingBridge());
        display = new Display();
        Shell shell = new Shell(display, SWT.SHELL_TRIM);
        shell.setVisible(true);
        tab = new Composite(shell, SWT.NONE);
        island = new Composite(tab, SWT.NONE);
        when(frame.getWidth()).thenAnswer(call -> size[0]);
        when(frame.getHeight()).thenAnswer(call -> size[1]);
        doAnswer(call -> {
            size[0] = call.getArgument(0);
            size[1] = call.getArgument(1);
            widths.add(size[0]);
            return null;
        }).when(frame).setSize(anyInt(), anyInt());
    }

    @AfterEach
    void tearDown() {
        if (display != null && !display.isDisposed()) display.dispose();
        FlutterBridge.set(null);
    }

    /** The tab is selected, and the client drew its island at so many Swing pixels per SWT unit. */
    private void drawn(double swingPerSwt) throws Exception {
        resizeTo(WIDE);
        size[0] = (int) (WIDE * swingPerSwt);
        size[1] = (int) (HEIGHT * swingPerSwt);
        SwingIslandHost.followIsland(island, frame, (of, bounds) -> { });
        drainEdt();
    }

    private void resizeTo(int width) {
        tab.setBounds(30, 64, width, HEIGHT);
        island.setBounds(0, 0, width, HEIGHT);
    }

    private static void drainEdt() throws Exception {
        java.awt.EventQueue.invokeAndWait(() -> { });
    }

    @Test
    void resizedAndHiddenBeforeTheClientDrewItThenResizedBack() throws Exception {
        drawn(1);

        resizeTo(NARROW);
        tab.setVisible(false);
        drainEdt();
        resizeTo(WIDE);
        drainEdt();

        assertThat(widths).containsExactly(NARROW, WIDE);
    }

    @Test
    void resizedWhileHidden() throws Exception {
        drawn(1);

        tab.setVisible(false);
        resizeTo(NARROW);
        drainEdt();

        assertThat(widths).containsExactly(NARROW);
    }

    @Test
    void theSizeIsInSwingPixels() throws Exception {
        drawn(1.5);
        int asDrawn = size[0];

        tab.setVisible(false);
        resizeTo(NARROW);
        drainEdt();
        resizeTo(WIDE);
        drainEdt();

        assertThat(widths).hasSize(2);
        assertThat(widths.get(0)).isCloseTo(NARROW * 3 / 2, within(1));
        assertThat(widths.get(1)).as("back at the size the client drew").isEqualTo(asDrawn);
    }

    @Test
    void hiddenAtTheSizeTheClientDrewItKeepsItsFrame() throws Exception {
        // Half a pixel of height, which the client cuts and a scaled size rounds up.
        resizeTo(NARROW);
        size[0] = NARROW * 3 / 2;
        size[1] = HEIGHT * 3 / 2;
        SwingIslandHost.followIsland(island, frame, (of, bounds) -> { });
        drainEdt();

        tab.setVisible(false);
        drainEdt();

        assertThat(widths).isEmpty();
    }

    @Test
    void shownAndResizedBackBeforeTheClientDrawsIt() throws Exception {
        // The client is back at the size it last reported, and reports a size only when it changes.
        drawn(1);

        tab.setVisible(false);
        resizeTo(NARROW);
        tab.setVisible(true);
        drainEdt();
        resizeTo(WIDE);
        drainEdt();

        assertThat(widths).containsExactly(NARROW, WIDE);
    }

    @Test
    void shownAgainItIsLeftToTheClientFromTheFirstSizeTheClientGivesIt() throws Exception {
        drawn(1);
        tab.setVisible(false);
        resizeTo(NARROW);
        tab.setVisible(true);
        drainEdt();

        size[0] = NARROW - 20;
        resizeTo(NARROW - 50);
        resizeTo(NARROW - 100);
        drainEdt();

        assertThat(widths).containsExactly(NARROW);
    }

    @Test
    void aVisibleIslandIsLeftToTheClient() throws Exception {
        // The client answers a drag one drawn size at a time, each behind SWT's own.
        drawn(1);

        for (int width = WIDE; width > NARROW; width -= 50) resizeTo(width);
        drainEdt();

        assertThat(widths).isEmpty();
    }

    @Test
    void aHiddenIslandWithoutAreaKeepsItsFrame() throws Exception {
        drawn(1);

        tab.setVisible(false);
        island.setBounds(0, 0, 0, 0);
        drainEdt();

        assertThat(widths).isEmpty();
    }

    @Test
    void hiddenBeforeItsFirstDrawItIsSizedInSwtUnitsUntilTheClientSizesIt() throws Exception {
        // A frame opens at the island's SWT size, whatever the client will draw it at.
        drawn(1);

        tab.setVisible(false);
        resizeTo(NARROW);
        tab.setVisible(true);
        drainEdt();
        size[0] = NARROW * 3 / 2;
        size[1] = HEIGHT * 3 / 2;
        resizeTo(NARROW);
        island.notifyListeners(SWT.Resize, null);
        drainEdt();
        tab.setVisible(false);
        resizeTo(WIDE);
        drainEdt();

        assertThat(widths).hasSize(2);
        assertThat(widths.get(0)).isEqualTo(NARROW);
        assertThat(widths.get(1)).isCloseTo(WIDE * 3 / 2, within(1));
    }

    @Test
    void aFrameOpenedWithoutAreaIsLeftToTheClient() throws Exception {
        drawn(0);

        tab.setVisible(false);
        resizeTo(NARROW);
        drainEdt();

        assertThat(widths).isEmpty();
    }
}
