package dev.equo.internal;

import dev.equo.swt.Config;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Color;
import org.eclipse.swt.graphics.Font;
import org.eclipse.swt.graphics.FontData;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.ImageData;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.graphics.RGB;
import org.eclipse.swt.graphics.Rectangle;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.layout.GridLayout;
import org.eclipse.swt.widgets.Button;
import org.eclipse.swt.widgets.Canvas;
import org.eclipse.swt.widgets.Combo;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Control;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Label;
import org.eclipse.swt.widgets.Shell;
import org.eclipse.swt.widgets.Text;

import java.awt.image.BufferedImage;
import java.io.File;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.Map;
import javax.imageio.ImageIO;

/**
 * An application that paints its own light palette: a Composite with an explicit light background
 * holding owner-drawn widgets (a header bar and a rounded button, filled through GC with dark text)
 * next to plain Label, Button, Text and Combo children that set no colour of their own.
 * <p>
 * Without {@code swt.use_swt_colors} the theme's grounds replace the backgrounds the application
 * set, while GC drawing keeps the application's colours: under a dark theme the owner-drawn widgets
 * stay light on dark grounds. With {@code -Dswt.use_swt_colors=true} the grounds are painted as set,
 * and the theme variant follows the application's ground: the uncoloured children take the light
 * variant's defaults and read on it, whatever theme the system or {@code force_theme} names.
 * <p>
 * Prints, per control: the RGB getBackground()/getForeground() report, and from a GC.copyArea of
 * the shell the dominant colour of its area (ground), the colour farthest from it (ink), their
 * luminance (0 = black, 1 = white) and WCAG contrast ratio, and the luminance gap between the
 * control's ground and the palette ground around it. A gap above 0.3 means a control is painted in
 * the other variant than its surroundings; a contrast under 4.5 means hard to read. The capture and
 * one crop per control are saved under java.io.tmpdir as
 * AppLightPalette-&lt;variant&gt;[-&lt;control&gt;].png.
 *
 * <pre>
 * ./gradlew :examples:runDeskExample -PmainClass=dev.equo.internal.AppLightPaletteSnippet \
 *   -Dswt.evolve.force_theme=dark -Dswt.use_swt_colors=true
 * </pre>
 */
public class AppLightPaletteSnippet {
    static final RGB PALETTE_GROUND = new RGB(0xF5, 0xF6, 0xF8);
    static final RGB HEADER_FILL = new RGB(0xDD, 0xE6, 0xF2);
    static final RGB BUTTON_FILL = new RGB(0xE8, 0xEC, 0xF0);
    static final RGB BUTTON_EDGE = new RGB(0x8A, 0x94, 0xA0);
    static final RGB INK = new RGB(0x1F, 0x2A, 0x3A);

