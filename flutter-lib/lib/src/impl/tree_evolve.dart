import 'utils/test_anchors.dart';
import 'dart:async' show scheduleMicrotask;

import 'package:flutter/foundation.dart' show listEquals, ValueListenable;
import 'package:flutter/gestures.dart' show kPrimaryButton, kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show BoxHitTestResult, OverflowBoxFit, PipelineOwner, RenderProxyBox;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import '../theme/theme_settings/tree_theme_settings.dart';
import 'package:flutter/services.dart';
import 'package:swtflutter/src/styles.dart';
import 'package:swtflutter/src/gen/treecolumn.dart';
import 'package:swtflutter/src/gen/widget.dart';
import 'package:swtflutter/src/gen/widgets.dart';
import '../gen/color.dart';
import '../gen/font.dart';
import '../gen/droptarget.dart';
import '../impl/composite_evolve.dart';
import '../impl/widget_config.dart';
import '../gen/swt.dart';
import '../gen/tree.dart';
import '../gen/treeitem.dart';
import '../gen/treeeditor.dart';
import 'treeitem_evolve.dart' show VTreeItemChildren;
import '../gen/event.dart';
import '../comm/comm.dart';
import '../theme/theme_extensions/tree_theme_extension.dart';
import 'utils/column_order.dart';
import 'utils/dnd_utils.dart';
import 'utils/double_tap_detector.dart';
import 'utils/font_utils.dart';
import 'utils/item_list_children.dart';
import 'utils/widget_utils.dart';
import '../gen/rectangle.dart';
import '../gen/widgets.dart' show WireKey, WireChannel;
import '../testing/tree_test_registry.dart';
import 'utils/timed_layout_builder.dart';
import 'utils/text_utils.dart';
import 'utils/steady_scrollbar.dart';
import 'utils/size_probe.dart';
import 'menu_evolve.dart' show OwnPressListener;

class _FlatTreeItem {
  final VTreeItem item;
  final int level;
  const _FlatTreeItem(this.item, this.level);
}

/// An open item with more children than have been loaded, and the row its loaded ones end on.
class _MoreRows {
  final int lastRow;
  final VTreeItem parent;
  final int loaded;
  const _MoreRows(this.lastRow, this.parent, this.loaded);
}

class TreeImpl<T extends TreeSwt, V extends VTree> extends CompositeImpl<T, V> {
  @override
  bool get keepsWheel => true;

  TreeThemeExtension? _cachedWidgetTheme;
  double? _measuredContentWidth;
  // Set only while a columnless tree is actually scrolling horizontally: its rows must be
  // laid out at the content width, not at the viewport width, or they clip their own text
  // again inside the scrollable.
  double? _hScrollContentWidth;

  /// Whether this Tree's items were ever wider than it: from then on its horizontal viewport stays.
  bool _keepsHorizontalViewport = false;
  // A row's width when its columns keep the widths Java set: their sum and the row's padding.
  double? _columnsContentWidth;
  double? _cachedHeaderHeight;
  double? _cachedItemHeight;

  /// The width every row of a Tree with columns is laid out at (its columns' content, or the Tree's
  /// own width), null for a Tree without columns, whose rows take the list's. Read by each row when
  /// it is laid out ([TreeRowWidth]) rather than built: a resize changes it, and would otherwise build
  /// every row again.
  final ValueNotifier<double?> rowWidth = ValueNotifier(null);

  /// Where an owner-drawn row's painting sits from the row's left edge. Java draws it from the edge
  /// gap rounded up to a whole unit (OwnerDrawOverlay.rowLeft): the gap is a fraction of the Tree's
  /// width, and a painting drawn from the gap itself changed at every step of a resize, and was sent
  /// and drawn again each time. Read when the overlay is painted ([TreeOwnerDrawShift]).
  final ValueNotifier<double> ownerDrawShift = ValueNotifier(0);

  /// The row height last laid out, honouring an owner-draw row's measured
  /// height (VTree.ownerDrawItemHeight); rows read it so every row matches the
  /// slot. Null until the first layout, where the caller falls back to theme.
  double? get cachedItemHeight => _cachedItemHeight;

  List<VTreeItem>? _pendingSelection;
  Object? _lastSelectedItemId;
  ScrollController? _horizontalController;
  ScrollController? _verticalController;
  // The rows' list moves between parents when a columnless tree starts or stops scrolling
  // horizontally; keyed, it keeps its scroll position instead of starting again at the top.
  final GlobalKey _rowsKey = GlobalKey(debugLabel: 'tree rows');
  final FocusNode _focusNode = FocusNode();
  // The width of the column whose divider is being dragged, as the drag has made it so far.
  double? _resizeStartWidth;
  /// Selects the item a context-menu press landed on. Run between MouseDown and MenuDetect,
  /// the order Win32 and GTK deliver them in, so MenuDetect listeners read that item.
  VoidCallback? selectBeforeMenuDetect;

  @override
  void handleMenuDetect(PointerDownEvent press) {
    final select = selectBeforeMenuDetect;
    selectBeforeMenuDetect = null;
    select?.call();
    super.handleMenuDetect(press);
  }
  // The header row and the widths its cells were drawn at, where a dragged header is dropped.
  final GlobalKey _headerRowKey = GlobalKey(debugLabel: 'tree header row');
  List<double>? _headerColumnWidths;

  @override
  bool get wrapsWholeWidgetForDnd => false;

  @override
  void initState() {
    super.initState();
    _horizontalController = ScrollController()..addListener(_reportScrollOffset);
    _verticalController = ScrollController();
    _verticalController!.addListener(_reportScrollOffset);
    _verticalController!.addListener(_requestVisibleChildren);
    // E2E test hook: a row is tagged only while it is built, and the list virtualises, so this
    // registers a handle to read and expand the whole tree from the test harness.
    // Remember the key we register under. `state` is reassigned in didUpdateWidget (see
    // WidgetSwtState), so recomputing this string in dispose can produce a DIFFERENT key than the
    // one registered here — the unregister then removes nothing and this handle stays in the
    // registry for the life of the page. queryTreeItemsJson() flattens every registered tree, so a
    // leaked handle keeps serving items of a tree that no longer exists, and a text -> identifier
    // lookup resolves to a dead id. That is what made a shared (SUITE-scoped) app unusable: after a
    // few part closes the registry held four 'Classic Examples' roots and 304 items.
    _testTreeKey = '${state.swt}/${state.id}';
    _testTreeHandle = TestTreeHandle(
      items: _testTreeItems,
      expand: _testExpandTreeItem,
    );
    registerTestTree(_testTreeKey, _testTreeHandle);
    if (state.topItem != null) _scrollToTopItemAfterLayout();
  }

  late final String _testTreeKey;

  late final TestTreeHandle _testTreeHandle;

  /// A Tree reads its size only inside its layout builder ([createTreeView]), which builds again at
  /// each new size anyway: the columns, a row's width and a cell editor's are worked out there. A
  /// resize need not rebuild the Tree, and so need not mark every row stale.
  @override
  bool sizeIsLayoutOnly(Size built, int width, int height) => true;

  @override
  Widget build(BuildContext context) {
    _cachedWidgetTheme = Theme.of(context).extension<TreeThemeExtension>();
    return super.wrap(ParentForegroundScope(
      foreground: state.foreground,
      child: wrapTreeForDrop(createTreeView()),
    ));
  }

  /// Whether anything but a delivery that named only the selection asked for the coming build: see
  /// [_reusesItems].
  bool _beyondSelection = false;
  bool _deliveringSelection = false;

  /// Whether this build may reuse what the last one made of the items: every rebuild asked for since
  /// came from a delivery that named only the selection, which changes neither which rows there are
  /// nor what they measure, or none was asked for and the layout builder builds again at a new size.
  bool _reusesItems() {
    final reuse = !_beyondSelection && _lastFlatItems != null;
    _beyondSelection = false;
    return reuse;
  }

  /// An item changed what it shows: the next build measures the items again.
  void itemContentChanged() => _beyondSelection = true;

  @override
  void setState(VoidCallback fn) {
    if (!_deliveringSelection) {
      _beyondSelection = true;
      if (!_deliveringHeld) _treeChanged = true;
    }
    super.setState(fn);
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    _beyondSelection = true;
    _treeChanged = true;
    final id = state.id;
    final ownerDrawItemHeight = state.ownerDrawItemHeight;
    super.didUpdateWidget(oldWidget);
    // Java sends the height only when it changes, so a whole value of the same Tree that leaves it
    // out keeps the one held.
    if (state.id == id) state.ownerDrawItemHeight ??= ownerDrawItemHeight;
  }

  /// The rows on screen, by item id.
  final Map<Object, Element> _rows = {};

  void rowShown(Object id, Element row) => _rows[id] = row;

  void rowGone(Object id, Element row) {
    if (identical(_rows[id], row)) _rows.remove(id);
  }

  /// Takes a new selection by rebuilding only the rows it changes the look of: a row selected or no
  /// longer selected, and the row above each, which draws the selection's top edge. False when no
  /// rows were built yet.
  bool _reselectRows() {
    final flat = _lastFlatItems;
    if (flat == null) return false;
    final next = {for (final item in state.selection ?? const <VTreeItem>[]) item.id};
    final previous = _selectedIds;
    _selectedIds = next;
    for (var i = 0; i < flat.length; i++) {
      final id = flat[i].item.id;
      if (next.contains(id) == previous.contains(id)) continue;
      _rows[id]?.markNeedsBuild();
      if (i > 0) _rows[flat[i - 1].item.id]?.markNeedsBuild();
    }
    return true;
  }

  /// Whether the delivery under way is one of an item's, which redraws its own row.
  bool _deliveringHeld = false;

  /// Whether something other than an item's own change reached this Tree since its rows were built:
  /// a row reads the Tree too, so the kept rows are built again.
  bool _treeChanged = true;

