import 'utils/test_anchors.dart';
import '../gen/color.dart';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import '../impl/composite_evolve.dart';
import '../comm/comm.dart';
import '../styles.dart';
import '../gen/event.dart';
import '../gen/swt.dart';
import '../gen/table.dart';
import '../gen/tableitem.dart';
import 'tableitem_evolve.dart';
import 'color_utils.dart';
import '../gen/tablecolumn.dart';
import '../gen/tableeditor.dart';
import '../gen/droptarget.dart';
import '../gen/font.dart';
import 'utils/column_order.dart';
import 'utils/column_tooltip.dart';
import 'utils/text_utils.dart';
import 'utils/widget_utils.dart';
import 'utils/font_utils.dart';
import 'utils/image_utils.dart';
import 'utils/dnd_utils.dart';
import 'utils/item_list_children.dart';
import '../gen/image.dart';
import '../theme/theme_extensions/table_theme_extension.dart';
import '../theme/theme_settings/table_theme_settings.dart';
import '../gen/widgets.dart';
import '../gen/rectangle.dart';
import 'utils/double_tap_detector.dart';
import 'owner_draw_overlay.dart';
import 'utils/timed_layout_builder.dart';
import 'utils/cached_text.dart';
import 'utils/text_utils.dart';
import 'utils/size_probe.dart';


class _RowWindow {
  const _RowWindow(this.start, this.end);

  final int start;
  final int end;
}

