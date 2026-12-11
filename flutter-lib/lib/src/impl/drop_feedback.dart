import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../custom/view_rails.dart';
import '../theme/theme_extensions/view_rails_theme_extension.dart';

/// A drag and drop's feedback shell, drawn from its region rather than with its own colours.
///
/// The Eclipse workbench marks a drop target with a shell over the window whose region is the outline
/// of the target: rings of thin bars, and a bar alone where a view would go between two tabs. Each
/// ring is drawn as the box it surrounds, filled with a tint and edged, and a bar alone as a line.
class DropFeedback extends StatelessWidget {
  const DropFeedback({super.key, required this.rects, required this.size});

  /// The region's rectangles, four numbers each, in the shell's coordinates.
  final List<int> rects;
  final Size size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).extension<ViewRailsThemeExtension>()!;
    return IgnorePointer(
      child: ValueListenableBuilder<RailDrop?>(
        valueListenable: ViewRails.drop,
        // A stack on a rail shows a drop on its header itself, and the bar between its hidden tabs
        // would mark nothing the user sees.
        builder: (context, railDrop, _) => CustomPaint(
          size: size,
          painter: _DropFeedbackPainter(
            boxes(rects),
            fill: theme.dropBackground,
            edge: theme.indicatorColor,
            width: theme.dropLineWidth,
            lines: railDrop == null,
          ),
        ),
      ),
    );
  }

  /// The region's rectangles grouped into the shapes they draw: the rectangles that touch one another
  /// make one, and each shape is given by its bounds.
  @visibleForTesting
  static List<Rect> boxes(List<int> rects) {
    final parts = <Rect>[
      for (var at = 0; at + 3 < rects.length; at += 4)
        Rect.fromLTWH(rects[at].toDouble(), rects[at + 1].toDouble(), rects[at + 2].toDouble(),
            rects[at + 3].toDouble()),
    ].where((r) => !r.isEmpty).toList();
    final shapes = <Rect>[];
    for (final part in parts) {
      var shape = part;
      // A shape that grows can reach one it was already checked against.
      for (var merged = true; merged;) {
        merged = false;
        for (var i = shapes.length - 1; i >= 0; i--) {
          if (!shapes[i].inflate(1).overlaps(shape)) continue;
          shape = shape.expandToInclude(shapes.removeAt(i));
          merged = true;
        }
      }
      shapes.add(shape);
    }
    // A pixel alone marks no target: the workbench adds one to keep a region's extent.
    return shapes.where((s) => math.max(s.width, s.height) > lineThickness).toList();
  }

  /// The thickness up to which a shape is a line rather than a box.
  static const double lineThickness = 6;
}

class _DropFeedbackPainter extends CustomPainter {
  _DropFeedbackPainter(this.shapes, {required this.fill, required this.edge, required this.width, required this.lines});

  final List<Rect> shapes;
  final Color fill, edge;
  final double width;
  final bool lines;

  @override
  void paint(Canvas canvas, Size size) {
    final fillPaint = Paint()..color = fill;
    final edgePaint = Paint()
      ..color = edge
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    final linePaint = Paint()..color = edge;
    for (final shape in shapes) {
      if (math.min(shape.width, shape.height) <= DropFeedback.lineThickness) {
        if (lines) canvas.drawRect(shape, linePaint);
        continue;
      }
      final box = RRect.fromRectAndRadius(shape.deflate(width / 2), const Radius.circular(4));
      canvas.drawRRect(box, fillPaint);
      canvas.drawRRect(box, edgePaint);
    }
  }

  @override
  bool shouldRepaint(_DropFeedbackPainter old) =>
      !listEquals(shapes, old.shapes) || fill != old.fill || edge != old.edge || width != old.width || lines != old.lines;
}
