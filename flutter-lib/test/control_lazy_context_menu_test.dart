// A Menu that a MenuDetect listener sets on the control opens on that same right-click, as natively:
// the platform reads the control's Menu after MenuDetect has run. Applications build their popup
// lazily this way, on the first right-click (no Menu before) or by replacing the Menu on every one.

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/v_registry.dart';
import 'package:swtflutter/src/gen/button.dart';
import 'package:swtflutter/src/gen/canvas.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/control.dart';
import 'package:swtflutter/src/gen/event.dart';
import 'package:swtflutter/src/gen/menu.dart';
import 'package:swtflutter/src/gen/menuitem.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/table.dart';
import 'package:swtflutter/src/gen/tablecolumn.dart';
import 'package:swtflutter/src/gen/tableitem.dart';
import 'package:swtflutter/src/gen/text.dart';
import 'package:swtflutter/src/gen/tree.dart';
import 'package:swtflutter/src/gen/treeitem.dart';
import 'package:swtflutter/src/gen/widgets.dart' show WireKey, wireChannelNames;

import 'delivery/support/deliver.dart';
import 'support/menu_detect_ack.dart';
import 'support/menu_shown_ack.dart';

const _buttonId = 40;

class _CapturingButtonSwt extends ButtonSwt<VButton> {
  const _CapturingButtonSwt({required super.value, required this.onEvent});

  final void Function(String ev) onEvent;

  @override
  void sendEvent(VButton val, int channel, VEvent? payload) => onEvent(wireChannelNames[channel]!);
}

VMenu _menu(int id, String text) => VMenu()
  ..id = id
  ..style = SWT.POP_UP
  ..enabled = true
  ..visible = false
  ..items = [
    VMenuItem()
      ..id = id + 1
      ..style = SWT.PUSH
      ..enabled = true
      ..text = text,
  ];

VButton _button({VMenu? menu}) => VButton()
  ..swt = 'Button'
  ..id = _buttonId
  ..style = SWT.PUSH
  ..enabled = true
  ..visible = true
  ..text = 'One'
  ..menu = menu
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 120
    ..height = 40);

/// What Java writes once the MenuDetect listener has called `setMenu(menu)`: the new Menu with its
/// items, and the control's change naming it.
void _listenerSetsMenu(VMenu menu) {
  applyWhole(menu);
  applyChange(
      VButton()
        ..id = _buttonId
        ..seq = 1
        ..menu = menu,
      keys: [WireKey.k_Control_menu],
      base: 0);
}

Future<List<String>> _mount(WidgetTester tester, VButton value) async {
  final events = <String>[];
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 120,
        height: 40,
        child: _CapturingButtonSwt(value: value, onEvent: events.add),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return events;
}

/// Java's answer to the MenuDetect: the listener's `setMenu(menu)`, then the verdict, which Java
/// sends only once the control's change is out.
Future<void> _javaAnswers(WidgetTester tester, VMenu menu) async {
  _listenerSetsMenu(menu);
  await tester.pump();
  await ackMenuDetect(tester, 'Button', _buttonId);
}

/// A right-click whose MenuDetect sets [menu]; Java answers before the release when
/// [answeredBeforeRelease], else after it, as for a quick click.
Future<void> _rightClickSettingMenu(WidgetTester tester, List<String> events, VMenu menu,
    {required bool answeredBeforeRelease}) async {
  final gesture = await tester.startGesture(const Offset(60, 20),
      kind: PointerDeviceKind.mouse, buttons: kSecondaryButton);
  await tester.pump();
  expect(events, contains('MenuDetect/MenuDetect'), reason: 'the press sends MenuDetect');

  if (answeredBeforeRelease) await _javaAnswers(tester, menu);
  await gesture.up();
  await tester.pump();
  if (!answeredBeforeRelease) await _javaAnswers(tester, menu);
  await tester.pump();
  await ackMenuShown(tester, menu.id!);
}

const _ownerId = 1;

VRectangle _bounds(int width, int height) => VRectangle()
  ..x = 0
  ..y = 0
  ..width = width
  ..height = height;

