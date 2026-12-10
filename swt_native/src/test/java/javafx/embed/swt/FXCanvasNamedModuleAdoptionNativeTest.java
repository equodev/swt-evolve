package javafx.embed.swt;

import javafx.application.Platform;
import javafx.scene.Group;
import javafx.scene.Scene;
import javafx.scene.shape.Rectangle;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.DisabledOnOs;
import org.junit.jupiter.api.condition.EnabledOnOs;
import org.junit.jupiter.api.condition.OS;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * The SWT thread becomes JavaFX's application thread when the host loads JavaFX as a named module.
 *
 * <p>A host that loads JavaFX into a module layer keeps its internal packages closed, so everything
 * the adoption reads by reflection has to be opened to this bundle first. The sibling tests load
 * JavaFX from the classpath, where nothing is closed; this one starts a JVM with JavaFX on the
 * module path, adopts its main thread the way {@code setScene} does (no {@code Display} or canvas
 * is built) and makes the calls a host makes from an SWT listener.</p>
 */
@Tag("native-unit")
// Windows runs JavaFX on its own Glass backend, where the SWT thread is not adopted by design.
@EnabledOnOs({ OS.LINUX, OS.MAC })
// OpenJFX 21 publishes no linux-aarch64 jars, so that host only gets x64 JavaFX natives.
@DisabledOnOs(value = OS.LINUX, architectures = "aarch64")
public class FXCanvasNamedModuleAdoptionNativeTest {

    private static final long CHILD_TIMEOUT_SECONDS = 60;

    @Test
    void snapshotFromTheSwtThreadWorksWithJavaFxOnTheModulePath() throws Exception {
        List<String> modulePath = new ArrayList<>();
        List<String> classPath = new ArrayList<>();
        String monocle = null;
        for (String entry : System.getProperty("java.class.path").split(File.pathSeparator)) {
            String name = new File(entry).getName();
            if (name.startsWith("openjfx-monocle")) {
                monocle = entry;
            } else if (name.startsWith("javafx-")) {
                modulePath.add(entry);
            } else {
                classPath.add(entry);
            }
        }
        assertThat(monocle).as("Monocle jar on the test classpath").isNotNull();
        assertThat(modulePath).as("JavaFX jars on the test classpath").isNotEmpty();

        List<String> command = new ArrayList<>();
        command.add(new File(System.getProperty("java.home"), "bin/java").getPath());
        if (OS.MAC.isCurrentOs()) {
            command.add("-XstartOnFirstThread");
        }
        command.add("--module-path");
        command.add(String.join(File.pathSeparator, modulePath));
        // A product carries Monocle inside its javafx.graphics module.
        command.add("--patch-module");
        command.add("javafx.graphics=" + monocle);
        command.add("--add-modules");
        command.add("javafx.controls");
        command.add("--add-opens=java.base/java.lang=ALL-UNNAMED");
        command.add("-Ddev.equo.swt.loadLibrary=false");
        command.add("-cp");
        command.add(String.join(File.pathSeparator, classPath));
        command.add(FXCanvasNamedModuleAdoptionNativeTest.class.getName());

        String output = run(command);

        assertThat(output)
                .contains("toolkit-started=true")
                .contains("javafx-named-module=true")
                .contains("adopted=true")
                .contains("snapshot=ok")
                .contains("run-later=ok");
    }

    private static String run(List<String> command) throws Exception {
        Path log = Files.createTempFile("fxcanvas-named-module", ".log");
        try {
            Process child = new ProcessBuilder(command).redirectErrorStream(true).redirectOutput(log.toFile()).start();
            if (!child.waitFor(CHILD_TIMEOUT_SECONDS, TimeUnit.SECONDS)) {
                child.destroyForcibly().waitFor();
                throw new AssertionError("the child JVM did not exit within " + CHILD_TIMEOUT_SECONDS
                        + " s; its output: " + new String(Files.readAllBytes(log), StandardCharsets.UTF_8));
            }
            String output = new String(Files.readAllBytes(log), StandardCharsets.UTF_8);
            assertThat(child.exitValue()).as("child exit code, output: %s", output).isZero();
            return output;
        } finally {
            Files.deleteIfExists(log);
        }
    }

    /** The host side, run in the child JVM: the calling thread stands in for the SWT thread. */
    public static void main(String[] args) {
        int exit = 0;
        try {
            host();
        } catch (Throwable t) {
            t.printStackTrace(System.out);
            exit = 1;
        }
        // The parked JavaFX thread is not a daemon: without an explicit exit the child never ends.
        System.exit(exit);
    }

    private static void host() throws Exception {
        System.setProperty("glass.platform", "Monocle");
        System.setProperty("monocle.platform", "Headless");
        System.setProperty("prism.order", "sw");
        System.setProperty("prism.vsync", "false");
        Platform.setImplicitExit(false);
        CountDownLatch up = new CountDownLatch(1);
        Platform.startup(up::countDown);
        System.out.println("toolkit-started=" + up.await(20, TimeUnit.SECONDS));
        System.out.println("javafx-named-module=" + Platform.class.getModule().isNamed());

        System.out.println("adopted=" + FXCanvas.adoptSwtThreadAsFxUserThread());

        Group root = new Group(new Rectangle(20, 20));
        new Scene(root, 40, 30);
        try {
            root.snapshot(null, null);
            System.out.println("snapshot=ok");
        } catch (Throwable t) {
            System.out.println("snapshot=" + t);
        }

        CountDownLatch ran = new CountDownLatch(1);
        Platform.runLater(ran::countDown);
        long deadline = System.currentTimeMillis() + 2000;
        while (ran.getCount() > 0 && System.currentTimeMillis() < deadline) {
            FXCanvas.drainFxRunnables();
            Thread.sleep(5);
        }
        System.out.println("run-later=" + (ran.getCount() == 0 ? "ok" : "starved"));

        FXCanvas.releaseSwtThreadAdoption();
    }
}
