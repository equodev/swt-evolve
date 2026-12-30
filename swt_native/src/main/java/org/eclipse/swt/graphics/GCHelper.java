package org.eclipse.swt.graphics;

import dev.equo.swt.FontMetricsUtil;
import dev.equo.swt.size.Mnemonics;
import dev.equo.swt.size.PointD;
import org.eclipse.swt.SWT;
import org.eclipse.swt.widgets.Display;

public class GCHelper {

    private GCHelper() {
    }

    /** Sends a draw of [image] at its natural size on the thread's reused op, which keeps no image after. */
    public static void sendDrawImage(DartGC gc, int channel, Image image, int x, int y) {
        Image drawn = GraphicsUtils.copyImageForDraw(gc.getDisplay(), image);
        VGC.VGCDrawImageImageintint drawOp = VGC.VGCDrawImageImageintint.reused();
        drawOp.image = drawn;
        drawOp.x = x;
        drawOp.y = y;
        dev.equo.swt.FlutterBridge.send(gc, channel, drawOp);
        drawOp.image = null;
    }

    /** Sends a draw of part of [image] into a destination rectangle on the thread's reused op, which keeps no image after. */
    public static void sendDrawImage(DartGC gc, int channel, Image image, int srcX, int srcY, int srcWidth, int srcHeight,
            int destX, int destY, int destWidth, int destHeight) {
        Image drawn = GraphicsUtils.copyImageForDraw(gc.getDisplay(), image);
        VGC.VGCDrawImageImageintintintintintintintint drawOp = VGC.VGCDrawImageImageintintintintintintintint.reused();
        drawOp.image = drawn;
        drawOp.srcX = srcX;
        drawOp.srcY = srcY;
        drawOp.srcWidth = srcWidth;
        drawOp.srcHeight = srcHeight;
        drawOp.destX = destX;
        drawOp.destY = destY;
        drawOp.destWidth = destWidth;
        drawOp.destHeight = destHeight;
        dev.equo.swt.FlutterBridge.send(gc, channel, drawOp);
        drawOp.image = null;
    }

    public static Drawable drawableOf(DartGC gc) {
        return gc == null ? null : gc.drawable;
    }

    /** Records on a new GC the Paint it is opened in, if any. */
    public static void initPaintContext(DartGC gc, Drawable drawable) {
        gc.fullRepaint = org.eclipse.swt.widgets.ControlHelper.inPaintDepth > 0;
        gc.paintDamage = org.eclipse.swt.widgets.ControlHelper.currentPaintDamage();
        gc.themeSource = themeSource(drawable);
    }

    /**
     * What a GC on {@code drawable} reads the per-class canvas colour settings from: the drawable,
     * or for an Image the control whose Paint the GC is opened in. A control that paints through an
     * off-screen Image (FormText, double-buffered canvases) draws its own content on it.
     */
    private static Drawable themeSource(Drawable drawable) {
        // A disposed Image is left to the GC's own check, which reports it.
        if (!(drawable instanceof Image) || ((Image) drawable).isDisposed()) return drawable;
        org.eclipse.swt.widgets.Control painting =
                org.eclipse.swt.widgets.ControlHelper.paintingControl(((Image) drawable).getDevice());
        return painting != null ? painting : drawable;
    }

    /**
     * What a GC's channel belongs to, and so what its described state is recorded against: the
     * owner-drawn item it paints when it has one, else its drawable.
     */
    /**
     * The foreground a GC on {@code drawable} starts from: the one the application set on the
     * control, as native SWT's does. Null when it set none -- the control's own default follows
     * the colour scheme, which may not suit a background the application painted itself.
     */
    public static Color ownForeground(Drawable drawable) {
        if (!(drawable instanceof org.eclipse.swt.widgets.Control)) return null;
        org.eclipse.swt.widgets.Control control = (org.eclipse.swt.widgets.Control) drawable;
        if (control.getImpl() instanceof org.eclipse.swt.widgets.DartControl)
            return ((org.eclipse.swt.widgets.DartControl) control.getImpl()).getOwnForeground();
        return control.getForeground();
    }

    /**
     * The height of native SWT's {@code Display.getSystemFont()} (macOS's system font size). A
     * compact Table/Tree row ({@code useNativeItemHeight=false}) is laid out for it: the system font
     * takes this height in that row's owner-draw events and in the row's height.
     */
    public static final int NATIVE_SYSTEM_FONT_HEIGHT = 13;

    /**
     * Native SWT's {@code getFontMetrics()} ascent and descent for that font (leading 0). Text a
     * compact row draws in it lies in this line box: its baseline {@code NATIVE_SYSTEM_FONT_ASCENT}
     * below the y it is drawn at.
     */
    public static final int NATIVE_SYSTEM_FONT_ASCENT = 13;
    public static final int NATIVE_SYSTEM_FONT_DESCENT = 3;

