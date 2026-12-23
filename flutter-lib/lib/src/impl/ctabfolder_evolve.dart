import '../theme/theme_extensions/composite_theme_extension.dart';
import 'utils/translucent_chrome.dart' show TranslucentChrome;
import 'utils/at_least.dart';
import 'utils/test_anchors.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:swtflutter/main.dart';
import '../comm/comm.dart';
import '../comm/channel_header.dart';
import '../comm/tagged_values.dart';
import '../comm/v_registry.dart';
import '../testing/render_facts.dart';
import '../gen/composite.dart';
import '../gen/control.dart';
import '../gen/ctabfolder.dart';
import '../gen/ctabitem.dart';
import '../gen/droptarget.dart';
import '../gen/event.dart';
import '../gen/swt.dart';
import '../gen/widget.dart';
import '../gen/widgets.dart';
import '../nolayout.dart' show BoundsSlot, NoLayout, SashPanelMarker;
import '../gen/color.dart';
import '../gen/image.dart';
import '../gen/rectangle.dart';
import '../custom/toolbar_composite.dart';
import '../custom/view_rails.dart';
import '../theme/theme_extensions/view_rails_theme_extension.dart';
import 'composite_evolve.dart';
import 'control_evolve.dart';
import 'ctab_tab_compression.dart';
import 'widget_config.dart';
import '../theme/theme_extensions/ctabfolder_theme_extension.dart';
import '../theme/theme_settings/ctabfolder_theme_settings.dart';
import 'utils/dnd_session.dart' show ActiveDragTracker;
import 'utils/dnd_utils.dart';
import 'utils/edge_bands.dart';
import 'utils/strip_scroll.dart';
import 'utils/timed_layout_builder.dart';
import 'utils/tracker_session.dart';
import 'utils/image_utils.dart';
import 'utils/out_of_sight.dart';
import 'utils/pill_tab.dart';
import 'utils/widget_utils.dart';
import 'color_utils.dart';
import 'utils/quiet_animations.dart';

/// Width of the frame a folder draws around its page, on the three edges the tab strip does not
/// take. Java reserves the same width in `Sizes.getClientArea(DartCTabFolder)`, so a page laid out
/// in the client area Java reports lands exactly inside this frame rather than under it.
double ctabFolderBodyBorderWidth(int? style) =>
    ((style != null && (style & SWT.BORDER) != 0) ? ctabFolderOutlineWidth : 0) +
    _ctabFolderHighlightMargin;

/// Width of a bordered folder's outline, which native's renderer fixes at one pixel.
const double ctabFolderOutlineWidth = 1;

/// Band between the outline and the page, which native fills with the folder's ground.
const double _ctabFolderHighlightMargin = 2;

/// Java sends the strip height it reserves, and leaves it out at this default.
const double _defaultTabStripHeight = 32;

