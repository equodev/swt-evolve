package dev.equo.swt;

import org.junit.jupiter.api.Assumptions;

/** The desktop runner of this OS, for the tests that call its native methods. */
final class NativeRunner {

    private NativeRunner() {
    }

    /** Loads the runner, or aborts the test where none was built. */
    static void loadOrAbort() {
        try {
            FlutterLibraryLoader.initialize();
        } catch (FlutterLibraryLoader.LibraryLoaderException e) {
            Assumptions.abort("no runner built here: " + e.getMessage());
        }
    }
}
