package dev.equo.swt;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.io.File;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.jar.JarEntry;
import java.util.jar.JarOutputStream;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

class FlutterLibraryLoaderTest {

    @Test
    void firstBundleBaseDir_returnsFirstNonNull() {
        String base = FlutterLibraryLoader.firstBundleBaseDir(List.of(
            () -> "/home/u/.equo/ewt",
            () -> "/ignored"));
        assertThat(base).isEqualTo("/home/u/.equo/ewt");
    }

    @Test
    void firstBundleBaseDir_skipsNullAndBlank() {
        String base = FlutterLibraryLoader.firstBundleBaseDir(List.of(
            () -> null,
            () -> "   ",
            () -> "/home/u/.equo/ewt"));
        assertThat(base).isEqualTo("/home/u/.equo/ewt");
    }

    @Test
    void firstBundleBaseDir_returnsNullWhenNoneProvide() {
        String base = FlutterLibraryLoader.firstBundleBaseDir(List.of(
            () -> null,
            () -> ""));
        assertThat(base).isNull();
    }

    @Test
    void firstBundleBaseDir_returnsNullOnEmpty() {
        assertThat(FlutterLibraryLoader.firstBundleBaseDir(List.of())).isNull();
    }

    @Test
    void firstBundleBaseDir_asksNoProviderAfterTheOneThatAnswers() {
        String base = FlutterLibraryLoader.firstBundleBaseDir(List.of(
            () -> "/home/u/.equo/ewt",
            () -> { throw new AssertionError("a second app was extracted"); }));
        assertThat(base).isEqualTo("/home/u/.equo/ewt");
    }

    @TempDir
    Path tmp;

    @Test
    void bundledDirectory_extractsFromAJar() throws IOException {
        File jar = jar("v1", Map.of("runner/engine.dll", "engine-v1"));
        File base = tmp.resolve("lib").toFile();

        File dir = FlutterLibraryLoader.bundledDirectory(jar, "runner", base);

        assertThat(read(dir, "runner/engine.dll")).isEqualTo("engine-v1");
    }

    @Test
    void bundledDirectory_explodedBundleLoadsInPlace() throws IOException {
        File bundle = tmp.resolve("plugins/org.eclipse.swt.cocoa.macosx.aarch64_1.0.0").toFile();
        write(bundle, "swtflutter.app/Contents/libflutter_bridge.dylib", "bridge");

        assertThat(FlutterLibraryLoader.bundledDirectory(bundle, "swtflutter.app", tmp.resolve("lib").toFile())).isEqualTo(bundle);
    }

    @Test
    void bundledDirectory_explodedBundleWithoutTheDirectoryFails() throws IOException {
        File bundle = tmp.resolve("bundle").toFile();
        write(bundle, "other/file", "x");

        assertThatThrownBy(() -> FlutterLibraryLoader.bundledDirectory(bundle, "runner", tmp.resolve("lib").toFile()))
            .isInstanceOf(IOException.class)
            .hasMessageContaining("runner");
    }

    @Test
    void bundledDirectory_jarWithoutTheDirectoryFails() throws IOException {
        File jar = jar("lean", Map.of("other/x", "x"));

        assertThatThrownBy(() -> FlutterLibraryLoader.bundledDirectory(jar, "runner", tmp.resolve("lib").toFile()))
            .isInstanceOf(IOException.class)
            .hasMessageContaining("runner");
    }

    private File jar(String name, Map<String, String> files) throws IOException {
        File jar = tmp.resolve(name + ".jar").toFile();
        try (JarOutputStream out = new JarOutputStream(Files.newOutputStream(jar.toPath()))) {
            for (Map.Entry<String, String> file : new LinkedHashMap<>(files).entrySet()) {
                out.putNextEntry(new JarEntry(file.getKey()));
                out.write(file.getValue().getBytes(StandardCharsets.UTF_8));
                out.closeEntry();
            }
        }
        return jar;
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
