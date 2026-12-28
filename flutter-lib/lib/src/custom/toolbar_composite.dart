import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:swtflutter/src/gen/canvas.dart';

import '../gen/clabel.dart';
import '../gen/color.dart';
import '../gen/composite.dart';
import '../gen/control.dart';
import '../gen/image.dart';
import '../gen/label.dart';
import '../gen/swt.dart';
import '../gen/toolbar.dart';
import '../gen/toolitem.dart';
import '../gen/widgets.dart';
import '../impl/composite_evolve.dart';
import '../impl/utils/image_utils.dart';
import '../impl/utils/widget_utils.dart';
import '../impl/widget_config.dart';
import '../impl/decorations_evolve.dart';
import 'csd/csd_drag_view.dart';
import 'csd/csd_state.dart';
import 'csd/window_controls.dart';
import 'main_toolbar_scope.dart';
import 'toast.dart';
import '../comm/v_registry.dart';
import '../nolayout.dart';
import '../theme/theme_extensions/composite_theme_extension.dart';
import '../theme/theme_extensions/toolbar_theme_extension.dart';
import '../theme/theme_extensions/toolitem_theme_extension.dart';
import 'controls_item.dart';
import 'view_rails.dart';
import '../impl/utils/text_utils.dart';

class HorizontalMenuBar extends StatelessWidget {
  const HorizontalMenuBar({super.key});

  @override
  Widget build(BuildContext context) {
    final data = DecorationsMenuData.of(context);
    // The strip renders the Shell's own menu bar widget, so it needs one to exist: an application
    // menu on its own has no VMenu to render and only shows in the hamburger variant.
    if (data == null || !data.isHorizontal || !data.hasItems || data.menuBar == null) {
      return const SizedBox.shrink();
    }
    return mapWidgetFromValue(data.menuBar!);
  }
}

class ToolbarComposite extends CompositeSwt<VComposite> {
  final bool useBoundsLayout;
  final Color? backgroundColor;

  const ToolbarComposite({
    super.key,
    required super.value,
    this.useBoundsLayout = false,
    this.backgroundColor,
  });

  @override
  State<StatefulWidget> createState() => MainToolbarCompositeImpl();
}

class MainToolbarCompositeImpl extends CompositeImpl<ToolbarComposite, VComposite> {
  final _vmBtnAtStartKey = GlobalKey();

  bool get _isRootToolbar => widget.value.swt == "MainToolbar";

  // Whether this is tracked as a shown main toolbar. A hidden one stays mounted but hosts nothing,
  // and Java then gives the Shell its own menu strip (`Sizes.ownMenuStripHeight`).
  bool _tracked = false;

  void _syncTracking() {
    final shown = _isRootToolbar && state.visible != false;
    if (shown == _tracked) return;
    _tracked = shown;
    trackMainToolbar(this, mounted: shown);
  }

  @override
  void initState() {
    super.initState();
    if (_isRootToolbar) csdMainShellId.addListener(_onMainShellChanged);
  }

  void _onMainShellChanged() {
    if (mounted) setState(() {});
  }

  // The bounds layout places each child at the bounds it holds, and a child's bounds can change
  // with nothing changing on this toolbar: a contribution the trim lays out after the bar was built.
  Listenable? _childBounds;
  List<int> _childBoundsKeys = const [];

  void _watchChildBounds(List<VControl> children) {
    final keys = [for (final child in children) VRegistry.keyOf(child)];
    if (listEquals(keys, _childBoundsKeys)) return;
    _childBounds?.removeListener(_onChildBounds);
    _childBoundsKeys = keys;
    _childBounds = keys.isEmpty ? null : VRegistry.instance.boundsChangesAt(keys);
    _childBounds?.addListener(_onChildBounds);
  }

  void _onChildBounds() {
    if (mounted) setState(() {});
  }

  /// Whether this main toolbar's Shell is the one its window shows the controls of: the window's main
  /// shell, or any while the client has not been told which that is. A workbench window drawn inside
  /// another one's window has none, as they would act on that window.
  bool get _inWindowsMainShell {
    final main = csdMainShellId.value;
    if (main == null) return true;
    return context.findAncestorStateOfType<DecorationsImpl>()?.state.id == main;
  }

  @override
  void dispose() {
    csdMainShellId.removeListener(_onMainShellChanged);
    _childBounds?.removeListener(_onChildBounds);
    if (_tracked) trackMainToolbar(this, mounted: false);
    if (_isRootToolbar) ToastHost.reset();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _syncTracking();
    final built = super.build(context);
    // Marks the whole toolbar subtree, so a ToolItem anywhere under it can ask whether it is in the
    // main toolbar without knowing how it got there.
    return _isRootToolbar ? MainToolbarScope(child: built) : built;
  }