  static bool _sameRows(List<_FlatTreeItem> a, List<_FlatTreeItem>? b) {
    if (b == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i].item, b[i].item) || a[i].level != b[i].level) return false;
    }
    return true;
  }

  @override
  void didChangeDependencies() {
    _beyondSelection = true;
    super.didChangeDependencies();
  }

  List<_FlatTreeItem>? _lastFlatItems;

  /// The row of each item in [_lastFlatItems], made when first asked for after they change.
  Map<Object, int>? _flatRowOf;

  /// The row [itemId] was last laid out on, or null when it is not on one.
  int? _lastFlatRow(Object itemId) {
    final flat = _lastFlatItems;
    if (flat == null) return null;
    return (_flatRowOf ??= {for (var i = 0; i < flat.length; i++) flat[i].item.id: i})[itemId];
  }
  List<VTreeItem>? _lastAllItems;

  /// The row last built for each item, with what it was built from; see [_buildFlatTreeItemWidget].
  final Map<Object, (_RowKey, Widget)> _keptRows = {};
  int _rowsEpoch = 0;
  Set<Object> _selectedIds = const {};

  @override
  void setValue(V value) {
    if (_expandsAwaitingJava.isNotEmpty) {
      _expandsAwaitingJava.removeWhere((id) {
        final item = _findTreeItemByIdRecursive(value.items ?? const [], id);
        return item == null || item.expanded == true;
      });
    }
    // Where the Tree scrolls to does not change what its rows are: showing the selection is part of
    // selecting.
    final selectionOnly = lastChange?.isOnly(const {WireKey.k_Tree_selection, WireKey.k_Tree_topItem}) ?? false;
    final pending = _pendingSelection;
    if (pending != null && pending.isNotEmpty) {
      final pendingIds = Set.from(pending.map((item) => item.id));
      final incomingIds = Set.from((value.selection ?? []).map((item) => item.id));
      final confirmed =
          pendingIds.length == incomingIds.length &&
          pendingIds.every((id) => incomingIds.contains(id));
      // A delivery that names the selection is Java changing it, and Java owns the selection: it
      // wins over what the last click painted. Anything else may predate the click, so the click's
      // selection stays on screen until Java confirms or replaces it.
      final javaSetSelection = lastChange?.keys?.contains(WireKey.k_Tree_selection) ?? false;
      if (confirmed || javaSetSelection) {
        _pendingSelection = null;
      } else {
        value.selection = List<VTreeItem>.from(pending);
      }
    }
    // An item that changed what it shows is measured again by the Tree's next build.
    if (selectionOnly && _pendingSelection == null && !_beyondSelection && _reselectRows()) {
      if (lastChange?.touches(WireKey.k_Tree_topItem) ?? false) {
        // At the start of the next frame, ahead of its layout, wherever in the frame this arrived.
        SchedulerBinding.instance.scheduleFrameCallback((_) {
          if (mounted) _scrollToTopItem();
        });
      }
      return;
    }
    _deliveringSelection = selectionOnly;
    _deliveringHeld = lastChange?.ofHeld ?? false;
    try {
      super.setValue(value);
    } finally {
      _deliveringSelection = false;
      _deliveringHeld = false;
    }
    if (lastChange?.touches(WireKey.k_Tree_topItem) ?? true) _scrollToTopItemAfterLayout();
  }

  /// Brings the item Java asked for to the top, once the rows it is among are laid out. Flutter
  /// clamps the distance at the end of the list, as a native tree does; a tree already showing
  /// that row at the top does not move.
  void _scrollToTopItemAfterLayout() {
    if (state.topItem == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToTopItem();
    });
  }

  /// Brings the item Java asked for to the top now: for a change that leaves the rows as they were,
  /// whose layout is the one already done.
  void _scrollToTopItem() {
    final target = state.topItem;
    if (target == null) return;
    final top = _rowTop(target.id);
    if (top == null) return;
    final pixels = _verticalController!.position.pixels;
    if (pixels >= top && pixels < top + _cachedItemHeight!) return;
    _jumpVertically(top);
  }

  /// Scrolls [itemId]'s row just into view, as native trees do for the row a key selects: a row
  /// above the viewport comes to its top, one below to its bottom, a shown one stays put. The offset
  /// reaches Java through [_reportScrollOffset], so `getTopItem()` follows.
  void _revealRow(Object itemId) {
    final top = _rowTop(itemId);
    if (top == null) return;
    final position = _verticalController!.position;
    final bottom = top + _cachedItemHeight!;
    if (top < position.pixels) {
      _jumpVertically(top);
    } else if (bottom > position.pixels + position.viewportDimension) {
      _jumpVertically(bottom - position.viewportDimension);
    }
  }

  /// The vertical scroll offset at which [itemId]'s row starts; null until the tree is laid out with
  /// a row height, or when no shown row holds [itemId].
  double? _rowTop(Object itemId) {
    final controller = _verticalController;
    final rowHeight = _cachedItemHeight;
    if (controller == null || !controller.hasClients) return null;
    if (rowHeight == null || rowHeight <= 0) return null;
    final row = _lastFlatRow(itemId) ?? findItemIndex(itemId);
    return row < 0 ? null : row * rowHeight;
  }

  /// Scrolls to [offset], held within the scrollable range.
  void _jumpVertically(double offset) {
    final controller = _verticalController!;
    final position = controller.position;
    controller.jumpTo(offset.clamp(position.minScrollExtent, position.maxScrollExtent));
  }

  /// Selects [itemId] as a key does: the selection, its Selection event and the row scrolled into
  /// view.
  void _selectByKey(Object itemId, {bool toggle = false, bool isShiftPressed = false}) {
    handleTreeItemSelection(itemId, toggle: toggle, isShiftPressed: isShiftPressed);
    _revealRow(itemId);
  }

  /// The one height every row is laid out, hit-tested and reported at, as `Tree.getItemHeight`
  /// answers it: the one its SWT.MeasureItem listeners asked for, else the theme's row, or the
  /// font's line and the row's padding when that is taller or the Tree is compact.
  double _rowHeight(BuildContext context, TreeThemeExtension theme, bool hasMultiColumn) {
    final measured = state.ownerDrawItemHeight;
    if (measured != null && measured > 0) return measured.toDouble();
    final double themeRow =
        hasMultiColumn ? theme.itemHeightWithCols : theme.itemHeight + theme.itemPadding.vertical;
    final style = getTextStyle(
      context: context,
      font: state.font,
      textColor: theme.itemTextColor,
      baseTextStyle: theme.itemTextStyle,
    );
    final double line = FontUtils.lineHeight(style) +
        (hasMultiColumn ? theme.itemPaddingWithCols : theme.itemPadding).vertical;
    if (state.compactRows ?? false) return line.ceilToDouble();
    return (line > themeRow ? line : themeRow).ceilToDouble();
  }

  Widget createTreeView() {
    return TimedLayoutBuilder(
      builder: (context, constraints) {
        final widgetTheme = Theme.of(context).extension<TreeThemeExtension>();
        _cachedWidgetTheme = widgetTheme;

        final double screenWidth = MediaQuery.of(context).size.width;
        final double screenHeight = MediaQuery.of(context).size.height;

        final columns = getTreeColumns();
        final reuse = _reusesItems();
        final List<_FlatTreeItem> flatItems;
        final List<VTreeItem> allItems;
        if (reuse) {
          flatItems = _lastFlatItems!;
          allItems = _lastAllItems!;
        } else {
          final previous = _lastFlatItems;
          flatItems = _lastFlatItems = _flattenVisibleItems(state.items, 0);
          _flatRowOf = null;
          // Rows built for the same items under the same Tree are kept: an item that changed redraws
          // its own row.
          if (_treeChanged || !_sameRows(flatItems, previous)) {
            _rowsEpoch++;
            _keptRows.clear();
          }
          _treeChanged = false;
          _moreRows = isVirtual() ? _rowsWithMoreAfter(flatItems) : const [];
          if (_moreRows.isNotEmpty) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _requestVisibleChildren();
            });
          }
          allItems = _lastAllItems = _collectAllTreeItems(state.items);
        }
        _selectedIds = {for (final item in state.selection ?? const <VTreeItem>[]) item.id};
        final hasMultiColumn = columns.length > 1;
        _cachedHeaderHeight = hasMultiColumn
            ? widgetTheme!.headerHeightWithCols
            : widgetTheme!.headerHeight;
        _cachedItemHeight = _rowHeight(context, widgetTheme!, hasMultiColumn);

        final double contentHeight =
            (state.headerVisible == true ? _cachedHeaderHeight! : 0.0) +
            flatItems.length * _cachedItemHeight!;

        final double maxWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth.clamp(0.0, screenWidth)
            : screenWidth;
        final double maxHeight = constraints.maxHeight.isFinite
            ? constraints.maxHeight.clamp(0.0, screenHeight)
            : contentHeight;

        final kept = _preferredColumnWidths;
        final preferredWidths = columns.isEmpty
            ? <double>[]
            : reuse && kept != null
            ? List.of(kept.widths)
            : _computePreferredColumnWidths(
                context,
                columns,
                allItems,
                widgetTheme!,
              );
        final boundsWidth = state.bounds?.width?.toDouble();
        final layoutWidth =
            constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : null;
        final availableWidth = (boundsWidth != null && boundsWidth > 0)
            ? boundsWidth
            : layoutWidth;
        _columnsContentWidth = null;
        final effectiveWidths = columns.isEmpty
            ? null
            : _computeEffectiveColumnWidths(
                columns,
                preferredWidths,
                availableWidth,
                widgetTheme!,
              );

        final enabled = state.enabled ?? true;
        final themeBackground = enabled
            ? widgetTheme!.backgroundColor
            : widgetTheme!.disabledBackgroundColor;
        // The application's own colour wins when the product owns the theme, the way Table
        // already resolves it (getTableBackgroundColor).
        final backgroundColor = getBackgroundColor(
              background: state.background,
              defaultColor: themeBackground,
              context: context,
            ) ??
            themeBackground;

        final bool hasVScroll = StyleBits(state.style).has(SWT.V_SCROLL);
        final bool hasHScroll = StyleBits(state.style).has(SWT.H_SCROLL);
        _measuredContentWidth = (hasHScroll && columns.isEmpty)
            ? reuse && _contentWidth != null
                ? _contentWidth!.width
                : _computeContentWidthWithoutColumns(
                context,
                flatItems,
                widgetTheme!,
              )
            : null;

        // Build editor overlays if editing is active
        final editorOverlays = _buildEditorOverlays();
        final childControls = buildChildControlLayer(
          state,
          (state.editors ?? const <VTreeEditor>[]).map((e) => e.editor),
        );

        final focusable = Focus(
            focusNode: _focusNode,
            onKeyEvent: _handleKeyEvent,
            // Taking focus on the Flutter side is not enough: SWT tracks its own focus
            // control, and the workbench decides which part is active from it. Without
            // telling Java, clicking the tree leaves focus on whatever held it before —
            // so the part that owns the tree never reactivates, and actions bound to it
            // (opening the double-clicked file) silently do nothing.
            onFocusChange: (hasFocus) {
              if (showsTreeItemFocusRing(widgetTheme)) setState(() {});
              // Called whenever the focus moves within the tree too: a cell editor's field taking
              // it from the rows calls this with true again. The field reports its own focus;
              // reporting the tree's as well would hand the focus back to the tree and close the
              // editor. Only the tree gaining and losing the focus is reported.
              if (hasFocus == _reportedHasFocus) return;
              // The focus going straight to a control inside the tree (a cell editor's field) is that
              // control's alone: SWT does not give it to the tree.
              if (hasFocus && !_focusNode.hasPrimaryFocus) return;
              _reportedHasFocus = hasFocus;
              if (hasFocus) {
                if (!_focusedByPress) widget.sendFocusFocusIn(state, null);
              } else {
                widget.sendFocusFocusOut(state, null);
              }
            },
            child: Stack(
              children: [
                Container(
                  width: maxWidth,
                  height: maxHeight,
                  color: backgroundColor,
                  child: TreeEffectiveColumnWidthsProvider(
                    effectiveWidths: effectiveWidths,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (state.headerVisible == true)
                          _buildHeaderWithLines(
                            columns,
                            effectiveWidths,
                            widgetTheme!,
                            hasMultiColumn,
                            maxWidth,
                            backgroundColor,
                          ),
                        Expanded(
                          child: OwnPressListener(
                            onPointerDown: _takeFocusOnRowsPress,
                            child: _buildContentWithEdgeGaps(
                              flatItems,
                              columns,
                              widgetTheme!,
                              context,
                              hasVScroll,
                              hasHScroll,
                              effectiveWidths,
                              maxWidth,
                              hasMultiColumn,
                              backgroundColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                ...editorOverlays,
              ],
            ),
          );
        // Outside the tree's Focus: a control placed in the tree (a TreeCursor) takes the focus from it.
        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: childControls == null ? focusable : Stack(children: [focusable, childControls]),
        );
      },
    );
  }

  (List<VTreeColumn>?, List<VWidget>?, List<VTreeColumn>)? _columnsOf;

  /// Every row asks for the columns, several times, so they are found once for each value of the
  /// Tree's columns and items.
  List<VTreeColumn> getTreeColumns() {
    final kept = _columnsOf;
    if (kept != null && identical(kept.$1, state.columns) && identical(kept.$2, state.items)) return kept.$3;
    final found = List<VTreeColumn>.unmodifiable(_findTreeColumns());
    _columnsOf = (state.columns, state.items, found);
    return found;
  }

  List<VTreeColumn> _findTreeColumns() {
    List<VTreeColumn> columns = [];

    if (state.columns != null && state.columns!.isNotEmpty) {
      columns.addAll(state.columns!);
    }

    if (state.items != null) {
      final childColumns = state.items!.whereType<VTreeColumn>().toList();
      columns.addAll(childColumns);
    }

    final uniqueColumns = <VTreeColumn>[];
    final seenIds = <dynamic>{};
    for (final column in columns) {
      if (!seenIds.contains(column.id)) {
        seenIds.add(column.id);
        uniqueColumns.add(column);
      }
    }

    return uniqueColumns;
  }

  List<VTreeItem> _collectAllTreeItems(List<VWidget>? items) {
    if (items == null) return [];
    final List<VTreeItem> result = [];
    for (final item in items) {
      if (item is VTreeItem) {
        result.add(item);
        result.addAll(_collectAllTreeItems(item.items));
      }
    }
    return result;
  }
  /// The column indexes in the order the columns are shown.
  List<int> get displayOrder => columnDisplayOrder(state.columnOrder, getTreeColumns().length);

  List<_MoreRows> _rowsWithMoreAfter(List<_FlatTreeItem> flat) {
    final result = <_MoreRows>[];
    for (var i = 0; i < flat.length; i++) {
      final item = flat[i].item;
      final loaded = item.items?.length ?? 0;
      // Fewer children than last time: the item was repopulated, so its rows are asked for afresh.
      if ((_loadedChildren[item.id] ?? 0) > loaded) _requestedChildren.remove(item.id);
      _loadedChildren[item.id] = loaded;
      if (item.expanded != true || (item.itemCount ?? 0) <= loaded) continue;
      var end = i + 1;
      while (end < flat.length && flat[end].level > flat[i].level) {
        end++;
      }
      result.add(_MoreRows(end - 1, item, loaded));
    }
    return result;
  }

  List<_MoreRows> _moreRows = const [];
  final Map<int, int> _requestedChildren = {};
  final Map<int, int> _loadedChildren = {};

  /// Asks Java for the children of an open item that the viewport, plus half a screenful, reaches
  /// past the ones loaded. The same window Table asks for, which keeps SetData within SWT's budget
  /// of three times the visible rows.
  void _requestVisibleChildren() {
    final controller = _verticalController;
    final rowHeight = _cachedItemHeight;
    if (_moreRows.isEmpty || controller == null || !controller.hasClients) return;
    if (rowHeight == null || rowHeight <= 0) return;
    final position = controller.position;
    final visibleRows = (position.viewportDimension / rowHeight).ceil() + 1;
    final windowEnd =
        ((position.pixels + position.viewportDimension) / rowHeight).ceil() + visibleRows ~/ 2;
    for (final more in _moreRows) {
      if (more.lastRow >= windowEnd) continue;
      final needed = more.loaded + (windowEnd - more.lastRow);
      final id = more.parent.id;
      if ((_requestedChildren[id] ?? 0) >= needed) continue;
      _requestedChildren[id] = needed;
      widget.sendSetDataSetData(state, VEvent()
        ..index = id
        ..end = needed);
    }
  }

  List<_FlatTreeItem> _flattenVisibleItems(List<VWidget>? items, int level) {
    if (items == null) return [];
    final List<_FlatTreeItem> result = [];
    for (final item in items) {
      if (item is VTreeItem) {
        result.add(_FlatTreeItem(item, level));
        if (item.expanded == true && item.items != null) {
          result.addAll(_flattenVisibleItems(item.items!, level + 1));
        }
      }
    }
    return result;
  }

  List<double> _computePreferredColumnWidths(
    BuildContext context,
    List<VTreeColumn> columns,
    List<VTreeItem> allItems,
    TreeThemeExtension theme,
  ) {
    if (columns.isEmpty) return [];
    final isCheckMode = StyleBits(state.style).has(SWT.CHECK);
    // What the widths are measured from; see [_computeContentWidthWithoutColumns].
    final inputs = <Object?>[
      isCheckMode, theme, Theme.of(context), state.font, state.foreground,
      for (final column in columns) column.width,
    ];
    void collect(List<VWidget>? items, int level) {
      if (items == null) return;
      for (final w in items) {
        if (w is! VTreeItem) continue;
        inputs
          ..add(level)
          ..add(w.text)
          ..add(w.font)
          ..add(w.foreground)
          ..add(w.image != null);
        final texts = w.texts;
        for (int col = 0; col < columns.length; col++) {
          inputs.add(texts != null && col < texts.length ? texts[col] : null);
        }
        collect(w.items, level + 1);
      }
    }
    collect(state.items, 0);
    final cached = _preferredColumnWidths;
    if (cached != null && listEquals(cached.inputs, inputs)) return List.of(cached.widths);
    final checkboxWidth = isCheckMode
        ? (theme.checkboxSize + theme.checkboxSpacing)
        : 0.0;
    final paddingH = theme.cellMultiColumnPadding.horizontal;
    final prefixBase = theme.expandIconSize + theme.expandIconSpacing;
    final iconSpace = theme.itemIconSize + theme.itemIconSpacing;

    final List<double> maxWidths = List.filled(columns.length, 0.0);

    void visit(List<VWidget>? items, int level) {
      if (items == null) return;
      for (final w in items) {
        if (w is! VTreeItem) continue;
        final item = w;
        final texts = item.texts ?? [];
        final firstText = item.text ?? (texts.isNotEmpty ? texts[0] ?? '' : '');
        final itemFont = item.font ?? state.font;
        final textStyle = getTextStyle(
          context: context,
          font: itemFont,
          // The item's own colour, else the Tree's -- the same cascade the font above uses.
          textColor: getForegroundColor(
            foreground: item.foreground ?? state.foreground,
            defaultColor: theme.itemTextColor,
            context: context,
            minContrast: theme.minTextContrast,
          ),
          baseTextStyle: theme.itemTextStyle,
        );

        for (int col = 0; col < columns.length; col++) {
          final String cellText = col == 0
              ? firstText
              : (col < texts.length ? texts[col] ?? '' : '');
          final cellFont = cellValue(item.fonts, col);
          final cellWidth = singleLineTextWidth(
              cellText,
              cellFont == null
                  ? textStyle
                  : getTextStyle(
                      context: context,
                      font: cellFont,
                      textColor: theme.itemTextColor,
                      baseTextStyle: theme.itemTextStyle,
                    ));
          double w = cellWidth + paddingH;
          if (col == 0) {
            w += theme.itemIndent * level + prefixBase;
            if (isCheckMode) w += checkboxWidth;
            if (columns.length == 1 && item.image != null) w += iconSpace;
          }
          if (w > maxWidths[col]) maxWidths[col] = w;
        }
        visit(item.items, level + 1);
      }
    }

    visit(state.items, 0);

    final defaultW = theme.columnDefaultWidth.toDouble();
    final minW = theme.columnMinWidth;
    final dividerGap = theme.columnDividerGap;
    for (int i = 0; i < maxWidths.length; i++) {
      if (maxWidths[i] < minW) maxWidths[i] = minW;
      final colMin = columns[i].width?.toDouble() ?? defaultW;
      if (maxWidths[i] < colMin) maxWidths[i] = colMin;
      if (i < maxWidths.length - 1) maxWidths[i] += dividerGap;
    }
    _preferredColumnWidths = (inputs: inputs, widths: List.of(maxWidths));
    return maxWidths;
  }

  ({List<Object?> inputs, List<double> widths})? _preferredColumnWidths;

  /// Natural width of the widest visible row. A tree with no columns has no column widths
  /// to sum, so this is the only thing a horizontal scroll range can be derived from.
  double _computeContentWidthWithoutColumns(
    BuildContext context,
    List<_FlatTreeItem> flatItems,
    TreeThemeExtension theme,
  ) {
    final isCheckMode = StyleBits(state.style).has(SWT.CHECK);
    // What every row's text is measured in besides its own font and colour: a change to any of it
    // measures every row again. A resize changes none of it.
    final shared = <Object?>[theme, Theme.of(context), state.font, state.foreground];
    if (!listEquals(_textWidthsShared, shared) || _textWidths.length > 4 * flatItems.length + 64) {
      _textWidths.clear();
      _textWidthsShared = shared;
    }
    final checkboxWidth = isCheckMode
        ? (theme.checkboxSize + theme.checkboxSpacing)
        : 0.0;
    final prefixBase = theme.expandIconSize + theme.expandIconSpacing;
    final iconSpace = theme.itemIconSize + theme.itemIconSpacing;
    final paddingH = theme.itemPadding.horizontal + theme.cellPadding.horizontal;

    double widest = 0.0;
    for (final flat in flatItems) {
      final item = flat.item;
      final texts = item.texts ?? [];
      final text = item.text ?? (texts.isNotEmpty ? texts[0] ?? '' : '');
      final font = cellValue(item.fonts, 0) ?? item.font ?? state.font;
      final foreground = item.foreground;
      // An item's text is measured again only when its text, font or colour changed: renaming one
      // item measures that one.
      final kept = _textWidths[item];
      final double textWidth;
      if (kept != null && kept.text == text && kept.font == font && kept.foreground == foreground) {
        textWidth = kept.width;
      } else {
        textWidth = singleLineTextWidth(
          text,
          getTextStyle(
            context: context,
            font: font,
            // The item's own colour, else the Tree's -- the same cascade the font above uses.
            textColor: getForegroundColor(
              foreground: foreground ?? state.foreground,
              defaultColor: theme.itemTextColor,
              context: context,
              minContrast: theme.minTextContrast,
            ),
            baseTextStyle: theme.itemTextStyle,
          ),
        );
        _textWidths[item] = (text: text, font: font, foreground: foreground, width: textWidth);
      }
      double width =
          textWidth +
          paddingH +
          prefixBase +
          checkboxWidth +
          theme.itemIndent * flat.level;
      if (item.image != null) width += iconSpace;
      if (width > widest) widest = width;
    }
    _contentWidth = (width: widest);
    return widest;
  }

  ({double width})? _contentWidth;

  /// The width each item's text was last measured at, with what it was measured from; see
  /// [_computeContentWidthWithoutColumns].
  final Map<VTreeItem, ({String text, VFont? font, VColor? foreground, double width})> _textWidths =
      Map.identity();
  List<Object?>? _textWidthsShared;

  List<double> _computeEffectiveColumnWidths(
    List<VTreeColumn> columns,
    List<double> preferred,
    double? availableWidth,
    TreeThemeExtension theme,
  ) {
    if (columns.isEmpty || preferred.isEmpty) return [];
    final prefix = theme.expandIconSize + theme.expandIconSpacing;
    if (availableWidth == null || availableWidth <= prefix) {
      return List.from(preferred);
    }
    final available = availableWidth - prefix;
    // Java places cells (getBounds, owner-draw events) at the widths it set, so they are kept as
    // given, as in SWT: past the tree's width they scroll, or are clipped on a NO_SCROLL tree.
    // A column of width 0 is hidden.
    if (columns.any((c) => (c.width ?? 0) > 0)) {
      final hasMultiColumn = columns.length > 1;
      final gapFraction = hasMultiColumn
          ? theme.itemEdgeGapFractionWithCols
          : theme.itemEdgeGapFraction;
      // The rows start at the tree's left edge: only the right gap and padding are outside the columns.
      final rowPadding =
          (hasMultiColumn ? theme.itemPaddingWithCols : theme.itemPadding).right;
      final inner = availableWidth * (1 - gapFraction) - rowPadding;
      final result = columns.map((c) => (c.width ?? 0).toDouble()).toList();
      final sum = result.reduce((a, b) => a + b);
      _columnsContentWidth = rowPadding + (sum > inner ? sum : inner);
      return result;
    }
    if (columns.length > 1 && available > 0) {
      final n = columns.length;
      final widthPerColumn = available / n;
      return List.filled(n, widthPerColumn);
    }
    final sum = preferred.reduce((a, b) => a + b);
    if (sum <= available) {
      final result = List<double>.from(preferred);
      result[result.length - 1] += available - sum;
      return result;
    }
    final scale = available / sum;
    return preferred.map((w) => w * scale).toList();
  }

  Widget _buildContentWithEdgeGaps(
    List<_FlatTreeItem> flatItems,
    List<VTreeColumn> columns,
    TreeThemeExtension widgetTheme,
    BuildContext context,
    bool hasVScroll,
    bool hasHScroll,
    List<double>? effectiveWidths,
    double maxWidth,
    bool hasMultiColumn,
    Color backgroundColor,
  ) {
    final gapFraction = hasMultiColumn
        ? widgetTheme.itemEdgeGapFractionWithCols
        : widgetTheme.itemEdgeGapFraction;
    // With columns, as natively, column 0 starts at the tree's left edge with no gap.
    final leftGap = columns.isEmpty ? maxWidth * gapFraction : 0.0;
    final rightGap = maxWidth * gapFraction;
    ownerDrawShift.value = leftGap.ceilToDouble() - leftGap;

    Widget listViewWithLines = _buildListViewWithColumnLines(
      flatItems,
      columns,
      widgetTheme,
      effectiveWidths,
    );
    // Over the rows and inside any horizontal scroll, so it moves with them both ways.
    listViewWithLines = Stack(
      children: [
        listViewWithLines,
        Positioned.fill(
          child: DropRowLayer(
            rows: dropRow,
            rowHeight: _cachedItemHeight!,
            rowCount: flatItems.length,
            scroll: _verticalController,
            decoration: (feedback) => dropFeedbackDecoration(
              feedback: feedback,
              color: widgetTheme.selectedBackgroundColor,
              lineWidth: widgetTheme.dropFeedbackLineWidth,
              highlightAlpha: widgetTheme.dropFeedbackHighlightAlpha,
            ),
          ),
        ),
      ],
    );

    double? totalWidth = _calculateTotalWidth(
      hasHScroll,
      columns,
      widgetTheme,
      effectiveWidths,
      maxWidth - leftGap - rightGap,
    );
    _hScrollContentWidth = columns.isEmpty ? totalWidth : _columnsContentWidth;
    rowWidth.value = columns.isEmpty ? null : _hScrollContentWidth ?? state.bounds?.width?.toDouble();

    // A Tree without columns whose items were once wider than it keeps its horizontal viewport while
    // they fit, as wide as the viewport, with no scroll bar to show. An item whose width crosses the
    // viewport's, renamed back and forth, would otherwise put the viewport in and take it out
    // again, and every row under it would be mounted and laid out anew each time. A Tree whose
    // items always fit never has one, and paints nothing more as it is resized.
    if (hasHScroll && columns.isEmpty && totalWidth != null) _keepsHorizontalViewport = true;
    final keepsViewport = hasHScroll && columns.isEmpty && _keepsHorizontalViewport;
    final scrollsHorizontally = hasHScroll && (totalWidth != null || keepsViewport);
    Widget scrollableContent;
    if (scrollsHorizontally) {
      Widget scrolling(double width) => SteadyScrollbar(
            controller: _horizontalController,
            thumbVisibility: true,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: SingleChildScrollView(
                controller: _horizontalController,
                scrollDirection: Axis.horizontal,
                child: SizedBox(width: width, child: listViewWithLines),
              ),
            ),
          );
      // One shape whether the items overflow or fit: the viewport's own width when they fit.
      final contentWidth = totalWidth;
      scrollableContent = LayoutBuilder(
        builder: (context, constraints) => scrolling(contentWidth ?? constraints.maxWidth),
      );
    } else {
      final contentWidth = _columnsContentWidth;
      if (contentWidth != null && contentWidth > maxWidth - leftGap - rightGap) {
        listViewWithLines = ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: contentWidth,
            maxWidth: contentWidth,
            child: listViewWithLines,
          ),
        );
      }
      scrollableContent = ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: listViewWithLines,
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(width: leftGap, color: backgroundColor),
        Expanded(
          child: hasVScroll
              ? SteadyScrollbar(
                  controller: _verticalController,
                  thumbVisibility: true,
                  // The horizontal viewport, when there is one, sits between this bar and the list.
                  notificationPredicate: (notification) =>
                      notification.metrics.axis == Axis.vertical &&
                      notification.depth == (scrollsHorizontally ? 1 : 0),
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(
                      context,
                    ).copyWith(scrollbars: false),
                    child: scrollableContent,
                  ),
                )
              : ScrollConfiguration(
                  behavior: ScrollConfiguration.of(
                    context,
                  ).copyWith(scrollbars: false),
                  child: scrollableContent,
                ),
        ),
        Container(width: rightGap, color: backgroundColor),
      ],
    );
  }

  double? _calculateTotalWidth(
    bool hasHScroll,
    List<VTreeColumn> columns,
    TreeThemeExtension widgetTheme,
    List<double>? effectiveWidths,
    double viewportWidth,
  ) {
    if (!hasHScroll) return null;
    if (columns.isEmpty) {
      final contentWidth = _measuredContentWidth;
      if (contentWidth == null || contentWidth <= viewportWidth) return null;
      return contentWidth;
    }
    if (_columnsContentWidth != null) return _columnsContentWidth;
    final boundsW = state.bounds?.width?.toDouble();
    if (boundsW != null && boundsW > 0) return boundsW;
    if (effectiveWidths != null && effectiveWidths.length == columns.length) {
      final prefix = widgetTheme.expandIconSize + widgetTheme.expandIconSpacing;
      return prefix + effectiveWidths.reduce((a, b) => a + b);
    }
    double calculatedWidth = 0.0;
    for (final column in columns) {
      calculatedWidth +=
          (column.width ?? widgetTheme.columnDefaultWidth.round()).toDouble();
    }
    return widgetTheme.expandIconSize +
        widgetTheme.expandIconSpacing +
        calculatedWidth;
  }

  Widget _buildListViewWithColumnLines(
    List<_FlatTreeItem> flatItems,
    List<VTreeColumn> columns,
    TreeThemeExtension widgetTheme,
    List<double>? effectiveWidths,
  ) {
    final bool linesVisible = state.linesVisible ?? false;
    final bool hasMultiColumn = columns.length > 1;

    Widget listView = ListView.builder(
      key: _rowsKey,
      controller: _verticalController,
      // Every row is the Tree's one item height: a jump far down the list lays out only the rows it
      // shows, rather than every row before them to find where they are.
      itemExtent: _cachedItemHeight,
      itemCount: flatItems.length,
      itemBuilder: (context, index) => _buildFlatTreeItemWidget(flatItems, index),
    );

    if (!linesVisible || columns.isEmpty || hasMultiColumn) {
      return listView;
    }

    final List<double> linePositions = [];
    double cumulativeWidth = 0.0;
    final borderWidth = widgetTheme.columnBorderWidth;

    for (int i = 0; i < columns.length; i++) {
      final double width = effectiveWidths != null && i < effectiveWidths.length
          ? effectiveWidths[i]
          : (columns[i].width ?? widgetTheme.columnDefaultWidth.round())
                .toDouble();

      cumulativeWidth += width;

      if (i < columns.length - 1) {
        linePositions.add(cumulativeWidth - borderWidth);
      }
    }

    return Stack(
      children: [
        listView,
        ...linePositions.map(
          (position) => Positioned(
            left: position,
            top: 0,
            bottom: 0,
            child: IgnorePointer(
              child: Container(
                width: widgetTheme.columnBorderWidth,
                color: widgetTheme.columnRightBorderColor,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderWithLines(
    List<VTreeColumn> columns,
    List<double>? effectiveWidths,
    TreeThemeExtension widgetTheme,
    bool hasMultiColumn,
    double maxWidth,
    Color itemsBackgroundColor,
  ) {
    final defaultWidth = widgetTheme.columnDefaultWidth.round();
    final borderWidth = widgetTheme.columnBorderWidth;

    final double headerHeight = hasMultiColumn
        ? widgetTheme.headerHeightWithCols
        : widgetTheme.headerHeight;
    final Color themeHeaderBg = hasMultiColumn
        ? widgetTheme.headerBackgroundColorWithCols
        : widgetTheme.headerBackgroundColor;
    // Tree.setHeaderBackground is a real SWT setter the CSS engine drives, so the application's
    // choice wins over the theme's.
    final Color headerBgColor = getBackgroundColor(
          background: state.headerBackground,
          defaultColor: themeHeaderBg,
          context: context,
        ) ??
        themeHeaderBg;
    final double effectiveHeaderBorderWidth = hasMultiColumn
        ? widgetTheme.headerBorderWidthWithCols
        : widgetTheme.headerBorderWidth;
    final bool showHeaderBorder = effectiveHeaderBorderWidth > 0;

    final List<double> linePositions = [];
    final List<int> order = displayOrder;
    final List<double> columnWidths = [
      for (int i = 0; i < columns.length; i++)
        effectiveWidths != null && i < effectiveWidths.length
            ? effectiveWidths[i]
            : (columns[i].width ?? defaultWidth).toDouble(),
    ];
    _headerColumnWidths = columnWidths;
    double cumulativeWidth = 0.0;

    Widget headerContent = Stack(
      children: [
        SizeProbe.wrap('header', Container(
            height: headerHeight,
            color: headerBgColor,
            child: TreeLinesVisibleProvider(
              linesVisible: state.linesVisible ?? false,
              child: TreeHasMultiColumnProvider(
                hasMultiColumn: hasMultiColumn,
                child: Row(
                  key: _headerRowKey,
                  children: [
                    // In the column order. Each header spans its whole column, the tree column's
                    // too: its rows indent for the expander, its header does not, as natively.
                    ...order.asMap().entries.map((entry) {
                      final int position = entry.key;
                      final int columnIndex = entry.value;
                      final column = columns[columnIndex];
                      final double width = columnWidths[columnIndex];
                      cumulativeWidth += width;
                      if (position < order.length - 1) {
                        linePositions.add(cumulativeWidth - borderWidth);
                      }
                      return SizedBox(
                        width: width,
                        child: getWidgetForTreeColumn(column, columnIndex),
                      );
                    }),
                  ],
                ),
              ),
            ),
          )),
        if (showHeaderBorder)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              height: effectiveHeaderBorderWidth,
              color: widgetTheme.headerBorderColor,
            ),
          ),
        ..._buildColumnResizeHandles(columns, columnWidths, order, headerHeight, widgetTheme),
        if (state.linesVisible == true &&
            linePositions.isNotEmpty &&
            !hasMultiColumn)
          ...linePositions.map(
            (position) => Positioned(
              left: position,
              top: 0,
              bottom: 0,
              child: Container(
                width: borderWidth,
                color: widgetTheme.columnRightBorderColor,
              ),
            ),
          ),
      ],
    );

    final contentWidth = _columnsContentWidth;
    if (contentWidth != null) {
      // Columns at Java's widths can be wider than the tree: the header then scrolls with the
      // rows, from the tree's left edge as they do, so each title sits over its own column.
      final rowPadding =
          hasMultiColumn ? widgetTheme.itemPaddingWithCols : widgetTheme.itemPadding;
      final columnsHeader = headerContent;
      final controller = _horizontalController!;
      headerContent = SizedBox(
        height: headerHeight,
        child: ClipRect(
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, child) => Transform.translate(
            offset: Offset(controller.hasClients ? -controller.offset : 0, 0),
            child: child,
          ),
          child: OverflowBox(
            alignment: Alignment.centerLeft,
            minWidth: contentWidth,
            maxWidth: contentWidth,
            minHeight: headerHeight,
            maxHeight: headerHeight,
            child: Container(
              color: headerBgColor,
              padding: EdgeInsets.only(right: rowPadding.right),
              child: columnsHeader,
            ),
          ),
        ),
        ),
      );
    }

    if (hasMultiColumn) {
      final gapFraction = widgetTheme.itemEdgeGapFractionWithCols;
      final rightGap = maxWidth * gapFraction;
      headerContent = Row(
        children: [
          Expanded(child: headerContent),
          Container(
            width: rightGap,
            height: headerHeight,
            color: itemsBackgroundColor,
          ),
        ],
      );
    }

    return headerContent;
  }

  /// Native SWT has no sash on a column boundary: the header itself switches to the resize cursor a
  /// few pixels either side of the boundary and drags it. These transparent strips straddle each
  /// boundary of a resizable column, so the grip answers from both sides of it.
  List<Widget> _buildColumnResizeHandles(
    List<VTreeColumn> columns,
    List<double> widths,
    List<int> order,
    double headerHeight,
    TreeThemeExtension theme,
  ) {
    final grip = theme.columnResizeHandleWidth * 2;
    final handles = <Widget>[];
    double boundary = 0.0;
    for (final i in order) {
      boundary += widths[i];
      // SWT's TreeColumn.resizable defaults to true.
      if (columns[i].resizable == false) continue;
      final column = columns[i];
      final renderedWidth = widths[i];
      handles.add(Positioned(
        left: boundary - grip / 2,
        top: 0,
        width: grip,
        height: headerHeight,
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeColumn,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (_) =>
                _resizeStartWidth = (column.width ?? renderedWidth.round()).toDouble(),
            onHorizontalDragUpdate: (details) => _updateColumnResize(column, details.delta.dx),
            onHorizontalDragEnd: (_) => _resizeStartWidth = null,
            onHorizontalDragCancel: () => _resizeStartWidth = null,
          ),
        ),
      ));
    }
    return handles;
  }

  void _updateColumnResize(VTreeColumn column, double deltaX) {
    final start = _resizeStartWidth;
    if (start == null) return;
    final next = (start + deltaX).clamp(0.0, double.infinity);
    _resizeStartWidth = next;
    if (next.round() == column.width) return;
    setState(() => column.width = next.round());
    // Native SWT resizes the column live and sends Resize on every change: JFace relays out from it.
    final e = VEvent()..width = column.width;
    TreeColumnSwt<VTreeColumn>(value: column).sendControlResize(column, e);
  }

  Widget getWidgetForTreeColumn(VTreeColumn column, int columnIndex) {
    final bool isLastColumn = isLastShown(columnIndex);
    final bool sorted = state.sortColumn != null && state.sortColumn!.id == column.id;
    return TreeColumnIsLastProvider(
      isLastColumn: isLastColumn,
      child: TreeHeaderCellProvider(
        sortDirection: sorted ? (state.sortDirection ?? SWT.NONE) : SWT.NONE,
        foreground: state.headerForeground,
        dropIndexAt: _headerDropIndexAt,
        child: TreeColumnSwt(value: column),
      ),
    );
  }

  /// Where on the header row a column dragged to [globalPosition] is dropped.
  int _headerDropIndexAt(Offset globalPosition) {
    final box = _headerRowKey.currentContext?.findRenderObject();
    final widths = _headerColumnWidths;
    if (box is! RenderBox || widths == null) return 0;
    return dropDisplayIndex(widths, displayOrder, box.globalToLocal(globalPosition).dx);
  }

  /// Whether column [columnIndex] is the one shown last.
  bool isLastShown(int columnIndex) {
    final order = displayOrder;
    return order.isNotEmpty && order.last == columnIndex;
  }

  Widget _buildFlatTreeItemWidget(List<_FlatTreeItem> flatItems, int index) {
    final flatItem = flatItems[index];

    // A row reads its width when it is laid out ([rowWidth]): a new width lays the rows out again
    // without building them again.
    // What the row reads of the Tree besides what a build of the Tree for anything other than the
    // selection changes, which starts a new epoch: a row a new selection leaves alone is kept.
    final id = flatItem.item.id;
    final key = _RowKey(
      flatItem.item,
      flatItem.level,
      _rowsEpoch,
      _selectedIds.contains(id),
      index + 1 < flatItems.length && _selectedIds.contains(flatItems[index + 1].item.id),
      hasFocus,
    );
    final kept = _keptRows[id];
    if (kept != null && kept.$1 == key) return kept.$2;
    final row = TreeItemSwtWrapper(
      key: ValueKey('tree_item_${flatItem.item.id}'),
      treeItem: flatItem.item,
      level: flatItem.level,
      isCheckMode: getTreeViewSelectionMode(),
      parentTree: widget,
      parentTreeValue: state,
      treeImpl: this,
      treeFont: state.font,
      renderChildItems: false,
    );
    _keptRows[id] = (key, row);
    return row;
  }

  bool getTreeViewSelectionMode() {
    return StyleBits(state.style).has(SWT.CHECK);
  }

  /// An item's expansion or children changed on the item's own channel.
  void itemStructureChanged() {
    if (!mounted) return;
    // Can arrive while a row registers inside this Tree's own build; that rebuild waits a frame.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      return;
    }
    setState(() {});
  }

  /// Items a click or a key asked to open while the application's SWT.Expand listener has not
  /// answered yet.
  final Set<Object> _expandsAwaitingJava = {};

  bool isExpandAwaitingJava(Object itemId) => _expandsAwaitingJava.contains(itemId);

  /// Opens or closes the item for a click or a key, ahead of Java, and says whether to send the
  /// Expand or Collapse. When the application listens for SWT.Expand the item opens with Java's
  /// answer instead: the listener may make its children first, as a lazy viewer replaces the
  /// placeholder it keeps under an item it has not opened.
  bool expandFromInput(Object itemId, bool expand) {
    final item = _findTreeItemById(itemId);
    if (item == null || (item.expanded ?? false) == expand || _expandsAwaitingJava.contains(itemId)) {
      return false;
    }
    setState(() {
      if (expand && state.expandListened == true) {
        _expandsAwaitingJava.add(itemId);
      } else {
        item.expanded = expand;
      }
    });
    return true;
  }

  /// Java named the item's expanded state: what was asked to open is answered. The caller rebuilds.
  void expandAnswered(Object itemId) => _expandsAwaitingJava.remove(itemId);

  /// Opens or closes [item] for a key, and sends the Expand or Collapse when that asks for a change.
  void _requestExpand(VTreeItem item, bool expand) {
    if (expandFromInput(item.id, expand)) _sendExpandCollapseEvent(item, expand);
  }

  bool isVirtual() {
    return StyleBits(state.style).has(SWT.VIRTUAL);
  }

  /// [notifyJava] defaults to true so keyboard-driven callers emit the SWT Selection
  /// event; row-tap/checkbox sites pass false because they send their own richer event
  /// (button, count, stateMask) — see treeitem_evolve.
  ///
  /// On a multi-selection tree, [toggle] adds the item to the selection or takes it out, and
  /// [isShiftPressed] selects the rows from the anchor to it; with neither, it is selected alone.
  void handleTreeItemSelection(
    Object itemId, {
    bool toggle = false,
    bool isShiftPressed = false,
    bool notifyJava = true,
  }) {
    if (state.enabled != true) return;
    final item = _findTreeItemById(itemId);
    if (item == null) return;
    // The press that started a click already focused the tree (_takeFocusOnRowsPress). Focusing
    // it again here, on the release, would take the focus back from an editor the MouseDown opened.

    final bool isMultiMode = StyleBits(state.style).has(SWT.MULTI);
    setState(() {
      if (isMultiMode) {
        final flatIndex = _findFlatIndexForItem(itemId, 0, 0).index;
        _handleMultiSelection(item, flatIndex, toggle, isShiftPressed);
      } else {
        _handleSingleSelection(item, 0);
      }
    });
    if (notifyJava) {
      // The modifiers held, as every native's keyboard Selection carries them.
      widget.sendSelectionSelection(
          state, withSelection(_createDefaultEvent(itemId)..stateMask = swtStateMask(released: false)));
    }
  }

  /// Counts a row's clicks across the tree: a click on another row in between starts a new count,
  /// as natively, so a third click on a row is not the double click of the first.
  final DoubleTapDetector _rowTapDetector = DoubleTapDetector();

  /// [at] is the press's own timestamp, so a frame that runs long between two presses does not
  /// split their double click.
  int registerRowTap(Object itemId, [Duration? at]) => _rowTapDetector.registerTap(key: itemId, at: at);

  int get selectedRowCount => state.selection?.length ?? 0;

  /// [event], carrying the ids of the items this tree shows selected. A modifier click or a
  /// Shift+arrow builds the selection out of more than the row the event names, so Java takes the
  /// selection from here instead of selecting that row alone.
  VEvent withSelection(VEvent event) {
    event.segments = [for (final item in state.selection ?? const <VTreeItem>[]) item.id];
    return event;
  }

  /// Set by a press that focused the tree until Flutter applies that focus: Java already focused it
  /// on that press's MouseDown, so the focus change is not reported.
  bool _focusedByPress = false;

  /// Whether the focus was in the tree, its child controls included, when last reported.
  bool _reportedHasFocus = false;

  /// A press on the rows focuses the tree. Java gives it the SWT focus, and announces the activation
  /// the press causes, ahead of delivering the MouseDown (ControlHelper.pressed), so a cell editor
  /// that MouseDown opens keeps the focus: the Flutter focus change that follows is not reported,
  /// since reporting it would hand the focus back to the tree. Java also focuses the tree again when
  /// its SWT focus moved elsewhere while this tree kept its Flutter focus.
  void _takeFocusOnRowsPress(PointerDownEvent event) {
    if (state.enabled != true) return;
    if ((state.style & SWT.NO_FOCUS) != 0) return;
    if (event.buttons & (kPrimaryButton | kSecondaryButton) == 0) return;
    if (_focusNode.hasFocus) return;
    _focusNode.requestFocus();
    _focusedByPress = true;
    // Flutter applies the focus in a microtask requestFocus queued; this one runs after it.
    scheduleMicrotask(() => _focusedByPress = false);
  }

  /// A tree is not a childless composite surface: its focus is [_focusNode], which a press on the
  /// rows takes and a press on the header does not.
  @override
  void takeFocusOnPress() {}

  void _handleSingleSelection(VTreeItem item, int flatIndex) {
    state.selection = [item];
    _pendingSelection = [item];
    _lastSelectedItemId = item.id;
  }

  /// A toggle click moves the anchor a later Shift+click ranges from, as a plain click does; a
  /// Shift+click leaves it where it was.
  void _handleMultiSelection(
    VTreeItem item,
    int flatIndex,
    bool toggle,
    bool isShiftPressed,
  ) {
    final currentSelection = List<VTreeItem>.from(state.selection ?? []);

    if (toggle) {
      if (currentSelection.any((selected) => selected.id == item.id)) {
        currentSelection.removeWhere((selected) => selected.id == item.id);
      } else {
        currentSelection.add(item);
      }
      _lastSelectedItemId = item.id;
    } else if (isShiftPressed && _lastSelectedItemId != null) {
      final lastIndex = _findFlatIndexForItem(_lastSelectedItemId!, 0, 0).index;
      final rangeItems = _getItemsInRange(lastIndex, flatIndex);
      currentSelection.clear();
      currentSelection.addAll(rangeItems);
    } else {
      currentSelection.clear();
      currentSelection.add(item);
      _lastSelectedItemId = item.id;
    }

    state.selection = currentSelection;
    _pendingSelection = List<VTreeItem>.from(currentSelection);
  }

  List<VTreeItem> _getItemsInRange(int startIndex, int endIndex) {
    final result = <VTreeItem>[];
    final rangeStart = startIndex < endIndex ? startIndex : endIndex;
    final rangeEnd = startIndex < endIndex ? endIndex : startIndex;
    _collectItemsInRange(state.items ?? [], 0, rangeStart, rangeEnd, result);
    return result;
  }

  int _collectItemsInRange(
    List<VWidget> items,
    int currentIndex,
    int startIndex,
    int endIndex,
    List<VTreeItem> result,
  ) {
    for (final item in items) {
      if (item is VTreeItem) {
        if (currentIndex >= startIndex && currentIndex <= endIndex) {
          result.add(item);
        }
        currentIndex++;

        if (item.expanded == true && item.items != null) {
          currentIndex = _collectItemsInRange(
            item.items!,
            currentIndex,
            startIndex,
            endIndex,
            result,
          );
        }
      }
    }
    return currentIndex;
  }

  bool get hasFocus => _focusNode.hasFocus;

  bool isItemSelected(Object itemId) {
    return state.selection?.any((item) => item.id == itemId) ?? false;
  }

  bool isNextItemSelected(Object itemId) {
    final flat = _lastFlatItems;
    final row = _lastFlatRow(itemId);
    if (row != null) return row + 1 < flat!.length && isItemSelected(flat[row + 1].item.id);
    final currentIndex = findItemIndex(itemId);
    if (currentIndex < 0) return false;

    final nextItem = _getItemAtFlatIndex(currentIndex + 1);
    if (nextItem == null) return false;

    return isItemSelected(nextItem.id);
  }

  VTreeItem? _getItemAtFlatIndex(int targetIndex) {
    if (state.items == null) return null;
    return _getItemAtFlatIndexRecursive(state.items!, 0, targetIndex);
  }

  VTreeItem? _getItemAtFlatIndexRecursive(
    List<VWidget> items,
    int currentIndex,
    int targetIndex,
  ) {
    for (final item in items) {
      if (item is VTreeItem) {
        if (currentIndex == targetIndex) {
          return item;
        }
        currentIndex++;

        if (item.expanded == true && item.items != null) {
          final result = _getItemAtFlatIndexRecursive(
            item.items!,
            currentIndex,
            targetIndex,
          );
          if (result != null) {
            return result;
          }
          currentIndex = _countAllItems(item.items!, currentIndex);
        }
      }
    }
    return null;
  }

  int _countAllItems(List<VWidget> items, int startIndex) {
    int currentIndex = startIndex;
    for (final item in items) {
      if (item is VTreeItem) {
        currentIndex++;
        if (item.expanded == true && item.items != null) {
          currentIndex = _countAllItems(item.items!, currentIndex);
        }
      }
    }
    return currentIndex;
  }

  bool isMultiSelectionMode() {
    return StyleBits(state.style).has(SWT.MULTI);
  }

  Set<Object> getSelectedItemIds() {
    return Set.from(state.selection?.map((item) => item.id) ?? []);
  }

  void selectAll() {
    if (!isMultiSelectionMode()) return;

    setState(() {
      final allItems = <VTreeItem>[];
      _collectAllItems(state.items ?? [], allItems);
      state.selection = allItems;
    });
  }

  void _collectAllItems(List<VWidget> items, List<VTreeItem> result) {
    for (final item in items) {
      if (item is VTreeItem) {
        result.add(item);
        if (item.items != null) {
          _collectAllItems(item.items!, result);
        }
      }
    }
  }

  void deselectAll() {
    setState(() {
      state.selection = [];
    });
  }

  TreeItemSearchResult _findFlatIndexForItem(
    Object itemId,
    int currentIndex,
    int currentLevel,
  ) {
    if (state.items == null) {
      return TreeItemSearchResult(
        found: false,
        index: currentIndex,
        level: currentLevel,
      );
    }

    return _findFlatIndexRecursive(
      state.items!,
      itemId,
      currentIndex,
      currentLevel,
    );
  }

  TreeItemSearchResult _findFlatIndexRecursive(
    List<VWidget> items,
    Object itemId,
    int currentIndex,
    int currentLevel,
  ) {
    for (final item in items) {
      if (item is VTreeItem) {
        if (item.id == itemId) {
          return TreeItemSearchResult(
            found: true,
            index: currentIndex,
            level: currentLevel,
          );
        }

        currentIndex++;

        if (item.expanded == true && item.items != null) {
          final result = _findFlatIndexRecursive(
            item.items!,
            itemId,
            currentIndex,
            currentLevel + 1,
          );
          if (result.found) {
            return result;
          }
          currentIndex = result.index;
        }
      }
    }

    return TreeItemSearchResult(
      found: false,
      index: currentIndex,
      level: currentLevel,
    );
  }

  Object? get selectedItemId =>
      state.selection?.isNotEmpty == true ? state.selection!.last.id : null;

  int findItemIndex(Object itemId) {
    final result = _findFlatIndexForItem(itemId, 0, 0);
    return result.found ? result.index : -1;
  }

  /// Finds the TreeItem ID at the given x, y coordinates.
  /// Returns null if no item is found at that position.
  /// The flat row under [y], items above it expanded or not, or null over the header.
  int? _flatIndexAt(double y) {
    if (_cachedWidgetTheme == null) {
      return null;
    }

    final theme = _cachedWidgetTheme!;
    final itemHeight =
        _cachedItemHeight ?? (theme.itemHeight + theme.itemPadding.vertical);

    // Account for header if visible
    double headerOffset = 0.0;
    final columns = getTreeColumns();
    if (state.headerVisible == true) {
      headerOffset = _cachedHeaderHeight ?? theme.headerHeight;
    }

    // Adjust y for header
    final adjustedY = y - headerOffset;
    if (adjustedY < 0) {
      return null;
    }

    // The items scroll under the header, so a point on the body is that far further down them.
    return ((adjustedY + _verticalController.scrolledBy) / itemHeight).floor();
  }

  /// The flat row a drag is over and the feedback the drop target's listener answered for it.
  final DropRowFeedback dropRow = DropRowFeedback();

  Widget wrapTreeForDrop(Widget content) {
    Offset? localOffset(DragTargetDetails<DndDragPayload> details) {
      final box = context.findRenderObject();
      return box is RenderBox ? box.globalToLocal(details.offset) : null;
    }

    int resolveItemId(DragTargetDetails<DndDragPayload> details) {
      final local = localOffset(details);
      if (local == null) {
        dropRow.hover(null);
        return 0;
      }
      final index = _flatIndexAt(local.dy);
      final id = index == null ? null : _getItemAtFlatIndex(index)?.id;
      dropRow.hover(id == null ? null : index);
      return id ?? 0;
    }

    Offset? resolvePosition(DragTargetDetails<DndDragPayload> details) => localOffset(details);

    return wrapDropTarget<DndDragPayload>(
      child: content,
      state: state,
      resolveItemId: resolveItemId,
      resolvePosition: resolvePosition,
      onDrop: (_, __, targetItemId, position) => sendItemDrop(targetItemId, position),
      onAnswer: (answer) => dropRow.answer(answer.feedback),
      // The next drag starts with no answer, as Java gives a new one for each.
      onLeave: () => dropRow
        ..hover(null)
        ..answer(Dnd.feedbackNone),
    );
  }

  void sendItemDrop(int? targetItemId, Offset position) {
    final dropTargetId = state.dropTargetId;
    if (dropTargetId == null) return;
    final dropTargetValue = VDropTarget()..id = dropTargetId;
    final event = VEvent()
      ..x = position.dx.round()
      ..y = position.dy.round();
    if (targetItemId != null && targetItemId != 0) event.itemId = targetItemId;
    DropTargetSwt<VDropTarget>(value: dropTargetValue)
        .sendDropdrop(dropTargetValue, event);
  }

  /// Each editor's control at the bounds its TreeEditor gave it: ControlEditor.layout() sets them
  /// from the item's cell in the tree's client area, past the indent and image and already moved
  /// by the scroll, and decides the alignment and grab. SWT draws no frame of its own around it.
  List<Widget> _buildEditorOverlays() {
    final editors = state.editors;
    if (editors == null || editors.isEmpty) return [];

    final List<Widget> overlays = [];
    for (final editable in editors) {
      final editor = editable.editor;
      final bounds = editor?.bounds;
      if (editor == null || bounds == null || editable.item == null) continue;
      if (findItemIndex(editable.item!.id) < 0) continue;

      overlays.add(
        Positioned(
          left: bounds.x.toDouble(),
          top: bounds.y.toDouble(),
          width: bounds.width.toDouble(),
          height: bounds.height.toDouble(),
          child: mapWidgetFromValue(editor),
        ),
      );
    }
    return overlays;
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }

    // A key bubbling up from a control inside the tree, a cell editor's field, is that control's.
    if (!node.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }

    if (state.enabled != true) {
      return KeyEventResult.ignored;
    }

    final bool isCtrlPressed =
        HardwareKeyboard.instance.logicalKeysPressed.contains(
          LogicalKeyboardKey.controlLeft,
        ) ||
        HardwareKeyboard.instance.logicalKeysPressed.contains(
          LogicalKeyboardKey.controlRight,
        );
    final bool isShiftPressed =
        HardwareKeyboard.instance.logicalKeysPressed.contains(
          LogicalKeyboardKey.shiftLeft,
        ) ||
        HardwareKeyboard.instance.logicalKeysPressed.contains(
          LogicalKeyboardKey.shiftRight,
        );

    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowUp:
        _navigateUp(isCtrlPressed, isShiftPressed);
        return KeyEventResult.handled;

      case LogicalKeyboardKey.arrowDown:
        _navigateDown(isCtrlPressed, isShiftPressed);
        return KeyEventResult.handled;

      case LogicalKeyboardKey.arrowLeft:
        _navigateLeft();
        return KeyEventResult.handled;

      case LogicalKeyboardKey.arrowRight:
        _navigateRight();
        return KeyEventResult.handled;

      case LogicalKeyboardKey.space:
        _handleSpaceKey();
        return KeyEventResult.handled;

      case LogicalKeyboardKey.home:
        _navigateToFirst(isCtrlPressed, isShiftPressed);
        return KeyEventResult.handled;

      case LogicalKeyboardKey.end:
        _navigateToLast(isCtrlPressed, isShiftPressed);
        return KeyEventResult.handled;

      case LogicalKeyboardKey.enter:
      case LogicalKeyboardKey.numpadEnter:
        _sendDefaultSelectionOfSelected();
        return KeyEventResult.handled;

      case LogicalKeyboardKey.numpadAdd:
        _setSelectedExpanded(true);
        return KeyEventResult.handled;

      case LogicalKeyboardKey.numpadSubtract:
        _setSelectedExpanded(false);
        return KeyEventResult.handled;

      case LogicalKeyboardKey.numpadMultiply:
        final selected = state.selection ?? [];
        if (selected.isNotEmpty) _expandSubtree(selected.last);
        return KeyEventResult.handled;

      default:
        final keyboard = HardwareKeyboard.instance;
        if (!isCtrlPressed && !keyboard.isAltPressed && !keyboard.isMetaPressed &&
            _selectByTyping(event.character)) {
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
    }
  }

  /// Enter is the selected row's DefaultSelection, as a double click is.
  void _sendDefaultSelectionOfSelected() {
    final selected = state.selection ?? [];
    if (selected.isEmpty) return;
    widget.sendSelectionDefaultSelection(state, _createDefaultEvent(selected.last.id));
  }

  /// The numpad's + and - expand and collapse the selected row, as Win32's tree does.
  void _setSelectedExpanded(bool expand) {
    final selected = state.selection ?? [];
    if (selected.isEmpty) return;
    final item = selected.last;
    if (!item.hasChildItems) return;
    _requestExpand(item, expand);
  }

  /// The numpad's * expands the row and every row under it, each parent before its children.
  void _expandSubtree(VTreeItem item) {
    if (!item.hasChildItems) return;
    _requestExpand(item, true);
    for (final child in item.items ?? const <VWidget>[]) {
      if (child is VTreeItem) _expandSubtree(child);
    }
  }

  /// How long a pause ends the text typed so far, so the next key starts a search of its own.
  static const Duration _typingTimeout = Duration(seconds: 1);
  String _typedText = '';
  DateTime _typedAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Selects the next shown row whose text starts with what was typed, as Win32's tree does. A
  /// first letter searches from the row after the selected one, so typing it again steps through
  /// the rows it starts; more letters typed without a pause extend the text, searched from the
  /// selected row on. The search wraps past the last row. A NO_SEARCH tree has none, as on GTK.
  bool _selectByTyping(String? character) {
    if (StyleBits(state.style).has(SWT.NO_SEARCH)) return false;
    if (character == null || character.length != 1 || !RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(character)) {
      return false;
    }
    final now = DateTime.now();
    if (now.difference(_typedAt) > _typingTimeout) _typedText = '';
    _typedAt = now;
    final typed = _typedText + character.toLowerCase();
    _typedText = typed;
    final repeated = typed.split('').every((c) => c == typed[0]);
    final prefix = repeated ? typed.substring(0, 1) : typed;
    final rows = _getAllVisibleItemIds();
    if (rows.isEmpty) return true;
    final selected = state.selection ?? [];
    final current = selected.isEmpty ? -1 : rows.indexOf(selected.last.id);
    final start = repeated ? current + 1 : (current < 0 ? 0 : current);
    for (var n = 0; n < rows.length; n++) {
      final id = rows[(start + n) % rows.length];
      final item = _findTreeItemById(id);
      if (item != null && treeItemText(item).toLowerCase().startsWith(prefix)) {
        if (id != (current < 0 ? null : rows[current])) _selectByKey(id);
        return true;
      }
    }
    return true;
  }

  void _navigateUp(bool isCtrlPressed, bool isShiftPressed) {
    final selectedItems = state.selection ?? [];
    if (selectedItems.isEmpty) {
      _navigateToFirst(isCtrlPressed, isShiftPressed);
      return;
    }

    final allItems = _getAllVisibleItemIds();
    final currentIndex = allItems.indexOf(selectedItems.last.id);

    if (currentIndex > 0) {
      final newItemId = allItems[currentIndex - 1];

      if (isMultiSelectionMode() && isShiftPressed) {
        _selectByKey(newItemId, isShiftPressed: true);
      } else {
        _selectByKey(newItemId, toggle: isCtrlPressed);
      }
    }
  }

  void _navigateDown(bool isCtrlPressed, bool isShiftPressed) {
    final selectedItems = state.selection ?? [];
    if (selectedItems.isEmpty) {
      _navigateToFirst(isCtrlPressed, isShiftPressed);
      return;
    }

    final allItems = _getAllVisibleItemIds();
    final currentIndex = allItems.indexOf(selectedItems.last.id);

    if (currentIndex >= 0 && currentIndex < allItems.length - 1) {
      final newItemId = allItems[currentIndex + 1];

      if (isMultiSelectionMode() && isShiftPressed) {
        _selectByKey(newItemId, isShiftPressed: true);
      } else {
        _selectByKey(newItemId, toggle: isCtrlPressed);
      }
    }
  }

  void _navigateLeft() {
    final selectedItems = state.selection ?? [];
    if (selectedItems.isEmpty) return;

    final selectedItem = selectedItems.last;
    if (selectedItem.expanded == true && selectedItem.hasChildItems) {
      _requestExpand(selectedItem, false);
    } else {
      final parentId = _findParentItemId(selectedItem.id);
      if (parentId != null) {
        _selectByKey(parentId);
      }
    }
  }

  void _navigateRight() {
    final selectedItems = state.selection ?? [];
    if (selectedItems.isEmpty) return;

    final selectedItem = selectedItems.last;
    if (selectedItem.expanded != true && selectedItem.hasChildItems) {
      _requestExpand(selectedItem, true);
    } else if (selectedItem.expanded == true &&
        (selectedItem.items?.isNotEmpty ?? false)) {
      final firstChildId = selectedItem.items!.first.id;
      _selectByKey(firstChildId);
    }
  }

  VEvent _createDefaultEvent(Object itemId) {
    var e = VEvent();
    e.index = findItemIndex(itemId);
    if (itemId is int) e.itemId = itemId;
    e.detail = _cachedWidgetTheme!.eventDefaultDetail;
    e.x = _cachedWidgetTheme!.eventDefaultX;
    e.y = _cachedWidgetTheme!.eventDefaultY;
    e.width = _cachedWidgetTheme!.eventDefaultWidth.round();
    e.height = _cachedWidgetTheme!.eventDefaultHeight.round();
    return e;
  }

  void _handleSpaceKey() {
    final selectedItems = state.selection ?? [];
    if (selectedItems.isEmpty) return;

    final selectedItem = selectedItems.last;
    if (getTreeViewSelectionMode()) {
      // Win32 reports the row the key acts on, then toggles its box.
      widget.sendSelectionSelection(state, withSelection(_createDefaultEvent(selectedItem.id)));
      setState(() {
        selectedItem.checked = !(selectedItem.checked ?? false);
      });

      var e = _createDefaultEvent(selectedItem.id);
      e.detail = SWT.CHECK;

      widget.sendSelectionSelection(state, withSelection(e));
    } else {
      handleTreeItemSelection(selectedItem.id);
    }
  }

  void _navigateToFirst(bool isCtrlPressed, bool isShiftPressed) {
    final allItems = _getAllVisibleItemIds();
    if (allItems.isNotEmpty) {
      final firstItemId = allItems.first;

      if (isMultiSelectionMode() && isShiftPressed) {
        _selectByKey(firstItemId, isShiftPressed: true);
      } else {
        _selectByKey(firstItemId, toggle: isCtrlPressed);
      }
    }
  }

  void _navigateToLast(bool isCtrlPressed, bool isShiftPressed) {
    final allItems = _getAllVisibleItemIds();
    if (allItems.isNotEmpty) {
      final lastItemId = allItems.last;

      if (isMultiSelectionMode() && isShiftPressed) {
        _selectByKey(lastItemId, isShiftPressed: true);
      } else {
        _selectByKey(lastItemId, toggle: isCtrlPressed);
      }
    }
  }

  List<Object> _getAllVisibleItemIds() {
    final result = <Object>[];
    _collectVisibleItemIds(state.items ?? [], result);
    return result;
  }

  void _collectVisibleItemIds(List<VWidget> items, List<Object> result) {
    for (final item in items) {
      if (item is VTreeItem) {
        result.add(item.id);
        if (item.expanded == true && item.items != null) {
          _collectVisibleItemIds(item.items!, result);
        }
      }
    }
  }

  VTreeItem? _findTreeItemById(Object itemId) {
    return _findTreeItemByIdRecursive(state.items ?? [], itemId);
  }

  VTreeItem? _findTreeItemByIdRecursive(List<VWidget> items, Object itemId) {
    for (final item in items) {
      if (item is VTreeItem) {
        if (item.id == itemId) {
          return item;
        }
        if (item.items != null) {
          final found = _findTreeItemByIdRecursive(item.items!, itemId);
          if (found != null) return found;
        }
      }
    }
    return null;
  }

  Object? _findParentItemId(Object childId) {
    return _findParentItemIdRecursive(state.items ?? [], childId, null);
  }

  Object? _findParentItemIdRecursive(
    List<VWidget> items,
    Object childId,
    Object? parentId,
  ) {
    for (final item in items) {
      if (item is VTreeItem) {
        if (item.id == childId) {
          return parentId;
        }
        if (item.items != null) {
          final found = _findParentItemIdRecursive(
            item.items!,
            childId,
            item.id,
          );
          if (found != null) return found;
        }
      }
    }
    return null;
  }

  int _getItemLevel(Object itemId) {
    return _getItemLevelRecursive(state.items ?? [], itemId, 0);
  }

  int _getItemLevelRecursive(
    List<VWidget> items,
    Object itemId,
    int currentLevel,
  ) {
    for (final item in items) {
      if (item is VTreeItem) {
        if (item.id == itemId) {
          return currentLevel;
        }
        if (item.items != null) {
          final level = _getItemLevelRecursive(
            item.items!,
            itemId,
            currentLevel + 1,
          );
          if (level >= 0) return level;
        }
      }
    }
    return -1;
  }

  void _sendExpandCollapseEvent(VTreeItem item, bool expanded) {
    var e = _createDefaultEvent(item.id);
    e.detail = 0;

    if (expanded) {
      widget.sendTreeExpand(state, e);
    } else {
      widget.sendTreeCollapse(state, e);
    }
  }

  List<Map<String, dynamic>> _testTreeItems() {
    final result = <Map<String, dynamic>>[];

    void visit(
      List<VWidget>? items,
      int level,
      bool visible,
      String? parentIdentifier,
    ) {
      if (items == null) return;
      for (final item in items) {
        if (item is! VTreeItem) continue;
        final identifier = treeItemIdentifier(item);
        result.add({
          'treeIdentifier': '${state.swt}/${state.id}',
          'identifier': identifier,
          'parentIdentifier': parentIdentifier,
          'text': treeItemText(item),
          'level': level,
          'expanded': item.expanded == true,
          'visible': visible,
        });
        visit(
          item.items,
          level + 1,
          visible && item.expanded == true,
          identifier,
        );
      }
    }

    visit(state.items, 0, true, null);
    return result;
  }

  bool _testExpandTreeItem(String itemIdentifier) {
    final item = _findTreeItemByIdentifier(itemIdentifier);
    if (item == null) return false;
    if (item.expanded == true) return true;
    _sendExpandCollapseEvent(item, true);
    return true;
  }

  VTreeItem? _findTreeItemByIdentifier(String itemIdentifier) {
    VTreeItem? found;

    void visit(List<VWidget>? items) {
      if (items == null || found != null) return;
      for (final item in items) {
        if (item is! VTreeItem) continue;
        if (treeItemIdentifier(item) == itemIdentifier) {
          found = item;
          return;
        }
        visit(item.items);
      }
    }

    visit(state.items);
    return found;
  }

  /// Java lays out no rows of its own, so every coordinate-to-row lookup it makes -- the hit test
  /// behind getItem(Point), a cell's bounds, and the tooltip a JFace viewer positions from them --
  /// counts from the top of the model. Tell it how far this tree has scrolled so it can take that
  /// off. Rounded to whole pixels and skipped when unchanged, which drops the notifications a
  /// ScrollController fires without movement; an actual drag still reports once per frame, the same
  /// rate a mouse move is throttled to. Reporting every settled position is what keeps the lookups
  /// correct, so it is not throttled further.
  ///
  /// The sideways scroll goes with it, as x: a cell's bounds are in the tree's client area, so
  /// Java takes it off the column positions to map a point to the column now under it.
  int _reportedScrollOffset = 0;
  int _reportedHorizontalOffset = 0;

  void _reportScrollOffset() {
    final controller = _verticalController;
    if (controller == null || !controller.hasClients) return;
    final offset = controller.offset.round();
    final horizontal = _horizontalController;
    final across = horizontal != null && horizontal.hasClients ? horizontal.offset.round() : 0;
    if (offset == _reportedScrollOffset && across == _reportedHorizontalOffset) return;
    _reportedScrollOffset = offset;
    _reportedHorizontalOffset = across;
    widget.sendEvent(state, WireChannel.scrollScroll, VEvent()..x = across..y = offset);
  }

  @override
  void dispose() {
    unregisterTestTree(_testTreeKey, _testTreeHandle);
    _horizontalController?.dispose();
    _verticalController?.dispose();
    _focusNode.dispose();
    rowWidth.dispose();
    ownerDrawShift.dispose();
    super.dispose();
  }
}

