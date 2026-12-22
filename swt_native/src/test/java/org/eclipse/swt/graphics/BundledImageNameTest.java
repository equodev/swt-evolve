package org.eclipse.swt.graphics;

import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.SWTException;
import org.eclipse.swt.widgets.DartDisplay;
import org.eclipse.swt.widgets.DartMocks;
import org.eclipse.swt.widgets.DartWidget;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Label;
import org.eclipse.swt.widgets.Shell;
import org.eclipse.swt.widgets.Table;
import org.eclipse.swt.widgets.TableItem;
import org.eclipse.swt.widgets.Tree;
import org.eclipse.swt.widgets.TreeItem;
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
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.mock;

/**
 * An image an application builds from the pixels of an image file it bundles, without keeping it
 * under the file's name, is still named after that file, so the icon pack can replace it.
 */
class BundledImageNameTest {

    @TempDir
    Path dir;

    private ConfigFlags savedFlags;
    private Display display;
    private LateNaming posted;
    private CountDownLatch heldIndexer;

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
        if (heldIndexer != null) {
            heldIndexer.countDown();
        }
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

    @Test
    void pixelsTheApplicationRasterizedFromABundledSvgAreNamedAfterTheSvg() throws Exception {
        write(dir.resolve("icons/16x16/info.svg"), svg("#3366cc"));
        write(dir.resolve("icons/16x16/delete.svg"), svg("#cc0000"));
        Class<?> creator = defineFrom(dir.toUri().toURL(), PixelIconLoader.class);

        ImageData rasterized = FILL.rasterize(new ByteArrayInputStream(svg("#cc0000")), 16, 16);

        assertThat(LateNaming.nameOnceIndexed(rasterized, new Class<?>[] {creator}, () -> FILL)).isEqualTo("delete");
    }

    @Test
    void withoutARasterizerABundledSvgNamesNothing() throws Exception {
        write(dir.resolve("icons/16x16/info.svg"), svg("#3366cc"));
        Class<?> creator = defineFrom(dir.toUri().toURL(), PixelIconLoader.class);

        ImageData pixels = FILL.rasterize(new ByteArrayInputStream(svg("#3366cc")), 16, 16);

        assertThat(LateNaming.nameOnceIndexed(pixels, new Class<?>[] {creator}, () -> null)).isNull();
    }

    @Test
    void svgFilesAreRasterizedOnlyForSquareIconSizesAndAFewSizesPerSource() throws Exception {
        write(dir.resolve("icons/16x16/info.svg"), svg("#3366cc"));
        Class<?> creator = defineFrom(dir.toUri().toURL(), PixelIconLoader.class);
        int[] asked = {0};
        java.util.function.Supplier<BundledImageNames.SvgRasterizer> counting = () -> {
            asked[0]++;
            return FILL;
        };

        LateNaming.nameOnceIndexed(FILL.rasterize(new ByteArrayInputStream(svg("#3366cc")), 32, 16), new Class<?>[] {creator}, counting);
        LateNaming.nameOnceIndexed(FILL.rasterize(new ByteArrayInputStream(svg("#3366cc")), 96, 96), new Class<?>[] {creator}, counting);
        assertThat(asked[0]).as("no SVG pass for a non-square image or one larger than an icon").isZero();

        for (int side : new int[] {16, 20, 24, 32, 48}) {
            LateNaming.nameOnceIndexed(FILL.rasterize(new ByteArrayInputStream(svg("#000001")), side, side), new Class<?>[] {creator}, counting);
        }
        assertThat(asked[0]).as("a pass for each of the first four sizes, none past them").isEqualTo(4);

        LateNaming.nameOnceIndexed(FILL.rasterize(new ByteArrayInputStream(svg("#000001")), 16, 16), new Class<?>[] {creator}, counting);
        assertThat(asked[0]).as("a size already indexed is not rasterized again").isEqualTo(4);
    }

    /** Fills the size asked for with the SVG's {@code fill} colour: enough to tell files apart. */
    private static final BundledImageNames.SvgRasterizer FILL = (svg, width, height) -> {
        String text = new String(svg.readAllBytes(), java.nio.charset.StandardCharsets.UTF_8);
        int at = text.indexOf("fill=\"#") + 7;
        int rgb = Integer.parseInt(text.substring(at, at + 6), 16);
        ImageData data = new ImageData(width, height, 24, new PaletteData(0xFF0000, 0xFF00, 0xFF));
        for (int y = 0; y < height; y++)
            for (int x = 0; x < width; x++) data.setPixel(x, y, rgb);
        return data;
    };

