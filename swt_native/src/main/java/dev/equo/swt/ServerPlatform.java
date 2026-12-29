package dev.equo.swt;

/**
 * The platform of the machine the application runs on, named as {@code SWT.getPlatform()} names
 * platforms ({@code win32}, {@code gtk}, {@code cocoa}). On the web platform it is what
 * {@code SWT.getPlatform()} answers, for every session, whatever OS the user's browser runs on.
 */
public final class ServerPlatform {

    private ServerPlatform() {
    }

    public static String get() {
        return of(System.getProperty("os.name", ""));
    }

    /** The platform of a JVM whose {@code os.name} is {@code osName}. */
    public static String of(String osName) {
        String os = osName.toLowerCase(java.util.Locale.ROOT);
        if (os.contains("win"))
            return "win32";
        if (os.contains("mac"))
            return "cocoa";
        return "gtk";
    }
}
