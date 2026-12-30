package dev.equo.swt;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.DisabledOnOs;
import org.junit.jupiter.api.condition.OS;
import org.junit.jupiter.api.io.TempDir;

import java.io.File;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.AccessDeniedException;
import java.nio.file.FileSystemException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.jar.JarEntry;
import java.util.jar.JarOutputStream;
import java.util.stream.Stream;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.assertj.core.api.Assertions.catchThrowableOfType;

class BundledTreeTest {

    /** Short enough that a test waits the whole window out, and long enough that none of them does. */
    private static final long WINDOW_THAT_EXPIRES = 60;
    private static final long WINDOW_THAT_DOES_NOT = 60_000;

    @TempDir
    Path tmp;

    private File cache() {
        return tmp.resolve("cache").toFile();
    }

    @Test
    void firstLaunchCopiesOnlyTheTree() throws IOException {
        File jar = jar("v1", files("runner/engine.dll", "engine-v1", "runner/data/app.so", "app-v1", "other/x", "x"));

        File base = BundledTree.directory(jar, "runner", cache());

        assertThat(base.getParentFile()).isEqualTo(cache());
        assertThat(read(base, "runner/engine.dll")).isEqualTo("engine-v1");
        assertThat(read(base, "runner/data/app.so")).isEqualTo("app-v1");
        assertThat(new File(base, "other")).doesNotExist();
        assertThat(partials(base.toPath())).isEmpty();
    }

    @Test
    void laterLaunchDoesNotOpenTheJar() throws IOException {
        File jar = jar("v1", files("runner/engine.dll", "engine-v1"));
        File base = BundledTree.directory(jar, "runner", cache());
        // Same size, different bytes: only a skipped extraction leaves it in place.
        write(base, "runner/engine.dll", "ENGINE-V1");

        assertThat(BundledTree.directory(jar, "runner", cache())).isEqualTo(base);

        assertThat(read(base, "runner/engine.dll")).isEqualTo("ENGINE-V1");
    }

    @Test
    void anotherBuildOfTheJarGetsADirectoryOfItsOwn() throws IOException {
        File jar = jar("app", files("runner/engine.dll", "engine-v1"));
        File first = BundledTree.directory(jar, "runner", cache());
        long built = jar.lastModified();

        jar("app", files("runner/engine.dll", "engine-v2"));
        jar.setLastModified(built + 60_000);
        File second = BundledTree.directory(jar, "runner", cache());

        assertThat(second).isNotEqualTo(first);
        assertThat(read(second, "runner/engine.dll")).isEqualTo("engine-v2");
        // A product still running the first build keeps its files.
        assertThat(read(first, "runner/engine.dll")).isEqualTo("engine-v1");
    }

    @Test
    void aFileTheNewBuildDropsIsNotInItsCopy() throws IOException {
        File jar = jar("app", files("web/icons/kept.svg", "kept-v1", "web/icons/dropped.svg", "dropped"));
        BundledTree.directory(jar, "web", cache());
        long built = jar.lastModified();

        jar("app", files("web/icons/kept.svg", "kept-v2"));
        jar.setLastModified(built + 60_000);
        File second = BundledTree.directory(jar, "web", cache());

        assertThat(read(second, "web/icons/kept.svg")).isEqualTo("kept-v2");
        assertThat(new File(second, "web/icons/dropped.svg")).doesNotExist();
    }

    @Test
    void twoTreesOfOneJarShareItsDirectory() throws IOException {
        File jar = jar("app", files("swtflutter.app/Contents/lib.dylib", "lib", "web/index.html", "page"));

        File desktop = BundledTree.directory(jar, "swtflutter.app", cache());
        File web = BundledTree.directory(jar, "web", cache());

        assertThat(web).isEqualTo(desktop);
        assertThat(read(desktop, "swtflutter.app/Contents/lib.dylib")).isEqualTo("lib");
        assertThat(read(web, "web/index.html")).isEqualTo("page");
    }

    @Test
    void aJarWithoutTheTreeGivesNull() throws IOException {
        File jar = jar("lean", files("other/x", "x"));

        assertThat(BundledTree.directory(jar, "runner", cache())).isNull();
        assertThat(cache().toPath().resolve("b-" + BundledTree.key(jar))).doesNotExist();
    }

