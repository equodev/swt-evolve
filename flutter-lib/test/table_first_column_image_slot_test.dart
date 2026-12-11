import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/imagedata.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/table.dart';
import 'package:swtflutter/src/gen/tablecolumn.dart';
import 'package:swtflutter/src/gen/tableitem.dart';

/// Once a row of a table has an image in its first column, every row keeps
/// that icon slot: a row without an image starts its text where the rows with
/// one do. A table whose slot is dropped (it emptied) lays its rows out
/// without one again.

// 16x16, opaque #333333.
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAGUlEQVR42mMwNjb+TwlmGDVg1IBRA4aLAQDChZgQoP+T9QAAAABJRU5ErkJggg==';

VImage _icon() => VImage()..imageData = (VImageData()..data = base64Decode(_png));

const _texts = ['.gitignore', '*.foo', '*.txt'];

// Each table its own ids: the client keeps a widget's value by id, so a test that pumps several
// tables would otherwise lay them all out from the first one.
var _nextId = 1;

VTable _table({required bool withColumn, bool? firstColumnImage = true}) => VTable()
  ..id = _nextId++
  ..style = SWT.NONE
  ..headerVisible = withColumn
  ..firstColumnImage = firstColumnImage
  ..columns = withColumn
      ? [
          VTableColumn()
            ..id = _nextId++
            ..width = 200
            ..alignment = SWT.LEFT
            ..text = 'Name',
        ]
      : null
  ..items = [
    for (var i = 0; i < _texts.length; i++)
      VTableItem()
        ..id = _nextId++
        ..texts = [_texts[i]]
        ..image = i == 1 ? null : _icon(),
  ]
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 300
    ..height = 200);

Widget _wrap(VTable value) => EvolveApp(
      theme: ThemeMode.light,
      contentWidget: SizedBox(
        width: 300,
        height: 200,
        child: TableSwt<VTable>(value: value),
      ),
    );

Future<List<double>> _textXs(WidgetTester tester, VTable table) async {
  await tester.pumpWidget(_wrap(table));
  await tester.pumpAndSettle();
  return [for (final t in _texts) tester.getTopLeft(find.text(t)).dx];
}

void main() {
  testWidgets('a row without an image starts its text after the icon slot, in a table without columns',
      (tester) async {
    final xs = await _textXs(tester, _table(withColumn: false));
    expect(xs.toSet(), hasLength(1), reason: 'text x per row: $xs');
  });

  testWidgets('a row without an image starts its text after the icon slot, in a table with a column',
      (tester) async {
    final xs = await _textXs(tester, _table(withColumn: true));
    expect(xs.toSet(), hasLength(1), reason: 'text x per row: $xs');
  });

  testWidgets('a table that never had a first-column image keeps no slot', (tester) async {
    VTable imageless(bool? slot) {
      final table = _table(withColumn: false, firstColumnImage: slot);
      for (final item in table.items!) {
        item.image = null;
      }
      return table;
    }

    final plain = (await _textXs(tester, imageless(null))).first;
    final slotted = (await _textXs(tester, imageless(true))).first;
    expect(slotted - plain, greaterThanOrEqualTo(16), reason: 'the slot is at least the icon wide');
  });

  testWidgets('a table whose slot is dropped lays its rows out without one', (tester) async {
    VTable imageless(bool? slot) {
      final table = _table(withColumn: false, firstColumnImage: slot);
      for (final item in table.items!) {
        item.image = null;
      }
      return table;
    }

    final plain = (await _textXs(tester, imageless(null))).first;
    final slotted = (await _textXs(tester, imageless(true))).first;
    final dropped = (await _textXs(tester, imageless(false))).first;
    expect(slotted, greaterThan(plain));
    expect(dropped, plain);
  });

  testWidgets('a pinned column yields its padding to fit the slot of a row without an image',
      (tester) async {
    const long = 'longer association';
    VTable pinned(double width) => _table(withColumn: true)
      ..columns!.first.width = width.round()
      ..items!.first.texts = [long]
      ..items!.first.image = null;

    await tester.pumpWidget(_wrap(pinned(280)));
    await tester.pumpAndSettle();
    final cell = tester.getTopLeft(find.byType(TableSwt<VTable>)).dx;
    final wide = tester.getTopLeft(find.text(long)).dx;
    final textWidth = tester
        .renderObject<RenderBox>(find.text(long))
        .getMaxIntrinsicWidth(double.infinity);

    // Room for the slot and the text, but not for the full padding on both sides.
    await tester.pumpWidget(_wrap(pinned(wide - cell + textWidth + 2)));
    await tester.pumpAndSettle();
    final narrow = tester.getTopLeft(find.text(long)).dx;
    expect(narrow, lessThan(wide), reason: 'the padding yields, counting the slot');
    expect(tester.getTopLeft(find.text('*.foo')).dx, narrow);
  });
}
