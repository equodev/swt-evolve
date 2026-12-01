package org.eclipse.swt.graphics;

import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.widgets.DartMocks;
import org.eclipse.swt.widgets.Display;
import org.example.icons.PixelIconLoader;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import javax.imageio.ImageIO;
import java.awt.image.BufferedImage;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.net.URL;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.CodeSource;
import java.security.ProtectionDomain;
import java.security.cert.Certificate;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * An image an application builds from the pixels of an image file it bundles, without keeping it
 * under the file's name, is still named after that file, so the icon pack can replace it.
 */
class BundledImageNameTest {

    @TempDir
    Path dir;

    private ConfigFlags savedFlags;
    private Display display;

    @BeforeEach
    void setUp() {
        savedFlags = Config.getConfigFlags();
        Config.setConfigFlags(new ConfigFlags());
        FlutterBridge.set(new RecordingBridge());
        display = DartMocks.dartDisplay();
    }

    @AfterEach
    void tearDown() {
        Config.setConfigFlags(savedFlags);
        FlutterBridge.set(null);
    }

    @Test
    void anImageBuiltFromAFileOfItsLoadersFolderIsNamedAfterTheFile() throws Exception {
        byte[] rebuild = png(0xFF0000, 0x00FF00);
        write(dir.resolve("icons/act16/rebuild.png"), rebuild);
        write(dir.resolve("icons/obj16/module_obj.png"), png(0x0000FF, 0xFFFFFF));

        Image image = loadWith(dir.toUri().toURL(), rebuild);

        assertThat(nameShown(image)).isEqualTo("rebuild");
    }

    @Test
    void anImageBuiltFromAFileOfItsLoadersJarIsNamedAfterTheFile() throws Exception {
        byte[] module = png(0x0000FF, 0xFFFFFF);
        Path jar = dir.resolve("plugin.jar");
        try (ZipOutputStream out = new ZipOutputStream(Files.newOutputStream(jar))) {
            entry(out, "icons/act16/rebuild.png", png(0xFF0000, 0x00FF00));
            entry(out, "icons/obj16/module_obj.png", module);
        }

        Image image = loadWith(jar.toUri().toURL(), module);

        assertThat(nameShown(image)).isEqualTo("module_obj");
    }

    @Test
    void anImageWhosePixelsNoBundledFileHasStaysUnnamed() throws Exception {
        write(dir.resolve("icons/act16/rebuild.png"), png(0xFF0000, 0x00FF00));

        Image image = loadWith(dir.toUri().toURL(), png(0x123456, 0x654321));

        assertThat(nameShown(image)).isNull();
    }

    @Test
    void noNameIsLookedUpWhenIconReplacementIsOff() throws Exception {
        ConfigFlags flags = new ConfigFlags();
        flags.image_disable_icons_replacement = true;
        Config.setConfigFlags(flags);
        byte[] rebuild = png(0xFF0000, 0x00FF00);
        write(dir.resolve("icons/act16/rebuild.png"), rebuild);

        Image image = loadWith(dir.toUri().toURL(), rebuild);

        assertThat(nameShown(image)).isNull();
    }

    private String nameShown(Image image) {
        return ((DartImage) GraphicsUtils.copyImage(display, image).getImpl())._filename();
    }

    /** Builds the image through {@link PixelIconLoader} defined from {@code codeSource}, as an application's own class. */
    private Image loadWith(URL codeSource, byte[] file) throws Exception {
        Class<?> loader = defineFrom(codeSource, PixelIconLoader.class);
        try (InputStream in = new ByteArrayInputStream(file)) {
            return (Image) loader.getMethod("load", Device.class, InputStream.class).invoke(null, display, in);
        }
    }

    static Class<?> defineFrom(URL codeSource, Class<?> template) throws Exception {
        byte[] bytes;
        try (InputStream in = template.getResourceAsStream(template.getSimpleName() + ".class")) {
            bytes = in.readAllBytes();
        }
        ProtectionDomain domain = new ProtectionDomain(new CodeSource(codeSource, (Certificate[]) null), null);
        String name = template.getName();
        ClassLoader classLoader = new ClassLoader(template.getClassLoader()) {
            @Override
            protected Class<?> loadClass(String n, boolean resolve) throws ClassNotFoundException {
                if (!n.equals(name)) {
                    return super.loadClass(n, resolve);
                }
                synchronized (getClassLoadingLock(n)) {
                    Class<?> c = findLoadedClass(n);
                    return c != null ? c : defineClass(n, bytes, 0, bytes.length, domain);
                }
            }
        };
        return classLoader.loadClass(name);
    }

    static byte[] png(int left, int right) throws Exception {
        BufferedImage image = new BufferedImage(2, 1, BufferedImage.TYPE_INT_RGB);
        image.setRGB(0, 0, left);
        image.setRGB(1, 0, right);
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        ImageIO.write(image, "png", out);
        return out.toByteArray();
    }

    static void write(Path file, byte[] bytes) throws Exception {
        Files.createDirectories(file.getParent());
        Files.write(file, bytes);
    }

    private static void entry(ZipOutputStream out, String name, byte[] bytes) throws Exception {
        out.putNextEntry(new ZipEntry(name));
        out.write(bytes);
        out.closeEntry();
    }
}
