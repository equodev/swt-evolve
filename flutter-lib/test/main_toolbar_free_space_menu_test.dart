// The main toolbar's free space is a Composite with no children and a Menu (e4's stretch spacer,
// whose menu offers "Restore Hidden Toolbar Entries" and "Lock the Toolbars"). A right-click there
// opens that Menu, as a right-click on any Composite's own area does. Where an empty contribution has
// no bounds to fill -- a Row of unbounded width, or an empty main toolbar -- it takes no area.

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/custom/toolbar_composite.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/menu.dart';
import 'package:swtflutter/src/gen/menuitem.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/toolbar.dart';
import 'package:swtflutter/src/gen/toolitem.dart';

import 'support/menu_shown_ack.dart';

const _width = 600, _height = 28;
const _menuId = 100;

VRectangle _rect(int x, int y, int w, int h) => VRectangle()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

VMenu _trimMenu() => VMenu()
  ..id = _menuId
  ..style = SWT.POP_UP
  ..enabled = true
  ..items = [
    VMenuItem()
      ..id = _menuId + 1
      ..style = SWT.PUSH
      ..enabled = true
      ..text = 'Restore Hidden Toolbar Entries',
    VMenuItem()
      ..id = _menuId + 2
      ..style = SWT.PUSH
      ..enabled = true
      ..text = 'Lock the Toolbars',
  ];

/// A ToolBar, then the spacer filling the rest of the strip.
VComposite _mainToolbar() => VComposite()
  ..id = 1
  ..swt = 'MainToolbar'
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..bounds = _rect(0, 0, _width, _height)
  ..children = [
    VToolBar()
      ..id = 10
      ..style = SWT.FLAT | SWT.HORIZONTAL
      ..enabled = true
      ..visible = true
      ..bounds = _rect(5, 3, 80, 22)
      ..items = [
        VToolItem()
          ..id = 11
          ..style = SWT.PUSH
          ..enabled = true
          ..text = 'x',
      ],
    _spacer(),
  ];

VComposite _spacer() => VComposite()
  ..id = 20
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..bounds = _rect(100, 2, 500, 24)
  ..menu = _trimMenu();

Future<void> _pump(WidgetTester tester, Widget toolbar) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: _width.toDouble(), height: _height.toDouble(), child: toolbar),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _pumpToolbar(WidgetTester tester) =>
    _pump(tester, ToolbarComposite(value: _mainToolbar(), useBoundsLayout: true));

Size _sizeOf(WidgetTester tester, int id) => tester
    .getSize(find.byWidgetPredicate((w) => w is ToolbarComposite && w.value.id == id).first);

void main() {
  testWidgets('right-clicking the main toolbar\'s free space opens the spacer\'s menu', (tester) async {
    await _pumpToolbar(tester);

    await tester.tapAt(const Offset(350, 14), buttons: kSecondaryButton);
    await tester.pump();
    await tester.pump();
    await ackMenuShown(tester, _menuId);

    expect(find.text('Restore Hidden Toolbar Entries'), findsOneWidget);
    expect(find.text('Lock the Toolbars'), findsOneWidget);
  }, variant: TargetPlatformVariant.all());

  testWidgets('an empty contribution in a toolbar laid out as a Row takes no area', (tester) async {
    final toolbar = VComposite()
      ..id = 30
      ..style = SWT.NONE
      ..enabled = true
      ..visible = true
      ..bounds = _rect(0, 0, _width, _height)
      ..children = [_spacer()];

    await _pump(tester, ToolbarComposite(value: toolbar));

    expect(tester.takeException(), isNull);
    expect(_sizeOf(tester, 20).width, 0);
  });

  testWidgets('an empty main toolbar takes no area', (tester) async {
    final toolbar = _mainToolbar()..children = [];

    await _pump(tester, Align(
      alignment: Alignment.topLeft,
      child: ToolbarComposite(value: toolbar, useBoundsLayout: true),
    ));

    expect(_sizeOf(tester, 1), Size.zero);
  });
}
