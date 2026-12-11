package org.eclipse.swt.widgets;

import dev.equo.swt.Config;
import dev.equo.swt.Serializer;
import dev.equo.swt.size.TableSizes;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.DartGC;
import org.eclipse.swt.graphics.DartImage;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.GraphicsUtils;
import org.eclipse.swt.graphics.Image;

import java.util.Arrays;
import java.util.stream.IntStream;
import java.lang.reflect.Array;

public class TableHelper {

    /**
     * How far Flutter has scrolled the table sideways, which one whose columns are wider than it does
     * with H_SCROLL. Cell bounds are in the table's client area, as natively, so they move left by this much.
     */
    public static int scrollOffsetX(DartTable table) {
        return table.scrollOffsetX;
    }

    /**
     * A row of a table without columns was given what it shows, {@code width} wide: the one cell grows to hold
     * it, as Win32 and Cocoa grow their one column to the widest row. GTK stretches it across the table.
     */
    static boolean growColumnlessWidth(DartTable table, int width) {
        if (width <= table.columnlessWidth) return false;
        table.columnlessWidth = width;
        return true;
    }

    /** The one cell of a table without columns was measured again, {@code widest} being its widest row. */
    static boolean setColumnlessWidth(DartTable table, int widest) {
        table.columnlessWidth = widest;
        return true;
    }

    /** The width the first cell's image and text take in a row. */
    static int contentWidth(TableItem item) {
        return TableSizes.getCellContentWidth(item);
    }

    /**
     * Flutter scrolled the table. The top index Flutter is sent is read from here, so describing the table
     * again does not move it back to where the API last put it. A scroll the user made carries the detail
     * Flutter gives it ({@code SWT.PAGE_UP} or {@code SWT.PAGE_DOWN}, as Win32 reports the wheel) and is a
     * Selection on the vertical ScrollBar; a scroll the API asked for carries {@code SWT.NONE} and is not.
     */
    public static void recordScrollOffset(DartTable table, Event event) {
        table.scrollOffsetX = Math.max(0, event.x);
        int before = table.scrollOffset;
        int[] band = namesRowsScrolledIn(table) ? shownBand(table) : null;
        table.scrollOffset = Math.max(0, event.y);
        nameRowsScrolledIn(table, band);
        if (table.scrollOffset == before) return;
        DartScrollBar bar = followTopIndex(table);
        if (bar == null || event.detail == SWT.NONE) return;
        Event selection = new Event();
        selection.detail = event.detail;
        bar.sendSelectionEvent(SWT.Selection, selection, true);
    }

    /** The vertical ScrollBar's selection is the top index, as Win32 counts a table's bar in rows. */
    private static DartScrollBar followTopIndex(DartTable table) {
        if (table.verticalBar == null) return null;
        DartScrollBar bar = (DartScrollBar) table.verticalBar.getImpl();
        bar.selection = getTopIndex(table);
        return bar;
    }

    /**
     * Whether a row is measured in the font the application gave it or its table, and not the theme's.
     * Read by the emitted {@code TableSizes} and {@code TableItemSizes}.
     */
    public static boolean usesApplicationFont(DartTableItem item) {
        return Config.getConfigFlags().use_swt_fonts
            && (item.getExplicitFont() != null || ((DartTable) item.getParent().getImpl()).getExplicitFont() != null);
    }

    /**
     * The height every row is laid out at: the font line, or the tallest row an {@code SWT.MeasureItem}
     * listener asked for above it, as native SWT reports it.
     */
    public static int getItemHeight(DartTable table) {
        return Math.max(fontLineHeight(table), table.ownerDrawItemHeight);
    }

    /**
     * The height {@code SWT.MeasureItem} listeners are handed: the row before any of them raised it,
     * so one that adds to the height it is given asks for the same row every time.
     */
    static int measureSeed(DartTable table) {
        return table.ownerDrawItemHeight == 0 ? table.getItemHeight() : fontLineHeight(table);
    }

    private static int fontLineHeight(DartTable table) {
        TableItem first = table.items == null || table.getItemCount() == 0 ? null : table.items[0];
        return first == null || first.isDisposed() || DisplayHelper.compactRows(table.getDisplay())
                ? TableSizes.getItemHeight(table)
                : Sizes.computeSize((DartTableItem) first.getImpl(), SWT.DEFAULT, SWT.DEFAULT, true).y;
    }

    /**
     * How far the rows are scrolled, never past the point where the last row is shown. The rows are laid out
     * and scrolled on the Dart side, so this is what the row at the top, a row's bounds and API scrolling are
     * computed from.
     */
    public static int scrollOffsetY(DartTable table) {
        // A table never scrolled is not measured: measuring a row asks a virtual table for its data.
        if (table.scrollOffset == 0) return 0;
        return Math.min(table.scrollOffset, maxScrollOffset(table, Math.max(1, table.getItemHeight())));
    }

    /**
     * The rows or the table's height changed: a scroll past where the rows now end stops at their end.
     * The offset is always kept where it stops, so the row it was at is the top index the client holds.
     */
    public static void keepScrollInRows(DartTable table) {
        if (table.scrollOffset == 0) return;
        int topIndex = table.scrollOffset / Math.max(1, table.getItemHeight());
        table.scrollOffset = scrollOffsetY(table);
        followTopIndex(table);
        if (table.getValue().getTopIndex() != topIndex) table.getValue().markDirty(VTable.TOP_INDEX);
    }

    /** The index of the row at the top; 0 for an empty table. */
    public static int getTopIndex(DartTable table) {
        if (table.getItemCount() == 0) return 0;
        return Math.min(scrollOffsetY(table) / Math.max(1, table.getItemHeight()), table.getItemCount() - 1);
    }

