package org.eclipse.swt.graphics;

import java.io.File;
import java.io.InputStream;
import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.net.URL;
import java.util.ArrayList;
import java.util.Enumeration;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.function.Predicate;
import java.util.function.Supplier;
import java.util.zip.ZipEntry;
import java.util.zip.ZipFile;

/**
 * Names an image built from pixel data after the image file it was decoded from, or the SVG file it
 * was rasterized from, found among the files of the bundle, jar or folder that holds the class that
 * built it. An application that decodes or rasterizes its own icons and keeps the result under a key
 * Evolve cannot read (an instance cache, a descriptor) passes only pixels; matching them against its
 * bundled files recovers the name the icon pack needs.
 * <p>
 * Each source is decoded once and its index kept for the JVM: it is derived from the bundle's
 * files alone, so every session shares it. An index is built on a thread of its own, never on the
 * one that asks, which is a UI thread: a look-up answers from the indexes built so far.
 */
final class BundledImageNames {

    /** Images larger than this are pictures, not icons, and are neither indexed nor looked up. */
    private static final int MAX_SIDE = 128;
    private static final int MAX_FILE_BYTES = 64 * 1024;
    private static final int MAX_FILES = 10000;
    /**
     * SVG files are rasterized for square images up to this side, at most {@link #MAX_SVG_SIZES} sizes
     * per source: an icon is square and comes in a few sizes.
     */
    private static final int MAX_SVG_SIDE = 64;
    private static final int MAX_SVG_SIZES = 4;

    private static final Map<String, CompletableFuture<Map<Long, String>>> INDEXES = new ConcurrentHashMap<>();

    /**
     * One thread, which ends when idle: one JVM may serve many sessions, and their indexing is not
     * to take more than one core from them.
     */
    static final ExecutorService INDEXER = new ThreadPoolExecutor(0, 1, 10, TimeUnit.SECONDS,
            new LinkedBlockingQueue<>(), task -> {
                Thread thread = new Thread(task, "Evolve image names");
                thread.setDaemon(true);
                return thread;
            });

    private BundledImageNames() {}

    /**
     * The name of the file among {@code creators}' bundled images whose pixels are {@code data}'s, as
     * far as their indexes are built: null when none has them. When an index that could still name
     * the image is being built, {@code whenIndexed} is asked what to run once they all are, on another
     * thread; asking for the name again then gives the final answer.
     */
    static String nameSoFar(ImageData data, Class<?>[] creators, Supplier<Runnable> whenIndexed) {
        return nameSoFar(data, creators, BundledImageNames::swtRasterizer, whenIndexed);
    }

    /**
     * As {@link #nameSoFar(ImageData, Class[], Supplier)}, with the bundled SVG files rasterized at
     * {@code data}'s size by the rasterizer {@code rasterizer} gives, asked once per size: an
     * application that rasterizes its own SVG icons passes the pixels the same rasterizer makes of the
     * file at that size.
     */
    static String nameSoFar(ImageData data, Class<?>[] creators, Supplier<SvgRasterizer> rasterizer, Supplier<Runnable> whenIndexed) {
        List<CompletableFuture<?>> building = new ArrayList<>();
        String name = nameSoFar(data, creators, rasterizer, building);
        Runnable indexed = name == null && !building.isEmpty() && whenIndexed != null ? whenIndexed.get() : null;
        if (indexed != null) {
            CompletableFuture.allOf(building.toArray(new CompletableFuture<?>[0])).whenComplete((done, failure) -> indexed.run());
        }
        return name;
    }

    /** The name the indexes built so far give; the ones not built yet that could give one are added to {@code building}. */
    private static String nameSoFar(ImageData data, Class<?>[] creators, Supplier<SvgRasterizer> rasterizer,
            List<CompletableFuture<?>> building) {
        if (data == null || data.width > MAX_SIDE || data.height > MAX_SIDE) {
            return null;
        }
        long key = fingerprint(data);
        for (Class<?> creator : creators) {
            Source source = Source.of(creator);
            if (source == null) {
                continue;
            }
            String name = named(key, INDEXES.computeIfAbsent(source.id, id -> build(() -> index(source))), building);
            if (name == null && data.width == data.height && data.width <= MAX_SVG_SIDE) {
                name = named(key, svgIndex(source, data.width, rasterizer), building);
            }
            if (name != null) {
                return name;
            }
        }
        return null;
    }

    private static String named(long key, CompletableFuture<Map<Long, String>> index, List<CompletableFuture<?>> building) {
        if (index == null) {
            return null;
        }
        if (!index.isDone()) {
            building.add(index);
            return null;
        }
        return index.join().get(key);
    }

    private static CompletableFuture<Map<Long, String>> build(Supplier<Map<Long, String>> index) {
        return CompletableFuture.supplyAsync(() -> {
            try {
                return index.get();
            } catch (Throwable e) {
                // A source that cannot be read names nothing, and the index is kept: a failed one
                // would fail every look-up after it.
                return new HashMap<>();
            }
        }, INDEXER);
    }

