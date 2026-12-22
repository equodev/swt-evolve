import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/imagedata.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/tree.dart';
import 'package:swtflutter/src/gen/treecolumn.dart';
import 'package:swtflutter/src/gen/treeitem.dart';

/// A Tree column made of images, a few pixels wider than its 16x16 image, every cell with an image
/// and no text. Like a Table's, the cell paints the image whole and aligned as its column; the
/// padding around it yields.
const double _treeWidth = 400;
const double _treeHeight = 200;

// 16x16, opaque #333333.
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAGUlEQVR42mMwNjb+TwlmGDVg1IBRA4aLAQDChZgQoP+T9QAAAABJRU5ErkJggg==';

VImage _image() => VImage()..imageData = (VImageData()..data = base64Decode(_png));

VTree _tree(int imageColumnWidth) => VTree()
  ..id = 1
  ..style = SWT.FULL_SELECTION | SWT.BORDER
  ..enabled = true
  ..headerVisible = true
  ..linesVisible = true
  ..columns = [
    VTreeColumn()
      ..id = 2
      ..width = 150
      ..alignment = SWT.LEFT
      ..text = 'Name',
    VTreeColumn()
      ..id = 3
      ..width = imageColumnWidth
      ..alignment = SWT.CENTER
      ..text = '',
    VTreeColumn()
      ..id = 4
      ..width = 150
      ..alignment = SWT.LEFT
      ..text = 'Value',
  ]
  ..items = [
    for (var i = 0; i < 2; i++)
      VTreeItem()
        ..id = 10 + i
        ..text = 'dataset $i'
        ..texts = ['dataset $i', '', 'value $i']
        ..images = [null, _image(), null],
  ]
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = _treeWidth.toInt()
    ..height = _treeHeight.toInt());

Future<void> _pumpWithImages(WidgetTester tester, VTree tree) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: _treeWidth,
        height: _treeHeight,
        child: TreeSwt<VTree>(value: tree),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  // The cell builds its image widget asynchronously, which then decodes asynchronously.
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    final images = tester.widgetList<RawImage>(find.byType(RawImage));
    if (images.length == 2 && images.every((r) => r.image != null)) return;
  }
  fail('the rows\' images never decoded');
}

/// The cell holding [content]: its column's extent in that row.
Rect _cellSlot(WidgetTester tester, Finder content) {
  final key = tester
      .widgetList(find.ancestor(of: content, matching: find.byWidgetPredicate((w) => w.key is ValueKey<String>)))
      .map((w) => (w.key! as ValueKey<String>).value)
      .firstWhere((k) => k.startsWith('tree_cell_'));
  return tester.getRect(find.byKey(ValueKey(key)));
}

/// The part of [content] its clipping ancestors let paint.
Rect _visible(WidgetTester tester, Finder content) {
  var rect = tester.getRect(content);
  RenderObject? node = tester.renderObject(content).parent;
  while (node != null) {
    if (node is RenderClipRect) {
      rect = rect.intersect(node.localToGlobal(Offset.zero) & node.size);
    }
    node = node.parent;
  }
  return rect;
}

void main() {
  for (final width in [18, 24, 48]) {
    testWidgets('an image-only cell in a $width px CENTER column paints its image whole and centred',
        (tester) async {
      await _pumpWithImages(tester, _tree(width));

      final images = find.byType(RawImage);
      expect(images, findsNWidgets(2));
      for (var i = 0; i < 2; i++) {
        final image = tester.getRect(images.at(i));
        final visible = _visible(tester, images.at(i));
        expect(image.width, closeTo(image.height, 0.01));
        expect(visible.width, closeTo(image.width, 0.01),
            reason: 'the padding yields before the image does');
        expect((image.center.dx - _cellSlot(tester, images.at(i)).center.dx).abs(),
            lessThanOrEqualTo(0.5));
      }
    });
  }
}
