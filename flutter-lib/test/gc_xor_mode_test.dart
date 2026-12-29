// draw2d and GEF draw every piece of transient feedback in XOR mode, and they draw it *white* —
// `MarqueeSelectionTool.MarqueeRectangleFigure.paintFigure` does `setXORMode(true)` then
// `setForegroundColor(ColorConstants.white)` (verified with javap on gef 3.11.0.201606061308).
// The inversion is what makes it visible; painted normally it is opaque white on a light canvas,
// which is nothing at all.
//
// `VGC.XORMode` already crossed the wire — Java set it and the generated deserializer read it —
// and the drawer ignored it, so a GEF marquee drag changed zero pixels on the reported app.

import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/comm/channel_header.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/gc.dart';
import 'package:swtflutter/src/impl/gcdrawer_evolve.dart';
import 'package:swtflutter/src/comm/tagged_values.dart';
import 'support/gc_frames.dart';
import 'package:swtflutter/src/gen/widgets.dart' show WireKey;
import 'package:swtflutter/src/testing/gc_stats.dart';

void _deliver(String actionId, Map<String, dynamic> payload) => receive(actionId, tagged(payload));

Future<void> _settle() async {
  for (var i = 0; i < 40; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Every shape in [shapes], flattened through the wrapper shapes.
List<Shape> _flatten(List<Shape> shapes) {
  final out = <Shape>[];
  void walk(List<Shape> list) {
    for (final s in list) {
      out.add(s);
      if (s is XorShape) walk(s.children);
      if (s is TransformShape) walk(s.children);
      if (s is ClipPathShape) walk(s.children);
      if (s is RegionShape) walk(s.ops);
    }
  }

  walk(shapes);
  return out;
}

/// Renders [shapes] over an opaque white backdrop and reads back the centre pixel.
Future<ui.Color> _paintAndSample(List<Shape> shapes, {int size = 12}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
      Paint()..color = const ui.Color(0xFFFFFFFF));
  for (final s in shapes) {
    s.draw(canvas);
  }
  final image = await recorder.endRecording().toImage(size, size);
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final b = data!.buffer.asUint8List();
  final i = ((size ~/ 2) * size + (size ~/ 2)) * 4;
  final c = ui.Color.fromARGB(b[i + 3], b[i], b[i + 1], b[i + 2]);
  image.dispose();
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const gcId = 8801;

  /// A white horizontal line across the middle, exactly as the marquee draws it.
  void whiteLineAcross() => receive('GC/$gcId/b', gcOp('drawLineintintintint', [0, 6, 12, 6]));

  void setForegroundWhite() => receive('GC/$gcId/b',
      gcState(VGC.empty()..foreground = colourOf(255, 255, 255), changed: {WireKey.k_GC_foreground}));

  test('a white line drawn in XOR mode inverts the white backdrop to black', () async {
    late List<Shape> committed;
    GCDrawer.embedded(
      VGC()
        ..swt = 'GC'
        ..id = gcId
        ..XORMode = true
        ..lineWidth = 6
        ..foreground = (VColor()
          ..red = 255
          ..green = 255
          ..blue = 255
          ..alpha = 255),
      onShapesUpdated: (s) => committed = List<Shape>.from(s),
    );

    whiteLineAcross();
    _deliver('GC/$gcId/gcDispose', {'fullRepaint': false});
    await _settle();

    expect(_flatten(committed).whereType<XorShape>(), hasLength(1),
        reason: 'an op drawn while XORMode is on must be wrapped so it inverts');

    final sampled = await _paintAndSample(committed);
    expect(sampled.red, lessThan(64),
        reason: 'white XOR white is black — this is what makes the marquee visible; '
            'painted normally the sample stays 0xFF and the rubber band is invisible');
    expect(sampled.green, lessThan(64));
    expect(sampled.blue, lessThan(64));
  });

  test('the same line without XOR mode stays white, and is wrapped in nothing', () async {
    late List<Shape> committed;
    GCDrawer.embedded(
      VGC()
        ..swt = 'GC'
        ..id = gcId + 1
        ..lineWidth = 6
        ..foreground = (VColor()
          ..red = 255
          ..green = 255
          ..blue = 255
          ..alpha = 255),
      onShapesUpdated: (s) => committed = List<Shape>.from(s),
    );

    receive('GC/${gcId + 1}/b', gcOp('drawLineintintintint', [0, 6, 12, 6]));
    _deliver('GC/${gcId + 1}/gcDispose', {'fullRepaint': false});
    await _settle();

    expect(_flatten(committed).whereType<XorShape>(), isEmpty,
        reason: 'the wrapper is only for XOR mode; every other op keeps its plain blend');

    final sampled = await _paintAndSample(committed);
    expect(sampled.red, greaterThan(200),
        reason: 'without XOR the white line stays white — the behaviour every '
            'non-XOR GC op must keep');
  });

  /// One XOR ghost per part, as GEF drags a selection: a dark fill and a white outline, 40 of them
  /// in a grid, every fifth widened over its neighbours when [nested], every third clipped.
  List<Shape> ghosts({required bool nested}) {
    final shapes = <Shape>[];
    for (var k = 0; k < 40; k++) {
      final x = 4.0 + (k % 8) * 30, y = 4.0 + (k ~/ 8) * 30;
      final rect = nested && k % 5 == 0 ? Rect.fromLTWH(x - 6, y - 6, 34, 30) : Rect.fromLTWH(x, y, 16, 14);
      final clip = k % 3 == 0 ? Rect.fromLTWH(x - 2, y - 2, 20, 12) : null;
      shapes.add(XorShape([
        RectShape(rect, const Color(0xFF1F1F1F), 1, 0, 0, isFilled: true, clipRect: clip),
      ]));
      // A dotted outline reaches the drawer as a path; among the nested, every fourth is wide, with
      // mitred corners.
      shapes.add(XorShape([
        k.isEven
            ? RectShape(rect, const Color(0xFFFFFFFF), 1, 0, 0, clipRect: clip)
            : PathShape(Path()..addRect(rect), const Color(0xFFFFFFFF), nested && k % 4 == 1 ? 3 : 1, 0, 0,
                clipRect: clip),
      ]));
    }
    return shapes;
  }

  Future<Uint8List> render(void Function(ui.Canvas) draw, {double scale = 2}) async {
    const size = 520;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    for (var k = 0; k < 18; k++) {
      canvas.drawRect(Rect.fromLTWH(k * 30.0, 0, 30, size.toDouble()),
          Paint()..color = Color.fromARGB(255, 20 * k, 255 - 15 * k, (k * 70) % 256));
    }
    // The device pixel ratio of a Retina screen, unless a test asks for another.
    canvas.scale(scale);
    draw(canvas);
    final image = await recorder.endRecording().toImage(size, size);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  /// Draws [shapes] both ways and returns the layers the shared way opened.
  Future<int> expectSamePixels(List<Shape> shapes, {double scale = 2}) async {
    final eachAlone = await render((c) {
      for (final s in shapes) {
        c.saveLayer(null, Paint()..blendMode = BlendMode.difference);
        for (final child in (s as XorShape).children) {
          child.draw(c);
        }
        c.restore();
      }
    }, scale: scale);
    GcStats.start();
    final shared = await render((c) => drawShapeRun(c, shapes), scale: scale);
    final stats = GcStats.stop();
    var differing = 0;
    for (var k = 0; k < eachAlone.length; k++) {
      if (eachAlone[k] != shared[k]) differing++;
    }
    expect(differing, 0, reason: 'sharing and bounding layers must not change a single channel');
    expect(stats['xorShapes'], shapes.length);
    return stats['xorLayers'] as int;
  }

  test('XOR ghosts that do not meet draw in two bounded layers, pixel for pixel as one layer each', () async {
    final layers = await expectSamePixels(ghosts(nested: false));
    expect(layers, 2, reason: 'every fill shares the first layer and every outline the second');
  });

  test('XOR ghosts over one another keep their order where they meet, pixel for pixel', () async {
    final shapes = ghosts(nested: true)
      ..add(XorShape([
        LineShape(const Offset(0, 50), const Offset(180, 90), const Color(0xFFFFFFFF), 2, 0, 0),
      ]));
    final layers = await expectSamePixels(shapes);
    expect(layers, lessThan(shapes.length), reason: '$layers layers for ${shapes.length} shapes');
  });

  test('on a multisampled canvas, XOR ghosts a pixel apart share layers, pixel for pixel', () async {
    List<Shape> packed() {
      final shapes = <Shape>[];
      for (var k = 0; k < 30; k++) {
        final rect = Rect.fromLTWH(4.0 + (k % 10) * 17, 4.0 + (k ~/ 10) * 16, 16, 15);
        shapes
          ..add(XorShape([RectShape(rect, const Color(0xFF1F1F1F), 1, 0, 0, isFilled: true)]))
          ..add(XorShape([PathShape(Path()..addRect(rect), const Color(0xFFFFFFFF), 1, 0, 0, rectilinear: true)]));
      }
      return shapes;
    }

    final withMargin = await expectSamePixels(packed());
    debugMultisampled = true;
    addTearDown(() => debugMultisampled = null);
    // A whole and a fractional device pixel ratio: at 1.38 a pixel's gap can fall inside one device
    // pixel, which the two ghosts then both cover.
    for (final scale in [2.0, 1.38]) {
      final layers = await expectSamePixels(packed(), scale: scale);
      expect(layers, lessThan(withMargin), reason: 'at ${scale}x: $layers layers, $withMargin with the margin');
    }
    // Zoomed out, where a stroke is thinner than a device pixel.
    await expectSamePixels(packed(), scale: 0.5);
  });

  test('XOR feedback never claims to cover what it paints over', () {
    final xor = XorShape([
      LineShape(const Offset(0, 0), const Offset(10, 10), const Color(0xFFFFFFFF),
          1, 0, 0),
    ]);

    expect(xor.opaqueCoverage, isNull,
        reason: 'an inverting overlay hides nothing, so a cycle carrying it must not '
            'drop the cycle underneath it');
    expect(xor.paintedBounds!.contains(Offset.zero) && xor.paintedBounds!.contains(const Offset(10, 10)), isTrue,
        reason: 'where it paints is known, so a later Paint that erases all of it lets it go');
  });
}
