package org.eclipse.swt.widgets;

import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.custom.ScrolledComposite;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.graphics.Rectangle;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.when;

/**
 * {@code ScrolledComposite.setAlwaysShowScrollBars(true)} shows a bar with nothing to scroll, and the
 * content is laid out beside it, as beside one that scrolls.
 */
@Tag("native-unit")
class AlwaysShownBarRoomTest {

    private static final int BAR = Sizes.SCROLL_BAR_SIZE;

    private Shell shell;
    private ScrolledComposite scrolled;

    @BeforeEach
    void setUp() {
        FlutterBridge.set(new RecordingBridge());
        when(DartMocks.dartDisplay().getShells()).thenReturn(new Shell[0]);
        shell = DartMocks.dartShell();
        // A bar counts only when it is showing, which needs a shell that is.
        when(shell.isVisible()).thenReturn(true);
    }

    @AfterEach
    void tearDown() {
        scrolled.dispose();
        when(DartMocks.dartDisplay().getShells()).thenReturn(null);
        FlutterBridge.set(null);
    }

    private Composite content(int bars, int minimum) {
        scrolled = new ScrolledComposite(shell, bars);
        scrolled.setBounds(0, 0, 200, 150);
        Composite content = new Composite(scrolled, SWT.NONE);
        scrolled.setExpandHorizontal(true);
        scrolled.setExpandVertical(true);
        scrolled.setMinSize(minimum, minimum);
        scrolled.setContent(content);
        scrolled.layout(true);
        return content;
    }

    @Test
    void a_content_that_fits_leaves_room_for_the_bars_asked_for() {
        Composite content = content(SWT.H_SCROLL | SWT.V_SCROLL, 100);
        assertThat(content.getSize()).isEqualTo(new Point(200, 150));

        scrolled.setAlwaysShowScrollBars(true);
        assertThat(scrolled.getClientArea()).isEqualTo(new Rectangle(0, 0, 200 - BAR, 150 - BAR));
        assertThat(content.getSize()).isEqualTo(new Point(200 - BAR, 150 - BAR));

        scrolled.setAlwaysShowScrollBars(false);
        assertThat(content.getSize()).isEqualTo(new Point(200, 150));
    }

    @Test
    void only_a_bar_the_style_has_takes_room() {
        Composite content = content(SWT.V_SCROLL, 100);
        scrolled.setAlwaysShowScrollBars(true);
        assertThat(content.getSize()).isEqualTo(new Point(200 - BAR, 150));
    }

    @Test
    void a_bar_keeps_its_room_when_its_content_starts_and_stops_scrolling() {
        content(SWT.H_SCROLL | SWT.V_SCROLL, 100);
        scrolled.setAlwaysShowScrollBars(true);
        Rectangle area = scrolled.getClientArea();

        scrolled.setMinSize(500, 500);
        assertThat(scrolled.getClientArea()).isEqualTo(area);
        scrolled.setMinSize(100, 100);
        assertThat(scrolled.getClientArea()).isEqualTo(area);
    }
}