    /** Display data key of its {@link #NATIVE_SYSTEM_FONT_HEIGHT} system fonts, by style (NORMAL, BOLD, ITALIC, both). */
    private static final String COMPACT_ROW_FONTS = "dev.equo.swt.compactRowFonts";

    /**
     * Makes {@code gc} the GC of a compact row's owner-draw events: from now on it draws and measures
     * the system font at {@link #NATIVE_SYSTEM_FONT_HEIGHT}, starting with the font it has.
     */
    public static void drawCompactRow(GC gc) {
        DartGC impl = (DartGC) gc.getImpl();
        impl.compactRow = true;
        gc.setFont(impl.data.font);
    }

    /**
     * Tells {@code gc} that its drawable shows nothing right of {@code right}, in user space: its
     * {@link GC#getClipping()} stops there, as a native control's GC does at the control's edge, while
     * the clip it sends may run past it.
     */
    public static void showsUpTo(GC gc, int right) {
        ((DartGC) gc.getImpl()).shownRight = right;
    }

    /**
     * The font {@code gc} takes when set to {@code font}, which setFont has already refused when
     * disposed. A compact row's GC belongs to a Table or Tree, so its device is their Display.
     */
    public static Font fontOf(DartGC gc, Font font) {
        return gc.compactRow ? compactRowFont((Display) gc.data.device, font) : font;
    }

    /**
     * {@code font} in a compact row: the system font, or none, at {@link #NATIVE_SYSTEM_FONT_HEIGHT}
     * in its style; any other family or height as it is.
     */
    private static Font compactRowFont(Display display, Font font) {
        Font system = display.getSystemFont();
        if (font != null && !sameFace(font, system)) return font;
        FontData face = system.getFontData()[0];
        int style = (font != null ? font.getFontData()[0].getStyle() : face.getStyle()) & (SWT.BOLD | SWT.ITALIC);
        Font[] fonts = compactRowFonts(display);
        Font cached = fonts[style];
        if (cached == null || cached.isDisposed()) {
            cached = fonts[style] = new Font(display, face.getName(), NATIVE_SYSTEM_FONT_HEIGHT, style);
        }
        return cached;
    }

    /** {@code display}'s compact row fonts, disposed with it. */
    private static Font[] compactRowFonts(Display display) {
        Object fonts = display.getData(COMPACT_ROW_FONTS);
        if (!(fonts instanceof Font[])) {
            Font[] created = new Font[4];
            display.setData(COMPACT_ROW_FONTS, created);
            display.disposeExec(() -> {
                for (Font f : created) if (f != null) f.dispose();
            });
            fonts = created;
        }
        return (Font[]) fonts;
    }

    /** Display data key of the fonts {@link #themeFont} has built, by face and height. */
    private static final String THEME_FONTS = "dev.equo.swt.themeFonts";

    /**
     * The SWT font that draws as {@code style} does on the client: its face and size, in points at
     * the host's point scale. Weight and slant are left to the font an application sets on top.
     */
    public static Font themeFont(Display display, dev.equo.swt.size.TextStyle style) {
        return themeFont(display, style, SWT.NORMAL);
    }

    /** {@link #themeFont(Display, dev.equo.swt.size.TextStyle)} in {@code swtStyle} (SWT.BOLD, SWT.ITALIC). */
    public static Font themeFont(Display display, dev.equo.swt.size.TextStyle style, int swtStyle) {
        float height = (float) (style.size() / FontMetricsUtil.rawDpiScale());
        String key = style.name() + "/" + height + "/" + swtStyle;
        @SuppressWarnings("unchecked")
        java.util.Map<String, Font> fonts = (java.util.Map<String, Font>) display.getData(THEME_FONTS);
        if (fonts == null) {
            java.util.Map<String, Font> created = new java.util.HashMap<>();
            display.setData(THEME_FONTS, created);
            display.disposeExec(() -> created.values().forEach(Font::dispose));
            fonts = created;
        }
        Font font = fonts.get(key);
        if (font == null || font.isDisposed()) {
            font = new Font(display, new FontData(style.name(), height, swtStyle));
            fonts.put(key, font);
        }
        return font;
    }

    /** Whether {@code gc} draws in native's system font line box: a compact row's system font. */
    public static boolean drawsNativeLineBox(DartGC gc) {
        if (!gc.compactRow) return false;
        for (Font f : compactRowFonts((Display) gc.data.device)) if (f == gc.data.font) return true;
        return false;
    }

    /** How far below its own baseline {@code gc}'s font has native's, in whole pixels. */
    public static int nativeBaselineShift(DartGC gc) {
        return NATIVE_SYSTEM_FONT_ASCENT - FontMetricsUtil.computeFontMetrics(gc.data.font)[0];
    }

