package org.eclipse.swt.widgets;

import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.ImageData;
import org.eclipse.swt.graphics.PaletteData;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;

import dev.equo.swt.SerializeTestBase;

import static dev.equo.swt.harness.WireAssert.assertThatWire;
import static org.assertj.core.api.Assertions.assertThat;
import static org.eclipse.swt.widgets.Mocks.*;
import static org.mockito.Mockito.*;

/**
 * Owner-draw parity for Tree cells, mirroring {@link TableOwnerDrawSerializeTest}.
 *
 * <p>JFace's {@code OwnerDrawLabelProvider} installs {@link SWT#MeasureItem}, {@link SWT#EraseItem}
 * and {@link SWT#PaintItem} on the underlying control and never sets the item's model text — the
 * cell's content exists only as whatever {@code paint()} draws. A tree column wired to such a
 * provider therefore has a permanently null model text, so the serialized payload must prefer what
 * the PaintItem listener drew.
 *
 * <p>The shape pinned here is a component-picker tab: column 0 is a
 * {@code TreeViewerColumn} whose label provider extends {@code OwnerDrawLabelProvider} and whose
 * {@code paint()} does {@code gc.drawImage(icon, x, y)} then {@code gc.drawText(name, x, y, flags)},
 * while columns 1..n use a plain {@code ColumnLabelProvider} and go through {@code setText(index, …)}.
 * Its {@code erase()} is empty, so {@link SWT#FOREGROUND} is never suppressed.
 */
class TreeOwnerDrawSerializeTest extends SerializeTestBase {

    /**
     * A tree wired the way {@code OwnerDrawLabelProvider} wires one: all three custom-draw events
     * hooked, and an {@code erase()} that leaves {@link SWT#FOREGROUND} alone.
     */
    private DartTree ownerDrawnTree(Tree tree, int columnCount) {
        when(tree.getColumnCount()).thenReturn(columnCount);
        DartTree treeImpl = (DartTree) tree.getImpl();
        // setText(index, s) reads the column count straight off the impl field on macOS and Linux,
        // and through the API getter on Windows. Mocking only the getter leaves the field at 0
        // there, so every setText past column 0 is silently dropped and the model never gets the
        // text these tests are about.
        treeImpl.columnCount = columnCount;
        when(treeImpl.hooks(SWT.PaintItem)).thenReturn(true);
        when(treeImpl.hooks(SWT.EraseItem)).thenReturn(true);
        when(treeImpl.getItemHeight()).thenReturn(20);
        // The theme's row is read through the Tree's Display.
        when(treeImpl.getApi()).thenReturn(tree);
        doAnswer(invocation -> null).when(treeImpl).sendEvent(eq(SWT.EraseItem), any(Event.class));
        return treeImpl;
    }

    @Test
    void ownerDrawnText_isCaptured_whenModelTextIsNeverSet() {
        Tree tree = tree();
        DartTree treeImpl = ownerDrawnTree(tree, 4);

        doAnswer(invocation -> {
            Event event = invocation.getArgument(1);
            if (event.index == 0) {
                event.gc.drawText("Arm DSP Library Source", 2, 2, true);
            }
            return null;
        }).when(treeImpl).sendEvent(eq(SWT.PaintItem), any(Event.class));

        TreeItem item = new TreeItem(tree, SWT.NONE);
        // Column 0 is owner-drawn, so it never goes through setText(0, …); the plain
        // ColumnLabelProvider columns do.
        item.setText(1, "1.16.2+build.6.5.0");
        item.setText(2, "Arm DSP Library Source");

        java.util.Map<String, Object> state = serialize(item);

        assertThatWire(state).node("texts[0]").isEqualTo("Arm DSP Library Source");
        assertThatWire(state).node("texts[1]").isEqualTo("1.16.2+build.6.5.0");
        assertThatWire(state).node("texts[2]").isEqualTo("Arm DSP Library Source");
    }