/// What a kept row was built from: the item by identity, the rest by value.
class _RowKey {
  const _RowKey(this.item, this.level, this.epoch, this.selected, this.nextSelected, this.treeFocused);

  final VTreeItem item;
  final int level;
  final int epoch;
  final bool selected;
  final bool nextSelected;
  final bool treeFocused;

  @override
  bool operator ==(Object other) =>
      other is _RowKey &&
      identical(other.item, item) &&
      other.level == level &&
      other.epoch == epoch &&
      other.selected == selected &&
      other.nextSelected == nextSelected &&
      other.treeFocused == treeFocused;

  @override
  int get hashCode => Object.hash(identityHashCode(item), level, epoch, selected, nextSelected, treeFocused);
}

class TreeItemSwtWrapper extends StatelessWidget {
  final VTreeItem treeItem;
  final int level;
  final bool isCheckMode;
  final TreeSwt parentTree;
  final VTree parentTreeValue;
  final TreeImpl? treeImpl;
  final VFont? treeFont;
  final bool renderChildItems;

  const TreeItemSwtWrapper({
    Key? key,
    required this.treeItem,
    required this.level,
    required this.isCheckMode,
    required this.parentTree,
    required this.parentTreeValue,
    this.treeImpl,
    this.treeFont,
    this.renderChildItems = true,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return TreeItemContextProvider(
      level: level,
      isCheckMode: isCheckMode,
      parentTree: parentTree,
      parentTreeValue: parentTreeValue,
      treeImpl: treeImpl,
      treeFont: treeFont,
      renderChildItems: renderChildItems,
      child: TreeItemSwt(
        value: treeItem,
        key: ValueKey('tree_item_${treeItem.id}'),
      ),
    );
  }
}

class TreeItemContext {
  final int level;
  final bool isCheckMode;
  final TreeSwt parentTree;
  final VTree parentTreeValue;
  final TreeImpl? treeImpl;
  final VFont? treeFont;
  final List<VTreeItem>? selection;
  final bool renderChildItems;
  final bool treeFocused;

