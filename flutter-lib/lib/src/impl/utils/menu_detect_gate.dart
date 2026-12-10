import 'package:flutter/widgets.dart';

import 'veto_gate.dart';
import '../../gen/widgets.dart' show WireChannel;

/// Holds a context menu until Java's `MenuDetectListener`s have had their say.
///
/// No arming leg: a right-click needs no focus, so Java has no event on which to announce that a
/// veto is possible, and every menu pays one round trip. Affordable for a single gesture, and
/// bounded by the fail-open timer.
class MenuDetectGate {
  MenuDetectGate._();

  /// One gate per control whose menu it holds, by id, from its first right-click until it goes away.
  static final Map<int, VetoGate> _gates = {};

  /// Call before sending the MenuDetect so queue order matches Java's answers.
  ///
  /// [open] runs at most once: on a `doit` verdict, or on the fail-open timeout when [canOpenEarly]
  /// holds. A verdict after a timeout that opened nothing still opens.
  static void withhold(int type, int id, VoidCallback open,
      {bool Function() canOpenEarly = _always}) {
    final gate = _gates.putIfAbsent(id, () {
      final created = VetoGate.optimistic(WireChannel.menuVerdict);
      created.attach(type, id);
      return created;
    });
    var opened = false;
    void openOnce() {
      if (opened) return;
      opened = true;
      open();
    }

    gate.propose((doit) {
      if (doit) openOnce();
    }, onTimeout: () {
      if (canOpenEarly()) openOnce();
    });
  }

  static bool _always() => true;

  /// Drops the gate of the control [id], when it goes away.
  static void forget(int id) => _gates.remove(id)?.detach();

  @visibleForTesting
  static int get gates => _gates.length;

  /// The controls whose menu waits for Java's verdict, with how many verdicts each waits for.
  @visibleForTesting
  static Iterable<({int type, int id, int unanswered})> get held => [
        for (final MapEntry(key: id, value: gate) in _gates.entries)
          if (gate.unanswered > 0) (type: gate.wireType, id: id, unanswered: gate.unanswered),
      ];
}