    @Test
    void ownerDrawnImage_isCaptured_fromUnscaledDrawImage() {
        Tree tree = tree();
        DartTree treeImpl = ownerDrawnTree(tree, 4);

        Image icon = solidImage(16, 16);
        // The provider draws its vendor/group icon with the 3-arg overload.
        doAnswer(invocation -> {
            Event event = invocation.getArgument(1);
            if (event.index == 0) {
                event.gc.drawImage(icon, 4, 2);
            }
            return null;
        }).when(treeImpl).sendEvent(eq(SWT.PaintItem), any(Event.class));

        TreeItem item = new TreeItem(tree, SWT.NONE);

        java.util.Map<String, Object> state = serialize(item);

        assertThatWire(state).node("images[0]").isObject()
                .node("imageData").isObject()
                .containsEntry("width", 16)
                .containsEntry("height", 16);
    }

    /**
     * A styled-label tree (the IDE's outline) has no columns and keeps the label as the item's text
     * and icon: a single column that only repeats them is left out, the client reading column 0
     * from text and image.
     */
    @Test
    void singleColumn_repeatingTextAndImage_sendsNeitherList() {
        Tree tree = tree();
        DartTree treeImpl = ownerDrawnTree(tree, 0);
        doAnswer(invocation -> null).when(treeImpl).sendEvent(eq(SWT.PaintItem), any(Event.class));

        TreeItem item = new TreeItem(tree, SWT.NONE);
        item.setText("MONEY_SCALE : int");
        item.setImage(solidImage(16, 16));

        java.util.Map<String, Object> state = serialize(item);

        assertThat(state).containsEntry("text", "MONEY_SCALE : int").containsKey("image");
        assertThat(state).doesNotContainKeys("texts", "images");
    }

    @Test
    void singleColumn_drawnTextOtherThanTheItems_isSent() {
        Tree tree = tree();
        DartTree treeImpl = ownerDrawnTree(tree, 0);
        doAnswer(invocation -> {
            Event event = invocation.getArgument(1);
            event.gc.drawText("drawn", 2, 2, true);
            return null;
        }).when(treeImpl).sendEvent(eq(SWT.PaintItem), any(Event.class));

        TreeItem item = new TreeItem(tree, SWT.NONE);

        assertThatWire(serialize(item)).node("texts[0]").isEqualTo("drawn");
    }

    @Test
    void modelText_survives_whenListenerDrawsNothingForThatCell() {
        Tree tree = tree();
        DartTree treeImpl = ownerDrawnTree(tree, 2);

        doAnswer(invocation -> null).when(treeImpl).sendEvent(eq(SWT.PaintItem), any(Event.class));

        TreeItem item = new TreeItem(tree, SWT.NONE);
        item.setText(new String[] { "Vendor", "6.5.0" });

        java.util.Map<String, Object> state = serialize(item);

        assertThatWire(state).node("texts[0]").isEqualTo("Vendor");
        assertThatWire(state).node("texts[1]").isEqualTo("6.5.0");
    }

    /**
     * An owner-drawing app may read the GC inside {@code erase()} before deciding what it paints,
     * and native SWT always supplies one. Capturing a cell must hand the EraseItem listener the
     * same GC the PaintItem listener already gets: a null one throws inside the app's listener,
     * mid-serialization of the very first frame, so nothing ever reaches Flutter.
     */
    @Test
    void eraseItemListener_getsAGc_likePaintItemDoes() {
        Tree tree = tree();
        DartTree treeImpl = ownerDrawnTree(tree, 2);

        List<GC> erased = new ArrayList<>();
        doAnswer(invocation -> {
            Event event = invocation.getArgument(1);
            erased.add(event.gc);
            event.gc.isClipped();
            return null;
        }).when(treeImpl).sendEvent(eq(SWT.EraseItem), any(Event.class));
        doAnswer(invocation -> null).when(treeImpl).sendEvent(eq(SWT.PaintItem), any(Event.class));

        TreeItem item = new TreeItem(tree, SWT.NONE);
        item.setText(new String[] { "Vendor", "6.5.0" });

        serialize(item);

        assertThat(erased).isNotEmpty().doesNotContainNull();
    }

