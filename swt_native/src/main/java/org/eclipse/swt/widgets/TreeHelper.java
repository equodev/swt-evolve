package org.eclipse.swt.widgets;

import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.DartGC;
import org.eclipse.swt.graphics.DartImage;
import org.eclipse.swt.graphics.Font;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.GraphicsUtils;
import org.eclipse.swt.graphics.Image;

import dev.equo.swt.Config;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.FontMetricsUtil;
import dev.equo.swt.Serializer;
import dev.equo.swt.size.TextStyle;
import dev.equo.swt.size.TreeItemTheme;
import dev.equo.swt.size.TreeSizes;

public class TreeHelper {

    private TreeHelper() {
    }

    // How far Flutter has scrolled the tree, in pixels: down as y, and sideways as x, which a tree
    // whose columns are wider than it does with H_SCROLL. A Tree's rows are laid out and scrolled on
    // the Dart side, so Java has no other way to know: without it every coordinate-to-row lookup
    // counts from the first item of the model and resolves the wrong row on a scrolled tree, and a
    // click after scrolling sideways maps to the column that was there before.
    // Weak keys so a disposed Tree does not hold its entry.
    private static final java.util.Map<DartTree, org.eclipse.swt.graphics.Point> SCROLL_OFFSETS =
        java.util.Collections.synchronizedMap(new java.util.WeakHashMap<>());

    /**
     * Flutter scrolled the tree. The row now at the top also becomes the item Flutter is asked to
     * show at the top, so describing the tree again does not move it back to where the API last
     * put it.
     */
    public static void recordScrollOffset(DartTree tree, Event event) {
        java.util.List<TreeItem> rows = visibleItems(tree);
        int itemHeight = Math.max(1, tree.getItemHeight());
        int offset = Math.min(Math.max(0, event.y), maxScrollOffset(tree, rows.size(), itemHeight));
        int[] before = namesRowsScrolledIn(tree) ? shownBand(tree) : null;
        SCROLL_OFFSETS.put(tree, new org.eclipse.swt.graphics.Point(Math.max(0, event.x), offset));
        int row = offset / itemHeight;
        tree.topItem = row < rows.size() ? rows.get(row) : null;
        nameRowsScrolledIn(tree, before);
    }

    public static int scrollOffsetY(DartTree tree) {
        org.eclipse.swt.graphics.Point offset = SCROLL_OFFSETS.get(tree);
        if (offset == null) return 0;
        // A scroll asked for before the tree had its size, or before rows went away, is clamped by Flutter.
        // Owner draw asks it for every row it writes, so the rows are counted once a flush.
        int rows = Serializer.oncePerTape(tree, () -> visibleRows(tree)).size();
        return Math.min(offset.y, maxScrollOffset(tree, rows, Math.max(1, tree.getItemHeight())));
    }

    /** Cell bounds are in the tree's client area, as natively, so they move left by this much. */
    public static int scrollOffsetX(DartTree tree) {
        org.eclipse.swt.graphics.Point offset = SCROLL_OFFSETS.get(tree);
        return offset == null ? 0 : offset.x;
    }

    private static void setScrollOffsetY(DartTree tree, int offset) {
        SCROLL_OFFSETS.put(tree, new org.eclipse.swt.graphics.Point(scrollOffsetX(tree), offset));
    }

    /** The row at the top of the tree, null when it has no rows. */
    public static TreeItem getTopItem(DartTree tree) {
        java.util.List<TreeItem> rows = visibleItems(tree);
        if (rows.isEmpty()) return null;
        int itemHeight = Math.max(1, tree.getItemHeight());
        return rows.get(Math.min(scrollOffsetY(tree) / itemHeight, rows.size() - 1));
    }

    /** Scrolls so that {@code item} is the row at the top, as far as the rows below it allow. */
    public static void setTopItem(DartTree tree, TreeItem item) {
        java.util.List<TreeItem> rows = visibleItems(tree);
        int row = rows.indexOf(item);
        if (row >= 0) scrollToRow(tree, rows, row);
    }

    /** Scrolls the least that shows all of {@code item}'s row; a row already shown does not scroll. */
    public static void showItem(DartTree tree, TreeItem item) {
        java.util.List<TreeItem> rows = visibleItems(tree);
        int row = rows.indexOf(item);
        if (row < 0) return;
        int itemHeight = Math.max(1, tree.getItemHeight());
        int viewport = viewportHeight(tree);
        int offset = scrollOffsetY(tree);
        if (row * itemHeight < offset) {
            scrollToRow(tree, rows, row);
        } else if ((row + 1) * itemHeight > offset + viewport) {
            scrollToRow(tree, rows, Math.max(0, row + 1 - Math.max(1, viewport / itemHeight)));
        }
    }

    /** The tree was emptied: whatever comes next starts at the top. */
    public static void resetScroll(DartTree tree) {
        SCROLL_OFFSETS.remove(tree);
        tree.topItem = null;
    }

    /**
     * Flutter is told which item to bring to the top and clamps the distance itself; Java records the
     * distance it will end at, so what the API reads back right away is where the tree will be.
     */
    private static void scrollToRow(DartTree tree, java.util.List<TreeItem> rows, int row) {
        int itemHeight = Math.max(1, tree.getItemHeight());
        int[] before = namesRowsScrolledIn(tree) ? shownBand(tree) : null;
        setScrollOffsetY(tree, Math.min(row * itemHeight, maxScrollOffset(tree, rows.size(), itemHeight)));
        nameRowsScrolledIn(tree, before);
        TreeItem topItem = tree.topItem;
        tree.topItem = rows.get(row);
        if (tree.topItem != topItem)
            tree.getValue().markDirty(VTree.TOP_ITEM);
    }

    /** The height the rows scroll in: Flutter's scroll bars float over the rows and take none of it. */
    private static int viewportHeight(DartTree tree) {
        return Math.max(0, tree.getBounds().height - tree.getHeaderHeight());
    }

    private static int maxScrollOffset(DartTree tree, int rowCount, int itemHeight) {
        return Math.max(0, rowCount * itemHeight - viewportHeight(tree));
    }

    /** The selection Cocoa reports: each item once, in the order of the rows they show on. */
    static TreeItem[] inRowOrder(DartTree tree, TreeItem[] items) {
        java.util.LinkedHashSet<TreeItem> unique = new java.util.LinkedHashSet<>();
        for (TreeItem item : items) {
            if (item != null && !item.isDisposed()) unique.add(item);
        }
        if (unique.size() < 2) return unique.toArray(new TreeItem[0]);
        java.util.List<TreeItem> rows = visibleItems(tree);
        java.util.List<TreeItem> ordered = new java.util.ArrayList<>(unique.size());
        for (TreeItem row : rows) {
            if (unique.remove(row)) ordered.add(row);
        }
        ordered.addAll(unique);
        return ordered.toArray(new TreeItem[0]);
    }