    public static void main(String[] args) throws Exception {
        Config.defaultToEquo();

        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("AppLightPaletteSnippet");
        shell.setLayout(new GridLayout(1, false));

        Color ground = new Color(PALETTE_GROUND);
        Color headerFill = new Color(HEADER_FILL);
        Color buttonFill = new Color(BUTTON_FILL);
        Color buttonEdge = new Color(BUTTON_EDGE);
        Color ink = new Color(INK);
        FontData fd = display.getSystemFont().getFontData()[0];
        Font bold = new Font(display, fd.getName(), fd.getHeight(), SWT.BOLD);

        Composite palette = new Composite(shell, SWT.NONE);
        palette.setBackground(ground);
        GridLayout paletteLayout = new GridLayout(2, false);
        paletteLayout.marginWidth = 14;
        paletteLayout.marginHeight = 14;
        paletteLayout.horizontalSpacing = 14;
        paletteLayout.verticalSpacing = 12;
        palette.setLayout(paletteLayout);
        palette.setLayoutData(new GridData(SWT.FILL, SWT.FILL, true, true));

        Canvas header = new Canvas(palette, SWT.NONE);
        header.setBackground(ground);
        GridData headerData = new GridData(SWT.FILL, SWT.CENTER, true, false, 2, 1);
        headerData.heightHint = 36;
        header.setLayoutData(headerData);
        header.addPaintListener(e -> {
            Rectangle a = header.getClientArea();
            e.gc.setBackground(headerFill);
            e.gc.fillRectangle(a);
            e.gc.setForeground(ink);
            e.gc.setFont(bold);
            e.gc.drawText("Header bar", 10, (a.height - e.gc.getFontMetrics().getHeight()) / 2, true);
        });

        Canvas ownerButton = new Canvas(palette, SWT.NONE);
        ownerButton.setBackground(ground);
        GridData ownerData = new GridData(SWT.FILL, SWT.CENTER, false, false);
        ownerData.widthHint = 170;
        ownerData.heightHint = 30;
        ownerButton.setLayoutData(ownerData);
        ownerButton.addPaintListener(e -> {
            Rectangle a = ownerButton.getClientArea();
            e.gc.setBackground(buttonFill);
            e.gc.fillRoundRectangle(0, 0, a.width, a.height, 8, 8);
            e.gc.setForeground(buttonEdge);
            e.gc.drawRoundRectangle(0, 0, a.width - 1, a.height - 1, 8, 8);
            e.gc.setForeground(ink);
            Point extent = e.gc.textExtent("Owner-drawn button");
            e.gc.drawText("Owner-drawn button", (a.width - extent.x) / 2, (a.height - extent.y) / 2, true);
        });

        Label label = new Label(palette, SWT.NONE);
        label.setText("Plain label text");
        label.setLayoutData(new GridData(170, SWT.DEFAULT));

        Button button = new Button(palette, SWT.PUSH);
        button.setText("Push button");
        button.setLayoutData(new GridData(170, SWT.DEFAULT));

        Text text = new Text(palette, SWT.BORDER);
        text.setText("Text field");
        text.setLayoutData(new GridData(170, SWT.DEFAULT));

        Combo combo = new Combo(palette, SWT.DROP_DOWN | SWT.READ_ONLY);
        combo.setItems("Combo value", "Other value");
        combo.select(0);
        combo.setLayoutData(new GridData(170, SWT.DEFAULT));

        Map<String, Control> controls = new LinkedHashMap<>();
        controls.put("palette", palette);
        controls.put("header", header);
        controls.put("ownerButton", ownerButton);
        controls.put("Label", label);
        controls.put("Button", button);
        controls.put("Text", text);
        controls.put("Combo", combo);

        shell.setSize(460, 290);
        shell.open();
        shell.forceActive();

        String variant = System.getProperty("swt.evolve.force_theme", "default")
                + (Boolean.getBoolean("swt.use_swt_colors") ? "-appcolors" : "");
        display.timerExec(5000, () -> {
            try {
                measure(shell, palette, controls, variant);
            } catch (Exception e) {
                e.printStackTrace();
            }
            display.timerExec(500, shell::dispose);
        });

        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        bold.dispose();
        display.dispose();
    }

    static void measure(Shell shell, Composite palette, Map<String, Control> controls, String variant) throws Exception {
        // The shell's client area as the toolkit painted it (GC.copyArea), whatever window is on screen.
        Rectangle client = shell.getClientArea();
        Image shot = new Image(shell.getDisplay(), client.width, client.height);
        GC gc = new GC(shell);
        gc.copyArea(shot, 0, 0);
        gc.dispose();
        BufferedImage screen = toBuffered(shot.getImageData());
        shot.dispose();
        File dir = new File(System.getProperty("java.io.tmpdir"));
        File full = new File(dir, "AppLightPalette-" + variant + ".png");
        ImageIO.write(screen, "png", full);
        System.out.println("variant=" + variant + " capture=" + full);
        System.out.println("shell getBackground=" + rgb(shell.getBackground()) + " getForeground=" + rgb(shell.getForeground()));

        // The palette ground, read where no child sits: a patch in the lower-left margin.
        Rectangle p = onShell(shell, palette);
        int[] paletteGround = mode(screen, p.x + 2, p.y + p.height - 10, 8, 8);
        double paletteL = luminance(paletteGround);
        System.out.printf("palette ground on screen=%s L=%.2f (set %s)%n", hex(paletteGround), paletteL, hex(PALETTE_GROUND));

        for (Map.Entry<String, Control> e : controls.entrySet()) {
            Control c = e.getValue();
            Rectangle r = onShell(shell, c);
            BufferedImage crop = screen.getSubimage(r.x, r.y, r.width, r.height);
            ImageIO.write(crop, "png", new File(dir, "AppLightPalette-" + variant + "-" + e.getKey() + ".png"));
            int[] ground = mode(screen, r.x, r.y, r.width, r.height);
            int[] inkPixel = farthest(screen, r.x, r.y, r.width, r.height, ground);
            double gL = luminance(ground), iL = luminance(inkPixel);
            System.out.printf("%-12s bg=%s fg=%s | screen ground=%s L=%.2f ink=%s L=%.2f contrast=%.1f | gap to palette=%.2f%n",
                    e.getKey(), rgb(c.getBackground()), rgb(c.getForeground()),
                    hex(ground), gL, hex(inkPixel), iL, contrast(gL, iL), Math.abs(gL - paletteL));
        }
    }

