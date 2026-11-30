// A context-menu request belongs to the control under the pointer alone. A Composite's Menu
// (Control.setMenu) opens on a right-click over the composite's own area; over a child control it
// stays closed, whether or not that child has a Menu of its own. The child still receives
// MenuDetect, and an application that wants a menu there shows it from that listener.

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/canvas.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/menu.dart';
import 'package:swtflutter/src/gen/menuitem.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';

import 'support/menu_shown_ack.dart';

const _menuId = 100;

VRectangle _rect(int x, int y, int w, int h) => VRectangle()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

VMenu _menu() => VMenu()
  ..id = _menuId
  ..style = SWT.POP_UP
  ..enabled = true
  ..items = [
    VMenuItem()
      ..id = _menuId + 1
      ..style = SWT.PUSH
      ..enabled = true
      ..text = 'Parent item',
  ];

/// A composite carrying a Menu, whose top half is covered by a child control with none.
VComposite _parent({bool childEnabled = true}) => VComposite()
  ..id = 1
  ..style = SWT.NONE
  ..enabled = true
  ..menu = _menu()
  ..bounds = _rect(0, 0, 200, 400)
  ..children = [
    VCanvas()
      ..id = 2
      ..style = SWT.NONE
      ..enabled = childEnabled
      ..bounds = _rect(0, 0, 200, 200),
  ];

Widget _wrap(VComposite value) => EvolveApp(
      theme: ThemeMode.light,
      contentWidget: SizedBox(
        width: 200,
        height: 400,
        child: CompositeSwt<VComposite>(value: value),
      ),
    );

Future<void> _rightClick(WidgetTester tester, Offset at) async {
  await tester.tapAt(at, buttons: kSecondaryButton);
  await tester.pump();
  await tester.pump();
  await ackMenuShown(tester, _menuId);
}

void main() {
  testWidgets('right-clicking a composite\'s own area opens its context menu', (tester) async {
    await tester.pumpWidget(_wrap(_parent()));
    await tester.pump();

    await _rightClick(tester, const Offset(100, 300));

    expect(find.text('Parent item'), findsOneWidget);
  });

  testWidgets('right-clicking a child control leaves the composite\'s context menu closed',
      (tester) async {
    await tester.pumpWidget(_wrap(_parent()));
    await tester.pump();

    await _rightClick(tester, const Offset(100, 100));

    expect(find.text('Parent item'), findsNothing,
        reason: 'the request is the child\'s: the parent is never offered it, so a menu the '
            'child\'s MenuDetect listener shows is the only one on screen');
  });

  testWidgets('on macOS right-clicking a child control still opens the composite\'s context menu',
      (tester) async {
    await tester.pumpWidget(_wrap(_parent()));
    await tester.pump();

    await _rightClick(tester, const Offset(100, 100));

    expect(find.text('Parent item'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('right-clicking a disabled child opens the composite\'s context menu',
      (tester) async {
    await tester.pumpWidget(_wrap(_parent(childEnabled: false)));
    await tester.pump();

    await _rightClick(tester, const Offset(100, 100));

    expect(find.text('Parent item'), findsOneWidget,
        reason: 'a disabled control takes no pointer, so the press is its parent\'s');
  });
}
