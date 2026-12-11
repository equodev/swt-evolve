package org.eclipse.swt.custom;

import dev.equo.swt.Config;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.custom.E4ModelFixture.Perspective;
import org.eclipse.swt.custom.E4ModelFixture.Placeholder;
import org.eclipse.swt.custom.E4ModelFixture.Stack;
import org.eclipse.swt.custom.E4ModelFixture.UiElement;
import org.eclipse.swt.graphics.Rectangle;
import org.eclipse.swt.widgets.Event;
import org.eclipse.swt.widgets.Mocks;
import org.eclipse.swt.widgets.Shell;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.when;

/**
 * A view whose perspective also holds a hidden placeholder for it (the Plug-in Development
 * perspective's Project Explorer) keeps one placeholder once dragged: e4 activates the first one in
 * model order after a drop, and the hidden twin would take the view's content back.
 */
@ExtendWith(Mocks.class)
class ViewPlaceholdersTest {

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
    }

    @AfterEach
    void tearDown() {
        FlutterBridge.set(null);
    }

    @Test
    @DisplayName("dragging a view drops its hidden twin placeholders and keeps everything else")
    void dropsHiddenTwins() {
        Object view = new Object();
        Object otherView = new Object();
        Placeholder shown = placeholder(view, true);
        Placeholder twin = placeholder(view, false);
        Placeholder otherHidden = placeholder(otherView, false);
        Stack stack = stackOf(shown, twin, otherHidden);
        Placeholder twinElsewhere = placeholder(view, false);
        Stack bottom = stackOf(twinElsewhere);
        perspectiveOf(stack, bottom);

        CTabFolder folder = folderShowing(shown);
        dragDetectOnFirstTab(folder);

        assertThat(stack.children).containsExactly(shown, otherHidden);
        assertThat(bottom.children).isEmpty();
    }

    @Test
    @DisplayName("a view's shown placeholders in other stacks stay")
    void keepsShownPlaceholders() {
        Object view = new Object();
        Placeholder shown = placeholder(view, true);
        Placeholder alsoShown = placeholder(view, true);
        Stack stack = stackOf(shown);
        Stack other = stackOf(alsoShown);
        perspectiveOf(stack, other);

        dragDetectOnFirstTab(folderShowing(shown));

        assertThat(other.children).containsExactly(alsoShown);
    }

    private static Placeholder placeholder(Object ref, boolean rendered) {
        Placeholder ph = new Placeholder();
        ph.ref = ref;
        ph.toBeRendered = rendered;
        return ph;
    }

    private static Stack stackOf(UiElement... children) {
        Stack stack = new Stack();
        for (UiElement child : children) {
            child.parent = stack;
            stack.children.add(child);
        }
        return stack;
    }

    private static void perspectiveOf(UiElement... children) {
        Perspective perspective = new Perspective();
        for (UiElement child : children) {
            child.parent = perspective;
            perspective.children.add(child);
        }
    }

    private static CTabFolder folderShowing(Object element) {
        Shell shell = Mocks.shell();
        when(shell.getDisplay().getBounds()).thenReturn(new Rectangle(0, 0, 1920, 1080));
        CTabFolder folder = new CTabFolder(shell, SWT.NONE);
        folder.setBounds(0, 0, 300, 200);
        CTabItem item = new CTabItem(folder, SWT.NONE);
        item.setText("Project Explorer");
        item.setData(ViewRails.MODEL_ELEMENT, element);
        return folder;
    }

    private static void dragDetectOnFirstTab(CTabFolder folder) {
        Event drag = new Event();
        drag.type = SWT.DragDetect;
        drag.x = 10;
        drag.y = folder.getTabHeight() / 2;
        ((DartCTabFolder) folder.getImpl()).onDragDetect(drag);
    }
}
