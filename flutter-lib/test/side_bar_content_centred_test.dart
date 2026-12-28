// A side trim bar without view rails is wider than a minimized stack's toolbar it holds: Java
// centers that toolbar across the bar, and the bar draws it at that x.

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/custom/toolbar_composite.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/imagedata.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/toolbar.dart';
import 'package:swtflutter/src/gen/toolitem.dart';

import 'delivery/support/deliver.dart';
import 'support/gc_frames.dart';

const int _barId = 5201;
const int _stackId = _barId + 1;
const int _itemId = _stackId + 2;
const double _barWidth = 30;
const int _stackX = 3;

VToolBar _toolBar() => VToolBar()
  ..id = _stackId + 1
  ..style = SWT.FLAT | SWT.VERTICAL
  ..enabled = true
  ..visible = true
  ..items = [
    VToolItem()
      ..id = _itemId
      ..style = SWT.PUSH
      ..enabled = true
      ..text = 'A'
      ..toolTipText = 'Restore',
  ]
  ..bounds = rectOf(0, 0, 23, 44);

/// A minimized stack's trim: a Composite holding its toolbar, as wide as the toolbar wants and
/// centered across the bar by Java.
VComposite _stack() => VComposite()
  ..id = _stackId
  ..swt = 'Composite'
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..children = [_toolBar()]
  ..bounds = rectOf(_stackX, 0, 23, 44);

/// A 16-point icon of [pixels] a side.
VImage _icon16({int pixels = 16}) {
  final image = img.Image(width: pixels, height: pixels, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(0, 0, 0, 255));
  return VImage()
    ..width = pixels
    ..height = pixels
    ..logicalWidth = pixels == 16 ? null : 16
    ..logicalHeight = pixels == 16 ? null : 16
    ..imageData = (VImageData()
      ..width = pixels
      ..height = pixels
      ..data = Uint8List.fromList(img.encodePng(image)));
}

VComposite _sideBar() => VComposite()
  ..id = _barId
  ..swt = 'SideBar'
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..children = [_stack()]
  ..bounds = rectOf(0, 0, _barWidth.toInt(), 400);

void main() {
  testWidgets('a side bar draws a minimized stack at the x Java centered it at', (tester) async {
    freshClient();
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: _barWidth, height: 400, child: SideBarComposite(value: _sideBar()))),
    ));
    await tester.pumpAndSettle();

    final bar = tester.getRect(find.byWidgetPredicate(
        (w) => w is SideBarComposite && w.value.id == _barId));
    final stack = tester.getRect(find.byWidgetPredicate(
        (w) => w is SideBarComposite && w.value.id == _stackId));
    expect(stack.left - bar.left, _stackX, reason: 'the stack is drawn where Java placed it');
  });

  testWidgets('a vertical wrapping toolbar centres its buttons across its width', (tester) async {
    await _pumpIconBar(tester, barX: 0);

    final toolBar = tester.getRect(find.byWidgetPredicate(
        (w) => w is ToolBarSwt && w.value.id == _stackId + 1));
    final icon = _iconRect(tester);
    expect(icon.width, 16, reason: 'the icon is drawn at its own size');
    expect(icon.center.dx, toolBar.center.dx, reason: 'centred in the toolbar Java measured');
  });

  for (final (side, barX, sign, pixels) in [
    ('left', 0, 1, 16),
    ('right', 900, -1, 16),
    ('left', 0, 1, 32),
  ]) {
    testWidgets('a $side side bar centres its $pixels px icons over the bar and the panel gap',
        (tester) async {
      await _pumpIconBar(tester, barX: barX, pixels: pixels);

      final bar = tester.getRect(find.byWidgetPredicate(
          (w) => w is SideBarComposite && w.value.id == _barId));
      final icon = _iconRect(tester);
      // 14.5: the centre of the 23 px toolbar Java placed at x 3; 1.5: half the 3 px panel gap.
      expect(icon.center.dx - bar.left, 14.5 + sign * 1.5,
          reason: 'moved half the panel gap toward the panels');
    });
  }
}

/// A side bar at [barX] whose minimized stack holds a vertical wrapping toolbar with one 16-point
/// icon, narrower than the toolbar.
Future<void> _pumpIconBar(WidgetTester tester, {required int barX, int pixels = 16}) async {
  freshClient();
  final bar = _sideBar()..bounds = rectOf(barX, 0, _barWidth.toInt(), 400);
  final toolBar = (bar.children!.single as VComposite).children!.single as VToolBar;
  toolBar.style = SWT.FLAT | SWT.VERTICAL | SWT.WRAP;
  toolBar.items!.single
    ..text = null
    ..image = _icon16(pixels: pixels);
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: _barWidth, height: 400, child: SideBarComposite(value: bar))),
  ));
  // The icon decodes on the real clock, which pumpAndSettle does not wait for.
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Rect _iconRect(WidgetTester tester) => tester.getRect(find.descendant(
    of: find.byWidgetPredicate((w) => w is ToolItemSwt && w.value.id == _itemId),
    matching: find.byType(FutureBuilder<Widget?>)));