    /** The one place the selection changes, marked as {@code TableHelper.setSelectionIfChanged} is. */
    static void setSelection(DartTree tree, TreeItem[] selection) {
        if (java.util.Arrays.equals(tree.selection, selection))
            return;
        tree.selectionMark = dev.equo.swt.FlutterBridge.markChange(tree, VTree.SELECTION, tree.selection, selection, tree.selectionMark);
        tree.selection = selection;
    }

    /** Adds {@code item} to the selection of a multi-selection tree; a single-selection tree selects only it. */
    public static void select(DartTree tree, TreeItem item) {
        boolean multi = (tree.getApi().style & SWT.MULTI) != 0;
        TreeItem[] current = multi ? tree.selection : new TreeItem[0];
        TreeItem[] next = java.util.Arrays.copyOf(current, current.length + 1);
        next[current.length] = item;
        setSelection(tree, inRowOrder(tree, next));
    }

    public static void deselect(DartTree tree, TreeItem item) {
        java.util.List<TreeItem> kept = new java.util.ArrayList<>(java.util.Arrays.asList(tree.selection));
        if (kept.remove(item)) setSelection(tree, kept.toArray(new TreeItem[0]));
    }

    public static void deselectAll(DartTree tree) {
        setSelection(tree, new TreeItem[0]);
    }

    /** Selects every row the tree shows: the children of a collapsed item are not rows. */
    public static void selectAll(DartTree tree) {
        setSelection(tree, visibleItems(tree).toArray(new TreeItem[0]));
    }

    /**
     * Inserts the column created at {@code index} into a column order the application set: Cocoa
     * shows a new column at the position of its index, and shifts the indexes after it.
     */
    public static void insertColumnOrder(DartTree tree, int index) {
        int[] order = tree.columnOrder;
        int count = tree.columnCount;
        if (order.length != count - 1 || count < 2) return;
        int[] next = new int[count];
        for (int i = 0, j = 0; i < count; i++) {
            next[i] = i == index ? index : (order[j] >= index ? order[j++] + 1 : order[j++]);
        }
        tree.columnOrder = next;
        tree.getValue().markDirty(VTree.COLUMN_ORDER);
    }

    /**
     * The first column was disposed: the column that takes its place is left aligned, as Win32 and GTK
     * do and as the first column always is.
     */
    public static void leftAlignTheFirstColumn(DartTree tree) {
        if (tree.columnCount == 0) return;
        TreeColumn first = tree.columns[0];
        first.style &= ~(SWT.LEFT | SWT.RIGHT | SWT.CENTER);
        first.style |= SWT.LEFT;
        ((DartTreeColumn) first.getImpl()).getValue().markDirty(VTreeColumn.ALIGNMENT);
    }

    /** SWT.EmptinessChanged value (56), defined here for compatibility with SWT versions before 3.118 */
    public static final int EMPTINESS_CHANGED = 56;

    /**
     * Sends a selection event for the tree item at the specified visual index.
     * The visual index corresponds to the flat, sequential position of visible items
     * in the tree (only expanded items are counted).
     *
     * @param tree the DartTree instance
     * @param event the event containing the index
     * @param selectionType the type of selection event
     */
    public static void sendSelection(DartTree tree, Event event, int selectionType) {
        TreeItem item = itemOf(tree, event);
        if (item == null) {
            return;
        }

        TreeItem[] selection = selectionOf(tree, event, item);
        event.segments = null;
        event.item = item;
        clearRowLocator(event);
        if (event.detail == SWT.CHECK) {
            item.setChecked(!item.getChecked());
        }
        // The row the user clicked is on screen already: selecting it must not scroll.
        setSelection(tree, selection);
        tree.sendSelectionEvent(selectionType, event, true);
    }

    /**
     * The selection a client event leaves the tree with. The client names the items it shows
     * selected after the event in {@code segments}, by id: on a multi-selection tree a modifier click
     * adds the clicked row to the selection or takes it out, and a Shift+click selects the rows from
     * the anchor, so the selection is more than the row the event is about. A single-selection tree,
     * or a client that names none, selects that row alone.
     */
    private static TreeItem[] selectionOf(DartTree tree, Event event, TreeItem item) {
        if (event.segments == null || (tree.getApi().style & SWT.MULTI) == 0) {
            return new TreeItem[] {item};
        }
        // A row just picked is shown; one selected before may have been hidden since by collapsing
        // its parent, and is still in the selection the tree holds.
        java.util.Map<Long, TreeItem> byId = new java.util.HashMap<>();
        for (TreeItem row : visibleItems(tree)) byId.put(FlutterBridge.id(row), row);
        for (TreeItem selected : tree.selection) byId.put(FlutterBridge.id(selected), selected);
        java.util.List<TreeItem> picked = new java.util.ArrayList<>(event.segments.length);
        for (int id : event.segments) {
            TreeItem selected = byId.get((long) id);
            if (selected != null) picked.add(selected);
        }
        return inRowOrder(tree, picked.toArray(new TreeItem[0]));
    }

    public static void sendExpand(DartTree dartTree, Event event, boolean expand) {
        TreeItem item = itemOf(dartTree, event);
        if (item == null) {
            return;
        }

        // A client whose Tree has an Expand listener keeps the item closed until it hears whether
        // the item is open, so every path below answers with the item's expanded state.
        if (item.getItemCount() == 0 || item.getExpanded() == expand) {
            answerExpanded(dartTree, item);
            return;
        }
        event.item = item;
        clearRowLocator(event);

        boolean applied = false;
        try {
            // Like a native tree, notify before the item opens: opening fills a virtual item's
            // first children through SetData, and a lazy viewer (JFace TreeViewer) only treats its
            // placeholder child as one, and asks for the real child count, while it has no data.
            dartTree.sendEvent(expand ? SWT.Expand : SWT.Collapse, event);
            if (item.isDisposed()) return;
            if (item.getItemCount() == 0) {
                VTreeItem value = ((DartTreeItem) item.getImpl()).getValue();
                value.setExpanded(expand);
                value.markDirty(VTreeItem.EXPANDED);
            } else {
                item.setExpanded(expand);
            }
            dartTree.getBridge().dirty(dartTree);
            applied = true;
        } finally {
            if (!applied && !item.isDisposed()) answerExpanded(dartTree, item);
        }
    }

