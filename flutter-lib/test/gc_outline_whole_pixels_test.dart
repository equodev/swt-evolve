// A thin outline under SWT.DEFAULT antialiasing lands on whole device pixels, as Win32 GDI draws
// it: no half-covered pixel along a round rectangle's arcs or at a line's ends, corners as dark as
// the straight edges, and a hairline one device row thick at a fractional scale.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/comm/tagged_values.dart';
import 'package:swtflutter/src/gen/gc.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/gcdrawer_evolve.dart';
import 'support/channels.dart' as channels;

const _w = 60, _h = 40;
const _color = Color(0xFF000000);

Future<Uint8List> _render(void Function(ui.Canvas) paint, double scale) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..drawRect(Rect.fromLTWH(0, 0, _w * scale, _h * scale), Paint()..color = const Color(0xFFFFFFFF))
    ..scale(scale);
  paint(canvas);
  final image = await recorder.endRecording().toImage((_w * scale).round(), (_h * scale).round());
  return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
}

/// 0 is white, 1 is full black.
double _darkness(Uint8List rgba, int width, int x, int y) {
  final i = (y * width + x) * 4;
  return 1 - (rgba[i] + rgba[i + 1] + rgba[i + 2]) / 3 / 255;
}

/// Pixels that are neither the background nor the full stroke colour.
int _soft(Uint8List rgba, double scale) {
  final width = (_w * scale).round(), height = (_h * scale).round();
  var soft = 0;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final d = _darkness(rgba, width, x, y);
      if (d > 0.03 && d < 0.97) soft++;
    }
  }
  return soft;
}

int _full(Uint8List rgba, double scale) {
  final width = (_w * scale).round(), height = (_h * scale).round();
  var full = 0;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      if (_darkness(rgba, width, x, y) > 0.97) full++;
    }
  }
  return full;
}

/// The darkest pixel of each corner square of [rect] (side [radius]), the lightest of the four.
double _cornerMin(Uint8List rgba, double scale, Rect rect, double radius) {
  final width = (_w * scale).round();
  double darkest(double left, double top) {
    var max = 0.0;
    for (var y = (top * scale).floor() - 1; y <= ((top + radius) * scale).ceil(); y++) {
      for (var x = (left * scale).floor() - 1; x <= ((left + radius) * scale).ceil(); x++) {
        max = max > _darkness(rgba, width, x, y) ? max : _darkness(rgba, width, x, y);
      }
    }
    return max;
  }

  return [
    darkest(rect.left, rect.top),
    darkest(rect.right - radius, rect.top),
    darkest(rect.left, rect.bottom - radius),
    darkest(rect.right - radius, rect.bottom - radius),
  ].reduce((a, b) => a < b ? a : b);
}

/// Device rows carrying ink in column [x], from the top down to [yEnd].
int _rows(Uint8List rgba, double scale, int x, int yEnd) {
  final width = (_w * scale).round();
  var rows = 0;
  for (var y = 0; y < yEnd; y++) {
    if (_darkness(rgba, width, x, y) > 0.03) rows++;
  }
  return rows;
}

void main() {
  const rect = Rect.fromLTWH(10, 10, 30, 20);

  for (final strokeWidth in [0.0, 1.0]) {
    for (final arc in [6, 12]) {
      for (final scale in [1.0, 1.5]) {
        test('a round rectangle outline of arc $arc, width $strokeWidth, covers whole pixels at scale $scale',
            () async {
          final rgba = await _render(
              (c) => RoundRectShape(rect, arc / 2, arc / 2, _color, strokeWidth, SWT.CAP_FLAT, SWT.JOIN_MITER)
                  .draw(c),
              scale);
          expect(_soft(rgba, scale), 0, reason: 'antialiased arc pixels');
          expect(_cornerMin(rgba, scale, rect, arc / 2), 1.0, reason: 'a corner lighter than the edges');
        });
      }
    }

    test('a horizontal line of width $strokeWidth covers both its end pixels', () async {
      final rgba = await _render(
          (c) => LineShape(const Offset(10, 20), const Offset(40, 20), _color, strokeWidth, SWT.CAP_FLAT,
                  SWT.JOIN_MITER)
              .draw(c),
          1);
      expect(_soft(rgba, 1), 0, reason: 'half-covered end pixels');
      expect(_full(rgba, 1), 31);
    });
  }

  for (final scale in [1.25, 1.5]) {
    test('a horizontal hairline is one device row thick at scale $scale', () async {
      final rgba = await _render(
          (c) => LineShape(const Offset(10, 20), const Offset(40, 20), _color, 0, SWT.CAP_FLAT, SWT.JOIN_MITER)
              .draw(c),
          scale);
      expect(_rows(rgba, scale, (25 * scale).round(), (_h * scale).round()), 1);
    });

    test('a hairline rectangle is one device row thick at scale $scale', () async {
      final rgba =
          await _render((c) => RectShape(rect, _color, 0, SWT.CAP_FLAT, SWT.JOIN_MITER).draw(c), scale);
      expect(_rows(rgba, scale, (25 * scale).round(), (20 * scale).round()), 1);
    });
  }

  test('under SWT.ON a thin round rectangle outline stays antialiased', () async {
    final rgba = await _render(
        (c) => RenderHintsShape(
            true, null, [RoundRectShape(rect, 6, 6, _color, 1, SWT.CAP_FLAT, SWT.JOIN_MITER)],
            antiAliasThin: true).draw(c),
        1);
    expect(_soft(rgba, 1), greaterThan(0), reason: 'the arcs land on whole pixels');
  });

  test('a hairline under a rotated canvas is one device pixel wide', () async {
    const from = Offset(10, 20), to = Offset(40, 20);
    final rgba = await _render((c) {
      c.rotate(0.3);
      LineShape(from, to, _color, 0, SWT.CAP_FLAT, SWT.JOIN_MITER).draw(c);
    }, 2);
    final hairline = await _render((c) {
      c.rotate(0.3);
      // The half-unit shift of an odd stroke, then what the canvas makes of a width of 0: one pixel.
      c.drawLine(from + const Offset(0.5, 0.5), to + const Offset(0.5, 0.5), Paint()
        ..isAntiAlias = false
        ..color = _color
        ..strokeWidth = 0
        ..strokeCap = getStrokeCap(SWT.CAP_FLAT)
        ..strokeJoin = getStrokeJoin(SWT.JOIN_MITER));
    }, 2);
    expect(rgba, hairline);
    expect(_soft(rgba, 2), 0);
    expect(_full(rgba, 2), lessThan(70), reason: 'a hairline 60 device pixels long, stroked wider than one');
  });

  test('two thin strokes drawn under SWT.ON share one hints wrapper', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final state = VGC.empty()
      ..id = 946001
      ..antialias = SWT.ON
      ..lineWidth = 1;
    final d = GCDrawer.embedded(state);
    addTearDown(d.dispose);
    for (final y in [10, 20]) {
      d.onDrawLineintintintint(VGCDrawLineintintintint()
        ..x1 = 5
        ..y1 = y
        ..x2 = 50
        ..y2 = y);
    }
    EquoCommService.commForTesting
        .receiveBinary(channels.frame('GC/946001/gcDispose', TaggedValues.encode({'fullRepaint': true})));
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final hints = d.shapes.whereType<RenderHintsShape>().toList();
    expect(hints, hasLength(1));
    expect(hints.single.antiAliasThin, isTrue);
    expect(hints.single.children, hasLength(2));
  });
}