    @Test
    void missingRequiredFileIsCopiedAgain() throws IOException {
        File jar = jar("v1", files("runner/engine.dll", "engine-v1", "runner/bridge.dll", "bridge-v1"));
        File base = BundledTree.directory(jar, "runner", cache(), "runner/bridge.dll");
        Files.delete(new File(base, "runner/bridge.dll").toPath());

        BundledTree.directory(jar, "runner", cache(), "runner/bridge.dll");

        assertThat(read(base, "runner/bridge.dll")).isEqualTo("bridge-v1");
        assertThat(partials(base.toPath())).isEmpty();
    }

    @Test
    void anInterruptedCopyIsNeverUsed() throws IOException {
        File jar = jar("v1", files("runner/engine.dll", "engine-v1"));
        Path key = cache().toPath().resolve("b-" + BundledTree.key(jar));
        // What a copy killed before its rename leaves: a temporary directory, and no tree.
        write(key.resolve(".partial-1").toFile(), "runner/engine.dll", "ENGINE");

        File base = BundledTree.directory(jar, "runner", cache());

        assertThat(read(base, "runner/engine.dll")).isEqualTo("engine-v1");
    }

    @Test
    @DisabledOnOs(OS.WINDOWS)
    void requiredFilesAreMadeExecutable() throws IOException {
        File jar = jar("v1", files("runner/lib.so", "lib", "runner/data.bin", "data"));

        File base = BundledTree.directory(jar, "runner", cache(), "runner/lib.so");

        assertThat(new File(base, "runner/lib.so").canExecute()).isTrue();
        assertThat(new File(base, "runner/data.bin").canExecute()).isFalse();
    }

    @Test
    void unusedCopiesOfOtherBuildsAreDeletedWhenANewOneIsWritten() throws IOException {
        File old = jar("old", files("runner/engine.dll", "old"));
        File oldBase = BundledTree.directory(old, "runner", cache());
        File recent = jar("recent", files("runner/engine.dll", "recent!"));
        File recentBase = BundledTree.directory(recent, "runner", cache());
        oldBase.setLastModified(System.currentTimeMillis() - BundledTree.UNUSED_MILLIS - TimeUnit.DAYS.toMillis(1));
        File stray = Files.createDirectories(cache().toPath().resolve("not-a-copy")).toFile();
        stray.setLastModified(0);

        File newBase = BundledTree.directory(jar("new", files("runner/engine.dll", "new-build")), "runner", cache());

        assertThat(oldBase).doesNotExist();
        assertThat(recentBase).exists();
        assertThat(newBase).exists();
        assertThat(stray).exists();
    }

    @Test
    void aLaterLaunchMarksItsCopyUsed() throws IOException {
        File jar = jar("v1", files("runner/engine.dll", "engine-v1"));
        File base = BundledTree.directory(jar, "runner", cache());
        base.setLastModified(0);

        BundledTree.directory(jar, "runner", cache());

        assertThat(base.lastModified()).isGreaterThan(System.currentTimeMillis() - TimeUnit.MINUTES.toMillis(1));
    }

    @Test
    void laterLaunchReadsNoByteOfTheJar() throws IOException {
        File jar = jar("v1", files("runner/engine.dll", "engine-v1"));
        File base = BundledTree.directory(jar, "runner", cache(), "runner/engine.dll");
        // Unreadable as a jar, with the same size and time: a launch that opened it would fail.
        long time = jar.lastModified();
        Files.write(jar.toPath(), new byte[(int) jar.length()]);
        jar.setLastModified(time);

        assertThat(BundledTree.directory(jar, "runner", cache(), "runner/engine.dll")).isEqualTo(base);
        assertThat(read(base, "runner/engine.dll")).isEqualTo("engine-v1");
    }