VTable _table(VMenu menu) => VTable()
  ..id = _ownerId
  ..style = SWT.NONE
  ..enabled = true
  ..headerVisible = false
  ..menu = menu
  ..columns = [
    VTableColumn()
      ..id = 2
      ..width = 200
      ..alignment = SWT.LEFT
      ..text = 'Column',
  ]
  ..items = [
    VTableItem()
      ..id = 10
      ..texts = ['row 0'],
  ]
  ..bounds = _bounds(200, 200);

VTree _tree(VMenu menu) => VTree()
  ..id = _ownerId
  ..style = SWT.SINGLE
  ..enabled = true
  ..menu = menu
  ..items = [
    VTreeItem()
      ..id = 10
      ..text = 'row 0'
      ..itemCount = 0,
  ]
  ..bounds = _bounds(200, 200);

/// A composite whose top half is covered by a child; its own area is the bottom half.
VComposite _composite(VMenu menu) => VComposite()
  ..id = _ownerId
  ..style = SWT.NONE
  ..enabled = true
  ..menu = menu
  ..bounds = _bounds(200, 200)
  ..children = [
    VCanvas()
      ..id = 2
      ..style = SWT.NONE
      ..enabled = true
      ..bounds = _bounds(200, 100),
  ];

VText _text(VMenu menu) => VText()
  ..swt = 'Text'
  ..id = _ownerId
  ..style = SWT.BORDER
  ..enabled = true
  ..editable = true
  ..visible = true
  ..text = 'abc'
  ..menu = menu
  ..bounds = _bounds(200, 30);

Future<void> _mountOwner(WidgetTester tester, Widget control) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 200, height: 200, child: control),
    ),
  ));
  await tester.pumpAndSettle();
}

/// What Java writes once the MenuDetect listener of the control [value] names has called
/// `setMenu(menu)`.
void _ownerListenerSetsMenu(VControl value, VMenu menu) {
  applyWhole(menu);
  applyChange(
      value
        ..id = _ownerId
        ..seq = 1
        ..menu = menu,
      keys: [WireKey.k_Control_menu],
      base: 0);
}