  @override
  Widget buildComposite() {
    // Dropped like a hidden Composite: a hidden main toolbar leaves the menu bar to the Shell.
    if (state.visible == false) return const SizedBox.shrink();

    final children = state.children ?? const <VControl>[];
    _watchChildBounds(widget.useBoundsLayout ? children : const []);

    // An empty main toolbar still hosts the menu bar: the Shell leaves it to any visible one.
    if (children.isEmpty &&
        !(_isRootToolbar && DecorationsMenuData.of(context)?.hasItems == true)) {
      // An empty contribution fills the bounds the trim placed it at, so a press there is its own
      // and opens its Menu: e4's stretch spacer carries the trim's Menu over the toolbar's free
      // space. Outside the bounds layout it sits in a Row of unbounded width, where it must not
      // expand; the root toolbar is sized by its parent and keeps no area when empty.
      return wrap(widget.useBoundsLayout && !_isRootToolbar
          ? const SizedBox.expand()
          : const SizedBox.shrink());
    }

    // If all visible children are VCLabel chips, render as chip widget directly.
    // This keeps the ToolbarComposite element stable (no widget-type change) while
    // still supporting chip rendering for composites that contain only chip labels.
    final visibleKidsForChip = children.where((c) => c.visible != false).toList();
    if (visibleKidsForChip.isNotEmpty) {
      final labels = visibleKidsForChip.whereType<VCLabel>().toList();
      if (labels.length == visibleKidsForChip.length) {
        final chipLabels = labels.where((l) =>
            l.cursor?.cursorStyle == SWT.CURSOR_HAND &&
            l.image != null &&
            (l.toolTipText?.isNotEmpty == true ||
                (l.text?.isNotEmpty == true && l.text != '<none>'))).toList();
        if (chipLabels.isNotEmpty) {
          final addonImages = labels
              .where((l) => !chipLabels.contains(l) && l.image != null)
              .map((l) => l.image!)
              .toList();
          chipLabels.sort((a, b) => (a.bounds?.x ?? 0).compareTo(b.bounds?.x ?? 0));
          Widget chipWidget = mapWidgetFromValue(chipLabels.first);
          if (addonImages.isNotEmpty) {
            chipWidget = ChipAddonImages(addonImages: addonImages, child: chipWidget);
          }
          return chipWidget;
        }
      }
    }

    final widgetTheme = Theme.of(context).extension<ToolBarThemeExtension>();
    final backgroundColor = widget.backgroundColor ?? widgetTheme!.toolbarBackgroundColor;
    final visibleChildren = children.where((child) => child.visible != false).toList();
    final isRootToolbar = _isRootToolbar;

    // Client-Side-Decoration window controls live in the MainToolbar when placement is
    // "toolbar": leading (macOS traffic lights) or trailing (Windows/Linux).
    final csdFlags = getConfigFlags();
    final csdInToolbar = isRootToolbar &&
        (csdFlags.csd_placement ?? 'toolbar') == 'toolbar' &&
        _inWindowsMainShell;
    final csdLeading = csdInToolbar && (csdFlags.csd_os ?? 'linux') == 'mac';
    final csdTrailing = csdInToolbar && !csdLeading;

    final menuData = isRootToolbar ? DecorationsMenuData.of(context) : null;
    // An itemless menu bar renders nothing, so it must not get a row of its own in the Column
    // either -- otherwise the toolbar keeps a blank strip where the menu used to be.
    final hasHorizontalMenu = menuData?.isHorizontal == true && menuData?.hasItems == true;

    if (widget.useBoundsLayout) {
      final boundsHeight = state.bounds?.height;
      final toolbarHeight = (boundsHeight != null && boundsHeight > 0)
          ? boundsHeight.toDouble()
          : 70.0;
      final dividerColor = widgetTheme!.borderColor;
      final dividerThickness = widgetTheme!.separatorThickness;
      final dividerVerticalPadding = widgetTheme!.dividerVerticalPadding;

      final nonSepChildren = visibleChildren
          .where((c) => c is! VLabel)
          .where((c) => (c.bounds?.width ?? 0) > 0 || (c.bounds?.height ?? 0) > 0)
          .toList()
        ..sort((a, b) {
          final byRow = (a.bounds?.y ?? 0).compareTo(b.bounds?.y ?? 0);
          return byRow != 0 ? byRow : (a.bounds?.x ?? 0).compareTo(b.bounds?.x ?? 0);
        });

      // The trim wraps its contributions onto extra rows when the window is too narrow to fit them
      // on one line, and a child carries its row in the y it was given. Group by vertical overlap so
      // each row keeps its own horizontal flow: treating them as a single line puts the wrapped rows
      // back at x=0 and draws them over the first one.
      final rows = <List<VControl>>[];
      var rowBottom = 0.0;
      for (final child in nonSepChildren) {
        final top = (child.bounds?.y ?? 0).toDouble();
        final bottom = top + (child.bounds?.height ?? 0).toDouble();
        if (rows.isEmpty || top >= rowBottom) {
          rows.add(<VControl>[]);
          rowBottom = bottom;
        } else if (bottom > rowBottom) {
          rowBottom = bottom;
        }
        rows.last.add(child);
      }

      // A divider fills the gap between two adjacent contributions, so it belongs to a single row
      // and spans only that row's height.
      final computedDividers = <({double x, double top, double height})>[];
      for (final row in rows) {
        row.sort((a, b) => (a.bounds?.x ?? 0).compareTo(b.bounds?.x ?? 0));
        var rowTop = double.infinity;
        var rowEnd = 0.0;
        for (final c in row) {
          final top = (c.bounds?.y ?? 0).toDouble();
          final bottom = top + (c.bounds?.height ?? 0).toDouble();
          if (top < rowTop) rowTop = top;
          if (bottom > rowEnd) rowEnd = bottom;
        }
        for (var i = 0; i < row.length - 1; i++) {
          final curr = row[i];
          final next = row[i + 1];
          if (curr is VToolBar) {
            final currEnd =
                ((curr.bounds?.x ?? 0) + (curr.bounds?.width ?? 0)).toDouble();
            final nextStart = (next.bounds?.x ?? 0).toDouble();
            if (nextStart > currEnd) {
              computedDividers.add((
                x: (currEnd + nextStart) / 2.0,
                top: rowTop,
                height: rowEnd - rowTop,
              ));
            }
          }
        }
      }

      // A wrapped bar fills its height with rows: there is no slack to centre them in.
      final singleRow = rows.length <= 1;

      final builtChildren = [
        for (final child in nonSepChildren)
          (child: child, widget: buildMapWidgetFromValue(child)),
      ];

      final toolbarRow = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (csdLeading) const WindowControls(),
          if (isRootToolbar) VerticalMenuButton(key: _vmBtnAtStartKey, atStart: true),
          Expanded(
            child: LayoutBuilder(
              builder: (_, box) {
                final availW = box.maxWidth;
                final effectiveH =
                    box.maxHeight.isFinite ? box.maxHeight : toolbarHeight;

                // Children carry a y measured from the top of the whole bar, but a horizontal menu
                // bar takes the first band of the Column and leaves this Stack only what is below
                // it. Without shifting by that band, every child is placed a menu-height too low and
                // clipped. The band is exactly what the bar has that this Stack does not.
                final rowOrigin = toolbarHeight - effectiveH;

                final stackChildren = <Widget>[];

                final vmBtnRb = _vmBtnAtStartKey.currentContext?.findRenderObject() as RenderBox?;
                final vmBtnW = (isRootToolbar &&
                        menuData?.isHorizontal == false &&
                        menuData?.isAtStart == true)
                    ? (vmBtnRb?.size.width ?? 0.0)
                    : 0.0;

                for (final entry in builtChildren) {
                  final left = (entry.child.bounds?.x ?? 0).toDouble() - vmBtnW;
                  final width = (entry.child.bounds?.width ?? 0).toDouble();
                  final height = (entry.child.bounds?.height ?? 0).toDouble();
                  if (width <= 0) continue;
                  // Honour the y the trim layout assigned: it is what puts a wrapped contribution on
                  // the second row instead of on top of the first. Children with no height of their
                  // own still stretch to fill the bar, as they always did.
                  stackChildren.add(Positioned(
                    left: left,
                    top: (entry.child.bounds?.y ?? 0).toDouble() - rowOrigin,
                    bottom: height > 0 ? null : 0,
                    width: width,
                    height: height > 0 ? height : null,
                    child: entry.widget,
                  ));
                }

                for (final divider in computedDividers) {
                  stackChildren.add(Positioned(
                    left: divider.x - dividerThickness / 2,
                    top: divider.top - rowOrigin + dividerVerticalPadding,
                    height: divider.height - dividerVerticalPadding * 2,
                    width: dividerThickness,
                    child: ColoredBox(color: dividerColor),
                  ));
                }

                return SizedBox(
                  width: availW,
                  height: effectiveH,
                  child: Stack(
                    clipBehavior: Clip.hardEdge,
                    children: stackChildren,
                  ),
                );
              },
            ),
          ),
          if (isRootToolbar) ToolbarOptionalControlsRow(useBoundsLayout: true),
          if (isRootToolbar) const VerticalMenuButton(atStart: false),
          if (csdTrailing) const WindowControls(),
        ],
      );