    /** Sends {@code item}'s expanded state again, whether or not it changed. */
    private static void answerExpanded(DartTree dartTree, TreeItem item) {
        ((DartTreeItem) item.getImpl()).getValue().markDirty(VTreeItem.EXPANDED);
        dartTree.getBridge().dirty(dartTree);
    }

    /**
     * The client names the row by its visible index and says which button and click made the event;
     * once the item is resolved, the event carries the item alone, as a native tree's Selection,
     * DefaultSelection, Expand and Collapse do.
     */
    private static void clearRowLocator(Event event) {
        event.index = 0;
        event.button = 0;
        event.count = 0;
    }

    /**
     * Collapsing {@code item} drops the selected descendants it hides, as GTK does. When that leaves nothing
     * selected, the collapsed item becomes the selection and a Selection event names it, as on Win32 and GTK.
     */
    public static void selectCollapsedItem(DartTree tree, TreeItem item) {
        java.util.List<TreeItem> shown = new java.util.ArrayList<>();
        for (TreeItem selected : tree.selection) {
            if (!isUnder(selected, item)) shown.add(selected);
        }
        if (shown.size() == tree.selection.length) return;
        if (!shown.isEmpty()) {
            setSelection(tree, shown.toArray(new TreeItem[0]));
            return;
        }
        setSelection(tree, new TreeItem[] {item});
        Event event = new Event();
        event.item = item;
        tree.sendSelectionEvent(SWT.Selection, event, true);
    }

    private static boolean isUnder(TreeItem item, TreeItem ancestor) {
        for (TreeItem parent = item.getParentItem(); parent != null; parent = parent.getParentItem()) {
            if (parent == ancestor) return true;
        }
        return false;
    }

    /** Whether {@code item} is being described for the client while one of its ancestors is collapsed. */
    public static boolean isHiddenWhileSerializing(TreeItem item) {
        if (!Serializer.isWriting()) return false;
        for (TreeItem parent = item.getParentItem(); parent != null; parent = parent.getParentItem()) {
            if (!parent.getExpanded()) return true;
        }
        return false;
    }

    // The items of a Tree, or of a TreeItem, sit at items[itemsStart, itemsStart + itemCount) and every
    // other slot is null. An item goes in or out by moving the shorter side of the list, so removing the
    // first item clears its slot and advances itemsStart instead of shifting all the others.

    /** Where the item at {@code index} under {@code parentItem}, or at the root when it is null, sits in its items. */
    static int slot(DartTree tree, TreeItem parentItem, int index) {
        return startOf(tree, parentItem) + index;
    }

    /** {@code item}'s index among the {@code count} items that start at {@code items[start]}, or -1. */
    static int indexOf(TreeItem[] items, int start, int count, TreeItem item) {
        for (int i = 0; i < count; i++) {
            if (items[start + i] == item)
                return i;
        }
        return -1;
    }

    /** Puts {@code item} at {@code index} among the {@code count} items under {@code parentItem}; returns the new count. */
    static int insertItem(DartTree tree, TreeItem parentItem, TreeItem item, int index, int count) {
        TreeItem[] items = itemsOf(tree, parentItem);
        int start = startOf(tree, parentItem);
        if (start > 0 && index < count - index) {
            System.arraycopy(items, start, items, start - 1, index);
            start--;
        } else {
            if (start + count == items.length) {
                if (start > 0) {
                    moveToFront(items, start, count);
                    start = 0;
                } else {
                    items = java.util.Arrays.copyOf(items, items.length + 4);
                }
            }
            System.arraycopy(items, start + index, items, start + index + 1, count - index);
        }
        items[start + index] = item;
        setItems(tree, parentItem, items, start);
        return count + 1;
    }

    /** Takes {@code item} out of the {@code count} items under {@code parentItem}; returns the new count. */
    static int removeItem(DartTree tree, TreeItem parentItem, TreeItem item, int count) {
        TreeItem[] items = itemsOf(tree, parentItem);
        int start = startOf(tree, parentItem);
        int index = 0;
        while (index < count && items[start + index] != item)
            index++;
        if (index < count - 1 - index) {
            System.arraycopy(items, start, items, start + 1, index);
            items[start++] = null;
        } else {
            System.arraycopy(items, start + index + 1, items, start + index, count - 1 - index);
            items[start + count - 1] = null;
        }
        count--;
        setItems(tree, parentItem, items, count == 0 ? 0 : start);
        return count;
    }

    /**
     * Moves the items under {@code parentItem} to the front of their array, for code that indexes them from 0.
     * Whatever the item count is at the time: the slots past the last item are empty.
     */
    static void compactItems(DartTree tree, TreeItem parentItem) {
        if (parentItem != null) {
            compactItems((DartTreeItem) parentItem.getImpl());
        } else if (tree.itemsStart > 0) {
            moveToFront(tree.items, tree.itemsStart, tree.items.length - tree.itemsStart);
            tree.itemsStart = 0;
        }
    }

    /** Moves the children of {@code item} to the front of their array, for code that indexes them from 0. */
    static void compactItems(DartTreeItem item) {
        if (item.itemsStart > 0) {
            moveToFront(item.items, item.itemsStart, item.items.length - item.itemsStart);
            item.itemsStart = 0;
        }
    }

    private static void moveToFront(TreeItem[] items, int start, int count) {
        System.arraycopy(items, start, items, 0, count);
        java.util.Arrays.fill(items, count, start + count, null);
    }

    private static TreeItem[] itemsOf(DartTree tree, TreeItem parentItem) {
        return parentItem == null ? tree.items : ((DartTreeItem) parentItem.getImpl()).items;
    }

    private static int startOf(DartTree tree, TreeItem parentItem) {
        return parentItem == null ? tree.itemsStart : ((DartTreeItem) parentItem.getImpl()).itemsStart;
    }

    private static void setItems(DartTree tree, TreeItem parentItem, TreeItem[] items, int start) {
        if (parentItem == null) {
            tree.items = items;
            tree.itemsStart = start;
        } else {
            DartTreeItem owner = (DartTreeItem) parentItem.getImpl();
            owner.items = items;
            owner.itemsStart = start;
        }
    }