    /**
     * Where {@code drawText(string, x, y, flags)} on {@code gc} draws its glyphs: in native's line box
     * when {@link #drawsNativeLineBox}, its background filled over that box. Returns the y to draw at.
     */
    public static int nativeLineBoxY(DartGC gc, String string, int x, int y, int flags) {
        if ((flags & SWT.DRAW_TRANSPARENT) == 0) {
            Point extent = textExtent(gc, string, flags);
            gc.fillRectangle(x, y, extent.x, extent.y);
        }
        return y + nativeBaselineShift(gc);
    }

    /** {@code gc}'s font metrics; native's system font line box when {@link #drawsNativeLineBox}. */
    public static FontMetrics fontMetrics(DartGC gc) {
        FontMetrics metrics = createFontMetrics(gc.data.font);
        if (!drawsNativeLineBox(gc)) return metrics;
        DartFontMetrics impl = new DartFontMetrics(null);
        impl.setMetrics(NATIVE_SYSTEM_FONT_ASCENT, NATIVE_SYSTEM_FONT_DESCENT,
                NATIVE_SYSTEM_FONT_ASCENT + NATIVE_SYSTEM_FONT_DESCENT, metrics.getAverageCharWidth());
        return impl.getApi();
    }

    /** {@link #textExtent(String, int, Font)} in {@code gc}'s font, its lines native's line box tall when {@link #drawsNativeLineBox}. */
    public static Point textExtent(DartGC gc, String string, int flags) {
        Point extent = textExtent(string, flags, gc.data.font);
        if (!drawsNativeLineBox(gc)) return extent;
        int lines = (flags & SWT.DRAW_DELIMITER) != 0 ? string.split("\r\n|\r|\n", -1).length : 1;
        return new Point(extent.x, lines * (NATIVE_SYSTEM_FONT_ASCENT + NATIVE_SYSTEM_FONT_DESCENT));
    }

    private static boolean sameFace(Font font, Font system) {
        FontData a = font.getFontData()[0];
        FontData b = system.getFontData()[0];
        return a.getHeight() == b.getHeight() && a.getName().equalsIgnoreCase(b.getName());
    }

    public static Object stateKeyOf(DartGC gc) {
        if (gc == null) return null;
        return gc.ownerDrawItem != null ? gc.ownerDrawItem : gc.drawable;
    }

    public static FontMetrics createFontMetrics(Font font) {
        Font resolved = font != null ? font : systemFont();
        int[] metrics = resolved != null ? FontMetricsUtil.computeFontMetrics(resolved) : null;
        DartFontMetrics impl = new DartFontMetrics(null);
        if (metrics != null) {
            impl.setMetrics(metrics[0], metrics[1], metrics[2], metrics[3]);
        }
        return impl.getApi();
    }

    /** Whether [t] moves anything: a clip set under it has to be carried into device space. */
    public static boolean isTransforming(Transform t) {
        return t != null && !t.isDisposed() && !t.isIdentity();
    }

    /**
     * The bounds of a rectangle mapped through [t], or through its inverse. A clip is fixed in device
     * space when it is set and reported back in the user space in force when it is read.
     */
    public static Rectangle transformBounds(Transform t, Rectangle r, boolean inverse) {
        float[] m = new float[6];
        t.getElements(m);
        if (inverse) {
            float det = m[0] * m[3] - m[1] * m[2];
            if (det == 0) return new Rectangle(r.x, r.y, r.width, r.height);
            m = new float[] { m[3] / det, -m[1] / det, -m[2] / det, m[0] / det,
                    (m[2] * m[5] - m[3] * m[4]) / det, (m[1] * m[4] - m[0] * m[5]) / det };
        }
        float[] xs = { r.x, r.x + r.width, r.x, r.x + r.width };
        float[] ys = { r.y, r.y, r.y + r.height, r.y + r.height };
        float minX = Float.MAX_VALUE, minY = Float.MAX_VALUE, maxX = -Float.MAX_VALUE, maxY = -Float.MAX_VALUE;
        for (int i = 0; i < 4; i++) {
            float x = m[0] * xs[i] + m[2] * ys[i] + m[4];
            float y = m[1] * xs[i] + m[3] * ys[i] + m[5];
            minX = Math.min(minX, x);
            minY = Math.min(minY, y);
            maxX = Math.max(maxX, x);
            maxY = Math.max(maxY, y);
        }
        int x0 = Math.round(minX), y0 = Math.round(minY);
        return new Rectangle(x0, y0, Math.round(maxX) - x0, Math.round(maxY) - y0);
    }

