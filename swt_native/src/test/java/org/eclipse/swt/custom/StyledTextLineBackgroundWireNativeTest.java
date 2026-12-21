package org.eclipse.swt.custom;

import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Color;
import org.eclipse.swt.widgets.DartMocks;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Mocks;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import java.util.LinkedHashMap;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.entry;

/**
 * A LineBackgroundListener that colours one line, as an editor's current-line highlight does, sends
 * that line's attributes and none for the lines it leaves alone.
 */
@Tag("native-unit")
public class StyledTextLineBackgroundWireNativeTest {

    private Display display;

    @BeforeEach
    void setUp() {
        FlutterBridge.set(new RecordingBridge());
        display = DartMocks.dartDisplay();
    }

    @AfterEach
    void tearDown() {
        FlutterBridge.set(null);
    }

    @Test
    void onlyTheLineTheListenerColoursIsSent() {
        StyledText text = new StyledText(DartMocks.dartShell(display), SWT.MULTI);
        text.setText("one\ntwo\nthree\nfour");
        Color highlight = new Color(display, 230, 230, 255);
        text.addLineBackgroundListener(e -> {
            if (e.lineOffset == 0) e.lineBackground = highlight;
        });

        StyledTextRenderer renderer = ((DartStyledText) text.getImpl()).renderer;
        VStyledTextRenderer.VLineInfo[] lines;
        try (Mocks.Delivery delivery = Mocks.deliverEvents(display)) {
            lines = StyledTextHelper.wireLines((DartStyledTextRenderer) renderer.getImpl());
        }

        assertThat(lines).hasSize(4);
        assertThat(lines[0]).isNotNull();
        assertThat(lines[1]).isNull();
        assertThat(lines[2]).isNull();
        assertThat(lines[3]).isNull();
    }

    /**
     * Native asks the listener from the paint; here the render side draws the lines, so the listener
     * is asked when they go to it, about each line the text shows, with the line's offset and text.
     */
    @Test
    void eachLineOnScreenIsAskedAboutWhenTheLinesGoToTheClient() {
        StyledText text = shownText();
        Map<Integer, String> asked = new LinkedHashMap<>();
        text.addLineBackgroundListener(e -> asked.put(e.lineOffset, e.lineText));

        try (Mocks.Delivery delivery = Mocks.deliverEvents(display)) {
            FlutterBridge.update();
        }

        assertThat(asked).containsExactly(entry(0, "one"), entry(4, "two"), entry(8, "three"));
    }

    /** Nothing goes to a client that has not connected, so the listener is not asked until one does. */
    @Test
    void theListenerWaitsForAClientTheLinesCanGoTo() {
        RecordingBridge bridge = RecordingBridge.awaitingClient();
        FlutterBridge.set(bridge);
        StyledText text = shownText();
        Map<Integer, String> asked = new LinkedHashMap<>();
        text.addLineBackgroundListener(e -> asked.put(e.lineOffset, e.lineText));

        try (Mocks.Delivery delivery = Mocks.deliverEvents(display)) {
            FlutterBridge.update();
            assertThat(asked).as("asked before a client connected").isEmpty();

            bridge.clientConnects();
            FlutterBridge.update();
        }

        assertThat(asked).containsKeys(0, 4, 8);
    }

    /** Three lines on screen, already delivered once, as a text an editor shows before the listener comes. */
    private StyledText shownText() {
        StyledText text = new StyledText(DartMocks.dartShell(display), SWT.MULTI);
        text.setText("one\ntwo\nthree");
        // The Resize has to reach the text for it to know how many lines it shows.
        try (Mocks.Delivery delivery = Mocks.deliverEvents(display)) {
            text.setSize(200, 300);
        }
        // Delivered with its parent: the next flush describes the text in a record of its own.
        text.setData("dev.equo.swt.new", false);
        return text;
    }

    /** The listener answers on the wire, so lines already sent are sent again when it comes or goes. */
    @Test
    void aListenerAddedOrRemovedAfterTheLinesWereSentSendsThemAgain() {
        StyledText text = new StyledText(DartMocks.dartShell(display), SWT.MULTI);
        text.setText("one\ntwo");
        VStyledText value = ((DartStyledText) text.getImpl()).getValue();
        value.clearDirty();
        LineBackgroundListener listener = e -> {
        };

        text.addLineBackgroundListener(listener);
        assertThat(value.changedNames()).contains("renderer");

        value.clearDirty();
        text.removeLineBackgroundListener(listener);
        assertThat(value.changedNames()).contains("renderer");
    }
}