    @Test
    void concurrentLaunchesNeverSeeAHalfWrittenTree() throws Exception {
        Map<String, String> app = new LinkedHashMap<>();
        for (int i = 0; i < 200; i++) {
            app.put("runner/data/file" + i, "content" + i);
        }
        File jar = jar("app", app);
        Path tree = cache().toPath().resolve("b-" + BundledTree.key(jar)).resolve("runner");
        java.util.List<String> seenIncomplete = java.util.Collections.synchronizedList(new java.util.ArrayList<>());
        java.util.concurrent.atomic.AtomicBoolean done = new java.util.concurrent.atomic.AtomicBoolean();
        // Watches the tree the whole time: whenever it is visible, it is whole.
        Thread observer = new Thread(() -> {
            while (!done.get()) {
                try {
                    if (Files.isDirectory(tree)) {
                        long files = countFiles(tree);
                        if (files != app.size()) seenIncomplete.add("observed: " + files);
                    }
                } catch (IOException | java.io.UncheckedIOException vanished) {
                    // A set-aside or partial directory moved while it was walked.
                }
            }
        });
        observer.start();
        BundledTree.Mover checked = (from, to) -> Files.move(from, to, java.nio.file.StandardCopyOption.ATOMIC_MOVE);
        int launches = 8;
        java.util.concurrent.ExecutorService pool = java.util.concurrent.Executors.newFixedThreadPool(launches);
        java.util.concurrent.CountDownLatch start = new java.util.concurrent.CountDownLatch(1);
        java.util.List<java.util.concurrent.Future<File>> bases = new java.util.ArrayList<>();
        for (int i = 0; i < launches; i++) {
            bases.add(pool.submit(() -> {
                start.await();
                File base = BundledTree.directory(jar, "runner", cache(), checked, WINDOW_THAT_DOES_NOT, "runner/data/file199");
                if (countFiles(base.toPath().resolve("runner")) != app.size()) {
                    seenIncomplete.add("returned: " + countFiles(base.toPath().resolve("runner")));
                }
                return base;
            }));
        }
        start.countDown();
        File first = bases.get(0).get();
        for (java.util.concurrent.Future<File> base : bases) {
            assertThat(base.get()).isEqualTo(first);
        }
        pool.shutdown();
        done.set(true);
        observer.join();

        assertThat(seenIncomplete).isEmpty();
        assertThat(countFiles(tree)).isEqualTo(app.size());
        assertThat(partials(tree.getParent())).isEmpty();
    }

    private static long countFiles(Path dir) throws IOException {
        try (Stream<Path> walk = Files.walk(dir)) {
            return walk.filter(Files::isRegularFile).count();
        }
    }

    // In place

    @Test
    void aBundleDirectoryIsReadInPlace() throws IOException {
        File bundle = tmp.resolve("plugins/org.eclipse.swt.cocoa.macosx.aarch64_1.0.0").toFile();
        write(bundle, "swtflutter.app/Contents/libflutter_bridge.dylib", "bridge");

        assertThat(BundledTree.directory(bundle, "swtflutter.app", cache())).isEqualTo(bundle);
        assertThat(cache()).doesNotExist();
    }

    @Test
    void aBundleDirectoryWithoutTheTreeGivesNull() throws IOException {
        File bundle = tmp.resolve("bundle").toFile();
        write(bundle, "other/file", "x");

        assertThat(BundledTree.directory(bundle, "runner", cache())).isNull();
    }

    // Links

    private static final String FRAMEWORK = "swtflutter.app/Contents/Frameworks/App.framework/";
    private static final String LINKS = FRAMEWORK + "Versions/Current\tA\n"
            + FRAMEWORK + "App\tVersions/Current/App\n"
            + FRAMEWORK + "Resources\tVersions/Current/Resources\n";

    private static Map<String, String> framework() {
        return files(FRAMEWORK + "Versions/A/App", "app-binary",
                FRAMEWORK + "Versions/A/Resources/Info.plist", "plist",
                "swtflutter.app.links", LINKS);
    }

    @Test
    void theCopyGetsTheListedLinks() throws IOException {
        File base = BundledTree.directory(jar("mac", framework()), "swtflutter.app", cache());

        assertThat(Files.readSymbolicLink(base.toPath().resolve(FRAMEWORK + "Versions/Current"))).isEqualTo(Paths.get("A"));
        assertThat(Files.isSymbolicLink(base.toPath().resolve(FRAMEWORK + "App"))).isTrue();
        assertThat(read(base, FRAMEWORK + "App")).isEqualTo("app-binary");
        assertThat(read(base, FRAMEWORK + "Resources/Info.plist")).isEqualTo("plist");
    }

    @Test
    void anotherBuildGetsTheListedLinks() throws IOException {
        File jar = jar("mac", framework());
        BundledTree.directory(jar, "swtflutter.app", cache());
        long built = jar.lastModified();

        Map<String, String> changed = framework();
        changed.put(FRAMEWORK + "Versions/A/App", "app-binary-v2");
        jar("mac", changed);
        jar.setLastModified(built + 60_000);
        File base = BundledTree.directory(jar, "swtflutter.app", cache());

        assertThat(Files.readSymbolicLink(base.toPath().resolve(FRAMEWORK + "Versions/Current"))).isEqualTo(Paths.get("A"));
        assertThat(read(base, FRAMEWORK + "App")).isEqualTo("app-binary-v2");
        assertThat(read(base, FRAMEWORK + "Resources/Info.plist")).isEqualTo("plist");
    }