    /**
     * Scrolls so that row {@code index} is at the top, or as near as the rows below it allow. An index before
     * the first row is the first one and an index past the last row is the last one, as on Win32. The
     * platforms differ there: Cocoa goes to the top for an index past the last row, and GTK reports the index
     * it was given whether or not the rows can scroll that far.
     */
    public static void setTopIndex(DartTable table, int index) {
        if (table.getItemCount() == 0) return;
        scrollToRow(table, Math.max(0, Math.min(index, table.getItemCount() - 1)));
    }

    /**
     * The row {@code setSelection(TableItem[])} scrolls to, out of {@code count} selected {@code indices}
     * in the order their items were given: the first row of the selection, as on Win32 and GTK. Cocoa shows
     * the last item given.
     */
    public static int rowToShowForSelection(int[] indices, int count) {
        return Arrays.stream(indices, 0, count).min().getAsInt();
    }

    /**
     * Scrolls the least that shows all of row {@code index}; a row already shown does not scroll. A table
     * not laid out yet shows every row, as Cocoa makes it when its view has no size, so it does not scroll.
     */
    public static void showIndex(DartTable table, int index) {
        if (!(0 <= index && index < table.getItemCount())) return;
        int viewport = viewportHeight(table);
        if (viewport <= 0) return;
        int itemHeight = Math.max(1, table.getItemHeight());
        int offset = scrollOffsetY(table);
        if (index * itemHeight < offset) {
            scrollToRow(table, index);
        } else if ((index + 1) * itemHeight > offset + viewport) {
            scrollToRow(table, Math.max(0, index + 1 - Math.max(1, viewport / itemHeight)));
        }
    }

    /**
     * Flutter is told which row to bring to the top and clamps the distance itself; Java records the distance
     * it will end at, so what the API reads back right away is where the table will be.
     */
    private static void scrollToRow(DartTable table, int row) {
        int itemHeight = Math.max(1, table.getItemHeight());
        int[] band = namesRowsScrolledIn(table) ? shownBand(table) : null;
        int topIndex = getTopIndex(table);
        table.scrollOffset = Math.min(row * itemHeight, maxScrollOffset(table, itemHeight));
        nameRowsScrolledIn(table, band);
        followTopIndex(table);
        if (getTopIndex(table) != topIndex)
            table.getValue().markDirty(VTable.TOP_INDEX);
    }

    /** The height the rows scroll in: Flutter's scroll bars float over the rows and take none of it. */
    private static int viewportHeight(DartTable table) {
        return Math.max(0, table.getBounds().height - table.getHeaderHeight());
    }

    private static int maxScrollOffset(DartTable table, int itemHeight) {
        return Math.max(0, table.getItemCount() * itemHeight - viewportHeight(table));
    }

    /** A column is about to be inserted: the image of the first cell moves into the images of the cells. */
    public static void keepFirstImage(TableItem item, int columnsBefore) {
        DartTableItem impl = (DartTableItem) item.getImpl();
        if (impl.images == null && impl.image != null) {
            impl.images = new Image[columnsBefore];
            impl.images[0] = impl.image;
        }
    }

    /** The selected rows, in row order; the caller may keep or change the array. */
    public static int[] selectionIndices(DartTable table) {
        return table.selection == null ? new int[0] : table.selection.clone();
    }

    /** The first {@code count} of {@code indices} become the selection. */
    public static void replaceSelection(DartTable table, int[] indices, int count) {
        setSelectionIfChanged(table, Arrays.copyOf(indices, count));
    }

    /** The rows changed: a selected row that is no longer one is dropped from the selection. */
    public static void keepSelectionInRows(DartTable table) {
        int[] selection = table.selection;
        if (selection == null) return;
        int rows = table.getItemCount();
        int kept = 0;
        for (int index : selection)
            if (index < rows) kept++;
        if (kept < selection.length) {
            int[] next = new int[kept];
            for (int i = 0, j = 0; i < selection.length; i++)
                if (selection[i] < rows) next[j++] = selection[i];
            setSelectionIfChanged(table, next);
        }
    }

    public static void selectAll(DartTable table, int itemCount) {
        int[] all = new int[itemCount];
        for (int i = 0; i < itemCount; i++) {
            all[i] = i;
        }
        setSelectionIfChanged(table, all);
    }

    /**
     * Hooks {@link ClickSelection} the first time the Table sees a click, and -- when replacing an
     * *existing* single-row selection with a different row -- moves the raw selection array to the
     * clicked row right away, matching native SWT. A hand-rolled {@code MouseDown} listener that
     * resolves "which row" via {@code getSelection()} instead of hit-testing its own coordinates
     * depends on this.
     * <p>
     * A cold start (no selection yet) must stay deferred instead: JFace's default cell-editor
     * activation strategy is an equally early {@code MouseDown} listener gated on
     * {@code getStructuredSelection().size() == 1}, and moving the array eagerly here would flip
     * that count from 0 to 1 before JFace's listener sees it -- see {@link ClickSelection}.
     */
    public static void handleMouseDownSelection(DartTable table, Event event) {
        if (event.button != 1 && event.button != 3)
            return;
        if (event.segments == null || event.segments.length == 0)
            return;
        int index = event.segments[0];
        if (index < 0 || index >= table.getItemCount())
            return;
        int[] current = table.selection;
        boolean sameSingleRow = current.length == 1 && current[0] == index;
        boolean hadExistingSelection = current.length > 0;
        event.data = sameSingleRow;
        if (!sameSingleRow && hadExistingSelection) {
            table.setSelection(new int[] { index });
        }
        Table api = table.getApi();
        for (Listener listener : api.getListeners(SWT.MouseDown)) {
            if (listener instanceof ClickSelection)
                return;
        }
        // Hooked during this very dispatch, so it also runs for the click that installed it:
        // EventTable appends, and its send loop re-reads the listener array on every step.
        api.addListener(SWT.MouseDown, new ClickSelection(table));
    }