    /** Rasterizes an SVG file into a {@code width} by {@code height} image. */
    interface SvgRasterizer {
        ImageData rasterize(InputStream svg, int width, int height) throws Exception;
    }

    /**
     * The rasterizer SWT's own SVG support found (the {@code org.eclipse.swt.svg} fragment's), or null.
     * Read reflectively: SWT versions before 3.130 have no SVG support.
     */
    private static SvgRasterizer swtRasterizer() {
        try {
            ClassLoader loader = BundledImageNames.class.getClassLoader();
            Field field = Class.forName("org.eclipse.swt.internal.image.SVGFileFormat", true, loader).getDeclaredField("RASTERIZER");
            field.setAccessible(true);
            Object rasterizer = field.get(null);
            if (rasterizer == null) {
                return null;
            }
            Method rasterize = Class.forName("org.eclipse.swt.internal.image.SVGRasterizer", false, loader)
                    .getMethod("rasterizeSVG", InputStream.class, int.class, int.class);
            return (svg, width, height) -> (ImageData) rasterize.invoke(rasterizer, svg, width, height);
        } catch (ReflectiveOperationException | RuntimeException | LinkageError e) {
            return null;
        }
    }

    /** Width, height and every pixel's colour and alpha, so the same picture keys the same however it is encoded. */
    static long fingerprint(ImageData data) {
        ImageData mask = data.maskData != null || data.transparentPixel != -1 ? data.getTransparencyMask() : null;
        long h = 1125899906842597L;
        h = 31 * h + data.width;
        h = 31 * h + data.height;
        for (int y = 0; y < data.height; y++) {
            for (int x = 0; x < data.width; x++) {
                int alpha = mask != null && mask.getPixel(x, y) == 0 ? 0 : data.getAlpha(x, y);
                int argb = 0;
                if (alpha != 0) {
                    RGB rgb = data.palette.getRGB(data.getPixel(x, y));
                    argb = alpha << 24 | rgb.red << 16 | rgb.green << 8 | rgb.blue;
                }
                h = 31 * h + argb;
            }
        }
        return h;
    }

    private static Map<Long, String> index(Source source) {
        Map<Long, String> index = new HashMap<>();
        for (Entry entry : source.files(BundledImageNames::isImageFile)) {
            try (InputStream in = entry.open()) {
                ImageData data = new ImageData(in);
                if (data.width <= MAX_SIDE && data.height <= MAX_SIDE) {
                    index.putIfAbsent(fingerprint(data), entry.name);
                }
            } catch (Exception | org.eclipse.swt.SWTError e) {
                // A file that does not decode names nothing.
            }
        }
        return index;
    }

    /**
     * {@code source}'s SVG files rasterized at {@code side}, by fingerprint: built for the first look-up
     * at that side, while the source has fewer than {@link #MAX_SVG_SIZES}; null past that.
     */
    private static CompletableFuture<Map<Long, String>> svgIndex(Source source, int side, Supplier<SvgRasterizer> rasterizers) {
        String prefix = source.id + " svg ";
        String id = prefix + side;
        CompletableFuture<Map<Long, String>> kept = INDEXES.get(id);
        if (kept != null) {
            return kept;
        }
        long sizes = INDEXES.keySet().stream().filter(k -> k.startsWith(prefix)).count();
        if (sizes >= MAX_SVG_SIZES) {
            return null;
        }
        return INDEXES.computeIfAbsent(id, k -> build(() -> rasterizeAll(source, side, rasterizers)));
    }

    private static Map<Long, String> rasterizeAll(Source source, int side, Supplier<SvgRasterizer> rasterizers) {
        Map<Long, String> index = new HashMap<>();
        List<Entry> files = source.files(BundledImageNames::isSvgFile);
        SvgRasterizer rasterizer = files.isEmpty() ? null : rasterizers.get();
        if (rasterizer == null) {
            return index;
        }
        for (Entry entry : files) {
            try (InputStream in = entry.open()) {
                ImageData data = rasterizer.rasterize(in, side, side);
                if (data != null) {
                    index.putIfAbsent(fingerprint(data), entry.name);
                }
            } catch (Exception | org.eclipse.swt.SWTError e) {
                // A file that does not rasterize names nothing.
            }
        }
        return index;
    }

    private static boolean isSvgFile(String path) {
        return path.toLowerCase(Locale.ROOT).endsWith(".svg") && path.indexOf('@') < 0;
    }

    private static boolean isImageFile(String path) {
        String p = path.toLowerCase(Locale.ROOT);
        return (p.endsWith(".png") || p.endsWith(".gif") || p.endsWith(".jpg") || p.endsWith(".jpeg")
                || p.endsWith(".bmp") || p.endsWith(".ico")) && p.indexOf('@') < 0;
    }

    private static String nameOfPath(String path) {
        return GraphicsUtils.getFilename(path.substring(path.lastIndexOf('/') + 1));
    }

