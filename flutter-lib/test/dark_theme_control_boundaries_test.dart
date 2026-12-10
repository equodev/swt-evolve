// A text field stands out by its fill and shows a frame only while it has focus; on a dark theme a
// check box's or radio's outline reads on its ground, so an unselected box stays visible. A boundary
// is lifted only as far as it takes, so it keeps the theme's shade.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/src/impl/utils/widget_utils.dart';
import 'package:swtflutter/src/theme/named_theme.dart';
import 'package:swtflutter/src/theme/theme_extensions/button_theme_extension.dart';
import 'package:swtflutter/src/theme/theme_extensions/color_scheme_extension.dart';
import 'package:swtflutter/src/theme/theme_extensions/text_theme_extension.dart';

void main() {
  final dark = kStandardTheme.build(null, dark: true);
  final light = kStandardTheme.build(null, dark: false);

  for (final (name, theme) in [('dark', dark), ('light', light)]) {
    test('a $name text field is framed only while it has focus, and its fill sets it apart', () {
      final text = theme.extension<TextThemeExtension>()!;
      expect(text.borderColor.a, 0.0);
      expect(text.disabledBorderColor.a, 0.0);
      expect(text.backgroundColor, isNot(theme.colorScheme.surface));
      expect(text.focusedBorderColor.a, 1.0);
      expect(contrastRatio(text.focusedBorderColor, text.backgroundColor),
          greaterThanOrEqualTo(kMinBoundaryContrast));
    });
  }

  test('a dark check box and radio outline reads on the surface', () {
    final button = dark.extension<ButtonThemeExtension>()!;
    for (final border in [button.checkboxBorderColor, button.radioButtonBorderColor]) {
      expect(contrastRatio(border, dark.colorScheme.surface),
          greaterThanOrEqualTo(kMinBoundaryContrast));
    }
  });

  test('the light theme keeps its own check box outline', () {
    expect(light.extension<ButtonThemeExtension>()!.checkboxBorderColor, light.colorScheme.outline);
  });

  group('boundaryOn', () {
    const ground = Color(0xFF1E1F22);

    test('keeps a colour that already reads', () {
      const bright = Color(0xFF9AA0A8);
      expect(boundaryOn(bright, ground), bright);
    });

    test('lifts a dim one just to the minimum, in its own hue', () {
      const dim = Color(0xFF3A3F46);
      final lifted = boundaryOn(dim, ground);
      expect(contrastRatio(lifted, ground), inInclusiveRange(kMinBoundaryContrast, 3.1));
      expect(HSLColor.fromColor(lifted).hue, closeTo(HSLColor.fromColor(dim).hue, 3.0));
    });
  });
}
