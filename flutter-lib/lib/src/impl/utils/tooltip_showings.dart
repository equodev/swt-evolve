import 'package:flutter/widgets.dart';

import '../../gen/tooltip.dart';

/// Keys the tooltips a window draws by showing, not only by id.
///
/// A tooltip Java hides and shows again leaves the window's list and comes back. When both lists
/// reach the client before the next frame, an id-only key would keep the old element, and with it
/// the press that dismissed the earlier showing: the tooltip would then never be drawn again.
class TooltipShowings {
  final Map<int, int> _showing = {};
  int _next = 0;

  /// Records the tooltips one delivery lists; call it for every delivery, not once per frame.
  void update(Iterable<VToolTip>? shown) {
    final ids = {for (final tooltip in shown ?? const <VToolTip>[]) tooltip.id};
    _showing.removeWhere((id, _) => !ids.contains(id));
    for (final id in ids) {
      _showing.putIfAbsent(id, () => _next++);
    }
  }

  Key keyOf(VToolTip tooltip) => ValueKey(('tooltip', tooltip.id, _showing[tooltip.id]));
}
