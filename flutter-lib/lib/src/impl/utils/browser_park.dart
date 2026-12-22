import 'package:flutter/widgets.dart';

import '../../comm/comm_frame.dart';
import '../../comm/v_registry.dart';
import '../../gen/browser.dart';
import 'out_of_sight.dart';

/// Holds, out of sight, each Browser that left the built tree while Java still holds it, so that it
/// keeps its web view and its page until it is built again somewhere, as natively: a Browser under
/// a hidden Shell or Canvas, or moved under a shell that is never opened, still has its page.
///
/// A Browser's widget carries a global key, so the park takes its element over in the frame it
/// leaves its place, and its place takes it back in the frame it returns. The park builds during
/// layout, which comes after the build that lets the Browser go and before the frame unmounts it.
/// A Browser Java disposed, which no parent lists as a child any more, is let go: its web view is
/// released then.
class BrowserPark extends StatefulWidget {
  const BrowserPark({super.key, required this.child});

  final Widget child;

  /// The park around [context], if any.
  static BrowserParkState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<BrowserParkState>();

  @override
  State<BrowserPark> createState() => BrowserParkState();
}

class BrowserParkState extends State<BrowserPark> {
  final Map<int, ({int key, Widget browser, Size size})> _parked = {};
  Element? _lot;
  bool _active = true;
  bool _checkDue = false;

  @override
  void initState() {
    super.initState();
    VRegistry.instance
      ..addGoneListener(release)
      ..addLetGoListener(_letGo);
  }

  @override
  void deactivate() {
    _active = false;
    super.deactivate();
  }

  @override
  void dispose() {
    VRegistry.instance
      ..removeGoneListener(release)
      ..removeLetGoListener(_letGo);
    super.dispose();
  }

  /// Takes [browser], whose element is leaving its place, unless Java disposed [value].
  void keep(VBrowser value, Widget browser) {
    final key = VRegistry.keyOf(value);
    if (!_active || !VRegistry.instance.attachedAt(key)) return;
    final bounds = value.bounds;
    final size = Size((bounds?.width ?? 0).toDouble(), (bounds?.height ?? 0).toDouble());
    _parked[value.id] = (key: key, browser: browser, size: size);
    _rebuildLot();
  }

  /// Gives up the Browser numbered [id]: built elsewhere again, or gone.
  void release(int id) {
    if (_parked.remove(id) != null) _rebuildLot();
  }

  /// Whether [context] is inside the park.
  static bool holds(BuildContext context) => context.findAncestorWidgetOfExactType<_Lot>() != null;

  // A parked Browser its parent let go of may have been disposed: checked once the run of frames is
  // applied, since a move names it in its new parent within the same run.
  void _letGo(int key) {
    if (_parked.isEmpty || _checkDue) return;
    _checkDue = true;
    EquoCommBase.whenApplied(() {
      _checkDue = false;
      if (!mounted) return;
      for (final MapEntry(key: id, value: parked) in [..._parked.entries]) {
        if (!VRegistry.instance.attachedAt(parked.key)) release(id);
      }
    });
  }

  // Marking a LayoutBuilder for a rebuild only asks for a layout, which a build may do: so the
  // Browser's deactivate, inside the build that lets it go, can still hand it over in this frame.
  void _rebuildLot() {
    final lot = _lot;
    if (lot != null && lot.mounted) lot.markNeedsBuild();
  }

  @override
  Widget build(BuildContext context) => Stack(
        clipBehavior: Clip.none,
        children: [
          widget.child,
          Positioned(
            left: 0,
            top: 0,
            width: 0,
            height: 0,
            child: LayoutBuilder(builder: (lot, _) {
              _lot = lot as Element;
              return _Lot(
                children: [
                  for (final MapEntry(key: id, value: parked) in _parked.entries)
                    Positioned(
                      key: ValueKey(id),
                      left: 0,
                      top: 0,
                      width: parked.size.width,
                      height: parked.size.height,
                      child: OutOfSight(hidden: true, child: parked.browser),
                    ),
                ],
              );
            }),
          ),
        ],
      );
}

/// The park's lot: a Stack that clips nothing, since on the web a parked Browser stays painted
/// ([browserHiddenStaysPainted]).
class _Lot extends Stack {
  const _Lot({required super.children}) : super(clipBehavior: Clip.none);
}