    public static void createItem(TreeItem item, long hParent, long hInsertAfter, long hItem) {
        if (item == null) {
            return;
        }
        // Count current non-null items first
        int currentSize = 0;
        TreeItem[] items = item.getItems();
        for (TreeItem existingItem : items) {
            if (existingItem != null) {
                currentSize++;
            }
        }

        // Determine insertion index based on hInsertAfter
        // hInsertAfter=0 means append at end
        // For non-zero hInsertAfter, insert AFTER that position (hence +1)
        int insertIndex = (hInsertAfter == 0) ? currentSize : (int) hInsertAfter + 1;

        // Bounds checking for insertion index
        if (insertIndex < 0) {
            insertIndex = 0;
        }

        // Ensure insertIndex doesn't exceed current size
        if (insertIndex > currentSize) {
            insertIndex = currentSize;
        }

        // Ensure array has enough capacity
        if (currentSize >= items.length) {
            TreeItem[] newItems = new TreeItem[items.length + 4];
            System.arraycopy(items, 0, newItems, 0, items.length);
            items = newItems;
        }

        // Find the actual position to insert at (accounting for null gaps)
        int actualInsertPos = 0;
        int nonNullCount = 0;

        // Find the position where we should insert
        for (int i = 0; i < items.length && nonNullCount < insertIndex; i++) {
            if (items[i] != null) {
                nonNullCount++;
            }
            if (nonNullCount == insertIndex) {
                actualInsertPos = i + 1;
                break;
            }
        }

        // If inserting at the end or array is empty, find first available slot
        if (insertIndex == currentSize || currentSize == 0) {
            actualInsertPos = 0;
            while (actualInsertPos < items.length && items[actualInsertPos] != null) {
                actualInsertPos++;
            }
        }

        // Insert the item at the determined position
        items[actualInsertPos] = item;

        // Send emptiness changed event if this is the first item
        if (currentSize == 0) {
            Event event = new Event();
            event.detail = 0;
            item.getImpl().sendEvent(TreeHelper.EMPTINESS_CHANGED, event);
        }
    }

    public static void createItem(TreeItem item, TreeItem parentItem, int index, Tree parent) {
        int count;
        TreeItem[] items;
        if (parentItem != null) {
            count = ((DartTreeItem) parentItem.getImpl()).getItemCount();
            items = ((DartTreeItem) parentItem.getImpl()).items;
        } else {
            count = ((DartTree) parent.getImpl()).getItemCount();
            items = ((DartTree) parent.getImpl()).items;
        }
        if (index == -1)
            index = count;
        if (!(0 <= index && index <= count))
            SWT.error(SWT.ERROR_INVALID_RANGE);

        items = ListItemsHelper.insertInCapacity(items, count, index, item);
        if (parentItem != null) {
            ((DartTreeItem) parentItem.getImpl()).items = items;
        } else {
            ((DartTree) parent.getImpl()).items = items;
        }

        ((DartTreeItem) item.getImpl()).items = new TreeItem[4];

        // The list that changed belongs to the parent item when there is one, and to the Tree when
        // the new item is at the root. Nothing else records it, and an unrecorded list is one the
        // far side is never told about.
        if (parentItem != null) {
            ((DartTreeItem) parentItem.getImpl()).getValue().markDirty(VTreeItem.ITEMS);
        } else if (parent.getImpl() instanceof DartTree) {
            ((DartTree) parent.getImpl()).getValue().markDirty(VTree.ITEMS);
        }

        // Only fire EmptinessChanged for root items when tree becomes non-empty
        if (parentItem == null) {
            int treeCount = parent.getImpl().getItemCount();
            if (treeCount == 1) {
                Event event = new Event();
                event.detail = 0;
                parent.getImpl().sendEvent(TreeHelper.EMPTINESS_CHANGED, event);
            }
        }
    }

    public static void removeAll(DartTreeItem treeItem) {
        /**
         * Performance optimization, switch off redraw for high amount of elements
         */
        boolean disableRedraw = treeItem.parent.getImpl().getItemCount() > 30;
        if (disableRedraw) {
            treeItem.parent.setRedraw(false);
        }
        try {
            TreeItem[] items = treeItem.items;
            if (items != null) {
                for (TreeItem item : items) {
                    if (item != null && !item.isDisposed()) {
                        item.getImpl().release(false);
                    }
                }
                treeItem.items = new TreeItem[4];
            }
        } finally {
            if (disableRedraw) {
                treeItem.parent.setRedraw(true);
            }
        }
    }

    /**
     * The row a client event is about. The client names it by id: its row index counts the rows it
     * shows, and the tree may have been rebuilt since (a filter refresh), putting another item at
     * that index. An id that no longer resolves is a row that is gone, not a reason to pick another.
     */
    private static TreeItem itemOf(DartTree tree, Event event) {
        if (event.itemId == 0) return getVisibleItemAtIndex(tree, event.index);
        for (TreeItem item : visibleItems(tree)) {
            if (FlutterBridge.id(item) == event.itemId) return item;
        }
        return null;
    }

    /**
     * Gets the visible TreeItem at the specified index from the tree.
     *
     * @param tree the DartTree instance
     * @param index the visual index of the item (0-based)
     * @return the TreeItem at the specified index, or null if invalid
     */
    private static TreeItem getVisibleItemAtIndex(DartTree tree, int index) {
        if (index < 0) {
            return null;
        }

        java.util.List<TreeItem> visibleItems = visibleItems(tree);

        // Check if index is valid
        if (index >= visibleItems.size()) {
            return null;
        }

        return visibleItems.get(index);
    }

    /** The items the tree shows as rows, in row order: the roots and the children of every expanded item. */
    /**
     * The row {@code item} is shown in, counting visible items from the top of the model; -1 when a
     * collapsed ancestor hides it. A flush counts a tree's rows once: owner draw asks every item it
     * writes for its bounds, and counting all rows for each item made painting a tree quadratic in
     * its rows.
     */
    static int visibleRow(DartTree tree, TreeItem item) {
        java.util.Map<TreeItem, Integer> rows = Serializer.oncePerTape(tree, () -> visibleRows(tree));
        Integer row = rows.get(item);
        return row == null ? -1 : row;
    }

    private static java.util.Map<TreeItem, Integer> visibleRows(DartTree tree) {
        java.util.List<TreeItem> items = visibleItems(tree);
        java.util.Map<TreeItem, Integer> rows = new java.util.IdentityHashMap<>(items.size() * 2);
        for (int i = 0; i < items.size(); i++) rows.put(items.get(i), i);
        return rows;
    }

    static java.util.List<TreeItem> visibleItems(DartTree tree) {
        java.util.List<TreeItem> visibleItems = new java.util.ArrayList<>();
        for (TreeItem rootItem : tree.getApi().getItems()) {
            collectVisibleItemsRecursive(rootItem, visibleItems);
        }
        return visibleItems;
    }