    /**
     * Rectangles laid end to end ({@code x, y, width, height, ...}) carried through the transform, or back through its
     * inverse: each becomes the rectangle that bounds it, which is exact for a scale and a translation.
     */
    public static int[] transformRects(Transform t, int[] rects, boolean inverse) {
        int[] result = new int[rects.length];
        for (int i = 0; i < rects.length; i += 4) {
            Rectangle r = transformBounds(t, rectAt(rects, i), inverse);
            result[i] = r.x;
            result[i + 1] = r.y;
            result[i + 2] = r.width;
            result[i + 3] = r.height;
        }
        return result;
    }

    /** The rectangle that rectangles laid end to end hold at {@code i}: x, y, width, height in that order. */
    public static Rectangle rectAt(int[] rects, int i) {
        return new Rectangle(rects[i], rects[i + 1], rects[i + 2], rects[i + 3]);
    }

    /** The rectangle that bounds rectangles laid end to end, or an empty one at the origin when there are none. */
    public static Rectangle boundsOfRects(int[] rects) {
        if (rects.length < 4) return new Rectangle(0, 0, 0, 0);
        Rectangle bounds = rectAt(rects, 0);
        for (int i = 4; i + 3 < rects.length; i += 4) bounds.add(rectAt(rects, i));
        return bounds;
    }

    /** A copy of the path's segments with every point carried through the transform. */
    public static PathData transformPathData(Transform t, PathData data) {
        PathData result = new PathData();
        result.types = data.types.clone();
        result.points = data.points.clone();
        t.transform(result.points);
        return result;
    }

    /**
     * What an Image does with the GC drawing on it when the image is disposed: every platform disposes that GC.
     * Its pending render is dropped rather than read back into an image that is going away.
     */
    public static void disposeImageGC(GC gc) {
        if (gc == null || gc.isDisposed()) return;
        if (gc.getImpl() instanceof DartGC) ((DartGC) gc.getImpl()).skipRenderOnDispose = true;
        gc.dispose();
    }

    /** How much the transform magnifies a length, whatever it rotates: 1 without one. */
    public static float transformationScale(Transform t) {
        if (t == null || t.isDisposed()) return 1f;
        float[] m = new float[6];
        t.getElements(m);
        return (float) Math.max(Math.hypot(m[0], m[2]), Math.hypot(m[1], m[3]));
    }

    /** GCData keeps dashes as floats; the value sent to Flutter carries whole pixels. */
    public static int[] toIntDashes(float[] dashes) {
        if (dashes == null) return null;
        int[] result = new int[dashes.length];
        for (int i = 0; i < dashes.length; i++) result[i] = Math.round(dashes[i]);
        return result;
    }

    private static Font systemFont() {
        Display display = Display.getCurrent();
        return display != null ? display.getSystemFont() : null;
    }

    /**
     * Computes the extent of a single line of text (no line breaks).
     * Applies DPI scaling so the result matches what the GC actually draws.
     */
    public static PointD computeLineExtent(String line, Font font) {
        // A widget may hold a font its client disposed after setFont — legal against native SWT,
        // which measures when the font is set and never re-reads it. This estimate re-reads the
        // FontData on every call, so measure with the system font instead of throwing.
        if (font != null && font.isDisposed()) {
            font = systemFont();
        }
        PointD size = FontMetricsUtil.getFontSize(line, font);
        // Through FontMetricsUtil rather than dpi/72 here: this extent is what decides where text
        // wraps, and it has to agree with the size the text is painted at.
        double dpiScale = FontMetricsUtil.dpiScale();
        return dpiScale > 0 ? new PointD(size.x() * dpiScale, size.y() * dpiScale) : size;
    }

    /**
     * Computes the extent of the given string, processing flags for tab expansion,
     * line delimiters, and mnemonic characters.
     */
    public static Point textExtent(String string, int flags, Font font) {
        if (font == null) {
            font = Display.getCurrent().getSystemFont();
        }

        String text = string;

        if ((flags & SWT.DRAW_MNEMONIC) != 0) {
            text = Mnemonics.display(text);
        }

        // Process DRAW_TAB: replace tabs with spaces (8 spaces per tab)
        if ((flags & SWT.DRAW_TAB) != 0) {
            text = text.replace("\t", "        ");
        }

        // Process DRAW_DELIMITER: handle multiple lines
        if ((flags & SWT.DRAW_DELIMITER) != 0) {
            String[] lines = text.split("\r\n|\r|\n", -1);
            double maxWidth = 0;
            double totalHeight = 0;
            // Lines stack at the font's whole-pixel height, as getFontMetrics().getHeight() reports it.
            for (String line : lines) {
                PointD size = computeLineExtent(line, font);
                maxWidth = Math.max(maxWidth, size.x());
                totalHeight += Math.round(size.y());
            }
            if (string.isEmpty()) {
                PointD size = computeLineExtent(" ", font);
                return new Point(0, (int) Math.round(size.y()));
            }
            return new Point((int) Math.round(maxWidth), (int) Math.round(totalHeight));
        }

        // No DRAW_DELIMITER: single line
        if (string.isEmpty()) {
            PointD size = computeLineExtent(" ", font);
            return new Point(0, (int) Math.round(size.y()));
        }
        // Without DRAW_DELIMITER a line break is not one: it is drawn as a space.
        return computeLineExtent(text.replaceAll("\r\n|\r|\n", " "), font).toPoint();
    }

