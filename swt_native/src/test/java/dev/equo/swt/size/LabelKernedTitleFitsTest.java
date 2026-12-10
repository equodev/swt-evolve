package dev.equo.swt.size;

import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Font;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.widgets.DartMocks;
import org.eclipse.swt.widgets.Label;
import org.eclipse.swt.widgets.Shell;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * A wrapping Label sized to its text has to hold the line the client paints, kerning included:
 * one a fraction of a pixel narrower breaks its last glyph onto a second line the bounds cut off.
 */
@Tag("native-unit")
class LabelKernedTitleFitsTest {

    /**
     * "Priority" in Inter Bold 14, the label theme's face, as CanvasKit lays it out (TextPainter.width):
     * wider than the sum of its glyphs' advances, because its pairs are kerned. The desktop client
     * draws the same face.
     */
    private static final double PRIORITY_BOLD_PAINTED_WIDTH = 50.0117;

    private Shell shell;
    private Font bold;

    @BeforeEach
    void setUp() {
        FlutterBridge.set(new RecordingBridge());
        shell = DartMocks.dartShell();
        bold = new Font(shell.getDisplay(), "Segoe UI", 9, SWT.BOLD);
    }

    @AfterEach
    void tearDown() {
        bold.dispose();
        FlutterBridge.set(null);
        System.clearProperty(ConfigFlags.MODE_PROPERTY);
    }

    @Test
    @DisplayName("a bold wrapping title is laid out as wide as its kerned line")
    void boldWrappingTitleHoldsItsKernedLine() {
        Label title = new Label(shell, SWT.WRAP);
        title.setFont(bold);
        title.setText("Priority");

        Point size = title.computeSize(SWT.DEFAULT, SWT.DEFAULT);

        assertThat(size.x - LabelSizes.NONE.HORIZONTAL_PADDING).isGreaterThanOrEqualTo(PRIORITY_BOLD_PAINTED_WIDTH);
    }

    @Test
    @DisplayName("on the desktop a bold wrapping title is laid out as wide as its kerned line")
    void boldWrappingTitleHoldsItsKernedLineOnDesktop() {
        ConfigFlags.setMode(ConfigFlags.MODE_DESKTOP);
        Label title = new Label(shell, SWT.WRAP);
        title.setFont(bold);
        title.setText("Priority");

        Point size = title.computeSize(SWT.DEFAULT, SWT.DEFAULT);

        assertThat(size.x - LabelSizes.NONE.HORIZONTAL_PADDING).isGreaterThanOrEqualTo(PRIORITY_BOLD_PAINTED_WIDTH);
    }
}
