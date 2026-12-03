import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';
import '../nolayout.dart';
import 'utils/no_directional_focus_node.dart';
import 'utils/out_of_sight.dart';
import '../gen/color.dart';
import '../gen/composite.dart';
import '../gen/decorations.dart';
import '../gen/event.dart';
import '../gen/gc.dart';
import '../gen/swt.dart';
import '../gen/widget.dart';
import '../styles.dart';
import '../impl/control_evolve.dart';
import '../impl/gc_evolve.dart';
import '../impl/gcdrawer_evolve.dart';
import '../impl/menu_evolve.dart' show OpenMenus;
import '../impl/scrollable_evolve.dart';
import '../custom/toolbar_composite.dart';
import 'utils/double_tap_detector.dart';
import 'utils/held_pointer_mouse_region.dart';
import 'utils/native_overlay.dart';
import 'utils/hover_arbiter.dart';
import 'utils/image_utils.dart';
import 'utils/widget_utils.dart';
import 'utils/wheel_input.dart';
import '../theme/theme_extensions/composite_theme_extension.dart';
import '../theme/theme_settings/composite_theme_settings.dart';


/// Returns true if [pos] falls inside the bounds of any visible, enabled child control.
/// Used to replicate SWT behaviour where mouse events on a child widget do
/// not propagate to the parent composite. A disabled control takes no pointer: what lands on it is
/// its parent's on every native.
///
/// [childInset] is how far inside its own bounds a child is actually painted. It is zero for an
/// ordinary composite, but a composite that lays its children out as panels (NoLayout's
/// `_wrapAsPanel`) leaves a ring of parent background inside every child rectangle. The control
/// the user sees under a pointer in that ring is the parent, so the ring must not read as child.
/// So must the ring a panel composite nested in a child leaves along that child's edge
/// ([PanelEdge]).
bool _hitsAnyChild(VComposite state, Offset pos, [double childInset = 0]) {
  final children = state.children;
  if (children == null || children.isEmpty) return false;
  for (final child in children) {
    if (child.visible == false || child.enabled == false) continue;
    final b = child.bounds;
    if (b == null) continue;
    final rect = Rect.fromLTWH(
      b.x.toDouble(), b.y.toDouble(),
      b.width.toDouble(), b.height.toDouble(),
    ).deflate(childInset);
    if (rect.contains(pos) && (childInset > 0 || PanelEdge.gapAt(child, pos - rect.topLeft) == null)) {
      return true;
    }
  }
  return false;
}