    /**
     * Result of {@link #setupImageGC}, holding values that DartGC needs to set up
     * the bridge callback and assign to its fields.
     */
    public static final class ImageGCContext {
        private final Drawable resolvedDrawable;
        private final Image swtSource;
        private final Image dartImage;
        private final java.util.concurrent.CompletableFuture<Void> renderFuture;

        public ImageGCContext(Drawable resolvedDrawable, Image swtSource, Image dartImage, java.util.concurrent.CompletableFuture<Void> renderFuture) {
            this.resolvedDrawable = resolvedDrawable;
            this.swtSource = swtSource;
            this.dartImage = dartImage;
            this.renderFuture = renderFuture;
        }

        public Drawable resolvedDrawable() { return resolvedDrawable; }
        public Image swtSource() { return swtSource; }
        public Image dartImage() { return dartImage; }
        public java.util.concurrent.CompletableFuture<Void> renderFuture() { return renderFuture; }

        @Override
        public boolean equals(Object o) {
            if (this == o) return true;
            if (!(o instanceof ImageGCContext)) return false;
            ImageGCContext other = (ImageGCContext) o;
            return java.util.Objects.equals(resolvedDrawable, other.resolvedDrawable)
                && java.util.Objects.equals(swtSource, other.swtSource)
                && java.util.Objects.equals(dartImage, other.dartImage)
                && renderFuture == other.renderFuture;
        }

        @Override
        public int hashCode() { return java.util.Objects.hash(resolvedDrawable, swtSource, dartImage, renderFuture); }

        @Override
        public String toString() { return "ImageGCContext[resolvedDrawable=" + resolvedDrawable + ", swtSource=" + swtSource + ", dartImage=" + dartImage + ", renderFuture=" + renderFuture + "]"; }

}

    /**
     * Resolves the target image, sets memGC references and pendingRenderFutures.
     *
     * @return an {@link ImageGCContext} with the values DartGC must capture, or {@code null}
     *         if {@code drawable} is not image-backed.
     */
    public static ImageGCContext setupImageGC(Drawable drawable, GCData data, GC gcApi) {
        Image image = drawable instanceof Image ? (Image) drawable : data.image;
        if (image == null) return null;
        // Deliberately not gated on the Flutter client being connected. The Display's GC comm is
        // safe to hand out before that -- the comm layer buffers pre-connect sends and flushes them
        // on connect (DisplayBridge#sharedCommFor), and GCImageDrawer's own onReady() gates the part
        // that genuinely needs a listening client. Bailing out here instead left the GC unwired:
        // no gcImageId, so DartGC#hashCode() stayed 0 and every op went to the dead "GC/0" channel,
        // and no memGC, so the image could never be rendered before being drawn.

        data.image = image;
        Image swtSource = null;
        if (image.getImpl() instanceof DartImage) { DartImage di = (DartImage) image.getImpl();
            DevicePicture.drop(di);
            di.memGC = gcApi;
        } else if (!(image.getImpl() instanceof DartImage)) {
            swtSource = image;
            Image dartCopy = GraphicsUtils.copyImage((Display) data.device, image);
            image.getImpl()._memGC(gcApi);
            ((DartImage) dartCopy.getImpl()).memGC = gcApi;
            data.image = dartCopy;
            drawable = dartCopy;
        }

        java.util.concurrent.CompletableFuture<Void> renderFuture = new java.util.concurrent.CompletableFuture<>();
        if (data.image.getImpl() instanceof DartImage) { DartImage di = (DartImage) data.image.getImpl();
            di.pendingRenderFuture = renderFuture;
        }
        if (swtSource != null && !(swtSource.getImpl() instanceof DartImage)) {
            swtSource.getImpl()._pendingRenderFuture(renderFuture);
        }

        return new ImageGCContext(drawable, swtSource, (Image) data.image, renderFuture);
    }

    /**
     * Waits for {@code render}, at most {@code timeoutMillis}, while running {@code display}'s event
     * loop, which an off-screen engine driven by SWT's loop needs to start and render.
     */
    public static void awaitRenderPumping(Display display, java.util.concurrent.Future<?> render, int timeoutMillis) {
        if (display == null || display.isDisposed())
            return;
        // What the render needs may be held by a running paint pass for its one message.
        dev.equo.swt.FlutterBridge.sendHeldBeforeAwaiting();
        long deadline = System.nanoTime() + timeoutMillis * 1_000_000L;
        // Display#sleep() has no timeout of its own: this timer wakes it to re-check the deadline.
        Runnable wakeOnTimeout = () -> {
        };
        display.timerExec(timeoutMillis, wakeOnTimeout);
        try {
            while (!render.isDone() && !display.isDisposed() && System.nanoTime() < deadline) {
                if (!display.readAndDispatch())
                    display.sleep();
            }
        } finally {
            if (!display.isDisposed())
                display.timerExec(-1, wakeOnTimeout);
        }
    }