    /**
     * Recursively collects only visible (expanded) tree items in visual order.
     * This mimics the behavior of how items appear in the tree UI. A released item is skipped: while a Tree
     * is being disposed its items go one by one, and a Dispose listener of a later item (a TreeCursor moving
     * to its neighbour) still shows that neighbour.
     *
     * @param item   the current tree item
     * @param result the list to collect visible items into
     */
    private static void collectVisibleItemsRecursive(TreeItem item, java.util.List<TreeItem> result) {
        if (item.isDisposed()) {
            return;
        }
        result.add(item);
        if (item.getExpanded()) {
            for (TreeItem childItem : item.getItems()) {
                collectVisibleItemsRecursive(childItem, result);
            }
        }
    }

    public static void setItemCount(DartTreeItem treeItem, int count) {
        count = Math.max(0, count);
        int currentCount = treeItem.getItemCount();

        if (count == currentCount) return;

        if (count > currentCount) {
            // Need to add items
            for (int i = currentCount; i < count; i++) {
                new TreeItem(treeItem.getApi(), SWT.NONE);
            }
        } else {
            // Need to remove items (count < currentCount)
            int toRemove = currentCount - count;
            int removed = 0;

            // Remove from the end
            for (int i = treeItem.items.length - 1; i >= 0 && removed < toRemove; i--) {
                if (treeItem.items[i] != null) {
                    treeItem.items[i].dispose();
                    removed++;
                }
            }
        }
    }

    public static long findPrevius(Tree parent, int index) {
        if (parent == null)
            return 0;
        if (index < 0)
            SWT.error(SWT.ERROR_INVALID_RANGE);
        // Validate that index is not greater than item count
        int count = parent.getImpl().getItemCount();
        if (index > count)
            SWT.error(SWT.ERROR_INVALID_RANGE);
        return index;
    }

    public static long findPrevius(TreeItem parentItem, int index) {
        if (parentItem == null)
            return 0;
        if (index < 0)
            SWT.error(SWT.ERROR_INVALID_RANGE);
        // Validate that index is not greater than item count
        int count = parentItem.getImpl().getItemCount();
        if (index > count)
            SWT.error(SWT.ERROR_INVALID_RANGE);
        return 0; // ????? Maybe this is not neccessary
    }

    public static int indexOf(DartTree tree, TreeItem item) {
        TreeItem[] items = tree.items;
        if (items == null)
            return -1;
        int nonNullIndex = 0;
        for (int i = 0; i < items.length; i++) {
            if (items[i] != null) {
                if (items[i] == item) {
                    return nonNullIndex;
                }
                nonNullIndex++;
            }
        }
        return -1;
    }

    public static int indexOf(DartTreeItem tree, TreeItem item) {
        TreeItem[] items = tree.items;
        if (items == null)
            return -1;
        int nonNullIndex = 0;
        for (int i = 0; i < items.length; i++) {
            if (items[i] != null) {
                if (items[i] == item) {
                    return nonNullIndex;
                }
                nonNullIndex++;
            }
        }
        return -1;
    }

    public static void setItemCount(DartTree tree, int count) {
        int currentCount = tree.getItemCount();

        if (count == currentCount) return;

        if (count > currentCount) {
            // Need to add items
            for (int i = currentCount; i < count; i++) {
                new TreeItem(tree.getApi(), SWT.NONE);
            }
        } else {
            // Need to remove items (count < currentCount)
            int toRemove = currentCount - count;

            // Collect items to remove before disposing them
            // This prevents issues when dispose() modifies the items array
            java.util.List<TreeItem> itemsToRemove = new java.util.ArrayList<>();
            for (int i = tree.items.length - 1; i >= 0 && itemsToRemove.size() < toRemove; i--) {
                if (tree.items[i] != null) {
                    itemsToRemove.add(tree.items[i]);
                }
            }

            // Now dispose the collected items
            for (TreeItem item : itemsToRemove) {
                item.dispose();
            }
        }
    }

    /**
     * Handles a Modify event from Flutter and updates the text of the corresponding TreeItem.
     * 
     * @param tree the DartTree instance
     * @param event the event containing the index and text
     */
    public static void handleModify(DartTree tree, Event event) {
        if (event.text != null && event.index >= 0) {
            TreeItem item = getVisibleItemAtIndex(tree, event.index);
            if (item != null) {
                item.setText(event.text);
            }
        }
    }

    public static Image[] getImages(DartTreeItem item) {
        OwnerDraw drawn = ownerDraw(item);
        // A row with no image in any cell, and nothing an owner draws over it: there is nothing for
        // images to say that its absence does not.
        if (drawn == null && item.image == null && item.images == null) return null;
        int count = Math.max(1, item.parent.getColumnCount());
        Image[] result = ownImages(item, count);
        if (drawn != null) {
            // What the row shows until its overlay does; getPaintedImages names what it then leaves.
            for (int i = 0; i < count; i++) {
                if (drawn.suppressed[i] || result[i] == null) {
                    result[i] = dartImageOrNull(drawn.images[i]);
                }
            }
        }
        // A single column showing the item's own image says nothing image does not: the client
        // reads the tree column's icon from image when images is absent.
        if (count == 1 && result[0] == item.image) return null;
        return result;
    }

    /**
     * The columns whose image the row's overlay paints: null for a row that is not owner-drawn, empty
     * while no overlay draws it.
     */
    public static int[] getPaintedImages(DartTreeItem item) {
        OwnerDraw drawn = ownerDraw(item);
        if (drawn == null) {
            return null;
        }
        if (!OwnerDrawOverlay.owns(item.getApi())) {
            return new int[0];
        }
        Image[] own = ownImages(item, drawn.suppressed.length);
        int[] painted = new int[drawn.suppressed.length];
        int count = 0;
        for (int i = 0; i < drawn.suppressed.length; i++) {
            if (drawn.suppressed[i] || own[i] == null) {
                painted[count++] = i;
            }
        }
        return java.util.Arrays.copyOf(painted, count);
    }

    /**
     * The columns whose text the row's overlay paints: null for a row that is not owner-drawn, and
     * empty for one no overlay draws yet, which is what makes the client mount one.
     */
    public static int[] getPaintedTexts(DartTreeItem item) {
        OwnerDraw drawn = ownerDraw(item);
        if (drawn == null) {
            return null;
        }
        if (!OwnerDrawOverlay.owns(item.getApi())) {
            return new int[0];
        }
        int[] painted = new int[drawn.suppressed.length];
        int count = 0;
        for (int i = 0; i < drawn.suppressed.length; i++) {
            if (overlayOwnsText(item, drawn, i)) {
                painted[count++] = i;
            }
        }
        return java.util.Arrays.copyOf(painted, count);
    }

    /**
     * Names every row's owner-drawn content, which only a repaint announces. Only rows already
     * materialised: walking a virtual tree's items would create them.
     */
    /** How long after the last repaint the rows it left out are captured. */
    static final int OWNER_DRAW_SETTLE_MS = OwnerDrawRowsLeft.SETTLE_MS;