    /** {@code c}'s bounds in the shell's client coordinates, the capture's pixels. */
    static Rectangle onShell(Shell shell, Control c) {
        return shell.getDisplay().map(c.getParent(), shell, c.getBounds());
    }

    static BufferedImage toBuffered(ImageData data) {
        BufferedImage img = new BufferedImage(data.width, data.height, BufferedImage.TYPE_INT_RGB);
        for (int y = 0; y < data.height; y++) {
            for (int x = 0; x < data.width; x++) {
                RGB c = data.palette.getRGB(data.getPixel(x, y));
                img.setRGB(x, y, (c.red << 16) | (c.green << 8) | c.blue);
            }
        }
        return img;
    }

    /** The most frequent colour in the area. */
    static int[] mode(BufferedImage img, int x, int y, int w, int h) {
        Map<Integer, Integer> counts = new HashMap<>();
        int best = 0, bestCount = -1;
        for (int j = y; j < y + h; j++) {
            for (int i = x; i < x + w; i++) {
                int argb = img.getRGB(i, j) & 0xFFFFFF;
                int n = counts.merge(argb, 1, Integer::sum);
                if (n > bestCount) { bestCount = n; best = argb; }
            }
        }
        return split(best);
    }

    /** The colour in the area whose luminance is farthest from {@code from}'s: the text, when there is any. */
    static int[] farthest(BufferedImage img, int x, int y, int w, int h, int[] from) {
        double fromL = luminance(from), bestGap = -1;
        int best = 0;
        for (int j = y; j < y + h; j++) {
            for (int i = x; i < x + w; i++) {
                int argb = img.getRGB(i, j) & 0xFFFFFF;
                double gap = Math.abs(luminance(split(argb)) - fromL);
                if (gap > bestGap) { bestGap = gap; best = argb; }
            }
        }
        return split(best);
    }

    static int[] split(int rgb) {
        return new int[] { (rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF };
    }

    /** Relative luminance (sRGB, WCAG): 0 for black, 1 for white. */
    static double luminance(int[] c) {
        double r = channel(c[0]), g = channel(c[1]), b = channel(c[2]);
        return 0.2126 * r + 0.7152 * g + 0.0722 * b;
    }

    static double channel(int v) {
        double s = v / 255.0;
        return s <= 0.03928 ? s / 12.92 : Math.pow((s + 0.055) / 1.055, 2.4);
    }

    static double contrast(double l1, double l2) {
        double hi = Math.max(l1, l2), lo = Math.min(l1, l2);
        return (hi + 0.05) / (lo + 0.05);
    }

    static String hex(int[] c) {
        return String.format("#%02X%02X%02X", c[0], c[1], c[2]);
    }

    static String hex(RGB c) {
        return String.format("#%02X%02X%02X", c.red, c.green, c.blue);
    }

    static String rgb(Color c) {
        return c == null ? "null" : hex(c.getRGB());
    }
}
