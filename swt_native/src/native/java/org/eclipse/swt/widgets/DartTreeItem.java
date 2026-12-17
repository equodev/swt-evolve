/**
 * ****************************************************************************
 *  Copyright (c) 2000, 2021 IBM Corporation and others.
 *
 *  This program and the accompanying materials
 *  are made available under the terms of the Eclipse Public License 2.0
 *  which accompanies this distribution, and is available at
 *  https://www.eclipse.org/legal/epl-2.0/
 *
 *  SPDX-License-Identifier: EPL-2.0
 *
 *  Contributors:
 *      IBM Corporation - initial API and implementation
 * *****************************************************************************
 */
package org.eclipse.swt.widgets;

import org.eclipse.swt.*;
import org.eclipse.swt.graphics.*;
import java.util.Objects;
import dev.equo.swt.*;

/**
 * Instances of this class represent a selectable user interface object
 * that represents a hierarchy of tree items in a tree widget.
 *
 * <dl>
 * <dt><b>Styles:</b></dt>
 * <dd>(none)</dd>
 * <dt><b>Events:</b></dt>
 * <dd>(none)</dd>
 * </dl>
 * <p>
 * IMPORTANT: This class is <em>not</em> intended to be subclassed.
 * </p>
 *
 * @see <a href="https://eclipse.dev/eclipse/swt/snippets/#tree">Tree, TreeItem, TreeColumn snippets</a>
 * @see <a href="https://eclipse.dev/eclipse/swt/">Sample code and further information</a>
 * @noextend This class is not intended to be subclassed by clients.
 */
public class DartTreeItem extends DartItem implements ITreeItem {

    Tree parent;

    TreeItem parentItem;

    TreeItem[] items;

    int itemCount;

    String[] strings;

    Image[] images;

    boolean checked, grayed, cached, expanded;

    Color foreground, background;

    Color[] cellForeground, cellBackground;

    Font font;

    Font[] cellFont;

    int width = -1;

    /**
     * Constructs <code>TreeItem</code> and <em>inserts</em> it into <code>Tree</code>.
     * Item is inserted as last direct child of the tree.
     * <p>
     * The fastest way to insert many items is documented in {@link TreeItem#TreeItem(Tree,int,int)}
     * and {@link TreeItem#setItemCount}
     *
     * @param parent a tree control which will be the parent of the new instance (cannot be null)
     * @param style no styles are currently supported, pass SWT.NONE
     *
     * @exception IllegalArgumentException <ul>
     *    <li>ERROR_NULL_ARGUMENT - if the parent is null</li>
     * </ul>
     * @exception SWTException <ul>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the parent</li>
     *    <li>ERROR_INVALID_SUBCLASS - if this class is not an allowed subclass</li>
     * </ul>
     *
     * @see SWT
     * @see Widget#checkSubclass
     * @see Widget#getStyle
     */
    public DartTreeItem(Tree parent, int style, TreeItem api) {
        this(checkNull(parent), null, style, -1, true, api);
    }

    /**
     * Constructs <code>TreeItem</code> and <em>inserts</em> it into <code>Tree</code>.
     * Item is inserted as <code>index</code> direct child of the tree.
     * <p>
     * The fastest way to insert many items is:
     * <ol>
     * <li>Use {@link Tree#setRedraw} to disable drawing during bulk insert</li>
     * <li>Insert every item at index 0 (insert them in reverse to get the same result)</li>
     * <li>Collapse the parent item before inserting (gives massive improvement on Windows)</li>
     * </ol>
     *
     * @param parent a tree control which will be the parent of the new instance (cannot be null)
     * @param style no styles are currently supported, pass SWT.NONE
     * @param index the zero-relative index to store the receiver in its parent
     *
     * @exception IllegalArgumentException <ul>
     *    <li>ERROR_NULL_ARGUMENT - if the parent is null</li>
     *    <li>ERROR_INVALID_RANGE - if the index is not between 0 and the number of elements in the parent (inclusive)</li>
     * </ul>
     * @exception SWTException <ul>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the parent</li>
     *    <li>ERROR_INVALID_SUBCLASS - if this class is not an allowed subclass</li>
     * </ul>
     *
     * @see SWT
     * @see Widget#checkSubclass
     * @see Widget#getStyle
     * @see Tree#setRedraw
     */
    public DartTreeItem(Tree parent, int style, int index, TreeItem api) {
        this(checkNull(parent), null, style, checkIndex(index), true, api);
    }

    /**
     * Constructs <code>TreeItem</code> and <em>inserts</em> it into <code>Tree</code>.
     * Item is inserted as last direct child of the specified <code>TreeItem</code>.
     * <p>
     * The fastest way to insert many items is documented in {@link TreeItem#TreeItem(Tree,int,int)}
     * and {@link TreeItem#setItemCount}
     *
     * @param parentItem a tree control which will be the parent of the new instance (cannot be null)
     * @param style no styles are currently supported, pass SWT.NONE
     *
     * @exception IllegalArgumentException <ul>
     *    <li>ERROR_NULL_ARGUMENT - if the parent is null</li>
     * </ul>
     * @exception SWTException <ul>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the parent</li>
     *    <li>ERROR_INVALID_SUBCLASS - if this class is not an allowed subclass</li>
     * </ul>
     *
     * @see SWT
     * @see Widget#checkSubclass
     * @see Widget#getStyle
     */
    public DartTreeItem(TreeItem parentItem, int style, TreeItem api) {
        this(((DartTreeItem) checkNull(parentItem).getImpl()).parent, parentItem, style, -1, true, api);
    }

