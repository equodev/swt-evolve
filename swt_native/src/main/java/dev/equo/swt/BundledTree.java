package dev.equo.swt;

import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.UncheckedIOException;
import java.net.URISyntaxException;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.nio.file.AccessDeniedException;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.StandardCopyOption;
import java.security.CodeSource;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.Enumeration;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import java.util.jar.JarEntry;
import java.util.jar.JarFile;
import java.util.stream.Stream;

/**
 * Puts on disk a directory tree that a jar or an exploded bundle carries, such as a Flutter app:
 * Evolve's own, and the one an {@link ExternalBundleProvider} hands it.
 *
 * <ul>
 * <li>From a bundle installed as a directory, the tree is read in place.</li>
 * <li>From a jar, it is copied into {@code <cacheRoot>/<key>/<tree>}, where the key is the jar's size
 * and modification time. A launch that finds that directory complete returns it without opening the
 * jar, and two builds of one jar never share a directory, so a product never runs files mixed from
 * two builds, nor waits for a file another product holds open.</li>
 * <li>The copy is written into a temporary directory renamed into place, so a process starting at the
 * same time sees the whole tree or none of it. Windows refuses that rename while a scanner holds a file
 * under it, so the rename is retried for a bounded time.</li>
 * <li>A jar cannot hold a symlink: {@code <tree>.links} lists them as {@code link<TAB>target} lines
 * relative to the jar's root, and they are created wherever the tree is read from. Nor does a jar keep
 * the executable bit, which the required files get back.</li>
 * </ul>
 *
 * A key directory no launch has used for {@link #UNUSED_MILLIS} is deleted when a new one is written.
 */
public final class BundledTree {

    static final String LINKS_SUFFIX = ".links";

    /** How long a refused rename is retried: long enough for a scanner to let go, short enough to fail a start promptly. */
    static final long MOVE_RETRY_MILLIS = 10_000;
    private static final long MOVE_RETRY_FIRST_WAIT_MILLIS = 20;
    private static final long MOVE_RETRY_MAX_WAIT_MILLIS = 500;

    static final long UNUSED_MILLIS = TimeUnit.DAYS.toMillis(30);
    private static final String KEY_PREFIX = "b-";
    private static final String PARTIAL_PREFIX = ".partial-";

    private static final boolean WINDOWS = System.getProperty("os.name", "").startsWith("Win");

    private BundledTree() {
    }

    /**
     * The directory that holds {@code tree} from the jar or bundle directory {@code anchor} loads
     * from, copying it into {@code ~/.equo/<cacheName>} when that is a jar, or null when it carries no
     * {@code tree} (a fragment built for another platform). {@code requiredFiles}, relative to the
     * returned directory, are files the caller loads: a copy that lacks one is made again.
     */
    public static File directory(Class<?> anchor, String tree, String cacheName, String... requiredFiles) throws IOException {
        File cacheRoot = new File(System.getProperty("user.home"), ".equo" + File.separator + cacheName);
        return directory(codeSource(anchor), tree, cacheRoot, requiredFiles);
    }

    /**
     * The path of {@code tree} itself, for a provider: what {@link #directory(Class, String, String, String...)}
     * returns, with {@code tree} appended, or null when {@code anchor}'s jar or directory carries none.
     */
    public static String treePath(Class<?> anchor, String tree, String cacheName, String... requiredFiles) {
        try {
            File base = directory(anchor, tree, cacheName, requiredFiles);
            return base == null ? null : new File(base, tree).getAbsolutePath();
        } catch (IOException e) {
            throw new UncheckedIOException("could not put " + tree + " on disk", e);
        }
    }

    /** As {@link #directory(Class, String, String, String...)}, from {@code codeSource} into {@code cacheRoot}. */
    public static File directory(File codeSource, String tree, File cacheRoot, String... requiredFiles) throws IOException {
        return directory(codeSource, tree, cacheRoot, BundledTree::rename, MOVE_RETRY_MILLIS, requiredFiles);
    }

    /** A rename, apart so that a test can have one refused without holding a real file open. */
    interface Mover {
        void move(Path from, Path to) throws IOException;
    }

    private static void rename(Path from, Path to) throws IOException {
        Files.move(from, to, StandardCopyOption.ATOMIC_MOVE);
    }

