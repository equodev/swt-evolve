package dev.equo.swt;

import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.e4.ui.workbench.renderers.swt.TrimmedPartLayout;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Control;
import org.eclipse.swt.widgets.DartMocks;
import org.eclipse.swt.widgets.DartSideBar;
import org.eclipse.swt.widgets.Layout;
import org.eclipse.swt.widgets.Shell;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.when;

/**
 * A side trim bar without view rails is as wide as its widest minimized stack, as natively, and
 * centers a narrower one, which e4's trim layout places at the bar's leading edge.
 */
@Tag("native-unit")
class SideBarContentCentredNativeTest {

    private Shell shell;
    private TrimmedPartLayout trim;

    @BeforeEach
    void setUp() {
        FlutterBridge.set(new RecordingBridge());
        shell = DartMocks.dartShell();
        trim = new TrimmedPartLayout();
        when(shell.getLayout()).thenReturn(trim);
        for (int side : new int[] {SWT.TOP, SWT.BOTTOM, SWT.LEFT, SWT.RIGHT}) {
            trim.getTrimComposite(shell, side);
        }
    }

    @AfterEach
    void tearDown() {
        FlutterBridge.set(null);
    }

    @Test
    void a_side_bar_fits_its_widest_stack_and_centers_a_narrower_one() {
        Composite bar = trim.left;
        assertThat(bar.getImpl()).isInstanceOf(DartSideBar.class);
        bar.setLayout(new LeadingEdge());
        Composite wide = new Composite(bar, SWT.NONE);
        wide.setLayout(new Fixed(23, 44));
        Composite stack = new Composite(bar, SWT.NONE);
        stack.setLayout(new Fixed(17, 44));
        Point size = bar.computeSize(SWT.DEFAULT, SWT.DEFAULT);
        bar.setBounds(0, 0, size.x, 400);

        bar.layout(true, true);

        assertThat(size.x).as("as wide as its widest stack").isEqualTo(23);
        assertThat(wide.getBounds().x).isZero();
        assertThat(stack.getBounds().width).isEqualTo(17);
        assertThat(stack.getBounds().x).isEqualTo(3);
    }

    /** How e4's trim layout places a vertical bar's single line: each control at its own width. */
    private static class LeadingEdge extends Layout {
        @Override
        protected Point computeSize(Composite composite, int wHint, int hHint, boolean flushCache) {
            return new Point(0, 0);
        }

        @Override
        protected void layout(Composite composite, boolean flushCache) {
            int y = 0;
            for (Control child : composite.getChildren()) {
                Point size = child.computeSize(SWT.DEFAULT, SWT.DEFAULT);
                child.setBounds(0, y, size.x, size.y);
                y += size.y;
            }
        }
    }

    private static class Fixed extends Layout {
        private final Point size;

        Fixed(int width, int height) {
            size = new Point(width, height);
        }

        @Override
        protected Point computeSize(Composite composite, int wHint, int hHint, boolean flushCache) {
            return size;
        }

        @Override
        protected void layout(Composite composite, boolean flushCache) {
        }
    }
}
