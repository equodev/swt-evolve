import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/widgets.dart';

/// Whether a native overlay is placed by the tree above it, and hidden by its plugin under a scale
/// or a clip that is not a rectangle: the Linux web view, a GTK widget drawn over the Flutter view.
/// Elsewhere the web view is part of the tree (a texture on Windows, a platform view on macOS, an
/// iframe on the web), drawn under whatever the tree applies.
bool get nativeOverlaysTrackTree => !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

/// Builds what holds [child] knowing whether a native overlay ([NativeOverlay]) is in it, so that a
/// shape the overlay cannot be shown through (a scale, rounded corners) gives way to one it can.
///
/// `holdsOverlay` is true only where overlays track the tree ([nativeOverlaysTrackTree]). It is
/// learnt the frame after an overlay comes or goes: the scope is its ancestor, which cannot be
/// rebuilt while the overlay is being built or taken out.
class NativeOverlayScope extends StatefulWidget {
  const NativeOverlayScope({super.key, required this.builder, required this.child});

  final Widget Function(BuildContext context, bool holdsOverlay, Widget child) builder;
  final Widget child;

  @override
  State<NativeOverlayScope> createState() => _NativeOverlayScopeState();
}

class _NativeOverlayScopeState extends State<NativeOverlayScope> {
  /// The overlays in [child], counted in every scope that holds them.
  int _overlays = 0;
  _NativeOverlayScopeState? _parent;

  void _count(int delta) {
    final held = _overlays > 0;
    _overlays += delta;
    _parent?._count(delta);
    if (mounted && held != _overlays > 0) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _moveTo(_enclosingScope(context));
  }

  @override
  void activate() {
    super.activate();
    _moveTo(_enclosingScope(context));
  }

  @override
  void deactivate() {
    _moveTo(null);
    super.deactivate();
  }

  /// Counts what this holds in [parent] instead of the scope it was counted in. Where overlays do not
  /// track the tree nothing is counted, so nothing is scheduled either.
  void _moveTo(_NativeOverlayScopeState? parent) {
    if (!nativeOverlaysTrackTree && _parent == null) return;
    _afterFrame(() {
      if (identical(_parent, parent)) return;
      _parent?._count(-_overlays);
      _parent = parent;
      parent?._count(_overlays);
    });
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _overlays > 0 && nativeOverlaysTrackTree, _ScopeMarker(scope: this, child: widget.child));
}

class _ScopeMarker extends InheritedWidget {
  const _ScopeMarker({required this.scope, required super.child});

  final _NativeOverlayScopeState scope;

  @override
  bool updateShouldNotify(_ScopeMarker oldWidget) => false;
}

_NativeOverlayScopeState? _enclosingScope(BuildContext context) =>
    context.getInheritedWidgetOfExactType<_ScopeMarker>()?.scope;

/// Counts and scope moves are applied in the order they happened, each once the frame is done.
void _afterFrame(VoidCallback apply) {
  SchedulerBinding.instance.addPostFrameCallback((_) => apply());
  SchedulerBinding.instance.ensureVisualUpdate();
}

/// Marks [child] as a native overlay to the [NativeOverlayScope]s that hold it.
class NativeOverlay extends StatefulWidget {
  const NativeOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<NativeOverlay> createState() => _NativeOverlayState();
}

class _NativeOverlayState extends State<NativeOverlay> {
  _NativeOverlayScopeState? _countedIn;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _countIn(_enclosingScope(context));
  }

  @override
  void activate() {
    super.activate();
    _countIn(_enclosingScope(context));
  }

  @override
  void deactivate() {
    _countIn(null);
    super.deactivate();
  }

  void _countIn(_NativeOverlayScopeState? scope) {
    if (!nativeOverlaysTrackTree && _countedIn == null) return;
    _afterFrame(() {
      if (identical(_countedIn, scope)) return;
      _countedIn?._count(-1);
      _countedIn = scope;
      scope?._count(1);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Clips [child] to [borderRadius], or to a plain rectangle when [square]: the same two render
/// objects either way, so that changing between them keeps the state of everything in [child].
class RoundedOrSquareClip extends StatelessWidget {
  const RoundedOrSquareClip({super.key, required this.borderRadius, required this.square, required this.child});

  final BorderRadius borderRadius;
  final bool square;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: borderRadius,
    clipBehavior: square ? Clip.none : Clip.antiAlias,
    child: ClipRect(clipBehavior: square ? Clip.hardEdge : Clip.none, child: child),
  );
}
