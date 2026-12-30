package org.eclipse.swt.graphics;

import dev.equo.swt.Config;
import dev.equo.swt.Serializer;
import org.eclipse.swt.SWTError;
import org.eclipse.swt.internal.image.SVGFileFormatHelper;
import org.eclipse.swt.widgets.Display;

import java.util.function.IntFunction;

/**
 * The picture an image's provider has for the zoom the UI is drawn at. The image itself holds the
 * provider's 100 % picture, which its size and {@code getImageData()} come from; this one is what the
 * client draws, into that same size. A provider that only has one zoom's picture is the exception, see
 * {@link #sizeByItsZoom}.
 *
 * <p>The provider is asked when the image is about to be drawn or shown on a widget, and once for each
 * zoom: a provider can be expensive, and many images are never drawn. Only one whose 100 % answer is
 * marked for another zoom is asked for that zoom when the image is made, and not again when it is drawn.
 */
public final class DevicePicture {

    /** Null for an image with pixels other than its provider's: one drawn on, or replaced by an icon. */
    private final IntFunction<ImageData> provider;
    private int zoom = 100;
    private ImageData data;
    /** The zoom whose picture the image itself holds, so the provider is not asked for it. */
    private int heldZoom = 100;

    private DevicePicture(IntFunction<ImageData> provider) {
        this.provider = provider;
    }

    /**
     * Sizes an image whose provider answers with the picture for one zoom even when asked for 100 %, as a
     * cache of {@code Image.getImageData(zoom)} does: it holds those pixels, at the size they have in points.
     */
    static void sizeByItsZoom(DartImage image) {
        ImageData held = image.imageData;
        int zoom = held == null ? 100 : ImageDataZoom.of(held);
        if (zoom == 100) return;
        // A provider with another picture for that zoom, or none, means these pixels as its 100 % ones.
        DevicePicture picture = new DevicePicture(providerOf(image));
        ImageData there;
        try {
            there = picture.answer(zoom);
        } catch (RuntimeException | SWTError e) {
            // The image can still be made from what it holds.
            return;
        }
        if (there == null || there.width != held.width || there.height != held.height) return;
        image.logicalWidth = ImageDataZoom.points(held.width, zoom);
        image.logicalHeight = ImageDataZoom.points(held.height, zoom);
        picture.heldZoom = zoom;
        image.devicePicture = picture;
    }

    /** The zoom of the pixels {@code image} itself holds. */
    static int zoomHeldBy(DartImage image) {
        // Known where the provider's answer told it: the size in points is rounded, so a narrow image does not give it back.
        if (image.devicePicture != null && image.devicePicture.heldZoom != 100) return image.devicePicture.heldZoom;
        int width = image.imageData.width;
        return image.logicalWidth > 0 && width != image.logicalWidth ? Math.round(100f * width / image.logicalWidth) : 100;
    }

    /** The picture {@code image} is drawn from in place of its 100 % one, or null when that is the one. */
    static ImageData heldBy(DartImage image) {
        return image.devicePicture == null ? null : image.devicePicture.data;
    }

    /** What a copy of {@code source} starts with: the same provider, its pictures styled with the copy's {@code styleFlag}. */
    static DevicePicture forCopy(DartImage source, int styleFlag) {
        if (source.devicePicture != null && source.devicePicture.provider == null) return new DevicePicture(null);
        IntFunction<ImageData> provider = providerOf(source);
        if (provider == null) return null;
        DevicePicture picture = new DevicePicture(zoom -> GraphicsUtils.styled(GraphicsUtils.copyImageData(provider.apply(zoom)), styleFlag));
        if (source.devicePicture != null) picture.heldZoom = source.devicePicture.heldZoom;
        return picture;
    }

    /** Leaves {@code image} with the pixels it holds, for one drawn on or given other pixels. */
    static void drop(DartImage image) {
        boolean shown = heldBy(image) != null;
        image.devicePicture = new DevicePicture(null);
        if (shown) Serializer.forgetResource(image.getValue());
    }

    /**
     * Takes the picture {@code image} is about to be drawn from, before its pixel size is read. The
     * image is named first, since an icon found for its name replaces its pixels.
     */
    static void takeForDraw(Display display, DartImage image) {
        if (due(image)) GraphicsUtils.copyImage(display, image.getApi());
    }

    /** Takes the picture for the zoom the UI is drawn at now; whether what the client draws changed. */
    public static boolean take(Image image) {
        if (image.isDisposed() || !(image.getImpl() instanceof DartImage)) return false;
        DartImage impl = (DartImage) image.getImpl();
        if (!due(impl)) return false;
        if (impl.devicePicture == null) impl.devicePicture = new DevicePicture(providerOf(impl));
        DevicePicture picture = impl.devicePicture;
        ImageData before = picture.data;
        // Older releases leave the size of a copy, or of an image from files, unset until it is asked for.
        impl.getBounds();
        // Before asking: a provider can run the event loop, and a paint there draws this image again.
        picture.zoom = uiZoom();
        picture.data = null;
        try {
            if (picture.zoom != picture.heldZoom && picture.zoom != 100) picture.data = picture.ask(impl);
        } finally {
            // Also when the provider throws: the client then still holds the picture for the zoom before.
            if (picture.data != before) Serializer.forgetResource(impl.getValue());
        }
        return picture.data != before;
    }

    private static boolean due(DartImage image) {
        DevicePicture picture = image.devicePicture;
        // The client draws an SVG at any zoom from its markup.
        return uiZoom() != (picture == null ? 100 : picture.zoom) && image.svgContent == null && providerOf(image) != null;
    }

    private static IntFunction<ImageData> providerOf(DartImage image) {
        return image.devicePicture != null ? image.devicePicture.provider : image._pictureProvider();
    }

    private static int uiZoom() {
        int zoom = Config.uiZoom();
        return zoom > 0 ? zoom : 100;
    }

    /** The provider's picture, or null when it has none for the zoom or none with other pixels than the image holds. */
    private ImageData ask(DartImage image) {
        ImageData asked = answer(zoom);
        if (asked == null || asked.width == image._wireWidth() && asked.height == image._wireHeight()) return null;
        return GraphicsUtils.copyImageData(asked);
    }

    /** What the provider answers for {@code zoom}, or null when that is an SVG. */
    private ImageData answer(int zoom) {
        String pendingSvg = SVGFileFormatHelper.pendingSvgContent.get();
        try {
            ImageData asked = provider.apply(zoom);
            return SVGFileFormatHelper.pendingSvgContent.get() == pendingSvg ? asked : null;
        } finally {
            // An SVG file loads as a blank placeholder, its markup left for the next image made.
            SVGFileFormatHelper.pendingSvgContent.set(pendingSvg);
        }
    }
}