class TableImpl<T extends TableSwt, V extends VTable>
    extends CompositeImpl<T, V> {
  @override
  bool get keepsWheel => true;

  int _selectedRowIndex = -1;

  // Cached layout values updated each build, used by Flutter→Java listeners
  double? _cachedRowHeight;
  double? _cachedHeaderOffset;
  Map<int, TableColumnWidth>? _cachedColumnWidths;
  TextStyle? _cachedRowTextStyle;

  /// [columnCellPadding] by column, kept across builds until a delivery may have changed a row, a
  /// row's owner-draw overlay starts or stops painting its images, or the row count, the column
  /// widths, the row style or the theme's padding change.
  final Map<int, EdgeInsets> _columnCellPaddings = {};
  Object? _paddingInputs;
  List<double?>? _paddingWidths;
  bool _rowsChanged = false;
  bool _overlayRebuildPending = false;
  final ScrollController _verticalScrollController = ScrollController();

  /// Scrolls header and rows together when an H_SCROLL table's columns are wider than it.
  final ScrollController _horizontalScrollController = ScrollController();

  final DoubleTapDetector _rowTapDetector = DoubleTapDetector();

  /// The second click of a double click on a header is the column's DefaultSelection, as on Win32
  /// and GTK; the first is its Selection.
  final DoubleTapDetector _headerTapDetector = DoubleTapDetector();
  int _lastRowTapCount = 1;

  int _requestedRowEnd = 0;

  /// The top row Java and the client last agreed on: what Java asked for, or what the client told
  /// it after a scroll. A [VTable.topIndex] that differs is a request to scroll.
  int? _agreedTopIndex;
  bool _topReportScheduled = false;

  /// Width the dragged column had when its resize started; the drag applies a
  /// delta to this instead of to the live width, so rounding can't accumulate.
  double? _resizeStartWidth;

  final Set<int> _userResizedColumns = {};

  final GlobalKey _headerKey = GlobalKey(debugLabel: 'table header');

  /// Where the header drag of a moveable column has got to.
  Offset? _columnDragPosition;

  /// Consecutive-click count of the most recent row tap (1, 2 or 3), as SWT
  /// numbers the clicks of a multi-click on MouseDown. JFace's ColumnViewer
  /// skips its cell-editor activation when MouseDown reports count == 2, so a
  /// double-click activates a cell editor once — through MouseDoubleClick. A
  /// cell that reports every down as count 1 defeats that guard and activates
  /// the editor twice, which opens two dialogs for one double-click.
  int get lastRowTapCount => _lastRowTapCount;

  int registerRowTap(int rowIndex, [Duration? at]) =>
      _lastRowTapCount = _rowTapDetector.registerTap(key: rowIndex, at: at);

  // Each cell has its own GestureDetector that sends MouseDown; suppress both
  // the ControlImpl.wrap() Listener and wrapCompositeInteractionChrome to
  // avoid a second event with different coordinates.
  @override
  bool get forwardsControlMouseDown => false;

  /// The press a row's cell or the header took, which [wrap] leaves to them.
  PointerEvent? _partPress;

  /// Called by a cell or the header as a press reaches it, ahead of [wrap]'s listener.
  void takePress(PointerDownEvent event) => _partPress = event.original ?? event;

  /// A press on the table's own area, past the last column or below the last row, is the Table's
  /// MouseDown, sent as any control's is.
  @override
  bool forwardsMouseDownOf(PointerDownEvent event) =>
      !identical(_partPress, event.original ?? event);

  @override
  bool get wrapsWholeWidgetForDnd => false;

  @override
  void initState() {
    super.initState();
    OwnerDrawnRowOverlay.addShownListener(_overlayShownChanged);
    _verticalScrollController.addListener(_verticalScrolled);
    _verticalScrollController.addListener(_reportUserScroll);
    _horizontalScrollController.addListener(_reportScrollOffset);
    // Editors are laid over the table, not in the rows, so they are placed again as the columns move.
    _horizontalScrollController.addListener(() {
      if (state.editors?.isNotEmpty ?? false) setState(() {});
    });
    if (state.topIndex != null) _scrollToTopIndexAfterLayout();
  }

  /// Returns the VTableItem id at the given viewport coordinates, or null.
  Object? findItemIdAtPosition(double x, double y) {
    final rowHeight = _cachedRowHeight;
    if (rowHeight == null || rowHeight <= 0) return null;
    final headerOffset = _cachedHeaderOffset ?? 0.0;
    final bodyY = y - headerOffset;
    if (bodyY < 0) return null;
    final itemIndex = ((bodyY + verticalScrollOffset) / rowHeight).floor();
    final items = getItems();
    if (itemIndex < 0 || itemIndex >= items.length) return null;
    return items[itemIndex].id;
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    final items = state.items;
    final columns = state.columns;
    final editors = state.editors;
    final ownerDrawItemHeight = state.ownerDrawItemHeight;
    super.didUpdateWidget(oldWidget);
    // Use new data from Java if present; fall back to preserved ones only when
    // the serializer omitted the field (null) due to an unrelated dirty() flush.
    state.items = state.items ?? items;
    state.columns = state.columns ?? columns;
    state.editors = state.editors ?? editors;
    // The owner-draw row height (VTable.ownerDrawItemHeight) is a dirty-gated computed property, so
    // a later full push omits it; keep the last value or the rows snap back to one font line.
    state.ownerDrawItemHeight = state.ownerDrawItemHeight ?? ownerDrawItemHeight;
  }

  @override
  void setValue(V value) {
    final change = lastChange;
    if (change == null || change.ofHeld || change.touches(WireKey.k_Table_items)) {
      _rowsChanged = true;
    }
    super.setValue(value);
    if (lastChange?.touches(WireKey.k_Table_topIndex) ?? true) _scrollToTopIndexAfterLayout();
  }

  /// How far the rows are scrolled.
  double get verticalScrollOffset => _verticalScrollController.scrolledBy;

  /// How far header and rows are scrolled sideways; 0 when the columns fit.
  double get horizontalScrollOffset =>
      _horizontalScrollController.hasClients ? _horizontalScrollController.offset : 0;

  int _reportedScrollOffset = 0;
  int _reportedHorizontalOffset = 0;
  bool _scrollingToTopIndex = false;

  void _reportUserScroll() => _reportScrollOffset(byUser: !_scrollingToTopIndex);

  /// Java keeps how far the rows are scrolled: the row at the top, a row's bounds and API scrolling
  /// are computed from it. A scroll the user made carries the detail Java's vertical ScrollBar
  /// Selection reports: [SWT.PAGE_UP] or [SWT.PAGE_DOWN], as Win32 names a wheel notch. A thumb drag
  /// is reported the same way. Any other scroll carries [SWT.NONE].
  ///
  /// The sideways scroll goes with it, as x: a cell's bounds are in the table's client area.
  void _reportScrollOffset({bool byUser = false}) {
    if (!_verticalScrollController.hasClients) return;
    final offset = _verticalScrollController.offset.round();
    final across = horizontalScrollOffset.round();
    if (offset == _reportedScrollOffset && across == _reportedHorizontalOffset) return;
    final previous = _reportedScrollOffset;
    _reportedScrollOffset = offset;
    _reportedHorizontalOffset = across;
    widget.sendEvent(state, WireChannel.scrollScroll, VEvent()
      ..x = across
      ..y = offset
      ..detail = !byUser ? SWT.NONE : (offset < previous ? SWT.PAGE_UP : SWT.PAGE_DOWN));
  }

  /// Brings the row Java asked for to the top, once the rows are laid out. Flutter clamps the distance
  /// at the end of the rows, as a native table does; a table already showing that row at the top does
  /// not move.
  void _scrollToTopIndexAfterLayout() {
    final target = state.topIndex;
    if (target == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_verticalScrollController.hasClients) return;
      final rowHeight = _cachedRowHeight;
      if (rowHeight == null || rowHeight <= 0) return;
      final position = _verticalScrollController.position;
      if ((position.pixels / rowHeight).floor() == target) return;
      _scrollingToTopIndex = true;
      try {
        _verticalScrollController.jumpTo(
          (target * rowHeight).clamp(position.minScrollExtent, position.maxScrollExtent),
        );
      } finally {
        _scrollingToTopIndex = false;
      }
    });
  }

  @override
  void extraSetState() {
    super.extraSetState();
    final selection = state.selection;
    if (selection != null && selection.isNotEmpty) {
      _selectedRowIndex = selection.first;
    } else {
      _selectedRowIndex = -1;
    }
  }

  @override
  Widget build(BuildContext context) {
    // A rebuild can remount the scroll view (a refresh that empties the table first), and the new
    // position starts at the top without notifying the controller; Java is told where it landed.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reportScrollOffset();
    });
    final widgetTheme = Theme.of(context)
        .extension<TableThemeExtension>()!
        .forRows(compact: state.compactRows ?? false);
    final columns = getColumns();
    final items = getItems();
    final showHeader = state.headerVisible ?? false;
    final showLines = state.linesVisible ?? false;
    final columnWidths = calculateColumnWidths(context, columns, widgetTheme);

    _cachedColumnWidths = columnWidths;
    final rowTextStyle = getTextStyle(
      context: context,
      font: state.font,
      // The Table's own colour when the application set one, else the theme's row colour.
      textColor: getForegroundColor(
        foreground: state.foreground,
        defaultColor: widgetTheme.rowTextColor,
        context: context,
        minContrast: widgetTheme.minTextContrast,
      ),
      baseTextStyle: widgetTheme.rowTextStyle,
    );
    _cachedRowTextStyle = rowTextStyle;
    final paddingInputs = (
      items.length,
      rowTextStyle,
      widgetTheme.cellPadding,
      hasStyle(SWT.CHECK),
    );
    final paddingWidths = [
      for (final w in columnWidths?.values ?? const <TableColumnWidth>[])
        w is FixedColumnWidth ? w.value : null
    ];
    if (_rowsChanged ||
        paddingInputs != _paddingInputs ||
        !listEquals(paddingWidths, _paddingWidths)) {
      _columnCellPaddings.clear();
      _paddingInputs = paddingInputs;
      _paddingWidths = paddingWidths;
      _rowsChanged = false;
    }
    // An owner-drawing Table (CDT's project-template chooser) paints a bold title + description —
    // two lines — into each row and asks for that height in SWT.MeasureItem; it travels as
    // ownerDrawItemHeight. A row sized to the font alone clips it, so take the taller of the two.
    _cachedRowHeight = math.max(
        calculateRowHeight(rowTextStyle, widgetTheme),
        (state.ownerDrawItemHeight ?? 0).toDouble());
    double headerOff = frameBorderWidth(widgetTheme);
    if (showHeader) {
      final headerTextStyle = getTextStyle(
        context: context,
        font: state.font,
        textColor: getTableHeaderTextColor(context, state,widgetTheme),
        baseTextStyle: widgetTheme.headerTextStyle,
      );
      headerOff += calculateHeaderHeight(headerTextStyle, widgetTheme) + widgetTheme.headerBorderWidth;
    }
    _cachedHeaderOffset = headerOff;

    final editorOverlays = _buildEditorOverlays(context, columns, widgetTheme, columnWidths);

    final totalRows = rowCount(items);
    final body = buildBody(context, items, columns, showLines, widgetTheme, columnWidths);
    final naturalBodyHeight = totalRows * _cachedRowHeight!;

    final tableContent = wrapTableForDrop(
      Stack(
        children: [
          Container(
            decoration: buildBorder(widgetTheme),
            child: TimedLayoutBuilder(
              builder: (context, constraints) {
                final bounded = constraints.maxHeight.isFinite;
                final across = horizontalExtent(columns, columnWidths, constraints.maxWidth);
                final header = showHeader
                    ? buildHeader(context, columns, showLines, widgetTheme, columnWidths)
                    : null;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: bounded ? MainAxisSize.max : MainAxisSize.min,
                  children: <Widget>[
                    if (header != null)
                      across == null ? header : _scrolledAcross(header, across),
                    bounded
                        ? Expanded(child: across == null ? body : _scrollableAcross(context, body, across))
                        : SizedBox(
                            height: naturalBodyHeight,
                            child: across == null ? body : _scrollableAcross(context, body, across)),
                  ],
                );
              },
            ),
          ),
        ],
      ),
      totalRows,
    );

    // Inside the wrap, so the Table reports what its children pass on (a TableCursor's wheel), as
    // natively.
    final childControls = buildChildControlLayer(
      state,
      (state.editors ?? const <VTableEditor>[]).map((e) => e.editor),
    );
    // Tab stops on the Table (VControl.tabStop), and Tab from a control placed in it (a TableCursor)
    // reaches it, as natively.
    final focusable = wrapSurfaceFocus(tableContent, tabStop: state.tabStop ?? false);
    final wrappedTable = super.wrap(childControls == null
        ? focusable
        : Stack(children: [focusable, childControls]), ownLayer: false);

    return inOwnLayer(Stack(
      children: [
        wrappedTable,
        ...editorOverlays,
      ],
    ));
  }

  @override
  void dispose() {
    OwnerDrawnRowOverlay.removeShownListener(_overlayShownChanged);
    _verticalScrollController.dispose();
    _horizontalScrollController.dispose();
    super.dispose();
  }

  /// How wide an H_SCROLL table's columns lay out: the widths Java set, scrolled when wider than
  /// [viewportWidth], else the viewport. The rows stay in the sideways viewport whether or not the
  /// columns overflow, so crossing that width keeps their vertical position, as Tree does. Null
  /// when the table cannot scroll sideways.
  double? horizontalExtent(
    List<VTableColumn> columns,
    Map<int, TableColumnWidth>? columnWidths,
    double viewportWidth,
  ) {
    if (columns.isEmpty || !StyleBits(state.style).has(SWT.H_SCROLL)) return null;
    if (!viewportWidth.isFinite) return null;
    final total = calculateTotalWidth(columns, columnWidths);
    if (total == null) return null;
    return math.max(total, viewportWidth);
  }

  /// The header moved by the rows' sideways scroll, so each title stays over its column.
  Widget _scrolledAcross(Widget header, double across) => ClipRect(
        child: AnimatedBuilder(
          animation: _horizontalScrollController,
          builder: (context, child) =>
              Transform.translate(offset: Offset(-horizontalScrollOffset, 0), child: child),
          child: OverflowBox(
            alignment: Alignment.topLeft,
            fit: OverflowBoxFit.deferToChild,
            minWidth: across,
            maxWidth: across,
            child: header,
          ),
        ),
      );

  /// The rows in a sideways viewport [across] wide. The vertical bar stays on the table's right
  /// edge: it sits outside the horizontal viewport, so it listens one scrollable deep.
  Widget _scrollableAcross(BuildContext context, Widget rows, double across) => Scrollbar(
        controller: _verticalScrollController,
        thumbVisibility: true,
        notificationPredicate: (notification) =>
            notification.metrics.axis == Axis.vertical && notification.depth == 1,
        child: Scrollbar(
          controller: _horizontalScrollController,
          thumbVisibility: true,
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
            // A resize clamps the offset without notifying the controller; Java is told it.
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: (notification) {
                if (notification.metrics.axis == Axis.horizontal) _reportScrollOffset();
                return false;
              },
              child: SingleChildScrollView(
                controller: _horizontalScrollController,
                scrollDirection: Axis.horizontal,
                child: SizedBox(width: across, child: rows),
              ),
            ),
          ),
        ),
      );

  Widget buildHeader(
    BuildContext context,
    List<VTableColumn> columns,
    bool showLines,
    TableThemeExtension theme,
    Map<int, TableColumnWidth>? columnWidths,
  ) {
    final backgroundColor = getTableHeaderBackgroundColor(state, theme);
    final textColor = getTableHeaderTextColor(context, state,theme);
    final textStyle = getTextStyle(
      context: context,
      font: state.font,
      textColor: textColor,
      baseTextStyle: theme.headerTextStyle,
    );
    final headerHeight = calculateHeaderHeight(textStyle, theme);
    return SizeProbe.wrap('header', Listener(
        onPointerDown: takePress,
        child: Container(
          color: backgroundColor,
          height: headerHeight,
          child: Stack(
            children: [
              _buildHeaderTable(columns, columnWidths, showLines, textStyle, theme),
              ..._buildColumnResizeHandles(
                  columns, columnWidths, headerHeight, theme),
            ],
          ),
        ),
      ));
  }

  /// Native SWT has no sash widget on a column boundary: the header itself
  /// switches to the resize cursor a few pixels either side of the boundary and
  /// drags it. These transparent strips reproduce that hit region, so they must
  /// straddle the boundary rather than sit inside one header cell -- a cell is
  /// clipped, and a grip inside it would only respond from its own side.
  List<Widget> _buildColumnResizeHandles(
    List<VTableColumn> columns,
    Map<int, TableColumnWidth>? columnWidths,
    double headerHeight,
    TableThemeExtension theme,
  ) {
    if (columns.isEmpty || columnWidths == null) return const [];
    final grip = theme.columnResizeHandleWidth * 2;
    final handles = <Widget>[];
    double boundary = 0.0;
    for (final i in displayOrder) {
      final width = columnWidths[i];
      if (width is! FixedColumnWidth) return const [];
      boundary += width.value;
      // SWT's TableColumn.resizable defaults to true.
      if (columns[i].resizable == false) continue;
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
                _startColumnResize(columns[i], width.value),
            onHorizontalDragUpdate: (details) =>
                _updateColumnResize(columns[i], details.delta.dx),
            onHorizontalDragEnd: (_) => _resizeStartWidth = null,
            onHorizontalDragCancel: () => _resizeStartWidth = null,
          ),
        ),
      ));
    }
    return handles;
  }

  void _startColumnResize(VTableColumn column, double renderedWidth) {
    // A column with no width of its own is sized to content; the width the user
    // grabbed is that rendered width, and dragging it makes it explicit.
    _resizeStartWidth = (column.width ?? renderedWidth.round()).toDouble();
  }

  void _updateColumnResize(VTableColumn column, double deltaX) {
    final start = _resizeStartWidth;
    if (start == null) return;
    final next = (start + deltaX).clamp(0.0, double.infinity);
    _resizeStartWidth = next;
    if (next.round() == column.width) return;
    setState(() {
      _userResizedColumns.add(column.id);
      column.width = next.round();
    });
    // Native SWT resizes the column live and fires Resize on every change, and
    // JFace layouts relayout from it; a single event on drag end would leave
    // them stale for the whole drag.
    final e = VEvent()..width = column.width;
    TableColumnSwt<VTableColumn>(value: column).sendControlResize(column, e);
  }

  Widget _buildHeaderTable(
    List<VTableColumn> columns,
    Map<int, TableColumnWidth>? columnWidths,
    bool showLines,
    TextStyle textStyle,
    TableThemeExtension theme,
  ) {
    return Table(
      key: _headerKey,
      columnWidths: inDisplayOrder(columnWidths),
      border: buildHeaderBorder(showLines, theme),
      children: <TableRow>[
        TableRow(
          children: [
            for (final index in displayOrder)
              buildHeaderCell(columns[index], textStyle, theme, index),
            const SizedBox.shrink(),
          ],
        ),
      ],
    );
  }

  Widget buildHeaderCell(
    VTableColumn column,
    TextStyle textStyle,
    TableThemeExtension theme,
    int columnIndex,
  ) {
    final hasCheckStyle = hasStyle(SWT.CHECK);
    final showCheckboxSpace = hasCheckStyle && columnIndex == 0;
    final headerHeight = calculateHeaderHeight(textStyle, theme);

    final headerText = stripAccelerators(column.text);
    final bool sorted = state.sortColumn != null && state.sortColumn!.id == column.id;
    final int sortDirection = sorted ? (state.sortDirection ?? SWT.NONE) : SWT.NONE;
    final double? columnWidth = _columnWidthAt(columnIndex);
    final EdgeInsets headerPadding = columnWidth == null
        ? theme.headerPadding
        : fitCellPadding(
            theme.headerPadding,
            available: columnWidth -
                (showCheckboxSpace ? checkboxCellWidth(theme) : 0.0),
            contentWidth: measureTableText(headerText, textStyle),
          );

    Widget cell = SizedBox(
      height: headerHeight,
      child: Container(
        padding: headerPadding,
        alignment: Alignment.centerLeft,
        child: Row(
          children: [
            if (showCheckboxSpace)
              SizedBox(width: checkboxCellWidth(theme)),
            if (column.image != null)
              FutureBuilder<Widget?>(
                future: ImageUtils.buildVImageAsync(
                  column.image!,
                  enabled: true,
                  useBinaryImage: true,
                  renderAsIcon: true,
                ),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.done &&
                      snapshot.data != null) {
                    return snapshot.data!;
                  }
                  return const SizedBox.shrink();
                },
              ),
            Expanded(
              child: ColorCachedText(
                headerText,
                style: textStyle,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (sortDirection == SWT.UP || sortDirection == SWT.DOWN)
              Icon(
                sortDirection == SWT.UP ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                size: (textStyle.fontSize ?? 12) + 2,
                color: textStyle.color,
              ),
          ],
        ),
      ),
    );
    cell = withColumnToolTip(column.toolTipText, cell);
    final moveable = column.moveable ?? false;
    return tagSemantics(column, GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        final header = TableColumnSwt<VTableColumn>(value: column);
        if (_headerTapDetector.registerTap(key: column.id) == 2) {
          header.sendSelectionDefaultSelection(column, null);
        } else {
          header.sendSelectionSelection(column, null);
        }
      },
      // A native header drag reorders the columns where it is dropped; Java applies the order and
      // sends SWT.Move to the columns whose place changed.
      onHorizontalDragStart:
          moveable ? (details) => _columnDragPosition = details.globalPosition : null,
      onHorizontalDragUpdate:
          moveable ? (details) => _columnDragPosition = details.globalPosition : null,
      onHorizontalDragEnd: moveable
          ? (_) {
              final position = _columnDragPosition;
              _columnDragPosition = null;
              if (position == null) return;
              TableColumnSwt<VTableColumn>(value: column).sendControlMove(
                column,
                VEvent()..index = headerDropIndexAt(position),
              );
            }
          : null,
      onHorizontalDragCancel: moveable ? () => _columnDragPosition = null : null,
      onSecondaryTapDown: (details) {
        withholdContextMenu(details.globalPosition, pointer: _partPress!.pointer);
        final e = VEvent();
        e.x = _computeHeaderCellCenterX(columnIndex);
        e.y = ((_cachedHeaderOffset ?? 20.0) / 2).round();
        widget.sendMenuDetectMenuDetect(state, e);
      },
      child: ClipRect(child: cell),
    ));
  }

  double? _columnWidthAt(int index) {
    final width = _cachedColumnWidths?[index];
    return width is FixedColumnWidth ? width.value : null;
  }

  int _computeHeaderCellCenterX(int columnIndex) {
    double x = 0.0;
    if (_cachedColumnWidths != null) {
      x = columnLefts(fixedColumnWidths(getColumns().length), displayOrder)[columnIndex];
      final colW = _cachedColumnWidths![columnIndex];
      if (colW is FixedColumnWidth) x += colW.value / 2;
    } else {
      final columns = state.columns ?? [];
      for (int i = 0; i < columnIndex && i < columns.length; i++) {
        x += columns[i].width?.toDouble() ?? 100.0;
      }
      final colWidth = columnIndex < columns.length
          ? (columns[columnIndex].width?.toDouble() ?? 100.0)
          : 100.0;
      x += colWidth / 2;
    }
    return x.round();
  }

  Widget buildBody(
    BuildContext context,
    List<VTableItem> items,
    List<VTableColumn> columns,
    bool showLines,
    TableThemeExtension theme,
    Map<int, TableColumnWidth>? columnWidths,
  ) {
    final backgroundColor = getTableBackgroundColor(state, theme);
    final rowTextStyle = getTextStyle(
      context: context,
      font: state.font,
      // The Table's own colour when the application set one, else the theme's row colour.
      textColor: getForegroundColor(
        foreground: state.foreground,
        defaultColor: theme.rowTextColor,
        context: context,
        minContrast: theme.minTextContrast,
      ),
      baseTextStyle: theme.rowTextStyle,
    );
    final totalRows = rowCount(items);
    final height = calculateHeight(totalRows, theme, context, rowTextStyle);
    final rowHeight = _cachedRowHeight ?? calculateRowHeight(rowTextStyle, theme);

    // A column-less table (SWT List-style single column) still gets a trailing
    // SizedBox.shrink() cell from buildRow, so its row has two Table columns.
    // Pin column 0 to flex and the trailing filler to zero width — otherwise the
    // unlisted filler falls back to Flutter's default FlexColumnWidth(1) and the
    // two equal-weight flex columns split the width 50/50, ellipsizing the text
    // at half the list width with an empty gap on the right.
    final trailingColumnWidths = columns.isEmpty
        ? const {0: FlexColumnWidth(), 1: FixedColumnWidth(0)}
        : inDisplayOrder(columnWidths);

    return Container(
      color: backgroundColor,
      height: height,
      child: totalRows == 0
          ? Container()
          : TimedLayoutBuilder(
              builder: (context, constraints) {
                final window = _rowWindow(constraints, rowHeight, totalRows);
                _requestRows(window.end);
                _followTopIndex(rowHeight);
                return SingleChildScrollView(
                  controller: _verticalScrollController,
                  child: Stack(
                    children: [
                      Padding(
                        // The rows outside the window are height alone, so the scrollbar spans the table.
                        padding: EdgeInsets.only(
                          top: window.start * rowHeight,
                          bottom: (totalRows - window.end) * rowHeight,
                        ),
                        child: withOwnerDrawnRows(
                          Table(
                            columnWidths: trailingColumnWidths,
                            border: buildBodyBorder(showLines, theme),
                            children: [
                              for (int i = window.start; i < window.end; i++)
                                i < items.length
                                    ? buildRow(context, i, items[i], columns.length, theme,
                                        showLines: showLines)
                                    : buildPendingRow(i, columns, rowHeight, showLines, theme),
                            ],
                          ),
                          items,
                          window,
                          rowHeight,
                          theme,
                        ),
                      ),
                      Positioned.fill(child: _dropRowLayer(rowHeight, items.length, theme)),
                    ],
                  ),
                );
              },
            ),
    );
  }

  /// Lays each owner-drawn row's overlay under the row it paints. A Table row has no widget of its
  /// own to carry one, and every row in the window is [rowHeight] tall.
  ///
  /// Under, not over: the overlay replays the row's SWT.EraseItem drawing, which is the cell
  /// background, and an app that leaves SWT.FOREGROUND set still expects SWT to draw the item's own
  /// text on top of it. Laid over the row, that background hid every cell whose text the row itself
  /// paints. The row's cells are transparent unless the item sets a background, so a row laid over
  /// the overlay hides none of it; the row's own background (selection, alternate row band) is laid
  /// under the overlay instead, or it would.
  Widget withOwnerDrawnRows(
    Widget rows,
    List<VTableItem> items,
    _RowWindow window,
    double rowHeight,
    TableThemeExtension theme,
  ) {
    final rowFill =
        _ownerDrawnRowFillOf(theme.ownerDrawnRowFillColor, theme.ownerDrawnRowHoverFillColor);
    bool selected(int i) => i == _selectedRowIndex || isItemSelected(items[i]);
    final overlays = <Widget>[
      for (int i = window.start; i < window.end && i < items.length; i++)
        if (items[i].paintedTexts != null)
          Positioned(
            key: ValueKey(items[i].id),
            top: (i - window.start) * rowHeight,
            left: 0,
            right: 0,
            height: rowHeight,
            child: ColoredBox(
              color: rowBackgroundColor(i, items[i], theme),
              child: OwnerDrawnRowOverlay(
                itemId: items[i].id,
                clipped: getColumns().isEmpty,
                ground: Color.alphaBlend(
                    rowBackgroundColor(i, items[i], theme), getTableBackgroundColor(state, theme)),
                chosenOn: selected(i)
                    ? OwnerDrawnRowOverlay.listSelectionColor
                    : colorFromVColor(items[i].background ?? state.background,
                        defaultColor: Colors.white),
                background: colorOrNull(items[i].background ?? state.background),
                minContrast: theme.minTextContrast,
                rowFill: rowFill,
                selected: selected(i),
              ),
            ),
          ),
    ];
    // Always a Stack, so the rows are not remounted when the first overlay arrives.
    return Stack(children: [...overlays, rows]);
  }

  OwnerDrawnRowFill? _ownerDrawnRowFill;

  /// One per Table and theme colours: it keeps which fills are the rows' own and hover fills across
  /// all of them.
  OwnerDrawnRowFill? _ownerDrawnRowFillOf(Color? color, Color? hover) {
    if (color == null) return _ownerDrawnRowFill = null;
    final current = _ownerDrawnRowFill;
    return current != null && current.color == color && current.hoverColor == hover
        ? current
        : _ownerDrawnRowFill = OwnerDrawnRowFill(color, hoverColor: hover);
  }

  /// Rows the table has: for a VIRTUAL table, more than the rows whose data has arrived. Falls back
  /// to the items when no count is sent.
  int rowCount(List<VTableItem> items) {
    final declared = state.itemCount ?? 0;
    return declared > items.length ? declared : items.length;
  }

  /// The row range to build; everything outside it costs height only.
  _RowWindow _rowWindow(BoxConstraints constraints, double rowHeight, int totalRows) {
    if (rowHeight <= 0) {
      return _RowWindow(0, totalRows);
    }
    final viewport =
        constraints.maxHeight.isFinite ? constraints.maxHeight : totalRows * rowHeight;
    final offset = verticalScrollOffset;
    final visibleRows = (viewport / rowHeight).ceil() + 1;
    // A VIRTUAL table asks Java for rows ahead of the viewport, half a screenful each side: enough
    // that a small scroll finds them loaded, and proportional so the window stays inside SWT's budget
    // of three times the visible rows of SetData. Any other table holds every row already, and a
    // scroll rebuilds the window in the frame that shows it, so rows out of view would only be built
    // again with every change to them.
    final overscan = StyleBits(state.style).has(SWT.VIRTUAL) ? visibleRows ~/ 2 : 0;
    final span = visibleRows + 2 * overscan;
    var start = (offset / rowHeight).floor() - overscan;
    if (start < 0) start = 0;
    var end = start + span;
    if (end > totalRows) end = totalRows;
    return _RowWindow(start, end);
  }

  /// A row whose SWT.SetData has not run yet. Its cell count must match the populated rows, or
  /// Flutter's Table asserts.
  TableRow buildPendingRow(
    int rowIndex,
    List<VTableColumn> columns,
    double rowHeight,
    bool showLines,
    TableThemeExtension theme,
  ) {
    final cellCount = columns.isNotEmpty ? columns.length : 1;
    return TableRow(
      key: ValueKey(('pending', rowIndex)),
      decoration: BoxDecoration(
        border: getTableRowBorder(false, theme, showLines: showLines),
      ),
      children: [
        for (int i = 0; i < cellCount; i++) SizedBox(height: rowHeight),
        const SizedBox.shrink(),
      ],
    );
  }

  /// Asks Java to run SWT.SetData up to [end]. Deferred past the frame: the answer is a state push,
  /// and sending mid-build would rebuild the tree being built.
  void _requestRows(int end) {
    if (end <= _requestedRowEnd) return;
    if (!StyleBits(state.style).has(SWT.VIRTUAL)) return;
    _requestedRowEnd = end;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final top = _topRow();
      if (top != null) _agreedTopIndex = top;
      widget.sendSetDataSetData(state, VEvent()..index = top ?? -1..end = end);
    });
  }

  void _verticalScrolled() {
    setState(() {});
    if (_topReportScheduled) return;
    _topReportScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _topReportScheduled = false;
      if (!mounted) return;
      final top = _topRow();
      if (top == null || top == _agreedTopIndex) return;
      // Java takes this as its top index without describing the table again, so this side's copy
      // follows too, or the next build would scroll back to the one Java set before.
      _agreedTopIndex = top;
      state.topIndex = top;
      widget.sendSetDataSetData(state, VEvent()..index = top..end = _requestedRowEnd);
    });
  }

  /// The row at the top of the viewport, or null before the table has laid out.
  int? _topRow() {
    final rowHeight = _cachedRowHeight;
    if (rowHeight == null || rowHeight <= 0 || !_verticalScrollController.hasClients) return null;
    return (_verticalScrollController.offset / rowHeight).floor();
  }

  /// Scrolls to Java's top row once it asks for one the client is not already at.
  void _followTopIndex(double rowHeight) {
    final wanted = state.topIndex ?? 0;
    if (wanted == _agreedTopIndex) return;
    _agreedTopIndex = wanted;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_verticalScrollController.hasClients) return;
      final position = _verticalScrollController.position;
      position.jumpTo((wanted * rowHeight).clamp(0.0, position.maxScrollExtent));
    });
  }

  Color rowBackgroundColor(int rowIndex, VTableItem item, TableThemeExtension theme) =>
      getTableRowBackgroundColor(
        item,
        theme,
        rowIndex == _selectedRowIndex || isItemSelected(item),
        false,
        state.enabled ?? false,
        rowIndex % 2 == 1,
      );

  TableRow buildRow(
    BuildContext context,
    int rowIndex,
    VTableItem item,
    int columnCount,
    TableThemeExtension theme, {
    bool showLines = true,
  }) {
    final isSelected = rowIndex == _selectedRowIndex || isItemSelected(item);
    // An owner-drawn row's background is laid under its overlay by withOwnerDrawnRows.
    final backgroundColor = item.paintedTexts != null
        ? Colors.transparent
        : rowBackgroundColor(rowIndex, item, theme);

    final cells = TableItemSwtWrapper(
      item: item,
      rowIndex: rowIndex,
      tableImpl: this,
      parentTable: widget,
      parentTableValue: state,
      tableFont: state.font,
      tableForeground: state.foreground,
    ).buildCells(context, theme);

    // Keyed by item, so that a scroll keeps the cells of the rows still in the window, laid-out text
    // and all, rather than handing each row position the next item's content.
    final order = displayOrder;
    final shown = order.length == cells.length ? [for (final i in order) cells[i]] : cells;
    return TableRow(
      key: ValueKey(item.id),
      decoration: BoxDecoration(
        color: backgroundColor,
        border: getTableRowBorder(isSelected, theme, showLines: showLines),
      ),
      children: [
        ...shown.map((cell) => wrapCellForRowDrag(cell, rowIndex, item)),
        const SizedBox.shrink(),
      ],
    );
  }

  /// The row a drag is over and the feedback the drop target's listener answered for it.
  final DropRowFeedback _dropRow = DropRowFeedback();

  int _rowIndexForLocalY(double y, int itemCount) {
    final rowHeight = _cachedRowHeight;
    if (rowHeight == null || rowHeight <= 0) return itemCount;
    final headerOffset = _cachedHeaderOffset ?? 0.0;
    final adjustedY = y - headerOffset;
    if (adjustedY < 0) return 0;
    // The rows scroll under the header, so a point on the body is that far further down them.
    return ((adjustedY + verticalScrollOffset) / rowHeight).floor().clamp(0, itemCount);
  }

  Widget wrapTableForDrop(Widget content, int itemCount) {
    int resolveIndex(DragTargetDetails<DndDragPayload> details) {
      final box = context.findRenderObject();
      final index = box is RenderBox
          ? _rowIndexForLocalY(box.globalToLocal(details.offset).dy, itemCount)
          : itemCount;
      _dropRow.hover(index);
      return index;
    }

    return wrapDropTarget<DndDragPayload>(
      child: content,
      state: state,
      resolveIndex: resolveIndex,
      onDrop: (_, targetIndex, __, position) => sendRowDrop(targetIndex ?? itemCount, position),
      onAnswer: (answer) => _dropRow.answer(answer.feedback),
      // The next drag starts with no answer, as Java gives a new one for each.
      onLeave: () => _dropRow
        ..hover(null)
        ..answer(Dnd.feedbackNone),
    );
  }

  // Laid over the rows inside the scrolled content, so it scrolls with them.
  Widget _dropRowLayer(double rowHeight, int itemCount, TableThemeExtension theme) {
    return DropRowLayer(
      rows: _dropRow,
      rowHeight: rowHeight,
      rowCount: itemCount,
      decoration: (feedback) => dropFeedbackDecoration(
        feedback: feedback,
        color: theme.selectedBackgroundColor,
        lineWidth: theme.dropFeedbackLineWidth,
        highlightAlpha: theme.dropFeedbackHighlightAlpha,
      ),
    );
  }

  Widget wrapCellForRowDrag(Widget cell, int rowIndex, VTableItem item) {
    return wrapDraggable<DndDragPayload>(
      child: cell,
      data: DndDragPayload(sourceControlId: state.id, index: rowIndex),
      widget: widget,
      state: state,
      dragDetectEvent: dragDetectPayload,
      beforeDragDetect: () => handleRowTap(rowIndex, item),
      // A cell's content can include a flex Row (Expanded text/padding) — fine within the
      // table's own bounded layout, but the feedback overlay renders inside Flutter's Overlay,
      // which gives unbounded width. Without an explicit width here, that flex Row throws
      // "incoming width constraints are unbounded" as soon as a drag starts.
      feedbackBuilder: (c) => SizedBox(
        width: state.bounds?.width?.toDouble() ?? 200,
        child: Material(
          elevation: 2,
          child: Opacity(
            opacity: Theme.of(context).extension<TableThemeExtension>()?.dragImageOpacity ?? 0.85,
            child: cell,
          ),
        ),
      ),
    );
  }

  void sendRowDrop(int targetIndex, Offset position) {
    final dropTargetId = state.dropTargetId;
    if (dropTargetId == null) return;
    final dropTargetValue = VDropTarget()..id = dropTargetId;
    DropTargetSwt<VDropTarget>(value: dropTargetValue).sendDropdrop(
      dropTargetValue,
      VEvent()
        ..index = targetIndex
        ..x = position.dx.round()
        ..y = position.dy.round(),
    );
  }

  void handleRowTap(int index, VTableItem item) {
    if (state.enabled != true) return;
    setState(() {
      _selectedRowIndex = index;
      // A new list: one decoded off the wire is fixed-length.
      state.selection = [index];

      final event = VEvent()..segments = state.selection;
      widget.sendSelectionSelection(state, event);
    });
  }

  /// Ids of the editor controls whose subtree currently holds the keyboard.
  final Set<int> _focusedEditorIds = {};

  /// A JFace cell editor commits from `CellEditor.focusLost()`, and in SWT a click anywhere
  /// outside it takes the keyboard away. Flutter only moves focus onto a focusable target, so
  /// a click on empty space or on another view left the editor focused and Java never saw
  /// FocusOut. Dropping the focus here is what makes the editor control send its own FocusOut.
  ///
  /// The focus check is what keeps this off the editors it must not touch: a Table can carry a
  /// permanent control on every row (a per-row `Button(SWT.CHECK)` via `TableEditor.setEditor`),
  /// and in SWT those are tied to neither selection nor focus.
  void _releaseEditorOnOutsideTap(int editorId) {
    if (_focusedEditorIds.contains(editorId)) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
  }

  void selectRowLocally(int index) {
    if (state.enabled != true) return;
    setState(() {
      _selectedRowIndex = index;
      state.selection = [index];
    });
  }

  /// Sent from the second press, so its stateMask carries the button, as a native's does.
  void handleRowDoubleTap(int index, VTableItem item) {
    if (state.enabled != true) return;
    setState(() {
      _selectedRowIndex = index;
      state.selection = [_selectedRowIndex];

      final event = VEvent()
        ..segments = state.selection
        ..stateMask = SWT.BUTTON1;
      widget.sendSelectionDefaultSelection(state, event);
    });
  }

  /// Builds editor overlay widgets for all active editors.
  List<Widget> _buildEditorOverlays(
    BuildContext context,
    List<VTableColumn> columns,
    TableThemeExtension theme,
    Map<int, TableColumnWidth>? columnWidths,
  ) {
    final editors = state.editors;
    if (editors == null || editors.isEmpty) return [];

    final rowTextStyle = getTextStyle(
      context: context,
      font: state.font,
      // The Table's own colour when the application set one, else the theme's row colour.
      textColor: getForegroundColor(
        foreground: state.foreground,
        defaultColor: theme.rowTextColor,
        context: context,
        minContrast: theme.minTextContrast,
      ),
      baseTextStyle: theme.rowTextStyle,
    );
    final rowHeight = calculateRowHeight(rowTextStyle, theme);
    final showLines = state.linesVisible ?? false;
    final lineWidth = showLines ? theme.linesWidth : 0.0;
    final borderWidth = frameBorderWidth(theme);

    double headerOffset = borderWidth;
    if (state.headerVisible == true) {
      final headerTextStyle = getTextStyle(
        context: context,
        font: state.font,
        textColor: getTableHeaderTextColor(context, state,theme),
        baseTextStyle: theme.headerTextStyle,
      );
      headerOffset += calculateHeaderHeight(headerTextStyle, theme) +
          theme.headerBorderWidth;
    }

    final List<Widget> overlays = [];
    for (final editable in editors) {
      if (editable.editor == null || editable.item == null) continue;

      final editingItemId = editable.item!.id;
      final columnIndex = editable.column ?? 0;

      final itemIndex = findItemIndex(editingItemId);
      if (itemIndex < 0) continue;
      // An SWT TableEditor control is visible as soon as setEditor(...) is
      // called and stays visible until the editor is disposed -- it does NOT
      // follow selection. A table can place a permanent control on every row
      // (e.g. a Button(SWT.CHECK) per row via TableEditor.setEditor(button,
      // item, col)), so every editor in the list must render regardless of
      // which row is selected. Java's editor list is the source of truth for
      // which editors exist.

      final editorY = headerOffset + (itemIndex * rowHeight) - verticalScrollOffset;

      double editorX = borderWidth;
      double editorWidth = state.bounds?.width?.toDouble() ?? 200.0;

      if (columns.isNotEmpty && columnWidths != null && columnIndex < columns.length) {
        final order = displayOrder;
        editorX += columnLefts(fixedColumnWidths(columns.length), order)[columnIndex] +
            lineWidth * order.indexOf(columnIndex) -
            horizontalScrollOffset;

        final colW = columnWidths[columnIndex];
        if (colW is FixedColumnWidth) {
          editorWidth = colW.value;
        }
      }

      final editorWidget = mapWidgetFromValue(editable.editor!);

      final editorId = editable.editor!.id;

      overlays.add(
        Positioned(
          left: editorX,
          top: editorY,
          width: editorWidth,
          height: rowHeight,
          child: TapRegion(
            onTapOutside: (_) => _releaseEditorOnOutsideTap(editorId),
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onFocusChange: (hasFocus) => hasFocus
                  ? _focusedEditorIds.add(editorId)
                  : _focusedEditorIds.remove(editorId),
              child: Container(
                color: Colors.white,
                foregroundDecoration: BoxDecoration(
                  border: Border.all(color: Colors.blue, width: 1),
                ),
                child: editorWidget,
              ),
            ),
          ),
        ),
      );
    }
    return overlays;
  }

  double? calculateTotalWidth(
    List<VTableColumn> columns,
    Map<int, TableColumnWidth>? columnWidths,
  ) {
    if (columnWidths == null) return null;

    double totalWidth = 0.0;
    for (int i = 0; i < columns.length; i++) {
      final width = columnWidths[i];
      if (width is FixedColumnWidth) {
        totalWidth += width.value;
      } else {
        return null;
      }
    }
    return totalWidth;
  }

  double calculateHeaderHeight(TextStyle textStyle, TableThemeExtension theme) =>
      singleLineTextSize('Ag', textStyle).height + theme.headerPadding.vertical;



  /// A borderless SWT Table reserves no trim, so rows * getItemHeight() must fit exactly.
  double frameBorderWidth(TableThemeExtension theme) =>
      hasStyle(SWT.BORDER) ? theme.borderWidth : 0.0;

  BoxDecoration buildBorder(TableThemeExtension theme) {
    if (!hasStyle(SWT.BORDER)) return const BoxDecoration();
    return BoxDecoration(
      border: Border.all(color: theme.borderColor, width: theme.borderWidth),
    );
  }

  TableBorder buildHeaderBorder(bool showLines, TableThemeExtension theme) {
    return TableBorder(
      bottom: BorderSide(
        color: theme.headerBorderColor,
        width: theme.headerBorderWidth,
      ),
      verticalInside: showLines
          ? BorderSide(color: theme.linesColor, width: theme.linesWidth)
          : BorderSide.none,
      top: BorderSide.none,
      left: BorderSide.none,
      right: BorderSide.none,
    );
  }

  TableBorder buildBodyBorder(bool showLines, TableThemeExtension theme) {
    return TableBorder(
      horizontalInside: BorderSide.none,
      verticalInside: showLines
          ? BorderSide(color: theme.linesColor, width: theme.linesWidth)
          : BorderSide.none,
      top: BorderSide.none,
      bottom: BorderSide.none,
      left: BorderSide.none,
      right: BorderSide.none,
    );
  }

  double? calculateHeight(
    int rowCount,
    TableThemeExtension theme,
    BuildContext? context,
    TextStyle? rowTextStyle,
  ) {
    if (state.bounds?.height != null) {
      return state.bounds!.height.toDouble();
    }
    if (context == null || rowTextStyle == null) {
      return null;
    }
    final rowHeight = calculateRowHeight(rowTextStyle, theme);
    return rowCount * rowHeight;
  }

  double calculateRowHeight(TextStyle textStyle, TableThemeExtension theme) =>
      singleLineTextSize('Ag', textStyle).height + theme.cellPadding.vertical;

  Map<int, TableColumnWidth>? calculateColumnWidths(
    BuildContext context,
    List<VTableColumn> columns,
    TableThemeExtension theme,
  ) {
    if (columns.isEmpty) {
      return null;
    }

    final widths = _calculateExplicitColumnWidths(
        context, columns, theme, hasStyle(SWT.CHECK));
    widths[columns.length] = const FlexColumnWidth(1);
    return widths;
  }

  Map<int, TableColumnWidth> _calculateExplicitColumnWidths(
    BuildContext context,
    List<VTableColumn> columns,
    TableThemeExtension theme,
    bool hasCheckStyle,
  ) {
    final Map<int, TableColumnWidth> widths = {};

    final headerTextStyle = getTextStyle(
      context: context,
      font: state.font,
      textColor: getTableHeaderTextColor(context, state,theme),
      baseTextStyle: theme.headerTextStyle,
    );

    for (int i = 0; i < columns.length; i++) {
      final column = columns[i];
      double width = (column.width ?? 0).toDouble();
      if (hasCheckStyle && i == 0) {
        width += checkboxCellWidth(theme);
      }
      if (!_userResizedColumns.contains(column.id)) {
        width = math.max(
          width,
          _headerTextFloor(column, headerTextStyle, theme, hasCheckStyle, i),
        );
      }
      widths[i] = FixedColumnWidth(width);
    }
    return widths;
  }

  double _headerTextFloor(
    VTableColumn column,
    TextStyle headerTextStyle,
    TableThemeExtension theme,
    bool hasCheckStyle,
    int columnIndex,
  ) {
    if ((column.width ?? 0) <= 0) return 0.0;
    final headerText = stripAccelerators(column.text);
    if (headerText.isEmpty) return 0.0;

    double floor = measureTableText(headerText, headerTextStyle);
    if (hasCheckStyle && columnIndex == 0) {
      floor += checkboxCellWidth(theme);
    }
    if (column.image != null) {
      floor += (headerTextStyle.fontSize ?? 16.0) + theme.headerPadding.left;
    }
    return floor;
  }

  List<VTableColumn> getColumns() {
    return state.columns ?? [];
  }

  /// The column indexes in the order the columns are shown.
  List<int> get displayOrder => columnDisplayOrder(state.columnOrder, getColumns().length);

  /// Each column's drawn width, by column index; 0 for one that is not a fixed width.
  List<double> fixedColumnWidths(int count) => [
        for (int i = 0; i < count; i++)
          switch (_cachedColumnWidths?[i]) {
            FixedColumnWidth(:final value) => value,
            _ => 0.0,
          },
      ];

  /// [widths], keyed by column index, keyed instead by the place each column is shown at, as a Flutter
  /// Table lays its cells out; the filler after the last column keeps its key.
  Map<int, TableColumnWidth>? inDisplayOrder(Map<int, TableColumnWidth>? widths) {
    if (widths == null) return null;
    final order = displayOrder;
    return {
      for (int position = 0; position < order.length; position++)
        if (widths[order[position]] != null) position: widths[order[position]]!,
      if (widths[order.length] != null) order.length: widths[order.length]!,
    };
  }

  /// Where on the header a column dragged to [globalPosition] is dropped.
  int headerDropIndexAt(Offset globalPosition) {
    final box = _headerKey.currentContext?.findRenderObject();
    if (box is! RenderBox) return 0;
    return dropDisplayIndex(
      fixedColumnWidths(getColumns().length),
      displayOrder,
      box.globalToLocal(globalPosition).dx,
    );
  }

  List<VTableItem> getItems() {
    return state.items ?? [];
  }

  double get cachedRowHeight => _cachedRowHeight ?? 20.0;
  double get cachedHeaderOffset => _cachedHeaderOffset ?? 0.0;
  Map<int, TableColumnWidth>? get cachedColumnWidths => _cachedColumnWidths;

  // A row whose overlay paints its images leaves them out of the cell, and so out of the fit. The
  // overlay counts while the tree builds or unmounts, so the rebuild waits for the frame's end.
  void _overlayShownChanged(int itemId) {
    if (_overlayRebuildPending) return;
    final paintsImages = getItems()
        .any((item) => item.id == itemId && (item.paintedImages?.isNotEmpty ?? false));
    if (!paintsImages) return;
    _overlayRebuildPending = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _overlayRebuildPending = false;
      if (mounted) setState(() => _rowsChanged = true);
    });
  }

  /// The padding every row's cell in [columnIndex] takes, so a column's cells start at one x. In a
  /// column the application pinned, it yields as far as the widest cell that can fit needs; a cell
  /// cut off even with no padding does not decide it.
  EdgeInsets columnCellPadding(int columnIndex, TableThemeExtension theme) {
    return _columnCellPaddings.putIfAbsent(columnIndex, () {
      final width = _cachedColumnWidths?[columnIndex];
      final style = _cachedRowTextStyle;
      if (width is! FixedColumnWidth || style == null) return theme.cellPadding;
      final checkbox =
          hasStyle(SWT.CHECK) && columnIndex == 0 ? checkboxCellWidth(theme) : 0.0;
      var padding = theme.cellPadding;
      for (final item in getItems()) {
        final texts = item.texts;
        final text = texts != null && columnIndex < texts.length
            ? (texts[columnIndex] ?? '')
            : (columnIndex == 0 ? (item.text ?? '') : '');
        final image = tableCellImage(item, columnIndex);
        final shape = tableCellShape(text, image, checkbox: checkbox > 0.0);
        if (text.isEmpty && image == null && checkbox == 0.0) continue;
        // A row with a font of its own measures in it, as its cell renders.
        final font = cellValue(item.fonts, columnIndex) ?? item.font;
        final cellStyle = font == null
            ? style
            : getTextStyle(
                context: context,
                font: font,
                textColor: style.color ?? Colors.black,
                baseTextStyle: theme.rowTextStyle);
        final keepsEmptySlot = columnIndex == 0 &&
            (state.firstColumnImage ?? false) &&
            !((item.paintedImages?.contains(columnIndex) ?? false) && OwnerDrawnRowOverlay.isShown(item.id));
        final content = switch (shape) {
          TableCellShape.checkboxOnly => checkboxSize,
          TableCellShape.imageOnly => cellImageDrawnWidth(image!, cellStyle),
          TableCellShape.row => checkbox +
              (image != null
                  ? cellImageWidth(image, cellStyle, theme)
                  : keepsEmptySlot ? emptyImageSlotWidth(cellStyle, theme) : 0.0) +
              measureTableText(text, cellStyle),
        };
        if (content > width.value) continue;
        final fitted = fitCellPadding(theme.cellPadding,
            available: width.value, contentWidth: content);
        if (fitted.left < padding.left) padding = fitted;
      }
      return padding;
    });
  }

  bool hasStyle(int style) {
    return StyleBits(state.style).has(style);
  }

  /// The cells last built for each item, by column, with what each was built from (see
  /// TableItemImpl.buildCells). Held by the item, so they go when it does.
  final _keptCells = Expando<List<(Object, Widget)?>>();

  List<(Object, Widget)?> keptCells(VTableItem item, int columns) {
    final kept = _keptCells[item];
    if (kept != null && kept.length == columns) return kept;
    return _keptCells[item] = List<(Object, Widget)?>.filled(columns, null);
  }

  bool isItemSelected(VTableItem item) {
    return state.selection?.contains(getItems().indexOf(item)) ?? false;
  }

  int findItemIndex(Object itemId) {
    final items = getItems();
    for (int i = 0; i < items.length; i++) {
      if (items[i].id == itemId) {
        return i;
      }
    }
    return -1;
  }
}