    @Test
    void aMissingLinkIsCreatedAgain() throws IOException {
        File jar = jar("mac", framework());
        File base = BundledTree.directory(jar, "swtflutter.app", cache());
        Files.delete(base.toPath().resolve(FRAMEWORK + "Resources"));

        BundledTree.directory(jar, "swtflutter.app", cache());

        assertThat(read(base, FRAMEWORK + "Resources/Info.plist")).isEqualTo("plist");
    }

    @Test
    void aBundleDirectoryWithItsLinksWritesNothing() throws IOException {
        File bundle = tmp.resolve("plugins/org.eclipse.swt.cocoa.macosx.aarch64_1.0.0").toFile();
        for (Map.Entry<String, String> file : framework().entrySet()) {
            write(bundle, file.getKey(), file.getValue());
        }
        Path framework = bundle.toPath().resolve(FRAMEWORK);
        Files.createSymbolicLink(framework.resolve("Versions/Current"), Paths.get("A"));
        Files.createSymbolicLink(framework.resolve("App"), Paths.get("Versions/Current/App"));
        Files.createSymbolicLink(framework.resolve("Resources"), Paths.get("Versions/Current/Resources"));
        // What p2 leaves: links in place, in a directory the user may not be able to write.
        framework.toFile().setWritable(false);
        try {
            assertThat(BundledTree.directory(bundle, "swtflutter.app", cache())).isEqualTo(bundle);
            assertThat(read(bundle, FRAMEWORK + "Resources/Info.plist")).isEqualTo("plist");
        } finally {
            framework.toFile().setWritable(true);
        }
    }

    @Test
    void aBundleDirectoryWithoutItsLinksGetsThem() throws IOException {
        File bundle = tmp.resolve("plugins/org.eclipse.swt.cocoa.macosx.aarch64_1.0.0").toFile();
        for (Map.Entry<String, String> file : framework().entrySet()) {
            write(bundle, file.getKey(), file.getValue());
        }

        BundledTree.directory(bundle, "swtflutter.app", cache());

        assertThat(read(bundle, FRAMEWORK + "App")).isEqualTo("app-binary");
    }

    @Test
    void aDirectoryWhereALinkGoesIsReplacedByTheLink() throws IOException {
        File bundle = tmp.resolve("bundle").toFile();
        for (Map.Entry<String, String> file : framework().entrySet()) {
            write(bundle, file.getKey(), file.getValue());
        }
        // A copy made by following the link.
        write(bundle, FRAMEWORK + "Resources/Info.plist", "stale-copy");

        BundledTree.directory(bundle, "swtflutter.app", cache());

        assertThat(Files.isSymbolicLink(bundle.toPath().resolve(FRAMEWORK + "Resources"))).isTrue();
        assertThat(read(bundle, FRAMEWORK + "Resources/Info.plist")).isEqualTo("plist");
    }

    // The rename

    @Test
    void aRenameRefusedForAWhileIsRetriedUntilAllowed() throws IOException {
        AtomicInteger attempts = new AtomicInteger();
        BundledTree.moveIntoPlace((from, to) -> {
            if (attempts.incrementAndGet() < 3) {
                throw new AccessDeniedException("partial", "target", "refused");
            }
        }, Paths.get("partial"), Paths.get("target"), WINDOW_THAT_DOES_NOT);

        assertThat(attempts).hasValue(3);
    }

    @Test
    void aRefusalThatNeverLiftsSaysWhatItTried() {
        Path partial = tmp.resolve(".partial-1/runner");
        Path target = tmp.resolve("runner");
        AtomicInteger attempts = new AtomicInteger();

        IOException failed = catchThrowableOfType(() -> BundledTree.moveIntoPlace((from, to) -> {
            attempts.incrementAndGet();
            throw new AccessDeniedException(partial.toString(), target.toString(), "refused");
        }, partial, target, WINDOW_THAT_EXPIRES), IOException.class);

        assertThat(attempts.get()).isGreaterThan(1);
        assertThat(failed).hasMessageContaining(partial.toString())
                .hasMessageContaining(target.toString())
                .hasMessageContaining("attempts")
                .hasCauseInstanceOf(AccessDeniedException.class);
    }