    /**
     * Fires the Selection event for the row a click landed on, behind every MouseDown listener the
     * application put on the Table -- see {@link #handleMouseDownSelection}. Covers the cold-start
     * case that method deliberately leaves alone: table.selection may still be empty here, so
     * sendSelection() below both applies it and fires the notification, same as before this class
     * existed at all.
     */
    private static final class ClickSelection implements Listener {

        private final DartTable table;

        ClickSelection(DartTable table) {
            this.table = table;
        }

        @Override
        public void handleEvent(Event event) {
            if (table.isDisposed())
                return;
            if (event.button != 1 && event.button != 3)
                return;
            if (event.segments == null || event.segments.length == 0)
                return;
            int index = event.segments[0];
            if (index < 0 || index >= table.getItemCount())
                return;
            if (Boolean.TRUE.equals(event.data))
                return;
            // The Selection rides on its own Event: sendSelectionEvent() rewrites the type of the
            // Event it is handed and EventTable's send loop re-reads that type on every step, so
            // passing the in-flight MouseDown event would leave it typed SWT.Selection and drop
            // every MouseDown listener still behind this one.
            // A native Table's click Selection names the item and nothing about the click itself, but
            // for the button still held: its stateMask carries it, as the event fires before release.
            Event selection = new Event();
            selection.segments = event.segments;
            selection.detail = event.detail;
            selection.stateMask = event.stateMask | buttonMask(event.button);
            selection.time = event.time;
            sendSelection(table, selection, SWT.Selection);
        }
    }

    /** The stateMask bit of a held mouse button; SWT's BUTTON4 and BUTTON5 do not follow BUTTON3. */
    static int buttonMask(int button) {
        switch (button) {
            case 1: return SWT.BUTTON1;
            case 2: return SWT.BUTTON2;
            case 3: return SWT.BUTTON3;
            case 4: return SWT.BUTTON4;
            case 5: return SWT.BUTTON5;
            default: return 0;
        }
    }

    /**
     * What the platform's table does with a key no listener vetoed. Enter is the selected row's
     * DefaultSelection, Space toggles the selected rows' check boxes in a CHECK table, and a typed
     * letter or digit selects the next row whose text starts with what was typed (see
     * {@link #selectByTyping}).
     * <p>
     * Up and Down move a single selection to the row above or below, Home and End to the first and
     * last row, and Page Down and Page Up to the last or first row in view, or a page on when already
     * there, and report it as a Selection naming the item. The page keys read the top index, which
     * the client does not report when it scrolls. A MULTI table moves from its first selected row,
     * not a focus row of its own, and ends with that one row selected; Shift and Ctrl with a key are
     * not handled.
     */
    public static void moveSelectionByKey(DartTable table, Event key) {
        int modifiers = key.stateMask & SWT.MODIFIER_MASK;
        if (modifiers == 0 && (key.keyCode == SWT.CR || key.keyCode == SWT.KEYPAD_CR)) {
            sendDefaultSelection(table);
            return;
        }
        if (modifiers == 0 && key.keyCode == ' ' && (table.getApi().style & SWT.CHECK) != 0) {
            toggleSelectedChecks(table);
            return;
        }
        if ((modifiers & ~SWT.SHIFT) == 0 && selectByTyping(table, key))
            return;
        if (modifiers != 0)
            return;
        int count = table.getItemCount();
        if (count == 0)
            return;
        int current = table.getSelectionIndex();
        int next;
        switch (key.keyCode) {
            case SWT.ARROW_UP:
                next = current < 0 ? 0 : current - 1;
                break;
            case SWT.ARROW_DOWN:
                next = current < 0 ? 0 : current + 1;
                break;
            case SWT.HOME:
                next = 0;
                break;
            case SWT.END:
                next = count - 1;
                break;
            case SWT.PAGE_DOWN: {
                // The last row of the page in view, or a page on from there when already on it.
                int bottom = table.getTopIndex() + visibleRows(table) - 1;
                next = current < bottom ? bottom : current + visibleRows(table) - 1;
                break;
            }
            case SWT.PAGE_UP: {
                int top = table.getTopIndex();
                next = current > top ? top : current - visibleRows(table) + 1;
                break;
            }
            default:
                return;
        }
        next = Math.max(0, Math.min(count - 1, next));
        if (next == current)
            return;
        Event selection = new Event();
        selection.segments = new int[] { next };
        sendSelection(table, selection, SWT.Selection);
    }

    /** Names the focus row, as Win32's focused item and GTK's cursor row; the first selected row until input set one. */
    private static void sendDefaultSelection(DartTable table) {
        int index = table.focusRow >= 0 && table.focusRow < table.getItemCount() ? table.focusRow : table.getSelectionIndex();
        if (index < 0)
            return;
        Event event = new Event();
        event.item = table.getApi().getItem(index);
        table.sendSelectionEvent(SWT.DefaultSelection, event, true);
    }

    /** Win32 and Cocoa toggle every selected row's box, in row order, each with its own CHECK Selection. */
    private static void toggleSelectedChecks(DartTable table) {
        for (int index : table.getSelectionIndices()) {
            if (table.isDisposed())
                return;
            TableItem item = table.getApi().getItem(index);
            item.setChecked(!item.getChecked());
            Event event = new Event();
            event.item = item;
            event.detail = SWT.CHECK;
            table.sendSelectionEvent(SWT.Selection, event, true);
        }
    }

