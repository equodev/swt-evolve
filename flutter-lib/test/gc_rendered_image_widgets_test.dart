// An Image an application painted with a GC is rendered on this side and stays here: Java sends it
// as a `remoteRef` with its size and no pixel data. Every widget that shows an image draws that
// render, at the size the application made the image.

import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/canvas.dart';
import 'package:swtflutter/src/gen/caret.dart';
import 'package:swtflutter/src/gen/clabel.dart';
import 'package:swtflutter/src/gen/expandbar.dart';
import 'package:swtflutter/src/gen/expanditem.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/menu.dart';
import 'package:swtflutter/src/gen/menuitem.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/tree.dart';
import 'package:swtflutter/src/gen/treeitem.dart';
import 'package:swtflutter/src/impl/utils/image_utils.dart';

import 'support/menu_shown_ack.dart';

VRectangle _rect(int x, int y, int w, int h) => VRectangle()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

/// A [width] x [height] image drawn with a GC at a UI zoom of [zoom]: its buffer holds that many
/// more pixels, which Java sends as the width and height.
VImage _gcRendered(int ref, int width, int height, {int zoom = 100}) {
  final image = VImage()
    ..remoteRef = ref
    ..width = width * zoom ~/ 100
    ..height = height * zoom ~/ 100;
  if (zoom != 100) {
    image
      ..logicalWidth = width
      ..logicalHeight = height;
  }
  return image;
}

Future<ui.Image> _register(WidgetTester tester, VImage image) async {
  final render =
      (await tester.runAsync(() => createTestImage(width: image.width!, height: image.height!)))!;
  ImageUtils.registerRemoteImage(image.remoteRef!, render);
  return render;
}

Future<void> _pump(WidgetTester tester, Widget control, {Size size = const Size(400, 200)}) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: SizedBox.fromSize(size: size, child: control),
    ),
  ));
  await tester.pump();
  await tester.pump();
}

ui.Image? _shown(WidgetTester tester) {
  final images = tester.widgetList<RawImage>(find.byType(RawImage)).toList();
  return images.length == 1 ? images.single.image : null;
}

VExpandBar _bar(VImage image) => VExpandBar()
  ..id = 1
  ..style = SWT.NONE
  ..enabled = true
  ..spacing = 0
  ..items = [
    VExpandItem()
      ..id = 10
      ..text = 'Options'
      ..image = image
      ..headerHeight = 24,
  ];

VCLabel _clabel(VImage image) => VCLabel()
  ..id = 11
  ..style = SWT.NONE
  ..enabled = true
  ..text = 'Title'
  ..image = image
  ..bounds = _rect(0, 0, 200, 30);

VTree _treeWithMenu(VImage image) => VTree()
  ..id = 1
  ..style = SWT.SINGLE
  ..enabled = true
  ..items = [
    VTreeItem()
      ..id = 10
      ..text = 'Node 0',
  ]
  ..menu = (VMenu()
    ..id = 100
    ..style = SWT.POP_UP
    ..enabled = true
    ..items = [
      VMenuItem()
        ..id = 101
        ..style = SWT.PUSH
        ..enabled = true
        ..text = 'Open'
        ..image = image,
    ])
  ..bounds = _rect(0, 0, 400, 200);

VCanvas _canvasWithCaret(VImage image) => VCanvas()
  ..swt = 'Canvas'
  ..id = 20
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..bounds = _rect(0, 0, 200, 100)
  ..caret = (VCaret()
    ..swt = 'Caret'
    ..id = 21
    ..style = SWT.NONE
    ..bounds = _rect(30, 12, 16, 16)
    ..image = image
    ..visible = true
    ..focused = true
    ..blinkRate = 500);

void main() {
  setUp(ImageUtils.clearCache);

  testWidgets('an ExpandItem draws a GC-rendered image at its own size', (tester) async {
    final image = _gcRendered(61, 20, 12);
    final render = await _register(tester, image);

    await _pump(tester, ExpandBarSwt(value: _bar(image)));

    expect(_shown(tester)?.isCloneOf(render), isTrue, reason: 'the header draws the GC render');
    expect(tester.getSize(find.byType(RawImage)), const Size(20, 12));
  });

  testWidgets('an ExpandItem lays a GC render out at the image\'s size at a zoom of 200',
      (tester) async {
    final image = _gcRendered(62, 20, 12, zoom: 200);
    await _register(tester, image);

    await _pump(tester, ExpandBarSwt(value: _bar(image)));

    expect(tester.getSize(find.byType(RawImage)), const Size(20, 12));
  });

  testWidgets('a CLabel draws a GC-rendered image at its own size', (tester) async {
    final image = _gcRendered(63, 20, 12);
    final render = await _register(tester, image);

    await _pump(tester, CLabelSwt(value: _clabel(image)));

    expect(_shown(tester)?.isCloneOf(render), isTrue, reason: 'the CLabel draws the GC render');
    expect(tester.getSize(find.byType(RawImage)), const Size(20, 12));
  });

  testWidgets('a CLabel lays a GC render out at the image\'s size at a zoom of 200',
      (tester) async {
    final image = _gcRendered(64, 20, 12, zoom: 200);
    await _register(tester, image);

    await _pump(tester, CLabelSwt(value: _clabel(image)));

    expect(tester.getSize(find.byType(RawImage)), const Size(20, 12));
  });

  testWidgets('a MenuItem draws a GC-rendered image', (tester) async {
    final image = _gcRendered(65, 16, 16);
    final render = await _register(tester, image);

    await _pump(tester, TreeSwt<VTree>(value: _treeWithMenu(image)));
    await tester.tap(find.text('Node 0'), buttons: kSecondaryButton);
    await tester.pump();
    await tester.pump();
    await ackMenuShown(tester, 100);
    await tester.pump();

    expect(find.text('Open'), findsOneWidget);
    expect(_shown(tester)?.isCloneOf(render), isTrue, reason: 'the menu item draws the GC render');
  });

  testWidgets('a Caret draws a GC-rendered image over its bounds', (tester) async {
    final image = _gcRendered(66, 16, 16);
    final render = await _register(tester, image);

    await _pump(tester, CanvasSwt<VCanvas>(value: _canvasWithCaret(image)),
        size: const Size(200, 100));

    expect(_shown(tester)?.isCloneOf(render), isTrue, reason: 'the caret draws the GC render');
    expect(tester.getSize(find.byType(RawImage)), const Size(16, 16));
  });
}
