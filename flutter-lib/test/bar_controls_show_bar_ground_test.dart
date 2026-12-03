// An e4 CSS trim bar gives the bar and every control and item in it the same colour. A CLabel in the
// status bar or a ToolItem in a trim bar coloured like the bar shows the bar's ground, not a block of
// the application's colour on the themed bar.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/custom/toolbar_composite.dart';
import 'package:swtflutter/src/gen/clabel.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/toolbar.dart';
import 'package:swtflutter/src/gen/toolitem.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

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

VComposite _statusBar() => VComposite()
  ..id = 1
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..bounds = _rect(0, 0, 400, 24)
  ..background = _appBackground()
  ..children = [
    VCLabel()
      ..id = 2
      ..style = SWT.NONE
      ..enabled = true
      ..visible = true
      ..bounds = _rect(40, 2, 200, 20)
      ..background = _appBackground()
      ..text = 'Ready',
  ];

VComposite _sideBar() => VComposite()
  ..id = 10
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..bounds = _rect(0, 0, 24, 200)
  ..background = _appBackground()
  ..children = [
    VToolBar()
      ..id = 11
      ..style = SWT.VERTICAL | SWT.FLAT
      ..enabled = true
      ..visible = true
      ..bounds = _rect(0, 0, 24, 48)
      ..background = _appBackground()
      ..items = [
        VToolItem()
          ..id = 12
          ..style = SWT.RADIO
          ..enabled = true
          ..background = _appBackground()
          ..text = 'x',
      ],
  ];

Set<Color> _fills(WidgetTester tester, Finder within) => {
      ...tester
          .widgetList<Container>(find.descendant(of: within, matching: find.byType(Container)))
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.color)
          .nonNulls,
      ...tester
          .widgetList<ColoredBox>(find.descendant(of: within, matching: find.byType(ColoredBox)))
          .map((b) => b.color),
    };

void main() {
  setUp(() => setConfigFlags(ConfigFlags()..use_swt_colors = true));
  tearDown(resetConfigFlags);

  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('a CLabel coloured like a ${theme.name} status bar shows the bar\'s ground', (tester) async {
      await tester.pumpWidget(EvolveApp(
        theme: theme,
        contentWidget: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 400, height: 24, child: StatusBarComposite(value: _statusBar())),
        ),
      ));
      await tester.pumpAndSettle();

      expect(_fills(tester, find.byType(CLabelSwt<VCLabel>)), isNot(contains(_appColour)),
          reason: 'the application\'s colour for the bar is not painted as a block on it');
    });

    testWidgets('a ToolItem coloured like a ${theme.name} trim bar shows the bar\'s ground', (tester) async {
      await tester.pumpWidget(EvolveApp(
        theme: theme,
        contentWidget: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 24, height: 200, child: SideBarComposite(value: _sideBar())),
        ),
      ));
      await tester.pumpAndSettle();

      expect(_fills(tester, find.byType(ToolBarSwt<VToolBar>)), isNot(contains(_appColour)),
          reason: 'the application\'s colour for the bar is not painted as a block on it');
    });
  }
}
