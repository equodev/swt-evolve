import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../theme/theme_extensions/scrolledcomposite_theme_extension.dart';

/// [value] held between [lo] and [hi], tolerating a [hi] below [lo].
///
/// Every scrollbar dimension here is an upper bound taken from the live track size, so a bar
/// laid out shorter than a thumb's floor (a collapsed sash pane, a zero-sized first layout pass)
/// inverts the pair. num.clamp answers that with an ArgumentError, and these calls sit inside
/// LayoutBuilder's builder and CustomPainter.paint -- the throw escapes into the pipeline and
/// aborts the frame's whole layout/paint pass, freezing every widget in it, not just this
/// scrollbar. A track too short for the thumb is not an error; the thumb just fills it.
double confineToTrack(double value, double lo, double hi) {
  if (hi <= 0) return 0;
  if (hi <= lo) return hi;
  return value.clamp(lo, hi);
}

/// The room a scroll bar takes from the content beside it, as Java's client area counts it
/// (`Sizes.SCROLL_BAR_SIZE`).
const double scrollBarRoom = 17.0;

/// The floor a thumb is never drawn below, so it stays grabbable. Java repeats it in
/// ScrollBarHelper (MIN_THUMB) to answer getThumbBounds without a round trip: change both together.
const double scrollBarMinThumbSize = 16.0;

/// The thumb of a scroll bar Evolve draws, on a track [trackSize] long: it shows [visible] of the
/// whole and moves between the values [min] and [max] (the last value the thumb can reach).
class ScrollBarGeometry {
  final double trackSize;
  final double visible;
  final double min;
  final double max;

  const ScrollBarGeometry({
    required this.trackSize,
    required this.visible,
    required this.min,
    required this.max,
  });

  double get _span => max - min;

  double get thumbSize {
    if (visible >= 1) return trackSize < 0 ? 0 : trackSize;
    return confineToTrack(trackSize * visible, scrollBarMinThumbSize, trackSize);
  }

  /// How far the thumb's start can move along the track.
  double get travel => trackSize - thumbSize;

  double thumbOffset(double value) {
    if (_span <= 0 || travel <= 0) return 0;
    return confineToTrack((value - min) / _span * travel, 0, travel);
  }

  /// The value that puts the thumb's start at [offset] along the track.
  double valueAt(double offset) {
    if (_span <= 0 || travel <= 0) return min;
    return (min + offset.clamp(0.0, travel) / travel * _span).clamp(min, max);
  }

  /// The value a thumb at [startValue] has once the pointer holding it has moved [delta].
  double dragged(double startValue, double delta) {
    if (_span <= 0 || travel <= 0) return startValue;
    return (startValue + delta / travel * _span).clamp(min, max);
  }

  /// Where a press at [at] along the track moves a thumb at [value]: centred under the pointer,
  /// or, when [paging], [pageIncrement] towards it. Null for a press on the thumb, or when the
  /// thumb has nowhere to go.
  double? pressTarget(double at, double value,
      {required bool paging, required double pageIncrement}) {
    if (_span <= 0 || travel <= 0) return null;
    final offset = thumbOffset(value);
    if (at >= offset && at <= offset + thumbSize) return null;
    if (!paging) return valueAt(at - thumbSize / 2);
    final step = at > offset ? pageIncrement : -pageIncrement;
    return (value + step).clamp(min, max);
  }
}

/// The thumb colour of every scroll bar Evolve draws: the theme's hover colour while the pointer
/// is over the bar or drags its thumb ([active]), the rest colour otherwise or when disabled.
Color scrollBarThumbColor(ScrolledCompositeThemeExtension theme,
        {required bool active, required bool enabled}) =>
    active && enabled ? theme.scrollbarThumbHoverColor : theme.scrollbarThumbColor;

/// A scroll bar: a rounded thumb of [thumbSize] at [thumbOffset] along the track, [thickness]
/// across and centred in it, over a track of [trackColor].
class ScrollBarPainter extends CustomPainter {
  final bool vertical;
  final double thumbSize;
  final double thumbOffset;
  final Color trackColor;
  final Color thumbColor;
  final double thickness;
  final double radius;

  /// While true, the thumb is drawn in [activeThumbColor]; a change repaints it without a rebuild.
  final ValueListenable<bool>? active;
  final Color? activeThumbColor;

  const ScrollBarPainter({
    required this.vertical,
    required this.thumbSize,
    required this.thumbOffset,
    required this.trackColor,
    required this.thumbColor,
    required this.thickness,
    required this.radius,
    this.active,
    this.activeThumbColor,
  }) : super(repaint: active);

  /// Where the thumb is drawn in a bar of [size].
  Rect thumbRect(Size size) {
    if (vertical) {
      return Rect.fromLTWH(
        (size.width - thickness) / 2,
        thumbOffset,
        thickness,
        confineToTrack(thumbSize, 8.0, size.height),
      );
    }
    return Rect.fromLTWH(
      thumbOffset,
      (size.height - thickness) / 2,
      confineToTrack(thumbSize, 8.0, size.width),
      thickness,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (trackColor.alpha > 0) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, size.height),
        Paint()..color = trackColor,
      );
    }
    final hot = active?.value ?? false;
    canvas.drawRRect(
      RRect.fromRectAndRadius(thumbRect(size), Radius.circular(radius)),
      Paint()..color = hot ? (activeThumbColor ?? thumbColor) : thumbColor,
    );
  }

  @override
  bool shouldRepaint(ScrollBarPainter old) =>
      old.vertical != vertical ||
      old.thumbSize != thumbSize ||
      old.thumbOffset != thumbOffset ||
      old.thumbColor != thumbColor ||
      old.trackColor != trackColor ||
      old.thickness != thickness ||
      old.radius != radius ||
      old.active != active ||
      old.activeThumbColor != activeThumbColor;
}
