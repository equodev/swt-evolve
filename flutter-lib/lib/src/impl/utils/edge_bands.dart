import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Calls [paint] once per corner of a box of [size], clipped to a [corner]-wide square there, and
/// once per edge, clipped to an [edge]-deep strip along it between the corners.
///
/// The bounds a layer records are what it takes the pointer from: on macOS a platform view (a
/// Browser's web view) under any of them gets no clicks. A clip bounds what an op records, so an
/// outline painted over a control through this keeps only its edges from the views inside.
void paintInEdgeBands(Canvas canvas, Size size, void Function(Canvas canvas) paint,
    {required double corner, required double edge}) {
  final w = size.width;
  final h = size.height;
  final cx = math.min(corner, w / 2);
  final cy = math.min(corner, h / 2);
  final ex = math.min(edge, w / 2);
  final ey = math.min(edge, h / 2);
  // One past the box, for the antialiased pixels of a stroke along its edge.
  for (final r in [
    Rect.fromLTRB(-1, -1, cx, cy),
    Rect.fromLTRB(w - cx, -1, w + 1, cy),
    Rect.fromLTRB(-1, h - cy, cx, h + 1),
    Rect.fromLTRB(w - cx, h - cy, w + 1, h + 1),
    Rect.fromLTRB(cx, -1, w - cx, ey),
    Rect.fromLTRB(cx, h - ey, w - cx, h + 1),
    Rect.fromLTRB(-1, cy, ex, h - cy),
    Rect.fromLTRB(w - ex, cy, w + 1, h - cy),
  ]) {
    if (r.isEmpty) continue;
    canvas.save();
    canvas.clipRect(r, doAntiAlias: false);
    paint(canvas);
    canvas.restore();
  }
}

/// Paints [decoration], one that draws only a border [width] wide with corners of [radius], over
/// the child through [paintInEdgeBands].
class EdgeBandsDecorationPainter extends CustomPainter {
  final Decoration decoration;
  final double corner;
  final double edge;

  EdgeBandsDecorationPainter(this.decoration, {required double radius, required double width})
      : corner = radius + width + 1,
        edge = width + 1;

  @override
  void paint(Canvas canvas, Size size) {
    final painter = decoration.createBoxPainter();
    final configuration = ImageConfiguration(size: size);
    paintInEdgeBands(canvas, size, (c) => painter.paint(c, Offset.zero, configuration),
        corner: corner, edge: edge);
    painter.dispose();
  }

  @override
  bool shouldRepaint(EdgeBandsDecorationPainter oldDelegate) =>
      oldDelegate.decoration != decoration ||
      oldDelegate.corner != corner ||
      oldDelegate.edge != edge;
}