class TableItemSwtWrapper {
  final VTableItem item;
  final int rowIndex;
  final TableImpl tableImpl;
  final TableSwt parentTable;
  final VTable parentTableValue;
  final VFont? tableFont;
  /// The Table's own foreground: a row with none of its own takes it.
  final VColor? tableForeground;

  TableItemSwtWrapper({
    required this.item,
    required this.rowIndex,
    required this.tableImpl,
    required this.parentTable,
    required this.parentTableValue,
    this.tableFont,
    this.tableForeground,
  });

  List<Widget> buildCells(BuildContext context, TableThemeExtension theme) {
    final tableItemImpl = TableItemImpl<TableItemSwt, VTableItem>();
    tableItemImpl.state = item;
    tableItemImpl.setContext(
      TableItemContext(
        rowIndex: rowIndex,
        parentTable: parentTable,
        parentTableValue: parentTableValue,
        tableImpl: tableImpl,
        tableFont: tableFont,
        tableForeground: tableForeground,
      ),
    );
    return tableItemImpl.buildCells(context, theme);
  }
}

/// The width a CHECK table's check box takes before the first cell's content, its gap included.
double checkboxCellWidth(TableThemeExtension theme) => checkboxSize + theme.cellPadding.left;

/// The width a CHECK table's check box takes on its own.
const double checkboxSize = 20.0;

