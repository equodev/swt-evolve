package org.eclipse.swt.graphics;

import java.io.File;
import java.io.InputStream;
import java.net.URL;
import java.util.ArrayList;
import java.util.Enumeration;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.zip.ZipEntry;
import java.util.zip.ZipFile;

/**
 * Names an image built from pixel data after the image file it was decoded from, found among the
 * files of the bundle, jar or folder that holds the class that built it. An application that
 * decodes its own icons and keeps the result under a key Evolve cannot read (an instance cache, a
 * descriptor) passes only pixels; matching them against its bundled files recovers the name the
 * icon pack needs.
 * <p>
 * Each source is decoded once and its index kept for the JVM: it is derived from the bundle's
 * files alone, so every session shares it.
 */
final class BundledImageNames {

    /** Images larger than this are pictures, not icons, and are neither indexed nor looked up. */
    private static final int MAX_SIDE = 128;
    private static final int MAX_FILE_BYTES = 64 * 1024;
    private static final int MAX_FILES = 10000;

    private static final Map<String, Map<Long, String>> INDEXES = new ConcurrentHashMap<>();

    private BundledImageNames() {}

    /** The name of the file among {@code creators}' bundled images whose pixels are {@code data}'s, or null. */
    static String nameOf(ImageData data, Class<?>[] creators) {
        if (data == null || data.width > MAX_SIDE || data.height > MAX_SIDE) {
            return null;
        }
        long key = fingerprint(data);
        for (Class<?> creator : creators) {
            Source source = Source.of(creator);
            if (source == null) {
                continue;
            }
            String name = INDEXES.computeIfAbsent(source.id, id -> index(source)).get(key);
            if (name != null) {
                return name;
            }
        }
        return null;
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
        for (Entry entry : source.imageFiles()) {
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

        abstract List<Entry> imageFiles();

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
        List<Entry> imageFiles() {
            List<Entry> files = new ArrayList<>();
            try {
                Enumeration<?> urls = (Enumeration<?>) bundle.getClass()
                        .getMethod("findEntries", String.class, String.class, boolean.class)
                        .invoke(bundle, "/", "*", true);
                while (urls != null && urls.hasMoreElements() && files.size() < MAX_FILES) {
                    URL url = (URL) urls.nextElement();
                    String path = url.getPath();
                    if (isImageFile(path)) {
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
        List<Entry> imageFiles() {
            List<Entry> files = new ArrayList<>();
            try (ZipFile zip = new ZipFile(jar)) {
                Enumeration<? extends ZipEntry> entries = zip.entries();
                while (entries.hasMoreElements() && files.size() < MAX_FILES) {
                    ZipEntry e = entries.nextElement();
                    if (!e.isDirectory() && e.getSize() <= MAX_FILE_BYTES && isImageFile(e.getName())) {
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
        List<Entry> imageFiles() {
            List<Entry> files = new ArrayList<>();
            collect(root, files);
            return files;
        }

        private static void collect(File dir, List<Entry> files) {
            File[] children = dir.listFiles();
            if (children == null) {
                return;
            }
            for (File f : children) {
                if (files.size() >= MAX_FILES) {
                    return;
                }
                if (f.isDirectory()) {
                    collect(f, files);
                } else if (f.length() <= MAX_FILE_BYTES && isImageFile(f.getName())) {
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