    /**
     * Native SWT measures a cell before painting it, and an owner-drawing app may compute its cell
     * layout in {@code measure()} for {@code paint()} to read back. Capturing a cell must keep that
     * order, or the app paints against state its own measure pass never filled in.
     */
    @Test
    void measureItem_runsBeforePaintItem_withAGc() {
        Tree tree = tree();
        DartTree treeImpl = ownerDrawnTree(tree, 2);
        when(treeImpl.hooks(SWT.MeasureItem)).thenReturn(true);

        List<String> order = new ArrayList<>();
        List<GC> measured = new ArrayList<>();
        doAnswer(invocation -> {
            Event event = invocation.getArgument(1);
            order.add("measure");
            measured.add(event.gc);
            return null;
        }).when(treeImpl).sendEvent(eq(SWT.MeasureItem), any(Event.class));
        doAnswer(invocation -> {
            order.add("paint");
            return null;
        }).when(treeImpl).sendEvent(eq(SWT.PaintItem), any(Event.class));

        TreeItem item = new TreeItem(tree, SWT.NONE);
        item.setText(new String[] { "Vendor", "6.5.0" });

        serialize(item);

        assertThat(order).containsSubsequence("measure", "paint");
        assertThat(measured).isNotEmpty().doesNotContainNull();
    }

    /**
     * An owner-drawing Tree shares one row height, known only from the height it asks for in
     * SWT.MeasureItem. Capturing a cell must keep that height ({@code ownerDrawItemHeight}, sent as
     * {@code VTree.ownerDrawItemHeight}); discarding it leaves every row one font line tall and the
     * owner drawing overruns the next row — the Table bug's twin.
     */
    @Test
    void measureItem_height_isKept_soTheRowFitsTheDrawing() {
        Tree tree = tree();
        DartTree treeImpl = ownerDrawnTree(tree, 2);
        VTree value = new VTree(treeImpl);
        when(treeImpl.getValue()).thenReturn(value);
        when(treeImpl.hooks(SWT.MeasureItem)).thenReturn(true);
        // The app asks for a 58px row — a bold title above a description, vs the 20px font line.
        doAnswer(invocation -> {
            Event event = invocation.getArgument(1);
            event.height = 58;
            return null;
        }).when(treeImpl).sendEvent(eq(SWT.MeasureItem), any(Event.class));
        doAnswer(invocation -> null).when(treeImpl).sendEvent(eq(SWT.PaintItem), any(Event.class));

        TreeItem item = new TreeItem(tree, SWT.NONE);
        item.setText(new String[] { "Embedded C/C++ Project", "A project for an embedded target" });

        serialize(item);

        assertThat(treeImpl.ownerDrawItemHeight).isEqualTo(58);
        assertThat(value.changedKeys()).as("the raised height is sent to the client").contains(VTree.OWNER_DRAW_ITEM_HEIGHT);
    }

    /** SWT never shrinks a Tree's row height mid-life, so a later, shorter measure keeps the row and sends nothing. */
    @Test
    void measureItem_height_onlyGrows_soAShorterLaterMeasureKeepsTheRow() {
        Tree tree = tree();
        DartTree treeImpl = ownerDrawnTree(tree, 2);
        VTree value = new VTree(treeImpl);
        when(treeImpl.getValue()).thenReturn(value);
        when(treeImpl.hooks(SWT.MeasureItem)).thenReturn(true);
        int[] asked = { 58 };
        doAnswer(invocation -> {
            Event event = invocation.getArgument(1);
            event.height = asked[0];
            return null;
        }).when(treeImpl).sendEvent(eq(SWT.MeasureItem), any(Event.class));
        doAnswer(invocation -> null).when(treeImpl).sendEvent(eq(SWT.PaintItem), any(Event.class));

        TreeItem item = new TreeItem(tree, SWT.NONE);
        item.setText(new String[] { "Embedded C/C++ Project", "A project for an embedded target" });

        serialize(item);
        assertThat(treeImpl.ownerDrawItemHeight).isEqualTo(58);
        value.clearDirty();

        asked[0] = 30;
        serialize(item);
        assertThat(treeImpl.ownerDrawItemHeight).isEqualTo(58);
        assertThat(value.changedKeys()).as("an unchanged height is not sent again").doesNotContain(VTree.OWNER_DRAW_ITEM_HEIGHT);
    }