/// How a Table cell lays out its content: a check box or an image alone is sized to itself and
/// aligned as its column, with no gap after it; anything else is a row ending in the text.
enum TableCellShape { checkboxOnly, imageOnly, row }

TableCellShape tableCellShape(String text, VImage? image, {required bool checkbox}) {
  if (text.isNotEmpty) return TableCellShape.row;
  if (checkbox) return image == null ? TableCellShape.checkboxOnly : TableCellShape.row;
  return image == null ? TableCellShape.row : TableCellShape.imageOnly;
}

/// The image [item] shows in [column]'s cell: none where the row's owner-draw overlay paints it.
VImage? tableCellImage(VTableItem item, int column) {
  if ((item.paintedImages?.contains(column) ?? false) && OwnerDrawnRowOverlay.isShown(item.id)) {
    return null;
  }
  final images = item.images;
  if (images != null) return column < images.length ? images[column] : null;
  return column == 0 ? item.image : null;
}

/// The height a cell's image is drawn at.
double cellImageSize(TextStyle style) => style.fontSize ?? 16.0;

/// The width a cell's [image] is drawn at: [cellImageSize] high, keeping its aspect ratio up to
/// 6:1, as TableItemImpl.buildImageIcon draws it. An image of unknown size counts as square.
double cellImageDrawnWidth(VImage image, TextStyle style) {
  final height = cellImageSize(style);
  final w = image.width ?? image.imageData?.width;
  final h = image.height ?? image.imageData?.height;
  if (w == null || h == null || w <= 0 || h <= 0) return height;
  return math.min(height * w / h, height * 6);
}