      return _withFrameGC(this, backgroundColor, (isFrame) => Container(
        height: toolbarHeight,
        decoration: isFrame ? null : BoxDecoration(color: backgroundColor),
        child: ToolbarAreaMarker(
          active: true,
          background: backgroundColor,
          appBackground: state.background,
          child: _withCsdMove(
            csdInToolbar,
            hasHorizontalMenu
                ? Column(
                    children: [
                      const HorizontalMenuBar(),
                      Expanded(
                          child: singleRow
                              ? centredOverPanelGap(context, toolbarRow, toward: AxisDirection.down)
                              : toolbarRow),
                    ],
                  )
                : isRootToolbar && singleRow
                    ? centredOverPanelGap(context, toolbarRow, toward: AxisDirection.down)
                    : toolbarRow,
          ),
        ),
      ));
    }

    final widgets = visibleChildren.map((child) => buildMapWidgetFromValue(child)).toList();
    final nonBoundsRow = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (csdLeading) const WindowControls(),
        if (isRootToolbar) const VerticalMenuButton(atStart: true),
        Expanded(
          child: ClipRect(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: widgets,
              ),
            ),
          ),
        ),
        if (isRootToolbar) ToolbarOptionalControlsRow(useBoundsLayout: false),
        if (isRootToolbar) const VerticalMenuButton(atStart: false),
        if (csdTrailing) const WindowControls(),
      ],
    );

    return _withFrameGC(this, backgroundColor, (isFrame) => Container(
      decoration: isFrame ? null : BoxDecoration(color: backgroundColor),
      child: ToolbarAreaMarker(
        active: true,
        background: backgroundColor,
        appBackground: state.background,
        child: _withCsdMove(
          csdInToolbar,
          hasHorizontalMenu
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const HorizontalMenuBar(),
                    nonBoundsRow,
                  ],
                )
              : nonBoundsRow,
        ),
      ),
    ));
  }

  /// Puts a DOM window-drag surface behind the toolbar so pressing bare toolbar
  /// background/labels drags the frameless window, while toolbar buttons (painted on top)
  /// keep their own clicks. Uses a real DOM mousedown ([CsdDragView]) because CEF ignores
  /// beginMove from Flutter-synthesized events.
  Widget _withCsdMove(bool active, Widget content) {
    if (!active) return content;
    // Web keeps the drag surface *behind*: it is a real DOM element and the transparent canvas
    // lets the mousedown through. On desktop it is a Flutter Listener, and behind means it only
    // ever sees the gaps between toolbar items -- the bare-looking stretches are covered by item
    // widgets whose bounds are wider than their icons. In front, translucent, it sees the whole
    // bar; it does not steal the buttons' clicks because it only starts the drag once the
    // pointer actually moves (see CsdDragView).
    const drag = Positioned.fill(child: CsdDragView());
    return Stack(
      fit: StackFit.passthrough,
      children: kIsWeb ? [drag, content] : [content, drag],
    );
  }

  static bool _containsKeyword(VControl child, String keywordTextLower) {
    if (child is VToolBar) {
      return child.items?.any(
            (item) => item.text?.trim().toLowerCase() == keywordTextLower,
          ) ==
          true;
    }
    if (child is VComposite) {
      return child.children?.any(
            (c) => _containsKeyword(c, keywordTextLower),
          ) ==
          true;
    }
    return false;
  }

  static bool _containsVCLabel(VControl child) {
    if (child is VCLabel) return true;
    if (child is VComposite) {
      return child.children?.any(_containsVCLabel) == true;
    }
    return false;
  }

  static double _estimateChildNaturalWidth(
      VControl child, ToolItemThemeExtension itemTheme) {
    if (child is VToolBar) {
      final items = child.items;
      if (items == null || items.isEmpty) {
        return itemTheme.defaultIconSize + itemTheme.buttonPadding.horizontal;
      }
      return items.fold(0.0, (acc, item) {
        if ((item.style & SWT.SEPARATOR) != 0 && item.image == null) return acc + itemTheme.separatorWidth;
        if ((item.style & SWT.DROP_DOWN) != 0) {
          return acc +
              itemTheme.defaultIconSize +
              itemTheme.buttonPadding.horizontal +
              itemTheme.separatorBarWidth +
              itemTheme.dropdownArrowSize;
        }
        return acc + itemTheme.defaultIconSize + itemTheme.buttonPadding.horizontal;
      });
    }
    if (child is VComposite) {
      final javaW = (child.bounds?.width ?? 0).toDouble();
      final children = child.children;
      if (children == null || children.isEmpty) return javaW;
      final childrenSum = children.fold(
          0.0, (acc, c) => acc + _estimateChildNaturalWidth(c, itemTheme));
      return math.max(javaW, childrenSum);
    }
    return (child.bounds?.width ?? 0).toDouble();
  }

  Widget buildMapWidgetFromValue(VControl child) {
    if (child is VComposite && child.swt == "Composite") {
      // Always wrap in a keyed ToolbarComposite so Flutter never changes the
      // element type at this position (which would destroy canvas GC state).
      // Chip rendering is handled inside ToolbarComposite.buildComposite().
      return ToolbarComposite(
        key: ValueKey(child.id),
        value: child,
        useBoundsLayout: widget.useBoundsLayout,
        backgroundColor: widget.backgroundColor,
      );
    } else if (child is VCanvas && child is! VCLabel) {
      return ToolbarComposite(
        key: ValueKey(child.id),
        value: child as VComposite,
        useBoundsLayout: widget.useBoundsLayout,
        backgroundColor: widget.backgroundColor,
      );
    }
    return mapWidgetFromValue(child);
  }
}

