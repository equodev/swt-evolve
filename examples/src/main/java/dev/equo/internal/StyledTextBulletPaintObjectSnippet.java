package dev.equo.internal;

import dev.equo.swt.Config;
import org.eclipse.swt.SWT;
import org.eclipse.swt.custom.Bullet;
import org.eclipse.swt.custom.ST;
import org.eclipse.swt.custom.StyleRange;
import org.eclipse.swt.custom.StyledText;
import org.eclipse.swt.graphics.Color;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.GlyphMetrics;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.ImageData;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.graphics.RGB;
import org.eclipse.swt.layout.FillLayout;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;

import java.util.ArrayList;
import java.util.List;
import java.util.function.BiFunction;

/**
 * Demonstrates the line-level paint callbacks of StyledText: built-in bullets set with
 * setLineBullet (ST.BULLET_DOT, ST.BULLET_NUMBER), PaintObject for a StyleRange whose
 * GlyphMetrics reserve a placeholder and for a ST.BULLET_CUSTOM line, and LineBackground
 * resolving a line's background colour.
 *
 * Native SWT draws the dot and the number in the line indent, calls paintObject for every
 * placeholder and custom bullet on each paint, and fills the quoted line with the listener's
 * colour. Once the shell has been up for a few seconds the snippet prints the paintObject
 * calls (x, y, bullet type, bulletIndex), the lineGetBackground call count and, per line, how
 * many pixels of the indent column differ from the control's background, read back through
 * GC.copyArea. Zero paintObject calls, or an empty indent column on a bulleted line, is the
 * divergence.
 */
public class StyledTextBulletPaintObjectSnippet {
    static final int INDENT = 24;
    static final int SETTLE_MS = 8000;

    public static void main(String[] args) throws Exception {
        Config.forceEquo();

        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("StyledTextBulletPaintObjectSnippet");
        shell.setLayout(new FillLayout());

        StyledText text = new StyledText(shell, SWT.MULTI);
        text.setText("Item one\nItem two\nThird item\n*Quoted line\nCustom bullet line\nPlain line");
        text.setLineBullet(0, 2, new Bullet(ST.BULLET_DOT, placeholder()));
        text.setLineBullet(2, 1, new Bullet(ST.BULLET_NUMBER, placeholder()));
        text.setLineBullet(4, 1, new Bullet(ST.BULLET_CUSTOM, placeholder()));

        // The '*' that opens line 3 is replaced by a placeholder the PaintObject listener fills.
        StyleRange glyph = placeholder();
        glyph.start = text.getOffsetAtLine(3);
        glyph.length = 1;
        text.setStyleRange(glyph);

        List<String> paints = new ArrayList<>();
        Color red = display.getSystemColor(SWT.COLOR_RED);
        text.addPaintObjectListener(e -> {
            paints.add("x=" + e.x + " y=" + e.y + " ascent=" + e.ascent + " descent=" + e.descent
                    + " bullet=" + (e.bullet == null ? "none" : bulletName(e.bullet.type))
                    + " bulletIndex=" + e.bulletIndex);
            e.gc.setBackground(red);
            e.gc.fillRectangle(e.x + 4, e.y, 6, e.ascent + e.descent);
        });

        int[] backgrounds = {0};
        Color yellow = display.getSystemColor(SWT.COLOR_YELLOW);
        text.addLineBackgroundListener(e -> {
            backgrounds[0]++;
            if (text.getLineAtOffset(e.lineOffset) == 3) e.lineBackground = yellow;
        });

        shell.setSize(360, 220);
        shell.open();
        display.timerExec(SETTLE_MS, () -> {
            report(display, text, paints, backgrounds[0]);
            shell.close();
        });
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        display.dispose();
    }

    static StyleRange placeholder() {
        StyleRange style = new StyleRange();
        style.metrics = new GlyphMetrics(0, 0, INDENT);
        return style;
    }

    static String bulletName(int type) {
        StringBuilder name = new StringBuilder();
        if ((type & ST.BULLET_DOT) != 0) name.append("DOT|");
        if ((type & ST.BULLET_NUMBER) != 0) name.append("NUMBER|");
        if ((type & ST.BULLET_LETTER_LOWER) != 0) name.append("LETTER_LOWER|");
        if ((type & ST.BULLET_LETTER_UPPER) != 0) name.append("LETTER_UPPER|");
        if ((type & ST.BULLET_TEXT) != 0) name.append("TEXT|");
        if ((type & ST.BULLET_CUSTOM) != 0) name.append("CUSTOM|");
        return name.length() == 0 ? String.valueOf(type) : name.substring(0, name.length() - 1);
    }

    static void report(Display display, StyledText text, List<String> paints, int backgrounds) {
        System.out.println("paintObject calls: " + paints.size());
        for (String p : paints) System.out.println("  paintObject " + p);
        System.out.println("lineGetBackground calls: " + backgrounds);
        for (int i = 0; i < text.getLineCount(); i++) {
            Bullet bullet = text.getLineBullet(i);
            System.out.println("line " + i + " y=" + text.getLinePixel(i) + " indent=" + text.getLineIndent(i)
                    + " bullet=" + (bullet == null ? "none" : bulletName(bullet.type))
                    + " background=" + text.getLineBackground(i));
        }

        Point size = text.getSize();
        Image image = new Image(display, size.x, size.y);
        GC gc = new GC(text);
        gc.copyArea(image, 0, 0);
        gc.dispose();
        ImageData data = image.getImageData();
        image.dispose();
        pixels("copyArea", text, (x, y) -> data.palette.getRGB(data.getPixel(x, y)));
    }

    /** Counts, per line, the indent-column pixels that differ from the control's background. */
    static void pixels(String source, StyledText text, BiFunction<Integer, Integer, RGB> rgbAt) {
        Point size = text.getSize();
        int lineHeight = text.getLineHeight();
        int last = text.getLineCount() - 1;
        RGB background = rgbAt.apply(size.x - 4, text.getLinePixel(last) + lineHeight / 2);
        System.out.println(source + " background=" + background);
        for (int i = 0; i <= last; i++) {
            int top = text.getLinePixel(i);
            int marked = 0, reddish = 0;
            for (int y = top; y < top + lineHeight && y < size.y; y++) {
                for (int x = 0; x < INDENT && x < size.x; x++) {
                    RGB rgb = rgbAt.apply(x, y);
                    if (differs(rgb, background)) marked++;
                    if (rgb.red > 200 && rgb.green < 80 && rgb.blue < 80) reddish++;
                }
            }
            RGB rowEnd = rgbAt.apply(size.x - 4, top + lineHeight / 2);
            System.out.println(source + " line " + i + " indentPixelsMarked=" + marked + " indentPixelsRed=" + reddish
                    + " rowEnd=" + rowEnd);
        }
    }

    static boolean differs(RGB a, RGB b) {
        return Math.abs(a.red - b.red) > 40 || Math.abs(a.green - b.green) > 40 || Math.abs(a.blue - b.blue) > 40;
    }
}
