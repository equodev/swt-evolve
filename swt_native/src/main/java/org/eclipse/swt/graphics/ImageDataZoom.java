package org.eclipse.swt.graphics;

/**
 * The zoom {@link Image#getImageData(int)} made an {@link ImageData} for, kept on the data itself.
 *
 * <p>An application can cache that data and answer with it at every zoom. Asked for 100 %, it then
 * gives pixels that are not points, and only this tells them apart from a larger image.
 */
final class ImageDataZoom {

    private final int zoom;
    /** The size it was marked at. The mark does not count for data whose size the application changed. */
    private final int width, height;

    private ImageDataZoom(int zoom, int width, int height) {
        this.zoom = zoom;
        this.width = width;
        this.height = height;
    }

    static ImageData mark(ImageData data, int zoom) {
        data.madeFor = zoom == 100 ? null : new ImageDataZoom(zoom, data.width, data.height);
        return data;
    }

    /**
     * What {@code image}'s provider answered when asked for {@code zoom}, marked with the zoom it is the
     * picture for: a provider can answer with another zoom's, such as one file for all of them.
     */
    static ImageData markAnswer(DartImage image, ImageData answer, int zoom) {
        Rectangle points = image.getBounds();
        int bySize = Math.round(100f * Math.max(answer.width, answer.height) / Math.max(points.width, points.height));
        for (int each : new int[] {100, zoom, bySize})
            if (points(answer.width, each) == points.width && points(answer.height, each) == points.height)
                return mark(answer, each);
        return mark(answer, zoom);
    }

    /** The size in points of {@code pixels} made for {@code zoom}. */
    static int points(int pixels, int zoom) {
        return Math.max(1, Math.round(pixels * 100f / zoom));
    }

    /** {@code copy}, for the same zoom as the data it was cloned from. */
    static ImageData keep(ImageData source, ImageData copy) {
        copy.madeFor = source.madeFor;
        return copy;
    }

    /** 100 for data that is not marked. */
    static int of(ImageData data) {
        ImageDataZoom mark = data.madeFor;
        return mark != null && mark.width == data.width && mark.height == data.height ? mark.zoom : 100;
    }
}