/// A trim contribution's frame is a Canvas that draws its drag-handle grip through its GC, so the
/// frame paints its [ground] under the GC and the contribution it holds over it, as a Canvas does.
/// The ground is a decoration, as it is on any other trim composite, so a press on the bare frame
/// stays on it. [build] is told whether the composite is such a frame, so it leaves the ground to
/// this; any other trim composite is returned as [build] makes it. Without `trim_drag_handles` the
/// frame mounts no GC; with it, the grip shows toned down while the pointer is over the frame.
///
/// The frame reports the pointer over its grip, as a Canvas with children does: the application
/// moves the contribution from the frame's MouseDown, MouseMove and DragDetect. A press there takes
/// no focus, as on the rest of the trim.
Widget _withFrameGC(CompositeImpl composite, Color ground, Widget Function(bool isFrame) build) {
  if (composite.widget.value is! VCanvas) return build(false);
  Widget paintGround(Widget child) => DecoratedBox(decoration: BoxDecoration(color: ground), child: child);
  final contribution = build(true);
  if (getConfigFlags().trim_drag_handles != true) {
    return wrapCompositeInteractionChrome(composite, paintGround(contribution));
  }
  final theme = Theme.of(composite.context).extension<ToolBarThemeExtension>()!;
  return wrapCompositeInteractionChrome(
      composite,
      _GripReveal(
          builder: (hovered) => composite.stackGCUnderChildren(paintGround, contribution,
              decorateGC: (gc) => AnimatedOpacity(
                  opacity: hovered ? theme.trimGripOpacity : 0.0,
                  duration: hovered ? theme.trimGripRevealDuration : theme.trimGripHideDuration,
                  curve: Curves.easeOut,
                  child: gc))));
}

