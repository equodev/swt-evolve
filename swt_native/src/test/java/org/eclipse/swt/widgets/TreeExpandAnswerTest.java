package org.eclipse.swt.widgets;

import org.eclipse.swt.SWT;
import org.junit.jupiter.api.Test;

import dev.equo.swt.SerializeTestBase;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.eclipse.swt.widgets.Mocks.shell;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doAnswer;

/**
 * A client whose Tree has an Expand listener keeps an item closed until it hears the item's expanded
 * state, so an Expand from the client is always answered with it: when the item opens, when it was
 * already open, when it has no children, and when the application's listener throws.
 */
class TreeExpandAnswerTest extends SerializeTestBase {

    private Tree tree;
    private TreeItem parent;

    private void createTree() {
        Shell shell = shell();
        DartDisplay displayImpl = (DartDisplay) shell.getDisplay().getImpl();
        doAnswer(inv -> {
            EventTable table = inv.getArgument(0);
            Event event = inv.getArgument(1);
            if (table != null)
                table.sendEvent(event);
            return null;
        }).when(displayImpl).sendEvent(any(EventTable.class), any(Event.class));
        tree = new Tree(shell, SWT.NONE);
        parent = new TreeItem(tree, SWT.NONE);
        parent.setText("parent");
        new TreeItem(parent, SWT.NONE).setText("child");
        value(parent).clearDirty();
    }

    private static VTreeItem value(TreeItem item) {
        return ((DartTreeItem) item.getImpl()).getValue();
    }

    private static Event onRow(int index) {
        Event event = new Event();
        event.index = index;
        return event;
    }

    private void expandFromClient() {
        TreeHelper.sendExpand((DartTree) tree.getImpl(), onRow(0), true);
    }

    @Test
    void anItemThatOpensIsAnswered() {
        createTree();

        expandFromClient();

        assertThat(parent.getExpanded()).isTrue();
        assertThat(value(parent).changedKeys()).contains(VTreeItem.EXPANDED);
    }

    @Test
    void anItemAlreadyOpenIsAnsweredAgain() {
        createTree();
        parent.setExpanded(true);
        value(parent).clearDirty();

        expandFromClient();

        assertThat(value(parent).changedKeys()).contains(VTreeItem.EXPANDED);
    }

    @Test
    void anItemWithNoChildrenIsAnswered() {
        createTree();
        parent.getItem(0).dispose();
        value(parent).clearDirty();

        expandFromClient();

        assertThat(parent.getExpanded()).isFalse();
        assertThat(value(parent).changedKeys()).contains(VTreeItem.EXPANDED);
    }

    @Test
    void anItemWhoseExpandListenerThrowsIsAnswered() {
        createTree();
        tree.addListener(SWT.Expand, e -> {
            throw new IllegalStateException("listener failed");
        });

        // SWT hands the listener's exception to the Display's runtime exception handler, which rethrows.
        assertThatThrownBy(this::expandFromClient).isInstanceOf(RuntimeException.class);

        assertThat(parent.getExpanded()).isFalse();
        assertThat(value(parent).changedKeys()).contains(VTreeItem.EXPANDED);
    }
}
