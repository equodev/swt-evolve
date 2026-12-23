package dev.equo.swt;

import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.DisplayHelper;
import org.eclipse.swt.widgets.Listener;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

/** {@link DisplayHelper#hasFilter} answers for the filters the application added to the Display. */
class DisplayHasFilterTest {

    private Display display;

    @BeforeAll
    static void useEquo() {
        Config.forceEquo();
    }

    @AfterAll
    static void reset() {
        Config.defaultToEclipse();
    }

    @BeforeEach
    void setUp() {
        FlutterBridge.set(new RecordingBridge());
        display = new Display();
    }

    @AfterEach
    void tearDown() {
        if (display != null && !display.isDisposed()) display.dispose();
        FlutterBridge.set(null);
    }

    @Test
    void aDisplayWithNoFilterHasNone() {
        assertThat(DisplayHelper.hasFilter(display, SWT.KeyDown)).isFalse();
    }

    @Test
    void aFilterCountsForItsOwnEventTypeOnly() {
        display.addFilter(SWT.KeyDown, e -> { });

        assertThat(DisplayHelper.hasFilter(display, SWT.KeyDown)).isTrue();
        assertThat(DisplayHelper.hasFilter(display, SWT.Traverse)).isFalse();
    }

    @Test
    void aListenerOnTheDisplayIsNotAFilter() {
        display.addListener(SWT.KeyDown, e -> { });

        assertThat(DisplayHelper.hasFilter(display, SWT.KeyDown)).isFalse();
    }

    @Test
    void aRemovedFilterNoLongerCounts() {
        Listener filter = e -> { };
        display.addFilter(SWT.KeyDown, filter);
        display.removeFilter(SWT.KeyDown, filter);

        assertThat(DisplayHelper.hasFilter(display, SWT.KeyDown)).isFalse();
    }
}