class _GripReveal extends StatefulWidget {
  final Widget Function(bool hovered) builder;

  const _GripReveal({required this.builder});

  @override
  State<_GripReveal> createState() => _GripRevealState();
}

class _GripRevealState extends State<_GripReveal> {
  bool _hovered = false;

  void _hover(bool hovered) {
    if (_hovered != hovered) setState(() => _hovered = hovered);
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
      onEnter: (_) => _hover(true), onExit: (_) => _hover(false), child: widget.builder(_hovered));
}

class ChipAddonImages extends InheritedWidget {
  final List<VImage> addonImages;

  const ChipAddonImages({
    super.key,
    required this.addonImages,
    required super.child,
  });

  static List<VImage>? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ChipAddonImages>()?.addonImages;

  @override
  bool updateShouldNotify(ChipAddonImages old) => addonImages != old.addonImages;
}

class SideBarComposite extends CompositeSwt<VComposite> {
  const SideBarComposite({super.key, required super.value});

  @override
  State<StatefulWidget> createState() => SideBarCompositeImpl();
}

/// [child], a trim bar's content, moved half the main composite's panel gap [toward] the panels.
/// The gap borders the bar in its own colour, so the eye reads bar and gap as one band; centred on
/// the bar alone, the content sits off that band's centre.
/// Never by more than [slack], the room the content leaves on that side of the bar.
Widget centredOverPanelGap(BuildContext context, Widget child,
    {required AxisDirection toward, double slack = double.infinity}) {
  final gap = Theme.of(context).extension<CompositeThemeExtension>()?.panelChildGap ?? 0.0;
  final shift = math.min(gap / 2, slack);
  if (shift <= 0) return child;
  final offset = switch (toward) {
    AxisDirection.down => Offset(0, shift),
    AxisDirection.up => Offset(0, -shift),
    AxisDirection.right => Offset(shift, 0),
    AxisDirection.left => Offset(-shift, 0),
  };
  return Transform.translate(offset: offset, child: child);
}

