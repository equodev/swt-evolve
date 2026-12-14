package org.eclipse.swt.widgets;

import dev.equo.swt.SerializeTestBase;
import org.eclipse.swt.SWT;
import org.eclipse.swt.events.TreeAdapter;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;

import static org.assertj.core.api.Assertions.assertThat;
import static org.eclipse.swt.widgets.Mocks.shell;

/**
 * The client opens a Tree item on the click only while nothing listens for SWT.Expand; an Expand
 * listener may make the item's children before it opens. Whether one listens travels as
 * VTree.expandListened, sent again whenever a listener comes or goes.
 */
@ExtendWith(Mocks.class)
public class TreeExpandListenedTest extends SerializeTestBase {

    private static Tree tree() {
        Tree tree = new Tree(shell(), SWT.SINGLE);
        new TreeItem(new TreeItem(tree, SWT.NONE), SWT.NONE);
        ((DartTree) tree.getImpl()).getValue().clearDirty();
        return tree;
    }

    private static VTree value(Tree tree) {
        return ((DartTree) tree.getImpl()).getValue();
    }

    @Test
    void anExpandListenerAddedIsSent() {
        Tree tree = tree();
        assertThat(value(tree).getExpandListened()).isFalse();

        tree.addListener(SWT.Expand, e -> {});

        assertThat(value(tree).changedKeys()).contains(VTree.EXPAND_LISTENED);
        assertThat(value(tree).getExpandListened()).isTrue();
    }

    @Test
    void aTreeListenerAsJFaceAddsItIsSent() {
        Tree tree = tree();

        tree.addTreeListener(new TreeAdapter() {});

        assertThat(value(tree).changedKeys()).contains(VTree.EXPAND_LISTENED);
        assertThat(value(tree).getExpandListened()).isTrue();
    }

    @Test
    void anExpandListenerRemovedIsSent() {
        Tree tree = tree();
        Listener listener = e -> {};
        tree.addListener(SWT.Expand, listener);
        value(tree).clearDirty();

        tree.removeListener(SWT.Expand, listener);

        assertThat(value(tree).changedKeys()).contains(VTree.EXPAND_LISTENED);
        assertThat(value(tree).getExpandListened()).isFalse();
    }

    @Test
    void anotherListenerDoesNotNameIt() {
        Tree tree = tree();

        tree.addListener(SWT.Collapse, e -> {});
        tree.addListener(SWT.Selection, e -> {});

        assertThat(value(tree).changedKeys()).doesNotContain(VTree.EXPAND_LISTENED);
    }
}
