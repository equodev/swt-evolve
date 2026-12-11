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
 * Once an item of a Table has had an image in the first column, every item keeps that icon slot, as
 * Win32 and GTK do: an item without an image starts its text where the items with one do. Other
 * columns keep the slot only where the item has an image, and a table that empties drops the slot,
 * as Win32 does. The Flutter side of the same layout is pinned by
 * table_first_column_image_slot_test.dart.
 */
@ExtendWith(Mocks.class)
class TableFirstColumnImageSlotTest {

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

    private Image image(Table table) {
        Image image = new Image(table.getDisplay(), 16, 16);
        images.add(image);
        return image;
    }

    private static Table table(int columns) {
        Table table = new Table(Mocks.shell(), SWT.NONE);
        table.setBounds(0, 0, 300, 200);
        for (int i = 0; i < columns; i++) new TableColumn(table, SWT.NONE).setWidth(120);
        return table;
    }

    private static TableItem item(Table table, String text) {
        TableItem item = new TableItem(table, SWT.NONE);
        item.setText(text);
        return item;
    }

    @Test
    void anItemWithoutAnImageStartsItsTextAfterTheSlotInATableWithoutColumns() {
        Table table = table(0);
        TableItem locked = item(table, ".gitignore");
        locked.setImage(image(table));
        TableItem added = item(table, "*.foo");

        assertThat(added.getTextBounds(0).x).isEqualTo(locked.getTextBounds(0).x);
        assertThat(added.getImageBounds(0).width).isEqualTo(locked.getImageBounds(0).width);
    }

    @Test
    void anItemWithoutAnImageStartsItsTextAfterTheSlotInTheFirstColumn() {
        Table table = table(2);
        TableItem plain = item(table, "*.foo");
        TableItem withImage = item(table, "*.txt");
        withImage.setImage(image(table));

        assertThat(plain.getTextBounds(0).x).isEqualTo(withImage.getTextBounds(0).x);
    }

    @Test
    void theSlotStaysOnceTheImageIsRemoved() {
        Table table = table(0);
        TableItem item = item(table, "*.txt");
        int before = item.getTextBounds(0).x;
        item.setImage(image(table));
        int withImage = item.getTextBounds(0).x;
        item.setImage((Image) null);

        assertThat(withImage).isGreaterThan(before);
        assertThat(item.getTextBounds(0).x).isEqualTo(withImage);
    }

    @Test
    void anotherColumnKeepsNoSlotForAnItemWithoutAnImageThere() {
        Table table = table(2);
        TableItem plain = item(table, "a");
        plain.setText(1, "b");
        TableItem withImage = item(table, "c");
        withImage.setText(1, "d");
        withImage.setImage(1, image(table));

        assertThat(plain.getTextBounds(1).x).isLessThan(withImage.getTextBounds(1).x);
        assertThat(plain.getTextBounds(0).x).isEqualTo(withImage.getTextBounds(0).x);
    }

    @Test
    void aTableThatNeverHadAFirstColumnImageKeepsNoSlot() {
        Table table = table(0);
        TableItem item = item(table, "*.foo");

        assertThat(item.getImageBounds(0).width).isZero();
    }

    @Test
    void aTableThatEmptiesDropsTheSlot() {
        Table table = table(0);
        item(table, "*.txt").setImage(image(table));
        table.removeAll();
        TableItem added = item(table, "*.foo");

        assertThat(added.getImageBounds(0).width).isZero();
    }

    @Test
    void theFirstImageNamesTheSlotInTheTablesUpdate() {
        Table table = table(0);
        TableItem item = item(table, "*.txt");
        VTable value = ((DartTable) table.getImpl()).getValue();
        value.clearDirty();
        item.setImage(image(table));

        assertThat(value.changedKeys()).contains(VTable.FIRST_COLUMN_IMAGE);
        assertThat(value.getFirstColumnImage()).isTrue();

        value.clearDirty();
        table.removeAll();

        assertThat(value.changedKeys()).contains(VTable.FIRST_COLUMN_IMAGE);
        assertThat(value.getFirstColumnImage()).isFalse();
    }

    @Test
    void packCountsTheSlotForAnItemWithoutAnImage() {
        Table plain = table(1);
        item(plain, "a long file association");
        TableColumn plainColumn = plain.getColumn(0);
        plainColumn.pack();

        Table mixed = table(1);
        TableItem longest = item(mixed, "a long file association");
        item(mixed, "x").setImage(image(mixed));
        TableColumn mixedColumn = mixed.getColumn(0);
        mixedColumn.pack();

        int slot = dev.equo.swt.size.TableSizes.getIconSize(longest);
        assertThat(mixedColumn.getWidth()).isEqualTo(plainColumn.getWidth() + slot);
    }
}
