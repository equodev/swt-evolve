import 'dart:async' show scheduleMicrotask;
import 'utils/test_anchors.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;

import 'package:flutter/gestures.dart' show kPrimaryButton, kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:swtflutter/src/impl/tree_evolve.dart';
import '../comm/v_registry.dart';
import '../gen/treeitem.dart';
import '../gen/treecolumn.dart';
import '../gen/image.dart';
import '../impl/item_evolve.dart';
import '../gen/event.dart';
import '../gen/swt.dart';
import 'color_utils.dart';
import 'control_evolve.dart';
import 'utils/image_utils.dart';
import '../theme/theme_extensions/tree_theme_extension.dart';
import '../theme/theme_settings/tree_theme_settings.dart';
import '../gen/button.dart';
import '../gen/widgets.dart' show WireKey, WireChannel;
import 'utils/column_order.dart';
import 'utils/dnd_utils.dart';
import 'utils/widget_utils.dart';
import 'owner_draw_overlay.dart';
import 'table_evolve.dart' show TableCellShape, tableCellShape;
import 'utils/dnd_session.dart' show ActiveDragTracker;
import 'menu_evolve.dart' show OwnPressListener;

class TreeItemImpl<T extends TreeItemSwt, V extends VTreeItem>
    extends ItemImpl<T, V> {
  TreeItemContext? _context;

  bool _isHovered = false;

  /// What is painted behind this row's text in the current build: its own background over the
  /// tree's.
  Color? _rowGround;
  Offset? _lastTapPosition;
  Offset? _lastTapGlobalPosition;
  int? _secondaryPressPointer;
  Offset? _secondaryPressAt;

  /// The pointer of the last context-menu press on this row, a macOS Ctrl+Click included.
  int? _menuPressPointer;

  /// Whether the press under way landed on the row's check box.
  bool _pressOnCheckbox = false;

  /// Whether the press under way left a multiple selection to collapse on the release.
  bool _selectOnRelease = false;

  @override
  void dispose() {
    _context?.treeImpl?.rowGone(state.id, context as Element);
    super.dispose();
  }

  @override
  void setValue(V value) {
    super.setValue(value);
    _context?.treeImpl?.itemContentChanged();
    // The Tree lays every visible row out from one flattened list, so what is under this item is
    // the Tree's to redraw.
    final change = lastChange;
    // Only Java naming the item's own expanded state answers an open it was asked for: its children
    // alone, or a widget it holds, can change in another flush while the Expand listener still runs.
    if (change != null ? !change.ofHeld && change.touches(WireKey.k_TreeItem_expanded) : state.expanded == true) {
      _context?.treeImpl?.expandAnswered(state.id);
    }
    if (change == null || change.touches(WireKey.k_TreeItem_expanded) || change.touches(WireKey.k_TreeItem_items)) {
      _context?.treeImpl?.itemStructureChanged();
    }
  }

  Widget _wrapItemForDrag(Widget row) {
    final ctx = _context;
    if (ctx == null) return row;
    final parentTree = ctx.parentTree;
    final parentTreeValue = ctx.parentTreeValue;
    final treeImpl = ctx.treeImpl;

    return wrapDraggable<DndDragPayload>(
      child: row,
      data: DndDragPayload(sourceControlId: parentTreeValue.id, itemId: state.id),
      widget: parentTree,
      state: parentTreeValue,
      // The plain row: the drag image lives in the Overlay, outside the Tree whose drop feedback
      // [content] follows. As wide as the row is on screen, where the list gives it its width.
      feedbackBuilder: (_) => SizedBox(
        width: (context.findRenderObject() as RenderBox?)?.size.width,
        child: Opacity(
          opacity: Theme.of(context).extension<TreeThemeExtension>()?.dragImageOpacity ?? 0.85,
          child: Material(type: MaterialType.transparency, child: row),
        ),
      ),
      dragDetectEvent: () => treeImpl?.dragDetectPayload() ?? VEvent(),
      beforeDragDetect: () {
        // A drag carries the selection: starting one on a selected row keeps the rows selected
        // with it, and only a row outside the selection replaces it.
        if (treeImpl == null || treeImpl.isItemSelected(state.id)) return;
        treeImpl.handleTreeItemSelection(state.id, notifyJava: false);
        final e = _createEvent();
        e.count = 1;
        e.button = 1;
        parentTree.sendSelectionSelection(parentTreeValue, treeImpl.withSelection(e));
      },
    );
  }

  void _sendStartEditing() {
    if (_context?.parentTree != null && _context?.parentTreeValue != null) {
      final e = _createEvent();
      e.x = _lastTapPosition?.dx.round();

      // Calculate the absolute Y position within the Tree
      final widgetTheme = Theme.of(context).extension<TreeThemeExtension>();
      if (widgetTheme != null && _context?.treeImpl != null) {
        final itemIndex = _context!.treeImpl!.findItemIndex(state.id);
        final hasMultiColumn =
            (_context!.treeImpl!.getTreeColumns().length) > 1;
        final itemHeight = _context!.treeImpl!.cachedItemHeight ??
            (hasMultiColumn
                ? widgetTheme.itemHeightWithCols
                : (widgetTheme.itemHeight + widgetTheme.itemPadding.vertical));

        // Calculate header offset
        double headerOffset = 0.0;
        final columns = _context!.treeImpl!.getTreeColumns();
        final headerVisible = _context!.parentTreeValue.headerVisible;
        if ((headerVisible == true || columns.isNotEmpty) &&
            columns.isNotEmpty) {
          headerOffset = hasMultiColumn
              ? widgetTheme.headerHeightWithCols
              : widgetTheme.headerHeight;
        }

        // Calculate absolute Y: header + (itemIndex * itemHeight) + localY
        final absoluteY =
            headerOffset +
            (itemIndex * itemHeight) +
            (_lastTapPosition?.dy ?? 0);
        e.y = absoluteY.round();
      } else {
        e.y = _lastTapPosition?.dy.round();
      }

      e.index = state.id;
      e.count = 2;
      e.button = 1;
      _context!.parentTree.sendEvent(
        _context!.parentTreeValue,
        WireChannel.mouseMouseDoubleClick,
        e,
      );
    }
  }

  void _toggleExpand(bool expanded) {
    final treeImpl = _context?.treeImpl;
    if (treeImpl == null) return;
    final e = _createEvent();
    if (!treeImpl.expandFromInput(state.id, !expanded)) return;
    if (expanded) {
      _context!.parentTree.sendTreeCollapse(_context!.parentTreeValue, e);
    } else {
      _context!.parentTree.sendTreeExpand(_context!.parentTreeValue, e);
    }
  }

  VEvent _createEvent({int? detail, int? stateMask}) {
    final widgetTheme = Theme.of(context).extension<TreeThemeExtension>();
    var e = VEvent();
    if (_context?.treeImpl != null && widgetTheme != null) {
      e.index = _context!.treeImpl!.findItemIndex(state.id);
      e.itemId = state.id;
      e.detail = detail ?? widgetTheme.eventDefaultDetail;
      e.x = widgetTheme.eventDefaultX;
      e.y = widgetTheme.eventDefaultY;
      e.width = widgetTheme.eventDefaultWidth.round();
      e.height = widgetTheme.eventDefaultHeight.round();
      if (stateMask != null) {
        e.stateMask = stateMask;
      }
    }
    return e;
  }

  VEvent _withSelection(VEvent e) => _context?.treeImpl?.withSelection(e) ?? e;

  /// Selects this row as a press does, reporting it with the button and the modifiers held.
  void _selectRow(TreeImpl treeImpl, {required bool toggle, required bool isShiftPressed}) {
    treeImpl.handleTreeItemSelection(
      state.id,
      toggle: toggle,
      isShiftPressed: isShiftPressed,
      notifyJava: false,
    );
    final e = _createEvent(stateMask: treeImpl.swtStateMask(released: false) | SWT.BUTTON1);
    _context?.parentTree.sendSelectionSelection(_context!.parentTreeValue, _withSelection(e));
  }

  void _selectForContextMenu({required int button}) {
    if (!(_context?.parentTreeValue.enabled ?? true)) return;
    if (_context?.treeImpl?.isItemSelected(state.id) ?? false) return;
    _context?.treeImpl?.handleTreeItemSelection(state.id, notifyJava: false);
    // The button the press holds, as the native's Selection carries it.
    final e = _createEvent(stateMask: button == 3 ? SWT.BUTTON3 : SWT.BUTTON2);
    _context?.parentTree.sendSelectionSelection(
      _context!.parentTreeValue,
      _withSelection(e),
    );
  }

  /// Lets the tree select this item right before it sends MenuDetect: this pointer-down
  /// reaches the item before the tree's own. The menu opens on the secondary release from here,
  /// not from a tap recognizer: a click that dismisses an open popup loses the gesture arena to
  /// it, and natively that same click still opens the new menu.
  Widget _notingContextMenuPress(Widget child) => Listener(
        onPointerDown: (PointerDownEvent e) {
          final button = ControlImpl.swtButtonOf(e.buttons);
          if (!ControlImpl.isMenuDetectTrigger(button)) return;
          _context?.treeImpl?.selectBeforeMenuDetect =
              () => _selectForContextMenu(button: button);
          _menuPressPointer = e.pointer;
          if (button != 3) return;
          _secondaryPressPointer = e.pointer;
          _secondaryPressAt = e.position;
          _lastTapPosition = e.localPosition;
          _lastTapGlobalPosition = e.position;
        },
        onPointerUp: (PointerUpEvent e) {
          if (e.pointer != _secondaryPressPointer) return;
          _secondaryPressPointer = null;
          if ((e.position - _secondaryPressAt!).distance > kTouchSlop) return;
          if (!ControlImpl.claimMenuRelease(e)) return;
          if (_context?.treeImpl?.menuOpensOnVerdict(e.pointer) ?? false) return;
          _openContextMenu();
        },
        onPointerCancel: (PointerCancelEvent e) {
          if (e.pointer == _secondaryPressPointer) _secondaryPressPointer = null;
        },
        child: child,
      );

  /// No selection here: the press made it before MenuDetect, and a listener may have changed it.
  void _openContextMenu() {
    if (!(_context?.parentTreeValue.enabled ?? true)) return;
    if (_lastTapGlobalPosition != null) {
      _context?.treeImpl?.openContextMenu(_lastTapGlobalPosition!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shownIn = _context?.treeImpl;
    _context = TreeItemContext.of(context);
    final tree = _context?.treeImpl;
    if (!identical(shownIn, tree)) shownIn?.rowGone(state.id, context as Element);
    tree?.rowShown(state.id, context as Element);

    final widgetTheme = Theme.of(context).extension<TreeThemeExtension>();
    if (widgetTheme == null) {
      return const SizedBox.shrink();
    }

    if (_context == null) {
      // Standalone mode used by the measure tool — render as a single row without tree context.
      final textColor = getTreeItemTextColor(context, state, widgetTheme, false, true,
          parentForeground: ParentForegroundScope.of(context));
      final image = _treeColumnImage();
      return Container(
        padding: widgetTheme.itemPadding,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (image != null)
              Container(
                margin: EdgeInsets.only(right: widgetTheme.itemIconSpacing),
                child: _buildItemIcon(widgetTheme, true, false, false, false, image),
              ),
            Flexible(
              child: _buildCellText(
                context: context,
                text: state.text ?? "",
                textColor: textColor,
                theme: widgetTheme,
                columnAlignment: null,
                cellPadding: EdgeInsets.zero,
                columnIndex: 0,
              ),
            ),
          ],
        ),
      );
    }

    // A row gains a child node (the expander) when its children arrive; as a button its role, and
    // so its identifier, survive that.
    return tagSemantics(state, buildTreeItemContent(context));
  }

  /// Whether the row's owner-draw overlay draws [column] of what [painted] names: it does once it
  /// shows, and until then the row draws it itself.
  bool _overlayDraws(List<int>? painted, int column) =>
      (painted?.contains(column) ?? false) && OwnerDrawnRowOverlay.isShown(state.id!);

  /// The icon for the tree column, which is the only column a tree row draws one in.
  ///
  /// A null entry in [VTreeItem.images] is an answer, not a gap: it is how Java says the row's
  /// owner-draw overlay paints that icon, so falling back to [VTreeItem.image] would draw it twice.
  VImage? _treeColumnImage() {
    if (_overlayDraws(state.paintedImages, 0)) return null;
    final images = state.images;
    if (images == null || images.isEmpty) return state.image;
    return images[0];
  }

  /// An empty icon slot: once a row of the tree has had a first-column image, the rows without one
  /// keep its place, so every row starts its text at the same x (VTree.firstColumnImage).
  bool _keepsEmptyImageSlot(VImage? image) =>
      image == null &&
      (_context?.parentTreeValue.firstColumnImage ?? false) &&
      !_overlayDraws(state.paintedImages, 0);

  Widget buildTreeItemContent(BuildContext context) {
    final widgetTheme = Theme.of(context).extension<TreeThemeExtension>();
    if (widgetTheme == null) {
      return Text(state.text ?? "");
    }

    final String text = state.text ?? "";
    // Java leaves texts out when it would only repeat text.
    final List<String?>? texts = state.texts ?? (state.text != null ? [state.text] : null);
    final bool expanded = state.expanded ?? false;
    final bool hasChildren = state.hasChildItems;
    final bool isCheckMode = _context?.isCheckMode ?? false;
    final bool checked = state.checked ?? false;
    final bool grayed = state.grayed ?? false;
    final int level = _context?.level ?? 0;
    // An owner-drawn cell's icon only ever exists as what the SWT.PaintItem listener drew, which
    // Java reports in images[0]; a cell that set one the ordinary way reports it in both.
    final VImage? image = _treeColumnImage();

    final bool selected = _context?.treeImpl?.isItemSelected(state.id) ?? false;
    final bool enabled = _context?.parentTreeValue.enabled ?? true;
    final bool nextItemSelected =
        _context?.treeImpl?.isNextItemSelected(state.id) ?? false;

    final bgColor = getTreeItemBackgroundColor(
      state,
      widgetTheme,
      selected,
      _isHovered && !selected,
      enabled,
    );
    final rowGround = Color.alphaBlend(
        bgColor, enabled ? widgetTheme.backgroundColor : widgetTheme.disabledBackgroundColor);
    _rowGround = rowGround;
    final textColor = getTreeItemTextColor(
      context,
      state,
      widgetTheme,
      selected,
      enabled,
      parentForeground: ParentForegroundScope.of(context),
      background: rowGround,
    );

    // The width when the Tree gives its rows none ([TreeImpl.rowWidth]).
    double? totalTreeWidth;
    final effectiveWidths = TreeEffectiveColumnWidthsProvider.of(context);
    {
      if (effectiveWidths != null && effectiveWidths.isNotEmpty) {
        final prefix =
            widgetTheme.expandIconSize + widgetTheme.expandIconSpacing;
        totalTreeWidth = prefix + effectiveWidths.reduce((a, b) => a + b);
      } else {
        final columns = _context?.treeImpl?.getTreeColumns() ?? [];
        if (columns.isNotEmpty) {
          double calculatedWidth = 0.0;
          for (final column in columns) {
            calculatedWidth +=
                (column.width ?? widgetTheme.columnDefaultWidth.round())
                    .toDouble();
          }
          totalTreeWidth =
              widgetTheme.expandIconSize +
              widgetTheme.expandIconSpacing +
              calculatedWidth;
        }
      }
    }

    final bool hasMultiColumn =
        (_context?.treeImpl?.getTreeColumns().length ?? 0) > 1;
    // Rows share one height; the parent's cached value already honours an owner-draw row that asked
    // for more than the theme row (VTree.ownerDrawItemHeight), so the row matches the slot.
    final double effectiveItemHeight = _context?.treeImpl?.cachedItemHeight ??
        (hasMultiColumn
            ? widgetTheme.itemHeightWithCols
            : (widgetTheme.itemHeight + widgetTheme.itemPadding.vertical));

    return TreeRowWidth(
      width: _context?.treeImpl?.rowWidth,
      fallback: totalTreeWidth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _wrapItemForDrag(
            _withOwnerDrawOverlay(_buildItemRow(
              context: context,
              widgetTheme: widgetTheme,
              texts: texts,
              text: text,
              textColor: textColor,
              level: level,
              hasChildren: hasChildren,
              expanded: expanded,
              isCheckMode: isCheckMode,
              checked: checked,
              grayed: grayed,
              enabled: enabled,
              selected: selected,
              image: image,
              bgColor: state.paintedTexts != null ? Colors.transparent : bgColor,
              nextItemSelected: nextItemSelected,
              hasMultiColumn: hasMultiColumn,
              effectiveItemHeight: effectiveItemHeight,
            ),
            background: BoxDecoration(
              color: bgColor,
              borderRadius: hasMultiColumn
                  ? null
                  : BorderRadius.circular(widgetTheme.borderRadius),
            ),
            // Without the hover tint, so passing the pointer over a row doesn't repaint it.
            ground: _isHovered && !selected
                ? Color.alphaBlend(
                    getTreeItemBackgroundColor(state, widgetTheme, selected, false, enabled),
                    enabled ? widgetTheme.backgroundColor : widgetTheme.disabledBackgroundColor)
                : rowGround,
            selected: selected,
            minContrast: widgetTheme.minTextContrast),
          ),
          if (expanded && hasChildren && (_context?.renderChildItems ?? true))
            ...buildChildItems(),
        ],
      ),
    );
  }

  /// Lays what an owner-drawing Tree paints into this row under the row, and never over its
  /// children.
  ///
  /// Under, not over: the overlay replays the row's SWT.EraseItem drawing, which is the cell
  /// background, and an app that leaves SWT.FOREGROUND set still expects SWT to draw the item's own
  /// text on top of it. Laid over the row, that background hid every cell whose text the row itself
  /// paints. The row's own [background] (hover, selection) goes under the overlay, not with the row,
  /// or it covers the overlay's drawing.
  Widget _withOwnerDrawOverlay(Widget row,
      {required BoxDecoration background,
      required Color ground,
      required bool selected,
      required double minContrast}) {
    // Always a Stack, so the row is not remounted when the overlay arrives.
    return Stack(
      children: [
        if (state.paintedTexts != null)
          Positioned.fill(
            key: ValueKey(state.id),
            child: DecoratedBox(
              decoration: background,
              child: OwnerDrawnRowOverlay(
                  itemId: state.id,
                  clipped: _context?.treeImpl?.getTreeColumns().isEmpty ?? true,
                  ground: ground,
                  chosenOn: selected
                      ? OwnerDrawnRowOverlay.listSelectionColor
                      : colorFromVColor(state.background ?? _context?.parentTreeValue.background,
                          defaultColor: Colors.white),
                  background:
                      colorOrNull(state.background ?? _context?.parentTreeValue.background),
                  minContrast: minContrast),
            ),
          ),
        row,
      ],
    );
  }

  List<Widget> buildChildItems() {
    final List<VTreeItem> childItems =
        state.items
            ?.whereType<VTreeItem>()
            .where(
              (childItem) =>
                  (childItem.text != null && childItem.text!.isNotEmpty) ||
                  (childItem.texts != null &&
                      childItem.texts!.any((text) => text?.isNotEmpty == true)) ||
                  childItem.hasChildItems,
            )
            .toList() ??
        [];

    return childItems.map((childItem) {
      return TreeItemContextProvider(
        level: (_context?.level ?? 0) + 1,
        isCheckMode: _context?.isCheckMode ?? false,
        parentTree: _context!.parentTree,
        parentTreeValue: _context!.parentTreeValue,
        treeImpl: _context?.treeImpl,
        treeFont: _context?.treeFont,
        child: TreeItemSwt(
          value: childItem,
          key: ValueKey('tree_child_item_${childItem.id}'),
        ),
      );
    }).toList();
  }

  Widget _buildRowWithColumns(
    BuildContext context,
    List<String?>? texts,
    String text,
    Color textColor,
    TreeThemeExtension widgetTheme,
    int level,
    bool hasChildren,
    bool expanded,
    bool isCheckMode,
    bool checked,
    bool grayed,
    bool enabled,
    bool selected,
    VImage? image,
    bool hasMultiColumn,
  ) {
    final columns = _context?.treeImpl?.getTreeColumns() ?? [];
    final bool hasMultipleColumns = columns.isNotEmpty;

    if (!hasMultipleColumns) {
      return Row(
        children: [
          _buildItemPrefix(
            theme: widgetTheme,
            level: level,
            hasChildren: hasChildren,
            expanded: expanded,
            isCheckMode: isCheckMode,
            checked: checked,
            grayed: grayed,
            enabled: enabled,
            selected: selected,
            image: image,
          ),
          Expanded(
            child: _buildTextContent(
              context,
              texts,
              text,
              textColor,
              widgetTheme,
            ),
          ),
        ],
      );
    }

    final firstColumn = columns[0];
    final effectiveWidths = TreeEffectiveColumnWidthsProvider.of(context);
    final double firstColumnWidth =
        effectiveWidths != null && effectiveWidths.isNotEmpty
        ? effectiveWidths[0]
        : (firstColumn.width ?? widgetTheme.columnDefaultWidth.round())
              .toDouble();

    final String firstColumnText = text.isNotEmpty
        ? text
        : (texts?.isNotEmpty == true ? texts![0] ?? "" : '');

    if (effectiveWidths != null && effectiveWidths.length == columns.length) {
      // Each cell keeps its column's width, as TreeItem.getBounds(i) has it: column 0 holds the
      // indent and the expander, and what does not fit a cell is clipped instead of pushing the
      // next column right.
      final double prefixWidth =
          widgetTheme.itemIndent * level +
          widgetTheme.expandIconSize +
          widgetTheme.expandIconSpacing +
          (isCheckMode ? widgetTheme.checkboxSize + widgetTheme.checkboxSpacing : 0.0) +
          (image != null || _keepsEmptyImageSlot(image)
              ? widgetTheme.itemIconSize + widgetTheme.itemIconSpacing
              : 0.0);
      final cells = <Widget>[
          TreeCellBox(
            key: ValueKey('tree_cell_${state.id}_0'),
            width: firstColumnWidth,
            minContentWidth: prefixWidth,
            child: Row(
              children: [
                _buildItemPrefix(
                  theme: widgetTheme,
                  level: level,
                  hasChildren: hasChildren,
                  expanded: expanded,
                  isCheckMode: isCheckMode,
                  checked: checked,
                  grayed: grayed,
                  enabled: enabled,
                  selected: selected,
                  image: image,
                  hasMultiColumn: hasMultiColumn,
                ),
                Expanded(
                  child: _buildCellText(
                    context: context,
                    text: firstColumnText,
                    textColor: textColor,
                    theme: widgetTheme,
                    columnAlignment: firstColumn.alignment,
                    cellPadding: widgetTheme.cellMultiColumnPadding,
                    columnIndex: 0,
                    hasMultiColumn: hasMultiColumn,
                  ),
                ),
              ],
            ),
          ),
          ...columns.skip(1).toList().asMap().entries.map<Widget>((entry) {
            final int columnIndex = entry.key + 1;
            final column = entry.value;
            final String columnText = _getColumnText(texts, columnIndex);
            final double w = effectiveWidths[columnIndex];
            final imageOnly = _isImageOnly(columnText, columnIndex);
            return TreeCellBox(
              key: ValueKey('tree_cell_${state.id}_$columnIndex'),
              width: w,
              minContentWidth: imageOnly ? widgetTheme.itemIconSize : 0.0,
              hasLabel: !imageOnly,
              child: _buildCellText(
                context: context,
                text: columnText,
                textColor: textColor,
                theme: widgetTheme,
                columnAlignment: column.alignment,
                cellPadding: widgetTheme.cellMultiColumnPadding,
                columnIndex: columnIndex,
                hasMultiColumn: hasMultiColumn,
              ),
            );
          }),
      ];
      // Each cell is drawn where the column order shows its column; the tree column keeps the expander.
      final order = columnDisplayOrder(_context?.treeImpl?.state.columnOrder, cells.length);
      return Row(children: [for (final index in order) cells[index]]);
    }

    return Row(
      children: [
        SizedBox(
          width: firstColumnWidth,
          child: Row(
            children: [
              _buildItemPrefix(
                theme: widgetTheme,
                level: level,
                hasChildren: hasChildren,
                expanded: expanded,
                isCheckMode: isCheckMode,
                checked: checked,
                grayed: grayed,
                enabled: enabled,
                selected: selected,
                image: image,
                hasMultiColumn: hasMultiColumn,
              ),
              Expanded(
                child: _buildCellText(
                  context: context,
                  text: firstColumnText,
                  textColor: textColor,
                  theme: widgetTheme,
                  columnAlignment: firstColumn.alignment,
                  cellPadding: widgetTheme.cellMultiColumnPadding,
                  columnIndex: 0,
                  hasMultiColumn: hasMultiColumn,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _buildOtherColumns(
            context,
            texts,
            textColor,
            widgetTheme,
            columns,
            hasMultiColumn,
          ),
        ),
      ],
    );
  }

  Widget? _buildItemIcon(
    TreeThemeExtension? widgetTheme,
    bool enabled,
    bool selected,
    bool hasChildren,
    bool expanded,
    VImage? image,
  ) {
    // Only show an icon if explicitly provided
    if (image == null) {
      return null;
    }

    final Color iconColor = _getItemIconColor(widgetTheme!, enabled, selected);
    final render = ImageUtils.buildVImageAsync(
      image,
      size: widgetTheme.itemIconSize,
      color: iconColor,
      enabled: enabled,
      constraints: BoxConstraints(
        minWidth: widgetTheme.itemIconSize,
        minHeight: widgetTheme.itemIconSize,
        maxWidth: widgetTheme.itemIconSize,
        maxHeight: widgetTheme.itemIconSize,
      ),
      useBinaryImage: true,
      renderAsIcon: true,
    );

    // No key: a new colour or image swaps the future in place, and the icon already shown stays
    // until the new one is ready instead of the row blinking empty for a frame.
    return FutureBuilder<Widget?>(
      future: render,
      initialData: ImageUtils.resolvedRender(render),
      builder: (context, snapshot) {
        if (snapshot.data != null) {
          return snapshot.data!;
        }
        // Return null if image fails to load
        return SizedBox(
          width: widgetTheme.itemIconSize,
          height: widgetTheme.itemIconSize,
        );
      },
    );
  }

  Color _getItemIconColor(
    TreeThemeExtension theme,
    bool enabled,
    bool selected,
  ) {
    if (!enabled) return theme.itemIconDisabledColor;
    return selected ? theme.itemIconSelectedColor : theme.itemIconColor;
  }

  Widget _buildOtherColumns(
    BuildContext context,
    List<String?>? texts,
    Color textColor,
    TreeThemeExtension widgetTheme,
    List<VTreeColumn> columns,
    bool hasMultiColumn,
  ) {
    return Row(
      children: columns.skip(1).toList().asMap().entries.map<Widget>((entry) {
        final int columnIndex = entry.key + 1;
        final column = entry.value;
        final String columnText = _getColumnText(texts, columnIndex);

        return _buildColumnCell(
          context: context,
          text: columnText,
          textColor: textColor,
          theme: widgetTheme,
          column: column,
          columnIndex: columnIndex,
          hasMultiColumn: hasMultiColumn,
        );
      }).toList(),
    );
  }

  String _getColumnText(List<String?>? texts, int columnIndex) {
    if (texts != null && columnIndex < texts.length) {
      return texts[columnIndex] ?? '';
    }
    return '';
  }

  Widget _buildColumnCell({
    required BuildContext context,
    required String text,
    required Color textColor,
    required TreeThemeExtension theme,
    required VTreeColumn column,
    required int columnIndex,
    required bool hasMultiColumn,
  }) {
    final effectiveWidths = TreeEffectiveColumnWidthsProvider.of(context);
    final double columnWidth =
        effectiveWidths != null && columnIndex < effectiveWidths.length
        ? effectiveWidths[columnIndex]
        : (column.width ?? theme.columnDefaultWidth.round()).toDouble();
    return SizedBox(
      width: columnWidth,
      child: _buildCellText(
        context: context,
        text: text,
        textColor: textColor,
        theme: theme,
        columnAlignment: column.alignment,
        cellPadding: theme.cellMultiColumnPadding,
        columnIndex: columnIndex,
        hasMultiColumn: hasMultiColumn,
      ),
    );
  }

  Widget _buildTextContent(
    BuildContext context,
    List<String?>? texts,
    String text,
    Color textColor,
    TreeThemeExtension widgetTheme,
  ) {
    final columns = _context?.treeImpl?.getTreeColumns() ?? [];

    if (columns.isEmpty) {
      final displayText = text.isNotEmpty
          ? text
          : (texts?.isNotEmpty == true ? texts![0] ?? "" : '');
      return _buildCellText(
        context: context,
        text: displayText,
        textColor: textColor,
        theme: widgetTheme,
        columnAlignment: null,
        cellPadding: widgetTheme.cellPadding,
        columnIndex: 0,
      );
    }

    return _buildTextContentWithLines(
      context,
      texts,
      text,
      textColor,
      widgetTheme,
    );
  }

  Widget _buildTextContentWithLines(
    BuildContext context,
    List<String?>? texts,
    String text,
    Color textColor,
    TreeThemeExtension widgetTheme,
  ) {
    final columns = _context?.treeImpl?.getTreeColumns() ?? [];
    final hasMultiColumn = (columns.length) > 1;

    return Row(
      children: columns.asMap().entries.map<Widget>((entry) {
        final int columnIndex = entry.key;
        final column = entry.value;
        final String columnText = columnIndex == 0
            ? (text.isNotEmpty
                  ? text
                  : (texts?.isNotEmpty == true ? texts![0] ?? "" : ''))
            : _getColumnText(texts, columnIndex);

        return _buildColumnCell(
          context: context,
          text: columnText,
          textColor: textColor,
          theme: widgetTheme,
          column: column,
          columnIndex: columnIndex,
          hasMultiColumn: hasMultiColumn,
        );
      }).toList(),
    );
  }

  Widget _buildExpander({
    required TreeThemeExtension theme,
    required bool hasChildren,
    required bool expanded,
    required bool enabled,
  }) {
    if (!hasChildren) {
      return SizedBox(
        width: theme.expandIconSize,
        height: theme.expandIconSize,
      );
    }

    final Color arrowColor = enabled
        ? theme.expandIconColor
        : theme.expandIconDisabledColor;

    // The arrow carries no gesture of its own: the row's GestureDetector owns the tap
    // and decides by x-position whether it is an expand or a selection (see
    // _buildItemRow). A single handler guarantees the "expander area" the row abdicates
    // and the area that actually toggles are the same rectangle — when they were two
    // widgets the icon only covered 12x12 of a 34px-tall row, so taps in the gap were
    // swallowed by neither and did nothing at all.
    // While the application's Expand listener has not answered, the arrow says the click was heard.
    final awaitingJava = _context?.treeImpl?.isExpandAwaitingJava(state.id) ?? false;
    final arrow = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: awaitingJava
          ? SizedBox.square(
              dimension: theme.expandIconSize,
              child: Padding(
                padding: EdgeInsets.all(theme.expandIconSize / 6),
                child: CircularProgressIndicator(strokeWidth: theme.expandIconSize / 8, color: arrowColor),
              ),
            )
          : Icon(
              expanded ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_right,
              size: theme.expandIconSize,
              color: arrowColor,
            ),
    );
    return tagSemantics(null, arrow, id: 'TreeItemExpander/${state.id}');
  }

  Widget? _buildCheckbox({
    required TreeThemeExtension theme,
    required bool isCheckMode,
    required bool checked,
    required bool grayed,
    required bool enabled,
  }) {
    if (!isCheckMode) return null;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: OwnPressListener(
        // Reached before the row's own press listener: the box toggles on its tap, and the row
        // does not select on the press.
        onPointerDown: (_) => _pressOnCheckbox = true,
        child: Container(
          margin: EdgeInsets.only(right: theme.checkboxSpacing),
          child: _CheckboxButtonWrapper(
            key: ValueKey('checkbox_${state.id}'),
            ownerId: state.id,
            checked: checked,
            grayed: grayed,
            enabled: enabled,
            onChanged: () {
              if (!enabled) return;
              _context?.treeImpl?.handleTreeItemSelection(state.id, notifyJava: false);
              final e = _createEvent(detail: SWT.CHECK);
              _context?.parentTree.sendSelectionSelection(
                _context!.parentTreeValue,
                _withSelection(e),
              );
            },
          ),
        ),
      ),
    );
  }

  /// With columns the row starts at the tree's left edge with no left padding, as natively.
  EdgeInsets _rowPadding(TreeThemeExtension theme, bool hasMultiColumn) {
    final padding = hasMultiColumn ? theme.itemPaddingWithCols : theme.itemPadding;
    final hasColumns = _context?.treeImpl?.getTreeColumns().isNotEmpty ?? false;
    return hasColumns ? padding.copyWith(left: 0) : padding;
  }

  Widget _buildItemPrefix({
    required TreeThemeExtension theme,
    required int level,
    required bool hasChildren,
    required bool expanded,
    required bool isCheckMode,
    required bool checked,
    required bool grayed,
    required bool enabled,
    required bool selected,
    required VImage? image,
    bool hasMultiColumn = false,
  }) {
    final checkbox = _buildCheckbox(
      theme: theme,
      isCheckMode: isCheckMode,
      checked: checked,
      grayed: grayed,
      enabled: enabled,
    );

    // A columned tree still draws the item's image in the tree column -- that is where native SWT
    // puts it, next to the twistie. _buildItemIcon already yields null when there is no image, so
    // the column count has no say in it.
    final icon = _buildItemIcon(
      theme,
      enabled,
      selected,
      hasChildren,
      expanded,
      image,
    );

    return Row(
      children: [
        SizedBox(width: theme.itemIndent * level),
        _buildExpander(
          theme: theme,
          hasChildren: hasChildren,
          expanded: expanded,
          enabled: enabled,
        ),
        SizedBox(width: theme.expandIconSpacing),
        if (checkbox != null) checkbox,
        if (icon != null)
          Container(
            margin: EdgeInsets.only(right: theme.itemIconSpacing),
            child: icon,
          )
        else if (_keepsEmptyImageSlot(image))
          SizedBox(width: theme.itemIconSize + theme.itemIconSpacing),
      ],
    );
  }

  Border? _buildItemRowBorder({
    required TreeThemeExtension widgetTheme,
    required bool selected,
    required bool nextItemSelected,
    required bool hasMultiColumn,
  }) {
    final rowSeparatorBottom = hasMultiColumn
        ? BorderSide(
            color: widgetTheme.rowSeparatorColorWithCols,
            width: widgetTheme.rowSeparatorWidthWithCols,
          )
        : BorderSide.none;
    // A side that paints nothing is left out: Flutter cannot draw a hairline (width 0) side on a
    // rounded row whose sides differ, which a selected row with a selected row below it has.
    final selectedSide = widgetTheme.itemSelectedBorderColor.a == 0
        ? BorderSide.none
        : BorderSide(
            color: widgetTheme.itemSelectedBorderColor,
            width: widgetTheme.itemSelectedBorderWidth,
          );
    if (selected) {
      return Border(
        left: selectedSide,
        right: selectedSide,
        top: selectedSide,
        bottom: nextItemSelected
            ? (hasMultiColumn ? rowSeparatorBottom : BorderSide.none)
            : selectedSide,
      );
    }
    if (hasMultiColumn) {
      return Border(bottom: rowSeparatorBottom);
    }
    return null;
  }

  Widget _buildItemRow({
    required BuildContext context,
    required TreeThemeExtension widgetTheme,
    required List<String?>? texts,
    required String text,
    required Color textColor,
    required int level,
    required bool hasChildren,
    required bool expanded,
    required bool isCheckMode,
    required bool checked,
    required bool grayed,
    required bool enabled,
    required bool selected,
    required VImage? image,
    required Color bgColor,
    required bool nextItemSelected,
    required bool hasMultiColumn,
    required double effectiveItemHeight,
  }) {
    // Horizontal band of the expander arrow, in row-local coordinates (the tap position
    // is relative to the row's outer box, so the row padding counts). The band spans the
    // full row height on purpose: the arrow icon is only expandIconSize tall and centred,
    // and anything outside it used to be discarded silently instead of toggling.
    final double expanderHitLeft = _rowPadding(widgetTheme, hasMultiColumn).left +
        widgetTheme.itemIndent * level;
    final double expanderHitRight =
        expanderHitLeft + widgetTheme.expandIconSize;

    // The width when the Tree gives its rows none ([TreeImpl.rowWidth]).
    double? totalTreeWidth;
    final effectiveWidths = TreeEffectiveColumnWidthsProvider.of(context);
    {
      if (effectiveWidths != null && effectiveWidths.isNotEmpty) {
        final prefix =
            widgetTheme.expandIconSize + widgetTheme.expandIconSpacing;
        totalTreeWidth = prefix + effectiveWidths.reduce((a, b) => a + b);
      } else {
        final columns = _context?.treeImpl?.getTreeColumns() ?? [];
        if (columns.isNotEmpty) {
          double calculatedWidth = 0.0;
          for (final column in columns) {
            calculatedWidth +=
                (column.width ?? widgetTheme.columnDefaultWidth.round())
                    .toDouble();
          }
          totalTreeWidth =
              widgetTheme.expandIconSize +
              widgetTheme.expandIconSpacing +
              calculatedWidth;
        }
      }
    }

    // A press in the expander column toggles this item; the arrow itself carries no gesture, so
    // this band is the single source of truth for what counts as an expand/collapse click -- see
    // _buildExpander. Anywhere else the press selects the row, between the tree's MouseDown and
    // MouseUp, as Win32 and GTK do, and a second one in time is its DefaultSelection. Both carry
    // the button the press holds, as the native's do.
    void primaryPress(Offset tap, [Duration? at]) {
      if (!enabled) return;
      if (hasChildren && tap.dx >= expanderHitLeft && tap.dx < expanderHitRight) {
        _toggleExpand(expanded);
        return;
      }

      // HardwareKeyboard, not the deprecated RawKeyboard: on the web a modifier
      // released while the page has no focus (Cmd+Tab, any browser shortcut) leaves
      // no keyup for the page, and only HardwareKeyboard is repaired for it — the
      // engine's PointerBinding re-reads the modifier flags off every mouse event
      // and synthesizes the missing key-ups. RawKeyboard's snapshot rides on the
      // legacy key channel, which pointer events never touch, so it stays stuck
      // until the next keystroke and turns every plain click into a toggle click.
      final keyboard = HardwareKeyboard.instance;
      final isControlPressed = keyboard.isControlPressed;
      // macOS's Ctrl+Click is a secondary click, opened as a menu once the tap completes.
      if (defaultTargetPlatform == TargetPlatform.macOS && isControlPressed) return;

      final treeImpl = _context?.treeImpl;
      if (treeImpl == null) return;
      if (treeImpl.registerRowTap(state.id, at) == 2) {
        _sendStartEditing();
        final de = _createEvent(stateMask: SWT.BUTTON1);
        _context?.parentTree.sendSelectionDefaultSelection(
          _context!.parentTreeValue,
          _withSelection(de),
        );
        return;
      }

      // Control or Command adds the row to the selection or takes it out, on every OS, as in a List.
      final toggle = isControlPressed || keyboard.isMetaPressed;
      final isShiftPressed = keyboard.isShiftPressed;
      // A plain press on a row of a multiple selection keeps the selection until the release, so
      // a drag carries every selected row; Win32 and GTK collapse it only when no drag starts.
      if (!toggle && !isShiftPressed && selected && treeImpl.selectedRowCount > 1) {
        _selectOnRelease = true;
        return;
      }
      _selectRow(treeImpl, toggle: toggle, isShiftPressed: isShiftPressed);
      if (selected) {
        _sendStartEditing();
      }
    }

    return TreeRowWidth(
      width: _context?.treeImpl?.rowWidth,
      fallback: totalTreeWidth,
      // The tree reports the pointer entering and leaving it; a row's hover is its own paint only.
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        // A held button keeps the mouse with the control it was pressed on, so a drag passing over
        // the rows lights none of them; the first move after release does.
        onEnter: (_) {
          if (ActiveDragTracker.isSuppressingHover) return;
          setState(() => _isHovered = true);
        },
        onHover: (_) {
          if (_isHovered || ActiveDragTracker.isSuppressingHover) return;
          setState(() => _isHovered = true);
        },
        onExit: (_) {
          if (!_isHovered) return;
          setState(() => _isHovered = false);
        },
        child: _notingContextMenuPress(OwnPressListener(
          onPointerDown: (PointerDownEvent e) {
            final onCheckbox = _pressOnCheckbox;
            _pressOnCheckbox = false;
            if (e.buttons != kPrimaryButton || onCheckbox) return;
            final at = e.localPosition;
            final stamp = e.timeStamp;
            void press() {
              if (mounted) primaryPress(at, stamp);
            }
            final treeImpl = _context?.treeImpl;
            if (treeImpl != null) {
              treeImpl.answerPress(press);
            } else {
              scheduleMicrotask(press);
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (TapDownDetails details) {
              _lastTapPosition = details.localPosition;
              _lastTapGlobalPosition = details.globalPosition;
            },
            // Claims the secondary tap so the tree's own menu detector does not open it twice.
            onSecondaryTapDown: (TapDownDetails details) {
              _lastTapPosition = details.localPosition;
              _lastTapGlobalPosition = details.globalPosition;
            },
            onTap: () {
              if (!enabled) return;
              if (_selectOnRelease) {
                _selectOnRelease = false;
                final treeImpl = _context?.treeImpl;
                if (treeImpl != null) _selectRow(treeImpl, toggle: false, isShiftPressed: false);
                return;
              }
              if (defaultTargetPlatform == TargetPlatform.macOS &&
                  HardwareKeyboard.instance.isControlPressed) {
                // macOS treats Ctrl+Click as a secondary click (it neither
                // toggles multi-selection — that's Cmd — nor counts toward a
                // double-click): the press already selected the item, so only
                // open the context menu, unless it opens on Java's MenuDetect answer.
                final pointer = _menuPressPointer;
                if (pointer != null && (_context?.treeImpl?.menuOpensOnVerdict(pointer) ?? false)) {
                  return;
                }
                _openContextMenu();
              }
            },
            child: Container(
              width: double.infinity,
              // Every row is exactly the height the tree hit-tests and Java reports; content
              // taller than that (a line plus its cell padding) is centred in it, as a native row.
              constraints: BoxConstraints.tightFor(height: effectiveItemHeight),
              // Never null: a Container with no margin leaves out the box that applies one, and the
              // row would be built again from scratch each time it was selected or deselected.
              margin: selected
                  ? EdgeInsets.only(
                      left: -widgetTheme.itemSelectedBorderWidth,
                      right: -widgetTheme.itemSelectedBorderWidth,
                      top: -widgetTheme.itemSelectedBorderWidth,
                      bottom: nextItemSelected
                          ? 0.0
                          : -widgetTheme.itemSelectedBorderWidth,
                    )
                  : EdgeInsets.zero,
              foregroundDecoration: getTreeItemFocusRingDecoration(
                widgetTheme,
                selected: selected,
                treeFocused: _context?.treeFocused ?? false,
              ),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: hasMultiColumn
                    ? null
                    : BorderRadius.circular(widgetTheme.borderRadius),
                border: _buildItemRowBorder(
                  widgetTheme: widgetTheme,
                  selected: selected,
                  nextItemSelected: nextItemSelected,
                  hasMultiColumn: hasMultiColumn,
                ),
              ),
              padding: _rowPadding(widgetTheme, hasMultiColumn),
              child: OverflowBox(
                minHeight: 0,
                maxHeight: double.infinity,
                child: _buildRowWithColumns(
                  context,
                  texts,
                  text,
                  textColor,
                  widgetTheme,
                  level,
                  hasChildren,
                  expanded,
                  isCheckMode,
                  checked,
                  grayed,
                  enabled,
                  selected,
                  image,
                  hasMultiColumn,
                ),
              ),
            ),
          )),
        ),
      ),
    );
  }

  /// The image [column]'s cell shows: none in the tree column, whose icon is the row prefix's, nor
  /// where the row's owner-draw overlay paints it.
  VImage? _cellImage(int column) =>
      column > 0 && !_overlayDraws(state.paintedImages, column) ? cellValue(state.images, column) : null;

  bool _isImageOnly(String text, int column) =>
      tableCellShape(text, _cellImage(column), checkbox: false) == TableCellShape.imageOnly;

  Widget _buildCellText({
    required BuildContext context,
    required String text,
    required Color textColor,
    required TreeThemeExtension theme,
    required int? columnAlignment,
    required EdgeInsets cellPadding,
    required int columnIndex,
    bool hasMultiColumn = false,
  }) {
    // Text the row's owner-draw overlay paints keeps its place, but is not painted
    // twice.
    final cell = cellValue(state.backgrounds, columnIndex);
    final selected = _context?.treeImpl?.isItemSelected(state.id) ?? false;
    final color = _overlayDraws(state.paintedTexts, columnIndex)
        ? Colors.transparent
        : cellTextColor(
            context,
            foreground: cellValue(state.foregrounds, columnIndex) ?? state.foreground,
            defaultColor: textColor,
            cell: cell,
            selected: selected,
            ground: _rowGround ?? theme.backgroundColor,
            minContrast: theme.minTextContrast,
          );
    final TextStyle baseStyle = hasMultiColumn
        ? (theme.itemTextStyleWithCols ?? theme.itemTextStyle ?? const TextStyle())
        : theme.itemTextStyle ?? const TextStyle();
    final cellTextStyle = getTextStyle(
      context: context,
      font: cellValue(state.fonts, columnIndex) ?? state.font ?? _context?.treeFont,
      textColor: color,
      baseTextStyle: baseStyle,
    );

    Widget textWidget = Text(
      text,
      style: cellTextStyle,
      textAlign: getTextAlignFromStyle(columnAlignment ?? 0, TextAlign.left),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    // The tree column's icon belongs to the row prefix; any other column draws its own, and Java
    // lays the cell's text out after it.
    final icon = _buildItemIcon(
      theme,
      _context?.parentTreeValue.enabled ?? true,
      selected,
      /* hasChildren */ false,
      /* expanded */ false,
      _cellImage(columnIndex),
    );
    if (icon != null && _isImageOnly(text, columnIndex)) {
      // An image alone sits where its column aligns it, with no gap after it, and the padding
      // yields before the image does.
      final padding = adjustPaddingForAlignment(
        basePadding: cellPadding,
        alignment: columnAlignment,
        extraPadding: 4.0,
      );
      return LayoutBuilder(
        builder: (context, constraints) => Container(
          padding: constraints.hasBoundedWidth
              ? fitCellPadding(padding,
                  available: constraints.maxWidth, contentWidth: theme.itemIconSize)
              : padding,
          alignment: getAlignmentFromTextAlign(
              getTextAlignFromStyle(columnAlignment ?? 0, TextAlign.left)),
          color: state.paintedTexts != null ? null : cellDataBackground(cell, selected: selected),
          child: icon,
        ),
      );
    }
    if (icon != null) {
      final text = textWidget;
      final paddedIcon = Padding(
        padding: EdgeInsets.only(right: theme.itemIconSpacing),
        child: icon,
      );
      final iconSpace = theme.itemIconSize + theme.itemIconSpacing;
      // A column narrower than the icon clips it rather than overflowing the row.
      textWidget = LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth < iconSpace
            ? SizedBox(
                width: constraints.maxWidth,
                height: theme.itemIconSize,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.centerLeft,
                    maxWidth: iconSpace,
                    child: paddedIcon,
                  ),
                ),
              )
            : Row(children: [paddedIcon, Expanded(child: text)]),
      );
    }

    EdgeInsets adjustedPadding = adjustPaddingForAlignment(
      basePadding: cellPadding,
      alignment: columnAlignment,
      extraPadding: 4.0,
    );
    final columns = _context?.treeImpl?.getTreeColumns() ?? [];
    if (columns.isNotEmpty && !(_context?.treeImpl?.isLastShown(columnIndex) ?? false)) {
      adjustedPadding = adjustedPadding.copyWith(
        right: adjustedPadding.right + theme.columnDividerGap,
      );
    }

    return Container(
      padding: adjustedPadding,
      // An owner-drawn row's overlay, under the row, paints its cells' backgrounds.
      color: state.paintedTexts != null ? null : cellDataBackground(cell, selected: selected),
      child: textWidget,
    );
  }
}

