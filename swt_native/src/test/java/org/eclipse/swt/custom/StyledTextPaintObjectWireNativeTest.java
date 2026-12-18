package org.eclipse.swt.custom;

import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.GlyphMetrics;
import org.eclipse.swt.widgets.DartMocks;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Event;
import org.eclipse.swt.widgets.Mocks;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * An application paints its own objects in PaintObject: a StyleRange whose GlyphMetrics reserve a
 * placeholder, and a ST.BULLET_CUSTOM bullet. When the editor's lines go to the render side, the
 * listener is asked to paint each of them with a GC, the placeholder's position and the line's
 * ascent and descent; a bullet also carries the bullet and its index.
 */
@Tag("native-unit")
public class StyledTextPaintObjectWireNativeTest {

    private static final int WIDTH = 24;

    private Display display;

    @BeforeEach
    void setUp() {
        FlutterBridge.set(new RecordingBridge());
        display = DartMocks.dartDisplay();
    }

    @AfterEach
    void tearDown() {
        FlutterBridge.set(null);
    }

    private static StyleRange placeholder() {
        StyleRange style = new StyleRange();
        style.metrics = new GlyphMetrics(0, 0, WIDTH);
        return style;
    }

    @Test
    void aPlaceholderAndACustomBulletAreEachPaintedByTheListener() {
        StyledText text = new StyledText(DartMocks.dartShell(display), SWT.MULTI);
        text.setText("*quoted line\ncustom bullet line");
        StyleRange glyph = placeholder();
        glyph.start = 0;
        glyph.length = 1;
        text.setStyleRange(glyph);
        Bullet bullet = new Bullet(ST.BULLET_CUSTOM, placeholder());
        text.setLineBullet(1, 1, bullet);
        List<PaintObjectEvent> painted = new ArrayList<>();
        text.addPaintObjectListener(painted::add);

        try (Mocks.Delivery delivery = Mocks.deliverEvents(display)) {
            text.setSize(200, 100);
            Event paint = new Event();
            paint.gc = new GC(text);
            paint.width = 200;
            paint.height = 100;
            text.notifyListeners(SWT.Paint, paint);
            paint.gc.dispose();
        }

        assertThat(painted).as("one paint per placeholder and per custom bullet").hasSize(2);
        PaintObjectEvent forGlyph = painted.stream().filter(e -> e.bullet == null).findFirst().orElseThrow();
        PaintObjectEvent forBullet = painted.stream().filter(e -> e.bullet != null).findFirst().orElseThrow();
        assertThat(forGlyph.gc).isNotNull();
        assertThat(forGlyph.style.metrics.width).isEqualTo(WIDTH);
        assertThat(forGlyph.ascent + forGlyph.descent).isGreaterThan(0);
        assertThat(forBullet.bullet).isEqualTo(bullet);
        assertThat(forBullet.bulletIndex).isEqualTo(0);
        assertThat(forBullet.y).isGreaterThan(forGlyph.y);
    }
}
