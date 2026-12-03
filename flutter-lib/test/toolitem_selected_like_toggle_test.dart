// A selected CHECK or RADIO ToolItem reads like a toggle Button that is on, so a toolbar's selected
// item and a row of toggle buttons beside it show their state the same way.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/src/theme/named_theme.dart';
import 'package:swtflutter/src/theme/theme_extensions/button_theme_extension.dart';
import 'package:swtflutter/src/theme/theme_extensions/toolitem_theme_extension.dart';

void main() {
  for (final dark in [false, true]) {
    test('a selected ToolItem takes the on look of a toggle Button (${dark ? 'dark' : 'light'})', () {
      final theme = kStandardTheme.build(null, dark: dark);
      final button = theme.extension<ButtonThemeExtension>()!;
      final item = theme.extension<ToolItemThemeExtension>()!;
      expect(item.selectedBackgroundColor, button.toggleButtonOnColor);
      expect(item.selectedBorderColor, button.toggleButtonOnBorderColor);
    });
  }
}
