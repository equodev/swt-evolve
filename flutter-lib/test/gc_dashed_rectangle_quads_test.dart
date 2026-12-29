// On the web a dashed rectangle outline carries its dashes as rectangles, drawn as triangles in place
// of the stroked path wherever their edges land on whole device pixels: there they cover exactly the
// pixels the path's stroke covers, corners included, which the engine would otherwise stroke and
// rasterize on the CPU.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/comm/tagged_values.dart';
import 'package:swtflutter/src/gen/gc.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/gcdrawer_evolve.dart';
import 'support/channels.dart' as channels;

class _Calls implements ui.Canvas {
  _Calls(this.zoom, [this.by = Offset.zero]);
  final double zoom;
  final Offset by;
  final List<String> log = [];

  @override
  void drawVertices(ui.Vertices vertices, BlendMode blendMode, Paint paint) => log.add('triangles');

  @override
  void drawPath(Path path, Paint paint) => log.add('path');

  @override
  Float64List getTransform() =>
      Float64List.fromList([zoom, 0, 0, 0, 0, zoom, 0, 0, 0, 0, 1, 0, by.dx * zoom, by.dy * zoom, 0, 1]);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => dashedRectanglesAsQuads = true);
  tearDown(() => dashedRectanglesAsQuads = kIsWeb);

  var nextId = 134801;

  Future<PathShape> outline(
      {required int style, required int width, List<int>? dash, double? offset, int? alpha,
      int x = 5, int y = 6, int w = 41, int h = 29, int? cap, int? join}) async {
    final id = nextId++;
    final state = VGC.empty()
      ..id = id
      ..lineStyle = style
      ..lineWidth = width
      ..lineDash = dash
      ..lineDashOffset = offset
      ..lineCap = cap
      ..lineJoin = join
      ..alpha = alpha;
    final drawer = GCDrawer.embedded(state, onShapesUpdated: (_) {});
    addTearDown(drawer.dispose);
    drawer.onDrawRectangleintintintint(VGCDrawRectangleintintintint()
      ..x = x
      ..y = y
      ..width = w
      ..height = h);
    EquoCommService.commForTesting
        .receiveBinary(channels.frame('GC/$id/gcDispose', TaggedValues.encode({'fullRepaint': true})));
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return drawer.shapes.single as PathShape;
  }

  Future<Uint8List> render(Shape shape, double scale, Offset by) async {
    const size = 64;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawRect(Rect.fromLTWH(0, 0, size * scale, size * scale), Paint()..color = Colors.white)
      ..scale(scale)
      ..translate(by.dx, by.dy);
    shape.draw(canvas);
    final image = await recorder.endRecording().toImage((size * scale).round(), (size * scale).round());
    return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
  }

  /// How [s] goes to a canvas at [scale], moved by [by]: as triangles or as its path.
  Set<String> drawnAs(PathShape s, double scale, [Offset by = Offset.zero]) {
    final calls = _Calls(scale, by);
    s.paintBody(calls);
    return calls.log.toSet();
  }

  Future<int> differing(PathShape s, double scale, [Offset by = Offset.zero]) async {
    final asPath = PathShape(s.path, s.color, s.strokeWidth, s.lineCap, s.lineJoin, clipRect: s.clipRect);
    final a = await render(s, scale, by), b = await render(asPath, scale, by);
    var n = 0;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) n++;
    }
    return n;
  }

  final styles = {
    'dot': (SWT.LINE_DOT, null),
    'dash': (SWT.LINE_DASH, null),
    'dash-dot': (SWT.LINE_DASHDOT, null),
    'dash-dot-dot': (SWT.LINE_DASHDOTDOT, null),
    'custom 3 on 2 off': (SWT.LINE_CUSTOM, [3, 2]),
    'custom 7 on 1 off': (SWT.LINE_CUSTOM, [7, 1]),
  };

  for (final MapEntry(key: name, value: (style, dash)) in styles.entries) {
    for (final width in [1, 2, 3]) {
      for (final offset in [null, 1.0, 2.0]) {
        test('a $name outline $width wide, dash offset ${offset ?? 0}, covers the pixels its path does', () async {
          final s = await outline(style: style, width: width, dash: dash, offset: offset);
          expect(s.gridQuads, isNotNull);
          // An odd width is shifted half a pixel, along the outline too: at 1x its dashes end on
          // half pixels, and the path draws them.
          expect(drawnAs(s, 1), {width.isOdd ? 'path' : 'triangles'});
          expect(drawnAs(s, 2), {'triangles'});
          for (final scale in [1.0, 2.0]) {
            expect(await differing(s, scale), 0, reason: 'at ${scale}x');
          }
        });
      }
    }
  }

  test('small outlines, where dashes turn two corners, cover the pixels their paths do', () async {
    for (final (w, h) in [(1, 1), (2, 1), (3, 2), (5, 5), (6, 6)]) {
      for (final width in [1, 2, 3]) {
        final s = await outline(style: SWT.LINE_CUSTOM, width: width, dash: [5, 1], w: w, h: h);
        expect(drawnAs(s, 2), {'triangles'}, reason: '${w}x$h, $width wide');
        for (final scale in [1.0, 2.0]) {
          expect(await differing(s, scale), 0, reason: '${w}x$h, $width wide, at ${scale}x');
        }
      }
    }
  });

  test('on whole device pixels the dashes go as triangles, not as the path, wherever the canvas is moved to', () async {
    final s = await outline(style: SWT.LINE_DOT, width: 1);
    expect(drawnAs(s, 2), {'triangles'});
    expect(drawnAs(s, 2, const Offset(3, 7)), {'triangles'});
    expect(drawnAs(await outline(style: SWT.LINE_DOT, width: 2), 1), {'triangles'});
  });

  test('off whole device pixels the outline is drawn as its path', () async {
    final s = await outline(style: SWT.LINE_DASH, width: 1, offset: 0.5);
    for (final (scale, by) in [(1.0, Offset.zero), (1.5, Offset.zero), (2.0, const Offset(0.25, 0))]) {
      expect(drawnAs(s, scale, by), {'path'}, reason: 'at ${scale}x moved by $by');
      expect(await differing(s, scale, by), 0, reason: 'at ${scale}x moved by $by');
    }
  });

  /// [s] under [clip]: as the drawer made it, or as its path alone when [asPath].
  PathShape clipped(PathShape s, Rect? clip, {bool asPath = false}) => PathShape(
      s.path, s.color, s.strokeWidth, s.lineCap, s.lineJoin,
      clipRect: clip, gridQuads: asPath ? null : s.gridQuads);

  Future<int> differingScenes(List<Shape> together, List<Shape> apart, double scale) async {
    Future<Uint8List> paint(void Function(Canvas) draw) async {
      const size = 64;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..drawRect(Rect.fromLTWH(0, 0, size * scale, size * scale), Paint()..color = const Color(0xFF406080))
        ..scale(scale);
      draw(canvas);
      final image = await recorder.endRecording().toImage((size * scale).round(), (size * scale).round());
      return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
    }

    final a = await paint((c) => drawShapeRun(c, together));
    final b = await paint((c) {
      for (final s in apart) {
        s.draw(c);
      }
    });
    var n = 0;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) n++;
    }
    return n;
  }

  int triangleLists(List<Shape> shapes) {
    final calls = _Calls(2);
    drawShapeRun(calls, shapes);
    return calls.log.where((call) => call == 'triangles').length;
  }

  test('outlines in a row, each under a clip that holds it, go as one run and draw what each does', () async {
    final outlines = <PathShape>[
      for (final (x, y) in [(3, 4), (20, 6), (37, 9), (8, 30), (30, 34)])
        clipped(await outline(style: SWT.LINE_DOT, width: 1, x: x, y: y, w: 14, h: 11),
            Rect.fromLTWH(x.toDouble(), y.toDouble(), 15, 12)),
    ];
    expect(triangleLists(outlines), 1);
    expect(await differingScenes(outlines, [for (final o in outlines) clipped(o, o.clipRect, asPath: true)], 2), 0);
  });

  test('an outline its clip cuts is drawn under the clip, and still draws what its path does', () async {
    final s = await outline(style: SWT.LINE_DASH, width: 2, x: 4, y: 4, w: 40, h: 30);
    final cut = clipped(s, const Rect.fromLTWH(10, 0, 20, 60));
    final whole = clipped(await outline(style: SWT.LINE_DOT, width: 2, x: 6, y: 40, w: 20, h: 10), null);
    final scene = [whole, cut, whole];
    final apart = [for (final o in scene) clipped(o, o.clipRect, asPath: true)];
    for (final scale in [1.0, 2.0]) {
      expect(await differingScenes(scene, apart, scale), 0, reason: 'at ${scale}x');
    }
  });

  test('ghosts in XOR, a fill and a dotted outline each, draw in shared layers what each draws alone', () async {
    const fill = Color(0xFF1F1F1F);
    final ghosts = <Shape>[];
    final apart = <Shape>[];
    for (final (x, y, w, h) in [(2, 2, 30, 20), (6, 5, 6, 6), (17, 5, 6, 6), (36, 3, 20, 26), (4, 34, 50, 22)]) {
      final bounds = Rect.fromLTWH(x.toDouble(), y.toDouble(), w + 1.0, h + 1.0);
      final o = await outline(style: SWT.LINE_DOT, width: 1, x: x, y: y, w: w, h: h);
      final f = RectShape(Rect.fromLTWH(x.toDouble(), y.toDouble(), w.toDouble(), h.toDouble()), fill, 0,
          SWT.CAP_FLAT, SWT.JOIN_MITER, isFilled: true, clipRect: bounds);
      ghosts..add(XorShape([f]))..add(XorShape([clipped(o, bounds)]));
      apart..add(XorShape([f]))..add(XorShape([clipped(o, bounds, asPath: true)]));
    }
    for (final scale in [1.0, 2.0]) {
      expect(await differingScenes(ghosts, apart, scale), 0, reason: 'at ${scale}x');
    }
    // Ten XOR shapes in a few layers, each layer one list.
    expect(triangleLists(ghosts), lessThan(5));
  });

  test('where Impeller draws, the outline keeps only its path', () async {
    dashedRectanglesAsQuads = false;
    expect((await outline(style: SWT.LINE_DOT, width: 2)).gridQuads, isNull);
  });

  test('a translucent colour, round caps or joins keep the path alone', () async {
    expect((await outline(style: SWT.LINE_DOT, width: 1, alpha: 128)).gridQuads, isNull);
    expect((await outline(style: SWT.LINE_DOT, width: 2, cap: SWT.CAP_ROUND)).gridQuads, isNull);
    expect((await outline(style: SWT.LINE_DOT, width: 2, join: SWT.JOIN_ROUND)).gridQuads, isNull);
    expect((await outline(style: SWT.LINE_DOT, width: 0)).gridQuads, isNull);
  });
}