Widget wrapCompositeInteractionChrome(CompositeImpl impl, Widget content) {
  final state = impl.state;
  final hoverDepth = ControlNestingScope.depthOf(impl.context);
  // The e4 workbench divider is the ring of each child (see _hitsAnyChild) plus the band between two
  // part stacks, and SashLayout sets its cursor and engages the resize from the container's own
  // MouseMove and MouseDown, so the ring has to reach it.
  final panelTheme = impl.laysOutChildrenAsPanels
      ? Theme.of(impl.context).extension<CompositeThemeExtension>()
      : null;
  final childInset = panelTheme?.panelChildGap ?? 0.0;
  bool hitsChild(Offset pos) => _hitsAnyChild(state, pos, childInset);

  if (state.menu != null && (state.children?.isNotEmpty ?? false)) {
    content = impl.applyMenu(content);
  }

  // Cursor is merged into the existing MouseRegion instead of adding a new
  // outer wrapper. Adding/removing a wrapper widget on cursor-change would
  // change the root widget type returned by build(), deactivating all child
  // elements (CTabFolder, Canvas, Tree, …) and destroying their state.
  final cursor = impl.mouseCursorOf(state.cursor) ?? MouseCursor.defer;

  final forwardsPointer = state.children?.isNotEmpty ?? false;

  Widget listener = HeldPointerMouseRegion(
    cursor: cursor,
    held: () => impl.capturedPointerDowns.isNotEmpty,
    // A childless Composite reaches ControlImpl.wrap() (which already sends these); this
    // "has children" path bypasses it, so MouseEnter/MouseExit never fired here before.
    onEnter: (e) => impl.crossPointer(e, hoverDepth, true),
    onExit: (e) => impl.crossPointer(e, hoverDepth, false),
    onHover: (e) {
      if (!forwardsPointer) return;
      // Only the control under the pointer reports the move; its ancestors stay silent.
      // Nested MouseRegions all fire onHover for the same point, which is the very thing
      // HoverExclusivityArbiter exists to undo for MouseEnter/MouseExit -- MouseMove needs
      // the same rule. See onPointerMove below for what leaving it out costs.
      if (ControlImpl.pointerTakenBelow(e) || hitsChild(e.localPosition)) return;
      final event = impl.moveEvent(e.localPosition.dx.round(), e.localPosition.dy.round());
      impl.sendThrottledMouseMove(state, event, e.buttons);
      impl.restartHover(state, event, e.position);
    },
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerSignal: (e) {
        if (forwardsPointer && impl.forwardsWheelFromWrap) impl.reportWheel(e, e.localPosition);
      },
      onPointerDown: (e) {
        // Taken first: a press no control below took stays with this composite, not with an
        // ancestor further up. Over an enabled child it is still not the composite's own.
        final onChild = hitsChild(e.localPosition);
        if (impl.pressTakenBelow(e, onChild: onChild) || onChild) return;
        // Not captured either, so its release is not reported.
        if (!impl.forwardsMouseDownOf(e) || OpenMenus.closesOnPress(e)) return;
        final pos = e.localPosition;
        if (forwardsPointer) {
          // Captured so onPointerUp can forward it regardless of where the pointer ends up.
          impl.capturedPointerDowns.add(e.pointer);
          impl.registerPointerDown(e);
          final press = VEvent()
            ..x = pos.dx.round()
            ..y = pos.dy.round()
            ..button = impl.swtButton
            ..count = impl.swtClickCount
            ..stateMask =
                impl.swtStateMask(released: false, flutterButtons: e.buttons);
          impl.widget.sendMouseMouseDown(state, press);
          impl.sendDoubleClickOnSecondPress(press);
          // A childless Composite reaches ControlImpl.wrap() (which already sends this); this
          // "has children" path bypasses it, so MenuDetect never fired over the composite's
          // own area -- the gap a container with a lazily-built context menu falls into.
          // Ordered after MouseDown for the reason ControlImpl.wrap() gives.
          if (ControlImpl.isMenuDetectTrigger(impl.swtButton)) {
            impl.handleMenuDetect(e);
          }
        }
      },
      onPointerUp: (e) {
        impl.runPressAnswer();
        if (!forwardsPointer) return;
        impl.forgetDragDetect(e.pointer);
        // Re-testing hitsAnyChild here would drop the MouseUp once a drag moves onto a sibling's rect.
        final takenBelow = ControlImpl.pointerTakenBelow(e);
        final pos = impl.heldLocal(e);
        impl.releasePointer(e);
        if (!impl.capturedPointerDowns.remove(e.pointer) || takenBelow) return;
        final event = VEvent()
          ..x = pos.dx.round()
          ..y = pos.dy.round()
          ..button = impl.swtButton
          ..count = impl.swtClickCount
          ..stateMask =
              impl.swtStateMask(released: true, flutterButtons: e.buttons);
        impl.widget.sendMouseMouseUp(state, event);
        // A mouse rests where the release left it, as on a childless control; over a child, the
        // child counts its own hover.
        if (e.kind == PointerDeviceKind.mouse && impl.isOverSelf(e) && !hitsChild(pos)) {
          impl.restartHover(state, VEvent()
            ..x = event.x
            ..y = event.y, e.position);
        }
      },
      onPointerCancel: (e) {
        if (!forwardsPointer) return;
        impl.forgetDragDetect(e.pointer);
        impl.releasePointer(e);
        impl.capturedPointerDowns.remove(e.pointer);
      },
      onPointerMove: (e) {
        if (!forwardsPointer) return;
        // No hover while a button is held: the pointer is moving, not resting.
        impl.cancelHover();
        impl.maybeSendDragDetect(e);
        // Same exclusivity as onPointerDown above, which already refuses a press that landed
        // on a child. Without it every composite between the Shell and the control under the
        // pointer forwarded its own copy of each move: measured on a workbench diagram, 274
        // pointer moves during one drag arrived at Java as 3822 SWT.MouseMove events, 12 per
        // move. Dispatching that flood leaves the UI thread no idle turn for the asyncExec
        // work draw2d's DeferredUpdateManager queues its repaints on, so a drag that should
        // repaint per frame repainted four times in total and its feedback never appeared.
        // A pointer this composite captured keeps reporting wherever it travels, mirroring
        // onPointerUp: SWT sends moves to the control holding the capture, not to whatever
        // the pointer has since wandered over.
        if (ControlImpl.pointerTakenBelow(e)) return;
        final pos = impl.heldLocal(e);
        if (!impl.capturedPointerDowns.contains(e.pointer) && hitsChild(pos)) {
          return;
        }
        final event = VEvent()
          ..x = pos.dx.round()
          ..y = pos.dy.round();
        impl.sendDragMove(state, event, e);
      },
      onPointerPanZoomUpdate: (e) {
        if (!forwardsPointer || !impl.forwardsWheelFromWrap || ControlImpl.wheelKeptBelow(e)) return;
        panAsScroll(e, (wheel) => impl.reportWheel(wheel, wheel.localPosition));
      },
      child: ControlNestingScope(depth: hoverDepth + 1, child: content),
    ),
  );

  Widget bordered = listener;
  // A childless Composite reaches ControlImpl.wrap() (which already applies this); this
  // "has children" path bypasses it, so SWT.BORDER was never drawn here before -- a real, general
  // gap (SWT.BORDER is a universal Control style, not Text-specific), so this applies to any
  // bordered Composite, not just this app's password-field container. No fill: a
  // TRANSPARENT-styled Composite paints nothing of its own, same convention as Text's
  // SWT.TRANSPARENT handling -- just the outline. Uses CompositeThemeExtension's own border
  // tokens (not Text's) so a generic Composite never depends on a different widget type's theme.
  // Excludes Decorations (Shell): there SWT.BORDER means a resizable OS window frame, already
  // handled by ShellImpl's own chrome -- not an internal outline to draw on top of it.
  if (state.style.has(SWT.BORDER) && state is! VDecorations) {
    final widgetTheme = Theme.of(impl.context).extension<CompositeThemeExtension>()!;
    // Plain, static outline -- not focus-aware. Text's focusedBorder swap belongs to Text alone:
    // its FocusNode is the literal caret target. A Composite's border sits on an *ancestor* of
    // whatever descendant controls it contains, and Flutter's Focus.of(context).hasFocus is true
    // whenever ANY descendant holds focus -- so a focus-aware swap here would light up blue for
    // as long as focus is anywhere inside the panel (a button click, a nested field), not because
    // the panel itself is "focused" the way a Text field is.
    final radius = BorderRadius.circular(widgetTheme.borderRadius);
    final decoration = BoxDecoration(
      border: Border.fromBorderSide(
        BorderSide(color: widgetTheme.borderColor, width: widgetTheme.borderWidth),
      ),
      borderRadius: radius,
    );
    bordered = NativeOverlayScope(
      builder: (context, holdsOverlay, child) => DecoratedBox(
        decoration: decoration,
        child: RoundedOrSquareClip(
          borderRadius: radius,
          square: holdsOverlay,
          child: Padding(padding: decoration.padding, child: child),
        ),
      ),
      child: bordered,
    );
  }

  // The GC wrap is applied by each build path exactly once, never here: choosing it on
  // gcOverlay moved the Stack across this chrome the moment the overlay mounted and set it,
  // which remounted every descendant.
  return bordered;
}

