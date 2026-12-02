package dev.equo.swt;

/**
 * Flutter's software renderer on Linux: Skia on the CPU, presented without GL. On a software GL
 * stack, Skia on GL would rasterize every frame in the GL emulator and then draw it again through
 * GDK's GL. The engine refuses the software renderer with Impeller, so it always runs on Skia.
 *
 * <p>Only the Linux runner exports the native, so it is reached only on Linux.
 */
final class LinuxRenderer {

    /**
     * {@code -Ddev.equo.swt.softwareRenderer=true|false} forces the software renderer on or off on
     * Linux; on also turns Impeller off, whatever {@link FlutterNative#IMPELLER_PROPERTY} says.
     */
    static final String PROPERTY = "dev.equo.swt.softwareRenderer";

    private LinuxRenderer() {
    }

    /** The {@code -D} choice on Linux: true or false when set there, null otherwise. */
    static Boolean forced(boolean linux) {
        return linux ? FlutterNative.flag(PROPERTY) : null;
    }

    /** Whether the Linux engines render with the software renderer, given the Impeller choice. */
    static boolean enabled(boolean linux, boolean impeller) {
        Boolean forced = forced(linux);
        return decide(linux, forced != null ? forced : linux && SoftwareGl.present(), impeller);
    }

    /** Pure policy (package-private for the unit test): Linux, a software GL stack, and Skia. */
    static boolean decide(boolean linux, boolean softwareGl, boolean impeller) {
        return linux && softwareGl && !impeller;
    }

    /** Selects the software renderer for every engine started afterwards, once per process. */
    static void use() {
        Selected.once();
    }

    private static final class Selected {
        static {
            Select("software");
        }

        static void once() {
        }
    }

    /**
     * Sets {@code FLUTTER_LINUX_RENDERER}, which the engine reads when it starts, unless the
     * environment already has it. A null renderer changes nothing.
     */
    private static native void Select(String renderer);
}
