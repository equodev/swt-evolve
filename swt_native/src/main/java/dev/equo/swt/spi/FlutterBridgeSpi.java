package dev.equo.swt.spi;

import java.util.function.BiConsumer;
import java.util.function.Consumer;
import java.util.function.Function;
import java.util.function.Predicate;
import java.util.function.ToIntFunction;

/**
 * Classloader-shareable holder for the host-integration SPI: the
 * display-created notification plus the web-server-URL lookup.
 *
 * <p>Expressed purely in terms of {@code java.*} types (Object / String /
 * functional interfaces) so it carries <b>no</b> dependency on SWT widgets,
 * {@code WebFlutterServer}, or {@code Serializer}. 
 * <p>The actual {@code Display} instances always originate from the bundle and
 * are carried as {@code Object} across the boundary, so no SWT class identity
 * ever crosses classloaders.
 *
 */
public final class FlutterBridgeSpi {

    private FlutterBridgeSpi() {}

    private static volatile Consumer<Object> displayCreatedListener = d -> {};
    private static volatile Function<Object, String> webServerUrlLookup = d -> null;
    private static volatile ToIntFunction<Object> commPortLookup = d -> -1;
    private static volatile Predicate<String> pageOpener = url -> false;
    private static volatile BiConsumer<String, Throwable> failureListener = (where, failure) -> {};

    public static void registerDisplayCreatedListener(Consumer<Object> listener) {
        if (listener != null) displayCreatedListener = listener;
    }

    public static void notifyDisplayCreated(Object display) {
        if (display != null) displayCreatedListener.accept(display);
    }

    public static void registerWebServerUrlLookup(Function<Object, String> fn) {
        if (fn != null) webServerUrlLookup = fn;
    }

    public static String getWebServerUrl(Object display) {
        return webServerUrlLookup.apply(display);
    }

    public static void registerCommPortLookup(ToIntFunction<Object> fn) {
        if (fn != null) commPortLookup = fn;
    }

    public static int getCommPort(Object display) {
        return display != null ? commPortLookup.applyAsInt(display) : -1;
    }

    /**
     * A host that opens the application's page itself, in place of the system browser. Called on the
     * Display's thread while the Display is being created, so it must hand the opening off and return;
     * {@code true} when it took the page. An opener that takes the page wins over
     * {@code equo.swt.browser=none}.
     */
    public static void registerPageOpener(Predicate<String> opener) {
        if (opener != null) pageOpener = opener;
    }

    public static boolean openPage(String url) {
        return pageOpener.test(url);
    }

    /** A host that keeps its own record of the failures {@link #reportFailure} is given. */
    public static void registerFailureListener(BiConsumer<String, Throwable> listener) {
        if (listener != null) failureListener = listener;
    }

    /**
     * Reports a failure its catcher does not rethrow, so it is never lost: the stack goes to
     * {@code System.err} and to the host's listener.
     *
     * @param where what was being done, for the reader of the log
     */
    public static void reportFailure(String where, Throwable failure) {
        System.err.println("[swt-evolve] " + where + " failed:");
        failure.printStackTrace();
        try {
            failureListener.accept(where, failure);
        } catch (RuntimeException | LinkageError e) {
            e.printStackTrace();
        }
    }
}
