package dev.equo;

import dev.equo.swt.Config;
import java.awt.image.BufferedImage;
import java.io.File;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.List;
import javax.imageio.ImageIO;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Color;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.ImageData;
import org.eclipse.swt.graphics.RGB;
import org.eclipse.swt.graphics.Rectangle;
import org.eclipse.swt.internal.DPIUtil;
import org.eclipse.swt.layout.FillLayout;
import org.eclipse.swt.widgets.Canvas;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;

/**
 * Measures how thin outlines land on device pixels: drawRectangle, drawLine and drawRoundRectangle
 * with line width 0 and 1, antialias left at SWT.DEFAULT, black on white.
 * A thin outline under the default antialiasing covers whole pixels, as a GDI pen does: a hairline
 * is one device row at any zoom, every ink pixel is full black, and a round rectangle's corner
 * pixels are as dark as its edges. An outline antialiased instead shows up as soft pixels (neither
 * white nor black), a two-row hairline at a fractional zoom, a corner whose darkest pixel is well
 * below 1.0, or an outline that falls apart into several pieces once only the strong pixels count.
 * The canvas is read back with GC.copyArea and the per-shape counts are printed; run at 100 % and
 * with -Dswt.autoScale=150. OUTLINE_OUT names a directory for the captured PNGs (optional).
 */
public class GCThinOutlineSnippet {
    static final int W = 190, H = 110;
    static final double ANY = 0.03, STRONG = 0.5, FULL = 0.97;

    record Shape(String name, int lineWidth, int x, int y, int w, int h, int arc) {}

    static List<Shape> shapes() {
        List<Shape> list = new ArrayList<>();
        for (int lw = 0; lw <= 1; lw++) {
            int y = 10 + lw * 50;
            list.add(new Shape("rect", lw, 10, y, 30, 20, 0));
            list.add(new Shape("hline", lw, 50, y + 10, 30, 0, 0));
            list.add(new Shape("vline", lw, 95, y, 0, 20, 0));
            list.add(new Shape("rrect6", lw, 105, y, 30, 20, 6));
            list.add(new Shape("rrect12", lw, 145, y, 30, 20, 12));
        }
        return list;
    }

    static void paint(GC gc, Color ink, Color bg) {
        gc.setBackground(bg);
        gc.fillRectangle(0, 0, W, H);
        gc.setForeground(ink);
        for (Shape s : shapes()) {
            gc.setLineWidth(s.lineWidth);
            switch (s.name) {
                case "rect" -> gc.drawRectangle(s.x, s.y, s.w, s.h);
                case "hline" -> gc.drawLine(s.x, s.y, s.x + s.w, s.y);
                case "vline" -> gc.drawLine(s.x, s.y, s.x, s.y + s.h);
                default -> gc.drawRoundRectangle(s.x, s.y, s.w, s.h, s.arc, s.arc);
            }
        }
    }

    static BufferedImage toBuffered(ImageData d) {
        BufferedImage img = new BufferedImage(d.width, d.height, BufferedImage.TYPE_INT_RGB);
        for (int y = 0; y < d.height; y++)
            for (int x = 0; x < d.width; x++) {
                RGB rgb = d.palette.getRGB(d.getPixel(x, y));
                img.setRGB(x, y, rgb.red << 16 | rgb.green << 8 | rgb.blue);
            }
        return img;
    }

    /** 0 = white, 1 = full black; outside the image counts as white. */
    static double darkness(BufferedImage img, int x, int y) {
        if (x < 0 || y < 0 || x >= img.getWidth() || y >= img.getHeight()) return 0;
        int p = img.getRGB(x, y);
        int avg = (((p >> 16) & 255) + ((p >> 8) & 255) + (p & 255)) / 3;
        return (255 - avg) / 255.0;
    }

    static double maxDark(BufferedImage img, int x0, int y0, int x1, int y1) {
        double max = 0;
        for (int y = y0; y < y1; y++) for (int x = x0; x < x1; x++) max = Math.max(max, darkness(img, x, y));
        return max;
    }

