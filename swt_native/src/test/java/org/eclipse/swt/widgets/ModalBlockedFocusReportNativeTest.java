package org.eclipse.swt.widgets;

import dev.equo.swt.FlutterBridge;
import org.eclipse.swt.SWT;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.eclipse.swt.widgets.RecordingDisplayBridge.drainEventLoop;

/**
 * A client focus report can cross the opening of a shell: it names a control of the window under
 * it, which a closing menu gave the focus back to. Natively that control kept the focus under the
 * menu and lost it to the new shell, and a window a modal shell blocks takes no focus at all, so the
 * report moves no focus and sends no {@code SWT.Activate}.
 */
@Tag("native-unit")
class ModalBlockedFocusReportNativeTest {

    private Display display;

    @AfterEach
    void tearDown() {
        if (display != null && !display.isDisposed()) display.dispose();
        FlutterBridge.set(null);
    }

    @Test
    @DisplayName("a focus report for a control under a modal shell activates nothing and moves no focus")
    void aReportForABlockedControlIsDropped() {
        RecordingDisplayBridge.install(RecordingDisplayBridge::new);
        display = Display.getCurrent();
        Shell window = new Shell(display, SWT.SHELL_TRIM);
        window.setBounds(0, 0, 400, 300);
        Composite part = new Composite(window, SWT.NONE);
        part.setBounds(0, 0, 400, 300);
        Tree tree = new Tree(part, SWT.BORDER);
        tree.setBounds(0, 0, 200, 200);
        window.open();
        Shell dialog = new Shell(window, SWT.DIALOG_TRIM | SWT.APPLICATION_MODAL);
        dialog.setBounds(50, 50, 200, 100);
        Text field = new Text(dialog, SWT.BORDER);
        field.setBounds(10, 10, 100, 24);
        dialog.open();
        drainEventLoop(display);
        assertThat(display.getFocusControl()).as("the dialog's field holds the focus").isSameAs(field);
        List<String> events = new ArrayList<>();
        part.addListener(SWT.Activate, e -> events.add("part Activate"));
        tree.addListener(SWT.FocusIn, e -> events.add("tree FocusIn"));

        ControlHelper.clientFocusIn((DartControl) tree.getImpl());
        drainEventLoop(display);

        assertThat(events).isEmpty();
        assertThat(display.getFocusControl()).isSameAs(field);
    }

    @Test
    @DisplayName("the focus a closing menu gives back after a modeless shell took it activates nothing")
    void aMenuGivingBackAFocusThatMovedOnIsDropped() {
        RecordingDisplayBridge.install(RecordingDisplayBridge::new);
        display = Display.getCurrent();
        Shell window = new Shell(display, SWT.SHELL_TRIM);
        window.setBounds(0, 0, 400, 300);
        Composite part = new Composite(window, SWT.NONE);
        part.setBounds(0, 0, 400, 300);
        Tree tree = new Tree(part, SWT.BORDER);
        tree.setBounds(0, 0, 200, 200);
        window.open();
        tree.setFocus();
        drainEventLoop(display);
        Menu menu = new Menu(window, SWT.POP_UP);
        new MenuItem(menu, SWT.PUSH).setText("Open");
        menu.setVisible(true);
        drainEventLoop(display);
        DisplayBridge bridge = (DisplayBridge) ((DartControl) tree.getImpl()).getBridge();
        // The client's focus leaves the tree for the open menu.
        bridge.clearFocus((DartControl) tree.getImpl());
        assertThat(display.getFocusControl()).as("the tree keeps the focus under the menu").isSameAs(tree);
        menu.setVisible(false);
        Shell palette = new Shell(window, SWT.DIALOG_TRIM | SWT.MODELESS);
        palette.setBounds(50, 50, 200, 100);
        Text field = new Text(palette, SWT.BORDER);
        field.setBounds(10, 10, 100, 24);
        palette.open();
        drainEventLoop(display);
        assertThat(display.getFocusControl()).as("the palette's field holds the focus").isSameAs(field);
        List<String> events = new ArrayList<>();
        part.addListener(SWT.Activate, e -> events.add("part Activate"));
        tree.addListener(SWT.FocusIn, e -> events.add("tree FocusIn"));

        // The menu, closed, gives the client's focus back to the tree.
        ControlHelper.clientFocusIn((DartControl) tree.getImpl());
        drainEventLoop(display);

        assertThat(events).isEmpty();
        assertThat(display.getFocusControl()).isSameAs(field);

        // The client follows the focus back to the field; a later report for the tree is the user's own move.
        ControlHelper.clientFocusIn((DartControl) field.getImpl());
        ControlHelper.clientFocusIn((DartControl) tree.getImpl());
        drainEventLoop(display);

        assertThat(display.getFocusControl()).isSameAs(tree);
    }

    @Test
    @DisplayName("once the modal shell is closed the same report is taken")
    void aReportAfterTheModalShellClosedIsTaken() {
        RecordingDisplayBridge.install(RecordingDisplayBridge::new);
        display = Display.getCurrent();
        Shell window = new Shell(display, SWT.SHELL_TRIM);
        window.setBounds(0, 0, 400, 300);
        Composite part = new Composite(window, SWT.NONE);
        part.setBounds(0, 0, 400, 300);
        Tree tree = new Tree(part, SWT.BORDER);
        tree.setBounds(0, 0, 200, 200);
        Button other = new Button(window, SWT.PUSH);
        other.setBounds(0, 210, 80, 24);
        window.open();
        other.setFocus();
        Shell dialog = new Shell(window, SWT.DIALOG_TRIM | SWT.APPLICATION_MODAL);
        dialog.setBounds(50, 50, 200, 100);
        new Text(dialog, SWT.BORDER).setBounds(10, 10, 100, 24);
        dialog.open();
        drainEventLoop(display);
        dialog.dispose();
        drainEventLoop(display);
        List<String> events = new ArrayList<>();
        part.addListener(SWT.Activate, e -> events.add("part Activate"));

        ControlHelper.clientFocusIn((DartControl) tree.getImpl());
        drainEventLoop(display);

        assertThat(display.getFocusControl()).isSameAs(tree);
    }
}