class CTabFolderImpl<T extends CTabFolderSwt, V extends VCTabFolder>
    extends CompositeImpl<T, V> implements RenderFactsSource {
  /// The widget holding the tabs, one keyed subtree per tab: where measure_ctabfolder reads a tab.
  static const tabRow = 'TabDragRow';

  /// Java lays the tabs out again on every resize and numbers each layout (stripLayoutSeq); it uses
  /// a strip report only for the layout it is drawn for. The report reads the number when it is
  /// made, after a frame: a new one asks for a report, not for a build.
  @override
  Set<int> get placementKeys => const {WireKey.k_Control_bounds, WireKey.k_CTabFolder_stripLayoutSeq};

  /// The folder's build reads its size where its layout reads it again anyway: the root box takes
  /// the slot's size, and the tab bar works out the topRight control's place in a layout builder
  /// that builds again at each new width. A topRight control that can wrap onto a row of its own
  /// is placed in the build from Java's bounds for it, which a resize moves: that folder rebuilds.
  @override
  bool sizeIsLayoutOnly(Size built, int width, int height) => ((state.topRightAlignment ?? 0) & SWT.WRAP) == 0;

  /// Bumped when Java lays the tabs out again: the tab bar answers with a strip report.
  final ValueNotifier<int> _stripReportAsked = ValueNotifier<int>(0);

  @override
  void setValue(V value) {
    if (lastChange?.touches(WireKey.k_CTabFolder_stripLayoutSeq) ?? false) {
      _stripReportAsked.value++;
      // The report follows a frame, and a change that rebuilds nothing would not cause one.
      WidgetsBinding.instance.ensureVisualUpdate();
    }
    super.setValue(value);
    _watchItems();
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    _watchItems();
  }

  /// The tabs as the strip last drew them: per item, whether it shows the dirty dot and whether it
  /// has a close button.
  List<CTabItem> _builtTabs = const [];

  @override
  Map<String, dynamic> debugRenderFacts() => {
        'tabs': [
          for (final tab in _builtTabs) {'id': tab.vItem.id, 'dirty': tab.showDirty, 'close': tab.showCloseButton},
        ],
      };

  /// The item properties the folder draws itself: a tab's dirty dot and close button, and its page.
  /// A change on the item's own channel reaches the folder only while nothing listens to the item,
  /// and the item's label does, so the folder listens to its items too.
  static const _itemKeysTheFolderDraws = {
    WireKey.k_CTabItem_showDirty,
    WireKey.k_CTabItem_showClose,
    WireKey.k_CTabItem_control,
  };
  final Map<int, void Function(VChange change)> _itemListeners = {};

  void _watchItems() {
    final items = state.items ?? const <VCTabItem>[];
    if (items.length == _itemListeners.length &&
        items.every((item) => _itemListeners.containsKey(VRegistry.keyOf(item)))) {
      return;
    }
    _unwatchItems();
    for (final item in items) {
      final key = VRegistry.keyOf(item);
      void listener(VChange change) => _itemChanged(key, change);
      _itemListeners[key] = listener;
      VRegistry.instance.watchAt(key, listener);
    }
  }

  void _unwatchItems() {
    _itemListeners.forEach(VRegistry.instance.unwatchAt);
    _itemListeners.clear();
  }

  /// An item whose label is not mounted (a tab a view stack's header leaves out) is drawn by the folder alone,
  /// so any change to it rebuilds the folder, as the registry does for a widget nobody listens to.
  void _itemChanged(int key, VChange change) {
    if (!mounted) return;
    final rendered = (VRegistry.instance.nodeAt(key)?.mounts ?? 0) > 0;
    if (!rendered || _itemKeysTheFolderDraws.any(change.touches)) setState(() {});
  }

  /// The widget the chevron is drawn in: where measure_ctabfolder reads its width.
  static const chevronProbe = 'ChevronAfterTabs';

  /// A click on a tab or on the folder focuses no CTabFolder, on any native.
  @override
  void takeFocusOnPress() {}

  // The tab row raises DragDetect from its own Draggable, with the dragged tab's coordinates.
  @override
  bool get raisesDragDetectFromPointer => false;

  late int _selectedIndex;
  int _lastShowListPopupSeq = 0;
  int? _pendingTabIndex;
  /// The mounted folders by id, where [_activationOp] finds the one a frame addresses.
  static final Map<int, CTabFolderImpl> _live = {};

  @override
  Map<int, WidgetSwtState> get liveOfKind => _live;

  static final int _activeKey = TaggedValues.keyNumber('active');

  /// Registers what every CTabFolder answers (see `registerWidgetOps`).
  static void registerOps() =>
      EquoCommService.onWidgetOp(WireType.cTabFolder, WireChannel.activation, _activationOp);

  /// Java's `{active}`: whether this folder holds the active part.
  static FutureOr<bool> _activationOp(int id, Uint8List frame, int start, int end) {
    final active = TaggedValues.boolField(frame, start, _activeKey);
    if (active != null) ViewRails.folderActivated(id, active);
    final folder = _live[id];
    if (folder == null) return false;
    if (active != null && folder.mounted) {
      // Kept on the state too, or a rebuild re-reads the last push's stale flag in extraSetState.
      folder.state.highlight = active;
      // The active tab's label and ring belong to the tab bar, so the folder rebuilds.
      folder.setState(() {});
    }
    return true;
  }

  @override
  void dispose() {
    ViewRails.current.removeListener(_viewRailsChanged);
    _viewHovered.dispose();
    VRegistry.instance.forgetDrawsHeldAt(_heldKey, _drawsHeld);
    _unwatchItems();
    _stripReportAsked.dispose();
    final popup = _chevronPopupRoute;
    if (popup != null && popup.isActive) {
      // The navigator cannot change routes while the tree that disposes this folder is locked.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (popup.isActive) popup.navigator?.removeRoute(popup);
      });
    }
    super.dispose();
  }

  /// The registry key the folder's test of what it draws ([_drawsHeld]) was given under.
  late final int _heldKey = VRegistry.keyOf(state);

  /// Of the widgets the folder holds, whether it draws the one at [key]. Upstream builds its
  /// minimize, maximize and chevron buttons as ToolBars among its children and moves them on every
  /// layout; this folder draws those buttons itself and never those bars. The ToolBar it does draw
  /// is a top-right control or a tab's page.
  bool _drawsHeld(int key) {
    final children = state.children;
    if (children == null) return true;
    for (final child in children) {
      if (child.swt != 'ToolBar' || VRegistry.keyOf(child) != key) continue;
      return _placedByFolder(key);
    }
    return true;
  }

  /// Whether the widget at [key] is the folder's top-right control or a tab's page, which the folder
  /// lays out itself.
  bool _placedByFolder(int key) {
    final topRight = state.topRight;
    if (topRight != null && VRegistry.keyOf(topRight) == key) return true;
    for (final item in state.items ?? const <VCTabItem>[]) {
      final control = item.control;
      if (control != null && VRegistry.keyOf(control) == key) return true;
    }
    return false;
  }

  /// The children that are no tab's page, top-right control or bar of the folder's own, which SWT
  /// leaves where their owner put them, in folder coordinates. Those stacked under the selected
  /// tab's page are left out: the page fills the body and covers them.
  List<VControl> _looseChildren() {
    final children = state.children;
    if (children == null || children.isEmpty) return const [];
    final items = state.items ?? const <VCTabItem>[];
    final shown = _selectedIndex < items.length ? items[_selectedIndex].control : null;
    final shownKey = shown == null ? null : VRegistry.keyOf(shown);
    final loose = <VControl>[];
    for (final child in children) {
      final key = VRegistry.keyOf(child);
      if (key == shownKey) break;
      if (child.swt == 'ToolBar' || _placedByFolder(key)) continue;
      loose.add(child);
    }
    return loose;
  }

  @override
  void initState() {
    super.initState();
    VRegistry.instance.drawsHeldAt(_heldKey, _drawsHeld);
    // -1 means genuinely unselected (not Java's skipDefaultValues null=0); fall back to item 0.
    final selection = state.selection;
    _selectedIndex = (selection != null && selection >= 0) ? selection : 0;
    // Java leaves a zero seq off the wire, so null is 0; a list requested before this mounted is
    // not reopened.
    _lastShowListPopupSeq = state.showListPopupSeq ?? 0;
    ViewRails.current.addListener(_viewRailsChanged);
    _watchItems();
  }

  /// Whether this folder is a view stack the rails list: it then draws its selected view only, under
  /// a header, and the rails switch between its views.
  bool get _isViewStack => ViewRails.current.value.hostsStack(state.id);

  bool _wasViewStack = false;

  /// Whether the pointer is anywhere on this folder, header or view: a view header, and a folder
  /// with a topRight control such as a view's toolbar, show their controls while it is.
  final ValueNotifier<bool> _viewHovered = ValueNotifier<bool>(false);

  void _viewRailsChanged() {
    if (mounted && _isViewStack != _wasViewStack) setState(() {});
  }

  @override
  void extraSetState() {
    super.extraSetState();
    final itemCount = state.items?.length ?? 0;

    if (_pendingTabIndex != null) {
      // Java selection caught up (null means 0 due to skipDefaultValues)
      final javaSelection = state.selection ?? 0;
      if (javaSelection == _pendingTabIndex) {
        _pendingTabIndex = null;
      } else {
        // Java sent old state — keep our pending selection to avoid flicker
        _selectedIndex = _pendingTabIndex!;
        state.selection = _pendingTabIndex;
        return;
      }
    }

    // If Java sent a valid selection, use it
    if (state.selection != null &&
        state.selection! >= 0 &&
        state.selection! < itemCount) {
      if (_selectedIndex != state.selection!) {
        _selectedIndex = state.selection!;
      }
    }
    // If state.selection is null (means 0 in Java due to skipDefaultValues) or out of range,
    // ensure _selectedIndex is valid
    else if (itemCount > 0) {
      if (_selectedIndex >= itemCount) {
        // _selectedIndex is out of range after tab removal, adjust it
        _selectedIndex = itemCount - 1;
      } else if ((state.selection == null || state.selection! < 0) &&
          _selectedIndex != 0) {
        // See initState: null (skipDefaultValues) and -1 (genuine) both fall back to item 0.
        _selectedIndex = 0;
      }
    }

    // Java bumps the seq when no CTabFolder2Listener took the chevron's showList (doit stayed
    // true): the folder's own list is what the user gets then.
    final seq = state.showListPopupSeq ?? 0;
    if (seq != _lastShowListPopupSeq) {
      final requested = seq > _lastShowListPopupSeq;
      _lastShowListPopupSeq = seq;
      if (requested) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _doShowChevronPopup();
        });
      }
    }

    if (state.minimized != null || state.maximized != null) {
      setState(() {});
    }
  }


  /// Over a translucent strip the panel's rounded edge is the page's, on the strip's side, and the
  /// folder has a ground of its own while it has no page to show.
  Widget _roundUnderTranslucentStrip(BuildContext context, bool isTabBottom, bool empty, Widget page) {
    if (!TranslucentChrome.of(context)) return page;
    final radius = Radius.circular(Theme.of(context).extension<CompositeThemeExtension>()!.panelBorderRadius);
    return ClipRRect(
      borderRadius: isTabBottom
          ? BorderRadius.vertical(bottom: radius)
          : BorderRadius.vertical(top: radius),
      child: empty
          ? ColoredBox(color: Theme.of(context).colorScheme.surface, child: TranslucentChrome.folderPage(page))
          : TranslucentChrome.folderPage(page),
    );
  }

  /// What the folder lays out over its pages keeps its own ground, as the pages do.
  Widget _keepsOwnGround(BuildContext context, Widget child) =>
      TranslucentChrome.of(context) ? TranslucentChrome.folderPage(child) : child;

  /// A strip height of 0 leaves no strip at all; any other fixed height is fitted by [_CTabBar].
  Widget _fitTabStrip(double height, Widget strip) =>
      height == 0 ? const SizedBox.shrink() : strip;

  @override
  Widget build(BuildContext context) => TranslucentChrome.opaqueInsideFolder(
      context, (context) => keepBrowserOutOfSight(state, hidden, () => _buildShown(context)));

  Widget _buildShown(BuildContext context) {
    builtAtBounds();
    final tabItems = getTabItems();
    final tabBodies = getTabBodies();
    final viewHeader = _wasViewStack = _isViewStack;

    final isTabBottom = state.tabPosition == SWT.BOTTOM;

    // Java sends the strip height it reserves: a fixed height, or the default grown by a tall image.
    final double stripHeight = state.tabHeight?.toDouble() ?? _defaultTabStripHeight;
    final double tabRowHeight = math.max(stripHeight, _defaultTabStripHeight);
    final constraints = getConstraintsFromBounds(state.bounds);

    final widgetTheme = Theme.of(context).extension<CTabFolderThemeExtension>()!;
    // With no strip the folder draws no frame either, as Java's client area assumes.
    final bodyFrame = stripHeight == 0
        ? BorderSide.none
        : BorderSide(
            color: widgetTheme.tabContentBorderColor,
            width: ctabFolderBodyBorderWidth(state.style),
          );
    // With use_swt_border, a bordered folder draws one outline, as native's renderer does: round the
    // folder, along the strip's edge on the page side, and over the selected tab, which stays open
    // into its page. Without it the theme's flat frame is drawn.
    final bordered =
        useSwtBorder && (state.borderVisible ?? (state.style & SWT.BORDER) != 0);
    final BorderSide? outline = stripHeight == 0 || !bordered
        ? null
        : BorderSide(
            // Opaque, so the line reads the same over the strip, the tabs and the page.
            color: Color.alphaBlend(widgetTheme.outlineColor, widgetTheme.tabContentBackgroundColor),
            width: ctabFolderOutlineWidth,
          );
    final frameInset = ctabFolderBodyBorderWidth(state.style);
    // Behind the page is the folder's own ground. Native fills the band inside the outline with the
    // selection background while the folder is highlighted and a tab is selected, and with that
    // ground otherwise.
    final highlighted = (state.highlightEnabled ?? false) &&
        (state.highlight ?? false) &&
        (state.selection ?? -1) >= 0 &&
        tabItems.isNotEmpty;
    final Color? folderGround = outline == null
        ? null
        : getBackgroundColor(
                background: state.background,
                defaultColor: widgetTheme.tabBarBackgroundColor,
                context: context,
              ) ??
              widgetTheme.tabBarBackgroundColor;
    final Color? marginColor = !highlighted || folderGround == null
        ? folderGround
        : getBackgroundColor(
                background: state.selectionBackground,
                defaultColor: widgetTheme.tabSelectedBackgroundColor,
              ) ??
              widgetTheme.tabSelectedBackgroundColor;
    final stripClip = math.max(0.0, tabRowHeight - stripHeight);

    Widget column = Column(
      children: [
        if (!isTabBottom)
          _fitTabStrip(stripHeight, _CTabBar(
            state: state,
            folderWidget: widget,
            selectedIndex: _selectedIndex,
            tabItems: tabItems,
            tabHeight: tabRowHeight,
            outline: outline,
            stripClip: stripClip,
            topRightComposite: getTopRightComposite(),
            viewHeader: viewHeader,
            viewHovered: _viewHovered,
            onTabSelected: _handleTabSelection,
            onTabClose: _handleTabClose,
            onMinimize: _toggleMinimize,
            onMaximize: _toggleMaximize,
            onTabReorder: _handleTabReorder,
            onTabDrop: _handleTabDrop,
            onTabDragStarted: _handleTabDragStarted,
            onChevronShowList: _handleChevronShowList,
            onStripLayout: _handleStripLayout,
            stripReportAsked: _stripReportAsked,
            dragPointFor: _dragPointFor,
            folderPointFor: _folderPointFor,
          )),
        // Render the body regardless of `minimized`: native SWT's `minimized` only
        // shrinks computeSize, it never hides the selected control. A collapsed folder
        // gets a tab-strip-height bounds (Expanded → ~0 height); an E4 minimized-stack
        // fly-out gets a full client area and must show its content.
        Expanded(
          child: _roundUnderTranslucentStrip(context, isTabBottom, tabBodies.isEmpty, Container(
            // The outline is a line inside the frame Java reserves, painted over the band that fills
            // the rest of it.
            decoration: outline != null
                ? BoxDecoration(
                    color: folderGround,
                    border: Border(
                      left: BorderSide(color: marginColor!, width: frameInset),
                      right: BorderSide(color: marginColor, width: frameInset),
                      top: isTabBottom
                          ? BorderSide(color: marginColor, width: frameInset)
                          : BorderSide.none,
                      bottom: isTabBottom
                          ? BorderSide.none
                          : BorderSide(color: marginColor, width: frameInset),
                    ),
                  )
                : BoxDecoration(
                    border: Border(
                      left: bodyFrame,
                      right: bodyFrame,
                      top: isTabBottom ? bodyFrame : BorderSide.none,
                      bottom: isTabBottom ? BorderSide.none : bodyFrame,
                    ),
                  ),
            child: pageStack(
              index: _selectedIndex < tabBodies.length ? _selectedIndex : 0,
              pages: [
                for (final item in (state.items ?? const []).whereType<VCTabItem>()) item.control,
              ],
              children: tabBodies,
            ),
          )),
        ),
        if (isTabBottom)
          _fitTabStrip(stripHeight, _CTabBar(
            state: state,
            folderWidget: widget,
            selectedIndex: _selectedIndex,
            tabItems: tabItems,
            tabHeight: tabRowHeight,
            outline: outline,
            stripClip: stripClip,
            topRightComposite: getTopRightComposite(),
            viewHeader: viewHeader,
            viewHovered: _viewHovered,
            onTabSelected: _handleTabSelection,
            onTabClose: _handleTabClose,
            onMinimize: _toggleMinimize,
            onMaximize: _toggleMaximize,
            onTabReorder: _handleTabReorder,
            onTabDrop: _handleTabDrop,
            onTabDragStarted: _handleTabDragStarted,
            onChevronShowList: _handleChevronShowList,
            onStripLayout: _handleStripLayout,
            stripReportAsked: _stripReportAsked,
            dragPointFor: _dragPointFor,
            folderPointFor: _folderPointFor,
          )),
      ],
    );
    // Always a Stack, so a free child appearing or going leaves the strip and the pages mounted.
    final loose = _looseChildren();
    column = Stack(fit: StackFit.passthrough, children: [
      column,
      if (loose.isNotEmpty)
        Positioned.fill(
          child: _keepsOwnGround(
              context, SashPanelMarker(active: false, child: NoLayout(children: loose, composite: state))),
        ),
    ]);
    if (outline != null) {
      column = CustomPaint(
        foregroundPainter: _FolderOutline(
          outline,
          radius: widgetTheme.tabBorderRadius,
          stripAtBottom: isTabBottom,
        ),
        child: column,
      );
    }

    // Always mounted, view header or not: a MouseRegion removed while the pointer is over it leaves
    // the web engine's hover state behind.
    final hoverShowsControls = viewHeader || getTopRightComposite() != null;
    column = MouseRegion(
      opaque: false,
      onEnter: (_) => _viewHovered.value = hoverShowsControls && !ActiveDragTracker.isSuppressingHover,
      onHover: (_) => _viewHovered.value = hoverShowsControls && !ActiveDragTracker.isSuppressingHover,
      onExit: (_) => _viewHovered.value = false,
      child: column,
    );

    // A view the workbench drags onto this stack's header lands here: the stack shows where.
    if (viewHeader) {
      final railsTheme = Theme.of(context).extension<ViewRailsThemeExtension>()!;
      final id = state.id;
      column = Stack(children: [
        column,
        Positioned.fill(
          child: IgnorePointer(
            child: ValueListenableBuilder<RailDrop?>(
              valueListenable: ViewRails.drop,
              builder: (context, drop, _) => drop?.stack != id
                  ? const SizedBox.shrink()
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        color: railsTheme.dropBackground,
                        border: Border.all(color: railsTheme.indicatorColor, width: railsTheme.dropLineWidth),
                      ),
                    ),
            ),
          ),
        ),
      ]);
    }

    // Tab stops on the folder itself (VControl.tabStop: it hooks KeyDown, as natively), before its
    // pages; Java's FocusIn selects the first tab when none is.
    column = wrapSurfaceFocus(column, tabStop: state.tabStop ?? false);

    // SWT reads enablement down the parent chain - `isEnabled()` is this control's own flag and
    // every ancestor's - so a disabled folder disables the pages it holds. This build does not go
    // through `wrap()`, so it owes them that answer itself, and the folder's own pointer events:
    // SWT's CTabFolder draws its tabs and reports the mouse over them as its own.
    if (constraints != null) {
      return inOwnLayer(SwtControlScope(
          swt: state.swt,
          child: tagSemantics(state, trackPointer(ParentForegroundScope(
            foreground: state.foreground,
            font: state.font,
            selectionForeground: state.selectionForeground,
            child: ConstrainedBox(constraints: constraints, child: column),
          )))));
    }

    // The tabs letter and colour in the folder's own font/foreground when they carry none.
    return inOwnLayer(SwtControlScope(
        swt: state.swt,
        child: tagSemantics(state, trackPointer(ParentForegroundScope(
          foreground: state.foreground,
          font: state.font,
          selectionForeground: state.selectionForeground,
          child: column,
        )))));
  }

  /// [detail] is `SWT.DRAG` when a drag selects the tab, which natively never moves the focus.
  void _handleTabSelection(int index, {int detail = 0}) {
    if (state.enabled != true) return;
    // The selected tab pressed again changes nothing in Java, which sends no selection back to
    // wait for: one held here would turn away whatever Java selects next as stale.
    if (index != _selectedIndex) _pendingTabIndex = index;
    setState(() {
      _selectedIndex = index;
      state.selection = index;
    });
    var e = VEvent()
      ..index = index
      ..detail = detail;
    widget.sendSelectionSelection(state, e);
  }

  void _toggleMinimize() {
    if (state.enabled != true) return;
    final isMinimized = state.minimized ?? false;
    var e = VEvent();
    if (isMinimized) {
      widget.sendCTabFolder2restore(state, e);
    } else {
      widget.sendCTabFolder2minimize(state, e);
    }
  }

  void _toggleMaximize() {
    if (state.enabled != true) return;
    final isMaximized = state.maximized ?? false;
    var e = VEvent();
    if (isMaximized) {
      widget.sendCTabFolder2restore(state, e);
    } else {
      widget.sendCTabFolder2maximize(state, e);
    }
  }

  VComposite? getTopRightComposite() {
    return state.topRight is VComposite ? state.topRight as VComposite : null;
  }

  List<CTabItem> getTabItems() {
    if (state.items == null) {
      return _builtTabs = const [];
    }
    return _builtTabs = state.items!
        .whereType<VCTabItem>()
        .map((tabItem) => getWidgetForTabItem(tabItem))
        .toList();
  }

  CTabItem getWidgetForTabItem(VCTabItem tabItem) {
    final tabItemWidget = CTabItemSwt(value: tabItem);

    // SWT.CLOSE on the folder puts a close button on every tab, as the tab's own flag does.
    final folderCloses = (state.style & SWT.CLOSE) != 0;
    return CTabItem(
      label: tabItem.text ?? "",
      showCloseButton: (tabItem.showClose ?? false) || folderCloses,
      showDirty: (state.dirtyIndicatorStyle ?? false) && (tabItem.showDirty ?? false),
      customContent: tabItemWidget,
      toolTipText: tabItem.toolTipText,
      vItem: tabItem,
    );
  }

  List<Widget> getTabBodies() {
    if (state.items == null) {
      return <Widget>[];
    }
    return state.items!.whereType<VCTabItem>().map((e) => tabBody(e)).toList();
  }

  /// The page's bounds can arrive on its own channel after the folder has rebuilt - a page laid out
  /// a turn after its folder was resized updates only the page - so the body is sized on every
  /// change there, not when the folder last built.
  Widget tabBody(VCTabItem e) {
    if (e.control != null) {
      final control = e.control!;
      return ListenableBuilder(
        listenable: VRegistry.instance.boundsChangesAt([VRegistry.keyOf(control)]),
        builder: (context, page) {
          final bounds = control.bounds;
          if (!hasBounds(bounds)) return SizedBox.expand(child: page);
          return SizedBox(
            width: bounds!.width.toDouble(),
            height: bounds.height.toDouble(),
            child: page,
          );
        },
        // Laid out at its bounds, which the builder above follows: a resize need not build it again.
        child: BoundsSlot(id: control.id, child: mapWidgetFromValue(control)),
      );
    }
    return Container();
  }

  Rect? _chevronButtonRect;

  /// The chevron's list while it is open; it goes with the folder, as a native's list menu does.
  ModalRoute<dynamic>? _chevronPopupRoute;

  void _handleChevronShowList(BuildContext buttonContext, CTabFolderThemeExtension widgetTheme) {
    final RenderBox? box = buttonContext.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      // Measured against the overlay showMenu places the list in, not the view: the app's zoom
      // Transform sits above that overlay, so the two spaces differ once SWT asks for a zoom.
      final overlayBox = Navigator.of(buttonContext).overlay?.context.findRenderObject();
      final Offset origin = box.localToGlobal(Offset.zero,
          ancestor: overlayBox is RenderBox ? overlayBox : null);
      _chevronButtonRect = origin & box.size;
    } else {
      _chevronButtonRect = null;
    }
    // The chevron is CTabFolder2Listener.showList with its bounds in folder coordinates: a listener
    // with its own list sets doit=false, otherwise Java bumps showListPopupSeq. An unmeasured chevron
    // sends nothing, or a listener would anchor its list at the folder's origin.
    final folderBox = context.findRenderObject();
    if (box == null || !box.hasSize || folderBox is! RenderBox || !folderBox.hasSize) return;
    final origin = box.localToGlobal(Offset.zero, ancestor: folderBox);
    final e = VEvent()
      ..x = origin.dx.round()
      ..y = origin.dy.round()
      ..width = box.size.width.round()
      ..height = box.size.height.round();
    widget.sendCTabFolder2showList(state, e);
  }

  void _doShowChevronPopup() {
    if (!mounted) return;
    final ctx = context;
    final widgetTheme = Theme.of(ctx).extension<CTabFolderThemeExtension>()!;

    final allItems = state.items?.whereType<VCTabItem>().toList() ?? [];
    if (allItems.isEmpty) return;

    // Java marks every item showing=true in web mode, so when none is flagged hidden fall
    // back to listing every tab -- otherwise the off-view tabs are unreachable.
    var hiddenEntries = allItems.asMap().entries
        .where((e) => e.value.showing == false)
        .toList();
    if (hiddenEntries.isEmpty) {
      hiddenEntries = allItems.asMap().entries.toList();
    }

    final screenSize = MediaQuery.of(ctx).size;
    final buttonRect = _chevronButtonRect;
    final RelativeRect position = buttonRect != null
        ? RelativeRect.fromLTRB(
            buttonRect.left,
            buttonRect.bottom,
            screenSize.width - buttonRect.right,
            0,
          )
        : RelativeRect.fromLTRB(
            screenSize.width - 60,
            40,
            0,
            0,
          );

    showMenu<int>(
      context: ctx,
      position: position,
      items: [
        for (final (i, entry) in hiddenEntries.indexed)
          PopupMenuItem<int>(
            value: entry.key,
            height: widgetTheme.chevronMenuItemHeight,
            padding: widgetTheme.chevronMenuItemPadding,
            // showMenu hands back only the result, so the route it pushes is read from inside it,
            // once, by the first item.
            child: i > 0
                ? Text(entry.value.text ?? '')
                : Builder(builder: (itemContext) {
                    _chevronPopupRoute ??= ModalRoute.of(itemContext);
                    return Text(entry.value.text ?? '');
                  }),
          ),
      ],
    ).then((selectedIndex) {
      _chevronPopupRoute = null;
      if (selectedIndex != null) {
        _handleTabSelection(selectedIndex);
      }
    });
  }

  /// Names the pressed tab by its id: a strip index is not Java's once Java closes the tab (a
  /// repeated press), in a single-tab folder, or while a drag reorder awaits Java.
  void _handleTabClose(VCTabItem item) {
    if (state.enabled != true) return;
    final items = state.items?.whereType<VCTabItem>().toList() ?? const <VCTabItem>[];
    final e = VEvent()
      ..index = items.indexWhere((i) => i.id == item.id)
      ..itemId = item.id;
    widget.sendCTabFolder2close(state, e);
    widget.sendCTabFolderitemClosed(state, e);
  }

  /// The point to hand the workbench for a drag on this tab, in the folder's own coordinates - the
  /// ones it maps the cursor into before asking which tab is there.
  ///
  /// Where the press went down, when it is on what is DRAWN of the tab; else the centre of that.
  /// Not the centre of the tab: a tab scrolled half out at the strip's left edge has its own centre
  /// at a negative x, which is outside the folder, and a drag whose point finds no tab is read as a
  /// drag of the whole stack.
  Offset? _dragPointFor(Rect tabInGlobal, Offset? pressInGlobal) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final drawn = _toLocal(box, tabInGlobal).intersect(Offset.zero & box.size);
    if (drawn.isEmpty) return null;
    final press = pressInGlobal == null ? null : box.globalToLocal(pressInGlobal);
    return press != null && drawn.contains(press) ? press : drawn.center;
  }

  /// [global] in the folder's own coordinates, which Java maps to the display for a drop event.
  Offset? _folderPointFor(Offset global) {
    final box = context.findRenderObject();
    return box is RenderBox && box.hasSize ? box.globalToLocal(global) : null;
  }

  static Rect _toLocal(RenderBox box, Rect global) =>
      Rect.fromPoints(box.globalToLocal(global.topLeft), box.globalToLocal(global.bottomRight));

  String _reportedStrip = '';

  /// Tells Java where this side draws each tab (see [stripReport]), only when it changed. False
  /// when the tabs cannot be placed in this frame.
  bool _handleStripLayout(List<DrawnTab> tabs) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return true;
    final report = stripReport(box, tabs, layoutSeq: state.stripLayoutSeq ?? 0);
    if (report == null) return false;
    if (report == _reportedStrip) return true;
    _reportedStrip = report;
    // Read after a frame, which a resize lays every folder out in: their reports leave together
    // once the frame's turn ends. Java reads them only to place a later press, which comes after.
    EquoCommService.holdThisTurn();
    widget.sendCTabFolderstripLaidOut(state, VEvent()..text = report);
    return true;
  }

  /// Selects the tab a drag starts from, which a native CTabFolder does on mouse down
  /// (`SwtCTabFolder.onMouse`) before any drag can begin.
  ///
  /// A workbench renders only the selected part of a stack, so a drag from an unselected tab picks
  /// up a part that has no widget yet, and the gesture is dropped or fails on it. An application's
  /// own `dragSetData` needs it too: it identifies the tab being moved through
  /// `folder.getSelection()`, the same idiom Table and Tree DND use.
  void _handleTabDragStarted(int index) {
    _handleTabSelection(index, detail: SWT.DRAG);
  }

  void _handleTabDrop(int insertIndex, int? targetItemId, Offset position) {
    final dropTargetId = state.dropTargetId;
    if (dropTargetId == null) return;
    final dropTargetValue = VDropTarget()..id = dropTargetId;
    final e = VEvent()
      ..x = position.dx.round()
      ..y = position.dy.round()
      ..index = insertIndex;
    if (targetItemId != null) e.itemId = targetItemId;
    DropTargetSwt<VDropTarget>(value: dropTargetValue)
        .sendDropdrop(dropTargetValue, e);
  }

  void _handleTabReorder(int fromIndex, int toIndex) {
    if (state.enabled != true) return;
    if (fromIndex == toIndex) return;
    final e = VEvent()
      ..index = fromIndex
      ..detail = toIndex;
    widget.sendCTabFolderreorderItems(state, e);

    final current = _selectedIndex;
    int newSelected = current;
    if (current == fromIndex) {
      newSelected = toIndex;
    } else if (fromIndex < toIndex && current > fromIndex && current <= toIndex) {
      newSelected = current - 1;
    } else if (fromIndex > toIndex && current >= toIndex && current < fromIndex) {
      newSelected = current + 1;
    }
    if (newSelected != current) {
      setState(() {
        _selectedIndex = newSelected;
        _pendingTabIndex = newSelected;
        state.selection = newSelected;
      });
    }
  }
}