class _CheckboxButtonWrapper extends StatefulWidget {
  /// The id of the item this checkbox belongs to.
  ///
  /// A synthesized value still needs an identity: state is held per widget, keyed by swt and id, so
  /// every checkbox built with the same placeholder id resolved to one shared object and every row
  /// rendered whichever one mounted first.
  final int ownerId;
  final bool checked;
  final bool grayed;
  final bool enabled;
  final VoidCallback onChanged;

  const _CheckboxButtonWrapper({
    Key? key,
    required this.ownerId,
    required this.checked,
    required this.grayed,
    required this.enabled,
    required this.onChanged,
  }) : super(key: key);

  @override
  State<_CheckboxButtonWrapper> createState() => _CheckboxButtonWrapperState();
}

class _CheckboxButtonWrapperState extends State<_CheckboxButtonWrapper> {
  late VButton buttonValue;

  @override
  void initState() {
    super.initState();
    // The box draws the value held for its channel, not one built here, so that is the one kept.
    buttonValue =
        VRegistry.instance.register(
              VButton.empty()
                ..id = widget.ownerId
                ..style = SWT.CHECK,
            )
            as VButton;
    _followItem();
  }

  void _followItem() {
    buttonValue
      ..selection = widget.checked
      ..grayed = widget.grayed
      ..enabled = widget.enabled;
  }

  @override
  void didUpdateWidget(_CheckboxButtonWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    _followItem();
  }

  // The button flips itself on a click; the item's check state is Java's, so the box goes back.
  void _onClicked() {
    widget.onChanged();
    if (mounted) setState(_followItem);
  }

  @override
  Widget build(BuildContext context) {
    return _TreeCheckboxButton(value: buttonValue, onChanged: _onClicked);
  }
}

class _TreeCheckboxButton extends ButtonSwt<VButton> {
  final VoidCallback onChanged;

  const _TreeCheckboxButton({required super.value, required this.onChanged});

  @override
  void sendSelectionSelection(VButton val, VEvent? payload) {
    onChanged();
  }
}

extension VTreeItemChildren on VTreeItem {
  /// Whether the item can be expanded. A virtual item knows how many children it has before any
  /// of them exists, and only creates them once it is open, so the count has to answer too.
  bool get hasChildItems => (items?.isNotEmpty ?? false) || (itemCount ?? 0) > 0;
}