    /** SWT.NO_SEARCH, which the oldest SWT versions this builds against do not declare. */
    static final int NO_SEARCH = 1 << 10;

    /** Selects the row a typed letter names ({@link TypeAhead}). */
    static boolean selectByTyping(DartTable table, Event key) {
        // GTK has no search in a NO_SEARCH or VIRTUAL tree view, and a VIRTUAL table would ask for every row's data.
        if ((table.getApi().style & (NO_SEARCH | SWT.VIRTUAL)) != 0)
            return false;
        int current = table.getSelectionIndex();
        int index = table.typeAhead.find(key, current, table.getItemCount(), i -> table.getApi().getItem(i).getText());
        if (index == TypeAhead.NOT_TYPED)
            return false;
        if (index != TypeAhead.NO_MATCH && index != current) {
            Event selection = new Event();
            selection.segments = new int[] { index };
            sendSelection(table, selection, SWT.Selection);
        }
        return true;
    }

    /** How many whole rows the table shows below its header. */
    static int visibleRows(DartTable table) {
        Table api = table.getApi();
        int itemHeight = Math.max(1, api.getItemHeight());
        int height = api.getClientArea().height - (api.getHeaderVisible() ? api.getHeaderHeight() : 0);
        return Math.max(1, height / itemHeight);
    }

    public static void sendSelection(DartTable table, Event event, int selectionType) {
        if (event.detail == SWT.CHECK) {
            if (event.segments != null && event.segments.length > 0) {
                int index = event.segments[0];
                if (index >= 0 && index < table.getItemCount()) {
                    TableItem item = table._getItem(index);
                    item.setChecked(!item.getChecked());
                    event.item = item;
                    event.index = index;
                }
            }
        } else {
            if (event.segments != null) {
                table.setSelection(event.segments);
                if (event.segments.length > 0)
                    table.focusRow = event.segments[0];
            }
            if (event.segments != null && event.segments.length > 0) {
                int index = event.segments[0];
                if (index >= 0 && index < table.getItemCount()) {
                    event.item = table.items[index];
                    // A native Table's Selection names the row by its item alone; the index is only
                    // the cell edit's own (read below), which arrives carrying text.
                    if (event.text != null)
                        event.index = index;
                }
            }
        }
        table.sendSelectionEvent(selectionType, event, true);
    }

    public static void handleModify(DartTable table, Event event) {
        if (event.text != null && event.index >= 0 && event.start >= 0) {
            int rowIndex = event.index;
            int columnIndex = event.start;
            if (rowIndex < table.getItemCount()) {
                TableItem item = table.items[rowIndex];
                if (item != null) {
                    item.setText(columnIndex, event.text);
                }
            }
        }
    }

    public static void deselectIndex(DartTable table, int index) {
        deselectRange(table, index, index);
    }

    public static void deselectRange(DartTable table, int start, int end) {
        setSelectionIfChanged(table, ListItemsHelper.deselect(table.selection, start, end));
    }

    public static void deselectIndices(DartTable table, int[] indices) {
        setSelectionIfChanged(table, ListItemsHelper.deselect(table.selection, indices));
    }

    public static boolean isIndexSelected(DartTable table, int index) {
        return ListItemsHelper.contains(table.selection, index);
    }

    public static void selectIndex(DartTable table, int index, int itemCount, int style) {
        if (!(0 <= index && index < itemCount)) {
            return;
        }

        if ((style & SWT.SINGLE) != 0) {
            setSelectionIfChanged(table, new int[] { index });
        } else {
            int[] currentSelection = table.selection;
            if (ListItemsHelper.contains(currentSelection, index))
                return;
            int[] newSelection = Arrays.copyOf(currentSelection, currentSelection.length + 1);
            newSelection[currentSelection.length] = index;
            Arrays.sort(newSelection);
            setSelectionIfChanged(table, newSelection);
        }
    }

    public static void selectRange(DartTable table, int start, int end, int itemCount, int style) {
        if (end < 0 || start > end || ((style & SWT.SINGLE) != 0 && start != end))
            return;
        if (itemCount == 0 || start >= itemCount)
            return;

        start = Math.max(0, start);
        end = Math.min(end, itemCount - 1);

        if ((style & SWT.SINGLE) != 0) {
            setSelectionIfChanged(table, new int[] { start });
        } else {
            int[] range = IntStream.rangeClosed(start, end).toArray();
            setSelectionIfChanged(table, sortedUnion(table.selection, range));
        }
    }

    public static void selectIndices(DartTable table, int[] indices, int itemCount, int style) {
        int length = indices.length;
        if (length == 0 || ((style & SWT.SINGLE) != 0 && length > 1))
            return;

        int[] temp = new int[length];
        int count = 0;
        for (int i = 0; i < length; i++) {
            int index = indices[i];
            if (index >= 0 && index < itemCount) {
                temp[count++] = index;
            }
        }

        if (count > 0) {
            int[] validIndices = new int[count];
            System.arraycopy(temp, 0, validIndices, 0, count);
            Arrays.sort(validIndices);

            int[] finalSelection;
            if ((style & SWT.SINGLE) != 0) {
                finalSelection = new int[] { validIndices[0] };
            } else {
                finalSelection = sortedUnion(table.selection, validIndices);
            }

            setSelectionIfChanged(table, finalSelection);
        }
    }

    public static int[] getColumnOrder(DartTable table) {
        if (table.columnCount == 0) {
            return new int[0];
        }
        if (table.columnOrder.length != table.columnCount) {
            int[] order = new int[table.columnCount];
            for (int i = 0; i < table.columnCount; i++) {
                order[i] = i;
            }
            return order;
        }
        return table.columnOrder.clone();
    }

