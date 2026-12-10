import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/src/impl/utils/theme_mode_override.dart';

ThemeData _theme(Color surface, Color onSurface, Brightness brightness) => ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue, brightness: brightness)
        .copyWith(surface: surface, onSurface: onSurface));

void main() {
  final dark = _theme(const Color(0xFF1E1F22), const Color(0xFFDFE1E5), Brightness.dark);
  final light = _theme(Colors.white, const Color(0xFF1F1F1F), Brightness.light);

  tearDown(() => setAppColorRemap(null, null));

  test('colours are painted as given while the variant is the one they were chosen for', () {
    setAppColorRemap(null, dark);

    expect(appColorsInverted, isFalse);
    expect(remapAppColor(const Color(0xFF1E1F22)), const Color(0xFF1E1F22));
  });

  test("a dark application's ground lands on the light theme's ground, its text on its text", () {
    setAppColorRemap(dark, light);

    expect(remapAppColor(const Color(0xFF1E1F22)), Colors.white);
    expect(HSLColor.fromColor(remapAppColor(const Color(0xFFDFE1E5))).lightness,
        closeTo(HSLColor.fromColor(const Color(0xFF1F1F1F)).lightness, 0.01));
  });

  test('a ground darker than the theme ground still lands on the painted ground', () {
    setAppColorRemap(dark, light);

    expect(remapAppColor(Colors.black), Colors.white);
  });

  test('hue and alpha are kept', () {
    setAppColorRemap(dark, light);
    final remapped = HSLColor.fromColor(remapAppColor(const Color(0x80CC7832)));

    expect(remapped.hue, closeTo(HSLColor.fromColor(const Color(0xFFCC7832)).hue, 1));
    expect(remapped.alpha, closeTo(0x80 / 255, 0.01));
  });
}
