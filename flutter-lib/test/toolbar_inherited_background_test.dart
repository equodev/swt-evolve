// Eclipse Forms' FormHeading paints its ground as a background image and sets a background mode,
// so the ToolBar it hosts shows that ground behind its items, as a Label in a Section title does.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/label.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/toolbar.dart';
import 'package:swtflutter/src/gen/toolitem.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/impl/utils/widget_utils.dart';

const _ground = Color(0xFF505F70);

VToolBar _bar({VColor? background, VToolItem? extra}) => VToolBar()
  ..id = 1
  ..background = background
  ..style = SWT.FLAT | SWT.HORIZONTAL
  ..visible = true
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 160
    ..height = 40)
  ..items = [
    VToolItem()
      ..id = 2
      ..style = SWT.PUSH
      ..text = 'Generate',
    if (extra != null) extra,
  ];

Widget _wrap(Widget child) => EvolveApp(
      theme: ThemeMode.dark,
      contentWidget: SizedBox(width: 300, height: 60, child: child),
    );

List<Color> _barFills(WidgetTester tester) => tester
    .widgetList<Container>(
        find.descendant(of: find.byType(ToolBarSwt<VToolBar>), matching: find.byType(Container)))
    .map((c) => c.decoration)
    .whereType<BoxDecoration>()
    .map((d) => d.color)
    .nonNulls
    .where((c) => c.a > 0)
    .toList();

void main() {
  tearDown(resetConfigFlags);

  testWidgets('a tool bar paints no fill over an ancestor background image', (tester) async {
    await tester.pumpWidget(_wrap(ParentBackgroundScope(
      background: null,
      backgroundImage: VImage(),
      child: ToolBarSwt<VToolBar>(value: _bar()),
    )));
    await tester.pumpAndSettle();

    expect(_barFills(tester), isEmpty,
        reason: 'the bar covers the ground its parent painted with a block of its own');
  });

  testWidgets('a tool bar takes the background its parent passes down', (tester) async {
    await tester.pumpWidget(_wrap(ParentBackgroundScope(
      background: _ground,
      child: ToolBarSwt<VToolBar>(value: _bar()),
    )));
    await tester.pumpAndSettle();

    expect(_barFills(tester), allOf(isNotEmpty, everyElement(_ground)));
  });

  testWidgets('a colour the bar only inherited does not cover an ancestor background image',
      (tester) async {
    setConfigFlags(ConfigFlags()..use_swt_colors = true);
    await tester.pumpWidget(_wrap(ParentBackgroundScope(
      background: null,
      backgroundImage: VImage(),
      child: ToolBarSwt<VToolBar>(
        value: _bar(
          background: VColor()
            ..red = 0x50
            ..green = 0x5F
            ..blue = 0x70
            ..alpha = 255,
        ),
      ),
    )));
    await tester.pumpAndSettle();

    expect(_barFills(tester), isEmpty);
  });

  testWidgets('a control on a separator item sees the background image behind the bar',
      (tester) async {
    await tester.pumpWidget(_wrap(ParentBackgroundScope(
      background: null,
      backgroundImage: VImage(),
      child: ToolBarSwt<VToolBar>(
        value: _bar(
          extra: VToolItem()
            ..id = 3
            ..style = SWT.SEPARATOR
            ..control = (VLabel()
              ..id = 4
              ..style = SWT.NONE
              ..text = 'Mode'
              ..visible = true
              ..bounds = (VRectangle()
                ..x = 0
                ..y = 0
                ..width = 60
                ..height = 20)),
        ),
      ),
    )));
    await tester.pumpAndSettle();

    final label = tester.element(find.text('Mode'));
    expect(ParentBackgroundScope.backgroundImageOf(label), isNotNull);
  });
}
