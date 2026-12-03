// A row the keys select is scrolled into view, as native trees do: ArrowDown past the last visible
// row, ArrowUp past the first one, End, Shift/Ctrl+ArrowDown, ArrowLeft to a parent above the
// viewport and type-ahead each leave the selected row inside the viewport, and the new offset is
// reported to Java, which derives `getTopItem()` from it.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/comm_frame.dart' show EquoCommBase;
import 'package:swtflutter/src/gen/event.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/tree.dart';
import 'package:swtflutter/src/gen/treeitem.dart';
import 'package:swtflutter/src/gen/widgets.dart' show WireKey;

import 'delivery/support/deliver.dart';

const _rows = 60;

VTreeItem _item(int id, String text, [List<VTreeItem> children = const []]) => VTreeItem()
  ..id = id
  ..seq = 1
  ..text = text
  ..items = children;

List<VTreeItem> _flatRows() => [for (var i = 0; i < _rows; i++) _item(100 + i, 'Row $i')];

VTree _tree(List<VTreeItem> items, {int style = SWT.SINGLE}) => VTree()
  ..id = 1
  ..seq = 1
  ..style = style | SWT.V_SCROLL
  ..enabled = true
  ..visible = true
  ..items = items
  ..bounds = (VRectangle()
    ..width = 300
    ..height = 300);

int? _selectedId;
int? _reportedOffset;

Future<void> _pumpTree(WidgetTester tester, {List<VTreeItem>? items, int style = SWT.SINGLE}) async {
  freshClient();
  _selectedId = null;
  _reportedOffset = null;
  EquoCommBase.sendObserverForTesting = (action, payload) {
    if (!action.startsWith('Tree/1/') || payload is! VEvent) return;
    if (action.endsWith('/Selection')) _selectedId = payload.itemId;
    if (action.endsWith('/Scroll/Scroll')) _reportedOffset = payload.y;
  };
  addTearDown(() => EquoCommBase.sendObserverForTesting = null);
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
          width: 300, height: 300, child: TreeSwt<VTree>(value: _tree(items ?? _flatRows(), style: style))),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text(items == null ? 'Row 0' : items.first.text!));
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key, int times,
    {LogicalKeyboardKey? holding, String? character}) async {
  if (holding != null) await tester.sendKeyDownEvent(holding);
  for (var i = 0; i < times; i++) {
    await tester.sendKeyEvent(key, character: character);
    await tester.pump();
  }
  if (holding != null) await tester.sendKeyUpEvent(holding);
  await tester.pumpAndSettle();
}

double _verticalOffset(WidgetTester tester) => tester
    .stateList<ScrollableState>(
        find.descendant(of: find.byType(TreeSwt<VTree>), matching: find.byType(Scrollable)))
    .firstWhere((s) => s.position.axis == Axis.vertical)
    .position
    .pixels;

/// The row is selected, painted inside the viewport, and Java holds the offset it is shown at.
void _expectInView(WidgetTester tester, int id, String text) {
  expect(_selectedId, id, reason: 'Java was told $text is selected');
  final row = find.text(text);
  expect(row, findsOneWidget, reason: '$text is not built, so not on screen');
  final viewport = tester.getRect(find.byType(TreeSwt<VTree>));
  final rect = tester.getRect(row);
  expect(rect.top >= viewport.top && rect.bottom <= viewport.bottom, isTrue,
      reason: '$text at $rect lies outside the tree viewport $viewport');
  final offset = _verticalOffset(tester);
  expect(offset, greaterThan(0), reason: 'the tree scrolled to show $text');
  expect(_reportedOffset, offset.round(), reason: 'Java gets the offset getTopItem() is computed from');
}

void main() {
  testWidgets('ArrowDown past the last visible row scrolls the selected row into view', (tester) async {
    await _pumpTree(tester);
    await _press(tester, LogicalKeyboardKey.arrowDown, 39);
    _expectInView(tester, 139, 'Row 39');
  });

  testWidgets('ArrowUp past the first visible row scrolls the selected row into view', (tester) async {
    await _pumpTree(tester);
    final row40 = VTreeItem()..id = 140;
    await deliverChange(
        VTree()
          ..id = 1
          ..seq = 2
          ..topItem = row40,
        keys: [WireKey.k_Tree_topItem],
        base: 1);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Row 40'));
    await tester.pump(const Duration(seconds: 1));
    await _press(tester, LogicalKeyboardKey.arrowUp, 30);
    _expectInView(tester, 110, 'Row 10');
  });

  testWidgets('End scrolls the last row into view', (tester) async {
    await _pumpTree(tester);
    await _press(tester, LogicalKeyboardKey.end, 1);
    _expectInView(tester, 100 + _rows - 1, 'Row ${_rows - 1}');
  });

  testWidgets('Shift+ArrowDown past the last visible row scrolls the row it extends to into view',
      (tester) async {
    await _pumpTree(tester, style: SWT.MULTI);
    await _press(tester, LogicalKeyboardKey.arrowDown, 39, holding: LogicalKeyboardKey.shiftLeft);
    _expectInView(tester, 139, 'Row 39');
  });

  testWidgets('Ctrl+ArrowDown past the last visible row scrolls the row it moves to into view',
      (tester) async {
    await _pumpTree(tester, style: SWT.MULTI);
    await _press(tester, LogicalKeyboardKey.arrowDown, 39, holding: LogicalKeyboardKey.controlLeft);
    _expectInView(tester, 139, 'Row 39');
  });

  testWidgets('ArrowLeft from a deep child scrolls its parent back into view', (tester) async {
    final children = [for (var i = 0; i < _rows; i++) _item(200 + i, 'Child $i')];
    final rows = [_item(100, 'Parent', children)..expanded = true, _item(101, 'After')];
    await _pumpTree(tester, items: rows);
    await _press(tester, LogicalKeyboardKey.arrowDown, _rows);
    expect(find.text('Parent'), findsNothing, reason: 'the parent has scrolled out of view');
    await _press(tester, LogicalKeyboardKey.arrowLeft, 1);
    expect(_selectedId, 100, reason: 'ArrowLeft on a leaf selects its parent');
    expect(find.text('Parent'), findsOneWidget, reason: 'the parent is scrolled back into view');
    expect(_verticalOffset(tester), 0, reason: 'the parent is the first row');
    expect(_reportedOffset, 0, reason: 'Java gets the offset getTopItem() is computed from');
  });

  testWidgets('type-ahead to a row below the viewport scrolls it into view', (tester) async {
    final rows = _flatRows()..[_rows - 1] = _item(100 + _rows - 1, 'Zebra');
    await _pumpTree(tester, items: rows);
    await _press(tester, LogicalKeyboardKey.keyZ, 1, character: 'z');
    _expectInView(tester, 100 + _rows - 1, 'Zebra');
  });
}