/// Leaves out the [cut] pixels at the left of the child, for painting and for the pointer alike.
class _CutFromLeft extends CustomClipper<Rect> {
  const _CutFromLeft(this.cut);

  final double cut;

  @override
  Rect getClip(Size size) =>
      cut <= 0 ? Rect.largest : Rect.fromLTRB(math.min(cut, size.width), 0, size.width, size.height);

  @override
  bool shouldReclip(_CutFromLeft oldClipper) => oldClipper.cut != cut;
}

class _CTabBar extends StatefulWidget {
  final VCTabFolder state;
  final CTabFolderSwt folderWidget;
  final int selectedIndex;
  final List<CTabItem> tabItems;
  final double? tabHeight;
  /// The folder's outline, which the strip carries along its page-side edge and over the selected
  /// tab; null when the folder draws none.
  final BorderSide? outline;
  /// How much of the laid-out tab row is clipped off on its page side to fit a shorter tabHeight;
  /// the outline runs along the edge that stays visible.
  final double stripClip;
  final VComposite? topRightComposite;

  /// Drawn as a view stack's header: only the selected tab, flat, no chevron since the rails list
  /// the other views, and the view's close button beside minimize and maximize.
  final bool viewHeader;

  /// Whether the pointer is on the folder this bar heads, and the folder shows its controls then.
  final ValueNotifier<bool>? viewHovered;
  final ValueChanged<int> onTabSelected;
  final ValueChanged<VCTabItem> onTabClose;
  final VoidCallback onMinimize;
  final VoidCallback onMaximize;
  final void Function(int fromIndex, int toIndex)? onTabReorder;
  final void Function(int insertIndex, int? targetItemId, Offset position)? onTabDrop;
  final ValueChanged<int>? onTabDragStarted;
  final void Function(BuildContext, CTabFolderThemeExtension widgetTheme)? onChevronShowList;


  /// Where each tab and its close button are drawn, for the side that answers hit tests; false
  /// when they cannot be placed in this frame.
  final bool Function(List<DrawnTab> tabs)? onStripLayout;

  /// Notifies when the folder wants the strip reported again without building it again.
  final Listenable? stripReportAsked;

  /// The point to report for a drag on a tab, given where that tab is drawn and where the press
  /// went down.
  final Offset? Function(Rect tabInGlobal, Offset? pressInGlobal)? dragPointFor;

  /// A global point in the folder's own coordinates.
  final Offset? Function(Offset global)? folderPointFor;

  const _CTabBar({
    required this.state,
    required this.folderWidget,
    required this.selectedIndex,
    required this.tabItems,
    required this.tabHeight,
    this.outline,
    this.stripClip = 0,
    required this.topRightComposite,
    this.viewHeader = false,
    this.viewHovered,
    required this.onTabSelected,
    required this.onTabClose,
    required this.onMinimize,
    required this.onMaximize,
    this.onTabReorder,
    this.onTabDrop,
    this.onTabDragStarted,
    this.onChevronShowList,
    this.onStripLayout,
    this.stripReportAsked,
    this.dragPointFor,
    this.folderPointFor,
  });

  @override
  State<_CTabBar> createState() => _CTabBarState();
}

class _CTabBarState extends State<_CTabBar> {
  final GlobalKey<_TabDragRowState> _rowState = GlobalKey<_TabDragRowState>();
  // Hover rebuilds the top-right controls alone; a state change would build every tab with them.
  final ValueNotifier<bool> _hoveringTopBar = ValueNotifier<bool>(false);
  // Rebuilds the scrollbar alone: a state change here would build every tab again with it.
  final ValueNotifier<bool> _scrollbarVisible = ValueNotifier<bool>(false);
  // True when the tab row overflows its width (some tabs scroll off-view). Drives the chevron.
  bool _hasOverflow = false;
  Timer? _scrollbarHideTimer;
  late final ScrollController _horizontalScrollController;

  /// How wide the scrolled strip is at least: its viewport's width, as its layout builder last saw it.
  final ValueNotifier<Size> _stripMinWidth = ValueNotifier(Size.zero);

  /// The strips this row built ([_buildHorizontalScrollableTabs]), and which one [_strip] was made for.
  int _stripBuilds = 0;
  int _stripBuilt = -1;
  Widget? _strip;
  /// A native CTabFolder keeps the selected tab in view (`showItem`): where upstream picks which
  /// tabs to show and parks the rest behind the chevron, this strip scrolls to it instead.
  late final StripReveal _reveal;
  final ValueNotifier<bool> _minimizeHovered = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _maximizeHovered = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _closeHovered = ValueNotifier<bool>(false);
  // The controls of a view header that run past the folder are drawn in the overlay, anchored here.
  final LayerLink _headerLink = LayerLink();
  final OverlayPortalController _overflowPortal = OverlayPortalController();
  final ValueNotifier<bool> _overflowHovered = ValueNotifier<bool>(false);
  // How far the tab row ends before the chevron's slot, set as the row lays out.
  final ValueNotifier<double> _trailingGap = ValueNotifier<double>(0);
  bool _isChevronHovered = false;
  int? _hoveredTabIndex;

  /// The pointer over the hovered tab, in global coordinates, for its glow.
  final _tabPointer = ValueNotifier<Offset?>(null);
  final _noPointer = ValueNotifier<Offset?>(null);

  final GlobalKey _overlaidControlsKey = GlobalKey();
  final GlobalKey _tabAreaKey = GlobalKey();

  /// What shows or hides the controls; see [_controlsShown].
  Listenable get _controlsShownListenable => Listenable.merge([
        _hoveringTopBar,
        _overflowHovered,
        if (widget.viewHovered != null) widget.viewHovered!,
        TrackerSession.tracking,
      ]);