/// The width a cell's [image] takes before its text, its gap included.
double cellImageWidth(VImage image, TextStyle style, TableThemeExtension theme) =>
    cellImageDrawnWidth(image, style) + theme.cellPadding.left;

/// The width an empty icon slot of the first column takes, its gap included.
double emptyImageSlotWidth(TextStyle style, TableThemeExtension theme) =>
    cellImageSize(style) + theme.cellPadding.left;

double measureTableText(String text, TextStyle style) {
  if (text.isEmpty) return 0.0;
  return singleLineTextWidth(text, style);
}

class TableItemContext {
  final int rowIndex;
  final TableSwt parentTable;
  final VTable parentTableValue;
  final TableImpl? tableImpl;
  final VFont? tableFont;
  /// The Table's own foreground: a row with none of its own takes it.
  final VColor? tableForeground;

  TableItemContext({
    required this.rowIndex,
    required this.parentTable,
    required this.parentTableValue,
    this.tableImpl,
    this.tableFont,
    this.tableForeground,
  });

  static TableItemContext? of(BuildContext context) {
    final provider = context
        .dependOnInheritedWidgetOfExactType<TableItemContextProvider>();
    return provider?.context;
  }
}

class TableItemContextProvider extends InheritedWidget {
  final TableItemContext context;

  TableItemContextProvider({
    Key? key,
    required int rowIndex,
    required TableSwt parentTable,
    required VTable parentTableValue,
    TableImpl? tableImpl,
    VFont? tableFont,
    required Widget child,
  }) : context = TableItemContext(
         rowIndex: rowIndex,
         parentTable: parentTable,
         parentTableValue: parentTableValue,
         tableImpl: tableImpl,
         tableFont: tableFont,
       ),
       super(key: key, child: child);

  @override
  bool updateShouldNotify(TableItemContextProvider oldWidget) {
    return context.rowIndex != oldWidget.context.rowIndex ||
        context.parentTableValue.selection !=
            oldWidget.context.parentTableValue.selection;
  }
}