    @Test
    void aRefusalIsNotRetriedOnceAnotherProcessPutTheTreeThere() throws IOException {
        Path target = Files.createDirectory(tmp.resolve("runner"));
        AtomicInteger attempts = new AtomicInteger();

        assertThatThrownBy(() -> BundledTree.moveIntoPlace((from, to) -> {
            attempts.incrementAndGet();
            throw new AccessDeniedException("partial", target.toString(), "refused");
        }, tmp.resolve("partial"), target, WINDOW_THAT_DOES_NOT)).isInstanceOf(AccessDeniedException.class);

        assertThat(attempts).hasValue(1);
    }

    @Test
    void aFailureOtherThanAccessDeniedIsNotRetried() {
        AtomicInteger attempts = new AtomicInteger();

        assertThatThrownBy(() -> BundledTree.moveIntoPlace((from, to) -> {
            attempts.incrementAndGet();
            throw new FileSystemException("partial", "target", "no space left");
        }, Paths.get("partial"), Paths.get("target"), WINDOW_THAT_DOES_NOT))
                .isInstanceOf(FileSystemException.class)
                .hasMessageContaining("no space left");

        assertThat(attempts).hasValue(1);
    }

    @Test
    void aCopyAnotherProcessRenamedFirstIsKept() throws IOException {
        File jar = jar("v1", files("runner/engine.dll", "engine-v1"));
        // Another process lands its complete copy just before this one renames.
        BundledTree.Mover racing = (from, to) -> {
            write(to.toFile(), "engine.dll", "theirs");
            throw new AccessDeniedException(from.toString(), to.toString(), "refused");
        };

        File base = BundledTree.directory(jar, "runner", cache(), racing, WINDOW_THAT_DOES_NOT);

        assertThat(read(base, "runner/engine.dll")).isEqualTo("theirs");
        assertThat(partials(base.toPath())).isEmpty();
    }

    @Test
    void aRenameThatNeverSucceedsFailsTheStartAndLeavesNoPartial() throws IOException {
        File jar = jar("v1", files("runner/engine.dll", "engine-v1"));
        BundledTree.Mover refused = (from, to) -> {
            throw new AccessDeniedException(from.toString(), to.toString(), "refused");
        };

        assertThatThrownBy(() -> BundledTree.directory(jar, "runner", cache(), refused, WINDOW_THAT_EXPIRES))
                .isInstanceOf(IOException.class)
                .hasMessageContaining("attempts");
        Path key = cache().toPath().resolve("b-" + BundledTree.key(jar));
        assertThat(partials(key)).isEmpty();
        assertThat(key.resolve("runner")).doesNotExist();
    }

    private static Map<String, String> files(String... pathsAndContents) {
        Map<String, String> files = new LinkedHashMap<>();
        for (int i = 0; i < pathsAndContents.length; i += 2) {
            files.put(pathsAndContents[i], pathsAndContents[i + 1]);
        }
        return files;
    }

    private File jar(String name, Map<String, String> files) throws IOException {
        File jar = tmp.resolve(name + ".jar").toFile();
        try (JarOutputStream out = new JarOutputStream(Files.newOutputStream(jar.toPath()))) {
            for (Map.Entry<String, String> file : files.entrySet()) {
                out.putNextEntry(new JarEntry(file.getKey()));
                out.write(file.getValue().getBytes(StandardCharsets.UTF_8));
                out.closeEntry();
            }
        }
        return jar;
    }

    private static Stream<Path> partialsStream(Path dir) throws IOException {
        return Files.isDirectory(dir) ? Files.list(dir) : Stream.empty();
    }

    private static java.util.List<Path> partials(Path dir) throws IOException {
        try (Stream<Path> children = partialsStream(dir)) {
            return children.filter(p -> p.getFileName().toString().startsWith(".partial-"))
                    .collect(java.util.stream.Collectors.toList());
        }
    }

    private static void write(File base, String path, String content) throws IOException {
        File file = new File(base, path);
        file.getParentFile().mkdirs();
        try (OutputStream out = Files.newOutputStream(file.toPath())) {
            out.write(content.getBytes(StandardCharsets.UTF_8));
        }
    }

    private static String read(File base, String path) throws IOException {
        return new String(Files.readAllBytes(new File(base, path).toPath()), StandardCharsets.UTF_8);
    }
}
