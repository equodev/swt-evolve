import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/imagedata.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/tree.dart';
import 'package:swtflutter/src/gen/treecolumn.dart';
import 'package:swtflutter/src/gen/treeitem.dart';

/// Once a row of a tree has an image in its first column, every row keeps
/// that icon slot: a row without an image starts its text where the rows with
/// one do. A tree whose slot is dropped (it emptied) lays its rows out
/// without one again.

// 16x16, opaque #333333.
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAGUlEQVR42mMwNjb+TwlmGDVg1IBRA4aLAQDChZgQoP+T9QAAAABJRU5ErkJggg==';

VImage _icon() => VImage()..imageData = (VImageData()..data = base64Decode(_png));

const _texts = ['src', 'README', 'build.gradle'];

// Each tree its own ids: the client keeps a widget's value by id, so a test that pumps several
// trees would otherwise lay them all out from the first one.
var _nextId = 1;

VTree _tree({required bool withColumns, bool? firstColumnImage = true}) => VTree()
  ..id = _nextId++
  ..style = SWT.SINGLE
  ..enabled = true
  ..headerVisible = withColumns
  ..firstColumnImage = firstColumnImage
  ..columns = withColumns
      ? [
          VTreeColumn()
            ..id = _nextId++
            ..width = 200
            ..alignment = SWT.LEFT
            ..text = 'Name',
          VTreeColumn()
            ..id = _nextId++
            ..width = 100
            ..alignment = SWT.LEFT
            ..text = 'Kind',
        ]
      : null
  ..items = [
    for (var i = 0; i < _texts.length; i++)
      VTreeItem()
        ..id = _nextId++
        ..text = _texts[i]
        ..texts = withColumns ? [_texts[i], 'file'] : null
        ..image = i == 1 ? null : _icon(),
  ]
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 400
    ..height = 200);

Future<List<double>> _textXs(WidgetTester tester, VTree tree) async {
  // A columned tree's rows overflow by their padding, a layout matter of its own.
  final reportError = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exceptionAsString().contains('overflowed')) return;
    reportError?.call(details);
  };
  addTearDown(() => FlutterError.onError = reportError);
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: SizedBox(width: 400, height: 200, child: TreeSwt<VTree>(value: tree)),
  ));
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
  return [for (final t in _texts) tester.getTopLeft(find.text(t)).dx];
}

VTree _imageless(bool? slot) {
  final tree = _tree(withColumns: false, firstColumnImage: slot);
  for (final item in tree.items!) {
    item.image = null;
  }
  return tree;
}

void main() {
  testWidgets('a row without an image starts its text after the icon slot, in a tree without columns',
      (tester) async {
    final xs = await _textXs(tester, _tree(withColumns: false));
    expect(xs.toSet(), hasLength(1), reason: 'text x per row: $xs');
  });

  testWidgets('a row without an image starts its text after the icon slot, in a tree with columns',
      (tester) async {
    final xs = await _textXs(tester, _tree(withColumns: true));
    expect(xs.toSet(), hasLength(1), reason: 'text x per row: $xs');
  });

  testWidgets('a tree that never had a first-column image keeps no slot', (tester) async {
    final plain = (await _textXs(tester, _imageless(null))).first;
    final slotted = (await _textXs(tester, _imageless(true))).first;
    expect(slotted - plain, greaterThanOrEqualTo(16), reason: 'the slot is at least the icon wide');
  });

  testWidgets('a tree whose slot is dropped lays its rows out without one', (tester) async {
    final plain = (await _textXs(tester, _imageless(null))).first;
    final dropped = (await _textXs(tester, _imageless(false))).first;
    expect(dropped, plain);
  });
}
