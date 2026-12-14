package org.eclipse.swt.graphics;

import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.widgets.DartMocks;
import org.eclipse.swt.widgets.Display;
import org.example.icons.PixelIconDescriptor;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.lang.reflect.Method;
import java.nio.file.Path;

import static org.assertj.core.api.Assertions.assertThat;
import static org.eclipse.swt.graphics.BundledImageNameTest.defineFrom;
import static org.eclipse.swt.graphics.BundledImageNameTest.png;
import static org.eclipse.swt.graphics.BundledImageNameTest.write;

/**
 * An image JFace builds through a provider that reads an application's own descriptor, one that does
 * not adapt to a URL, is still named after the bundled file whose pixels it gives.
 */
class BundledProviderImageNameTest {

    @TempDir
    Path dir;

    private ConfigFlags savedFlags;
    private Display display;
    private LateNaming posted;

    @BeforeEach
    void setUp() {
        savedFlags = Config.getConfigFlags();
        Config.setConfigFlags(new ConfigFlags());
        FlutterBridge.set(new RecordingBridge());
        display = DartMocks.dartDisplay();
        posted = LateNaming.on(display);
    }

    @AfterEach
    void tearDown() {
        Config.setConfigFlags(savedFlags);
        FlutterBridge.set(null);
    }

    @Test
    void anImageAProviderReadsFromAnApplicationsDescriptorIsNamedAfterTheFile() throws Exception {
        byte[] rebuild = png(0xFF0000, 0x00FF00);
        write(dir.resolve("icons/act16/rebuild.png"), rebuild);
        write(dir.resolve("icons/obj16/module_obj.png"), png(0x0000FF, 0xFFFFFF));
        Class<?> type = defineFrom(dir.toUri().toURL(), PixelIconDescriptor.class);
        Object descriptor = type.getConstructor(byte[].class).newInstance((Object) rebuild);
        Method pixels = type.getMethod("getImageData");

        Image image = new Image(display, (ImageDataProvider) zoom -> pixelsOf(pixels, descriptor));

        GraphicsUtils.copyImage(display, image);
        posted.runWhenIndexed();

        assertThat(((DartImage) image.getImpl())._filename()).isEqualTo("rebuild");
    }

    private static ImageData pixelsOf(Method pixels, Object descriptor) {
        try {
            return (ImageData) pixels.invoke(descriptor);
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException(e);
        }
    }
}