    /** 8-connected pieces of pixels darker than thr inside the box. */
    static int pieces(BufferedImage img, int x0, int y0, int x1, int y1, double thr) {
        boolean[][] seen = new boolean[x1 - x0][y1 - y0];
        int count = 0;
        for (int sy = y0; sy < y1; sy++) for (int sx = x0; sx < x1; sx++) {
            if (seen[sx - x0][sy - y0] || darkness(img, sx, sy) <= thr) continue;
            count++;
            ArrayDeque<int[]> queue = new ArrayDeque<>();
            queue.add(new int[] {sx, sy});
            seen[sx - x0][sy - y0] = true;
            while (!queue.isEmpty()) {
                int[] p = queue.poll();
                for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
                    int nx = p[0] + dx, ny = p[1] + dy;
                    if (nx < x0 || ny < y0 || nx >= x1 || ny >= y1 || seen[nx - x0][ny - y0]) continue;
                    if (darkness(img, nx, ny) <= thr) continue;
                    seen[nx - x0][ny - y0] = true;
                    queue.add(new int[] {nx, ny});
                }
            }
        }
        return count;
    }

    static void measure(BufferedImage img) {
        double scale = img.getWidth() / (double) W;
        System.out.printf("%n%dx%d device px for %dx%d logical (scale %.2f)%n", img.getWidth(), img.getHeight(), W, H, scale);
        System.out.println("  shape    lw   ink  full  soft  edgeRows edgeCols cornerMin pieces>0.5 pieces>0");
        for (Shape s : shapes()) {
            int bx0 = (int) Math.floor((s.x - 3) * scale), by0 = (int) Math.floor((s.y - 3) * scale);
            int bx1 = (int) Math.ceil((s.x + s.w + 3) * scale), by1 = (int) Math.ceil((s.y + s.h + 3) * scale);
            int ink = 0, full = 0;
            for (int y = by0; y < by1; y++) for (int x = bx0; x < bx1; x++) {
                double d = darkness(img, x, y);
                if (d > ANY) ink++;
                if (d > FULL) full++;
            }
            int midX = (int) Math.round((s.x + s.w / 2.0) * scale);
            int midY = (int) Math.round((s.y + s.h / 2.0) * scale);
            // Top edge (or the horizontal line): rows carrying ink in the shape's middle column.
            String rows = "-";
            if (s.w > 0) {
                int n = 0;
                for (int y = by0; y < (s.h == 0 ? by1 : midY); y++) if (darkness(img, midX, y) > ANY) n++;
                rows = Integer.toString(n);
            }
            // Left edge (or the vertical line): columns carrying ink in the shape's middle row.
            String cols = "-";
            if (s.h > 0) {
                int n = 0;
                for (int x = bx0; x < (s.w == 0 ? bx1 : midX); x++) if (darkness(img, x, midY) > ANY) n++;
                cols = Integer.toString(n);
            }
            String corner = "-", strong = "-", any = "-";
            if (s.arc > 0) {
                int r = (int) Math.ceil(s.arc / 2.0 * scale) + 1;
                int l = (int) Math.floor((s.x - 1) * scale), t = (int) Math.floor((s.y - 1) * scale);
                int rt = (int) Math.ceil((s.x + s.w + 1) * scale), bt = (int) Math.ceil((s.y + s.h + 1) * scale);
                double min = Math.min(Math.min(maxDark(img, l, t, l + r, t + r), maxDark(img, rt - r, t, rt, t + r)),
                        Math.min(maxDark(img, l, bt - r, l + r, bt), maxDark(img, rt - r, bt - r, rt, bt)));
                corner = String.format("%.2f", min);
                strong = Integer.toString(pieces(img, bx0, by0, bx1, by1, STRONG));
                any = Integer.toString(pieces(img, bx0, by0, bx1, by1, ANY));
            }
            System.out.printf("  %-8s %2d  %4d  %4d  %4d  %8s %8s %9s %10s %8s%n",
                    s.name, s.lineWidth, ink, full, ink - full, rows, cols, corner, strong, any);
        }
    }

    static void save(BufferedImage img, String name) throws Exception {
        String dir = System.getenv("OUTLINE_OUT");
        if (dir == null) return;
        new File(dir).mkdirs();
        ImageIO.write(img, "png", new File(dir, name + ".png"));
        int z = 6;
        BufferedImage big = new BufferedImage(img.getWidth() * z, img.getHeight() * z, BufferedImage.TYPE_INT_RGB);
        for (int y = 0; y < big.getHeight(); y++) for (int x = 0; x < big.getWidth(); x++) big.setRGB(x, y, img.getRGB(x / z, y / z));
        ImageIO.write(big, "png", new File(dir, name + "-zoom6.png"));
    }

    static void measureCanvas(Display display, Canvas canvas, int zoom) throws Exception {
        Image copy = new Image(display, W, H);
        GC gc = new GC(canvas);
        gc.copyArea(copy, 0, 0);
        gc.dispose();
        BufferedImage img = toBuffered(copy.getImageData(zoom));
        copy.dispose();
        measure(img);
        save(img, "outlines-zoom" + zoom);
    }

    public static void main(String[] args) {
        Config.useEquo(Canvas.class);
        Display display = new Display();
        int zoom = DPIUtil.getDeviceZoom();
        System.out.printf("SWT %d, device zoom %d%%%n", SWT.getVersion(), zoom);
        Shell shell = new Shell(display, SWT.SHELL_TRIM);
        shell.setText("GCThinOutlineSnippet");
        shell.setLayout(new FillLayout());
        Color ink = new Color(display, 0, 0, 0), bg = new Color(display, 255, 255, 255);
        Canvas canvas = new Canvas(shell, SWT.NONE);
        canvas.setBackground(bg);
        canvas.addPaintListener(e -> paint(e.gc, ink, bg));
        Rectangle trim = shell.computeTrim(0, 0, W, H);
        shell.setSize(trim.width, trim.height);
        shell.setLocation(120, 120);
        shell.open();
        display.timerExec(2500, () -> {
            try {
                shell.forceActive();
                measureCanvas(display, canvas, zoom);
            } catch (Exception e) {
                e.printStackTrace();
            } finally {
                shell.dispose();
            }
        });
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        display.dispose();
        System.exit(0);
    }
}