    /**
     * Inserts the column created at {@code index} into a column order the application set: Cocoa shows a
     * new column at the position of its index, and shifts the indexes after it.
     */
    public static void insertColumnOrder(DartTable table, int index) {
        int[] order = table.columnOrder;
        int count = table.columnCount;
        if (order.length != count - 1 || count < 2) return;
        int[] next = new int[count];
        for (int i = 0, j = 0; i < count; i++) {
            next[i] = i == index ? index : (order[j] >= index ? order[j++] + 1 : order[j++]);
        }
        table.columnOrder = next;
        table.getValue().markDirty(VTable.COLUMN_ORDER);
    }

    public static TableItem[] getSelection(DartTable table) {
        int[] selection = table.selection != null ? table.selection : new int[0];
        int itemCount = table.items != null ? table.items.length : 0;
        int count = 0;
        for (int i = 0; i < selection.length; ++i) {
            if (selection[i] >= 0 && selection[i] < itemCount) count++;
        }
        TableItem[] result = new TableItem[count];
        int j = 0;
        for (int i = 0; i < selection.length; ++i) {
            if (selection[i] >= 0 && selection[i] < itemCount) {
                // A VIRTUAL table creates the item of a row it has not shown yet, as natively.
                result[j++] = table._getItem(selection[i]);
            }
        }
        return result;
    }

    /** An item went in at {@code index} ({@code add}) or the one there went: the selection follows its items. */
    public static void fixSelection(DartTable table, int index, boolean add) {
        int[] selection = table.selection;
        setSelectionIfChanged(table, add ? ListItemsHelper.indicesAfterInsert(selection, index)
                : ListItemsHelper.indicesAfterRemove(selection, index, index));
    }

    /**
     * Drops the selected rows at or past {@code itemCount}, as a native table does whenever its row
     * count shrinks: removing the last row, or every row, never shifts the selection otherwise.
     */
    public static void dropSelectionPast(DartTable table, int itemCount) {
        int[] selection = table.selection;
        if (selection == null)
            return;
        int[] kept = Arrays.stream(selection).filter(index -> index < itemCount).toArray();
        if (kept.length == selection.length)
            return;
        setSelectionIfChanged(table, kept);
    }

    public static void fixSelectionRange(DartTable table, int start, int end) {
        setSelectionIfChanged(table, ListItemsHelper.indicesAfterRemove(table.selection, start, end));
    }

    /** The selected indices and {@code added} together, ascending and each once. */
    private static int[] sortedUnion(int[] selected, int[] added) {
        return IntStream.concat(Arrays.stream(selected), Arrays.stream(added)).sorted().distinct().toArray();
    }

    /**
     * The one place the selection changes. A selection marked from clean remembers the value the
     * client holds, and one that comes back to it before the flush takes its mark back: a
     * setSelection that deselects all and then selects again sends nothing when it ends where it began.
     */
    private static void setSelectionIfChanged(DartTable table, int[] selection) {
        if (Arrays.equals(selection, table.selection))
            return;
        table.selectionMark = dev.equo.swt.FlutterBridge.markChange(table, VTable.SELECTION, table.selection, selection, table.selectionMark);
        table.selection = selection;
    }

    @SuppressWarnings("unchecked")
    public static <T> T[] insertAt(T[] arr, int index, int newSize) {
        T[] temp = (T[]) Array.newInstance(arr.getClass().getComponentType(), newSize);
        System.arraycopy(arr, 0, temp, 0, index);
        System.arraycopy(arr, index, temp, index + 1, newSize - index - 1);
        return temp;
    }

    public static int[] insertAt(int[] arr, int index, int newSize) {
        int[] temp = new int[newSize];
        System.arraycopy(arr, 0, temp, 0, index);
        System.arraycopy(arr, index, temp, index + 1, newSize - index - 1);
        return temp;
    }

    @SuppressWarnings("unchecked")
    public static <T> T[] removeAt(T[] arr, int index, int newSize) {
        T[] temp = (T[]) Array.newInstance(arr.getClass().getComponentType(), newSize);
        System.arraycopy(arr, 0, temp, 0, index);
        System.arraycopy(arr, index + 1, temp, index, newSize - index);
        return temp;
    }

    public static int[] removeAt(int[] arr, int index, int newSize) {
        int[] temp = new int[newSize];
        System.arraycopy(arr, 0, temp, 0, index);
        System.arraycopy(arr, index + 1, temp, index, newSize - index);
        return temp;
    }

    public static void updateColumnOrderOnDestroy(DartTable table, int removedIndex) {
        if (table.columnOrder.length > 0) {
            int[] oldOrder = table.columnOrder;
            int[] newOrder = new int[table.columnCount];
            int count = 0;
            for (int element : oldOrder) {
                if (element != removedIndex) {
                    int newIndex = element < removedIndex ? element : element - 1;
                    newOrder[count++] = newIndex;
                }
            }
            table.columnOrder = newOrder;
            table.getValue().markDirty(VTable.COLUMN_ORDER);
        }
    }

    /**
     * What the row shows in each cell until its owner-draw overlay does: the image the listener drew
     * where it suppressed the item's own or the item has none. {@link #getPaintedImages} names the
     * cells the row leaves to the overlay once it shows. Null for a row with no image anywhere, which
     * the client draws as it draws absent images: the first cell's from {@code image}, also none.
     */
    public static Image[] getImages(DartTableItem item) {
        int count = Math.max(1, item.parent.getColumnCount());
        Image[] result = ownImages(item, count);
        OwnerDraw drawn = ownerDraw(item);
        boolean any = false;
        for (int i = 0; i < count; i++) {
            if (drawn != null && (drawn.suppressed[i] || result[i] == null)) {
                result[i] = dartImageOrNull(drawn.images[i]);
            }
            any |= result[i] != null;
        }
        return any || dartImageOrNull(item.image) != null ? result : null;
    }