  TreeItemContext({
    required this.level,
    required this.isCheckMode,
    required this.parentTree,
    required this.parentTreeValue,
    this.treeImpl,
    this.treeFont,
    this.selection,
    this.renderChildItems = true,
    this.treeFocused = false,
  });

  static TreeItemContext? of(BuildContext context) {
    final provider = context
        .dependOnInheritedWidgetOfExactType<TreeItemContextProvider>();
    return provider?.context;
  }
}

class TreeItemContextProvider extends InheritedWidget {
  final TreeItemContext context;

  TreeItemContextProvider({
    Key? key,
    required int level,
    required bool isCheckMode,
    required TreeSwt parentTree,
    required VTree parentTreeValue,
    TreeImpl? treeImpl,
    VFont? treeFont,
    bool renderChildItems = true,
    required Widget child,
  }) : context = TreeItemContext(
         level: level,
         isCheckMode: isCheckMode,
         parentTree: parentTree,
         parentTreeValue: parentTreeValue,
         treeImpl: treeImpl,
         treeFont: treeFont,
         selection: treeImpl?.state.selection,
         renderChildItems: renderChildItems,
         treeFocused: treeImpl?.hasFocus ?? false,
       ),
       super(key: key, child: child);

  @override
  bool updateShouldNotify(TreeItemContextProvider oldWidget) {
    final oldSelection = oldWidget.context.selection ?? [];
    final newSelection = context.selection ?? [];
    final selectionChanged =
        oldSelection.length != newSelection.length ||
        oldSelection.any(
          (item) => !newSelection.any((newItem) => newItem.id == item.id),
        ) ||
        newSelection.any(
          (item) => !oldSelection.any((oldItem) => oldItem.id == item.id),
        );

    return context.level != oldWidget.context.level ||
        context.isCheckMode != oldWidget.context.isCheckMode ||
        selectionChanged ||
        context.treeFocused != oldWidget.context.treeFocused;
  }
}

class TreeItemSearchResult {
  final bool found;
  final int index;
  final int level;

