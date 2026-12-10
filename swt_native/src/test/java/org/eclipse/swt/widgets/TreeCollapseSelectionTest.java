package org.eclipse.swt.widgets;

import dev.equo.swt.SerializeTestBase;
import org.eclipse.swt.SWT;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.eclipse.swt.widgets.Mocks.shell;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doAnswer;

/**
 * Collapsing an item takes the selection out of its subtree, as GTK does; when nothing is left
 * selected, the collapsed item becomes the selection and a Selection event names it, as on Win32 and
 * GTK. A JFace FilteredTree relies on it: clearing its filter collapses every category, and the viewer
 * learns that the item it had selected is gone.
 */
class TreeCollapseSelectionTest extends SerializeTestBase {

    private Tree tree;
    private TreeItem general;
    private TreeItem folder;
    private TreeItem java;
    private TreeItem sourceFolder;
    private final List<String> events = new ArrayList<>();

    private void createTree(int style) {
        Shell shell = shell();
        DartDisplay displayImpl = (DartDisplay) shell.getDisplay().getImpl();
        // Deliver events to the widget's listeners, like the real display does.
        doAnswer(inv -> {
            EventTable table = inv.getArgument(0);
            Event event = inv.getArgument(1);
            if (table != null)
                table.sendEvent(event);
            return null;
        }).when(displayImpl).sendEvent(any(EventTable.class), any(Event.class));
        tree = new Tree(shell, style);
        general = new TreeItem(tree, SWT.NONE);
        general.setText("General");
        folder = new TreeItem(general, SWT.NONE);
        folder.setText("Folder");
        new TreeItem(general, SWT.NONE).setText("File");
        java = new TreeItem(tree, SWT.NONE);
        java.setText("Java");
        sourceFolder = new TreeItem(java, SWT.NONE);
        sourceFolder.setText("Source Folder");
        general.setExpanded(true);
        java.setExpanded(true);
        tree.addListener(SWT.Selection, e -> events.add("Selection " + ((TreeItem) e.item).getText()));
        tree.addListener(SWT.Collapse, e -> events.add("Collapse " + ((TreeItem) e.item).getText()));
    }

    @Test
    void collapsing_the_parent_of_the_selected_item_selects_the_parent() {
        createTree(SWT.SINGLE);
        tree.setSelection(folder);

        general.setExpanded(false);

        assertThat(tree.getSelection()).containsExactly(general);
        assertThat(events).containsExactly("Selection General");
    }

    @Test
    void collapsing_another_item_leaves_the_selection_alone() {
        createTree(SWT.SINGLE);
        tree.setSelection(folder);

        java.setExpanded(false);

        assertThat(tree.getSelection()).containsExactly(folder);
        assertThat(events).isEmpty();
    }

    @Test
    void collapsing_in_a_multi_tree_keeps_the_items_it_does_not_hide() {
        createTree(SWT.MULTI);
        tree.setSelection(new TreeItem[] {sourceFolder, folder});

        general.setExpanded(false);

        assertThat(tree.getSelection()).containsExactly(sourceFolder);
        assertThat(events).isEmpty();
    }

    @Test
    void collapsing_every_selected_item_out_of_a_multi_tree_selects_the_parent() {
        createTree(SWT.MULTI);
        tree.setSelection(new TreeItem[] {folder, general.getItem(1)});

        general.setExpanded(false);

        assertThat(tree.getSelection()).containsExactly(general);
        assertThat(events).containsExactly("Selection General");
    }

    @Test
    void collapsing_from_the_client_notifies_the_collapse_then_the_selection() {
        createTree(SWT.SINGLE);
        tree.setSelection(folder);
        Event event = new Event();
        event.index = 0;

        TreeHelper.sendExpand((DartTree) tree.getImpl(), event, false);

        assertThat(tree.getSelection()).containsExactly(general);
        assertThat(events).containsExactly("Collapse General", "Selection General");
    }
}