    private interface Opener {
        InputStream open() throws Exception;
    }

    private static final class Entry {
        final String name;
        final Opener opener;

        Entry(String name, Opener opener) {
            this.name = name;
            this.opener = opener;
        }

        InputStream open() throws Exception {
            return opener.open();
        }
    }

    /** Where a class's bundled files are: its OSGi bundle, or the jar or folder it was loaded from. */
    private abstract static class Source {
        final String id;

        Source(String id) {
            this.id = id;
        }

        /** The files {@code accept} takes by path. */
        abstract List<Entry> files(Predicate<String> accept);

        static Source of(Class<?> creator) {
            Object bundle = bundleOf(creator);
            if (bundle != null) {
                return new BundleSource(bundle);
            }
            try {
                java.security.CodeSource cs = creator.getProtectionDomain().getCodeSource();
                URL location = cs == null ? null : cs.getLocation();
                if (location == null || !"file".equals(location.getProtocol())) {
                    return null;
                }
                File file = new File(location.toURI());
                if (file.isDirectory()) {
                    return new FolderSource(file);
                }
                return file.isFile() ? new JarSource(file) : null;
            } catch (Exception e) {
                return null;
            }
        }

        /** The {@code org.osgi.framework.Bundle} that loaded {@code c}, read reflectively: SWT does not depend on OSGi. */
        private static Object bundleOf(Class<?> c) {
            ClassLoader loader = c.getClassLoader();
            if (loader == null) {
                return null;
            }
            for (Class<?> type = loader.getClass(); type != null; type = type.getSuperclass()) {
                for (Class<?> i : type.getInterfaces()) {
                    if ("org.osgi.framework.BundleReference".equals(i.getName())) {
                        try {
                            return i.getMethod("getBundle").invoke(loader);
                        } catch (Exception e) {
                            return null;
                        }
                    }
                }
            }
            return null;
        }
    }

    private static final class BundleSource extends Source {
        private final Object bundle;

        BundleSource(Object bundle) {
            super("bundle:" + System.identityHashCode(bundle) + ":" + bundle);
            this.bundle = bundle;
        }

        @Override
        List<Entry> files(Predicate<String> accept) {
            List<Entry> files = new ArrayList<>();
            try {
                Enumeration<?> urls = (Enumeration<?>) bundle.getClass()
                        .getMethod("findEntries", String.class, String.class, boolean.class)
                        .invoke(bundle, "/", "*", true);
                while (urls != null && urls.hasMoreElements() && files.size() < MAX_FILES) {
                    URL url = (URL) urls.nextElement();
                    String path = url.getPath();
                    if (accept.test(path)) {
                        files.add(new Entry(nameOfPath(path), url::openStream));
                    }
                }
            } catch (Exception e) {
                // A bundle we cannot list names nothing.
            }
            return files;
        }
    }

    private static final class JarSource extends Source {
        private final File jar;

        JarSource(File jar) {
            super("jar:" + jar.getAbsolutePath());
            this.jar = jar;
        }

        @Override
        List<Entry> files(Predicate<String> accept) {
            List<Entry> files = new ArrayList<>();
            try (ZipFile zip = new ZipFile(jar)) {
                Enumeration<? extends ZipEntry> entries = zip.entries();
                while (entries.hasMoreElements() && files.size() < MAX_FILES) {
                    ZipEntry e = entries.nextElement();
                    if (!e.isDirectory() && e.getSize() <= MAX_FILE_BYTES && accept.test(e.getName())) {
                        byte[] bytes = readAll(zip.getInputStream(e));
                        files.add(new Entry(nameOfPath(e.getName()), () -> new java.io.ByteArrayInputStream(bytes)));
                    }
                }
            } catch (Exception e) {
                // A jar we cannot read names nothing.
            }
            return files;
        }
    }

    private static final class FolderSource extends Source {
        private final File root;

        FolderSource(File root) {
            super("dir:" + root.getAbsolutePath());
            this.root = root;
        }

        @Override
        List<Entry> files(Predicate<String> accept) {
            List<Entry> files = new ArrayList<>();
            collect(root, files, accept);
            return files;
        }

        private static void collect(File dir, List<Entry> files, Predicate<String> accept) {
            File[] children = dir.listFiles();
            if (children == null) {
                return;
            }
            for (File f : children) {
                if (files.size() >= MAX_FILES) {
                    return;
                }
                if (f.isDirectory()) {
                    collect(f, files, accept);
                } else if (f.length() <= MAX_FILE_BYTES && accept.test(f.getName())) {
                    files.add(new Entry(nameOfPath(f.getName()), () -> new java.io.FileInputStream(f)));
                }
            }
        }
    }

    private static byte[] readAll(InputStream in) throws java.io.IOException {
        try (InputStream s = in) {
            java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
            byte[] buf = new byte[8192];
            for (int n; (n = s.read(buf)) > 0; ) {
                out.write(buf, 0, n);
            }
            return out.toByteArray();
        }
    }
}
