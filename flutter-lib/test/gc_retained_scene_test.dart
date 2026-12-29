// A drag repaints a few rectangles of a large scene through scoped Paints. The canvas keeps the scene
// as an image and folds the layers committed since into it; what it shows must be what drawing every
// held shape shows, frame after frame.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/gc.dart';
import 'package:swtflutter/src/gen/widgets.dart' show WireKey;
import 'package:swtflutter/src/impl/gcdrawer_evolve.dart';
import 'package:swtflutter/src/testing/gc_stats.dart';

import 'support/gc_frames.dart';

const _width = 420, _height = 300, _cell = 6;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The scene is kept only where the renderer antialiases by multisampling; both ways of drawing
  // compared here run under the same setting.
  setUp(() => debugMultisampled = true);
  tearDown(() => debugMultisampled = null);

  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  void clip(int id, Rect? r) => receive(
      'GC/$id/b',
      GcFrame()
          .change(VGC.empty()..clipping = r == null ? null : rectOf(r.left.toInt(), r.top.toInt(), r.width.toInt(), r.height.toInt()),
              {WireKey.k_GC_clipping})
          .bytes);

  void fill(int id, Rect r) => receive('GC/$id/b',
      gcOp('fillRectangleintintintint', [r.left.toInt(), r.top.toInt(), r.width.toInt(), r.height.toInt()]));

  void oval(int id, Rect r) => receive(
      'GC/$id/b', gcOp('fillOvalintintintint', [r.left.toInt(), r.top.toInt(), r.width.toInt(), r.height.toInt()]));

  Future<void> end(int id, {Rect? damage}) async {
    receive(
        'GC/$id/gcDispose',
        gcDisposeOf({
          'fullRepaint': true,
          if (damage != null)
            'damage': {
              'x': damage.left.toInt(),
              'y': damage.top.toInt(),
              'width': damage.width.toInt(),
              'height': damage.height.toInt()
            }
        }));
    await settle();
  }

  VColor colour(int grey) => VColor()
    ..red = grey
    ..green = grey
    ..blue = grey
    ..alpha = 255;

  /// A drag's ghost as GEF draws it, in XOR: a dark fill and a dotted white outline.
  void ghost(int id, Rect r) {
    receive(
        'GC/$id/b',
        GcFrame().change(
            VGC.empty()
              ..XORMode = true
              ..background = colour(0x1F)
              ..foreground = colour(255)
              ..lineStyle = 3,
            {WireKey.k_GC_XORMode, WireKey.k_GC_background, WireKey.k_GC_foreground, WireKey.k_GC_lineStyle}).bytes);
    fill(id, r);
    receive('GC/$id/b',
        gcOp('drawRectangleintintintint', [r.left.toInt(), r.top.toInt(), r.width.toInt() - 1, r.height.toInt() - 1]));
    receive('GC/$id/b', GcFrame().change(VGC.empty()..XORMode = false, {WireKey.k_GC_XORMode}).bytes);
  }

  /// A diagram's paint inside [area]: the background, the emitters it reaches, the dragged valve and
  /// its ghost.
  void paintScene(int id, Rect area, Rect valve) {
    fill(id, area);
    for (var y = 0; y < _height; y += _cell) {
      for (var x = 0; x < _width; x += _cell) {
        final cell = Rect.fromLTWH(x + 1.0, y + 1.0, _cell - 2.0, _cell - 2.0);
        if (cell.overlaps(area)) oval(id, cell);
      }
    }
    if (valve.overlaps(area)) fill(id, valve);
    final ghostAt = valve.shift(const Offset(12, 9));
    if (ghostAt.overlaps(area)) ghost(id, ghostAt);
  }

  Future<Uint8List> render(List<Shape> shapes, RetainedScene? retained, {Color bg = Colors.white}) async {
    final recorder = ui.PictureRecorder();
    ScenePainter(bg, List.of(shapes), devicePixelRatio: 1, retained: retained)
        .paint(ui.Canvas(recorder), const Size(420, 300));
    final image = await recorder.endRecording().toImage(_width, _height);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  for (final bg in [Colors.white, Colors.transparent]) {
    test('a dragged figure over the kept scene shows what drawing every shape shows, on ${bg.a == 0 ? 'a transparent' : 'an opaque'} background', () async {
    final id = bg.a == 0 ? 863002 : 863001;
    final d = GCDrawer.embedded(VGC.empty()..id = id, onShapesUpdated: (_) {}, onFullRepaintNeeded: () {});
    addTearDown(d.dispose);

    var valve = const Rect.fromLTWH(40, 100, 30, 20);
    paintScene(id, const Rect.fromLTWH(0, 0, 420, 300), valve);
    await end(id);

    GcStats.start();
    var differing = 0, frames = 0;
    for (var step = 0; step < 40; step++) {
      final next = valve.shift(const Offset(5, 2));
      final damage = valve.expandToInclude(next);
      valve = next;
      clip(id, damage);
      paintScene(id, damage, valve);
      clip(id, null);
      await end(id, damage: damage);
      // Every other step is a frame: a busy display draws after two Paints came in.
      if (step.isOdd) continue;
      frames++;
      final kept = await render(d.shapes, d.retained, bg: bg);
      final whole = await render(d.shapes, null, bg: bg);
      for (var k = 0; k < kept.length; k++) {
        if (kept[k] != whole[k]) differing++;
      }
    }
    final stats = GcStats.stop();
    expect(stats['xorShapes'], greaterThan(0), reason: 'the ghosts are drawn in XOR');
    expect(differing, 0, reason: 'the kept scene with the layers folded in is the scene, channel for channel');
    expect(stats['retainedFrames'], greaterThan(frames ~/ 2),
        reason: 'once Paints come in a row the frames draw from the kept image');
    expect(stats['retainedKeeps'], lessThan(frames ~/ 2), reason: 'the image is kept, not drawn again every frame');
    expect(stats['layersOver'], lessThan(frames * 3), reason: 'the layers are folded into the image, not drawn over it every frame');
  });

  }

  test('a scene that stands still through a frame is kept, and draws what drawing every shape draws', () async {
    const id = 863301;
    final d = GCDrawer.embedded(VGC.empty()..id = id, onShapesUpdated: (_) {}, onFullRepaintNeeded: () {});
    addTearDown(d.dispose);
    paintScene(id, const Rect.fromLTWH(0, 0, 420, 300), const Rect.fromLTWH(40, 100, 30, 20));
    await end(id);
    var stills = 0;
    d.retained.still.addListener(() => stills++);

    GcStats.start();
    final whole = await render(d.shapes, null);
    await render(d.shapes, d.retained);
    expect(GcStats.stop()['retainedKeeps'], 0, reason: 'drawn shape by shape until it has stood still');

    // The frame that drew it, then one where only something else changed.
    for (var frame = 0; frame < 2; frame++) {
      SchedulerBinding.instance.handleBeginFrame(null);
      SchedulerBinding.instance.handleDrawFrame();
    }
    expect(stills, 1, reason: 'the painter is told to paint the scene again, now from an image');

    GcStats.start();
    final kept = await render(d.shapes, d.retained);
    await render(d.shapes, d.retained);
    final stats = GcStats.stop();
    expect(stats['retainedKeeps'], 1);
    expect(stats['retainedFrames'], 2);
    var differing = 0;
    for (var k = 0; k < kept.length; k++) {
      if (kept[k] != whole[k]) differing++;
    }
    expect(differing, 0, reason: 'the kept image is the scene, channel for channel');
  });

  test('a scene that changes every frame is not kept for standing still', () async {
    const id = 863302;
    final d = GCDrawer.embedded(VGC.empty()..id = id, onShapesUpdated: (_) {}, onFullRepaintNeeded: () {});
    addTearDown(d.dispose);
    var stills = 0;
    d.retained.still.addListener(() => stills++);
    for (var step = 0; step < 4; step++) {
      paintScene(id, const Rect.fromLTWH(0, 0, 420, 300), Rect.fromLTWH(40.0 + step * 5, 100, 30, 20));
      await end(id);
      await render(d.shapes, d.retained);
      SchedulerBinding.instance.handleBeginFrame(null);
      SchedulerBinding.instance.handleDrawFrame();
    }
    expect(stills, 0);
  });

  test('a renderer that antialiases otherwise draws every shape every frame', () async {
    const id = 863201;
    debugMultisampled = false;
    final d = GCDrawer.embedded(VGC.empty()..id = id, onShapesUpdated: (_) {}, onFullRepaintNeeded: () {});
    addTearDown(d.dispose);
    var valve = const Rect.fromLTWH(40, 100, 30, 20);
    paintScene(id, const Rect.fromLTWH(0, 0, 420, 300), valve);
    await end(id);
    GcStats.start();
    for (var step = 0; step < 8; step++) {
      final next = valve.shift(const Offset(5, 2));
      final damage = valve.expandToInclude(next);
      valve = next;
      clip(id, damage);
      paintScene(id, damage, valve);
      clip(id, null);
      await end(id, damage: damage);
      await render(d.shapes, d.retained);
    }
    final stats = GcStats.stop();
    expect(stats['retainedKeeps'], 0);
    expect(stats['retainedFrames'], 0);
  });

  test('a scene repainted whole is not kept: an image of it would be drawn and thrown away each frame', () async {
    const id = 863101;
    final d = GCDrawer.embedded(VGC.empty()..id = id, onShapesUpdated: (_) {}, onFullRepaintNeeded: () {});
    addTearDown(d.dispose);
    GcStats.start();
    for (var step = 0; step < 6; step++) {
      paintScene(id, const Rect.fromLTWH(0, 0, 420, 300), Rect.fromLTWH(40.0 + step * 5, 100, 30, 20));
      await end(id);
      await render(d.shapes, d.retained);
    }
    final stats = GcStats.stop();
    expect(stats['retainedKeeps'], 0);
    expect(stats['retainedFrames'], 0);
  });
}