  TreeItemSearchResult({
    required this.found,
    required this.index,
    required this.level,
  });
}

class TreeHasMultiColumnProvider extends InheritedWidget {
  final bool hasMultiColumn;

  const TreeHasMultiColumnProvider({
    super.key,
    required this.hasMultiColumn,
    required super.child,
  });

  static bool of(BuildContext context) {
    final provider = context
        .dependOnInheritedWidgetOfExactType<TreeHasMultiColumnProvider>();
    return provider?.hasMultiColumn ?? false;
  }

  @override
  bool updateShouldNotify(TreeHasMultiColumnProvider oldWidget) {
    return hasMultiColumn != oldWidget.hasMultiColumn;
  }
}

class TreeEffectiveColumnWidthsProvider extends InheritedWidget {
  final List<double>? effectiveWidths;

  const TreeEffectiveColumnWidthsProvider({
    super.key,
    required this.effectiveWidths,
    required super.child,
  });

  static List<double>? of(BuildContext context) {
    final provider = context
        .dependOnInheritedWidgetOfExactType<
          TreeEffectiveColumnWidthsProvider
        >();
    return provider?.effectiveWidths;
  }

  @override
  bool updateShouldNotify(TreeEffectiveColumnWidthsProvider oldWidget) {
    if (effectiveWidths == null && oldWidget.effectiveWidths == null) {
      return false;
    }
    if (effectiveWidths == null || oldWidget.effectiveWidths == null) {
      return true;
    }
    if (effectiveWidths!.length != oldWidget.effectiveWidths!.length) {
      return true;
    }
    for (int i = 0; i < effectiveWidths!.length; i++) {
      if (effectiveWidths![i] != oldWidget.effectiveWidths![i]) return true;
    }
    return false;
  }
}

class TreeLinesVisibleProvider extends InheritedWidget {
  final bool linesVisible;