    /**
     * A repaint captures the rows on screen and a screenful above and below them, as native SWT
     * paints only the rows it exposes; the rest are captured once the repaints have stopped for
     * {@link #OWNER_DRAW_SETTLE_MS}, and as a scroll brings them on screen. A tree resized on every
     * step of a drag then runs the PaintItem listener for the rows shown, not for all of them.
     */
    static void nameOwnerDrawnCells(DartTree tree) {
        if (tree.items == null) {
            return;
        }
        int[] band = shownBand(tree);
        int rows = nameShownRows(tree.items, 0, band[0], band[1], 0, 0);
        if (band[0] > 0 || rows > band[1] || hasHiddenRows(tree.items)) {
            nameRowsLeftLater(tree);
        }
    }

    /**
     * What the owner-draw events of {@code tree}'s rows are made from besides the rows themselves
     * ({@link OwnerDrawOverlay#paint}): where the cells start (the edge gap rounded up), the row
     * height, the rows a repaint names, the sideways scroll, the columns' widths and order, and the
     * header's height. Its width is not among them: a tree with no columns is painted with no right
     * edge, so a resize that changes none of these leaves every row's painting as it is (see
     * {@link ControlHelper#markResized}).
     */
    static long[] ownerDrawInputs(DartTree tree) {
        Tree api = tree.getApi();
        int columns = api.getColumnCount();
        int[] band = shownBand(tree);
        long[] inputs = new long[7 + 2 * columns];
        inputs[0] = (long) Math.ceil(dev.equo.swt.size.TreeSizes.getRowLeft(tree));
        inputs[1] = tree.getItemHeight();
        inputs[2] = band[0];
        inputs[3] = band[1];
        inputs[4] = scrollOffsetX(tree);
        inputs[5] = columns;
        inputs[6] = tree.getHeaderHeight();
        int[] order = columns == 0 ? new int[0] : api.getColumnOrder();
        for (int i = 0; i < columns; i++) {
            inputs[7 + 2 * i] = api.getColumn(i).getWidth();
            inputs[8 + 2 * i] = order[i];
        }
        return inputs;
    }

    private static boolean namesRowsScrolledIn(DartTree tree) {
        return tree.ownerDrawRowsLeft != null && tree.items != null && tree.hooks(SWT.PaintItem);
    }

    /**
     * While rows are left to name, a scroll names the rows it brings into the band {@code before}
     * did not hold. A row it only moves keeps its overlay, drawn in the row's own coordinates.
     */
    private static void nameRowsScrolledIn(DartTree tree, int[] before) {
        if (before == null || !namesRowsScrolledIn(tree)) return;
        int[] band = shownBand(tree);
        nameShownRows(tree.items, 0, band[0], band[1], before[0], before[1]);
        nameRowsLeftLater(tree);
    }

    /** The rows a repaint names at once, as visible row numbers from the first to below the second. */
    private static int[] shownBand(DartTree tree) {
        int itemHeight = Math.max(1, tree.getItemHeight());
        int page = viewportHeight(tree) / itemHeight + 1;
        int top = scrollOffsetY(tree) / itemHeight;
        return new int[] { Math.max(0, top - page), top + 2 * page };
    }

    /**
     * Names the rows numbered from {@code first} to below {@code end} but those from {@code skipFrom}
     * to below {@code skipTo}, counting down from {@code row}; returns the row after the last.
     */
    private static int nameShownRows(TreeItem[] items, int row, int first, int end, int skipFrom, int skipTo) {
        for (TreeItem item : items) {
            if (item == null || item.isDisposed() || !(item.getImpl() instanceof DartTreeItem)) {
                continue;
            }
            DartTreeItem impl = (DartTreeItem) item.getImpl();
            if (row >= first && row < end && (row < skipFrom || row >= skipTo)) {
                nameOwnerDrawnCells(impl);
            }
            row++;
            if (impl.items != null && item.getExpanded()) {
                row = nameShownRows(impl.items, row, first, end, skipFrom, skipTo);
            }
        }
        return row;
    }

    private static boolean hasHiddenRows(TreeItem[] items) {
        for (TreeItem item : items) {
            if (item == null || item.isDisposed() || !(item.getImpl() instanceof DartTreeItem)) {
                continue;
            }
            TreeItem[] children = ((DartTreeItem) item.getImpl()).items;
            if (children == null) {
                continue;
            }
            if (!item.getExpanded()) {
                for (TreeItem child : children) {
                    if (child != null) return true;
                }
            } else if (hasHiddenRows(children)) {
                return true;
            }
        }
        return false;
    }

    private static void nameRowsLeftLater(DartTree tree) {
        if (tree.ownerDrawRowsLeft == null) {
            tree.ownerDrawRowsLeft = new OwnerDrawRowsLeft(tree.getDisplay(),
                    () -> tree.getApi().isDisposed() ? null : rowsLeftOut(tree),
                    row -> nameOwnerDrawnCells((DartTreeItem) row.getImpl()),
                    () -> tree.ownerDrawRowsLeft = null);
        }
        ((OwnerDrawRowsLeft) tree.ownerDrawRowsLeft).arm();
    }

    /**
     * Every row but those in the band shown now, the children of collapsed rows included. The band was
     * named by the repaint that left the rest out, or by a scroll since.
     */
    private static java.util.List<TreeItem> rowsLeftOut(DartTree tree) {
        java.util.List<TreeItem> rows = new java.util.ArrayList<>();
        if (tree.items != null) {
            int[] band = shownBand(tree);
            collectRowsLeftOut(tree.items, 0, band[0], band[1], rows);
        }
        return rows;
    }

    /**
     * Adds the rows outside the visible row numbers {@code first} to below {@code end}, numbering
     * from {@code row}, or every row when {@code row} is negative (under a collapsed row); returns
     * the visible row number after the last.
     */
    private static int collectRowsLeftOut(TreeItem[] items, int row, int first, int end, java.util.List<TreeItem> rows) {
        for (TreeItem item : items) {
            if (item == null || item.isDisposed() || !(item.getImpl() instanceof DartTreeItem)) continue;
            if (row < first || row >= end) rows.add(item);
            TreeItem[] children = ((DartTreeItem) item.getImpl()).items;
            int next = row < 0 ? row : row + 1;
            if (children != null) {
                int under = collectRowsLeftOut(children, next >= 0 && item.getExpanded() ? next : -1, first, end, rows);
                if (next >= 0 && item.getExpanded()) next = under;
            }
            row = next;
        }
        return row;
    }

    static void nameOwnerDrawnCells(DartTreeItem item) {
        item.getValue().markOwnerDrawnCellsDirty();
    }

