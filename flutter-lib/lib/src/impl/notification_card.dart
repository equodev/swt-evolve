import 'dart:async';

import 'package:flutter/material.dart';

import '../gen/shell.dart';
import '../theme/theme_extensions/toast_theme_extension.dart';
import 'dialog_frame.dart';
import 'widget_config.dart';

/// Inside a shell drawn as a notification card: its separators are not drawn, the card's padding
/// sets its content apart.
class NotificationCardScope extends InheritedWidget {
  const NotificationCardScope({super.key, required super.child});

  static bool isIn(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NotificationCardScope>() != null;

  @override
  bool updateShouldNotify(NotificationCardScope oldWidget) => false;
}

/// How long a notification card takes to slide in and out; zero when animations are off or the
/// theme has no toast look.
(Duration, Duration) notificationSlideDurations(BuildContext context) {
  if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return (Duration.zero, Duration.zero);
  final theme = Theme.of(context).extension<ToastThemeExtension>();
  if (theme == null) return (Duration.zero, Duration.zero);
  return (theme.slideInDuration, theme.fadeOutDuration);
}

/// Slides [child] in from the window's side as it is first shown, and back out once [leaving]:
/// the toast's motion.
class NotificationSlide extends StatefulWidget {
  final bool leaving;
  final Widget child;

  const NotificationSlide({super.key, required this.leaving, required this.child});

  @override
  State<NotificationSlide> createState() => _NotificationSlideState();
}

class _NotificationSlideState extends State<NotificationSlide> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, value: 0);
  late final CurvedAnimation _curve = toastCurve(_controller);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final (enter, exit) = notificationSlideDurations(context);
    _controller.duration = enter;
    _controller.reverseDuration = exit;
    if (_controller.status == AnimationStatus.dismissed && !widget.leaving) _controller.forward();
  }

  @override
  void didUpdateWidget(NotificationSlide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.leaving != oldWidget.leaving) {
      widget.leaving ? _controller.reverse() : _controller.forward();
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).extension<ToastThemeExtension>();
    return IgnorePointer(ignoring: widget.leaving, child: theme == null ? widget.child : theme.slide(_curve, widget.child));
  }
}

/// The notification shells that left a list of drawn shells, kept drawn as they were while they
/// slide out: Java has disposed or hidden them, so nothing of them answers input any more.
class LeavingShells {
  final Map<int, VShell> _leaving = {};
  final Map<int, Timer> _timers = {};

  /// The ids drawn under each leaving shell when it left, nearest first.
  final Map<int, List<int>> _below = {};
  /// What was drawn last, and which of it Java still listed.
  List<VShell> _last = const [];
  Set<int> _lastLive = const {};

  /// Whether the shell [id] is drawn only until it has slid out.
  bool isLeaving(int id) => _leaving.containsKey(id);

  /// [shells], with those that were notifications in the last list and are not in this one kept
  /// where they were drawn, so a shell opened since stays over them; with modern dialogs on. [rebuild]
  /// is called once one has slid out.
  List<VShell> withLeaving(BuildContext context, List<VShell> shells, {required VoidCallback rebuild}) {
    final now = {for (final s in shells) s.id};
    for (final id in now) {
      _leaving.remove(id);
      _below.remove(id);
      _timers.remove(id)?.cancel();
    }
    final exit = modernDialogs ? notificationSlideDurations(context).$2 : Duration.zero;
    if (exit > Duration.zero) {
      for (var i = 0; i < _last.length; i++) {
        final s = _last[i];
        if (!_lastLive.contains(s.id) || now.contains(s.id)) continue;
        if (!DialogPresentation.isNotification(s.presentation)) continue;
        _leaving[s.id] = s;
        _below[s.id] = [for (var j = i - 1; j >= 0; j--) _last[j].id];
        _timers[s.id] = Timer(exit, () {
          _timers.remove(s.id);
          _below.remove(s.id);
          if (_leaving.remove(s.id) != null) rebuild();
        });
      }
    }
    final drawn = [...shells];
    for (final s in _leaving.values) {
      final under = _below[s.id]!.map((id) => drawn.indexWhere((d) => d.id == id)).firstWhere((at) => at >= 0, orElse: () => -1);
      drawn.insert(under + 1, s);
    }
    _last = drawn;
    _lastLive = now;
    return drawn;
  }

  void dispose() {
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    _leaving.clear();
    _below.clear();
  }
}
