package dev.equo.swt;

import org.eclipse.e4.ui.workbench.renderers.swt.TrimmedPartLayout;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.widgets.Canvas;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.DartMocks;
import org.eclipse.swt.widgets.Shell;
import org.eclipse.swt.widgets.ToolBar;
import org.eclipse.swt.widgets.ToolItem;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.when;

/**
 * The main toolbar is one compact row laid out for the toolbar images an Eclipse application uses,
 * 16 px. An application whose own bar, contributed to the top trim, carries larger images is drawn
 * in that row too: its items are measured at the row's icon size, or the row clips them.
 */
@Tag("native-unit")
class MainToolbarIconSizeNativeTest {

    private static final int PAD_W = 7;
    private static final int PAD_H = 6;

    private Shell shell;
    private TrimmedPartLayout trim;
    private ConfigFlags savedFlags;

    @BeforeEach
    void setUp() {
        FlutterBridge.set(new dev.equo.swt.harness.RecordingBridge());
        savedFlags = Config.getConfigFlags();
        Config.setConfigFlags(new ConfigFlags());
        shell = DartMocks.dartShell();
        trim = new TrimmedPartLayout();
        when(shell.getLayout()).thenReturn(trim);
    }

    @AfterEach
    void tearDown() {
        Config.setConfigFlags(savedFlags);
        FlutterBridge.set(null);
    }

    private static Point barSize(Composite parent, int imageSize) {
        ToolBar bar = new ToolBar(new Canvas(parent, SWT.NONE), SWT.FLAT | SWT.HORIZONTAL);
        new ToolItem(bar, SWT.PUSH).setImage(new Image(DartMocks.dartDisplay(), imageSize, imageSize));
        return bar.computeSize(SWT.DEFAULT, SWT.DEFAULT);
    }

    @Test
    void a_larger_image_in_the_main_toolbar_is_measured_at_its_icon_size() {
        Composite top = trim.getTrimComposite(shell, SWT.TOP);

        assertThat(barSize(top, 32)).isEqualTo(new Point(16 + PAD_W, 16 + PAD_H));
    }

    @Test
    void a_smaller_image_in_the_main_toolbar_keeps_its_own_size() {
        Composite top = trim.getTrimComposite(shell, SWT.TOP);

        assertThat(barSize(top, 12)).isEqualTo(new Point(12 + PAD_W, 12 + PAD_H));
    }

    @Test
    void out_of_the_main_toolbar_an_item_is_measured_from_its_image() {
        trim.getTrimComposite(shell, SWT.TOP);

        assertThat(barSize(shell, 32)).isEqualTo(new Point(32 + PAD_W, 32 + PAD_H));
    }
}