    /** The rows on screen: the expanded rows from the one at the top, as many as the view holds. */
    private static java.util.Set<Item> shownRows(DartTree tree) {
        java.util.Set<Item> shown = java.util.Collections.newSetFromMap(new java.util.IdentityHashMap<>());
        if (tree.items == null) return shown;
        int itemHeight = Math.max(1, tree.getItemHeight());
        int top = scrollOffsetY(tree) / itemHeight;
        collectShown(tree.items, 0, top, top + viewportHeight(tree) / itemHeight + 1, shown);
        return shown;
    }

    /** Adds the rows numbered from {@code first} to below {@code end}, counting from {@code row}; returns the row after the last. */
    private static int collectShown(TreeItem[] items, int row, int first, int end, java.util.Set<Item> shown) {
        for (TreeItem item : items) {
            if (row >= end) return row;
            if (item == null || item.isDisposed() || !(item.getImpl() instanceof DartTreeItem)) continue;
            if (row >= first) shown.add(item);
            row++;
            DartTreeItem impl = (DartTreeItem) item.getImpl();
            if (impl.items != null && item.getExpanded()) row = collectShown(impl.items, row, first, end, shown);
        }
        return row;
    }

    /**
     * Expanding or collapsing an item moves the rows under the tree's child controls. Natively the
     * tree repaints with its children, and a child placed on a row (TreeCursor) checks its row in
     * that Paint; a hidden child gets none. The tree itself is not repainted: Flutter lays out its rows.
     */
    static void redrawChildren(DartTree tree) {
        for (Control child : tree._getChildren()) {
            if (child.isVisible()) child.redraw();
        }
    }

    public static String[] getTexts(DartTreeItem item) {
        OwnerDraw drawn = ownerDraw(item);
        if (drawn == null) {
            String[] strings = item.strings;
            // A row whose only text is its item's text says nothing texts adds: the client reads
            // the first column's text from text when texts is absent.
            if (strings != null && strings.length == 1 && java.util.Objects.equals(strings[0], item.text)) return null;
            return strings;
        }
        String[] result = new String[drawn.suppressed.length];
        for (int i = 0; i < result.length; i++) {
            result[i] = overlayOwnsText(item, drawn, i) ? drawn.texts[i] : ownText(item, i);
        }
        if (result.length == 1 && java.util.Objects.equals(result[0], item.text)) return null;
        return result;
    }

    /**
     * Whether cell {@code index}'s text belongs to the row's overlay rather than to the model. The
     * render side reads this to decide which cells not to paint, so it has to agree with what
     * {@link #getTexts(DartTreeItem)} hands it: the model wins when the app did not suppress the
     * foreground and has its own text, and also when the listener asked to draw text but produced
     * none — that leaves the overlay with no text op, so a cell marked as the overlay's would be
     * suppressed on both sides and show nothing.
     */
    private static boolean overlayOwnsText(DartTreeItem item, OwnerDraw drawn, int index) {
        String own = ownText(item, index);
        if (!drawn.suppressed[index] && own != null) {
            return false;
        }
        String captured = drawn.texts[index];
        boolean drewNoText = captured == null || captured.isEmpty();
        return !(drewNoText && drawn.textDrawn[index] && own != null && !own.isEmpty());
    }

    /** Column {@code i}'s model text, or null when the model has none for it. */
    private static String ownText(DartTreeItem item, int i) {
        String[] model = item.strings;
        String own = model != null && i < model.length ? model[i] : null;
        // An empty cell is the absence of a model value, not a value of "". setText(1, s) on a
        // fresh item builds the whole array and seeds strings[0] from the (empty) text, so an
        // owner-drawn column 0 always has one -- treating it as a value would let it outrank
        // what the PaintItem listener drew, which is the only content such a cell ever has.
        if (own != null && own.isEmpty()) {
            own = null;
        }
        // setText(0, s) leaves `strings` null and keeps the label in `text`, so column 0's model
        // value can live there alone.
        if (i == 0 && own == null && item.text != null && !item.text.isEmpty()) {
            own = item.text;
        }
        return own;
    }

    public static void setImages(Image[] value, DartTreeItem item) {
        item.images = value;
        if (value != null && value.length > 0) {
            item.image = value[0];
        }
    }

    /** Whether every row of {@code tree} keeps an icon slot in its first column. */
    public static boolean keepsFirstColumnImageSlot(Tree tree) {
        return ((DartTree) tree.getImpl()).firstColumnImage;
    }

    /**
     * Once a first-column image is set, every row of the tree, at every level, keeps that icon slot.
     * Answers true when this call gave the tree the slot, so the caller sends the tree again.
     */
    public static boolean keepFirstColumnImageSlot(DartTreeItem item, int index, Image image) {
        DartTree tree = (DartTree) item.parent.getImpl();
        if (index != 0 || image == null || tree.firstColumnImage)
            return false;
        tree.firstColumnImage = true;
        return true;
    }

    /**
     * A tree with no root items left drops the first column's icon slot, as Win32 does. Answers true
     * when this call took the slot away, so the caller sends the tree again.
     */
    public static boolean dropFirstColumnImageSlotIfEmpty(DartTree tree) {
        if (tree.itemCount != 0 || !tree.firstColumnImage)
            return false;
        tree.firstColumnImage = false;
        return true;
    }

    private static Image[] ownImages(DartTreeItem item, int count) {
        Image[] result = new Image[count];
        Image[] rowImages = item.images;
        if (rowImages != null) {
            for (int i = 0; i < count; i++) {
                result[i] = dartImageOrNull(i < rowImages.length ? rowImages[i] : null);
            }
        } else {
            result[0] = dartImageOrNull(item.image);
        }
        return result;
    }

    /** What an SWT.PaintItem listener actually drew into each cell of one item. */
    private static final class OwnerDraw {

        final String[] texts;

        final boolean[] textDrawn;

        final Image[] images;

        final boolean[] suppressed;

        OwnerDraw(String[] texts, boolean[] textDrawn, Image[] images, boolean[] suppressed) {
            this.texts = texts;
            this.textDrawn = textDrawn;
            this.images = images;
            this.suppressed = suppressed;
        }
    }

    private static OwnerDraw ownerDraw(DartTreeItem item) {
        if (!((DartWidget) item.parent.getImpl()).hooks(SWT.PaintItem)) {
            return null;
        }
        // Capturing runs the app's SWT.PaintItem listener once per cell. Native SWT runs it once per
        // cell per paint; both texts and images are derived from one capture, so one payload gets one.
        return Serializer.oncePerPayload(item, () -> captureOwnerDraw(item));
    }