  const TreeLinesVisibleProvider({
    super.key,
    required this.linesVisible,
    required super.child,
  });

  static bool of(BuildContext context) {
    final provider = context
        .dependOnInheritedWidgetOfExactType<TreeLinesVisibleProvider>();
    return provider?.linesVisible ?? false;
  }

  @override
  bool updateShouldNotify(TreeLinesVisibleProvider oldWidget) {
    return linesVisible != oldWidget.linesVisible;
  }
}

class TreeColumnIsLastProvider extends InheritedWidget {
  final bool isLastColumn;

  const TreeColumnIsLastProvider({
    super.key,
    required this.isLastColumn,
    required super.child,
  });

  static bool of(BuildContext context) {
    final provider = context
        .dependOnInheritedWidgetOfExactType<TreeColumnIsLastProvider>();
    return provider?.isLastColumn ?? false;
  }

  @override
  bool updateShouldNotify(TreeColumnIsLastProvider oldWidget) {
    return isLastColumn != oldWidget.isLastColumn;
  }
}

/// What the Tree decides about one header cell: the sort indicator it shows and the colour of its text.
class TreeHeaderCellProvider extends InheritedWidget {
  final int sortDirection;
  final VColor? foreground;

  /// The display position a header cell dragged to a global position is dropped at.
  final int Function(Offset globalPosition)? dropIndexAt;