  /// The tab row under the overlaid controls, fading out over [fadeWidth] up to where they start
  /// while they are shown over a tab: there is more of it under them.
  Widget _fadingUnderControls(Widget tabs, double fadeWidth) => KeyedSubtree(
        key: _tabAreaKey,
        child: ListenableBuilder(
          listenable: _controlsShownListenable,
          child: tabs,
          builder: (context, tabs) {
            final end = _coveredTabsEnd();
            if (end == null) return tabs!;
            return ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => LinearGradient(
                colors: const [Colors.white, Colors.white, Colors.transparent],
                stops: [
                  0,
                  ((end - fadeWidth) / bounds.width).clamp(0.0, 1.0),
                  (end / bounds.width).clamp(0.0, 1.0),
                ],
              ).createShader(bounds),
              child: tabs,
            );
          },
        ),
      );

  /// Where, across the tab row, the shown overlaid controls start while they cover a tab and no tab
  /// is hovered, as last laid out; null otherwise.
  double? _coveredTabsEnd() {
    if (_hoveredTabIndex != null || !_controlsShown) return null;
    final area = _tabAreaKey.currentContext?.findRenderObject() as RenderBox?;
    final tabs = _rowState.currentState?._row;
    final controls = _overlaidControlsKey.currentContext?.findRenderObject() as RenderBox?;
    if (area == null || tabs == null || controls == null) return null;
    if (!area.attached || !tabs.attached || !controls.attached) return null;
    final controlsLeft = controls.localToGlobal(Offset.zero).dx;
    if (tabs.localToGlobal(Offset(tabs.size.width, 0)).dx <= controlsLeft) return null;
    return controlsLeft - area.localToGlobal(Offset.zero).dx;
  }

  final GlobalKey _overlaidControlsChildKey = GlobalKey();

  /// [controls] drawn over the tab row, cut back from their left edge to where the tabs end while the
  /// pointer is on any tab: the tabs they cover come out on top, so a close button can be pressed.
  /// The cut edge fades in over [fadeWidth]: there is more of the controls under the tabs.
  Widget _yieldingToHoveredTab(Widget controls, double fadeWidth) {
    final cut = _hoveredTabOverlap();
    // Keyed, so the controls keep their state as the fade comes and goes around them.
    final keyed = KeyedSubtree(key: _overlaidControlsChildKey, child: controls);
    return ClipRect(
      key: _overlaidControlsKey,
      clipper: _CutFromLeft(cut),
      child: cut <= 0
          ? keyed
          : ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => LinearGradient(
                colors: const [Colors.transparent, Colors.white],
                stops: [
                  (cut / bounds.width).clamp(0.0, 1.0),
                  ((cut + fadeWidth) / bounds.width).clamp(0.0, 1.0),
                ],
              ).createShader(bounds),
              child: keyed,
            ),
    );
  }

  /// How far the tabs, as last laid out, run under the overlaid controls while one is hovered; 0 when
  /// none is.
  double _hoveredTabOverlap() {
    if (_hoveredTabIndex == null) return 0;
    final tabs = _rowState.currentState?._row;
    final controls = _overlaidControlsKey.currentContext?.findRenderObject() as RenderBox?;
    if (tabs == null || controls == null || !tabs.attached || !controls.attached) return 0;
    return tabs.localToGlobal(Offset(tabs.size.width, 0)).dx - controls.localToGlobal(Offset.zero).dx;
  }

  // The whole bar is built again for a hover change, so only for a real one.
  void _hoverTab(int index) {
    if (_hoveredTabIndex != index) setState(() => _hoveredTabIndex = index);
  }

  void _unhoverTab(int index) {
    if (_hoveredTabIndex == index) setState(() => _hoveredTabIndex = null);
  }
  int? _pendingFrom;
  int? _pendingTo;

  // ctabfolder_topright_auto_hide (on by default): the topRight/chevron/
  // minimize/maximize block auto-hides until hovered and floats on top of the
  // tab row without reserving space. Off, it is always shown and reserves its
  // own width in the tab row instead -- a client relying on an always-visible
  // topRight toolbar needs both effects together, so this is one flag, not two:
  // ctabfolder_visible_controls alone only removes the hover-fade, it does not
  // reserve space.
  bool get _autoHide => getConfigFlags().ctabfolder_topright_auto_hide != false;
  bool get _reserveTopRightSpace => !_autoHide;
  bool get _controlsAlwaysVisible =>
      getConfigFlags().ctabfolder_visible_controls == true ||
      _reserveTopRightSpace ||
      // While overflowing, the chevron is the only way to reach the hidden tabs -- keep it visible.
      _hasOverflow;

  // An application hit-tests a Tracker drop against this block whether it is drawn or not (the
  // Eclipse workbench refuses one over a view tool bar), so it is drawn while a Tracker is open. A
  // view header's block takes the drop for its stack (ViewRails), so it stays as hover leaves it.
  bool get _controlsShown =>
      _controlsAlwaysVisible ||
      _hoveringTopBar.value ||
      (widget.viewHovered?.value ?? false) ||
      _overflowHovered.value ||
      (TrackerSession.tracking.value && !widget.viewHeader);

  /// Which way a view header's controls run past the folder, as Java laid them out: -1 to the left
  /// (a stack on the right rail), 1 to the right (on the left rail), 0 when they fit.
  int get _headerOverflow {
    if (!widget.viewHeader) return 0;
    final control = widget.topRightComposite?.bounds;
    final folder = widget.state.bounds;
    if (control == null || folder == null || control.width <= 0) return 0;
    final place = ViewRails.current.value.places[widget.state.id];
    if (place == null) return 0;
    if (ViewRailPlace.isRight(place)) return control.x < 0 ? -1 : 0;
    return control.x <= 0 && control.x + control.width > 0 ? 1 : 0;
  }

  @override
  void initState() {
    super.initState();
    _overflowPortal.show();
    _horizontalScrollController = ScrollController();
    _reveal = StripReveal(
      strip: _horizontalScrollController,
      selectedTab: () => _rowState.currentState?.tabBox(
          (widget.state.single ?? false) ? 0 : _computeEffectiveSelected(widget.selectedIndex)),
      mounted: () => mounted,
    );
    _reveal.schedule();
    widget.stripReportAsked?.addListener(_reportStrip);
  }

  void _reportStrip() => _rowState.currentState?.scheduleStripReport();

  @override
  void didUpdateWidget(_CTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.stripReportAsked, widget.stripReportAsked)) {
      oldWidget.stripReportAsked?.removeListener(_reportStrip);
      widget.stripReportAsked?.addListener(_reportStrip);
    }
    if (_pendingFrom != null) {
      _pendingFrom = null;
      _pendingTo = null;
    }
    if (widget.selectedIndex != oldWidget.selectedIndex ||
        widget.tabItems.length != oldWidget.tabItems.length) {
      _reveal.schedule();
    }
  }

  @override
  void dispose() {
    widget.stripReportAsked?.removeListener(_reportStrip);
    _scrollbarHideTimer?.cancel();
    _scrollbarVisible.dispose();
    _hoveringTopBar.dispose();
    _tabPointer.dispose();
    _noPointer.dispose();
    _overflowHovered.dispose();
    _minimizeHovered.dispose();
    _maximizeHovered.dispose();
    _closeHovered.dispose();
    _trailingGap.dispose();
    _horizontalScrollController.dispose();
    _stripMinWidth.dispose();
    super.dispose();
  }

  List<CTabItem> _applyPendingReorder(List<CTabItem> tabs) {
    if (_pendingFrom == null || _pendingTo == null) return tabs;
    if (_pendingFrom! >= tabs.length || _pendingTo! >= tabs.length) return tabs;
    final result = List<CTabItem>.from(tabs);
    result.insert(_pendingTo!, result.removeAt(_pendingFrom!));
    return result;
  }

  int _computeEffectiveSelected(int selected) {
    if (_pendingFrom == null || _pendingTo == null) return selected;
    final from = _pendingFrom!;
    final to = _pendingTo!;
    if (selected == from) return to;
    if (from < to && selected > from && selected <= to) return selected - 1;
    if (from > to && selected >= to && selected < from) return selected + 1;
    return selected;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.viewHeader) return _buildBar(context);
    return Theme(data: viewHeaderTheme(Theme.of(context)), child: Builder(builder: _buildBar));
  }

  Widget _buildBar(BuildContext context) {
    final widgetTheme = Theme.of(
      context,
    ).extension<CTabFolderThemeExtension>()!;
    final isSingle = widget.state.single ?? false;

    List<CTabItem> visibleTabs = isSingle
        ? (widget.selectedIndex < widget.tabItems.length
            ? [widget.tabItems[widget.selectedIndex]]
            : [])
        : widget.tabItems;

    return _buildAdvancedTabBar(
      context,
      widgetTheme,
      visibleTabs,
      widget.tabHeight,
      widget.topRightComposite,
    );
  }

  /// A native CTabFolder draws its chevron, minimize and maximize buttons as a ToolBar of its own,
  /// which takes the pointer there: the folder reports no press, release, move or double click over
  /// them.
  Widget _ownToolbarPointer(Widget buttons) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: ControlImpl.pointerTakenBelow,
      onPointerUp: ControlImpl.pointerTakenBelow,
      onPointerMove: ControlImpl.pointerTakenBelow,
      child: buttons,
    );
  }

  Widget _buildAdvancedTabBar(
    BuildContext context,
    CTabFolderThemeExtension widgetTheme,
    List<CTabItem> tabs,
    double? height,
    VComposite? topRightComposite,
  ) {
    final isTabBottom = widget.state.tabPosition == SWT.BOTTOM;
    final showMinimizeButton = widget.state.minimizeVisible ?? false;
    final showMaximizeButton = widget.state.maximizeVisible ?? false;
    final isMinimized = widget.state.minimized ?? false;
    final isMaximized = widget.state.maximized ?? false;
    final topRightAlignment = widget.state.topRightAlignment ?? SWT.RIGHT;

    final displayTabs = _applyPendingReorder(tabs);
    final effectiveSelected = _computeEffectiveSelected(widget.selectedIndex);
    // A single-tab folder draws its selected tab alone, at strip index 0.
    final isSingle = widget.state.single ?? false;
    int folderIndex(int strip) => isSingle ? widget.selectedIndex : strip;

    final tabChildren = displayTabs.asMap().entries.map((entry) {
      final index = entry.key;
      final tab = entry.value;
      // Every tab stays in the row, so the strip Java reads keeps its indices; only the selected one
      // has a width.
      if (widget.viewHeader && index != effectiveSelected) return const SizedBox.shrink();
      return _buildAdvancedTab(
        context: context,
        widgetTheme: widgetTheme,
        isSelected: folderIndex(index) == effectiveSelected,
        isHovered: index == _hoveredTabIndex,
        tab: tab,
        onTap: () => widget.onTabSelected(folderIndex(index)),
        // A view header closes from its controls, beside minimize and maximize.
        onClose: tab.showCloseButton && !widget.viewHeader ? () => widget.onTabClose(tab.vItem) : null,
        isTabBottom: isTabBottom,
        onHoverEnter: () => _hoverTab(index),
        onHoverExit: () => _unhoverTab(index),
      );
    }).toList();

    final tabRowWithDrag = TabDragRow(
      key: _rowState,
      onStripLayout: widget.onStripLayout,
      dragPointFor: widget.dragPointFor,
      folderPointFor: widget.folderPointFor,
      marksDrop: !widget.viewHeader,
      children: tabChildren,
      tabs: displayTabs,
      folderState: widget.state,
      folderWidget: widget.folderWidget,
      tabHeight: widget.tabHeight,
      cutToStrip: (tab, height) => _clipToShownHeight(tab, height, isTabBottom),
      rowWrapper: ctabTabScroll()
          ? (row) => _buildHorizontalScrollableTabs(widgetTheme: widgetTheme, child: row)
          : (row) => ClipRect(child: SizedBox(width: double.infinity, child: row)),
      stripBuilder: ctabTabScroll()
          ? null
          : (key, children) => CompressedTabRow(
                key: key,
                selectedIndex: effectiveSelected,
                onOverflowChanged: _setOverflow,
                onTabsMoved: () => _rowState.currentState?.scheduleStripReport(),
                overflowReserve: _overflowChevronWidth(widgetTheme),
                trailingGap: ctabChevronAfterTabs() ? _trailingGap : null,
                children: children,
              ),
      onReorder: (from, to) {
        setState(() {
          _pendingFrom = from;
          _pendingTo = to;
        });
        widget.onTabReorder?.call(from, to);
      },
      onDrop: widget.onTabDrop,
      onTabDragStarted: widget.onTabDragStarted == null
          ? null
          : (index) => widget.onTabDragStarted!(folderIndex(index)),
      onDragStart: () => setState(() => _hoveredTabIndex = null),
    );

    // Upstream places the chevron right after the last showing tab; its slot at the row's end stays
    // reserved, so the tabs are laid out as wide as they are without it.
    final chevronAfterTabs = ctabChevronAfterTabs() && _showsChevron;
    final scrollableTabs = Expanded(
      child: chevronAfterTabs
          ? Stack(fit: StackFit.passthrough, children: [
              Padding(padding: EdgeInsets.only(right: _chevronWidth(widgetTheme)), child: tabRowWithDrag),
              Positioned(top: 0, right: 0, bottom: 0, child: _buildChevron(widgetTheme)),
            ])
          : tabRowWithDrag,
    );

    // The height the tab row keeps on screen once cut to a fixed tabHeight.
    final double? shownHeight = height == null ? null : height - widget.stripClip;
    final wrappedBounds = shownHeight == null
        ? null
        : _wrappedTopRightBounds(topRightComposite, topRightAlignment, shownHeight);

    final topRightControls = _buildTopRightControls(
      context: context,
      widgetTheme: widgetTheme,
      topRightComposite: wrappedBounds == null ? topRightComposite : null,
      showMinimizeButton: showMinimizeButton,
      showMaximizeButton: showMaximizeButton,
      isMinimized: isMinimized,
      isMaximized: isMaximized,
      alignment: topRightAlignment,
    );

    // ctabfolder_topright_auto_hide=false: the controls sit as a normal Row
    // sibling, so the scrollable tab area shrinks to make room for them -- no tab
    // ever ends up hidden underneath a floating overlay. Default (true): the
    // original Stack overlay, full-width tabs with the (auto-hidden, hover-revealed)
    // controls on top.
    // While overflowing, lay the controls out as a Row sibling so the chevron reserves space
    // and stays clickable, instead of floating over the tab row where clicks get swallowed.
    // Compressed tabs always leave the controls their width, as CTabFolder.getRightItemEdge does.
    final overflow = _headerOverflow;
    final Widget header;
    if (overflow != 0 && Overlay.maybeOf(context) != null) {
      // Wider than the view: drawn over its neighbours from the view's outer edge, where Java placed
      // them, so their menus open under them.
      header = CompositedTransformTarget(
        link: _headerLink,
        child: OverlayPortal(
          controller: _overflowPortal,
          overlayChildBuilder: (_) => _overflowingControls(topRightControls, overflow > 0, height),
          child: Row(children: [scrollableTabs]),
        ),
      );
    } else {
      header = (_reserveTopRightSpace || _hasOverflow || !ctabTabScroll())
          ? Row(children: [scrollableTabs, topRightControls])
          : Stack(
              children: [
                _fadingUnderControls(Row(children: [scrollableTabs]), widgetTheme.coveredTabFadeWidth),
                Positioned(right: 0, top: 0, bottom: 0, child: _yieldingToHoveredTab(topRightControls, widgetTheme.coveredTabFadeWidth)),
              ],
            );
    }

    Widget bar = header;
    double? barHeight = height;
    if (wrappedBounds != null) {
      final (row, rowHeight) = _buildWrappedTopRightRow(
        topRightComposite!,
        wrappedBounds,
        shownHeight!,
        isTabBottom,
        widgetTheme.tabBarBackgroundColor,
      );
      final tabRow = _clipToShownHeight(SizedBox(height: height, child: header), height!, isTabBottom);
      bar = Column(children: isTabBottom ? [row, tabRow] : [tabRow, row]);
      barHeight = shownHeight + rowHeight;
    }

    final strip = MouseRegion(
      // A held button keeps the mouse with the control it was pressed on: a drag passing over the
      // bar reveals none of its controls; the first move after release does.
      onEnter: (_) {
        if (!ActiveDragTracker.isSuppressingHover) _hoveringTopBar.value = true;
      },
      onHover: (_) {
        if (!ActiveDragTracker.isSuppressingHover) _hoveringTopBar.value = true;
      },
      onExit: (_) => _hoveringTopBar.value = false,
      child: _buildTabBarContainer(
        widgetTheme: widgetTheme,
        height: barHeight,
        child: bar,
        isTabBottom: isTabBottom,
        // A wrapped row keeps the bar's page-side edge on screen.
        clipped: wrappedBounds == null ? _clippedEdge(isTabBottom) : EdgeInsets.zero,
      ),
    );
    if (wrappedBounds != null || height == null) return strip;
    return _clipToShownHeight(strip, height, isTabBottom);
  }

  /// A view header's [controls] in the overlay, from the header's left edge rightwards or from its
  /// right edge leftwards.
  Widget _overflowingControls(Widget controls, bool towardRight, double? height) {
    final anchor = towardRight ? Alignment.topLeft : Alignment.topRight;
    return Positioned(
      left: 0,
      top: 0,
      child: CompositedTransformFollower(
        link: _headerLink,
        targetAnchor: anchor,
        followerAnchor: anchor,
        showWhenUnlinked: false,
        // Defers to the controls, which ignore the pointer while hidden: the header under them
        // stays the view's.
        child: MouseRegion(
          opaque: false,
          hitTestBehavior: HitTestBehavior.deferToChild,
          onEnter: (_) => _overflowHovered.value = true,
          onExit: (_) => _overflowHovered.value = false,
          child: IntrinsicWidth(child: SizedBox(height: height, child: controls)),
        ),
      ),
    );
  }

  /// [child], laid out [height] tall, cut on its page side to the tabHeight Java fixed.
  Widget _clipToShownHeight(Widget child, double height, bool isTabBottom) {
    if (widget.stripClip == 0) return child;
    return SizedBox(
      height: height - widget.stripClip,
      child: ClipRect(
        child: OverflowBox(
          alignment: isTabBottom ? Alignment.bottomCenter : Alignment.topCenter,
          minHeight: 0,
          maxHeight: height,
          child: child,
        ),
      ),
    );
  }

  /// Java's bounds for a SWT.WRAP topRight control it moved off the tab row onto a row of its own,
  /// or null while the control sits in the tab row.
  VRectangle? _wrappedTopRightBounds(VComposite? composite, int alignment, double tabRowHeight) {
    final bounds = composite?.bounds;
    if (bounds == null || (alignment & SWT.WRAP) == 0) return null;
    if (widget.state.tabPosition == SWT.BOTTOM) {
      final folder = widget.state.bounds;
      if (folder == null) return null;
      return bounds.y + bounds.height <= folder.height - tabRowHeight ? bounds : null;
    }
    return bounds.y >= tabRowHeight ? bounds : null;
  }

  /// The row a native CTabFolder wraps the topRight control onto, beside the tab row, with the
  /// control drawn at Java's bounds so what Java opens under it lands under it. Returns the row and
  /// its height.
  (Widget, double) _buildWrappedTopRightRow(
    VComposite composite,
    VRectangle bounds,
    double tabRowHeight,
    bool isTabBottom,
    Color backgroundColor,
  ) {
    final controlHeight = bounds.height.toDouble();
    final double top;
    final double rowHeight;
    if (isTabBottom) {
      final folderHeight = widget.state.bounds!.height.toDouble();
      top = 0;
      rowHeight = math.max(controlHeight, folderHeight - tabRowHeight - bounds.y);
    } else {
      top = math.max(0, bounds.y - tabRowHeight);
      rowHeight = top + controlHeight;
    }
    final row = SizedBox(
      height: rowHeight,
      child: Stack(
        children: [
          Positioned(
            left: bounds.x.toDouble(),
            top: top,
            width: bounds.width.toDouble(),
            height: controlHeight,
            child: _buildTopRightComposite(composite, backgroundColor: backgroundColor),
          ),
        ],
      ),
    );
    return (row, rowHeight);
  }

  Widget _buildAdvancedTab({
    required BuildContext context,
    required CTabFolderThemeExtension widgetTheme,
    required bool isSelected,
    required bool isHovered,
    required CTabItem tab,
    required VoidCallback onTap,
    VoidCallback? onClose,
    required bool isTabBottom,
    required VoidCallback onHoverEnter,
    required VoidCallback onHoverExit,
  }) {
    final showUnselectedClose = widget.state.unselectedCloseVisible ?? false;
    final shouldShowClose =
        (onClose != null) && (isSelected || showUnselectedClose);

    final showUnselectedImage = widget.state.unselectedImageVisible ?? false;
    final showSelectedImage = widget.state.selectedImageVisible ?? true;
    final shouldShowImage =
        (isSelected && showSelectedImage) ||
        (!isSelected && showUnselectedImage);

    final showHighlight = widget.state.highlightEnabled ?? false;
    final enabled = widget.state.enabled ?? false;
    final compressTo = ctabTabScroll()
        ? null
        : widget.state.minimumCharacters ?? ctabDefaultMinimumCharacters;
    final useDefaultTheme = getConfigFlags().theme_name == null;
    final active = showHighlight && (widget.state.highlight ?? false);

    final resolvedSelectionBackground = getBackgroundColor(
      background: widget.state.selectionBackground,
      defaultColor: widgetTheme.tabSelectedBackgroundColor,
    ) ?? widgetTheme.tabSelectedBackgroundColor;
    final resolvedSelectionForeground = getForegroundColor(
      context: context,
      foreground: widget.state.selectionForeground,
      defaultColor: widgetTheme.tabSelectedTextColor,
      minContrast: widgetTheme.minTextContrast,
      background: resolvedSelectionBackground,
    );

    final themeTextColor = getCTabTextColor(
      widgetTheme,
      isSelected,
      enabled,
      resolvedSelectionForeground: resolvedSelectionForeground,
      isHovered: isHovered,
    );
    // The folder's own colours win over the theme's when the application set them.
    final textColor = getForegroundColor(
      foreground: widget.state.foreground,
      defaultColor: themeTextColor,
      context: context,
      minContrast: widgetTheme.minTextContrast,
    );
    final themeBackground = getCTabBackgroundColor(
      widgetTheme,
      isSelected,
      enabled,
      resolvedSelectionBackground: resolvedSelectionBackground,
      useDefaultTheme: useDefaultTheme,
      isHovered: isHovered,
    );
    final backgroundColor = isSelected
        ? themeBackground
        : (getBackgroundColor(
              background: _rowBackground,
              defaultColor: themeBackground,
              context: context,
            ) ??
            themeBackground);
    final borderColor = getCTabBorderColor(widgetTheme, enabled, isHovered: isHovered);
    final textStyle = getTextStyle(
      context: context,
      font: widget.state.font,
      textColor: textColor,
      baseTextStyle: getCTabTextStyle(widgetTheme, isSelected, enabled),
    );

    final selectionBarSide = BorderSide(
      color: backgroundColor,
      width: (widget.state.selectionBarThickness != null && widget.state.selectionBarThickness! > 0)
          ? widget.state.selectionBarThickness!.toDouble()
          : widgetTheme.tabSelectedBorderWidth,
    );
    final outline = widget.outline;
    final highlightSide = isSelected && enabled && showHighlight
        ? BorderSide(color: widgetTheme.tabHighlightColor, width: widgetTheme.tabHighlightBorderWidth)
        : null;
    // Outlined, the selected tab is closed on three sides and open into its page; every other tab
    // carries the outline along the strip's page-side edge.
    final Border? outlined = outline == null
        ? null
        : isSelected
        ? Border(
            left: outline,
            right: outline,
            top: isTabBottom ? selectionBarSide : highlightSide ?? outline,
            bottom: isTabBottom ? highlightSide ?? outline : selectionBarSide,
          )
        : Border(
            right: BorderSide(color: borderColor, width: widgetTheme.tabBorderWidth),
            top: isTabBottom ? outline : BorderSide.none,
            bottom: isTabBottom ? BorderSide.none : outline,
          );
    final border = outlined ?? Border(
      top: !isTabBottom && isSelected && enabled && showHighlight
          ? BorderSide(
              color: widgetTheme.tabHighlightColor,
              width: widgetTheme.tabHighlightBorderWidth,
            )
          : isTabBottom && isSelected && enabled
          ? BorderSide(
              color: backgroundColor,
              width:
                  (widget.state.selectionBarThickness != null &&
                      widget.state.selectionBarThickness! > 0)
                  ? widget.state.selectionBarThickness!.toDouble()
                  : widgetTheme.tabSelectedBorderWidth,
            )
          : isTabBottom
          ? BorderSide(
              color: borderColor,
              width: widgetTheme.tabBorderWidth,
            )
          : BorderSide.none,
      right: BorderSide(
        color: borderColor,
        width: widgetTheme.tabBorderWidth,
      ),
      left: isSelected && enabled
          ? BorderSide(
              color: borderColor,
              width: widgetTheme.tabBorderWidth,
            )
          : BorderSide.none,
      bottom: !isTabBottom && isSelected && enabled
          ? BorderSide(
              color: backgroundColor,
              width:
                  (widget.state.selectionBarThickness != null &&
                      widget.state.selectionBarThickness! > 0)
                  ? widget.state.selectionBarThickness!.toDouble()
                  : widgetTheme.tabSelectedBorderWidth,
            )
          : !isTabBottom
          ? BorderSide(
              color: borderColor,
              width: widgetTheme.tabBorderWidth,
            )
          : isTabBottom && isSelected && enabled && showHighlight
          ? BorderSide(
              color: widgetTheme.tabHighlightColor,
              width: widgetTheme.tabHighlightBorderWidth,
            )
          : BorderSide.none,
    );

    final pill = pillTabs && outline == null;
    final colorScheme = Theme.of(context).colorScheme;
    final pillStrong = active || !showHighlight;
    final Decoration? pillDecoration = !pill
        ? null
        : pillTabDecoration(
            colorScheme,
            selected: isSelected,
            strong: pillStrong,
            hovered: isHovered,
            enabled: enabled,
            selectionFill: widget.state.selectionBackground == null ? null : resolvedSelectionBackground,
            selectionImage: _buildSelectionBgImage(),
          );
    final tabBorder = pill ? const Border() : border;
    final pillInset = pillTabInsetInCutStrip(widget.stripClip) + _clippedEdge(isTabBottom);

    Widget tabBody = QuietAnimatedContainer(
          duration: widgetTheme.hoverRevealDuration,
          curve: Curves.easeOut,
          height: double.infinity,
          padding: EdgeInsets.symmetric(
            horizontal: widgetTheme.tabHorizontalPadding,
            vertical: widgetTheme.tabVerticalPadding,
          ).add(tabBorder.dimensions),
          decoration: pill
              ? const BoxDecoration()
              : BoxDecoration(
            color: backgroundColor,
            borderRadius: isTabBottom
                ? BorderRadius.only(
                    bottomLeft: Radius.circular(widgetTheme.tabBorderRadius),
                    bottomRight: Radius.circular(widgetTheme.tabBorderRadius),
                  )
                : BorderRadius.only(
                    topLeft: Radius.circular(widgetTheme.tabBorderRadius),
                    topRight: Radius.circular(widgetTheme.tabBorderRadius),
                  ),
            image: isSelected && enabled ? _buildSelectionBgImage() : null,
          ),
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              if (pill)
                Positioned.fill(
                  left: -widgetTheme.tabHorizontalPadding + pillInset.left,
                  right: -widgetTheme.tabHorizontalPadding + pillInset.right,
                  top: pillInset.top,
                  bottom: pillInset.bottom,
                  child: QuietAnimatedContainer(
                    duration: widgetTheme.hoverRevealDuration,
                    curve: Curves.easeOut,
                    decoration: pillDecoration,
                    child: enabled ? PillGlow(pointer: isHovered ? _tabPointer : _noPointer) : null,
                  ),
                ),
              Transform.translate(
            offset: _clippedEdgeShift(isTabBottom) +
                Offset(0, (tabBorder.bottom.width - tabBorder.top.width) / 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _shrinkable(compressTo, tab.customContent != null
                    ? TabItemContextProvider(
                        isSelected: isSelected,
                        isEnabled: enabled,
                        isActive: isSelected && enabled && active,
                        isDimmed: isSelected && enabled && showHighlight && !active,
                        compressMinimumCharacters: compressTo,
                        child: tab.customContent!,
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (tab.image != null && shouldShowImage)
                            Padding(
                              padding: EdgeInsets.only(
                                bottom: widgetTheme.tabIconBottomPadding,
                                right: widgetTheme.tabIconTextSpacing,
                              ),
                              child: FutureBuilder<Widget?>(
                                future: ImageUtils.buildVImageAsync(
                                  VImage()..filename = tab.image,
                                  size: widgetTheme.tabIconSize,
                                  color: textColor,
                                ),
                                builder: (context, snapshot) {
                                  final resolved = snapshot.data;
                                  if (resolved != null) return resolved;
                                  if (snapshot.connectionState !=
                                      ConnectionState.done) {
                                    return SizedBox(
                                      width: widgetTheme.tabIconSize,
                                      height: widgetTheme.tabIconSize,
                                    );
                                  }
                                  return Image.file(
                                    File(tab.image!),
                                    width: widgetTheme.tabIconSize,
                                    height: widgetTheme.tabIconSize,
                                    fit: BoxFit.contain,
                                  );
                                },
                              ),
                            ),
                          _shrinkable(compressTo, Padding(
                            padding: EdgeInsets.only(
                              bottom: widgetTheme.tabTextBottomPadding,
                            ),
                            child: compressTo == null
                                ? Text(
                                    _getTabText(tab.label),
                                    style: textStyle?.copyWith(color: textColor) ??
                                        TextStyle(color: textColor),
                                  )
                                : ShrinkableTabLabel(
                                    tab.label,
                                    style: textStyle?.copyWith(color: textColor) ??
                                        TextStyle(color: textColor),
                                    minimumCharacters: compressTo,
                                  ),
                          )),
                        ],
                      )),
                if (shouldShowClose || tab.showDirty) ...[
                  SizedBox(width: widgetTheme.tabCloseButtonSpacing),
                  _CloseOrDirty(
                    dirty: tab.showDirty,
                    onClose: shouldShowClose ? onClose : null,
                    enabled: enabled,
                    iconSize: widgetTheme.tabCloseIconSize,
                    closeColor: getCTabCloseButtonColor(widgetTheme, isSelected),
                    dotColor: textColor.withAlpha(isSelected ? 190 : 140),
                    bottomPadding: widgetTheme.tabCloseIconBottomPadding,
                  ),
                ],
              ],
            ),
              ),
            ],
          ),
        );

    return tagSemantics(tab.vItem, MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      // A held button keeps the mouse with the control it was pressed on, so a drag passing over
      // the tabs lights none of them; the first move after release does.
      onEnter: (e) {
        if (ActiveDragTracker.isSuppressingHover) return;
        _tabPointer.value = e.position;
        onHoverEnter();
      },
      onHover: (e) {
        if (ActiveDragTracker.isSuppressingHover) return;
        _tabPointer.value = e.position;
        if (!isHovered) onHoverEnter();
      },
      onExit: (_) => onHoverExit(),
      child: GestureDetector(
        onTap: onTap,
        child: CustomPaint(
          foregroundPainter: _RectangularSides(
            tabBorder,
            clipped: outline == null ? EdgeInsets.zero : _clippedEdge(isTabBottom),
            ring: pill ? null : getCTabFocusRingSide(
              widgetTheme,
              selected: isSelected,
              enabled: enabled,
              active: active,
            ),
          ),
          child: tabBody,
        ),
      ),
    ));
  }

  Widget _buildChevron(CTabFolderThemeExtension widgetTheme) => ChevronAfterTabs(
        trailingGap: _trailingGap,
        child: _ownToolbarPointer(_inShownStrip(_buildChevronButton(widgetTheme))),
      );

  Widget _buildChevronButton(CTabFolderThemeExtension widgetTheme) {
    return tagSemantics(null, MouseRegion(
      onEnter: (_) => setState(() => _isChevronHovered = true),
      onExit: (_) => setState(() => _isChevronHovered = false),
      cursor: SystemMouseCursors.click,
      child: Builder(builder: (buttonContext) => GestureDetector(
        onTap: () => _handleChevronTap(buttonContext, widgetTheme),
        child: Container(
          width: _chevronWidth(widgetTheme),
          height: double.infinity,
          padding: EdgeInsets.symmetric(
            horizontal: widgetTheme.controlButtonHorizontalPadding,
          ),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _isChevronHovered
                ? widgetTheme.controlButtonHoverColor.withOpacity(0.1)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Icon(
            Icons.expand_more,
            size: widgetTheme.controlButtonSize,
            color: widgetTheme.controlButtonColor,
          ),
        ),
      )),
    ), id: 'chevron:${widget.state.swt}/${widget.state.id}');
  }

  /// Native SWT's showChevron: chevronVisible (default true) and either forced on or overflowing.
  bool get _showsChevron =>
      !widget.viewHeader &&
      (widget.state.chevronVisible ?? true) &&
      ((widget.state.showChevron ?? false) || _hasOverflow);

  double _chevronWidth(CTabFolderThemeExtension widgetTheme) =>
      widgetTheme.controlButtonSize + 2 * widgetTheme.controlButtonHorizontalPadding;

  /// The chevron's width while it shows only because the tabs overflow, else 0.
  double _overflowChevronWidth(CTabFolderThemeExtension widgetTheme) =>
      _showsChevron && !(widget.state.showChevron ?? false) ? _chevronWidth(widgetTheme) : 0;

  void _handleChevronTap(BuildContext buttonContext, CTabFolderThemeExtension widgetTheme) {
    widget.onChevronShowList?.call(buttonContext, widgetTheme);
  }

  /// The controls row gives its children unbounded width, and the toolbar's own row fills whatever
  /// it gets: unbounded, it cannot be laid out, and neither can the strip or the page below it.
  /// The width Java gave the control bounds it, and arrives on the control's own channel.
  Widget _buildTopRightComposite(VComposite composite, {Color? backgroundColor}) {
    return ListenableBuilder(
      listenable: VRegistry.instance.boundsChangesAt([VRegistry.keyOf(composite)]),
      builder: (context, toolbar) {
        final bounds = composite.bounds;
        return SizedBox(width: hasBounds(bounds) ? bounds!.width.toDouble() : 0, child: toolbar);
      },
      child: ToolbarComposite(value: composite, backgroundColor: backgroundColor),
    );
  }

  Widget _buildControlButton({
    required BuildContext context,
    required CTabFolderThemeExtension widgetTheme,
    required String semanticsId,
    required IconData icon,
    required VoidCallback onTap,
    required bool isHovered,
    required ValueChanged<bool> onHoverChanged,
    bool enabled = true,
  }) {
    return _inShownStrip(tagSemantics(null, MouseRegion(
      onEnter: (_) {
        onHoverChanged(true);
      },
      onExit: (_) {
        onHoverChanged(false);
      },
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          // The min/max and chevron buttons are no Tab stops of their own: Tab stops on the folder.
          canRequestFocus: false,
          onTap: enabled ? onTap : null,
          splashColor: widgetTheme.controlButtonHoverColor.withOpacity(0.3),
          highlightColor: widgetTheme.controlButtonHoverColor.withOpacity(0.2),
          borderRadius: BorderRadius.circular(4),
          child: Container(
            height: double.infinity,
            padding: EdgeInsets.symmetric(
              horizontal: widgetTheme.controlButtonHorizontalPadding,
            ),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isHovered
                  ? widgetTheme.controlButtonHoverColor.withOpacity(0.1)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Icon(
              icon,
              size: widgetTheme.controlButtonSize,
              color: widgetTheme.controlButtonColor,
            ),
          ),
        ),
      ),
    ), id: semanticsId));
  }


  Widget _buildHorizontalScrollableTabs({
    required CTabFolderThemeExtension widgetTheme,
    required Widget child,
  }) {
    final generation = ++_stripBuilds;
    return TimedLayoutBuilder(
      builder: (context, constraints) {
        // Re-measure overflow after each frame (a toggled _hasOverflow rebuilds this subtree).
        WidgetsBinding.instance.addPostFrameCallback((_) => _checkOverflow());
        // The width only sets how wide the strip is at least, which its box reads when laid out: a
        // folder resized at every step of a sash drag lays the strip out again without building
        // its scroll view, scrollbar and listeners again.
        _stripMinWidth.value = Size(constraints.maxWidth, 0);
        if (generation == _stripBuilt) return _strip!;
        _stripBuilt = generation;
        return _strip = NotificationListener<SizeChangedLayoutNotification>(
          // The row widens as tab icons load async without rebuilding this ancestor, so
          // re-measure on each size change instead of relying on a one-shot check.
          onNotification: (notification) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _checkOverflow());
            // A tab that changes width moves the ones after it without rebuilding the row.
            _rowState.currentState?.scheduleStripReport();
            return false;
          },
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (notification) {
              if (!_reveal.revealing) {
                _showScrollbar();
                _hideScrollbarAfterDelay(widgetTheme.scrollbarHideDelay);
              }
              // Scrolling moves the tabs without rebuilding the row, so the row is asked to say
              // where they are once this frame has painted them at the new offset.
              _rowState.currentState?.scheduleStripReport();
              return false;
            },
            child: MouseRegion(
              // A held button keeps the mouse with the control it was pressed on: a drag passing
              // over the strip does not reveal its scrollbar.
              onEnter: (_) {
                if (!ActiveDragTracker.isSuppressingHover) _showScrollbar();
              },
              onExit: (_) {
                _hideScrollbarAfterDelay(widgetTheme.scrollbarHideDelay);
              },
              child: Listener(
                onPointerDown: (_) {
                  _showScrollbar();
                },
                onPointerSignal: (event) => wheelStrip(_horizontalScrollController, event),
                child: ValueListenableBuilder<bool>(
                  valueListenable: _scrollbarVisible,
                  builder: (context, visible, strip) => Scrollbar(
                    controller: _horizontalScrollController,
                    thumbVisibility: visible,
                    thickness: widgetTheme.tabScrollbarThickness,
                    child: strip!,
                  ),
                  child: SingleChildScrollView(
                    controller: _horizontalScrollController,
                    scrollDirection: Axis.horizontal,
                    child: AtLeast(
                      size: _stripMinWidth,
                      child: SizeChangedLayoutNotifier(child: child),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // Surface the chevron once the tab row is wider than its viewport (read from the scroll
  // controller, since web-mode Java can't measure the viewport).
  void _checkOverflow() {
    if (!mounted) return;
    final position = _horizontalScrollController.hasClients
        ? _horizontalScrollController.position
        : null;
    final overflow = position != null &&
        position.hasContentDimensions &&
        position.maxScrollExtent > 0.5;
    if (overflow != _hasOverflow) {
      setState(() => _hasOverflow = overflow);
    }
    // A strip that starts to overflow, narrows, or has a tab grow (a dirty marker, the bold label
    // of an active folder) can leave the selected tab out.
    _reveal.metricsChanged();
  }

  void _setOverflow(bool overflow) {
    if (mounted && overflow != _hasOverflow) setState(() => _hasOverflow = overflow);
  }

  void _hideScrollbarAfterDelay(Duration delay) {
    _scrollbarHideTimer?.cancel();
    _scrollbarHideTimer = Timer(delay, () {
      if (mounted) _scrollbarVisible.value = false;
    });
  }

  // Only a strip wider than its viewport has a thumb to show; revealing one otherwise animates a
  // scrollbar that paints nothing.
  void _showScrollbar() {
    if (!_hasOverflow) return;
    _scrollbarHideTimer?.cancel();
    _scrollbarVisible.value = true;
  }

  /// The part of the laid-out strip the folder clips off on its page side.
  EdgeInsets _clippedEdge(bool isTabBottom) => isTabBottom
      ? EdgeInsets.only(top: widget.stripClip)
      : EdgeInsets.only(bottom: widget.stripClip);

  /// How far a tab's content moves to sit in the middle of what stays of the row after the cut.
  Offset _clippedEdgeShift(bool isTabBottom) =>
      Offset(0, (isTabBottom ? 1 : -1) * widget.stripClip / 2);

  /// A control beside the tabs, kept to what stays of the row after the cut.
  Widget _inShownStrip(Widget control) =>
      Padding(padding: _clippedEdge(widget.state.tabPosition == SWT.BOTTOM), child: control);

  Widget _buildTabBarContainer({
    required CTabFolderThemeExtension widgetTheme,
    required double? height,
    required Widget child,
    required bool isTabBottom,
    EdgeInsets? clipped,
  }) {
    final borderVisible = widget.state.borderVisible ?? true;
    final outline = widget.outline;
    final decoration = BoxDecoration(
      // The band the tabs sit on is the folder's own ground: an application that coloured the
      // CTabFolder expects it here, not just behind the selected tab.
      color: TranslucentChrome.of(context)
          ? Colors.transparent
          : getBackgroundColor(
                background: _rowBackground,
                defaultColor: widgetTheme.tabBarBackgroundColor,
                context: context,
              ) ??
              widgetTheme.tabBarBackgroundColor,
      border: borderVisible && !pillTabs && outline == null
          ? (isTabBottom
                ? Border(
                    top: BorderSide(
                      color: widgetTheme.tabBarBorderColor,
                      width: widgetTheme.tabBorderWidth,
                    ),
                  )
                : Border(
                    bottom: BorderSide(
                      color: widgetTheme.tabBarBorderColor,
                      width: widgetTheme.tabBorderWidth,
                    ),
                  ))
          : null,
    );

    // Pill tabs sit on a strip a line separates from the page, painted over it so the tabs keep
    // the height Java measured. It spans the page only, between the frame's sides, and runs along
    // the edge that stays visible when the strip is cut.
    final stripLineSide = BorderSide(color: widgetTheme.tabBarBorderColor, width: pillStripLineWidth);
    final frameInset = ctabFolderBodyBorderWidth(widget.state.style);
    final CustomPainter? stripLine = pillTabs && outline == null
        ? _RectangularSides(
            isTabBottom ? Border(top: stripLineSide) : Border(bottom: stripLineSide),
            clipped: (clipped ?? _clippedEdge(isTabBottom)) +
                EdgeInsets.symmetric(horizontal: frameInset),
          )
        : null;

    // Painted under the tabs, so the selected tab's own ground leaves it open into its page.
    if (outline != null) {
      child = CustomPaint(
        painter: _RectangularSides(
          Border(
            top: isTabBottom ? outline : BorderSide.none,
            bottom: isTabBottom ? BorderSide.none : outline,
          ),
          clipped: clipped ?? _clippedEdge(isTabBottom),
        ),
        child: child,
      );
    }

    if (stripLine != null) child = CustomPaint(foregroundPainter: stripLine, child: child);

    if (height != null) {
      return Container(height: height, decoration: decoration, child: child);
    }

    return IntrinsicHeight(child: Container(decoration: decoration, child: child));
  }

  /// The application's background for the tab row, or null for the theme's. A folder showing its own
  /// minimize or maximize control is a workbench stack: its row takes the theme's colour, as those
  /// controls do, and not the one the workbench's styling gives every stack.
  VColor? get _rowBackground =>
      (widget.state.minimizeVisible ?? false) || (widget.state.maximizeVisible ?? false)
          ? null
          : widget.state.background;

  /// [child] free to shrink below its natural width when the strip compresses its tabs.
  static Widget _shrinkable(int? compressTo, Widget child) =>
      compressTo == null ? child : Flexible(child: child);

  String _getTabText(String label) {
    final minChars = widget.state.minimumCharacters;
    if (minChars != null && minChars > 0 && label.length > minChars) {
      return '${label.substring(0, minChars)}...';
    }
    return label;
  }

  DecorationImage? _buildSelectionBgImage() {
    final image = widget.state.selectionBgImage;
    if (image == null) return null;

    if (image.filename != null && image.filename!.isNotEmpty) {
      try {
        return DecorationImage(
          image: FileImage(File(image.filename!)),
          fit: BoxFit.cover,
        );
      } catch (e) {
        return null;
      }
    }

    return null;
  }

  /// Runs a folder control's action. In a view header it relayouts the header under the pointer,
  /// and a MouseRegion rebuilt away gets no exit, so the hover is dropped here; the next move over
  /// the header sets it.
  void _afterControl(VoidCallback action) {
    if (widget.viewHeader) {
      _hoveringTopBar.value = false;
      _overflowHovered.value = false;
      widget.viewHovered?.value = false;
    }
    action();
  }

  /// The selected view's index when this is a view header and the view can be closed: its close
  /// button sits beside minimize and maximize instead of on the title.
  int? _headerCloseIndex() {
    if (!widget.viewHeader) return null;
    final selected = _computeEffectiveSelected(widget.selectedIndex);
    final tabs = widget.tabItems;
    if (selected < 0 || selected >= tabs.length || !tabs[selected].showCloseButton) return null;
    return selected;
  }

  /// The width Java leaves between the topRight control and the folder's right edge, or 0 when it
  /// does not place the control from that edge.
  double _javaTrailingWidth(VComposite? topRightComposite, int alignment) {
    final folder = widget.state.bounds;
    final control = topRightComposite?.bounds;
    if (folder == null || control == null) return 0;
    if ((alignment & SWT.FILL) != 0 || alignment == SWT.CENTER) return 0;
    final trailing = folder.width - (control.x + control.width);
    return trailing > 0 ? trailing.toDouble() : 0;
  }

  Widget _buildTopRightControls({
    required BuildContext context,
    required CTabFolderThemeExtension widgetTheme,
    required VComposite? topRightComposite,
    required bool showMinimizeButton,
    required bool showMaximizeButton,
    required bool isMinimized,
    required bool isMaximized,
    required int alignment,
  }) {
    final showChevron = _showsChevron && !ctabChevronAfterTabs();
    final closeIndex = _headerCloseIndex();
    final closeItem = closeIndex == null ? null : widget.tabItems[closeIndex].vItem;
    final hasControls =
        topRightComposite != null || showMinimizeButton || showMaximizeButton ||
        showChevron || closeIndex != null;
    if (!hasControls) return const SizedBox.shrink();

    final scaled = ListenableBuilder(
      listenable: Listenable.merge(
          [
            _hoveringTopBar,
            _minimizeHovered,
            _maximizeHovered,
            _closeHovered,
            _overflowHovered,
            if (widget.viewHovered != null) widget.viewHovered!,
            TrackerSession.tracking,
          ]),
      builder: (context, _) {
        final controls = Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showChevron)
              _buildChevron(widgetTheme),
            if (topRightComposite != null)
              _inShownStrip(_buildTopRightComposite(
                topRightComposite,
                backgroundColor: widgetTheme.tabBarBackgroundColor,
              )),
            // Java packs the folder's own buttons to the right of the topRight control and places the
            // control from that edge; the buttons take the same room here, so the control is drawn where
            // toDisplay() says it is.
            _ownToolbarPointer(ConstrainedBox(
              constraints: BoxConstraints(
                  minWidth: _headerOverflow != 0 ? 0 : _javaTrailingWidth(topRightComposite, alignment)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                if (showMinimizeButton)
                  Builder(
                    builder: (context) {
                      final isVisible = _controlsShown;
                      return _buildControlButton(
                        context: context,
                        widgetTheme: widgetTheme,
                        semanticsId: 'minimize:${widget.state.swt}/${widget.state.id}',
                        icon: isMinimized ? Icons.maximize : Icons.minimize,
                        onTap: isVisible ? () => _afterControl(widget.onMinimize) : () {},
                        isHovered: _minimizeHovered.value,
                        onHoverChanged: (hovered) {
                          _minimizeHovered.value = hovered;
                        },
                        enabled: true,
                      );
                    },
                  ),
                if (showMaximizeButton)
                  Builder(
                    builder: (context) {
                      final isVisible = _controlsShown;
                      return _buildControlButton(
                        context: context,
                        widgetTheme: widgetTheme,
                        semanticsId: 'maximize:${widget.state.swt}/${widget.state.id}',
                        icon: isMaximized ? Icons.fullscreen_exit : Icons.fullscreen,
                        onTap: isVisible ? () => _afterControl(widget.onMaximize) : () {},
                        isHovered: _maximizeHovered.value,
                        onHoverChanged: (hovered) {
                          _maximizeHovered.value = hovered;
                        },
                        enabled: true,
                      );
                    },
                  ),
                if (closeItem != null)
                  Builder(
                    builder: (context) {
                      final isVisible = _controlsShown;
                      return _buildControlButton(
                        context: context,
                        widgetTheme: widgetTheme,
                        semanticsId: 'close:${widget.state.swt}/${widget.state.id}',
                        icon: Icons.close,
                        onTap: isVisible ? () => _afterControl(() => widget.onTabClose(closeItem)) : () {},
                        isHovered: _closeHovered.value,
                        onHoverChanged: (hovered) {
                          _closeHovered.value = hovered;
                        },
                        enabled: true,
                      );
                    },
                  ),
                ],
              ),
            )),
          ],
        );

        final isControlsVisible = _controlsShown;

        final revealWidget = _HoverReveal(
          visible: isControlsVisible,
          revealDuration: widgetTheme.hoverRevealDuration,
          hideDuration: widgetTheme.hoverHideDuration,
          child: Align(
            alignment: Alignment.topRight,
            // Opacity alone doesn't stop hit-testing: while faded out (not hovering)
            // this box still sat on top of the Stack and swallowed clicks meant for
            // a tab hidden underneath it. Only block pointers while genuinely hidden.
            child: IgnorePointer(
              ignoring: !isControlsVisible,
              child: Container(
                height: double.infinity,
                decoration: BoxDecoration(
                  color: widgetTheme.tabBarBackgroundColor,
                  boxShadow: [
                    BoxShadow(
                      color: widgetTheme.topRightControlsShadowColor.withOpacity(
                        widgetTheme.topRightControlsShadowOpacity,
                      ),
                      blurRadius: widgetTheme.topRightControlsShadowBlurRadius,
                      offset: widgetTheme.topRightControlsShadowOffset,
                    ),
                  ],
                ),
                child: controls,
              ),
            ),
          ),
        );

        return Transform.scale(
          scale: widgetTheme.controlButtonScale,
          alignment: Alignment.topRight,
          child: revealWidget,
        );
      },
    );

    if (alignment == SWT.CENTER) {
      return Expanded(child: Center(child: scaled));
    } else {
      return scaled;
    }
  }
}

/// Where a dragged tab would land, drawn on the folder that would receive it.
///
/// Caret heads, not a bare rule: the mark sits in the gap between two tabs, and a plain line there
/// reads as a tab border as easily as an insertion point. The heads overhang the row, so the width
/// is wider than the bar and the marker is positioned by its bar rather than by its box.
class CTabInsertionMarker extends StatelessWidget {
  const CTabInsertionMarker({super.key, required this.color, required this.shown});

  final Color color;

  /// Whether the marker is drawn: a drag over the strip shows it, and it stays mounted otherwise.
  final ValueListenable<bool> shown;

  static const double barWidth = 3;
  static const double caretWidth = 4;
  static const double caretHeight = 4;

  /// How far left of the insertion point the widget starts, its bar being what must land there.
  static const double overhang = caretWidth + barWidth / 2;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: caretWidth * 2 + barWidth,
        child: CustomPaint(painter: _CTabInsertionMarkerPainter(color, shown)),
      );
}

class _CTabInsertionMarkerPainter extends CustomPainter {
  _CTabInsertionMarkerPainter(this.color, this.shown) : super(repaint: shown);

  final Color color;
  final ValueListenable<bool> shown;

  @override
  void paint(Canvas canvas, Size size) {
    if (!shown.value) return;
    final paint = Paint()..color = color;
    final centre = size.width / 2;
    final half = CTabInsertionMarker.barWidth / 2;
    canvas.drawRect(
      Rect.fromLTRB(centre - half, 0, centre + half, size.height),
      paint,
    );
    const caret = CTabInsertionMarker.caretWidth;
    const height = CTabInsertionMarker.caretHeight;
    canvas.drawPath(
      Path()
        ..moveTo(centre - caret - half, 0)
        ..lineTo(centre + caret + half, 0)
        ..lineTo(centre, height)
        ..close(),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(centre - caret - half, size.height)
        ..lineTo(centre + caret + half, size.height)
        ..lineTo(centre, size.height - height)
        ..close(),
      paint,
    );
  }

  @override
  bool shouldRepaint(_CTabInsertionMarkerPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Marks a tab's close button, so the strip report can find where it is drawn.
const _tabCloseButton = #ctabCloseButton;

/// The render boxes a tab and its close button are drawn by, and whether its label is drawn
/// shortened.
class DrawnTab {
  final RenderBox tab;
  final RenderBox? close;
  final bool shortened;

  const DrawnTab(this.tab, this.close, {this.shortened = false});
}

/// Where each of [tabs] is drawn in [folder], as `x,width` pairs in the folder's own coordinates -
/// what `CTabFolder.getItem(Point)` is asked about, and how the workbench decides which view a drag
/// picked up - then, after a `;`, each tab's close button as `x,y,width,height` (zeros for a tab
/// drawn without one), then, after another `;`, the part of the strip that is shown as `x,width`:
/// the scrolled viewport, which ends where the chevron and the top-right controls begin (empty when
/// there is none), then, after another `;`, a `1` for each tab whose label is drawn shortened and a
/// `0` for the others, then, after another `;`, the folder's width, then, after another `;`, the
/// `stripLayoutSeq` of the value drawn: Java lays the tabs out again on its own, so it uses a report
/// only when both still match its own.
///
/// Null when a tab cannot be placed: a folder laid out under unbounded constraints for a frame has
/// an infinite size, and aligning its children in it puts NaN in every offset below it.
@visibleForTesting
String? stripReport(RenderBox folder, List<DrawnTab> tabs, {int layoutSeq = 0}) {
  if (!folder.size.width.isFinite) return null;
  final strip = <String>[];
  final close = <String>[];
  final shortened = <String>[];
  for (final tab in tabs) {
    final local = _rectIn(folder, tab.tab);
    final button = tab.close == null ? null : _rectIn(folder, tab.close!);
    if (!local.isFinite || (button != null && !button.isFinite)) return null;
    strip.add('${local.left.round()},${local.width.round()}');
    close.add(button == null
        ? '0,0,0,0'
        : '${button.left.round()},${button.top.round()},'
            '${button.width.round()},${button.height.round()}');
    shortened.add(tab.shortened ? '1' : '0');
  }
  final Object? viewport = tabs.isEmpty ? null : _shownStrip(tabs.first.tab);
  var shown = '';
  if (viewport is RenderBox && viewport.hasSize) {
    final area = _rectIn(folder, viewport);
    if (!area.isFinite) return null;
    shown = '${area.left.round()},${area.width.round()}';
  }
  return '${strip.join(',')};${close.join(',')};$shown;${shortened.join(',')};${folder.size.width.round()};$layoutSeq';
}

/// The box that bounds the shown tabs: the scrolled viewport, or a compressed row, which ends where
/// the chevron begins and parks the tabs that do not fit past that end.
RenderObject? _shownStrip(RenderBox tab) {
  for (RenderObject? node = tab.parent; node != null; node = node.parent) {
    if (node is RenderCompressedTabRow || node is RenderAbstractViewport) return node;
  }
  return null;
}

/// Where [child] is drawn within [folder], mapped without going through global coordinates, which a
/// scale above the folder would distort.
Rect _rectIn(RenderBox folder, RenderBox child) => Rect.fromPoints(
    child.localToGlobal(Offset.zero, ancestor: folder),
    child.localToGlobal(child.size.bottomRight(Offset.zero), ancestor: folder));

Rect _globalRect(RenderBox box) => Rect.fromPoints(
    box.localToGlobal(Offset.zero), box.localToGlobal(box.size.bottomRight(Offset.zero)));

/// The first laid-out boxes under [root] marked with [a] and with [b], in one walk: a strip report
/// looks for two marks in every tab, after every frame that rebuilt the row.
(RenderBox?, RenderBox?) _markedIn(RenderObject root, Object a, Object b) {
  RenderBox? foundA;
  RenderBox? foundB;
  void visit(RenderObject node) {
    if (foundA != null && foundB != null) return;
    if (node is RenderMetaData && node.hasSize) {
      if (foundA == null && node.metaData == a) {
        foundA = node;
        return;
      }
      if (foundB == null && node.metaData == b) {
        foundB = node;
        return;
      }
    }
    node.visitChildren(visit);
  }

  visit(root);
  return (foundA, foundB);
}

/// A CTabFolder's tab row. Every tab is a Flutter [Draggable] carrying a [DndDragPayload] and
/// the row itself is a drop target, so a tab dropped on a *different* folder's row resolves
/// there and reaches Java as a real `DND.Drop`.
///
/// A folder that has an application `DropTarget` hands the drop to it and does not reorder
/// itself: native CTabFolder has no built-in reordering, so running both would move the tab
/// twice and diverge from the native backend.
class TabDragRow extends StatefulWidget {
  final List<Widget> children;
  final List<CTabItem> tabs;
  final VCTabFolder folderState;
  final CTabFolderSwt folderWidget;
  final double? tabHeight;

  /// Cuts a tab, laid out as high as given, to the height the strip shows of it.
  final Widget Function(Widget tab, double height)? cutToStrip;

  /// Wraps the tab row in the folder's scroll view. The drop target goes *outside* it, so the
  /// whole tab strip accepts a drop and not just the width the tabs happen to occupy —
  /// otherwise a tab released over a folder's empty strip resolves to no target at all.
  final Widget Function(Widget row) rowWrapper;

  /// Lays the tabs out in place of the default natural-width Row.
  final Widget Function(Key key, List<Widget> children)? stripBuilder;
  final void Function(int from, int to)? onReorder;
  final void Function(int insertIndex, int? targetItemId, Offset position)? onDrop;
  final ValueChanged<int>? onTabDragStarted;
  final VoidCallback? onDragStart;

  /// Where each tab and its close button are drawn; false when they cannot be placed in this frame.
  final bool Function(List<DrawnTab> tabs)? onStripLayout;

  /// The point to report for a drag on a tab, given where that tab is drawn and where the press
  /// went down, both in global coordinates.
  final Offset? Function(Rect tabInGlobal, Offset? pressInGlobal)? dragPointFor;

  /// A global point in the folder's own coordinates: drop events report positions in those, not
  /// in the row's, which the strip offsets and scrolls.
  final Offset? Function(Offset global)? folderPointFor;

  /// Whether the strip tints itself and marks the gap a dragged tab lands at. A view header the
  /// rails draw does not: the view stack and its rail show the drop.
  final bool marksDrop;

  const TabDragRow({
    super.key,
    required this.children,
    required this.tabs,
    required this.folderState,
    required this.folderWidget,
    required this.rowWrapper,
    this.stripBuilder,
    this.tabHeight,
    this.cutToStrip,
    this.onReorder,
    this.onDrop,
    this.onTabDragStarted,
    this.onDragStart,
    this.onStripLayout,
    this.dragPointFor,
    this.folderPointFor,
    this.marksDrop = true,
  });

  @override
  State<TabDragRow> createState() => _TabDragRowState();
}

class _TabDragRowState extends State<TabDragRow> {
  /// Where the tabs are drawn, for the side that answers hit tests.
  ///
  /// It cannot work that out: it lays the strip out itself, without a scroll and with whatever does
  /// not fit parked off screen, and it sizes a tab from its own copy of this side's theme. Both
  /// have been wrong by more than a tab's width, which puts a press on the neighbouring one - and
  /// that press is how the workbench decides which view a drag picked up.
  bool _reportPending = false;

  /// Reads the strip once the frame is painted.
  ///
  /// A scroll tells its listeners while the frame is still being built, and where a tab is drawn is
  /// only settled once the viewport has painted at the new offset - so reading on the notification
  /// itself reports the tabs where they were before the scroll.
  void scheduleStripReport() {
    if (_reportPending || widget.onStripLayout == null) return;
    _reportPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reportPending = false;
      if (mounted) reportStripLayout();
    });
  }

  void reportStripLayout() {
    final report = widget.onStripLayout;
    if (report == null) return;
    final tabs = <DrawnTab>[];
    for (var i = 0; i < widget.children.length; i++) {
      final box = _itemBox(i);
      if (box == null || !box.hasSize) return;
      final (close, shortened) = _markedIn(box, _tabCloseButton, ctabShortenedLabel);
      tabs.add(DrawnTab(box, close, shortened: shortened != null));
    }
    // The folder can be laid out again without this row being rebuilt or scrolled, which is all
    // that otherwise asks for a report, so a frame that could not place the tabs asks again.
    if (!report(tabs)) scheduleStripReport();
  }

  final GlobalKey _rowKey = GlobalKey();
  final List<GlobalKey> _itemKeys = [];
  final HoverTracker<int> _insertHover = HoverTracker<int>();

  void _ensureItemKeys(int count) {
    while (_itemKeys.length < count) {
      _itemKeys.add(GlobalKey());
    }
  }

  RenderBox? get _row => _rowKey.currentContext?.findRenderObject() as RenderBox?;

  /// The tab at [index] as drawn, for the strip to scroll it into view.
  RenderBox? tabBox(int index) => _itemBox(index);

  /// Where the last press on the strip went down.
  Offset? _pressAt;

  RenderBox? _itemBox(int index) => index < _itemKeys.length
      ? _itemKeys[index].currentContext?.findRenderObject() as RenderBox?
      : null;

  double? _itemLeft(RenderBox row, int index) {
    final box = _itemBox(index);
    if (box == null) return null;
    return row.globalToLocal(box.localToGlobal(Offset.zero)).dx;
  }

  /// The gap the pointer sits at, in `[0, tab count]`.
  int _insertIndexAt(Offset globalPosition) {
    final count = widget.children.length;
    final row = _row;
    if (row == null) return count;
    final x = row.globalToLocal(globalPosition).dx;
    for (int i = 0; i < count; i++) {
      final box = _itemBox(i);
      final left = _itemLeft(row, i);
      if (box == null || left == null) continue;
      if (x < left + box.size.width / 2) return i;
    }
    return count;
  }

  /// The tab under the pointer, or null past the last one.
  int? _itemIdAt(Offset globalPosition) {
    final row = _row;
    if (row == null) return null;
    final x = row.globalToLocal(globalPosition).dx;
    final count = math.min(widget.children.length, widget.tabs.length);
    for (int i = 0; i < count; i++) {
      final box = _itemBox(i);
      final left = _itemLeft(row, i);
      if (box == null || left == null) continue;
      if (x >= left && x < left + box.size.width) return widget.tabs[i].vItem.id;
    }
    return null;
  }

  void _handleDrop(DndDragPayload payload, int? index, int? itemId, Offset position) {
    _insertHover.update(null);
    // An application that answered DragDetect by opening a Tracker owns this gesture -- the Eclipse
    // workbench moves the whole view that way. Reordering here as well would move the tab twice.
    if (TrackerSession.isTracking) return;
    final count = widget.children.length;
    final insertIndex = (index ?? count).clamp(0, count);
    if (widget.folderState.dropTargetId != null) {
      widget.onDrop?.call(insertIndex, (itemId ?? 0) != 0 ? itemId : null, position);
      return;
    }
    if (payload.sourceControlId != widget.folderState.id) return;
    final from = payload.index;
    if (from == null || from >= count) return;
    final to = insertIndex > from ? insertIndex - 1 : insertIndex;
    if (to != from) widget.onReorder?.call(from, to);
  }

  Widget _draggableTab(int index) {
    return wrapDraggable<DndDragPayload>(
      child: widget.children[index],
      data: DndDragPayload(
        sourceControlId: widget.folderState.id,
        index: index,
        itemId: index < widget.tabs.length ? widget.tabs[index].vItem.id : null,
      ),
      widget: widget.folderWidget,
      state: widget.folderState,
      alwaysDraggable: true,
      // The workbench reads DragDetect's x/y to work out which tab is being dragged, and the folder
      // tests it against the drawn close buttons, so the event carries where the press went down on
      // the tab - in the folder's coordinates, which is what it maps the cursor into before asking.
      // Not the row's: the row is the strip's scrolling content, so
      // once the strip has been scrolled its coordinates are the tab's unscrolled position, and the
      // workbench finds no tab there and drags the whole stack instead.
      dragDetectEvent: () {
        final box = _itemBox(index);
        final point = box == null
            ? Offset.zero
            : widget.dragPointFor?.call(_globalRect(box), _pressAt) ?? Offset.zero;
        // A drag is the primary button's, as natively.
        return VEvent()
          ..button = 1
          ..x = point.dx.round()
          ..y = point.dy.round();
      },
      onDragStarted: () {
        widget.onDragStart?.call();
        widget.onTabDragStarted?.call(index);
      },
      // Built lazily: the drag feedback renders in the Overlay, which gives it unbounded
      // height, while a tab's own container asks for `double.infinity`. The measurement is
      // only available once the row has laid out, which is the case by the time a drag starts.
      feedbackBuilder: (child) => Builder(builder: (_) {
        final size = _itemBox(index)?.size;
        final height = size?.height ?? widget.tabHeight;
        final tab = SizedBox(height: height, child: Opacity(opacity: 0.85, child: child));
        return Material(
          elevation: 4,
          child: SizedBox(
            width: size?.width,
            child: height == null ? tab : widget.cutToStrip?.call(tab, height) ?? tab,
          ),
        );
      }),
    );
  }

  /// Where in the row the gap [index] is.
  double _gapLeft(int index) {
    final row = _row;
    if (row == null || widget.children.isEmpty) return 0;
    if (index < widget.children.length) return _itemLeft(row, index) ?? 0;
    final last = widget.children.length - 1;
    final lastLeft = _itemLeft(row, last);
    final box = _itemBox(last);
    return lastLeft != null && box != null ? lastLeft + box.size.width : 0;
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.children.length;
    _ensureItemKeys(count);
    // The tabs have moved or changed width, and only a painted frame knows where they ended up.
    scheduleStripReport();

    // mainAxisSize.min so the row takes its natural width and the scroll view overflows when
    // tabs don't fit; the default (max) fills and clips instead.
    final tabs = List<Widget>.generate(
      count,
      (i) => KeyedSubtree(key: _itemKeys[i], child: _draggableTab(i)),
    );
    final row = Listener(
      onPointerDown: (e) => _pressAt = e.position,
      child: widget.stripBuilder?.call(_rowKey, tabs) ??
          Row(key: _rowKey, mainAxisSize: MainAxisSize.min, children: tabs),
    );

    return wrapDropTarget<DndDragPayload>(
      state: widget.folderState,
      alwaysAccepts: true,
      // The insertion mark is drawn from the resolved index, and the folders that most need it —
      // the Eclipse workbench's view stacks — have no application DropTarget: the workbench moves
      // a view with a Tracker rather than through DND.
      alwaysResolves: true,
      resolveIndex: (details) {
        final index = _insertIndexAt(details.offset);
        if (widget.marksDrop) _insertHover.update(index);
        return index;
      },
      resolveItemId: (details) => _itemIdAt(details.offset) ?? 0,
      resolvePosition: (details) => widget.folderPointFor?.call(details.offset),
      onDrop: _handleDrop,
      onLeave: () => _insertHover.update(null),
      child: widget.rowWrapper(
        // A Row with no children is zero-high, which would stop the strip hit-testing and leave
        // a folder that lost its last tab unable to be given one back. Hold the strip's height.
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: widget.tabHeight ?? 0),
          child: _StripDropFeedback(
            gap: _insertHover.notifier,
            gapLeft: _gapLeft,
            child: RepaintBoundary(child: row),
          ),
        ),
      ),
    );
  }

}

