// A tool item whose image is wider than tall (a vendor's logo in a status trim bar) is drawn at the
// width Java measured for it. Capping the image's longest side by the item's height squeezed a
// 101x22 logo into a square of that height, about a quarter of its width (swt-flutter#3522).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/imagedata.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/toolbar.dart';
import 'package:swtflutter/src/gen/toolitem.dart';
import 'support/icon_renders.dart';

const List<int> _pngBytes = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
];

const int _imageWidth = 101;
const int _imageHeight = 22;

/// What Sizes.computeSize(DartToolItem) gives that image outside the main toolbar: image plus padding.
const int _itemWidth = _imageWidth + 7;
const int _itemHeight = _imageHeight + 6;

VToolBar _bar() => VToolBar()
  ..id = 1
  ..style = SWT.HORIZONTAL | SWT.FLAT
  ..enabled = true
  ..visible = true
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = _itemWidth
    ..height = _itemHeight)
  ..items = [
    VToolItem()
      ..id = 2
      ..style = SWT.PUSH
      ..enabled = true
      ..width = _itemWidth
      ..image = (VImage()
        ..imageData = (VImageData()
          ..width = _imageWidth
          ..height = _imageHeight
          ..data = _pngBytes)),
  ];

void main() {
  testWidgets('a wide tool item image is drawn at its own width, not squeezed to the item height',
      (tester) async {
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: _itemWidth.toDouble(),
          height: _itemHeight.toDouble(),
          child: ToolBarSwt<VToolBar>(value: _bar()),
        ),
      ),
    ));
    await settleIconRenders(tester);

    final image = find.byType(Image);
    expect(image, findsOneWidget, reason: 'the item must render its image');
    final box = tester.getRect(image).size;
    expect(box.width, greaterThanOrEqualTo(_imageWidth - 0.5),
        reason: 'the image box must be as wide as the image, not a square of the item height '
            '(it was ${box.width} wide)');
    expect(box.height, lessThanOrEqualTo(_itemHeight + 0.5),
        reason: 'the image must stay inside the item Java measured');
  });
}