    /**
     * Constructs <code>TreeItem</code> and <em>inserts</em> it into <code>Tree</code>.
     * Item is inserted as <code>index</code> direct child of the specified <code>TreeItem</code>.
     * <p>
     * The fastest way to insert many items is documented in {@link TreeItem#TreeItem(Tree,int,int)}
     * and {@link TreeItem#setItemCount}
     *
     * @param parentItem a tree control which will be the parent of the new instance (cannot be null)
     * @param style no styles are currently supported, pass SWT.NONE
     * @param index the zero-relative index to store the receiver in its parent
     *
     * @exception IllegalArgumentException <ul>
     *    <li>ERROR_NULL_ARGUMENT - if the parent is null</li>
     *    <li>ERROR_INVALID_RANGE - if the index is not between 0 and the number of elements in the parent (inclusive)</li>
     * </ul>
     * @exception SWTException <ul>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the parent</li>
     *    <li>ERROR_INVALID_SUBCLASS - if this class is not an allowed subclass</li>
     * </ul>
     *
     * @see SWT
     * @see Widget#checkSubclass
     * @see Widget#getStyle
     * @see Tree#setRedraw
     */
    public DartTreeItem(TreeItem parentItem, int style, int index, TreeItem api) {
        this(((DartTreeItem) checkNull(parentItem).getImpl()).parent, parentItem, style, checkIndex(index), true, api);
    }

    DartTreeItem(Tree parent, TreeItem parentItem, int style, int index, boolean create, TreeItem api) {
        super(parent, style, api);
        this.parent = parent;
        this.parentItem = parentItem;
        if (create) {
            ((DartTree) parent.getImpl()).createItem(this.getApi(), parentItem, index);
        } else {
            createJNIRef();
            register();
            items = new TreeItem[4];
        }
    }

    static TreeItem checkNull(TreeItem item) {
        if (item == null)
            SWT.error(SWT.ERROR_NULL_ARGUMENT);
        return item;
    }

    static Tree checkNull(Tree parent) {
        if (parent == null)
            SWT.error(SWT.ERROR_NULL_ARGUMENT);
        return parent;
    }

    static int checkIndex(int index) {
        if (index < 0)
            SWT.error(SWT.ERROR_INVALID_RANGE);
        return index;
    }

    int calculateWidth(int index, GC gc) {
        if (index == 0 && width != -1)
            return width;
        Font font = null;
        if (cellFont != null)
            font = cellFont[index];
        if (font == null)
            font = this.font;
        if (font == null)
            font = ((DartControl) parent.getImpl()).font;
        if (font == null)
            font = ((DartControl) parent.getImpl()).defaultFont();
        String text = index == 0 ? this.text : (strings == null ? "" : strings[index]);
        if ((text != null) && (text.length() > TEXT_LIMIT)) {
            text = text.substring(0, TEXT_LIMIT - ELLIPSIS.length()) + ELLIPSIS;
        }
        if (font.extraTraits != 0) {
        } else {
        }
        //	cell.setImage (image != null ? image.handle : null);
        //	NSSize size = cell.cellSize ();
        boolean sendMeasure = true;
        if ((parent.style & SWT.VIRTUAL) != 0) {
            sendMeasure = cached;
        }
        if (sendMeasure && ((DartWidget) parent.getImpl()).hooks(SWT.MeasureItem)) {
            Event event = new Event();
            event.item = this.getApi();
            event.index = index;
            event.gc = gc;
            parent.getImpl().sendEvent(SWT.MeasureItem, event);
        }
        if (index == 0) {
        }
        return 0;
    }

    @Override
    public void checkSubclass() {
        if (!isValidSubclass())
            error(SWT.ERROR_INVALID_SUBCLASS);
    }

