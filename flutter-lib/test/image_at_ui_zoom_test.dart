// An image that carries more pixels than its size, as one from a provider does at a UI zoom above
// 100 %: it takes its own size, and a new picture of the same file replaces the one before it.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/imagedata.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/utils/image_utils.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

final _first = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');
final _second = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==');

VImage _image(List<int> bytes, {int pixels = 16, int points = 16, String? filename}) => VImage()
  ..filename = filename
  ..width = pixels
  ..height = pixels
  ..logicalWidth = pixels == points ? null : points
  ..logicalHeight = pixels == points ? null : points
  ..imageData = (VImageData()..data = bytes);

/// A black block on a transparent ground, [side] pixels wide.
Uint8List _glyphPng(int side) {
  final image = img.Image(width: side, height: side, numChannels: 4);
  img.fillRect(image,
      x1: side ~/ 4, y1: side ~/ 4, x2: side ~/ 2, y2: side ~/ 2, color: img.ColorRgba8(0, 0, 0, 255));
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  setUp(ImageUtils.clearCache);

  test('a tiled background repeats at the image\'s size, not its pixel count', () {
    expect(ImageUtils.buildTiledBackgroundImage(_image(_first))!.scale, 1.0);
    expect(ImageUtils.buildTiledBackgroundImage(_image(_first, pixels: 32))!.scale, 2.0);
  });

  testWidgets('a file\'s image with new pixels is not drawn from the ones before', (tester) async {
    Future<List<int>> drawn(VImage image) async {
      await tester.pumpWidget(MaterialApp(
        home: ImageUtils.buildVImage(image, width: 16, height: 16, renderAsIcon: false),
      ));
      await tester.pumpAndSettle();
      return (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes;
    }

    expect(await drawn(_image(_first, filename: 'no_such_icon.png')), _first);
    expect(await drawn(_image(_second, pixels: 32, filename: 'no_such_icon.png')), _second);
  });

  testWidgets('nor is a control\'s icon, which is built asynchronously', (tester) async {
    Future<List<int>> drawn(VImage image) async {
      final icon = await tester.runAsync(
          () => ImageUtils.buildVImageAsync(image, size: 16, renderAsIcon: false));
      await tester.pumpWidget(MaterialApp(home: icon));
      return (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes;
    }

    expect(await drawn(_image(_first, filename: 'no_such_icon.png')), _first);
    expect(await drawn(_image(_second, pixels: 32, filename: 'no_such_icon.png')), _second);
  });

  group('a monochrome glyph', () {
    setUp(() {
      applyConfigFlags(ConfigFlags()
        ..force_theme = 'dark'
        ..preserve_icon_colors = false);
      setCurrentTheme(true);
    });
    tearDown(() {
      resetConfigFlags();
      setCurrentTheme(false);
    });

    Future<bool> tinted(WidgetTester tester, VImage image) async {
      await tester.pumpWidget(MaterialApp(
          home: ImageUtils.buildVImage(image, width: 40, height: 40, renderAsIcon: true)));
      return find.byType(ImageIcon).evaluate().isNotEmpty;
    }

    testWidgets('of 40 points takes the tint from its 80 px picture too', (tester) async {
      expect(await tinted(tester, _image(_glyphPng(40), pixels: 40, points: 40)), isTrue);
      expect(await tinted(tester, _image(_glyphPng(80), pixels: 80, points: 40)), isTrue);
    });

    testWidgets('of 80 points is too big for it', (tester) async {
      expect(await tinted(tester, _image(_glyphPng(80), pixels: 80, points: 80)), isFalse);
    });
  });
}