    private static OwnerDraw captureOwnerDraw(DartTreeItem item) {
        int count = Math.max(1, item.parent.getColumnCount());
        DartWidget parent = (DartWidget) item.parent.getImpl();
        Image[] own = ownImages(item, count);

        String[] texts = new String[count];
        boolean[] textDrawn = new boolean[count];
        Image[] images = new Image[count];
        boolean[] suppressed;
        GC gc = OwnerDrawOverlay.eventGc(item.parent);
        DartGC dartGc = (DartGC) gc.getImpl();
        // This GC only ever draws through textCapture/imageCapture below -- Flutter never
        // learns it exists, so its dispose must not tell Flutter otherwise.
        dartGc.silentDispose = true;
        DartTree tree = (DartTree) item.parent.getImpl();
        int itemHeight = tree.getItemHeight();
        try {
            // Seeded with the theme's row, not the measured one: a listener that adds to the height
            // it is handed then asks for the same row every time.
            int measured = measureCells(item, parent, count, gc, TreeSizes.getItemHeight(tree));
            if (measured > 0) {
                // The first height the listeners ask for replaces the theme's row, never below one
                // text line: they place what they paint from the row's top for a row that tall.
                // After that it only grows, as SWT keeps a Tree's row at the tallest it measured.
                int height = Math.max(measured, lineHeight(tree));
                boolean changes = tree.ownerDrawItemHeight == 0 ? height != itemHeight : height > tree.ownerDrawItemHeight;
                if (changes) {
                    tree.ownerDrawItemHeight = height;
                    tree.getValue().markDirty(VTree.OWNER_DRAW_ITEM_HEIGHT);
                    itemHeight = height;
                }
            }
            suppressed = suppressedForegrounds(item, parent, count, gc);
            for (int i = 0; i < count; i++) {
                if (OwnerDrawOverlay.isHiddenColumn(item.parent, i) || (!suppressed[i] && own[i] != null)) {
                    continue;
                }
                StringBuilder text = new StringBuilder();
                boolean[] drewText = new boolean[1];
                Image[] image = new Image[1];
                dartGc.textCapture = drawn -> {
                    drewText[0] = true;
                    if (drawn != null)
                        text.append(drawn);
                };
                dartGc.imageCapture = drawn -> image[0] = GraphicsUtils.copyImage(item.getDisplay(), drawn);
                Event event = new Event();
                event.item = item.getApi();
                event.index = i;
                event.gc = gc;
                event.height = itemHeight;
                parent.sendEvent(SWT.PaintItem, event);
                texts[i] = text.toString();
                textDrawn[i] = drewText[0];
                images[i] = image[0];
            }
        } finally {
            dartGc.textCapture = null;
            dartGc.imageCapture = null;
            gc.dispose();
        }
        if (OwnerDrawOverlay.isListening(item.getApi())
                || OwnerDrawOverlay.paintAhead(item.parent, item.getApi(), () -> shownRows(tree))) {
            OwnerDrawOverlay.paint(item.parent, item.getApi(), count);
        }
        return new OwnerDraw(texts, textDrawn, images, suppressed);
    }

    /**
     * Native SWT measures a cell before it erases or paints it, so an owner-drawing app is free to
     * compute its cell layout in {@code measure()} and read it back in {@code paint()}. A capture
     * that only paints leaves that layout uninitialised and the app's own paint code fails on it.
     *
     * <p>Returns the tallest height a listener set for a cell: an owner-drawing app raises it to fit
     * a multi-line row (the same shape CDT's project-template chooser draws in a Table), or lowers it
     * to the height of what it draws. A cell whose listener leaves the height it was handed asks for
     * none. Returns 0 when no listener sets one.
     */
    private static int measureCells(DartTreeItem item, DartWidget parent, int count, GC gc, int themeHeight) {
        if (!parent.hooks(SWT.MeasureItem)) {
            return 0;
        }
        int measured = 0;
        for (int i = 0; i < count; i++) {
            if (OwnerDrawOverlay.isHiddenColumn(item.parent, i)) continue;
            Event event = new Event();
            event.item = item.getApi();
            event.index = i;
            event.gc = gc;
            event.height = themeHeight;
            parent.sendEvent(SWT.MeasureItem, event);
            if (event.height != themeHeight) measured = Math.max(measured, event.height);
        }
        return measured;
    }

    /**
     * The height of {@code tree}'s rows: the theme's, or the one its SWT.MeasureItem listeners asked
     * for ({@code ownerDrawItemHeight}), sent to the client as {@code VTree.ownerDrawItemHeight}.
     */
    public static int getItemHeight(DartTree tree) {
        return tree.ownerDrawItemHeight > 0 ? tree.ownerDrawItemHeight : TreeSizes.getItemHeight(tree);
    }

    /** One line of {@code tree}'s text and the row's padding: the shortest a row is. */
    private static int lineHeight(DartTree tree) {
        Font font = tree.getFont();
        TextStyle style = Config.getConfigFlags().use_swt_fonts && tree.getExplicitFont() != null
                ? TextStyle.from(font)
                : TreeItemTheme.get().textStyle().withStyleFrom(font);
        return (int) Math.ceil(FontMetricsUtil.getFontSize("Ag", style).y() + TreeSizes.ROW_PADDING_VERTICAL);
    }

    /**
     * Asks the SWT.EraseItem listeners which cells they paint themselves. An owner-drawing app
     * clears SWT.FOREGROUND there to mean "do not paint this item's own text/image, I will paint
     * it" -- Eclipse's QuickAccessEntry.erase() does exactly {@code detail &= ~SWT.FOREGROUND}.
     */
    private static boolean[] suppressedForegrounds(DartTreeItem item, DartWidget parent, int count, GC gc) {
        boolean[] suppressed = new boolean[count];
        if (!parent.hooks(SWT.EraseItem)) {
            return suppressed;
        }
        for (int i = 0; i < count; i++) {
            if (OwnerDrawOverlay.isHiddenColumn(item.parent, i)) continue;
            Event event = new Event();
            event.item = item.getApi();
            event.index = i;
            // Native SWT always hands an EraseItem listener a GC, and an owner-drawing app is
            // free to read it (gc.isClipped(), gc.getClipping()) before answering.
            event.gc = gc;
            event.detail = SWT.FOREGROUND | SWT.BACKGROUND;
            parent.sendEvent(SWT.EraseItem, event);
            suppressed[i] = (event.detail & SWT.FOREGROUND) == 0;
        }
        return suppressed;
    }

    private static Image dartImageOrNull(Image img) {
        if (img == null)
            return null;
        if (img.getImpl() instanceof DartImage)
            return img;
        return img;
    }
}