    void clear() {
        String wasText = dev.equo.swt.ChangeMarks.read(this, self -> self.text);
        Image wasImage = dev.equo.swt.ChangeMarks.read(this, self -> self.image);
        boolean wasChecked = dev.equo.swt.ChangeMarks.readBoolean(this, self -> self.checked);
        boolean wasGrayed = dev.equo.swt.ChangeMarks.readBoolean(this, self -> self.grayed);
        Color wasForeground = dev.equo.swt.ChangeMarks.read(this, self -> self.foreground);
        Color wasBackground = dev.equo.swt.ChangeMarks.read(this, self -> self.background);
        Font wasFont = dev.equo.swt.ChangeMarks.read(this, self -> self.font);
        Color[] wasForegrounds = dev.equo.swt.ChangeMarks.read(this, self -> self.cellForeground);
        wasForegrounds = dev.equo.swt.ChangeMarks.copy(wasForegrounds);
        Font[] wasFonts = dev.equo.swt.ChangeMarks.read(this, self -> self.cellFont);
        wasFonts = dev.equo.swt.ChangeMarks.copy(wasFonts);
        Color[] wasBackgrounds = dev.equo.swt.ChangeMarks.read(this, self -> self.cellBackground);
        wasBackgrounds = dev.equo.swt.ChangeMarks.copy(wasBackgrounds);
        cached = false;
        text = "";
        image = null;
        strings = null;
        images = null;
        checked = grayed = false;
        foreground = background = null;
        cellForeground = cellBackground = null;
        font = null;
        cellFont = null;
        width = -1;
        getValue().markDirty(VTreeItem.TEXTS);
        getValue().markDirty(VTreeItem.IMAGES);
        getValue().markDirty(VTreeItem.PAINTED_IMAGES);
        getValue().markDirty(VTreeItem.PAINTED_TEXTS);
        dirty();
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUNDS, wasBackgrounds, self -> self.cellBackground);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONTS, wasFonts, self -> self.cellFont);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUNDS, wasForegrounds, self -> self.cellForeground);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONT, wasFont, self -> self.font);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUND, wasBackground, self -> self.background);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUND, wasForeground, self -> self.foreground);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.GRAYED, wasGrayed, self -> self.grayed);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.CHECKED, wasChecked, self -> self.checked);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.IMAGE, wasImage, self -> self.image);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.TEXT, wasText, self -> self.text);
    }

    /**
     * Clears the item at the given zero-relative index in the receiver.
     * The text, icon and other attributes of the item are set to the default
     * value.  If the tree was created with the <code>SWT.VIRTUAL</code> style,
     * these attributes are requested again as needed.
     *
     * @param index the index of the item to clear
     * @param all <code>true</code> if all child items of the indexed item should be
     * cleared recursively, and <code>false</code> otherwise
     *
     * @exception IllegalArgumentException <ul>
     *    <li>ERROR_INVALID_RANGE - if the index is not between 0 and the number of elements in the list minus 1 (inclusive)</li>
     * </ul>
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @see SWT#VIRTUAL
     * @see SWT#SetData
     *
     * @since 3.2
     */
    public void clear(int index, boolean all) {
        checkWidget();
        int count = getItemCount();
        if (index < 0 || index >= count)
            error(SWT.ERROR_INVALID_RANGE);
        ((DartTree) parent.getImpl()).clear(this.getApi(), index, all);
    }

    /**
     * Clears all the items in the receiver. The text, icon and other
     * attributes of the items are set to their default values. If the
     * tree was created with the <code>SWT.VIRTUAL</code> style, these
     * attributes are requested again as needed.
     *
     * @param all <code>true</code> if all child items should be cleared
     * recursively, and <code>false</code> otherwise
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @see SWT#VIRTUAL
     * @see SWT#SetData
     *
     * @since 3.2
     */
    public void clearAll(boolean all) {
        checkWidget();
        ((DartTree) parent.getImpl()).clearAll(this.getApi(), all);
    }

    @Override
    void deregister() {
        super.deregister();
        //This is done in #dealloc
        //	display.removeWidget (handle);
    }

    @Override
    void destroyJNIRef() {
        //Do nothing - see #dealloc
    }

    @Override
    void destroyWidget() {
        ((DartTree) parent.getImpl()).destroyItem(this.getApi());
        releaseHandle();
    }

    /**
     * Returns the receiver's background color.
     *
     * @return the background color
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 2.0
     */
    public Color getBackground() {
        checkWidget();
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        return background != null ? background : parent.getBackground();
    }

    /**
     * Returns the background color at the given column index in the receiver.
     *
     * @param index the column index
     * @return the background color
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.1
     */
    public Color getBackground(int index) {
        checkWidget();
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        int count = Math.max(1, ((DartTree) parent.getImpl()).columnCount);
        if (0 > index || index > count - 1)
            return getBackground();
        if (cellBackground == null || cellBackground[index] == null)
            return getBackground();
        return cellBackground[index];
    }

    /**
     * Returns a rectangle describing the size and location of the receiver's
     * text relative to its parent.
     *
     * @return the bounding rectangle of the receiver's text
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     */
    public Rectangle getBounds() {
        checkWidget();
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        return Sizes.getBounds(this);
    }

    /**
     * Returns a rectangle describing the receiver's size and location
     * relative to its parent at a column in the tree.
     *
     * @param index the index that specifies the column
     * @return the receiver's bounding column rectangle
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.1
     */
    public Rectangle getBounds(int index) {
        checkWidget();
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        return Sizes.getBounds(this, index);
    }

    /**
     * Returns <code>true</code> if the receiver is checked,
     * and false otherwise.  When the parent does not have
     * the <code>CHECK</code> style, return false.
     *
     * @return the checked state
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     */
    public boolean getChecked() {
        checkWidget();
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        if ((parent.style & SWT.CHECK) == 0)
            return false;
        return checked;
    }

    /**
     * Returns <code>true</code> if the receiver is expanded,
     * and false otherwise.
     *
     * @return the expanded state
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     */
    public boolean getExpanded() {
        checkWidget();
        return expanded;
    }

    /**
     * Returns the font that the receiver will use to paint textual information for this item.
     *
     * @return the receiver's font
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.0
     */
    public Font getFont() {
        checkWidget();
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        return font != null ? ControlHelper.font((DartTree) parent.getImpl(), font) : parent.getFont();
    }

    /**
     * Returns the font that the receiver will use to paint textual information
     * for the specified cell in this item.
     *
     * @param index the column index
     * @return the receiver's font
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.1
     */
    public Font getFont(int index) {
        checkWidget();
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        int count = Math.max(1, ((DartTree) parent.getImpl()).columnCount);
        if (0 > index || index > count - 1)
            return getFont();
        if (cellFont == null || cellFont[index] == null)
            return getFont();
        return ControlHelper.font((DartTree) parent.getImpl(), cellFont[index]);
    }

    /**
     * Returns the foreground color that the receiver will use to draw.
     *
     * @return the receiver's foreground color
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 2.0
     */
    public Color getForeground() {
        checkWidget();
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        return foreground != null ? foreground : parent.getForeground();
    }

    /**
     * Returns the foreground color at the given column index in the receiver.
     *
     * @param index the column index
     * @return the foreground color
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.1
     */
    public Color getForeground(int index) {
        checkWidget();
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        int count = Math.max(1, ((DartTree) parent.getImpl()).columnCount);
        if (0 > index || index > count - 1)
            return getForeground();
        if (cellForeground == null || cellForeground[index] == null)
            return getForeground();
        return cellForeground[index];
    }

    /**
     * Returns <code>true</code> if the receiver is grayed,
     * and false otherwise. When the parent does not have
     * the <code>CHECK</code> style, return false.
     *
     * @return the grayed state of the checkbox
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     */
    public boolean getGrayed() {
        checkWidget();
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        if ((parent.style & SWT.CHECK) == 0)
            return false;
        return grayed;
    }

    @Override
    public Image getImage() {
        checkWidget();
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        return super.getImage();
    }

    /**
     * Returns the image stored at the given column index in the receiver,
     * or null if the image has not been set or if the column does not exist.
     *
     * @param index the column index
     * @return the image stored at the given column index in the receiver
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.1
     */
    public Image getImage(int index) {
        checkWidget();
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        if (index == 0)
            return getImage();
        if (images != null) {
            if (0 <= index && index < images.length)
                return images[index];
        }
        return null;
    }

    /**
     * Returns a rectangle describing the size and location
     * relative to its parent of an image at a column in the
     * tree.
     *
     * @param index the index that specifies the column
     * @return the receiver's bounding image rectangle
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.1
     */
    public Rectangle getImageBounds(int index) {
        checkWidget();
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        return Sizes.getImageBounds(this, index);
    }

    /**
     * Returns the item at the given, zero-relative index in the
     * receiver. Throws an exception if the index is out of range.
     *
     * @param index the index of the item to return
     * @return the item at the given index
     *
     * @exception IllegalArgumentException <ul>
     *    <li>ERROR_INVALID_RANGE - if the index is not between 0 and the number of elements in the list minus 1 (inclusive)</li>
     * </ul>
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.1
     */
    public TreeItem getItem(int index) {
        checkWidget();
        if (index < 0)
            error(SWT.ERROR_INVALID_RANGE);
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        if (index >= itemCount)
            error(SWT.ERROR_INVALID_RANGE);
        return ((DartTree) parent.getImpl())._getItem(this.getApi(), index, true);
    }

    /**
     * Returns the number of items contained in the receiver
     * that are direct item children of the receiver.
     *
     * @return the number of items
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     */
    public int getItemCount() {
        checkWidget();
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        return itemCount;
    }

    /**
     * Returns a (possibly empty) array of <code>TreeItem</code>s which
     * are the direct item children of the receiver.
     * <p>
     * Note: This is not the actual structure used by the receiver
     * to maintain its list of items, so modifying the array will
     * not affect the receiver.
     * </p>
     *
     * @return the receiver's items
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     */
    public TreeItem[] getItems() {
        checkWidget();
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        TreeItem[] result = new TreeItem[itemCount];
        for (int i = 0; i < itemCount; i++) {
            result[i] = ((DartTree) parent.getImpl())._getItem(this.getApi(), i, true);
        }
        return result;
    }

    @Override
    String getNameText() {
        if ((parent.style & SWT.VIRTUAL) != 0) {
            //$NON-NLS-1$
            if (!cached)
                return "*virtual*";
        }
        return super.getNameText();
    }

    /**
     * Returns the receiver's parent, which must be a <code>Tree</code>.
     *
     * @return the receiver's parent
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     */
    public Tree getParent() {
        checkWidget();
        return parent;
    }

    /**
     * Returns the receiver's parent item, which must be a
     * <code>TreeItem</code> or null when the receiver is a
     * root.
     *
     * @return the receiver's parent item
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     */
    public TreeItem getParentItem() {
        checkWidget();
        return parentItem;
    }

    @Override
    public String getText() {
        checkWidget();
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        return super.getText();
    }

    /**
     * Returns the text stored at the given column index in the receiver,
     * or empty string if the text has not been set.
     *
     * @param index the column index
     * @return the text stored at the given column index in the receiver
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.1
     */
    public String getText(int index) {
        checkWidget();
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        if (index == 0)
            return getText();
        if (strings != null) {
            if (0 <= index && index < strings.length) {
                String string = strings[index];
                return string != null ? string : "";
            }
        }
        return "";
    }

    /**
     * Returns a rectangle describing the size and location
     * relative to its parent of the text at a column in the
     * tree.
     *
     * @param index the index that specifies the column
     * @return the receiver's bounding text rectangle
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.3
     */
    public Rectangle getTextBounds(int index) {
        checkWidget();
        if (!((DartTree) parent.getImpl()).checkData(this.getApi()))
            error(SWT.ERROR_WIDGET_DISPOSED);
        return Sizes.getTextBounds(this, index);
    }

    /**
     * Searches the receiver's list starting at the first item
     * (index 0) until an item is found that is equal to the
     * argument, and returns the index of that item. If no item
     * is found, returns -1.
     *
     * @param item the search item
     * @return the index of the item
     *
     * @exception IllegalArgumentException <ul>
     *    <li>ERROR_NULL_ARGUMENT - if the item is null</li>
     *    <li>ERROR_INVALID_ARGUMENT - if the item has been disposed</li>
     * </ul>
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.1
     */
    public int indexOf(TreeItem item) {
        checkWidget();
        if (item == null)
            error(SWT.ERROR_NULL_ARGUMENT);
        if (item.isDisposed())
            error(SWT.ERROR_INVALID_ARGUMENT);
        if (((DartTreeItem) item.getImpl()).parentItem != this.getApi())
            return -1;
        return TreeHelper.indexOf(items, itemsStart, itemCount, item);
    }

    @Override
    public boolean isDrawing() {
        return getDrawing() && parent.getImpl().isDrawing();
    }

    void redraw(int columnIndex) {
        if (((DartTree) parent.getImpl()).ignoreRedraw || !isDrawing())
            return;
        if (columnIndex == -1 || ((DartWidget) parent.getImpl()).hooks(SWT.MeasureItem) || ((DartWidget) parent.getImpl()).hooks(SWT.EraseItem) || ((DartWidget) parent.getImpl()).hooks(SWT.PaintItem)) {
        } else {
            if (((DartTree) parent.getImpl()).columnCount == 0) {
            } else {
                if (0 <= columnIndex && columnIndex < ((DartTree) parent.getImpl()).columnCount) {
                } else {
                    return;
                }
            }
        }
    }

    @Override
    void register() {
        super.register();
    }

    @Override
    public void release(boolean destroy) {
        TreeItem[] selectedItems = null;
        Tree parent = this.parent;
        if (destroy) {
            if (getDrawing())
                selectedItems = parent.getSelection();
        }
        super.release(destroy);
        if (selectedItems != null)
            ((DartTree) parent.getImpl()).selectItems(selectedItems, true);
    }

    @Override
    void releaseChildren(boolean destroy) {
        for (int i = 0; i < items.length; i++) {
            TreeItem item = items[i];
            if (item != null && !item.isDisposed()) {
                item.getImpl().release(false);
            }
        }
        items = null;
        itemCount = 0;
        super.releaseChildren(destroy);
    }

    @Override
    void releaseHandle() {
        super.releaseHandle();
        parentItem = null;
        parent = null;
    }

    @Override
    void releaseWidget() {
        super.releaseWidget();
        strings = null;
        images = null;
        background = foreground = null;
        font = null;
        cellBackground = cellForeground = null;
        cellFont = null;
    }

    /**
     * Removes all of the items from the receiver.
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.1
     */
    public void removeAll() {
        checkWidget();
        ((DartTree) parent.getImpl()).setItemCount(this.getApi(), 0);
    }

    void sendExpand(boolean expand, boolean recurse) {
        if (itemCount == 0)
            return;
        if (expanded != expand) {
            Event event = new Event();
            event.item = this.getApi();
            parent.getImpl().sendEvent(expand ? SWT.Expand : SWT.Collapse, event);
            if (isDisposed())
                return;
            expanded = expand;
            getValue().markDirty(VTreeItem.EXPANDED);
        }
        TreeHelper.compactItems(this);
        if (recurse) {
            for (int i = 0; i < itemCount; i++) {
                if (items[i] != null)
                    ((DartTreeItem) items[i].getImpl()).sendExpand(expand, recurse);
            }
        }
    }

    /**
     * Sets the receiver's background color to the color specified
     * by the argument, or to the default system color for the item
     * if the argument is null.
     *
     * @param color the new color (or null)
     *
     * @exception IllegalArgumentException <ul>
     *    <li>ERROR_INVALID_ARGUMENT - if the argument has been disposed</li>
     * </ul>
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 2.0
     */
    public void setBackground(Color color) {
        checkWidget();
        Color[] wasBackgrounds = this.cellBackground;
        wasBackgrounds = dev.equo.swt.ChangeMarks.copy(wasBackgrounds);
        Color wasBackground = this.background;
        color = GraphicsUtils.copyColor(color);
        if (color != null && color.isDisposed()) {
            error(SWT.ERROR_INVALID_ARGUMENT);
        }
        Color oldColor = background;
        if (oldColor == color) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUND, wasBackground, self -> self.background);
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUNDS, wasBackgrounds, self -> self.cellBackground);
            return;
        }
        background = color;
        if (oldColor != null && oldColor.equals(color)) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUND, wasBackground, self -> self.background);
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUNDS, wasBackgrounds, self -> self.cellBackground);
            return;
        }
        cached = true;
        redraw(-1);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUND, wasBackground, self -> self.background);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUNDS, wasBackgrounds, self -> self.cellBackground);
    }

    /**
     * Sets the background color at the given column index in the receiver
     * to the color specified by the argument, or to the default system color for the item
     * if the argument is null.
     *
     * @param index the column index
     * @param color the new color (or null)
     *
     * @exception IllegalArgumentException <ul>
     *    <li>ERROR_INVALID_ARGUMENT - if the argument has been disposed</li>
     * </ul>
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.1
     */
    public void setBackground(int index, Color color) {
        checkWidget();
        Color[] wasBackgrounds = this.cellBackground;
        wasBackgrounds = dev.equo.swt.ChangeMarks.copy(wasBackgrounds);
        if (color != null && color.isDisposed()) {
            error(SWT.ERROR_INVALID_ARGUMENT);
        }
        int count = Math.max(1, ((DartTree) parent.getImpl()).columnCount);
        if (0 > index || index > count - 1) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUNDS, wasBackgrounds, self -> self.cellBackground);
            return;
        }
        if (cellBackground == null) {
            if (color == null) {
                dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUNDS, wasBackgrounds, self -> self.cellBackground);
                return;
            }
            cellBackground = new Color[count];
        }
        Color oldColor = cellBackground[index];
        if (oldColor == color) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUNDS, wasBackgrounds, self -> self.cellBackground);
            return;
        }
        dev.equo.swt.ChangeMarks.ifDiffers(this, VTreeItem.BACKGROUNDS, cellBackground[index], color);
        cellBackground[index] = color;
        if (oldColor != null && oldColor.equals(color)) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUNDS, wasBackgrounds, self -> self.cellBackground);
            return;
        }
        cached = true;
        redraw(index);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUNDS, wasBackgrounds, self -> self.cellBackground);
    }

    /**
     * Sets the checked state of the receiver.
     *
     * @param checked the new checked state
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     */
    public void setChecked(boolean checked) {
        checkWidget();
        boolean wasChecked = this.checked;
        if ((parent.style & SWT.CHECK) == 0) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.CHECKED, wasChecked, self -> self.checked);
            return;
        }
        if (this.checked == checked) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.CHECKED, wasChecked, self -> self.checked);
            return;
        }
        this.checked = checked;
        cached = true;
        redraw(-1);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.CHECKED, wasChecked, self -> self.checked);
    }

    /**
     * Sets the expanded state of the receiver.
     *
     * @param expanded the new expanded state
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     */
    public void setExpanded(boolean expanded) {
        checkWidget();
        boolean wasExpanded = this.expanded;
        boolean wasGrayed = this.grayed;
        Color wasForeground = this.foreground;
        Font wasFont = this.font;
        boolean wasChecked = this.checked;
        Color wasBackground = this.background;
        /* Do nothing when the item is a leaf or already expanded */
        if (itemCount == 0 || expanded == getExpanded()) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUND, wasBackground, self -> self.background);
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.CHECKED, wasChecked, self -> self.checked);
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONT, wasFont, self -> self.font);
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUND, wasForeground, self -> self.foreground);
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.GRAYED, wasGrayed, self -> self.grayed);
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.EXPANDED, wasExpanded, self -> self.expanded);
            return;
        }
        ((DartTree) parent.getImpl()).checkItems();
        ((DartTree) parent.getImpl()).ignoreExpand = true;
        getValue().markDirty(VTreeItem.TEXTS);
        getValue().markDirty(VTreeItem.IMAGES);
        this.expanded = expanded;
        ((DartTree) parent.getImpl()).onItemExpanded(this.getApi(), expanded);
        if (expanded) {
        } else {
        }
        ((DartTree) parent.getImpl()).ignoreExpand = false;
        getValue().markDirty(VTreeItem.TEXTS);
        getValue().markDirty(VTreeItem.IMAGES);
        cached = true;
        if (!expanded) {
            ((DartTree) parent.getImpl()).setScrollWidth();
            getValue().markDirty(VTreeItem.TEXTS);
            getValue().markDirty(VTreeItem.IMAGES);
        }
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUND, wasBackground, self -> self.background);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.CHECKED, wasChecked, self -> self.checked);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONT, wasFont, self -> self.font);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUND, wasForeground, self -> self.foreground);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.GRAYED, wasGrayed, self -> self.grayed);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.EXPANDED, wasExpanded, self -> self.expanded);
    }

    /**
     * Sets the font that the receiver will use to paint textual information
     * for this item to the font specified by the argument, or to the default font
     * for that kind of control if the argument is null.
     *
     * @param font the new font (or null)
     *
     * @exception IllegalArgumentException <ul>
     *    <li>ERROR_INVALID_ARGUMENT - if the argument has been disposed</li>
     * </ul>
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.0
     */
    public void setFont(Font font) {
        checkWidget();
        Font[] wasFonts = this.cellFont;
        wasFonts = dev.equo.swt.ChangeMarks.copy(wasFonts);
        Font wasFont = this.font;
        font = GraphicsUtils.copyFont(font);
        if (font != null && font.isDisposed()) {
            error(SWT.ERROR_INVALID_ARGUMENT);
        }
        Font oldFont = this.font;
        if (oldFont == font) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONT, wasFont, self -> self.font);
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONTS, wasFonts, self -> self.cellFont);
            return;
        }
        this.font = font;
        if (oldFont != null && oldFont.equals(font)) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONT, wasFont, self -> self.font);
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONTS, wasFonts, self -> self.cellFont);
            return;
        }
        width = -1;
        cached = true;
        redraw(-1);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONT, wasFont, self -> self.font);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONTS, wasFonts, self -> self.cellFont);
    }

    /**
     * Sets the font that the receiver will use to paint textual information
     * for the specified cell in this item to the font specified by the
     * argument, or to the default font for that kind of control if the
     * argument is null.
     *
     * @param index the column index
     * @param font the new font (or null)
     *
     * @exception IllegalArgumentException <ul>
     *    <li>ERROR_INVALID_ARGUMENT - if the argument has been disposed</li>
     * </ul>
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.1
     */
    public void setFont(int index, Font font) {
        checkWidget();
        Font wasFont = this.font;
        Font[] wasFonts = this.cellFont;
        wasFonts = dev.equo.swt.ChangeMarks.copy(wasFonts);
        if (font != null && font.isDisposed()) {
            error(SWT.ERROR_INVALID_ARGUMENT);
        }
        int count = Math.max(1, ((DartTree) parent.getImpl()).columnCount);
        if (0 > index || index > count - 1) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONTS, wasFonts, self -> self.cellFont);
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONT, wasFont, self -> self.font);
            return;
        }
        if (cellFont == null) {
            if (font == null) {
                dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONTS, wasFonts, self -> self.cellFont);
                dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONT, wasFont, self -> self.font);
                return;
            }
            cellFont = new Font[count];
        }
        Font oldFont = cellFont[index];
        if (oldFont == font) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONTS, wasFonts, self -> self.cellFont);
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONT, wasFont, self -> self.font);
            return;
        }
        dev.equo.swt.ChangeMarks.ifDiffers(this, VTreeItem.FONTS, cellFont[index], font);
        cellFont[index] = font;
        if (oldFont != null && oldFont.equals(font)) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONTS, wasFonts, self -> self.cellFont);
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONT, wasFont, self -> self.font);
            return;
        }
        width = -1;
        cached = true;
        redraw(index);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONTS, wasFonts, self -> self.cellFont);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONT, wasFont, self -> self.font);
    }

    /**
     * Sets the receiver's foreground color to the color specified
     * by the argument, or to the default system color for the item
     * if the argument is null.
     *
     * @param color the new color (or null)
     *
     * @exception IllegalArgumentException <ul>
     *    <li>ERROR_INVALID_ARGUMENT - if the argument has been disposed</li>
     * </ul>
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 2.0
     */
    public void setForeground(Color color) {
        checkWidget();
        Color[] wasForegrounds = this.cellForeground;
        wasForegrounds = dev.equo.swt.ChangeMarks.copy(wasForegrounds);
        Color wasForeground = this.foreground;
        color = GraphicsUtils.copyColor(color);
        if (color != null && color.isDisposed()) {
            error(SWT.ERROR_INVALID_ARGUMENT);
        }
        Color oldColor = foreground;
        if (oldColor == color) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUND, wasForeground, self -> self.foreground);
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUNDS, wasForegrounds, self -> self.cellForeground);
            return;
        }
        foreground = color;
        if (oldColor != null && oldColor.equals(color)) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUND, wasForeground, self -> self.foreground);
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUNDS, wasForegrounds, self -> self.cellForeground);
            return;
        }
        cached = true;
        redraw(-1);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUND, wasForeground, self -> self.foreground);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUNDS, wasForegrounds, self -> self.cellForeground);
    }

    /**
     * Sets the foreground color at the given column index in the receiver
     * to the color specified by the argument, or to the default system color for the item
     * if the argument is null.
     *
     * @param index the column index
     * @param color the new color (or null)
     *
     * @exception IllegalArgumentException <ul>
     *    <li>ERROR_INVALID_ARGUMENT - if the argument has been disposed</li>
     * </ul>
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.1
     */
    public void setForeground(int index, Color color) {
        checkWidget();
        Color[] wasForegrounds = this.cellForeground;
        wasForegrounds = dev.equo.swt.ChangeMarks.copy(wasForegrounds);
        if (color != null && color.isDisposed()) {
            error(SWT.ERROR_INVALID_ARGUMENT);
        }
        int count = Math.max(1, ((DartTree) parent.getImpl()).columnCount);
        if (0 > index || index > count - 1) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUNDS, wasForegrounds, self -> self.cellForeground);
            return;
        }
        if (cellForeground == null) {
            if (color == null) {
                dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUNDS, wasForegrounds, self -> self.cellForeground);
                return;
            }
            cellForeground = new Color[count];
        }
        Color oldColor = cellForeground[index];
        if (oldColor == color) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUNDS, wasForegrounds, self -> self.cellForeground);
            return;
        }
        dev.equo.swt.ChangeMarks.ifDiffers(this, VTreeItem.FOREGROUNDS, cellForeground[index], color);
        cellForeground[index] = color;
        if (oldColor != null && oldColor.equals(color)) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUNDS, wasForegrounds, self -> self.cellForeground);
            return;
        }
        cached = true;
        redraw(index);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUNDS, wasForegrounds, self -> self.cellForeground);
    }

    /**
     * Sets the grayed state of the checkbox for this item.  This state change
     * only applies if the Tree was created with the SWT.CHECK style.
     *
     * @param grayed the new grayed state of the checkbox
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     */
    public void setGrayed(boolean grayed) {
        checkWidget();
        boolean wasGrayed = this.grayed;
        if ((parent.style & SWT.CHECK) == 0) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.GRAYED, wasGrayed, self -> self.grayed);
            return;
        }
        if (this.grayed == grayed) {
            dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.GRAYED, wasGrayed, self -> self.grayed);
            return;
        }
        this.grayed = grayed;
        cached = true;
        redraw(-1);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.GRAYED, wasGrayed, self -> self.grayed);
    }

    /**
     * Sets the image for multiple columns in the tree.
     *
     * @param images the array of new images
     *
     * @exception IllegalArgumentException <ul>
     *    <li>ERROR_NULL_ARGUMENT - if the array of images is null</li>
     *    <li>ERROR_INVALID_ARGUMENT - if one of the images has been disposed</li>
     * </ul>
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.1
     */
    public void setImage(Image[] images) {
        checkWidget();
        if (images == null)
            error(SWT.ERROR_NULL_ARGUMENT);
        for (int i = 0; i < images.length; i++) {
            setImage(i, images[i]);
        }
    }

    /**
     * Sets the receiver's image at a column.
     *
     * @param index the column index
     * @param image the new image
     *
     * @exception IllegalArgumentException <ul>
     *    <li>ERROR_INVALID_ARGUMENT - if the image has been disposed</li>
     * </ul>
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.1
     */
    public void setImage(int index, Image image) {
        checkWidget();
        Image wasImage = this.image;
        boolean wasGrayed = this.grayed;
        Color wasForeground = this.foreground;
        Font wasFont = this.font;
        boolean wasChecked = this.checked;
        Color wasBackground = this.background;
        image = org.eclipse.swt.graphics.GraphicsUtils.copyImage(getDisplay(), image);
        if (image != null && image.isDisposed()) {
            error(SWT.ERROR_INVALID_ARGUMENT);
        }
        if (((DartTree) parent.getImpl()).imageBounds == null && image != null) {
            getValue().markDirty(VTreeItem.TEXTS);
            getValue().markDirty(VTreeItem.IMAGES);
        }
        if (index == 0) {
            if (image != null && image.type == SWT.ICON) {
                if (image.equals(this.image)) {
                    dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUND, wasBackground, self -> self.background);
                    dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.CHECKED, wasChecked, self -> self.checked);
                    dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONT, wasFont, self -> self.font);
                    dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUND, wasForeground, self -> self.foreground);
                    dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.GRAYED, wasGrayed, self -> self.grayed);
                    dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.IMAGE, wasImage, self -> self.image);
                    return;
                }
            }
            width = -1;
            super.setImage(image);
        }
        int count = Math.max(1, ((DartTree) parent.getImpl()).columnCount);
        if (0 <= index && index < count) {
            if (images == null)
                images = new Image[count];
            if (image != null && image.type == SWT.ICON) {
                if (image.equals(images[index])) {
                    dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUND, wasBackground, self -> self.background);
                    dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.CHECKED, wasChecked, self -> self.checked);
                    dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONT, wasFont, self -> self.font);
                    dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUND, wasForeground, self -> self.foreground);
                    dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.GRAYED, wasGrayed, self -> self.grayed);
                    dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.IMAGE, wasImage, self -> self.image);
                    return;
                }
            }
            dev.equo.swt.ChangeMarks.ifDiffers(this, VTreeItem.IMAGES, images[index], image);
            if (index == 0)
                dev.equo.swt.ChangeMarks.ifDiffers(this, VTreeItem.IMAGE, images[index], image);
            images[index] = image;
        }
        if (TreeHelper.keepFirstColumnImageSlot(this, index, image))
            ((DartTree) parent.getImpl()).getValue().markDirty(VTree.FIRST_COLUMN_IMAGE);
        cached = true;
        if (index == 0) {
            ((DartTree) parent.getImpl()).setScrollWidth(this.getApi());
            getValue().markDirty(VTreeItem.TEXTS);
            getValue().markDirty(VTreeItem.IMAGES);
        }
        if (0 <= index && index < count)
            redraw(index);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUND, wasBackground, self -> self.background);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.CHECKED, wasChecked, self -> self.checked);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONT, wasFont, self -> self.font);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUND, wasForeground, self -> self.foreground);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.GRAYED, wasGrayed, self -> self.grayed);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.IMAGE, wasImage, self -> self.image);
    }

    @Override
    public void setImage(Image image) {
        checkWidget();
        setImage(0, image);
    }

    /**
     * Sets the number of child items contained in the receiver.
     * <p>
     * The fastest way to insert many items is:
     * <ol>
     * <li>Use {@link Tree#setRedraw} to disable drawing during bulk insert</li>
     * <li>Collapse the parent item before inserting (gives massive improvement on Windows)</li>
     * </ol>
     *
     * @param count the number of items
     *
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.2
     */
    public void setItemCount(int count) {
        checkWidget();
        boolean wasGrayed = this.grayed;
        Color wasForeground = this.foreground;
        Font wasFont = this.font;
        boolean wasChecked = this.checked;
        Color wasBackground = this.background;
        count = Math.max(0, count);
        ((DartTree) parent.getImpl()).setItemCount(this.getApi(), count);
        getValue().markDirty(VTreeItem.TEXTS);
        getValue().markDirty(VTreeItem.IMAGES);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUND, wasBackground, self -> self.background);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.CHECKED, wasChecked, self -> self.checked);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONT, wasFont, self -> self.font);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUND, wasForeground, self -> self.foreground);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.GRAYED, wasGrayed, self -> self.grayed);
    }

    /**
     * Sets the text for multiple columns in the tree.
     * <p>
     * Note: If control characters like '\n', '\t' etc. are used
     * in the string, then the behavior is platform dependent.
     * </p>
     * @param strings the array of new strings
     *
     * @exception IllegalArgumentException <ul>
     *    <li>ERROR_NULL_ARGUMENT - if the text is null</li>
     * </ul>
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.1
     */
    public void setText(String[] strings) {
        checkWidget();
        if (strings == null)
            error(SWT.ERROR_NULL_ARGUMENT);
        for (int i = 0; i < strings.length; i++) {
            String string = strings[i];
            if (string != null)
                setText(i, string);
        }
    }

    /**
     * Sets the receiver's text at a column
     * <p>
     * Note: If control characters like '\n', '\t' etc. are used
     * in the string, then the behavior is platform dependent.
     * </p>
     * @param index the column index
     * @param string the new text
     *
     * @exception IllegalArgumentException <ul>
     *    <li>ERROR_NULL_ARGUMENT - if the text is null</li>
     * </ul>
     * @exception SWTException <ul>
     *    <li>ERROR_WIDGET_DISPOSED - if the receiver has been disposed</li>
     *    <li>ERROR_THREAD_INVALID_ACCESS - if not called from the thread that created the receiver</li>
     * </ul>
     *
     * @since 3.1
     */
    public void setText(int index, String string) {
        checkWidget();
        String wasText = this.text;
        boolean wasGrayed = this.grayed;
        Color wasForeground = this.foreground;
        Font wasFont = this.font;
        boolean wasChecked = this.checked;
        Color wasBackground = this.background;
        if (string == null)
            error(SWT.ERROR_NULL_ARGUMENT);
        if (index == 0) {
            if (string.equals(text)) {
                dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUND, wasBackground, self -> self.background);
                dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.CHECKED, wasChecked, self -> self.checked);
                dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONT, wasFont, self -> self.font);
                dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUND, wasForeground, self -> self.foreground);
                dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.GRAYED, wasGrayed, self -> self.grayed);
                dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.TEXT, wasText, self -> self.text);
                return;
            }
            width = -1;
            super.setText(string);
        }
        int count = Math.max(1, ((DartTree) parent.getImpl()).columnCount);
        if (0 <= index && index < count) {
            if (strings == null)
                strings = new String[count];
            if (string.equals(strings[index])) {
                dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUND, wasBackground, self -> self.background);
                dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.CHECKED, wasChecked, self -> self.checked);
                dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONT, wasFont, self -> self.font);
                dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUND, wasForeground, self -> self.foreground);
                dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.GRAYED, wasGrayed, self -> self.grayed);
                dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.TEXT, wasText, self -> self.text);
                return;
            }
            dev.equo.swt.ChangeMarks.ifDiffers(this, VTreeItem.TEXTS, strings[index], string);
            if (index == 0)
                dev.equo.swt.ChangeMarks.ifDiffers(this, VTreeItem.TEXT, strings[index], string);
            strings[index] = string;
        }
        cached = true;
        if (index == 0) {
            ((DartTree) parent.getImpl()).setScrollWidth(this.getApi());
            getValue().markDirty(VTreeItem.TEXTS);
            getValue().markDirty(VTreeItem.IMAGES);
        }
        if (0 <= index && index < count)
            redraw(index);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.BACKGROUND, wasBackground, self -> self.background);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.CHECKED, wasChecked, self -> self.checked);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FONT, wasFont, self -> self.font);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.FOREGROUND, wasForeground, self -> self.foreground);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.GRAYED, wasGrayed, self -> self.grayed);
        dev.equo.swt.ChangeMarks.ifChanged(this, VTreeItem.TEXT, wasText, self -> self.text);
    }

    @Override
    public void setText(String string) {
        checkWidget();
        setText(0, string);
    }

    void updateExpanded() {
        if (itemCount == 0)
            return;
        TreeHelper.compactItems(this);
        for (int i = 0; i < itemCount; i++) {
            if (items[i] != null)
                ((DartTreeItem) items[i].getImpl()).updateExpanded();
        }
    }

    public Tree _parent() {
        return parent;
    }

    public TreeItem _parentItem() {
        return parentItem;
    }

    public TreeItem[] _items() {
        return items;
    }

    public int _itemCount() {
        return itemCount;
    }

    public String[] _strings() {
        return strings;
    }

    public Image[] _images() {
        return images;
    }

    public boolean _checked() {
        return checked;
    }

    public boolean _grayed() {
        return grayed;
    }

    public boolean _cached() {
        return cached;
    }

    public boolean _expanded() {
        return expanded;
    }

    public Color _foreground() {
        return foreground;
    }

    public Color _background() {
        return background;
    }

    public Color[] _cellForeground() {
        return cellForeground;
    }

    public Color[] _cellBackground() {
        return cellBackground;
    }

    public Font _font() {
        return font;
    }

    public Font[] _cellFont() {
        return cellFont;
    }

    public int _width() {
        return width;
    }

    public Font getExplicitFont() {
        return font;
    }

    int itemsStart;

    public Image[] getImages() {
        return TreeHelper.getImages(this);
    }

    public String[] getTexts() {
        return TreeHelper.getTexts(this);
    }

    public int[] getPaintedTexts() {
        return TreeHelper.getPaintedTexts(this);
    }

    public int[] getPaintedImages() {
        return TreeHelper.getPaintedImages(this);
    }

    boolean ownerDrawOverlay;

    public void setImages(Image[] value) {
        TreeHelper.setImages(value, this);
    }

    public FlutterBridge getBridge() {
        if (bridge != null)
            return bridge;
        Composite p = parent;
        while (p != null && !(p.getImpl() instanceof DartWidget)) p = p.getImpl()._parent();
        if (p != null)
            return ((DartWidget) p.getImpl()).getBridge();
        Display display = getDisplay();
        if (display != null && display.getImpl() instanceof DartDisplay)
            return ((DartDisplay) display.getImpl()).getDisplayBridge();
        return null;
    }

    protected void _hookEvents() {
        super._hookEvents();
    }

    public TreeItem getApi() {
        if (api == null)
            api = TreeItem.createApi(this);
        return (TreeItem) api;
    }

    public VTreeItem getValue() {
        if (value == null)
            value = new VTreeItem(this);
        return (VTreeItem) value;
    }
}
