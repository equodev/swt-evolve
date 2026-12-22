import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/imagedata.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/table.dart';
import 'package:swtflutter/src/gen/tablecolumn.dart';
import 'package:swtflutter/src/gen/tableitem.dart';
import 'package:swtflutter/src/impl/table_evolve.dart';
import 'package:swtflutter/src/theme/theme_extensions/table_theme_extension.dart';

/// A check column made of images: a JFace viewer column a few pixels wider than
/// its 16x16 ticked/unticked image, every cell with an image and no text. The
/// native control paints the image whole; the padding around it yields.
const double _tableWidth = 300;

// 16x16, opaque #333333.
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAGUlEQVR42mMwNjb+TwlmGDVg1IBRA4aLAQDChZgQoP+T9QAAAABJRU5ErkJggg==';

VImage _image() => VImage()..imageData = (VImageData()..data = base64Decode(_png));

/// Two tables pumped in one test take distinct [id]s: a Table keeps the column widths it laid out.
VTable _table(int firstColumnWidth, {int style = 0, bool images = true, int id = 1}) => VTable()
  ..id = id
  ..style = SWT.FULL_SELECTION | SWT.BORDER | style
  ..headerVisible = true
  ..linesVisible = true
  ..columns = [
    VTableColumn()
      ..id = id * 100 + 2
      ..width = firstColumnWidth
      ..alignment = SWT.CENTER
      ..text = '',
    VTableColumn()
      ..id = id * 100 + 3
      ..width = 200
      ..alignment = SWT.LEFT
      ..text = 'Name',
  ]
  ..items = [
    for (var i = 0; i < 2; i++)
      VTableItem()
        ..id = id * 100 + 10 + i
        ..texts = ['', 'dataset $i']
        ..images = [images ? _image() : null, null],
  ]
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = _tableWidth.toInt()
    ..height = 200);

Widget _wrap(VTable value) => EvolveApp(
      theme: ThemeMode.light,
      contentWidget: SizedBox(
        width: _tableWidth,
        height: 200,
        child: TableSwt<VTable>(value: value),
      ),
    );

Future<void> _pump(WidgetTester tester, VTable table) async {
  // A fresh Table each time: one already laid out keeps its column widths.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(_wrap(table));
  await tester.pumpAndSettle();
}

Future<void> _pumpWithImages(WidgetTester tester, VTable table) async {
  await _pump(tester, table);
  // The cell builds its image widget asynchronously, which then decodes asynchronously.
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    final images = tester.widgetList<RawImage>(find.byType(RawImage));
    if (images.length == 2 && images.every((r) => r.image != null)) return;
  }
  fail('the rows\' images never decoded');
}

TableThemeExtension _theme(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(TableSwt<VTable>))).extension<TableThemeExtension>()!;

/// The laid-out sizes of the images the rows show.
List<Size> _imageSizes(WidgetTester tester) =>
    tester.renderObjectList<RenderBox>(find.byType(RawImage)).map((r) => r.size).toList();

/// The box the rows' table gives the cell holding [content]: the column's extent in that row.
Rect _cellSlot(WidgetTester tester, Finder content) {
  RenderObject? node = tester.renderObject(content);
  while (node != null && node.parent is! RenderTable) {
    node = node.parent;
  }
  final box = node! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// Each match's horizontal offset from the centre of its column.
List<double> _offCentre(WidgetTester tester, Finder content) => [
      for (var i = 0; i < content.evaluate().length; i++)
        tester.getCenter(content.at(i)).dx - _cellSlot(tester, content.at(i)).center.dx,
    ];

final _checkboxes = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_TableCheckboxButton');

void main() {
  testWidgets('an image-only cell in a column a little wider than the image paints it whole',
      (tester) async {
    await _pumpWithImages(tester, _table(24));

    final sizes = _imageSizes(tester);
    expect(sizes, hasLength(2));
    for (final size in sizes) {
      expect(size.height, greaterThan(0));
      expect(size.width, size.height, reason: 'the padding yields before the image does');
    }
  });

  for (final width in [24, 48]) {
    testWidgets('an image-only cell in a $width px CENTER column paints its image centred',
        (tester) async {
      await _pumpWithImages(tester, _table(width));

      final offsets = _offCentre(tester, find.byType(RawImage));
      expect(offsets, hasLength(2));
      for (final offset in offsets) {
        expect(offset.abs(), lessThanOrEqualTo(0.5));
      }
    });
  }

  // A CHECK table's first column is its check box's width wider than the application set.
  testWidgets('a CHECK table\'s first cell holding only an image fits check box, gap and image',
      (tester) async {
    await _pumpWithImages(tester, _table(24, style: SWT.CHECK));
    final theme = _theme(tester);

    final images = find.byType(RawImage);
    expect(images, findsNWidgets(2));
    for (var i = 0; i < 2; i++) {
      final image = tester.getRect(images.at(i));
      expect(image.width, closeTo(image.height, 0.01));
      expect(image.right + theme.cellPadding.left,
          lessThanOrEqualTo(_cellSlot(tester, images.at(i)).right),
          reason: 'the padding yields so that the image and its gap end inside the column');
    }
  });

  for (final width in [0, 24, 48]) {
    testWidgets('a check box alone in a $width px CENTER column is whole and centred',
        (tester) async {
      await _pump(tester, _table(200, style: SWT.CHECK, images: false, id: 2));
      final natural = tester.getSize(_checkboxes.first).width;
      await _pump(tester, _table(width, style: SWT.CHECK, images: false));

      expect(_checkboxes, findsNWidgets(2));
      for (var i = 0; i < 2; i++) {
        final box = tester.getRect(_checkboxes.at(i));
        final slot = _cellSlot(tester, _checkboxes.at(i));
        expect(box.width, closeTo(natural, 0.01),
            reason: 'the padding yields before the check box does');
        expect((box.center.dx - slot.center.dx).abs(), lessThanOrEqualTo(0.5));
      }
    });
  }
}