    private static byte[] svg(String fill) {
        return ("<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 16 16\"><rect width=\"16\" height=\"16\" fill=\"" + fill + "\"/></svg>")
                .getBytes(java.nio.charset.StandardCharsets.UTF_8);
    }

    @Test
    void bundledFilesAreNeverRasterizedOnTheThreadThatAsksForAName() throws Exception {
        write(dir.resolve("icons/16x16/info.svg"), svg("#3366cc"));
        Class<?> creator = defineFrom(dir.toUri().toURL(), PixelIconLoader.class);
        Thread[] rasterizedOn = {null};
        BundledImageNames.SvgRasterizer recording = (svg, width, height) -> {
            rasterizedOn[0] = Thread.currentThread();
            return FILL.rasterize(svg, width, height);
        };

        ImageData pixels = FILL.rasterize(new ByteArrayInputStream(svg("#3366cc")), 16, 16);
        String name = LateNaming.nameOnceIndexed(pixels, new Class<?>[] {creator}, () -> recording);

        assertThat(name).isEqualTo("info");
        assertThat(rasterizedOn[0]).isNotNull().isNotSameAs(Thread.currentThread());
    }

    @Test
    void aNameAskedForWhileTheFilesAreIndexedComesOnceTheyAre() throws Exception {
        write(dir.resolve("icons/16x16/info.svg"), svg("#3366cc"));
        Class<?> creator = defineFrom(dir.toUri().toURL(), PixelIconLoader.class);
        CountDownLatch release = new CountDownLatch(1);
        BundledImageNames.SvgRasterizer held = (svg, width, height) -> {
            release.await();
            return FILL.rasterize(svg, width, height);
        };
        ImageData pixels = FILL.rasterize(new ByteArrayInputStream(svg("#3366cc")), 16, 16);
        CountDownLatch indexed = new CountDownLatch(1);

        String soFar = BundledImageNames.nameSoFar(pixels, new Class<?>[] {creator}, () -> held, () -> indexed::countDown);

        assertThat(soFar).as("the look-up answers without waiting for the rasterizer").isNull();
        release.countDown();
        assertThat(indexed.await(10, TimeUnit.SECONDS)).isTrue();
        assertThat(BundledImageNames.nameSoFar(pixels, new Class<?>[] {creator}, () -> held, null)).isEqualTo("info");
    }

    @Test
    void anImageShownBeforeItsFilesWereIndexedIsNamedAndItsWidgetsDescribedAgain() throws Exception {
        byte[] rebuild = png(0xFF0000, 0x00FF00);
        write(dir.resolve("icons/act16/rebuild.png"), rebuild);
        Image image = loadWith(dir.toUri().toURL(), rebuild);
        Shell shell = DartMocks.dartShell(display);
        Label label = new Label(shell, SWT.NONE);
        TreeItem row = new TreeItem(new Tree(shell, SWT.NONE), SWT.NONE);
        Label other = new Label(shell, SWT.NONE);
        CountDownLatch release = holdTheIndexer();

        label.setImage(image);
        row.setImage(image);

        assertThat(((DartImage) image.getImpl())._filename()).as("not named while its files are being indexed").isNull();
        RecordingBridge bridge = (RecordingBridge) ((DartWidget) label.getImpl()).getBridge();
        bridge.dirtied.clear();
        release.countDown();
        posted.runWhenIndexed();

        assertThat(((DartImage) image.getImpl())._filename()).isEqualTo("rebuild");
        assertThat(bridge.dirtied).as("the widgets showing the image are sent again, with its name")
                .contains(label.getImpl(), row.getImpl()).doesNotContain(other.getImpl());
    }

    @Test
    void aTableRowShownBeforeItsFilesWereIndexedIsDescribedAgain() throws Exception {
        byte[] rebuild = png(0xFF0000, 0x00FF00);
        write(dir.resolve("icons/act16/rebuild.png"), rebuild);
        Image image = loadWith(dir.toUri().toURL(), rebuild);
        Table table = new Table(DartMocks.dartShell(display), SWT.NONE);
        TableItem row = new TableItem(table, SWT.NONE);
        TableItem other = new TableItem(table, SWT.NONE);
        CountDownLatch release = holdTheIndexer();
        row.setImage(image);
        RecordingBridge bridge = (RecordingBridge) ((DartWidget) row.getImpl()).getBridge();
        bridge.dirtied.clear();

        release.countDown();
        posted.runWhenIndexed();

        assertThat(bridge.dirtied).as("the row showing the image is sent again, with its name")
                .contains(row.getImpl()).doesNotContain(other.getImpl());
    }

