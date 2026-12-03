// A Text's message (its placeholder) has to reach WCAG AA, 4.5:1, on the ground the Text paints, in
// every palette Evolve ships, light and dark.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/theme/named_theme.dart';
import 'package:swtflutter/src/theme/theme.dart';
import 'package:swtflutter/src/theme/theme_extensions/text_theme_extension.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

String _hex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// The palette built on [createLightColorScheme] and [createDarkColorScheme], as an application
/// registers it under a theme name.
final _schemePalette = NamedTheme(
  lightColorScheme: createLightColorScheme(),
  darkColorScheme: createDarkColorScheme(),
  lightColorSchemeExtension: createColorSchemeExtension(createLightColorScheme()),
  darkColorSchemeExtension: createColorSchemeExtension(createDarkColorScheme()),
);

void main() {
  final themes = <String, ThemeData Function()>{
    'standard light': () => namedThemeFor(kDefaultThemeName).build(null, dark: false),
    'standard dark': () => namedThemeFor(kDefaultThemeName).build(null, dark: true),
    'scheme palette light': () => _schemePalette.build(null, dark: false),
    'scheme palette dark': () => _schemePalette.build(null, dark: true),
    'built-in extension light': () => createLightNonDefaultTheme(null),
    'built-in extension dark': () => createDarkNonDefaultTheme(null),
  };

  for (final entry in themes.entries) {
    test('the placeholder reaches 4.5:1 on the Text ground, ${entry.key}', () {
      final text = entry.value().extension<TextThemeExtension>()!;
      final ratio = _contrast(text.placeholderColor, text.backgroundColor);
      expect(ratio, greaterThanOrEqualTo(4.5),
          reason: '${_hex(text.placeholderColor)} on ${_hex(text.backgroundColor)} '
              'is ${ratio.toStringAsFixed(2)}:1');
    });
  }
}
