import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/src/impl/utils/image_utils.dart';
import 'package:swtflutter/src/impl/utils/theme_mode_override.dart';

ThemeData _theme(Color surface, Color onSurface, Brightness brightness) => ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue, brightness: brightness)
        .copyWith(surface: surface, onSurface: onSurface));

const _darkGround = Color(0xFF1E1F22);

ui.Picture _filled(Color color) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 4, 4), Paint()..color = color);
  return recorder.endRecording();
}

Future<Color> _pixel(ui.Image image) async {
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
  return Color.fromARGB(bytes.getUint8(3), bytes.getUint8(0), bytes.getUint8(1), bytes.getUint8(2));
}

void main() {
  final dark = _theme(_darkGround, const Color(0xFFDFE1E5), Brightness.dark);
  final light = _theme(Colors.white, const Color(0xFF1F1F1F), Brightness.light);

  tearDown(() => setAppColorRemap(null, null));

  testWidgets('an image a GC painted before the light/dark button is shown in the light colours',
      (tester) async {
    await tester.runAsync(() async {
      setAppColorRemap(null, dark);
      ImageUtils.registerRemotePicture(9001, _filled(_darkGround), 4, 4);
      final render = ImageUtils.remoteRender(9001)!;

      setAppColorRemap(dark, light);

      expect(render.stale, isTrue);
      expect(await _pixel(await render.rasterise()), Colors.white);
      // Java still reads the colours the application painted.
      expect(await _pixel(await render.rasterise(inverted: false)), _darkGround);
    });
  });

  testWidgets('an image painted after the button is shown back in the dark colours once it is undone',
      (tester) async {
    await tester.runAsync(() async {
      setAppColorRemap(dark, light);
      ImageUtils.registerRemotePicture(9002, _filled(remapAppColor(_darkGround)), 4, 4);
      final render = ImageUtils.remoteRender(9002)!;

      setAppColorRemap(null, dark);

      // White has no hue to keep, so the ground comes back at its lightness.
      final back = await _pixel(await render.rasterise());
      expect(HSLColor.fromColor(back).lightness,
          closeTo(HSLColor.fromColor(_darkGround).lightness, 0.01));
    });
  });

  test('a pixel is moved as remapAppColor moves its colour, hue and alpha kept', () {
    setAppColorRemap(dark, light);
    const accent = Color(0x80CC7832);
    final a = (accent.a * 255).round();
    final pixels = Uint8List.fromList([
      (accent.r * a).round(), (accent.g * a).round(), (accent.b * a).round(), a,
    ]);

    expect(convertAppPixels(pixels, recordedInverted: false, targetInverted: true), isTrue);

    final expected = remapAppColor(accent);
    expect(pixels[3], a);
    expect(pixels[0], closeTo(expected.r * a, 2));
    expect(pixels[1], closeTo(expected.g * a, 2));
    expect(pixels[2], closeTo(expected.b * a, 2));
  });
}
