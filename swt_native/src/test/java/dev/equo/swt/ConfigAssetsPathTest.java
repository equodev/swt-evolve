package dev.equo.swt;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.io.File;
import java.nio.file.Files;
import java.nio.file.Path;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * A relative {@code swt.evolve.assets_path} names a folder that ships with the application, so it is
 * found beside the launcher's ini wherever the application was unpacked, not in the folder the
 * process happened to start in (a macOS application opened from the Finder starts in {@code /}).
 */
class ConfigAssetsPathTest {

    private static final String[] KEYS = {"swt.evolve.assets_path", "eclipse.home.location"};
    private final String[] saved = {System.getProperty(KEYS[0]), System.getProperty(KEYS[1])};

    @AfterEach
    void restore() {
        for (int i = 0; i < KEYS.length; i++) {
            if (saved[i] == null) System.clearProperty(KEYS[i]);
            else System.setProperty(KEYS[i], saved[i]);
        }
        Config.setConfigFlags(null);
    }

    private static String assetsPath(String assetsPath, String home) {
        if (home == null) System.clearProperty(KEYS[1]);
        else System.setProperty(KEYS[1], home);
        System.setProperty(KEYS[0], assetsPath);
        Config.setConfigFlags(null);
        return Config.getConfigFlags().assets_path;
    }

    @Test
    void a_relative_path_is_found_beside_the_launchers_ini(@TempDir Path home) throws Exception {
        Path icons = Files.createDirectory(home.resolve("evolve-icons"));

        assertThat(assetsPath("evolve-icons", home.toUri().toString())).isEqualTo(icons.toString());
    }

    @Test
    void a_relative_path_with_no_such_folder_there_is_kept(@TempDir Path home) {
        assertThat(assetsPath("evolve-icons", home.toUri().toString())).isEqualTo("evolve-icons");
    }

    @Test
    void outside_an_eclipse_application_a_relative_path_is_kept() {
        assertThat(assetsPath("evolve-icons", null)).isEqualTo("evolve-icons");
    }

    @Test
    void an_absolute_path_is_kept(@TempDir Path home) {
        String absolute = new File("/client/icons").getAbsolutePath();

        assertThat(assetsPath(absolute, home.toUri().toString())).isEqualTo(absolute);
    }
}