/// What a strip shows while a tab is dragged over it: a tint, so that with several folders on
/// screen it says which row the tab lands in, and the insertion marker at the gap it lands at,
/// sliding between gaps so that dragging along the tabs reads as one thing moving rather than as
/// the marker blinking out and back.
///
/// Both animate by painting alone, each in a layer of its own: a widget rebuilt for every frame of
/// the fade or the slide would lay the strip out again, and through it the folder.
class _StripDropFeedback extends StatefulWidget {
  const _StripDropFeedback({required this.gap, required this.gapLeft, required this.child});

  final ValueListenable<int?> gap;
  final double Function(int gap) gapLeft;
  final Widget child;

  @override
  State<_StripDropFeedback> createState() => _StripDropFeedbackState();
}

class _StripDropFeedbackState extends State<_StripDropFeedback> with TickerProviderStateMixin {
  /// Enough to read as "this row", not enough to fight the tabs drawn on it.
  static const double _tintAlpha = 0.12;
  static const Duration _duration = Duration(milliseconds: 90);

  late final AnimationController _tint = AnimationController(vsync: this, duration: _duration);
  late final AnimationController _slide = AnimationController(vsync: this, duration: _duration)
    ..addListener(_slid);
  final ValueNotifier<double> _markerLeft = ValueNotifier<double>(0);
  final ValueNotifier<bool> _marked = ValueNotifier<bool>(false);
  double _from = 0;
  double _to = 0;

