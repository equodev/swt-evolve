package org.eclipse.swt.widgets;

import dev.equo.swt.FlutterBridge;
import dev.equo.swt.harness.RecordingBridge;
import org.eclipse.swt.SWT;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatCode;

/**
 * A resize names an owner-drawn Tree's or Table's rows again only when what their owner-draw events
 * are made from changed. A Project Explorer resized at every step of a sash drag otherwise ran the
 * application's MeasureItem, EraseItem and PaintItem for every row it shows, twice, to send nothing:
 * a tree with no columns is painted with no right edge, so its width is not among those inputs.
 */
@Tag("native-unit")
public class OwnerDrawResizeNativeTest {

    private Display display;
    private Shell shell;

    @BeforeEach
    void setUp() {
        FlutterBridge.set(new RecordingBridge());
        display = DartMocks.dartDisplay();
        shell = DartMocks.dartShell(display);
    }

    @AfterEach
    void tearDown() {
        FlutterBridge.set(null);
    }

    private Tree ownerDrawnTree(int style) {
        Tree tree = new Tree(shell, style);
        tree.addListener(SWT.PaintItem, e -> e.gc.drawText(((TreeItem) e.item).getText(), e.x, e.y, true));
        for (int i = 0; i < 3; i++) new TreeItem(tree, SWT.NONE).setText("row " + i);
        tree.setBounds(0, 0, 200, 120);
        settle(tree.getItems());
        return tree;
    }

    private Table ownerDrawnTable() {
        Table table = new Table(shell, SWT.NONE);
        new TableColumn(table, SWT.NONE).setWidth(80);
        table.addListener(SWT.PaintItem, e -> e.gc.drawText(((TableItem) e.item).getText(), e.x, e.y, true));
        for (int i = 0; i < 3; i++) new TableItem(table, SWT.NONE).setText("row " + i);
        table.setBounds(0, 0, 200, 120);
        settle(table.getItems());
        return table;
    }

    /** As a send leaves them. */
    private static void settle(Item[] items) {
        for (Item item : items) ((DartWidget) item.getImpl()).getValue().clearDirty();
    }

    private static boolean named(Item[] items) {
        for (Item item : items) {
            if (!((DartWidget) item.getImpl()).getValue().changedKeys().isEmpty()) return true;
        }
        return false;
    }

    @Test
    public void a_wider_tree_without_columns_names_no_row() {
        Tree tree = ownerDrawnTree(SWT.NONE);
        long cellsStart = cellsStart(tree);
        int wider = 201;
        // As wide as a step of a drag goes while the cells keep their place.
        while (wider < 260) {
            tree.setBounds(0, 0, wider + 1, 120);
            if (cellsStart(tree) != cellsStart) break;
            wider++;
        }
        tree.setBounds(0, 0, 200, 120);
        settle(tree.getItems());

        tree.setBounds(0, 0, wider, 120);

        assertThat(wider).isGreaterThan(200);
        assertThat(cellsStart(tree)).isEqualTo(cellsStart);
        assertThat(named(tree.getItems())).isFalse();
    }

    /** Where a tree's cells start: its edge gap, rounded up. */
    private static long cellsStart(Tree tree) {
        return (long) Math.ceil(dev.equo.swt.size.TreeSizes.getRowLeft((DartTree) tree.getImpl()));
    }

    // The edge gap moves the cells by a unit about every 36 pixels of width: a sash drag crosses it
    // every few steps. What the rows draw at their cells moves with them, so they are named once the
    // resizing stops, not at each of those steps.
    @Test
    public void a_tree_whose_cells_moved_names_its_rows_once_resizing_stops() {
        Tree tree = ownerDrawnTree(SWT.NONE);
        widenUntilCellsMove(tree);

        assertThat(named(tree.getItems())).as("not at the step that crossed the unit").isFalse();

        settleRuns(tree);

        assertThat(named(tree.getItems())).isTrue();
    }

    @Test
    public void a_redraw_before_resizing_stops_still_names_the_rows() {
        Tree tree = ownerDrawnTree(SWT.NONE);
        widenUntilCellsMove(tree);

        tree.redraw();

        assertThat(named(tree.getItems())).isTrue();
    }

    @Test
    public void a_tree_whose_cells_moved_and_that_shows_other_rows_names_them_at_once() {
        Tree tree = ownerDrawnTree(SWT.NONE);
        widenUntilCellsMove(tree);
        int movedWidth = tree.getSize().x;
        tree.setBounds(0, 0, 200, 120);
        settle(tree.getItems());

        tree.setBounds(0, 0, movedWidth, 400);

        assertThat(named(tree.getItems())).isTrue();
    }

    @Test
    public void a_tree_disposed_before_resizing_stops_is_left_alone() {
        Tree tree = ownerDrawnTree(SWT.NONE);
        widenUntilCellsMove(tree);
        Runnable settle = ControlHelper.paintState((DartControl) tree.getImpl()).cellsSettle;

        tree.dispose();

        assertThatCode(settle::run).doesNotThrowAnyException();
    }

    /** Widens {@code tree} a step at a time until the edge gap moves where its cells start. */
    private static void widenUntilCellsMove(Tree tree) {
        long before = cellsStart(tree);
        int width = 200;
        while (cellsStart(tree) == before && width < 4000) {
            width += 40;
            tree.setBounds(0, 0, width, 120);
        }
        assertThat(cellsStart(tree)).isNotEqualTo(before);
    }

    /** The step that names the rows once the resizing stops, as the display's timer runs it. */
    private static void settleRuns(Tree tree) {
        Runnable settle = ControlHelper.paintState((DartControl) tree.getImpl()).cellsSettle;
        assertThat(settle).as("scheduled").isNotNull();
        settle.run();
    }

    @Test
    public void a_taller_tree_shows_other_rows_and_names_them() {
        Tree tree = ownerDrawnTree(SWT.NONE);

        tree.setBounds(0, 0, 200, 400);

        assertThat(named(tree.getItems())).isTrue();
    }

    @Test
    public void a_redraw_still_names_the_rows() {
        Tree tree = ownerDrawnTree(SWT.NONE);

        tree.redraw();

        assertThat(named(tree.getItems())).isTrue();
    }

    @Test
    public void a_column_made_wider_names_the_rows() {
        Table table = ownerDrawnTable();

        table.getColumn(0).setWidth(120);
        settleAndResize(table);

        assertThat(named(table.getItems())).isTrue();
    }

    @Test
    public void a_wider_table_with_the_same_columns_names_no_row() {
        Table table = ownerDrawnTable();

        table.setBounds(0, 0, 260, 120);

        assertThat(named(table.getItems())).isFalse();
    }

    /** A column resized only names the rows on the resize that follows it, as a layout does. */
    private static void settleAndResize(Table table) {
        settle(table.getItems());
        table.setBounds(0, 0, 210, 120);
    }
}
