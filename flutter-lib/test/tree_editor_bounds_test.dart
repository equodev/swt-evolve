// A TreeEditor's control stands where the editor put it: ControlEditor.layout() sets the control's
// bounds from the item's cell, in the tree's client area -- past the item's indent and image, and
// already moved by however far the tree is scrolled. The tree draws it at those bounds.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/text.dart';
import 'package:swtflutter/src/gen/tree.dart';
import 'package:swtflutter/src/gen/treecolumn.dart';
import 'package:swtflutter/src/gen/treeeditor.dart';
import 'package:swtflutter/src/gen/treeitem.dart';

const double _width = 400;
const double _height = 300;

VRectangle _rect(int x, int y, int width, int height) => VRectangle()
  ..x = x
  ..y = y
  ..width = width
  ..height = height;

VTree _treeEditing(VText text, {VRectangle? editorBounds, List<VTreeColumn> columns = const [], int column = 0}) {
  final items = [
    VTreeItem()
      ..id = 10
      ..text = 'a',
    VTreeItem()
      ..id = 11
      ..text = 'b',
  ];
  text.bounds = editorBounds;
  return VTree()
    ..id = 1
    ..style = SWT.SINGLE
    ..enabled = true
    ..columns = columns
    ..headerVisible = columns.isNotEmpty
    ..items = items
    ..children = [text]
    ..editors = [
      VTreeEditor()
        ..id = 70
        ..column = column
        ..item = items[1]
        ..editor = text,
    ]
    ..bounds = _rect(0, 0, _width.toInt(), _height.toInt());
}

VText _text() => VText()
  ..id = 60
  ..enabled = true
  ..visible = true
  ..text = 'b';

Future<void> _pump(WidgetTester tester, VTree tree) async {
  await tester.pumpWidget(
    EvolveApp(
      theme: ThemeMode.light,
      contentWidget: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: _width,
          height: _height,
          child: TreeSwt<VTree>(value: tree),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Rect _editorRect(WidgetTester tester) {
  final origin = tester.getTopLeft(find.byType(TreeSwt<VTree>));
  return tester.getRect(find.byType(TextSwt<VText>)).shift(-origin);
}

void main() {
  testWidgets('a column-less tree draws the editor past the item indent and image, at its bounds', (tester) async {
    await _pump(tester, _treeEditing(_text(), editorBounds: _rect(52, 24, 348, 24)));

    expect(tester.takeException(), isNull);
    expect(_editorRect(tester), const Rect.fromLTWH(52, 24, 348, 24));
  });

  testWidgets('an editor stands at the y of its bounds, not at its row index', (tester) async {
    await _pump(tester, _treeEditing(_text(), editorBounds: _rect(52, 4, 120, 24)));

    expect(_editorRect(tester), const Rect.fromLTWH(52, 4, 120, 24));
  });

  testWidgets('a tree with a header draws an editor of its second column at its bounds', (tester) async {
    final columns = [
      VTreeColumn()
        ..id = 2
        ..text = 'Name'
        ..width = 150,
      VTreeColumn()
        ..id = 3
        ..text = 'Size'
        ..width = 120,
    ];
    await _pump(tester, _treeEditing(_text(), editorBounds: _rect(150, 50, 120, 24), columns: columns, column: 1));

    expect(tester.takeException(), isNull);
    expect(_editorRect(tester), const Rect.fromLTWH(150, 50, 120, 24));
  });
}