class StatusBarComposite extends CompositeSwt<VComposite> {
  const StatusBarComposite({super.key, required super.value});

  @override
  State<StatefulWidget> createState() => StatusBarCompositeImpl();
}

class StatusBarCompositeImpl extends CompositeImpl<StatusBarComposite, VComposite> {
  @override
  Widget buildComposite() {
    final children = state.children;

    if (children == null || children.isEmpty) {
      return wrap(const SizedBox.shrink());
    }

    final widgetTheme = Theme.of(context).extension<ToolBarThemeExtension>()!;
    final backgroundColor = widgetTheme.compositeBackgroundColor;

    // The rails stand in for e4's TrimStacks, wherever e4 put them.
    final rails = ViewRails.current.value;
    final visibleChildren = children
        .where((child) => child.visible != false && !rails.isTrim(child.id))
        .toList()
      ..sort((a, b) => (a.bounds?.x ?? 0).compareTo(b.bounds?.x ?? 0));

    final positionedItems = visibleChildren.map((child) {
      return Positioned(
        left: (child.bounds?.x ?? 0).toDouble(),
        top: (child.bounds?.y ?? 0).toDouble(),
        width: child.bounds?.width.toDouble(),
        height: child.bounds?.height.toDouble(),
        child: mapWidgetFromValue(child),
      );
    }).toList();

    double contentHeight = 0;
    double contentTop = double.infinity;
    for (final child in visibleChildren) {
      final top = (child.bounds?.y ?? 0).toDouble();
      if (top < contentTop) contentTop = top;
      final bottom = (child.bounds?.y ?? 0) + (child.bounds?.height ?? 0);
      if (bottom > contentHeight) contentHeight = bottom.toDouble();
    }

    final barHeight = (state.bounds?.height ?? 0) > 0
        ? state.bounds!.height.toDouble()
        : 30.0;
    if (contentHeight <= 0) contentHeight = barHeight;
    final effectiveHeight = contentHeight > barHeight ? contentHeight : barHeight;

    // Java keeps the room for these free of contributions (DartStatusBar.MENU_BUTTON_ROOM, and the
    // optional controls' width at the right end).
    if (DecorationsMenuData.of(context)?.inStatusBar == true) {
      positionedItems.add(const Positioned(
        left: 0,
        top: 0,
        bottom: 0,
        // Bounded so a padded tap target cannot spill past the room Java keeps for it.
        child: Center(
          child: SizedBox.square(
              dimension: VerticalMenuIcon.size, child: VerticalMenuButton(inStatusBar: true)),
        ),
      ));
      if (getConfigFlags().csd_placement != 'overlay') {
        positionedItems.add(const Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          child: Center(child: StandaloneToolbarControls()),
        ));
      }
    }

    return Container(
      width: double.infinity,
      height: effectiveHeight,
      decoration: BoxDecoration(
        color: backgroundColor,
        border: Border(
          top: BorderSide(
            color: widgetTheme.borderColor,
            width: widgetTheme.borderWidth,
          ),
        ),
      ),
      child: ToolbarAreaMarker(
        active: true,
        background: backgroundColor,
        appBackground: state.background,
        child: ParentBackgroundScope(
          background: backgroundColor,
          child: centredOverPanelGap(
            context,
            Stack(clipBehavior: Clip.none, children: positionedItems),
            toward: AxisDirection.up,
            slack: contentTop,
          ),
        ),
      ),
    );
  }
}

class SideBarCompositeImpl extends CompositeImpl<SideBarComposite, VComposite> {
  final Map<int, GlobalKey> _childKeys = {};
  final GlobalKey _containerKey = GlobalKey();
  List<double> _dividerLocalYs = [];

