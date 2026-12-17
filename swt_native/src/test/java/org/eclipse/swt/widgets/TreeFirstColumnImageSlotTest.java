package org.eclipse.swt.widgets;

import dev.equo.swt.Config;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Image;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;

import java.util.ArrayList;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Once an item of a Tree has had an image in the first column, every item keeps that icon slot, as
 * Win32 and GTK do: an item without an image starts its text where the items with one do at its
 * level. Other columns keep the slot only where the item has an image, and a tree that empties drops
 * the slot, as Win32 does. The Flutter side of the same layout is pinned by
 * tree_first_column_image_slot_test.dart.
 */
@ExtendWith(Mocks.class)
class TreeFirstColumnImageSlotTest {

    private final List<Image> images = new ArrayList<>();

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
        images.forEach(Image::dispose);
        FlutterBridge.set(null);
    }

    private Image image(Tree tree) {
        Image image = new Image(tree.getDisplay(), 16, 16);
        images.add(image);
        return image;
    }

    private static Tree tree(int columns) {
        Tree tree = new Tree(Mocks.shell(), SWT.NONE);
        tree.setBounds(0, 0, 300, 200);
        for (int i = 0; i < columns; i++) new TreeColumn(tree, SWT.NONE).setWidth(120);
        return tree;
    }

    private static TreeItem item(Tree tree, String text) {
        TreeItem item = new TreeItem(tree, SWT.NONE);
        item.setText(text);
        return item;
    }

    @Test
    void anItemWithoutAnImageStartsItsTextAfterTheSlotInATreeWithoutColumns() {
        Tree tree = tree(0);
        TreeItem withImage = item(tree, "src");
        withImage.setImage(image(tree));
        TreeItem added = item(tree, "README");

        assertThat(added.getTextBounds(0).x).isEqualTo(withImage.getTextBounds(0).x);
        assertThat(added.getImageBounds(0).width).isEqualTo(withImage.getImageBounds(0).width);
    }

    @Test
    void anItemWithoutAnImageStartsItsTextAfterTheSlotInTheFirstColumn() {
        Tree tree = tree(2);
        TreeItem plain = item(tree, "README");
        TreeItem withImage = item(tree, "src");
        withImage.setImage(image(tree));

        assertThat(plain.getTextBounds(0).x).isEqualTo(withImage.getTextBounds(0).x);
    }

    @Test
    void aChildWithoutAnImageKeepsTheSlotOfAnImageSetOnAnotherLevel() {
        Tree tree = tree(0);
        TreeItem root = item(tree, "src");
        TreeItem child = new TreeItem(root, SWT.NONE);
        child.setText("Main.java");
        TreeItem sibling = new TreeItem(root, SWT.NONE);
        sibling.setText("Util.java");
        root.setExpanded(true);
        child.setImage(image(tree));

        assertThat(sibling.getTextBounds(0).x).isEqualTo(child.getTextBounds(0).x);
        assertThat(root.getImageBounds(0).width).isEqualTo(child.getImageBounds(0).width);
    }

    @Test
    void theSlotStaysOnceTheImageIsRemoved() {
        Tree tree = tree(0);
        TreeItem item = item(tree, "src");
        int before = item.getTextBounds(0).x;
        item.setImage(image(tree));
        int withImage = item.getTextBounds(0).x;
        item.setImage((Image) null);

        assertThat(withImage).isGreaterThan(before);
        assertThat(item.getTextBounds(0).x).isEqualTo(withImage);
    }

    @Test
    void anotherColumnKeepsNoSlotForAnItemWithoutAnImageThere() {
        Tree tree = tree(2);
        TreeItem plain = item(tree, "a");
        plain.setText(1, "b");
        TreeItem withImage = item(tree, "c");
        withImage.setText(1, "d");
        withImage.setImage(1, image(tree));

        assertThat(plain.getTextBounds(1).x).isLessThan(withImage.getTextBounds(1).x);
        assertThat(plain.getTextBounds(0).x).isEqualTo(withImage.getTextBounds(0).x);
    }

    @Test
    void aTreeThatNeverHadAFirstColumnImageKeepsNoSlot() {
        Tree tree = tree(0);
        TreeItem item = item(tree, "README");

        assertThat(item.getImageBounds(0).width).isZero();
    }

    @Test
    void aTreeThatEmptiesThroughRemoveAllDropsTheSlot() {
        Tree tree = tree(0);
        item(tree, "src").setImage(image(tree));
        tree.removeAll();
        TreeItem added = item(tree, "README");

        assertThat(added.getImageBounds(0).width).isZero();
    }

    @Test
    void aTreeThatEmptiesThroughSetItemCountDropsTheSlot() {
        Tree tree = tree(0);
        item(tree, "src").setImage(image(tree));
        tree.setItemCount(0);
        TreeItem added = item(tree, "README");

        assertThat(added.getImageBounds(0).width).isZero();
    }

    @Test
    void aTreeThatShrinksButKeepsItemsKeepsTheSlot() {
        Tree tree = tree(0);
        item(tree, "src").setImage(image(tree));
        item(tree, "README");
        tree.setItemCount(1);
        TreeItem added = item(tree, "LICENSE");

        assertThat(added.getImageBounds(0).width).isPositive();
    }

    @Test
    void aTreeWhoseLastItemIsDisposedDropsTheSlot() {
        Tree tree = tree(0);
        TreeItem only = item(tree, "src");
        only.setImage(image(tree));
        only.dispose();
        TreeItem added = item(tree, "README");

        assertThat(added.getImageBounds(0).width).isZero();
    }

    @Test
    void theFirstImageNamesTheSlotInTheTreesUpdate() {
        Tree tree = tree(0);
        TreeItem root = item(tree, "src");
        TreeItem child = new TreeItem(root, SWT.NONE);
        VTree value = ((DartTree) tree.getImpl()).getValue();
        value.clearDirty();
        child.setImage(image(tree));

        assertThat(value.changedKeys()).contains(VTree.FIRST_COLUMN_IMAGE);
        assertThat(value.getFirstColumnImage()).isTrue();

        value.clearDirty();
        tree.removeAll();

        assertThat(value.changedKeys()).contains(VTree.FIRST_COLUMN_IMAGE);
        assertThat(value.getFirstColumnImage()).isFalse();
    }

    @Test
    void packCountsTheSlotForAnItemWithoutAnImage() {
        Tree plain = tree(1);
        item(plain, "a long file association");
        TreeColumn plainColumn = plain.getColumn(0);
        plainColumn.pack();

        Tree mixed = tree(1);
        item(mixed, "a long file association");
        item(mixed, "x").setImage(image(mixed));
        TreeColumn mixedColumn = mixed.getColumn(0);
        mixedColumn.pack();

        assertThat(mixedColumn.getWidth())
                .isEqualTo(plainColumn.getWidth() + dev.equo.swt.size.TreeSizes.getIconSpace());
    }
}