/// Lets every requested popup through: Java's `shown` ack for each Menu in [menuIds].
Future<void> _menusShown(WidgetTester tester, List<int> menuIds) async {
  for (final id in menuIds) {
    deliverMenuShown(id);
  }
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

void main() {
  setUp(() => VRegistry.instance.clear());

  for (final answeredBeforeRelease in [true, false]) {
    final when = answeredBeforeRelease ? 'before' : 'after';

    testWidgets('a Menu set by the MenuDetect listener of a control that had none opens, '
        'Java answering $when the release', (tester) async {
      final events = await _mount(tester, _button());

      await _rightClickSettingMenu(tester, events, _menu(100, 'Sample popup menu item'),
          answeredBeforeRelease: answeredBeforeRelease);

      expect(find.text('Sample popup menu item'), findsOneWidget,
          reason: 'the Menu the listener set must open on the right-click that sent MenuDetect');
    });

    testWidgets('a Menu the MenuDetect listener sets in place of the previous one opens, '
        'Java answering $when the release', (tester) async {
      final events = await _mount(tester, _button(menu: _menu(100, 'Previous item')));

      await _rightClickSettingMenu(tester, events, _menu(200, 'Sample popup menu item'),
          answeredBeforeRelease: answeredBeforeRelease);

      expect(find.text('Previous item'), findsNothing,
          reason: 'the replaced Menu must not open in its place');
      expect(find.text('Sample popup menu item'), findsOneWidget,
          reason: 'the replacement Menu must open on the right-click that set it');
    });
  }

  testWidgets('a Menu the control already had opens once, the listener leaving it', (tester) async {
    final menu = _menu(100, 'Sample popup menu item');
    await _mount(tester, _button(menu: menu));

    await tester.tapAt(const Offset(60, 20), buttons: kSecondaryButton);
    await tester.pump();
    await ackMenuDetect(tester, 'Button', _buttonId);
    await ackMenuShown(tester, menu.id!);

    expect(find.text('Sample popup menu item'), findsOneWidget);
  });

  testWidgets('a Menu the MenuDetect listener of a Table row sets in place of the previous one '
      'opens alone', (tester) async {
    await _mountOwner(tester, TableSwt<VTable>(value: _table(_menu(100, 'Previous item'))));

    await tester.tap(find.text('row 0'), buttons: kSecondaryButton);
    await tester.pump();
    _ownerListenerSetsMenu(VTable(), _menu(200, 'Sample popup menu item'));
    await tester.pump();
    await ackMenuDetect(tester, 'Table', _ownerId);
    await _menusShown(tester, [100, 200]);

    expect(find.text('Previous item'), findsNothing,
        reason: 'the release must not open the Menu the listener replaced');
    expect(find.text('Sample popup menu item'), findsOneWidget);
  });

  // Ctrl+Click is macOS's right-click: the Tree row's click opens no menu of its own.
  testWidgets('a Menu the MenuDetect listener of a Tree row sets on a Ctrl+Click opens alone',
      (tester) async {
    await _mountOwner(tester, TreeSwt<VTree>(value: _tree(_menu(100, 'Previous item'))));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('row 0'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    _ownerListenerSetsMenu(VTree(), _menu(200, 'Sample popup menu item'));
    await tester.pump();
    await ackMenuDetect(tester, 'Tree', _ownerId);
    await _menusShown(tester, [100, 200]);

    expect(find.text('Previous item'), findsNothing,
        reason: 'the click must not open the Menu the listener replaced');
    expect(find.text('Sample popup menu item'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  // A listener that clears doit keeps the menu closed, whatever path the control's press takes.
  Offset Function(WidgetTester) centreOf(String text) => (tester) => tester.getCenter(find.text(text));
  final vetoed = <String, (Widget Function(VMenu), String, Offset Function(WidgetTester))>{
    'Button': ((m) => ButtonSwt<VButton>(value: _button(menu: m)..id = _ownerId), 'Button',
        centreOf('One')),
    'Composite with children': ((m) => CompositeSwt<VComposite>(value: _composite(m)),
        'Composite', (_) => const Offset(100, 150)),
    'Table row': ((m) => TableSwt<VTable>(value: _table(m)), 'Table', centreOf('row 0')),
    'Tree row': ((m) => TreeSwt<VTree>(value: _tree(m)), 'Tree', centreOf('row 0')),
    'Text': ((m) => TextSwt<VText>(value: _text(m)), 'Text', (_) => const Offset(100, 15)),
  };
  for (final MapEntry(key: name, value: (build, swt, at)) in vetoed.entries) {
    testWidgets('a $name whose MenuDetect listener clears doit opens no menu', (tester) async {
      await _mountOwner(tester, build(_menu(100, 'Sample popup menu item')));

      await tester.tapAt(at(tester), buttons: kSecondaryButton);
      await tester.pump();
      await ackMenuDetect(tester, swt, _ownerId, doit: false);
      await _menusShown(tester, [100]);

      expect(find.text('Sample popup menu item'), findsNothing);
    });
  }

  testWidgets('a Menu the MenuDetect listener sets opens when Java answers after the fail-open '
      'timer', (tester) async {
    final events = await _mount(tester, _button());

    await tester.tapAt(const Offset(60, 20), buttons: kSecondaryButton);
    await tester.pump(const Duration(milliseconds: 450));
    expect(events, contains('MenuDetect/MenuDetect'));
    final menu = _menu(100, 'Sample popup menu item');
    await _javaAnswers(tester, menu);
    await _menusShown(tester, [menu.id!]);

    expect(find.text('Sample popup menu item'), findsOneWidget,
        reason: 'a late verdict still opens the Menu the listener set');
  });

  testWidgets('the Menu the control holds opens once when Java never answers', (tester) async {
    await _mount(tester, _button(menu: _menu(100, 'Sample popup menu item')));

    await tester.tapAt(const Offset(60, 20), buttons: kSecondaryButton);
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    await _menusShown(tester, [100]);

    expect(find.text('Sample popup menu item'), findsOneWidget);
  });
}