  @override
  void initState() {
    super.initState();
    widget.gap.addListener(_gapChanged);
  }

  @override
  void didUpdateWidget(_StripDropFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.gap, widget.gap)) {
      oldWidget.gap.removeListener(_gapChanged);
      widget.gap.addListener(_gapChanged);
    }
  }

  @override
  void dispose() {
    widget.gap.removeListener(_gapChanged);
    _tint.dispose();
    _slide.dispose();
    _markerLeft.dispose();
    _marked.dispose();
    super.dispose();
  }

  void _gapChanged() {
    final gap = widget.gap.value;
    if (gap == null) {
      _tint.reverse();
      _marked.value = false;
      return;
    }
    _tint.forward();
    final left = widget.gapLeft(gap);
    if (!_marked.value) {
      _from = _to = left;
      _markerLeft.value = left;
      _marked.value = true;
    } else if (left != _to) {
      _from = _markerLeft.value;
      _to = left;
      _slide.forward(from: 0);
    }
  }

  void _slid() => _markerLeft.value = _from + (_to - _from) * Curves.easeOut.transform(_slide.value);

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).extension<CTabFolderThemeExtension>()!.tabHighlightColor;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(painter: _StripTintPainter(_tint, color.withValues(alpha: _tintAlpha))),
            ),
          ),
        ),
        widget.child,
        // Always there, shown or not, so that it comes and goes by painting alone.
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: _PaintedAt(
                left: _markerLeft,
                shift: -CTabInsertionMarker.overhang,
                child: RepaintBoundary(child: CTabInsertionMarker(color: color, shown: _marked)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StripTintPainter extends CustomPainter {
  _StripTintPainter(this.amount, this.color) : super(repaint: amount);

  final Animation<double> amount;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (amount.value == 0) return;
    canvas.drawRect(Offset.zero & size, Paint()..color = color.withValues(alpha: color.a * amount.value));
  }

  @override
  bool shouldRepaint(_StripTintPainter old) => old.color != color || !identical(old.amount, amount);
}

/// Its child, as tall as it and as wide as the child is, painted [left] (plus [shift]) along it:
/// moving it repaints this and places the child's layer, nothing else.
class _PaintedAt extends SingleChildRenderObjectWidget {
  const _PaintedAt({required this.left, required this.shift, required super.child});

  final ValueListenable<double> left;
  final double shift;

  @override
  _RenderPaintedAt createRenderObject(BuildContext context) => _RenderPaintedAt(left, shift);

  @override
  void updateRenderObject(BuildContext context, _RenderPaintedAt renderObject) {
    renderObject
      ..left = left
      ..shift = shift;
  }
}

class _RenderPaintedAt extends RenderProxyBox {
  _RenderPaintedAt(this._left, this._shift);

  ValueListenable<double> _left;
  double _shift;

  set left(ValueListenable<double> value) {
    if (identical(value, _left)) return;
    if (attached) {
      _left.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _left = value;
    markNeedsPaint();
  }

  set shift(double value) {
    if (value == _shift) return;
    _shift = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _left.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _left.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void performLayout() {
    size = constraints.biggest;
    child?.layout(BoxConstraints.tightFor(height: size.height));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => false;

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child != null) context.paintChild(child, offset + Offset(_left.value + _shift, 0));
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.translate(_left.value + _shift, 0.0);
  }
}

/// Side of the square a tab image is drawn in: the theme's icon size, or the image's own height when
/// it is taller. A [replaced] image is Evolve's own icon drawn in its place, so it takes the icon
/// size whatever the size of the image it stands for: an outline drawn at a large image's size reads
/// heavier than the label beside it.
double ctabIconSize(VImage? image, double iconSize, {bool replaced = false}) => replaced
    ? iconSize
    : math.max(iconSize, ImageUtils.logicalSize(image)?.height ?? 0);

class CTabItem {
  final String label;
  final String? image;
  final bool showCloseButton;
  final VoidCallback? onClose;
  final bool alignRight;
  final Widget? customContent;
  final String? toolTipText;
  final VCTabItem vItem;

  /// CTabItem.setShowDirty under CTabFolder.setDirtyIndicatorStyle: a dot where the close button is.
  final bool showDirty;

  CTabItem({
    required this.label,
    this.image,
    this.showCloseButton = false,
    this.showDirty = false,
    this.onClose,
    this.alignRight = false,
    this.customContent,
    this.toolTipText,
    required this.vItem,
  });
}

/// A tab's close button, or for a dirty tab (CTabItem.setShowDirty) the dot SWT draws in its place:
/// the dot gives way to the close button while the pointer is on it, as in SWT's CTabFolderRenderer.
class _CloseOrDirty extends StatefulWidget {
  const _CloseOrDirty({
    required this.dirty,
    required this.onClose,
    required this.enabled,
    required this.iconSize,
    required this.closeColor,
    required this.dotColor,
    required this.bottomPadding,
  });

  final bool dirty;
  /// Null for a tab that shows no close button, whose dot never gives way.
  final VoidCallback? onClose;
  final bool enabled;
  final double iconSize;
  final Color closeColor;
  final Color dotColor;
  final double bottomPadding;

  @override
  State<_CloseOrDirty> createState() => _CloseOrDirtyState();
}

class _CloseOrDirtyState extends State<_CloseOrDirty> {
  bool _hovered = false;

  /// SWT's dirty dot: 8 px across.
  static const double _dot = 8;

  @override
  Widget build(BuildContext context) {
    final closes = widget.onClose != null;
    final showDot = widget.dirty && !(closes && _hovered);
    final mark = Padding(
      padding: EdgeInsets.only(bottom: widget.bottomPadding),
      child: showDot
          ? SizedBox.square(
              dimension: widget.iconSize,
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(color: widget.dotColor, shape: BoxShape.circle),
                  child: const SizedBox.square(dimension: _dot),
                ),
              ),
            )
          : Icon(Icons.close, size: widget.iconSize, color: widget.closeColor),
    );
    if (closes && pillTabs) {
      return MouseRegion(
        cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: MetaData(
          metaData: _tabCloseButton,
          behavior: HitTestBehavior.opaque,
          child: GestureDetector(
            onTap: widget.onClose,
            child: Padding(
              padding: EdgeInsets.only(bottom: widget.bottomPadding),
              child: TabCloseIcon(
                size: widget.iconSize,
                color: widget.closeColor,
                child: widget.dirty ? mark : null,
              ),
            ),
          ),
        ),
      );
    }
    if (!closes) return mark;
    return MouseRegion(
      cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: widget.dirty ? (_) => setState(() => _hovered = true) : null,
      onExit: widget.dirty ? (_) => setState(() => _hovered = false) : null,
      child: MetaData(
        metaData: _tabCloseButton,
        behavior: HitTestBehavior.opaque,
        child: GestureDetector(onTap: widget.onClose, child: mark),
      ),
    );
  }
}

