package org.example.icons;

import org.eclipse.swt.graphics.Device;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.ImageData;

import java.io.InputStream;

/** An application's icon loader that decodes its bundled image and builds the Image from the pixels, keeping no cache. */
public final class PixelIconLoader {

    private PixelIconLoader() {}

    public static Image load(Device device, InputStream in) {
        return new Image(device, new ImageData(in));
    }
}
