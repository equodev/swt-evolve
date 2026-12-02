// An e4 CSS side trim bar gives the bar and every control in it the same colour. A control in the
// bar coloured like it shows the bar's ground, as in the main toolbar row and the status bar, not
// a block of the application's colour on the themed bar.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/custom/toolbar_composite.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/toolbar.dart';
import 'package:swtflutter/src/gen/toolitem.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/theme/theme_extensions/toolbar_theme_extension.dart';

/// The colour the application's CSS gives the trim bar and its controls; no theme picks it.
const _appColour = Color(0xFF7A4B2C);

VColor _appBackground() => VColor()
  ..alpha = 0xFF
  ..red = 0x7A
  ..green = 0x4B
  ..blue = 0x2C;

VRectangle _rect(int x, int y, int w, int h) => VRectangle()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

VComposite _sideBar() => VComposite()
  ..id = 1
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..bounds = _rect(0, 0, 24, 200)
  ..background = _appBackground()
  ..children = [
    VToolBar()
      ..id = 2
      ..style = SWT.VERTICAL | SWT.FLAT
      ..enabled = true
      ..visible = true
      ..bounds = _rect(0, 0, 24, 48)
      ..background = _appBackground()
      ..items = [
        VToolItem()
          ..id = 3
          ..style = SWT.PUSH
          ..enabled = true
          ..text = 'x',
      ],
  ];

void main() {
  setUp(() => setConfigFlags(ConfigFlags()..use_swt_colors = true));
  tearDown(resetConfigFlags);

  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('a ToolBar coloured like a ${theme.name} side trim bar shows the bar\'s ground', (
      tester,
    ) async {
      await tester.pumpWidget(
        EvolveApp(
          theme: theme,
          contentWidget: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 24, height: 200, child: SideBarComposite(value: _sideBar())),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final context = tester.element(find.byType(SideBarComposite).first);
      final barGround = Theme.of(
        context,
      ).extension<ToolBarThemeExtension>()!.compositeBackgroundColor;

      final toolBarFills = tester
          .widgetList<Container>(
            find.descendant(of: find.byType(ToolBarSwt), matching: find.byType(Container)),
          )
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.color)
          .nonNulls
          .toSet();
      expect(toolBarFills, contains(barGround), reason: 'the ToolBar paints the bar\'s ground');
      expect(
        toolBarFills,
        isNot(contains(_appColour)),
        reason: 'the application\'s colour for the bar is not painted as a block on it',
      );
    });
  }
}