class _HoverReveal extends StatelessWidget {
  final bool visible;
  final Widget child;
  final Duration revealDuration;
  final Duration hideDuration;

  const _HoverReveal({
    required this.visible,
    required this.child,
    required this.revealDuration,
    required this.hideDuration,
  });

  @override
  Widget build(BuildContext context) {
    return Visibility(
      visible: true,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: AnimatedOpacity(
        opacity: visible ? 1.0 : 0.0,
        duration: visible ? revealDuration : hideDuration,
        curve: Curves.easeOut,
        child: child,
      ),
    );
  }
}

class TabItemContext {
  final bool isSelected;
  final bool isEnabled;
  // The selected tab of the folder that holds focus.
  final bool isActive;
  // The selected tab of a folder that takes part in activation but does not hold focus.
  final bool isDimmed;
  // The folder's minimumCharacters while it compresses its tabs (ctabfolder_tab_scroll=false).
  final int? compressMinimumCharacters;

  TabItemContext({
    required this.isSelected,
    required this.isEnabled,
    this.isActive = false,
    this.isDimmed = false,
    this.compressMinimumCharacters,
  });

  static TabItemContext? of(BuildContext context) {
    final provider = context
        .dependOnInheritedWidgetOfExactType<TabItemContextProvider>();
    return provider?.context;
  }
}