  const TreeHeaderCellProvider({
    super.key,
    required this.sortDirection,
    required this.foreground,
    this.dropIndexAt,
    required super.child,
  });

  static TreeHeaderCellProvider? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TreeHeaderCellProvider>();

  @override
  bool updateShouldNotify(TreeHeaderCellProvider oldWidget) =>
      sortDirection != oldWidget.sortDirection || foreground != oldWidget.foreground;
}

/// A cell [width] wide, as a tree column lays it out. Its [child] is laid out at least
/// [minContentWidth] plus room for a label wide and clipped to the cell, so a column narrower than
/// what it holds clips it, as natively, instead of overflowing into the next one.
class TreeCellBox extends StatelessWidget {
  const TreeCellBox({
    super.key,
    required this.width,
    this.minContentWidth = 0.0,
    required this.child,
  });

  /// What a cell's label needs past its fixed content: padding, divider gap, an image, a sort arrow.
  static const double labelRoom = 64.0;

  final double width;
  final double minContentWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final needed = minContentWidth + labelRoom;
    final layoutWidth = width < needed ? needed : width;
    return SizedBox(
      width: width,
      child: ClipRect(
        clipBehavior: layoutWidth > width ? Clip.hardEdge : Clip.none,
        child: OverflowBox(
          alignment: AlignmentDirectional.centerStart,
          fit: OverflowBoxFit.deferToChild,
          minWidth: layoutWidth,
          maxWidth: layoutWidth,
          child: child,
        ),
      ),
    );
  }
}

