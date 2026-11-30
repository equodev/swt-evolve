// An owner-drawing Tree's SWT.MeasureItem listeners place what they paint from the row's top, for a
// row of the height they asked for. Java sends that height (VTree.ownerDrawItemHeight), and the rows
// take it in place of the theme's: left at the theme's height, far taller, the painting sits at the
// top of the row while the cells the row draws itself are centred in it.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/tree.dart';
import 'package:swtflutter/src/gen/treecolumn.dart';
import 'package:swtflutter/src/gen/treeitem.dart';
import 'package:swtflutter/src/gen/widgets.dart' show WireKey;
import 'package:swtflutter/src/impl/owner_draw_overlay.dart';
import 'package:swtflutter/src/impl/tree_evolve.dart';

import 'delivery/support/deliver.dart';

VTree _tree({int? ownerDrawItemHeight, int seq = 1, int id = 1}) => VTree()
  ..id = id
  ..seq = seq
  ..style = SWT.SINGLE
  ..enabled = true
  ..ownerDrawItemHeight = ownerDrawItemHeight
  ..columns = [
    VTreeColumn()
      ..id = 21
      ..width = 150,
    VTreeColumn()
      ..id = 22
      ..width = 150,
  ]
  ..items = [
    VTreeItem()
      ..id = 11
      ..texts = ['first', 'second']
      ..text = 'first'
      ..paintedTexts = [0],
  ]
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 400
    ..height = 200);

Future<void> _mount(WidgetTester tester, VTree tree) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: SizedBox(width: 400, height: 200, child: TreeSwt<VTree>(value: tree)),
  ));
  await tester.pumpAndSettle();
}

double? _rowHeight(WidgetTester tester) =>
    tester.state<TreeImpl>(find.byType(TreeSwt<VTree>)).cachedItemHeight;

double _overlayHeight(WidgetTester tester) =>
    tester.getSize(find.byType(OwnerDrawnRowOverlay, skipOffstage: false)).height;

void main() {
  testWidgets('a row takes the height the listeners asked for, below the theme\'s', (tester) async {
    await _mount(tester, _tree(ownerDrawItemHeight: 22));

    expect(_rowHeight(tester), 22);
    expect(_overlayHeight(tester), 22);
  });

  testWidgets('a row takes the height the listeners asked for, above the theme\'s', (tester) async {
    await _mount(tester, _tree(ownerDrawItemHeight: 58));

    expect(_rowHeight(tester), 58);
    expect(_overlayHeight(tester), 58);
  });

  testWidgets('a change that leaves the height out keeps the rows as they were', (tester) async {
    await _mount(tester, _tree(ownerDrawItemHeight: 22));

    await deliverChange(_tree(seq: 10)..headerVisible = true, keys: [WireKey.k_Tree_headerVisible], base: 1);
    await tester.pumpAndSettle();

    expect(_rowHeight(tester), 22);
  });

  testWidgets('another Tree in the same place starts from its own height', (tester) async {
    await _mount(tester, _tree(ownerDrawItemHeight: 22));
    await _mount(tester, _tree(id: 2));

    expect(_rowHeight(tester), 40);
  });

  testWidgets('with no height asked for, a row is the theme\'s', (tester) async {
    await _mount(tester, _tree());

    expect(_rowHeight(tester), 40);
  });
}