  @override
  void initState() {
    super.initState();
    ViewRails.current.addListener(_railsChanged);
  }

  @override
  void dispose() {
    ViewRails.current.removeListener(_railsChanged);
    super.dispose();
  }

  void _railsChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget buildComposite() {
    final widgetTheme = Theme.of(context).extension<ToolBarThemeExtension>();
    final backgroundColor = widgetTheme!.compositeBackgroundColor;

    final railSide = ViewRails.current.value.railSide(state.id);
    if (railSide != null) return _buildRail(railSide, widgetTheme);

    final children = state.children;

    if (children == null || children.isEmpty) {
      return wrap(const SizedBox.shrink());
    }

    final visibleChildren = children.where((child) => child.visible != false).toList();

    final boundsHeight = state.bounds?.height;
    final containerHeight = (boundsHeight != null && boundsHeight > 0)
        ? boundsHeight.toDouble()
        : double.infinity;

    final dividerColor = widgetTheme!.borderColor;
    final dividerThickness = widgetTheme!.separatorThickness;
    final borderWidth = widgetTheme!.borderWidth;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final containerBox = _containerKey.currentContext?.findRenderObject() as RenderBox?;
      if (containerBox == null) return;

      // Measured against the container rather than the view, whose pixels differ from the
      // container's own at any zoom.
      final newDividers = <double>[];
      for (var i = 0; i < visibleChildren.length - 1; i++) {
        final box = _childKeys[i]?.currentContext?.findRenderObject() as RenderBox?;
        final boxNext = _childKeys[i + 1]?.currentContext?.findRenderObject() as RenderBox?;
        if (box == null || boxNext == null) continue;
        final end = box.localToGlobal(Offset(0, box.size.height), ancestor: containerBox).dy;
        final startNext = boxNext.localToGlobal(Offset.zero, ancestor: containerBox).dy;
        if (!end.isNaN && !startNext.isNaN) {
          newDividers.add((end + startNext) / 2);
        }
      }

      if (!listEquals(_dividerLocalYs, newDividers)) {
        setState(() => _dividerLocalYs = newDividers);
      }
    });

    final widgets = <Widget>[];
    for (var i = 0; i < visibleChildren.length; i++) {
      final key = _childKeys.putIfAbsent(i, () => GlobalKey());
      widgets.add(KeyedSubtree(key: key, child: buildMapWidgetFromValue(visibleChildren[i])));
    }
    final columnChildren = [
      for (var i = 0; i < visibleChildren.length; i++) _atJavaColumn(visibleChildren[i], widgets[i]),
    ];

    final dividers = [
      for (final dividerY in _dividerLocalYs)
        Positioned(
          left: 0,
          right: 0,
          top: dividerY - dividerThickness / 2,
          height: dividerThickness,
          child: ColoredBox(color: dividerColor),
        ),
    ];

    final topBorder = Border(top: BorderSide(color: dividerColor, width: borderWidth));
    // A frame keeps its contribution where Java put it: past the drag-handle strip on its top edge.
    final ownBounds = state.bounds;
    final hasBounds = ownBounds != null &&
        ownBounds.width > 0 &&
        ownBounds.height > 0 &&
        visibleChildren.every((c) => c.bounds != null);
    return _withFrameGC(this, backgroundColor, (isFrame) => Container(
      key: _containerKey,
      width: isFrame && hasBounds ? ownBounds.width.toDouble() : null,
      height: containerHeight,
      // A frame's border is drawn over it, so it does not push the contribution off its bounds.
      decoration: isFrame ? null : BoxDecoration(color: backgroundColor, border: topBorder),
      foregroundDecoration: isFrame ? BoxDecoration(border: topBorder) : null,
      child: ToolbarAreaMarker(
        active: true,
        background: backgroundColor,
        appBackground: state.background,
        child: Stack(
          children: [
            if (isFrame && hasBounds)
              for (var i = 0; i < visibleChildren.length; i++)
                Positioned(
                  left: visibleChildren[i].bounds!.x.toDouble(),
                  top: visibleChildren[i].bounds!.y.toDouble(),
                  width: visibleChildren[i].bounds!.width.toDouble(),
                  height: visibleChildren[i].bounds!.height.toDouble(),
                  child: widgets[i],
                )
            else
              _overPanelGap(Column(
                  mainAxisSize: MainAxisSize.max,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: columnChildren)),
            ...dividers,
          ],
        ),
      ),
    ));
  }

  /// [column], this side bar's content, centred over the bar and the panel gap beside it. The trim
  /// layout puts a left side bar at its parent's left edge (x 0), so the panels are on its right;
  /// a right one borders them on its left. The room is what the widest icon leaves across the bar.
  Widget _overPanelGap(Widget column) {
    final bounds = state.bounds;
    if (state.swt != 'SideBar' || bounds == null || bounds.width <= 0) return column;
    final icon = _widestIcon(state);
    if (icon <= 0) return column;
    return centredOverPanelGap(context, column,
        toward: bounds.x == 0 ? AxisDirection.right : AxisDirection.left,
        slack: math.max(0.0, (bounds.width - icon) / 2));
  }

  static double _widestIcon(VControl control) {
    var widest = 0.0;
    if (control is VToolBar) {
      for (final item in control.items ?? const <VToolItem>[]) {
        widest = math.max(widest, ImageUtils.logicalSize(item.image)?.width ?? 0);
      }
    } else if (control is VComposite) {
      for (final child in control.children ?? const <VControl>[]) {
        widest = math.max(widest, _widestIcon(child));
      }
    }
    return widest;
  }

  /// [built] at the x and width Java laid [child] out with (centered across the bar), so what it
  /// opens lands under it.
  static Widget _atJavaColumn(VControl child, Widget built) {
    final bounds = child.bounds;
    if (bounds == null) return built;
    return Padding(
      padding: EdgeInsets.only(left: bounds.x.toDouble()),
      child: SizedBox(width: bounds.width.toDouble(), child: built),
    );
  }

  /// The view rail this side bar draws, with whatever else the trim holds between its two ends.
  Widget _buildRail(int side, ToolBarThemeExtension theme) {
    final rails = ViewRails.current.value;
    final others = [
      for (final child in state.children ?? const <VControl>[])
        if (child.visible != false && !rails.isTrim(child.id)) _atJavaColumn(child, buildMapWidgetFromValue(child)),
    ];
    final edge = BorderSide(color: theme.borderColor, width: theme.borderWidth);
    final boundsHeight = state.bounds?.height;
    return Container(
      width: rails.railWidth(context),
      height: (boundsHeight != null && boundsHeight > 0) ? boundsHeight.toDouble() : double.infinity,
      decoration: BoxDecoration(
        color: theme.compositeBackgroundColor,
        border: side == SWT.RIGHT ? Border(left: edge) : Border(right: edge),
      ),
      child: ToolbarAreaMarker(
        active: true,
        background: theme.compositeBackgroundColor,
        appBackground: state.background,
        child: ViewRail(side: side, rail: state, middle: others),
      ),
    );
  }

  Widget buildMapWidgetFromValue(VControl child) {
    if (child is VComposite && (child.swt == "Composite")) {
      return SideBarComposite(value: child);
    } else if (child is VCanvas) {
      final theme = Theme.of(context).extension<ToolBarThemeExtension>()!;
      return Padding(
        padding: EdgeInsets.symmetric(vertical: theme.dividerVerticalPadding),
        child: SideBarComposite(value: child),
      );
    }
    return mapWidgetFromValue(child);
  }
}