    /**
     * Updates an image from the read-back bytes received over the binary comm channel (a PNG, or
     * floats: see {@link dev.equo.swt.ReadBackPixels}) — the desktop D→J image path. No base64 is
     * involved (the bytes arrive verbatim via {@code sendBytes}).
     * Returns the pixels the image was given, or null when it kept its own.
     */
    public static ImageData updateImageFromPngBytes(Image dartImage, Image swtSource, byte[] pngBytes) {
        // No pixels: the client could not read the frame back.
        if (pngBytes == null || pngBytes.length == 0) return null;
        return updateImageFrom(dartImage, swtSource, pngBytes, 0, pngBytes.length);
    }

    /**
     * Same, from a buffer the comm lends for the call: the PNG is decoded where it arrived, so the
     * payload is not copied out first.
     */
    public static ImageData updateImageFromPngBytes(Image dartImage, Image swtSource, java.nio.ByteBuffer pngBytes) {
        if (pngBytes == null || !pngBytes.hasRemaining()) return null;
        if (!pngBytes.hasArray()) {
            byte[] copy = new byte[pngBytes.remaining()];
            pngBytes.duplicate().get(copy);
            return updateImageFromPngBytes(dartImage, swtSource, copy);
        }
        return updateImageFrom(dartImage, swtSource, pngBytes.array(),
                pngBytes.arrayOffset() + pngBytes.position(), pngBytes.remaining());
    }

    private static ImageData updateImageFrom(Image dartImage, Image swtSource, byte[] bytes, int offset, int length) {
        try {
            return updateImageFrom(dartImage, swtSource, dev.equo.swt.ReadBackPixels.decode(bytes, offset, length));
        } catch (Exception e) {
            System.err.println("[GCHelper] Failed to update image from PNG bytes: " + e.getMessage());
            return null;
        }
    }

    /** Gives {@code dartImage} (and its native source, if any) the pixels the render side drew. */
    static ImageData updateImageFrom(Image dartImage, Image swtSource, ImageData newData) {
        if (dartImage.getImpl() instanceof DartImage) { DartImage di = (DartImage) dartImage.getImpl();
            di._updateImageData(newData);
            // The buffer now holds what the render side drew, so it may go on the wire again.
            di.renderOwnsPixels = false;
            // Its pixels changed, so a client that holds it by name has to be sent it again.
            dev.equo.swt.Serializer.forgetResource(di.getValue());
        }
        if (swtSource != null && !(swtSource.getImpl() instanceof DartImage)) {
            swtSource.getImpl()._updateImageData(newData);
        }
        return newData;
    }

    /**
     * Base64 variant — retained for the web (Chromium) transport, whose raw-bytes channel is not
     * yet implemented. Desktop uses {@link #updateImageFromPngBytes} instead.
     */
    public static void updateImageFromPng(Image dartImage, Image swtSource, String pngBase64) {
        if (pngBase64 == null) return;
        updateImageFromPngBytes(dartImage, swtSource, java.util.Base64.getDecoder().decode(pngBase64));
    }

    /**
     * Identity for a rendered image living on the client. Minted here rather than learned from the
     * client's answer, so a GC(Image) render finishes without waiting for anything to come back.
     * Starts above zero: zero is the "unset" ref.
     */
    private static final java.util.concurrent.atomic.AtomicLong REMOTE_REF = new java.util.concurrent.atomic.AtomicLong(1);

    public static long nextRemoteRef() {
        return REMOTE_REF.getAndIncrement();
    }

    /**
     * Pulls a client-owned image's pixels back over {@code comm} as PNG bytes, or {@code null} if
     * nothing is registered under that ref or it did not answer in time. The one place rendered
     * pixels cross back, reached only from {@code Image#getImageData()}.
     *
     * <p>The bytes are copied out of the comm's buffer rather than decoded in the dispatch: the
     * decode costs tens to hundreds of times the copy (a 192 KB PNG: 6 us to copy, 785 us to
     * decode), and doing it here would hold the connection's inbound dispatch for that long and
     * count against the caller's timeout.
     */
    public static byte[] fetchRemotePixels(Device device, dev.equo.swt.comm.CommService comm, long remoteRef, long timeoutMs) {
        byte[] png = requestRemotePixels(device, comm, remoteRef, timeoutMs);
        if (png != null && png.length > 0)
            return png;
        // The render side answers requestPixels from its frame-apply queue, one frame at a time, so
        // a request issued while that queue is busy can outlast the bound and still be served right
        // after it; a second one then finds the queue drained. Worth the retry because an
        // unanswered read is indistinguishable downstream from a legitimately black image: the
        // caller keeps the buffer it already had, which for an image that was just drawn and never
        // read is all zeros.
        return requestRemotePixels(device, comm, remoteRef, timeoutMs);
    }