    @Test
    void aLateNameDoesNotRunTheApplicationsPaintListenerForEachRow() throws Exception {
        byte[] rebuild = png(0xFF0000, 0x00FF00);
        write(dir.resolve("icons/act16/rebuild.png"), rebuild);
        Image image = loadWith(dir.toUri().toURL(), rebuild);
        Shell shell = DartMocks.dartShell(display);
        Tree tree = new Tree(shell, SWT.NONE);
        TreeItem row = new TreeItem(tree, SWT.NONE);
        int[] painted = {0};
        tree.addListener(SWT.PaintItem, event -> painted[0]++);
        Label label = new Label(shell, SWT.NONE);
        CountDownLatch release = holdTheIndexer();
        label.setImage(image);
        row.setImage(image);
        RecordingBridge bridge = (RecordingBridge) ((DartWidget) label.getImpl()).getBridge();
        bridge.dirtied.clear();
        painted[0] = 0;

        release.countDown();
        posted.runWhenIndexed();

        assertThat(painted[0]).as("the rows are named by their tree's repaint, not read one by one").isZero();
        assertThat(bridge.dirtied).contains(label.getImpl());
    }

    @Test
    void anotherDisplaysWidgetsAreLeftAloneWhenAnImageIsShownAgain() throws Exception {
        Image image = loadWith(dir.toUri().toURL(), png(0xFF0000, 0x00FF00));
        Label label = new Label(DartMocks.dartShell(display), SWT.NONE);
        label.setImage(image);
        RecordingBridge bridge = (RecordingBridge) ((DartWidget) label.getImpl()).getBridge();
        bridge.dirtied.clear();

        FlutterBridge.showAgain(mock(Display.class), java.util.Collections.singleton(image));

        assertThat(bridge.dirtied).isEmpty();
    }

    @Test
    void anImageWhoseDisplayIsGoneWhenItsFilesAreIndexedIsLeftAlone() throws Exception {
        byte[] rebuild = png(0xFF0000, 0x00FF00);
        write(dir.resolve("icons/act16/rebuild.png"), rebuild);
        Image image = loadWith(dir.toUri().toURL(), rebuild);
        CountDownLatch release = holdTheIndexer();
        GraphicsUtils.copyImage(display, image);
        doThrow(new SWTException(SWT.ERROR_DEVICE_DISPOSED)).when((DartDisplay) display.getImpl()).asyncExec(any());

        release.countDown();
        LateNaming.awaitIndexed();

        assertThat(((DartImage) image.getImpl())._filename()).isNull();
        assertThat(nameShown(loadWith(dir.toUri().toURL(), rebuild))).as("the indexing thread goes on").isEqualTo("rebuild");
    }

    @Test
    void anImageCopiedWithNoDisplayAtHandIsNamedThroughTheThreadsDisplay() throws Exception {
        byte[] rebuild = png(0xFF0000, 0x00FF00);
        write(dir.resolve("icons/act16/rebuild.png"), rebuild);
        Image image = loadWith(dir.toUri().toURL(), rebuild);

        GraphicsUtils.copyImage(null, image);
        posted.runWhenIndexed();

        assertThat(((DartImage) image.getImpl())._filename()).isEqualTo("rebuild");
    }

    /** Keeps the indexing thread busy with another source until the latch returned is released. */
    private CountDownLatch holdTheIndexer() throws Exception {
        Path other = dir.resolve("other");
        write(other.resolve("icons/hold.svg"), svg("#010101"));
        Class<?> creator = defineFrom(other.toUri().toURL(), PixelIconLoader.class);
        CountDownLatch release = new CountDownLatch(1);
        BundledImageNames.SvgRasterizer held = (svg, width, height) -> {
            release.await();
            return FILL.rasterize(svg, width, height);
        };
        BundledImageNames.nameSoFar(FILL.rasterize(new ByteArrayInputStream(svg("#020202")), 16, 16), new Class<?>[] {creator}, () -> held, null);
        heldIndexer = release;
        return release;
    }

    private String nameShown(Image image) throws Exception {
        GraphicsUtils.copyImage(display, image);
        posted.runWhenIndexed();
        return ((DartImage) image.getImpl())._filename();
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
