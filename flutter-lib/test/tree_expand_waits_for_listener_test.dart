// A Tree whose application listens for SWT.Expand opens an item only once Java has notified that
// listener, which may replace the placeholder child a lazy viewer keeps under an unopened item.
// A Tree nobody listens on opens on the click itself (tree_expand_first_click_test.dart).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/event.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/tree.dart';
import 'package:swtflutter/src/gen/treeitem.dart';
import 'package:swtflutter/src/gen/widgets.dart' show WireKey;

import 'delivery/support/deliver.dart';

class _CapturingTree extends TreeSwt<VTree> {
  _CapturingTree({required super.value});

  final List<VEvent?> expands = [];
  final List<VEvent?> collapses = [];

  @override
  void sendTreeExpand(VTree val, VEvent? payload) => expands.add(payload);

  @override
  void sendTreeCollapse(VTree val, VEvent? payload) => collapses.add(payload);
}

/// The item a lazy viewer leaves under an item it has not opened: no text, no image.
VTreeItem _placeholder(int id) => VTreeItem()
  ..id = id
  ..seq = 1;

VTreeItem _item(int id, String text, {int seq = 1, bool? expanded, List<VTreeItem>? items}) =>
    VTreeItem()
      ..id = id
      ..seq = seq
      ..text = text
      ..expanded = expanded
      ..items = items;

VTree _tree(int id, {required bool expandListened, bool expanded = false}) => VTree()
  ..id = id
  ..seq = 1
  ..style = SWT.SINGLE
  ..enabled = true
  ..expandListened = expandListened
  ..items = [
    _item(10, 'Project',
        expanded: expanded,
        items: expanded ? [_item(30, 'src')] : [_placeholder(20)]),
    _item(11, 'Sibling'),
  ]
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 400
    ..height = 300);

Future<_CapturingTree> _mount(WidgetTester tester, VTree value) async {
  final tree = _CapturingTree(value: value);
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: SizedBox(width: 400, height: 300, child: tree),
  ));
  await tester.pumpAndSettle();
  return tree;
}

/// What Java writes once the Expand listener ran: the item open, with the children it made.
Future<void> _javaAnswersExpand(int treeId) => deliverChange(
    _item(10, 'Project', seq: 10, expanded: true, items: [_item(30, 'src', seq: 10)]),
    keys: [WireKey.k_TreeItem_expanded, WireKey.k_TreeItem_items],
    base: 1);

void main() {
  setUp(freshClient);

  testWidgets('a click on the arrow leaves the item closed until Java answers', (tester) async {
    final value = _tree(801, expandListened: true);
    final tree = await _mount(tester, value);
    final siblingBefore = tester.getTopLeft(find.text('Sibling'));

    await tester.tapAt(tester.getRect(find.byIcon(Icons.keyboard_arrow_right).first).center);
    await tester.pump();

    expect(tree.expands, hasLength(1), reason: 'the listener is notified');
    expect(value.items!.first.expanded, isNot(isTrue),
        reason: 'the listener has not made the children yet');
    expect(tester.getTopLeft(find.text('Sibling')), siblingBefore,
        reason: 'no row is shown for the placeholder child');
    expect(find.byType(CircularProgressIndicator), findsOneWidget,
        reason: 'the arrow shows the click was heard');

    await _javaAnswersExpand(801);
    await tester.pump();

    expect(find.text('src'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
    expect(tester.getTopLeft(find.text('Sibling')).dy, greaterThan(siblingBefore.dy));
  });

  testWidgets('a second click while Java has not answered sends no second event', (tester) async {
    final value = _tree(802, expandListened: true);
    final tree = await _mount(tester, value);
    final arrow = tester.getRect(find.byIcon(Icons.keyboard_arrow_right).first).center;

    await tester.tapAt(arrow);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await tester.tapAt(arrow);
    await tester.pump();

    expect(tree.expands, hasLength(1));
    expect(tree.collapses, isEmpty);
  });

  testWidgets('the Right key leaves the item closed until Java answers', (tester) async {
    final value = _tree(803, expandListened: true);
    final tree = await _mount(tester, value);
    final siblingBefore = tester.getTopLeft(find.text('Sibling'));

    await tester.tap(find.text('Project'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();

    expect(tree.expands, hasLength(1));
    expect(value.items!.first.expanded, isNot(isTrue));
    expect(tester.getTopLeft(find.text('Sibling')), siblingBefore);

    await _javaAnswersExpand(803);
    await tester.pump();

    expect(find.text('src'), findsOneWidget);
  });

  testWidgets('Java answering that the item stays closed ends the wait', (tester) async {
    final value = _tree(806, expandListened: true);
    final tree = await _mount(tester, value);
    final arrow = tester.getRect(find.byIcon(Icons.keyboard_arrow_right).first).center;

    await tester.tapAt(arrow);
    await tester.pump();
    await deliverChange(_item(10, 'Project', seq: 10, expanded: false, items: [_placeholder(20)]),
        keys: [WireKey.k_TreeItem_expanded], base: 1);
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(value.items!.first.expanded, isNot(isTrue));

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await tester.tapAt(arrow);
    await tester.pump();

    expect(tree.expands, hasLength(2), reason: 'the item can be asked to open again');
  });

  testWidgets('a delivery of the children alone does not end the wait', (tester) async {
    final value = _tree(807, expandListened: true);
    final tree = await _mount(tester, value);
    final arrow = tester.getRect(find.byIcon(Icons.keyboard_arrow_right).first).center;

    await tester.tapAt(arrow);
    await tester.pump();
    await deliverChange(_item(10, 'Project', seq: 10, items: [_placeholder(21)]),
        keys: [WireKey.k_TreeItem_items], base: 1);
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await tester.tapAt(arrow);
    await tester.pump();
    expect(tree.expands, hasLength(1));
  });

  testWidgets('collapsing still happens on the click', (tester) async {
    final value = _tree(804, expandListened: true, expanded: true);
    final tree = await _mount(tester, value);
    final siblingOpen = tester.getTopLeft(find.text('Sibling'));
    expect(find.text('src'), findsOneWidget);

    await tester.tapAt(tester.getRect(find.byIcon(Icons.keyboard_arrow_down)).center);
    await tester.pump();

    expect(tree.collapses, hasLength(1));
    expect(value.items!.first.expanded, isFalse);
    expect(tester.getTopLeft(find.text('Sibling')).dy, lessThan(siblingOpen.dy));
    expect(find.text('src'), findsNothing);
  });

  testWidgets('with nobody listening the item opens on the click', (tester) async {
    final value = _tree(805, expandListened: false);
    final tree = await _mount(tester, value);

    await tester.tapAt(tester.getRect(find.byIcon(Icons.keyboard_arrow_right).first).center);
    await tester.pump();

    expect(tree.expands, hasLength(1));
    expect(value.items!.first.expanded, isTrue);
  });
}