    /**
     * A client-owned image's pixels, read back at a size its {@code bounds} scale to, or {@code null}
     * if the client's PNG could not be decoded. A read the render side did at another surface's size
     * (the view's, on a renderer that shares one surface between frames and read-backs) is not this
     * image, so it is read again, up to three times.
     */
    public static ImageData readRemotePixels(Device device, dev.equo.swt.comm.CommService comm, long remoteRef,
            Rectangle bounds) {
        for (int attempt = 0; attempt < 3; attempt++) {
            // Generous: a GPU-less browser can take seconds to answer the first read of a kind of
            // image, and an answer that arrives after the bound is lost.
            byte[] png = fetchRemotePixels(device, comm, remoteRef, 30000);
            if (png == null || png.length == 0) break;
            ImageData read;
            try {
                read = dev.equo.swt.ReadBackPixels.decode(png, 0, png.length);
            } catch (Exception e) {
                System.err.println("[Image] Could not decode the pixels Flutter returned for remoteRef "
                        + remoteRef + ": " + e.getMessage());
                return null;
            }
            if (isAtSomeZoom(read, bounds)) return read;
        }
        SWT.error(SWT.ERROR_IO, null, " [the render side did not return the pixels for image " + remoteRef + "]");
        return null;
    }

    /**
     * Whether {@code read} is {@code bounds} at one zoom: getImageData scales a read back by the zoom
     * its width implies, so a buffer a row short would come back a row short.
     */
    static boolean isAtSomeZoom(ImageData read, Rectangle bounds) {
        if (bounds.width <= 0 || bounds.height <= 0) return true;
        double zoom = Math.round(100f * read.width / bounds.width) / 100.0;
        return zoom > 0 && Math.abs(read.width - bounds.width * zoom) <= 0.5
                && Math.abs(read.height - bounds.height * zoom) <= 0.5;
    }

    private static byte[] requestRemotePixels(Device device, dev.equo.swt.comm.CommService comm, long remoteRef, long timeoutMs) {
        if (comm == null) return null;
        Display display = device instanceof Display ? (Display) device : Display.getCurrent();
        byte[][] result = new byte[1][];
        java.util.concurrent.CompletableFuture<Void> answered = new java.util.concurrent.CompletableFuture<Void>();
        comm.on(dev.equo.swt.WireTable.TYPE_IMAGE, remoteRef, dev.equo.swt.WireTable.CHANNEL_PIXELS_RESULT, byte[].class, bytes -> {
            comm.remove(dev.equo.swt.WireTable.TYPE_IMAGE, remoteRef, dev.equo.swt.WireTable.CHANNEL_PIXELS_RESULT);
            result[0] = bytes;
            answered.complete(null);
            if (display != null && !display.isDisposed()) display.wake();
        });
        // A paint pass holds what it sends for one message, the render asked for perhaps among it.
        dev.equo.swt.FlutterBridge.sendHeldBeforeAwaiting();
        comm.send(0, 0, dev.equo.swt.WireTable.CHANNEL_IMAGE_REQUEST_PIXELS, java.nio.ByteBuffer.allocate(8).putLong(remoteRef).array());
        awaitOnDisplay(display, comm, answered, timeoutMs);
        if (!answered.isDone()) comm.remove(dev.equo.swt.WireTable.TYPE_IMAGE, remoteRef, dev.equo.swt.WireTable.CHANNEL_PIXELS_RESULT);
        else dev.equo.swt.RenderCopies.read(display, comm, remoteRef, result[0]);
        return pixelsOf(result[0]);
    }

    /**
     * The pixels ({@link dev.equo.swt.ReadBackPixels}) in a client's answer to {@code Image/requestPixels},
     * which starts with a byte counting the doubles that name the theme pick the render was drawn under,
     * and those doubles.
     */
    static byte[] pixelsOf(byte[] answer) {
        if (answer == null || answer.length == 0) return answer;
        return java.util.Arrays.copyOfRange(answer, Math.min(answer.length, 1 + 8 * answer[0]), answer.length);
    }

