// A reloaded page is sent the refs of GC renders another page drew, and holds nothing under them:
// Java hands it a copy of each one's pixels on Image/restoreRender (see RenderCopies.java).

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/main.dart' show registerImageRestoreListener;
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/impl/utils/image_utils.dart';
import 'support/channels.dart' as channels;

/// The frame Java sends: the ref as 8 big-endian bytes, then the copy.
Uint8List _restore(int ref, Uint8List copy) => channels.frame('Image/restoreRender',
    Uint8List.fromList([...(ByteData(8)..setInt64(0, ref, Endian.big)).buffer.asUint8List(), ...copy]));

/// A copy of a render drawn under no theme pick: no pick numbers, then its PNG.
Future<Uint8List> _copy(Color color, int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), Paint()..color = color);
  final image = recorder.endRecording().toImageSync(width, height);
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  image.dispose();
  return Uint8List.fromList([0, ...bytes]);
}

Future<int> _firstPixel(ui.Image image) async {
  final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  return rgba.getUint32(0);
}

/// Releases [ref] as Java does, letting the release's deferred eviction run.
Future<void> _release(WidgetTester tester, int ref) => tester.runAsync(() async {
      ImageUtils.releaseRemoteImage(ref);
      await Future<void>.delayed(Duration.zero);
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(registerImageRestoreListener);

  testWidgets('a copy handed to a page that holds nothing under its ref becomes the render', (tester) async {
    const ref = 885001;
    await tester.runAsync(() async {
      EquoCommService.commForTesting.receiveBinary(_restore(ref, await _copy(const Color(0xFFFF0000), 4, 3)));
      for (var i = 0; i < 50 && !ImageUtils.hasRemoteImage(ref); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });

    final render = ImageUtils.remoteRender(ref);
    expect(render, isNotNull, reason: 'the reloaded page still has no render under the ref');
    final image = render!.rasteriseSync();
    expect([image.width, image.height], [4, 3]);
    expect(await tester.runAsync(() => _firstPixel(image)), 0xFF0000FF);
    await _release(tester, ref);
  });

  testWidgets('a render this page drew is kept over a copy of it', (tester) async {
    const ref = 885002;
    final drawn = await tester.runAsync(() => createTestImage(width: 4, height: 3));
    ImageUtils.registerRemoteImage(ref, drawn!);
    final held = ImageUtils.remoteRender(ref);

    await tester.runAsync(() async {
      await ImageUtils.restoreRemoteImage(ref, await _copy(const Color(0xFF00FF00), 4, 3));
    });

    expect(identical(ImageUtils.remoteRender(ref), held), isTrue,
        reason: 'replacing a render a widget draws disposes the image it draws');
    expect(drawn.debugDisposed, isFalse);
    await _release(tester, ref);
  });

  testWidgets('a copy released while it is decoded is not registered', (tester) async {
    const ref = 885003;
    await tester.runAsync(() async {
      final restoring = ImageUtils.restoreRemoteImage(ref, await _copy(const Color(0xFF0000FF), 4, 3));
      ImageUtils.releaseRemoteImage(ref);
      await restoring;
      await Future<void>.delayed(Duration.zero);
    });

    expect(ImageUtils.hasRemoteImage(ref), isFalse, reason: 'nothing would release it again');
  });
}