class CompositeImpl<T extends CompositeSwt, V extends VComposite>
    extends ScrollableImpl<T, V> implements GCGround {
  final DoubleTapDetector dblTap = DoubleTapDetector();

  /// A plain Composite's build reads no part of its size: [NoLayout] reads its bounds when it lays
  /// the children out. Its subclasses and a Composite with scroll bars draw from the size.
  @override
  bool sizeIsLayoutOnly(Size built, int width, int height) =>
      state.swt == 'Composite' && !hasStyle(state.style, SWT.H_SCROLL | SWT.V_SCROLL);

  @override
  bool get drawsInOwnLayer => true;

  Color? _renderedGround;

  @override
  VColor? get swtGround => state.background;

  @override
  Color? get renderedGround => _renderedGround;

  final FocusNode _surfaceFocus = NoDirectionalFocusNode(debugLabel: 'CompositeSurface');

  /// Stands in for [_surfaceFocus] around the children of a Composite that is no Tab stop, so the
  /// tree keeps its shape and the surface node stays unmounted: a request for it waits until the
  /// children are gone.
  final FocusNode _childrenFocus =
      FocusNode(debugLabel: 'CompositeChildren', canRequestFocus: false, skipTraversal: true);

  bool get _isSurface => state.children?.isEmpty ?? true;

  /// Whether this Composite's own node is its Tab stop; a Canvas holds the stop in a node of its own.
  bool get surfaceTakesTab => true;

  /// The node that takes this Composite's own focus, for a subclass that builds its own tree.
  @protected
  FocusNode get surfaceFocusNode => _surfaceFocus;

  /// [child] with this Composite's own focus stop, which Tab reaches only while [tabStop], for a
  /// subclass that builds its own tree.
  @protected
  Widget wrapSurfaceFocus(Widget child, {required bool tabStop}) => Focus(
        focusNode: _surfaceFocus,
        canRequestFocus: tabStop,
        skipTraversal: !tabStop,
        child: child,
      );

  /// Mounted when the Composite is childless, or has children and is a Tab stop (VControl.tabStop).
  /// A request while it is unmounted waits until it is mounted.
  @override
  FocusNode? get swtFocusNode => _surfaceFocus;

  /// Whether this composite's children are drawn as inset panels rather than at their own
  /// bounds -- the [SashPanelMarker] its build path installs, read from somewhere hit-testing
  /// can also reach it.
  bool get laysOutChildrenAsPanels => false;

  bool _surfaceFocusReported = false;

  void _reportSurfaceFocusIn() {
    if (_surfaceFocusReported) return;
    _surfaceFocusReported = true;
    widget.sendFocusFocusIn(state, null);
  }

  void _handleSurfaceFocusChange() {
    if (_surfaceFocus.hasPrimaryFocus) {
      _reportSurfaceFocusIn();
    } else if (_surfaceFocusReported) {
      _surfaceFocusReported = false;
      widget.sendFocusFocusOut(state, null);
    }
  }

  @override
  void initState() {
    super.initState();
    _surfaceFocus.addListener(_handleSurfaceFocusChange);
  }

  @override
  void dispose() {
    _surfaceFocus.removeListener(_handleSurfaceFocusChange);
    _surfaceFocus.dispose();
    _childrenFocus.dispose();
    super.dispose();
  }

  @override
  void takeFocusOnPress() {
    if (!_isSurface || _surfaceFocus.hasFocus) return;
    if ((state.style & SWT.NO_FOCUS) != 0) return;
    _surfaceFocus.requestFocus();
    _reportSurfaceFocusIn();
  }

  /// Pointer ids whose MouseDown this composite (not a descendant) forwarded to Java.
  final Set<int> capturedPointerDowns = {};

  @override
  Widget build(BuildContext context) {
    return buildComposite();
  }

  /// What this composite draws over its own [background] and under its children, as the Paint
  /// listener of an SWT custom widget draws under its child controls.
  Widget paintOverGround(Widget ground, Color background) => ground;

  @override
  Widget wrapWithGCOverlay(Widget child) {
    final gc = gcOverlay ?? (VGC()..id = state.id);
    final gcWidget = GCSwt<VGC>(key: gcOverlayKey, value: gc);

    return Stack(
      children: [
        child,
        if (gcOverlay != null && paintsGCOverlay)
          Positioned.fill(child: IgnorePointer(child: gcWidget))
        else
          Offstage(child: gcWidget),
      ],
    );
  }

  Widget stackGCUnderChildren(
      Widget Function(Widget) paintBackground, Widget children,
      {Widget Function(Widget gc)? decorateGC}) {
    final gc = gcOverlay ?? (VGC()..id = state.id);
    final gcWidget = GCSwt<VGC>(key: gcOverlayKey, value: gc);

    return Stack(
      children: [
        Positioned.fill(child: paintBackground(const SizedBox.expand())),
        if (gcOverlay != null)
          Positioned.fill(child: IgnorePointer(child: decorateGC?.call(gcWidget) ?? gcWidget))
        else
          Offstage(child: gcWidget),
        children,
      ],
    );
  }

  Widget buildComposite() {
    final isPanelChild = SashPanelMarker.of(context);
    final widgetTheme = Theme.of(context).extension<CompositeThemeExtension>()!;
    final enabled = state.enabled ?? true;
    final children = state.children;

    // state.background already resolves inheritance (DartControl.getBackground(), Java side)
    // and always wins when set; ParentBackgroundScope.backgroundOf only fills in the default
    // for a Composite with no color of its own (e.g. a control hosted on a ToolBar band).
    // Inside a trim bar that default is the bar's ground at any depth: the scope above stops at
    // each INHERIT_NONE Composite, and a contribution nested two levels down would otherwise paint
    // the generic Composite color as a block across the bar.
    final backgroundColor = getCompositeBackgroundColor(
      context,
      state,
      widgetTheme,
      isEnabled: enabled,
      parentBackground:
          ParentBackgroundScope.backgroundOf(context) ?? ToolbarAreaMarker.backgroundOf(context),
      showsParentGround: ToolbarAreaMarker.showsBarGround(context, state.background),
    );
    final decorationImage = ImageUtils.buildTiledBackgroundImage(state.backgroundImage);
    // Inherited backgroundImage is already painted once by the ancestor that owns it
    // (ShellImpl.buildComposite); stay transparent so it isn't occluded by our own fill.
    final showsInheritedImage = state.backgroundImage == null &&
        ParentBackgroundScope.backgroundImageOf(context) != null;
    _renderedGround = decorationImage == null && !showsInheritedImage ? backgroundColor : null;

    Widget fillGround(Widget child) {
      if (showsInheritedImage) return child;
      if (decorationImage == null) return ColoredBox(color: backgroundColor, child: child);
      return DecoratedBox(
        decoration: BoxDecoration(color: backgroundColor, image: decorationImage),
        child: child,
      );
    }

    Widget paintBackground(Widget child) => paintOverGround(fillGround(child), backgroundColor);

    // Java decides whether Tab stops here (VControl.tabStop): a Composite that hooks a key event,
    // children or not.
    final tabStop = state.tabStop ?? false;
    if (children == null || children.isEmpty) {
      final content = Focus(
        focusNode: _surfaceFocus,
        skipTraversal: !(tabStop && surfaceTakesTab),
        child: wrap(paintBackground(const SizedBox.expand()), ownLayer: false),
      );
      // Hidden Composite: the chrome Listener sits outside wrap()'s Visibility gate, so it would keep
      // stealing clicks from a shown sibling stacked at the same bounds (e.g. a CTabFolder page).
      if (state.visible != null && !state.visible!) return content;
      return inOwnLayer(wrapCompositeInteractionChrome(this, content));
    }

    // Re-scopes background inheritance for this composite's own children instead of leaving a
    // distant ancestor's ParentBackgroundScope (e.g. a Shell's) visible unchanged straight
    // through -- matches SWT's per-Composite backgroundMode, where INHERIT_NONE (the default)
    // stops a parent's color from reaching grandchildren that never opted in.
    final rawLayout = wrapBackgroundInheritanceScope(
      context: context,
      backgroundMode: state.backgroundMode,
      inheritsBackground: state.inheritsBackground ?? false,
      effectiveBackground: backgroundColor,
      backgroundImage: state.backgroundImage,
      child: NoLayout(children: children, composite: state),
    );
    // Dropped, not kept alive out of sight: what a hidden control holds lives in the registry and
    // goes on being updated with nothing rendering it, so there is nothing to preserve here and no
    // reason to go on building and laying out a subtree nobody can see. A Browser in it is the
    // exception: it loads its page while hidden, as natively (keepBrowserOutOfSight).
    return keepBrowserOutOfSight(state, hidden, () => _buildShown(rawLayout, paintBackground,
        tabStop: tabStop, isPanelChild: isPanelChild));
  }

  Widget _buildShown(Widget rawLayout, Widget Function(Widget) paintBackground,
      {required bool tabStop, required bool isPanelChild}) {
    final Widget inner = isPanelChild
        ? SashPanelMarker(active: false, child: rawLayout)
        : rawLayout;

    // wrapCompositeInteractionChrome(), unlike wrap() above, never applies wrapDnd() —
    // apply it explicitly so a Composite with children can still be a Draggable/DragTarget.
    // Any composite: one whose build reads its size says so (sizeIsLayoutOnly), and a Shell, which
    // places itself from where its bounds stand, says that (buildsFromPosition).
    builtAtBounds();
    final gcWrapped = stackGCUnderChildren(paintBackground, inner);
    final dndWrapped = wrapsWholeWidgetForDnd ? wrapDnd(gcWrapped) : gcWrapped;
    // A Composite that is a Tab stop is reached before its children.
    final focusable = Focus(
      focusNode: tabStop && surfaceTakesTab ? _surfaceFocus : _childrenFocus,
      child: dndWrapped,
    );
    return inOwnLayer(blockWhenDisabled(wrapCompositeInteractionChrome(this, focusable)));
  }
}