    /**
     * Waits for {@code future} from the SWT UI thread. Desktop must keep dispatching — its
     * off-screen engine needs SWT's event loop to start and render — while on web the engine runs
     * in the browser and answers on its own thread, so dispatching would only sleep.
     */
    private static void awaitOnDisplay(Display display, dev.equo.swt.comm.CommService comm,
            java.util.concurrent.CompletableFuture<Void> future, long timeoutMs) {
        if (display == null || display.isDisposed()) return;
        if (!dev.equo.swt.ConfigFlags.isDesktopMode()) {
            if (!awaitFirstClient(display, comm)) return;
            try {
                future.get(timeoutMs, java.util.concurrent.TimeUnit.MILLISECONDS);
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
            } catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException e) {
            }
            return;
        }
        awaitRenderPumping(display, future, (int) timeoutMs);
    }

    /**
     * A browser renders nothing until its page connects, which the user may do long after the
     * application started; what was sent before waits in the comm for it. So a request's deadline
     * only starts once a client is there. False when the wait ends without one: the Display was
     * disposed or the thread interrupted. It blocks without dispatching, like every wait for a pixel
     * answer, so no application code runs inside the read; before a client there is nothing to paint.
     */
    private static boolean awaitFirstClient(Display display, dev.equo.swt.comm.CommService comm) {
        java.util.concurrent.Future<Void> client = comm.firstClient();
        while (!client.isDone()) {
            if (display.isDisposed()) return false;
            try {
                client.get(500, java.util.concurrent.TimeUnit.MILLISECONDS);
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                return false;
            } catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException e) {
            }
        }
        return true;
    }


    /**
     * Blocking request/response over the Flutter bridge, safe to call from the SWT UI thread.
     * Sends {@code args} on the channel numbered {@code channel}, then pumps the SWT event loop until the payload on
     * the channel numbered {@code responseChannel} (raw frame bytes) arrives or {@code timeoutMs} elapses,
     * handing the bytes to {@code handler}. Pumping (instead of {@code future.get()}) keeps the UI
     * responsive and lets the inbound WebSocket frame be dispatched. Used by the binary D→J image
     * path where Flutter returns PNG bytes via {@code sendBytes} (e.g. {@code GC.copyArea(Image,…)}).
     */
    /**
     * How long a pixel read-back is waited for: the client goes on reading for up to 25s when the
     * browser hands back a frame of another size, and a GPU-less browser can take seconds over a
     * first render. Every read-back waits as long, so an answer that lands late is not given up on.
     */
    public static final long READ_BACK_TIMEOUT_MS = 30_000;

    public static void callOnDisplayBytes(Object widget, int channel, int responseChannel, Object args,
                                          java.util.function.Consumer<byte[]> handler, long timeoutMs) {
        Display display = displayOf(widget);
        java.util.concurrent.CompletableFuture<Void> future = new java.util.concurrent.CompletableFuture<>();
        dev.equo.swt.FlutterBridge.onPayload(widget, responseChannel, p -> {
            dev.equo.swt.FlutterBridge.removeEvent(widget, responseChannel);
            handler.accept(p);
            future.complete(null);
            if (display != null && !display.isDisposed()) display.wake();
        });
        // A readback answers for the state Java already holds, so what is pending goes out first.
        dev.equo.swt.FlutterBridge.update();
        if (widget instanceof org.eclipse.swt.widgets.DartWidget)
            dev.equo.swt.FlutterBridge.send((org.eclipse.swt.widgets.DartWidget) widget, channel, args);
        else
            dev.equo.swt.FlutterBridge.send(((DartResource) widget), channel, args);
        // Batched until the paint ends, and we are about to wait for this one's answer.
        dev.equo.swt.FlutterBridge.flushOps(widget);
        long deadline = System.currentTimeMillis() + timeoutMs;
        // Display#sleep() waits for an event with no timeout of its own: with nothing else
        // happening, only this timer wakes it to see the deadline pass.
        Runnable wakeOnTimeout = () -> {
        };
        boolean timed = display != null && !display.isDisposed();
        if (timed) display.timerExec((int) timeoutMs, wakeOnTimeout);
        try {
            while (!future.isDone() && System.currentTimeMillis() < deadline) {
                if (display != null && !display.isDisposed() && !display.readAndDispatch()) {
                    display.sleep();
                }
            }
        } finally {
            if (timed && !display.isDisposed()) display.timerExec(-1, wakeOnTimeout);
        }
        if (!future.isDone()) dev.equo.swt.FlutterBridge.removeEvent(widget, responseChannel);
    }

    private static Display displayOf(Object widget) {
        if (widget instanceof org.eclipse.swt.widgets.DartWidget)
            return ((org.eclipse.swt.widgets.DartWidget) widget).getDisplay();
        // An Image's GC has no Display of its own. The wait still has to dispatch: on desktop
        // the answer is computed only while this thread pumps the engine.
        Display display = ((DartGC) widget).getDisplay();
        return display != null ? display : Display.getCurrent();
    }
}