/// A Tree's row, laid out at the width the Tree gives its rows ([TreeImpl.rowWidth]), or at
/// [fallback] while it gives none, or at the width the row is offered when both are null: what a
/// SizedBox of that width does, with the width read when the row is laid out. A new width lays the
/// rows out again without building them again.
class TreeRowWidth extends SingleChildRenderObjectWidget {
  const TreeRowWidth({super.key, required this.width, this.fallback, super.child});

  final ValueListenable<double?>? width;
  final double? fallback;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTreeRowWidth(width, fallback);

  @override
  void updateRenderObject(BuildContext context, _RenderTreeRowWidth renderObject) {
    renderObject
      ..width = width
      ..fallback = fallback;
  }
}

class _RenderTreeRowWidth extends RenderProxyBox {
  _RenderTreeRowWidth(this._width, this._fallback);

  ValueListenable<double?>? _width;
  double? _fallback;

  set width(ValueListenable<double?>? value) {
    if (identical(value, _width)) return;
    if (attached) _width?.removeListener(markNeedsLayout);
    _width = value;
    if (attached) _width?.addListener(markNeedsLayout);
    markNeedsLayout();
  }

  set fallback(double? value) {
    if (value == _fallback) return;
    _fallback = value;
    markNeedsLayout();
  }

  BoxConstraints _tight(BoxConstraints constraints) =>
      BoxConstraints.tightFor(width: _width?.value ?? _fallback ?? double.infinity).enforce(constraints);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _width?.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _width?.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  void performLayout() {
    final inner = _tight(constraints);
    final child = this.child;
    if (child == null) {
      size = inner.constrain(Size.zero);
      return;
    }
    child.layout(inner, parentUsesSize: true);
    size = child.size;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final inner = _tight(constraints);
    return child?.getDryLayout(inner) ?? inner.constrain(Size.zero);
  }
}

/// Paints [child] moved sideways by [shift], read when it paints: an owner-drawn row's painting,
/// which Java draws from a whole unit near the row's left edge ([TreeImpl.ownerDrawShift]). A new
/// shift paints it again without building or laying it out.
class TreeOwnerDrawShift extends SingleChildRenderObjectWidget {
  const TreeOwnerDrawShift({super.key, required this.shift, super.child});

  final ValueListenable<double>? shift;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTreeOwnerDrawShift(shift);

  @override
  void updateRenderObject(BuildContext context, _RenderTreeOwnerDrawShift renderObject) {
    renderObject.shift = shift;
  }
}

class _RenderTreeOwnerDrawShift extends RenderProxyBox {
  _RenderTreeOwnerDrawShift(this._shift);

  ValueListenable<double>? _shift;

  set shift(ValueListenable<double>? value) {
    if (identical(value, _shift)) return;
    if (attached) _shift?.removeListener(markNeedsPaint);
    _shift = value;
    if (attached) _shift?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  double get _dx => _shift?.value ?? 0;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _shift?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _shift?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child != null) context.paintChild(child, offset.translate(_dx, 0));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    return result.addWithPaintOffset(
      offset: Offset(_dx, 0),
      position: position,
      hitTest: (result, transformed) => child.hitTest(result, position: transformed),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.translate(_dx, 0.0);
  }
}