class ToolbarAreaMarker extends InheritedWidget {
  final bool active;
  final Color? background;

  /// The background the application gave the bar itself, which [background] does not paint: an e4
  /// CSS trim bar gives the bar and every control in it the same colour.
  final VColor? appBackground;

  const ToolbarAreaMarker({
    super.key,
    required this.active,
    this.background,
    this.appBackground,
    required super.child,
  });

  /// Whether a control in the bar whose background is [background] shows the bar's ground: its
  /// background is the bar's own, which painted as a block of that colour would stand out on the bar.
  static bool showsBarGround(BuildContext context, VColor? background) => _sameColor(
      background, context.dependOnInheritedWidgetOfExactType<ToolbarAreaMarker>()?.appBackground);

  /// [background] as a control in the bar paints it: none when it [showsBarGround].
  static VColor? controlBackground(BuildContext context, VColor? background) =>
      showsBarGround(context, background) ? null : background;

  // VColor has no ==.
  static bool _sameColor(VColor? a, VColor? b) =>
      a != null && b != null &&
      a.red == b.red && a.green == b.green && a.blue == b.blue && a.alpha == b.alpha;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ToolbarAreaMarker>()?.active ??
          false;

  static Color? backgroundOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ToolbarAreaMarker>()?.background;

  @override
  bool updateShouldNotify(ToolbarAreaMarker oldWidget) =>
      active != oldWidget.active || background != oldWidget.background ||
      (appBackground != oldWidget.appBackground && !_sameColor(appBackground, oldWidget.appBackground));
}