    /**
     * A listener that asks SWT.MeasureItem for less than the theme's row draws from the row's top,
     * for a row about as tall as its drawing: a 16px icon and one line of text. The row takes that
     * height, never less than its text line. Left at the theme's, far taller, the drawing sits at
     * the top of the row while the cells the row draws itself are centred in it.
     */
    @Test
    void measureItem_height_belowTheThemeRow_shortensTheRow() {
        Tree tree = tree();
        DartTree treeImpl = ownerDrawnTree(tree, 2);
        VTree value = new VTree(treeImpl);
        when(treeImpl.getValue()).thenReturn(value);
        when(treeImpl.hooks(SWT.MeasureItem)).thenReturn(true);
        when(treeImpl.getItemHeight()).thenReturn(40);
        // Only the owner-drawn column measures; the other is drawn from the item's text.
        doAnswer(invocation -> {
            Event event = invocation.getArgument(1);
            if (event.index == 0) event.height = 16;
            return null;
        }).when(treeImpl).sendEvent(eq(SWT.MeasureItem), any(Event.class));
        doAnswer(invocation -> null).when(treeImpl).sendEvent(eq(SWT.PaintItem), any(Event.class));

        TreeItem item = new TreeItem(tree, SWT.NONE);
        item.setText(1, "6.1.0");

        serialize(item);

        assertThat(treeImpl.ownerDrawItemHeight).isBetween(16, 39);
        assertThat(TreeHelper.getItemHeight(treeImpl)).isEqualTo(treeImpl.ownerDrawItemHeight);
        assertThat(value.changedKeys()).as("the height is sent to the client").contains(VTree.OWNER_DRAW_ITEM_HEIGHT);
    }

    /**
     * A listener that adds to the height it is handed is always handed the theme's row, so it asks
     * for the same row on every capture. Handed the row it had already raised, it would raise it again
     * each time the item is sent.
     */
    @Test
    void measureItem_height_addedToTheOneHanded_isTheSameOnEveryCapture() {
        Tree tree = tree();
        DartTree treeImpl = ownerDrawnTree(tree, 2);
        VTree value = new VTree(treeImpl);
        when(treeImpl.getValue()).thenReturn(value);
        when(treeImpl.hooks(SWT.MeasureItem)).thenReturn(true);
        // What the generated Tree.getItemHeight() answers: the measured row once there is one.
        when(treeImpl.getItemHeight()).thenAnswer(invocation -> TreeHelper.getItemHeight(treeImpl));
        doAnswer(invocation -> {
            Event event = invocation.getArgument(1);
            event.height += 6;
            return null;
        }).when(treeImpl).sendEvent(eq(SWT.MeasureItem), any(Event.class));
        doAnswer(invocation -> null).when(treeImpl).sendEvent(eq(SWT.PaintItem), any(Event.class));

        TreeItem item = new TreeItem(tree, SWT.NONE);
        item.setText(1, "6.1.0");

        serialize(item);
        int first = treeImpl.ownerDrawItemHeight;
        value.clearDirty();
        serialize(item);

        assertThat(first).isEqualTo(dev.equo.swt.size.TreeSizes.getItemHeight(treeImpl) + 6);
        assertThat(treeImpl.ownerDrawItemHeight).isEqualTo(first);
        assertThat(value.changedKeys()).doesNotContain(VTree.OWNER_DRAW_ITEM_HEIGHT);
    }

    /** A listener that leaves the height it is handed asks for none, and the row stays the theme's. */
    @Test
    void measureItem_height_leftAsHanded_keepsTheThemeRow() {
        Tree tree = tree();
        DartTree treeImpl = ownerDrawnTree(tree, 2);
        VTree value = new VTree(treeImpl);
        when(treeImpl.getValue()).thenReturn(value);
        when(treeImpl.hooks(SWT.MeasureItem)).thenReturn(true);
        when(treeImpl.getItemHeight()).thenReturn(40);
        doAnswer(invocation -> {
            Event event = invocation.getArgument(1);
            event.width = 120;
            return null;
        }).when(treeImpl).sendEvent(eq(SWT.MeasureItem), any(Event.class));
        doAnswer(invocation -> null).when(treeImpl).sendEvent(eq(SWT.PaintItem), any(Event.class));

        TreeItem item = new TreeItem(tree, SWT.NONE);
        item.setText(1, "6.1.0");

        serialize(item);

        assertThat(treeImpl.ownerDrawItemHeight).isZero();
        assertThat(value.changedKeys()).doesNotContain(VTree.OWNER_DRAW_ITEM_HEIGHT);
    }

    private Image solidImage(int width, int height) {
        return new Image(device(), new ImageData(width, height, 24, new PaletteData(0xFF0000, 0x00FF00, 0x0000FF)));
    }
}