    /**
     * The columns whose image the row's overlay paints: null for a row that is not owner-drawn, empty
     * while no overlay draws it.
     */
    public static int[] getPaintedImages(DartTableItem item) {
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
        return Arrays.copyOf(painted, count);
    }

    /**
     * The columns whose text the row's overlay paints: null for a row that is not owner-drawn, and
     * empty for one no overlay draws yet, which is what makes the client mount one.
     */
    public static int[] getPaintedTexts(DartTableItem item) {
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
        return Arrays.copyOf(painted, count);
    }

    public static String[] getTexts(DartTableItem item) {
        OwnerDraw drawn = ownerDraw(item);
        if (drawn == null) {
            return item.strings;
        }
        String[] result = new String[drawn.suppressed.length];
        for (int i = 0; i < result.length; i++) {
            result[i] = overlayOwnsText(item, drawn, i) ? drawn.texts[i] : ownText(item, i);
        }
        return result;
    }

    /**
     * Whether cell {@code index}'s text belongs to the row's overlay rather than to the model. The
     * render side reads this to decide which cells not to paint, so it has to agree with what
     * {@link #getTexts(DartTableItem)} hands it: the model wins when the app did not suppress the
     * foreground and has its own text, and also when the listener asked to draw text but produced
     * none — that leaves the overlay with no text op, so a cell marked as the overlay's would be
     * suppressed on both sides and show nothing.
     */
    private static boolean overlayOwnsText(DartTableItem item, OwnerDraw drawn, int index) {
        String own = ownText(item, index);
        if (!drawn.suppressed[index] && own != null) {
            return false;
        }
        String captured = drawn.texts[index];
        boolean drewNoText = captured == null || captured.isEmpty();
        return !(drewNoText && drawn.textDrawn[index] && own != null && !own.isEmpty());
    }

    /** Column {@code index}'s model text, or null when the model has none for it. */
    private static String ownText(DartTableItem item, int index) {
        String[] model = item.strings;
        return model != null && index < model.length ? model[index] : null;
    }

