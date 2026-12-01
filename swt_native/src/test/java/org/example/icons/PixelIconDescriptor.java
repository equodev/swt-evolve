package org.example.icons;

import org.eclipse.swt.graphics.ImageData;

import java.io.ByteArrayInputStream;

/** An application's icon descriptor that decodes its bundled image on request and does not say which file it reads. */
public final class PixelIconDescriptor {

    private final byte[] file;

    public PixelIconDescriptor(byte[] file) {
        this.file = file;
    }

    public ImageData getImageData() {
        return new ImageData(new ByteArrayInputStream(file));
    }
}
