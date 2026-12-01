package org.eclipse.swt.custom;

import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Color;
import org.eclipse.swt.widgets.DartMocks;
import org.eclipse.swt.widgets.Display;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assumptions.assumeTrue;

/**
 * A resize names a StyledText's listener-provided styles again only when the lines they are asked
 * for may be other lines (a Console resized at every step of a sash drag otherwise ran its
 * LineStyleListener for every line it shows, to send nothing), and the colour it already has,
 * set again, names nothing.
 */
@Tag("native-unit")
public class StyledTextResizeStylesNativeTest {

    private Display display;
    private StyledText text;

    @BeforeEach
    void setUp() {
        FlutterBridge.set(new RecordingBridge());
        display = DartMocks.dartDisplay();
        text = new StyledText(DartMocks.dartShell(display), SWT.MULTI);
        text.setText("one\ntwo\nthree");
        text.addLineStyleListener(e -> e.styles = new StyleRange[] { new StyleRange(e.lineOffset, 1, null, null, SWT.BOLD) });
        text.setBounds(0, 0, 200, 100);
        value().clearDirty(); // as a send leaves it
    }

    @AfterEach
    void tearDown() {
        FlutterBridge.set(null);
    }

    private VStyledText value() {
        return ((DartStyledText) text.getImpl()).getValue();
    }

    private boolean stylesNamed() {
        return value().changedKeys().contains(VStyledText.STYLES);
    }

    @Test
    public void a_wider_text_that_shows_the_same_lines_names_no_styles() {
        text.setBounds(0, 0, 260, 100);

        assertThat(stylesNamed()).isFalse();
    }

    @Test
    public void a_taller_text_shows_other_lines_and_names_the_styles() {
        text.setBounds(0, 0, 200, 140);

        assertThat(stylesNamed()).isTrue();
    }

    @Test
    public void a_wrapping_text_breaks_its_lines_elsewhere_when_wider_and_names_the_styles() {
        text.setWordWrap(true);
        value().clearDirty();

        text.setBounds(0, 0, 260, 100);

        assertThat(stylesNamed()).isTrue();
    }

    @Test
    public void a_redraw_still_names_the_styles() {
        text.redraw();

        assertThat(stylesNamed()).isTrue();
    }

    @Test
    public void the_background_it_already_has_names_nothing() {
        assumeKeepsBackground();
        Color color = new Color(display, 10, 20, 30);
        text.setBackground(color);
        value().clearDirty();

        text.setBackground(new Color(display, 10, 20, 30));

        assertThat(value().changedKeys().size()).isZero();
    }

    // What a form heading does at every resize, as it draws its gradient behind its title.
    @Test
    public void no_background_on_a_text_that_has_none_names_nothing() {
        assumeKeepsBackground();

        text.setBackground(null);

        assertThat(value().changedKeys().size()).isZero();
    }

    /**
     * Setting the background a text already has returns early only from SWT 3.112 (4928), the first
     * StyledText that tells the application's background from the one setEnabled sets.
     */
    private static void assumeKeepsBackground() {
        assumeTrue(SWT.getVersion() >= 4928);
    }

    @Test
    public void no_background_on_a_text_with_its_own_is_sent() {
        text.setBackground(new Color(display, 10, 20, 30));
        value().clearDirty();

        text.setBackground(null);

        assertThat(value().changedKeys().contains(VStyledText.BACKGROUND)).isTrue();
    }

    @Test
    public void another_background_is_sent() {
        text.setBackground(new Color(display, 10, 20, 30));
        value().clearDirty();

        text.setBackground(new Color(display, 40, 50, 60));

        assertThat(value().changedKeys().contains(VStyledText.BACKGROUND)).isTrue();
    }
}