    private static Image[] ownImages(DartTableItem item, int count) {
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

    /**
     * Names the cell content an owner-drawing table derives from its own paint listener, for every
     * row that exists.
     *
     * <p>That content is not stored anywhere: it is produced by running the application's
     * {@code SWT.PaintItem} listener at serialization time, so a repaint is the only signal that it
     * changed, and an update carries only the properties something named. Without this a cell keeps
     * whatever was captured the first time — the row still renders, and its drawn content never
     * changes again.
     *
     * <p>Only rows already materialised: reading {@code getItems()} on a virtual table would create
     * every one of them, which is the cost that style exists to avoid.
     */
    /** How long after the last repaint the rows it left out are captured. */
    static final int OWNER_DRAW_SETTLE_MS = TreeHelper.OWNER_DRAW_SETTLE_MS;

    /**
     * A repaint captures the rows on screen and a screenful above and below them, as native SWT
     * paints only the rows it exposes; the rest are captured once the repaints have stopped for
     * {@link #OWNER_DRAW_SETTLE_MS}, and as a scroll brings them on screen.
     */
    static void nameOwnerDrawnCells(DartTable table) {
        TableItem[] rows = table.items;
        if (rows == null) {
            return;
        }
        int[] band = shownBand(table);
        for (int i = band[0]; i < band[1]; i++) {
            nameOwnerDrawnRow(rows[i]);
        }
        if (band[0] > 0 || band[1] < Math.min(rows.length, table.getItemCount())) {
            nameRowsLeftLater(table);
        }
    }

    /**
     * What the owner-draw events of {@code table}'s rows are made from besides the rows themselves
     * ({@link OwnerDrawOverlay#paint}): the row height, the rows a repaint names, the sideways scroll,
     * the checkbox inset, and the columns' widths and order. A resize that changes none of these
     * leaves every row's painting as it is (see {@link ControlHelper#markResized}).
     */
    static long[] ownerDrawInputs(DartTable table) {
        Table api = table.getApi();
        int columns = api.getColumnCount();
        int[] band = shownBand(table);
        long[] inputs = new long[6 + 2 * columns];
        inputs[0] = table.getItemHeight();
        inputs[1] = band[0];
        inputs[2] = band[1];
        inputs[3] = scrollOffsetX(table);
        inputs[4] = dev.equo.swt.size.TableSizes.getLeadingInset(table);
        inputs[5] = columns;
        int[] order = columns == 0 ? new int[0] : api.getColumnOrder();
        for (int i = 0; i < columns; i++) {
            inputs[6 + 2 * i] = api.getColumn(i).getWidth();
            inputs[7 + 2 * i] = order[i];
        }
        return inputs;
    }

    private static boolean namesRowsScrolledIn(DartTable table) {
        return table.ownerDrawRowsLeft != null && table.items != null && table.hooks(SWT.PaintItem);
    }

    /**
     * While rows are left to name, a scroll names the rows it brings into the band {@code before}
     * did not hold. A row it only moves keeps its overlay, drawn in the row's own coordinates.
     */
    private static void nameRowsScrolledIn(DartTable table, int[] before) {
        if (before == null || !namesRowsScrolledIn(table)) return;
        int[] band = shownBand(table);
        for (int i = band[0]; i < band[1]; i++) {
            if (i < before[0] || i >= before[1]) nameOwnerDrawnRow(table.items[i]);
        }
        nameRowsLeftLater(table);
    }

    /** The rows a repaint names at once, by index from the first to below the second. */
    private static int[] shownBand(DartTable table) {
        int itemHeight = Math.max(1, table.getItemHeight());
        int page = viewportHeight(table) / itemHeight + 1;
        int top = scrollOffsetY(table) / itemHeight;
        int count = Math.min(table.items.length, table.getItemCount());
        return new int[] { Math.min(count, Math.max(0, top - page)), Math.min(count, top + 2 * page) };
    }

    /** The rows on screen. */
    private static java.util.Set<Item> shownRows(DartTable table) {
        java.util.Set<Item> shown = java.util.Collections.newSetFromMap(new java.util.IdentityHashMap<>());
        TableItem[] rows = table.items;
        if (rows == null) return shown;
        int itemHeight = Math.max(1, table.getItemHeight());
        int top = scrollOffsetY(table) / itemHeight;
        int end = Math.min(Math.min(rows.length, table.getItemCount()), top + viewportHeight(table) / itemHeight + 1);
        for (int i = Math.max(0, top); i < end; i++) {
            shown.add(rows[i]);
        }
        return shown;
    }

    private static void nameOwnerDrawnRow(TableItem row) {
        if (row == null || row.isDisposed() || !(row.getImpl() instanceof DartTableItem)) {
            return;
        }
        nameOwnerDrawnCells((DartTableItem) row.getImpl());
    }

    private static void nameRowsLeftLater(DartTable table) {
        if (table.ownerDrawRowsLeft == null) {
            table.ownerDrawRowsLeft = new OwnerDrawRowsLeft(table.getDisplay(),
                    () -> table.getApi().isDisposed() || table.items == null ? null : rowsLeftOut(table),
                    row -> nameOwnerDrawnRow((TableItem) row),
                    () -> table.ownerDrawRowsLeft = null);
        }
        ((OwnerDrawRowsLeft) table.ownerDrawRowsLeft).arm();
    }

    /** Every row but those in the band shown now, which the repaint that left the rest out named, or a scroll since. */
    private static java.util.List<TableItem> rowsLeftOut(DartTable table) {
        int[] band = shownBand(table);
        java.util.List<TableItem> rows = new java.util.ArrayList<>(table.items.length);
        for (int i = 0; i < table.items.length; i++) {
            if ((i < band[0] || i >= band[1]) && table.items[i] != null) rows.add(table.items[i]);
        }
        return rows;
    }

    static void nameOwnerDrawnCells(DartTableItem item) {
        item.getValue().markOwnerDrawnCellsDirty();
    }

    private static OwnerDraw ownerDraw(DartTableItem item) {
        if (!((DartWidget) item.parent.getImpl()).hooks(SWT.PaintItem)) {
            return null;
        }
        // Capturing runs the app's SWT.PaintItem listener once per cell. Native SWT runs it once per
        // cell per paint; both texts and images are derived from one capture, so one payload gets one.
        return Serializer.oncePerPayload(item, () -> captureOwnerDraw(item));
    }

    private static OwnerDraw captureOwnerDraw(DartTableItem item) {
        int count = Math.max(1, item.parent.getColumnCount());
        DartWidget parent = (DartWidget) item.parent.getImpl();
        Image[] own = ownImages(item, count);

        String[] texts = new String[count];
        boolean[] textDrawn = new boolean[count];
        Image[] images = new Image[count];
        boolean[] suppressed;
        GC gc = OwnerDrawOverlay.eventGc(item.parent);
        DartGC dartGc = (DartGC) gc.getImpl();
        // This GC only ever draws through textCapture/imageCapture below — Flutter never
        // learns it exists, so its dispose must not tell Flutter otherwise.
        dartGc.silentDispose = true;
        DartTable table = (DartTable) item.parent.getImpl();
        int fontLine = measureSeed(table);
        try {
            int measured = measureCells(item, parent, count, gc, fontLine);
            // An owner-drawing Table shares one row height: the tallest any cell asks for in
            // SWT.MeasureItem above the font line. It only ever grows — SWT fixes a Table's row
            // height at the tallest it has measured — so raise and re-send it only when it actually
            // rises; the client keeps the last value across pushes that omit this dirty-gated
            // property, so a plain re-send on every capture would be churn with no effect.
            if (measured > fontLine && measured > table.ownerDrawItemHeight) {
                table.ownerDrawItemHeight = measured;
                table.getValue().markDirty(VTable.OWNER_DRAW_ITEM_HEIGHT);
            }
            int itemHeight = table.getItemHeight();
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
                || OwnerDrawOverlay.paintAhead(item.parent, item.getApi(), () -> shownRows(table))) {
            OwnerDrawOverlay.paint(item.parent, item.getApi(), count);
        }
        return new OwnerDraw(texts, textDrawn, images, suppressed);
    }

    /**
     * Native SWT measures a cell before it erases or paints it, so an owner-drawing app is free to
     * compute its cell layout in {@code measure()} and read it back in {@code paint()}. A capture
     * that only paints leaves that layout uninitialised and the app's own paint code fails on it.
     *
     * <p>Returns the tallest height any cell asked for — an owner-drawing app raises it to fit a
     * multi-line row (CDT's project-template chooser draws a bold title above a description). A
     * Dart row is otherwise one font line tall, so this travels as {@code VTable.ownerDrawItemHeight}
     * or the drawing overruns the next row. Returns 0 when no listener runs.
     */
    private static int measureCells(DartTableItem item, DartWidget parent, int count, GC gc, int itemHeight) {
        if (!parent.hooks(SWT.MeasureItem)) {
            return 0;
        }
        int measured = itemHeight;
        for (int i = 0; i < count; i++) {
            if (OwnerDrawOverlay.isHiddenColumn(item.parent, i)) continue;
            Event event = new Event();
            event.item = item.getApi();
            event.index = i;
            event.gc = gc;
            event.height = itemHeight;
            parent.sendEvent(SWT.MeasureItem, event);
            measured = Math.max(measured, event.height);
        }
        return measured;
    }

    /**
     * Asks the SWT.EraseItem listeners which cells they paint themselves. An owner-drawing app
     * clears SWT.FOREGROUND there to mean "do not paint this item's own text/image, I will paint
     * it" -- Eclipse's QuickAccessEntry.erase() does exactly {@code detail &= ~SWT.FOREGROUND}.
     */
    private static boolean[] suppressedForegrounds(DartTableItem item, DartWidget parent, int count, GC gc) {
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

    public static void setImages(Image[] value, DartTableItem item) {
        item.images = value;
        item.getValue().markDirty(VTableItem.IMAGES);
        if (value != null && value.length > 0) {
            item.image = value[0];
            item.getValue().markDirty(VTableItem.IMAGE);
        }
    }

    public static boolean setImage(DartTableItem item, int index, Image image, boolean initializeFromPrimaryImage, boolean[] drawTextOut) {
        item.getValue().markDirty(VTableItem.IMAGES);
        item.checkWidget();
        if (image != null && image.isDisposed()) {
            item.error(SWT.ERROR_INVALID_ARGUMENT);
        }
        Image dartImage = GraphicsUtils.copyImage(item.getDisplay(), image);
        Image oldImage = null;
        if (index == 0) {
            if (image != null && image.type == SWT.ICON && java.util.Objects.equals(image, item.image))
                return false;
            oldImage = item.image;
            item.image = dartImage;
            if (!java.util.Objects.equals(oldImage, dartImage))
                item.getValue().markDirty(VTableItem.IMAGE);
        }
        int count = Math.max(1, item.parent.getColumnCount());
        if (index < 0 || index > count - 1)
            return false;
        if (item.images == null && (index != 0 || initializeFromPrimaryImage)) {
            item.images = new Image[count];
            item.images[0] = item.image;
        }
        if (item.images != null) {
            Image toStore = index == 0 ? item.image : dartImage;
            oldImage = item.images[index];
            item.images[index] = toStore;
        }
        if ((item.parent.style & SWT.VIRTUAL) != 0)
            item.cached = true;
        if (drawTextOut != null && drawTextOut.length > 0) {
            drawTextOut[0] = (image == null && oldImage != null) || (image != null && oldImage == null);
        }
        return true;
    }

    /** Whether every row of {@code table} keeps an icon slot in its first column. */
    public static boolean keepsFirstColumnImageSlot(Table table) {
        return ((DartTable) table.getImpl()).firstColumnImage;
    }

    /**
     * Once a first-column image is set, every row of the table keeps that icon slot. Answers true
     * when this call gave the table the slot, so the caller sends the table again.
     */
    public static boolean keepFirstColumnImageSlot(DartTableItem item, int index, Image image) {
        DartTable table = (DartTable) item.parent.getImpl();
        if (index != 0 || image == null || table.firstColumnImage)
            return false;
        table.firstColumnImage = true;
        return true;
    }

    /** An empty table drops the first column's icon slot, as Win32 does. */
    public static void dropFirstColumnImageSlot(DartTable table) {
        table.firstColumnImage = false;
    }

    private static Image dartImageOrNull(Image img) {
        if (img == null)
            return null;
        if (img.getImpl() instanceof DartImage)
            return img;
        return img;
    }

    /**
     * Rows populated before Flutter reports what is on screen; it only has to cover the first paint.
     * Must stay small: SWT caps a virtual table's SetData at three times its visible rows.
     */
    static final int VIRTUAL_INITIAL_ROWS = 16;

    /** Seeds the first page, keeping any larger window Flutter already asked for. */
    public static void loadVirtualItems(DartTable table) {
        loadVirtualWindow(table, VIRTUAL_INITIAL_ROWS);
    }

    /**
     * Flutter's report of the rows it shows: {@code index} is the row at the top, {@code end} how far
     * it renders. The top row is where the user scrolled the client to, so it is recorded without
     * being sent back.
     */
    public static void rowsShown(DartTable table, Event e) {
        if (e.index >= 0 && e.index < table.getItemCount()) table.topIndex = e.index;
        loadVirtualWindow(table, e.end);
    }

    /**
     * Fires {@code SWT.SetData} for the rows in {@code [0, endExclusive)} that have no data yet.
     *
     * <p>There is no native paint loop here to pull virtual rows in, so Flutter reports how far it
     * renders and this grows the window to match. Rows that already carry data are skipped, so a
     * repeat call is cheap and a row the application cleared still re-fires.
     */
    public static void loadVirtualWindow(DartTable table, int endExclusive) {
        if ((table.getApi().style & SWT.VIRTUAL) == 0) return;
        int end = Math.min(Math.max(endExclusive, table.virtualWindowEnd), table.getItemCount());
        if (end <= 0) return;
        boolean loadedAny = false;
        table.loadingVirtualData = true;
        try {
            for (int i = 0; i < end; i++) {
                if (table.isDisposed()) return;
                // A SetData listener may dispose rows, which leaves fewer than there were.
                if (i >= table.getItemCount()) break;
                TableItem item = table._getItem(i);
                if (item == null || ((DartTableItem) item.getImpl()).cached) continue;
                table.checkData(item, i);
                loadedAny = true;
            }
        } finally {
            table.loadingVirtualData = false;
        }
        table.virtualWindowEnd = end;
        if (loadedAny) table.getValue().markDirty(VTable.ITEMS);
    }
}