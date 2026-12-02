// A listener may give the control a new Menu while its context menu is up: a JFace view that builds
// a fresh MenuManager on the right button's MouseUp does, and that MouseUp reaches Java after the menu
// opened. The open popup belongs to the old Menu and stays until it is closed, as natively.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/comm_frame.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/gen/menu.dart';
import 'package:swtflutter/src/gen/menuitem.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/tree.dart';
import 'package:swtflutter/src/gen/treeitem.dart';

import 'support/menu_detect_ack.dart';
import 'support/menu_shown_ack.dart';
import 'support/sent_events.dart';

VMenu _menu(int id, {bool filled = true}) => VMenu()
  ..id = id
  ..style = SWT.POP_UP
  ..enabled = true
  ..items = [
    if (filled)
      VMenuItem()
        ..id = id + 1
        ..style = SWT.PUSH
        ..enabled = true
        ..text = 'Open in New Tab',
  ];

VTree _tree(VMenu menu) => VTree()
  ..id = 1
  ..style = SWT.SINGLE
  ..enabled = true
  ..menu = menu
  ..items = [
    VTreeItem()
      ..id = 10
      ..text = 'Breakfasts',
    VTreeItem()
      ..id = 11
      ..text = 'Soups',
  ]
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 400
    ..height = 300);

Widget _wrap(VTree value) => EvolveApp(
      theme: ThemeMode.light,
      contentWidget: SizedBox(
        width: 400,
        height: 300,
        child: TreeSwt<VTree>(value: value),
      ),
    );

bool _hideSentFor(int menuId) =>
    sentEvents().any((e) => e.$1.startsWith('Menu/$menuId/') && e.$1.endsWith('Hide'));

void main() {
  setUp(() => EquoCommBase.recordSentFrames = true);
  tearDown(() => EquoCommBase.recordSentFrames = false);

  testWidgets('a context menu stays open when the control gets a new Menu while it is up',
      (tester) async {
    final value = _tree(_menu(100));
    await tester.pumpWidget(_wrap(value));
    await tester.pump();

    await tester.tap(find.text('Breakfasts'), buttons: kSecondaryButton);
    await tester.pump();
    await tester.pump();
    await ackMenuDetect(tester, 'Tree', 1);
    await ackMenuShown(tester, 100);
    expect(find.text('Open in New Tab'), findsOneWidget,
        reason: 'the right-click opens the context menu');

    // A new, still empty Menu: it is filled on its own SWT.Show, the next time it opens.
    value.menu = _menu(200, filled: false);
    await tester.pumpWidget(_wrap(value));
    await tester.pumpAndSettle();

    expect(find.text('Open in New Tab'), findsOneWidget,
        reason: 'the open popup is the old Menu\'s and stays up');
    expect(_hideSentFor(100), isFalse);

    await tester.tapAt(const Offset(390, 290));
    await tester.pumpAndSettle();

    expect(find.text('Open in New Tab'), findsNothing);
    expect(_hideSentFor(100), isTrue,
        reason: 'Java hears the old Menu close, or it keeps counting it as shown');
  });

  testWidgets('after the popup closes, the next right-click opens the new Menu', (tester) async {
    final value = _tree(_menu(100));
    await tester.pumpWidget(_wrap(value));
    await tester.pump();

    await tester.tap(find.text('Breakfasts'), buttons: kSecondaryButton);
    await tester.pump();
    await tester.pump();
    await ackMenuDetect(tester, 'Tree', 1);
    await ackMenuShown(tester, 100);

    value.menu = _menu(200);
    await tester.pumpWidget(_wrap(value));
    await tester.pumpAndSettle();

    await tester.tapAt(const Offset(390, 290));
    await tester.pumpAndSettle();
    expect(find.text('Open in New Tab'), findsNothing);
    EquoCommService.commForTesting.clearSentFrames();

    await tester.tap(find.text('Soups'), buttons: kSecondaryButton);
    await tester.pump();
    await tester.pump();
    await ackMenuDetect(tester, 'Tree', 1);
    await ackMenuShown(tester, 200);

    expect(find.text('Open in New Tab'), findsOneWidget,
        reason: 'the replacement Menu opens on the next right-click');
    expect(sentEvents().any((e) => e.$1.startsWith('Menu/200/') && e.$1.endsWith('Show')), isTrue);
  });
}