    static File directory(File codeSource, String tree, File cacheRoot, Mover mover, long retryMillis,
                          String... requiredFiles) throws IOException {
        if (codeSource.isDirectory()) {
            if (!new File(codeSource, tree).isDirectory()) {
                return null;
            }
            createLinks(codeSource.toPath(), tree);
            return codeSource;
        }
        Path base = cacheRoot.toPath().resolve(KEY_PREFIX + key(codeSource));
        if (isComplete(base, tree, requiredFiles)) {
            base.toFile().setLastModified(System.currentTimeMillis());
            return base.toFile();
        }
        try (BootTrace.Span span = BootTrace.span("extract " + tree)) {
            if (!extract(codeSource, tree, base, mover, retryMillis, requiredFiles)) {
                try {
                    Files.deleteIfExists(base);
                } catch (IOException notEmpty) {
                    // Another tree of the same jar lives there.
                }
                return null;
            }
        }
        deleteUnused(cacheRoot.toPath(), base);
        return base.toFile();
    }

    /** Names a jar's copy without opening it. */
    static String key(File jar) {
        return Long.toString(jar.length(), 36) + "-" + Long.toString(jar.lastModified(), 36);
    }

    private static boolean isComplete(Path base, String tree, String... requiredFiles) throws IOException {
        if (!Files.isDirectory(base.resolve(tree))) {
            return false;
        }
        for (String required : requiredFiles) {
            if (!Files.isRegularFile(base.resolve(required))) {
                return false;
            }
        }
        for (Map.Entry<String, String> link : readLinks(base, tree).entrySet()) {
            if (!isLink(base.resolve(link.getKey()), link.getValue())) {
                return false;
            }
        }
        return true;
    }

    /**
     * Copies {@code tree} and its links file from {@code jar} into {@code base}, through a temporary
     * directory under it. False when the jar carries no {@code tree}.
     */
    private static boolean extract(File jar, String tree, Path base, Mover mover, long retryMillis,
                                   String... requiredFiles) throws IOException {
        Files.createDirectories(base);
        Path partial = Files.createTempDirectory(base, PARTIAL_PREFIX);
        try {
            String prefix = tree + "/";
            boolean any = false;
            try (JarFile jarFile = new JarFile(jar)) {
                Enumeration<JarEntry> entries = jarFile.entries();
                while (entries.hasMoreElements()) {
                    JarEntry entry = entries.nextElement();
                    String name = entry.getName();
                    if (!entry.isDirectory() && (name.startsWith(prefix) || name.equals(tree + LINKS_SUFFIX))) {
                        Path out = partial.resolve(name);
                        Files.createDirectories(out.getParent());
                        try (InputStream in = jarFile.getInputStream(entry)) {
                            Files.copy(in, out);
                        }
                        any |= name.startsWith(prefix);
                    }
                }
            }
            if (!any) {
                return false;
            }
            createLinks(partial, tree);
            for (String required : requiredFiles) {
                setExecutable(partial.resolve(required));
            }
            Path target = base.resolve(tree);
            if (isComplete(base, tree, requiredFiles)) {
                // Another process copied the same jar meanwhile.
                return true;
            }
            if (Files.isDirectory(target)) {
                // An incomplete copy: a file was deleted from it since. Set aside, so the rename can land.
                moveIntoPlace(mover, target, partial.resolve(".stale"), retryMillis);
            }
            Path links = partial.resolve(tree + LINKS_SUFFIX);
            if (Files.isRegularFile(links)) {
                Files.move(links, base.resolve(tree + LINKS_SUFFIX), StandardCopyOption.ATOMIC_MOVE,
                        StandardCopyOption.REPLACE_EXISTING);
            }
            try {
                moveIntoPlace(mover, partial.resolve(tree), target, retryMillis);
            } catch (IOException raced) {
                if (!isComplete(base, tree, requiredFiles)) {
                    throw raced;
                }
            }
            return true;
        } finally {
            try {
                delete(partial);
            } catch (IOException leftover) {
                // A file a scanner still holds; the next extraction into this key leaves its own.
            }
        }
    }

    /**
     * Renames through {@code mover}, for at most {@code windowMillis} while Windows refuses it. A
     * refusal with {@code target} already a directory is a race another process won, so it goes back
     * at once. Only a refusal is waited out: a directory rename blocked by an open handle is
     * {@code ERROR_ACCESS_DENIED}, while a sharing violation on a single file is another cause.
     */
    static void moveIntoPlace(Mover mover, Path from, Path target, long windowMillis) throws IOException {
        long deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(windowMillis);
        long waitMillis = MOVE_RETRY_FIRST_WAIT_MILLIS;
        for (int attempt = 1; ; attempt++) {
            try {
                mover.move(from, target);
                return;
            } catch (AccessDeniedException refused) {
                if (Files.isDirectory(target)) {
                    throw refused;
                }
                long leftMillis = TimeUnit.NANOSECONDS.toMillis(deadline - System.nanoTime());
                if (leftMillis <= 0) {
                    throw new IOException("could not rename " + from + " to " + target + ": access denied after "
                            + attempt + " attempts over " + windowMillis + " ms", refused);
                }
                try {
                    Thread.sleep(Math.min(waitMillis, leftMillis));
                } catch (InterruptedException interrupted) {
                    Thread.currentThread().interrupt();
                    throw new IOException("interrupted renaming " + from + " to " + target, interrupted);
                }
                waitMillis = Math.min(waitMillis * 2, MOVE_RETRY_MAX_WAIT_MILLIS);
            }
        }
    }

