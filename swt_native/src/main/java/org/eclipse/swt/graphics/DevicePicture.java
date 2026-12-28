package org.eclipse.swt.graphics;

import dev.equo.swt.Config;
import dev.equo.swt.Serializer;
import org.eclipse.swt.internal.image.SVGFileFormatHelper;
import org.eclipse.swt.widgets.Display;

import java.util.function.IntFunction;

/**
 * The picture an image's provider has for the zoom the UI is drawn at. The image itself holds the
 * provider's 100 % picture, which its size and {@code getImageData()} come from; this one is what the
 * client draws, into that same size.
 *
 * <p>The provider is asked when the image is about to be drawn or shown on a widget, and once for each
 * zoom: a provider can be expensive, and many images are never drawn.
 */
public final class DevicePicture {

    /** Null for an image with pixels other than its provider's: one drawn on, or replaced by an icon. */
    private final IntFunction<ImageData> provider;
    private int zoom = 100;
    private ImageData data;

    private DevicePicture(IntFunction<ImageData> provider) {
        this.provider = provider;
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
        return new DevicePicture(zoom -> GraphicsUtils.styled(GraphicsUtils.copyImageData(provider.apply(zoom)), styleFlag));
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
        // Before asking: a provider can run the event loop, and a paint there draws this image again.
        picture.zoom = uiZoom();
        picture.data = null;
        try {
            if (picture.zoom != 100) picture.data = picture.ask(impl);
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

    /** The provider's picture, or null when it has none for the zoom or none with other pixels than the 100 % one. */
    private ImageData ask(DartImage image) {
        String pendingSvg = SVGFileFormatHelper.pendingSvgContent.get();
        ImageData asked = provider.apply(zoom);
        if (SVGFileFormatHelper.pendingSvgContent.get() != pendingSvg) {
            // An SVG file loads as a blank placeholder, its markup left for the next image made.
            SVGFileFormatHelper.pendingSvgContent.set(pendingSvg);
            return null;
        }
        Rectangle size = image.getBounds();
        if (asked == null || asked.width == size.width && asked.height == size.height) return null;
        return GraphicsUtils.copyImageData(asked);
    }
}