class TabItemContextProvider extends InheritedWidget {
  final TabItemContext context;

  TabItemContextProvider({
    Key? key,
    required bool isSelected,
    required bool isEnabled,
    bool isActive = false,
    bool isDimmed = false,
    int? compressMinimumCharacters,
    required Widget child,
  }) : context = TabItemContext(
         isSelected: isSelected,
         isEnabled: isEnabled,
         isActive: isActive,
         isDimmed: isDimmed,
         compressMinimumCharacters: compressMinimumCharacters,
       ),
       super(key: key, child: child);

  @override
  bool updateShouldNotify(TabItemContextProvider oldWidget) {
    return context.isSelected != oldWidget.context.isSelected ||
        context.isEnabled != oldWidget.context.isEnabled ||
        context.isActive != oldWidget.context.isActive ||
        context.isDimmed != oldWidget.context.isDimmed ||
        context.compressMinimumCharacters != oldWidget.context.compressMinimumCharacters;
  }
}

/// The tab's sides, drawn as straight strips the way Flutter's release build draws a
/// non-uniform Border under a rounded corner (it ignores the radius for the sides); the debug
/// build refuses that combination in a BoxDecoration, so the sides are painted here instead.
/// A strip paints its page-side outline edge with it too.
class _RectangularSides extends CustomPainter {
  final Border border;
  // Painted after the sides, which would otherwise cover it.
  final BorderSide? ring;
  // Left out of the painted rect: the part of the tab or strip the folder clips off.
  final EdgeInsets clipped;

  const _RectangularSides(this.border, {this.ring, this.clipped = EdgeInsets.zero});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = clipped.deflateRect(Offset.zero & size);
    paintBorder(
      canvas,
      rect,
      top: border.top,
      right: border.right,
      bottom: border.bottom,
      left: border.left,
    );
    final ring = this.ring;
    if (ring != null) {
      paintBorder(canvas, rect, top: ring, right: ring, bottom: ring, left: ring);
    }
  }

  @override
  bool shouldRepaint(_RectangularSides oldDelegate) =>
      oldDelegate.border != border || oldDelegate.ring != ring || oldDelegate.clipped != clipped;
}

/// A bordered folder's outline: both sides the full height, past the strip, the corners on the
/// strip's side rounded, and straight across the far edge of the page.
class _FolderOutline extends CustomPainter {
  final BorderSide side;
  final double radius;
  final bool stripAtBottom;

  const _FolderOutline(this.side, {required this.radius, required this.stripAtBottom});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(side.width / 2);
    final corner = Radius.circular(radius);
    final shape = stripAtBottom
        ? RRect.fromRectAndCorners(rect, bottomLeft: corner, bottomRight: corner)
        : RRect.fromRectAndCorners(rect, topLeft: corner, topRight: corner);
    final paint = side.toPaint();
    // In edge bands: drawn as one shape, the outline would keep every click from a Browser in the
    // page on macOS.
    paintInEdgeBands(canvas, size, (c) => c.drawRRect(shape, paint),
        corner: radius + side.width + 1, edge: side.width + 1);
  }

  @override
  bool shouldRepaint(_FolderOutline oldDelegate) =>
      oldDelegate.side != side ||
      oldDelegate.radius != radius ||
      oldDelegate.stripAtBottom != stripAtBottom;
}