    /**
     * Deletes the other copies under {@code cacheRoot} that no launch has used for {@link #UNUSED_MILLIS}.
     * A file some process still holds is left for a later pass.
     */
    static void deleteUnused(Path cacheRoot, Path keep) {
        File[] copies = cacheRoot.toFile().listFiles();
        if (copies == null) {
            return;
        }
        long cutoff = System.currentTimeMillis() - UNUSED_MILLIS;
        for (File copy : copies) {
            if (copy.isDirectory() && copy.getName().startsWith(KEY_PREFIX) && !copy.toPath().equals(keep)
                    && copy.lastModified() < cutoff) {
                try {
                    delete(copy.toPath());
                } catch (IOException held) {
                    // Retried by the next extraction.
                }
            }
        }
    }

    /** The links {@code <tree>.links} under {@code base} lists, link → target, relative to {@code base}. */
    static Map<String, String> readLinks(Path base, String tree) throws IOException {
        Map<String, String> links = new LinkedHashMap<>();
        Path list = base.resolve(tree + LINKS_SUFFIX);
        if (!Files.isRegularFile(list)) {
            return links;
        }
        for (String line : Files.readAllLines(list, StandardCharsets.UTF_8)) {
            int tab = line.indexOf('\t');
            if (tab > 0) {
                links.put(line.substring(0, tab), line.substring(tab + 1));
            }
        }
        return links;
    }

    /**
     * Creates the links {@link #readLinks} lists that are not already in place. Each one is created
     * under a temporary name and renamed over its path, so a process starting at the same time sees
     * either the old entry or the link. A directory in its place, a copy made by following the link,
     * is deleted first.
     */
    static void createLinks(Path base, String tree) throws IOException {
        for (Map.Entry<String, String> link : readLinks(base, tree).entrySet()) {
            Path path = base.resolve(link.getKey());
            if (isLink(path, link.getValue())) {
                continue;
            }
            if (Files.isDirectory(path, LinkOption.NOFOLLOW_LINKS)) {
                delete(path);
            }
            Files.createDirectories(path.getParent());
            Path temp = path.resolveSibling(path.getFileName() + "." + UUID.randomUUID() + ".link");
            try {
                Files.createSymbolicLink(temp, Paths.get(link.getValue()));
                Files.move(temp, path, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
            } catch (IOException e) {
                if (!isLink(path, link.getValue())) {
                    throw new IOException("Cannot create the link " + path + " -> " + link.getValue(), e);
                }
            } finally {
                Files.deleteIfExists(temp);
            }
        }
    }

    private static boolean isLink(Path path, String target) throws IOException {
        return Files.isSymbolicLink(path) && Files.readSymbolicLink(path).equals(Paths.get(target));
    }

    private static void setExecutable(Path file) throws IOException {
        if (WINDOWS || !Files.isRegularFile(file) || file.toFile().canExecute()) {
            return;
        }
        if (!file.toFile().setExecutable(true, false)) {
            throw new IOException("Failed to set execute permission for: " + file);
        }
    }

    private static File codeSource(Class<?> anchor) throws IOException {
        CodeSource source = anchor.getProtectionDomain().getCodeSource();
        URL location = source == null ? null : source.getLocation();
        if (location == null) {
            throw new IOException("Cannot tell where " + anchor.getName() + " loads from");
        }
        try {
            return Paths.get(location.toURI()).toFile();
        } catch (URISyntaxException | IllegalArgumentException e) {
            return new File(location.getPath());
        }
    }

    static void delete(Path path) throws IOException {
        if (!Files.exists(path, LinkOption.NOFOLLOW_LINKS)) {
            return;
        }
        List<Path> paths = new ArrayList<>();
        try (Stream<Path> walk = Files.walk(path)) {
            walk.sorted(Comparator.reverseOrder()).forEach(paths::add);
        }
        for (Path p : paths) {
            Files.deleteIfExists(p);
        }
    }
}
