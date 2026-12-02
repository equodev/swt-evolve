// A row shown again by an expand shows its last owner-draw painting until Java paints it anew.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/v_registry.dart';
import 'package:swtflutter/src/comm/widget_key.dart';
import 'package:swtflutter/src/gen/event.dart';
import 'package:swtflutter/src/gen/gc.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/imagedata.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/tree.dart';
import 'package:swtflutter/src/gen/treeitem.dart';
import 'package:swtflutter/src/gen/widgets.dart' show WireType;
import 'package:swtflutter/src/impl/gcdrawer_evolve.dart';
import 'package:swtflutter/src/impl/owner_draw_overlay.dart';

import 'package:swtflutter/testing/deliver.dart';
import 'support/gc_frames.dart';

/// 16x16, opaque #333333.
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAGUlEQVR42mMwNjb+TwlmGDVg1IBRA4aLAQDChZgQoP+T9QAAAABJRU5ErkJggg==';

class _Tree extends TreeSwt<VTree> {
  const _Tree({required super.value});

  @override
  void sendTreeExpand(VTree val, VEvent? payload) {}

  @override
  void sendTreeCollapse(VTree val, VEvent? payload) {}
}

VTree _tree({bool paintsIcon = false}) => VTree()
  ..id = 1
  ..style = SWT.SINGLE
  ..enabled = true
  ..items = [
    VTreeItem()
      ..id = 10
      ..text = 'project'
      ..expanded = true
      ..items = [
        VTreeItem()
          ..id = 11
          ..text = 'src'
          ..paintedTexts = [0]
          ..paintedImages = paintsIcon ? [0] : null,
      ],
  ]
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 400
    ..height = 200);

Future<void> _mount(WidgetTester tester, {bool paintsIcon = false}) => tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: SizedBox(width: 400, height: 200, child: _Tree(value: _tree(paintsIcon: paintsIcon))),
    ));

Color? _childTextColor(WidgetTester tester) => tester.widget<Text>(find.text('src')).style?.color;

Finder _shownOverlay() =>
    find.descendant(of: find.byType(OwnerDrawnRowOverlay), matching: find.byType(IgnorePointer));

List<Shape> _rowPaintOps(WidgetTester tester) =>
    ((tester.state(find.descendant(of: find.byType(OwnerDrawnRowOverlay), matching: find.byType(GCSwt<VGC>)))
                as dynamic)
            .paintOps as List)
        .cast<Shape>();

Future<void> _collapse(WidgetTester tester) async {
  await tester.tapAt(tester.getRect(find.byIcon(Icons.keyboard_arrow_down)).center);
  await tester.pumpAndSettle();
  expect(find.text('src'), findsNothing);
}

Future<void> _expand(WidgetTester tester) async {
  await tester.tapAt(tester.getRect(find.byIcon(Icons.keyboard_arrow_right)).center);
  await tester.pump();
}

Future<void> _mountPaintedAndCollapse(WidgetTester tester) async {
  await paintRow(11);
  await _mount(tester);
  await tester.pumpAndSettle();
  expect(_childTextColor(tester), Colors.transparent, reason: 'the overlay draws the row\'s text');
  await _collapse(tester);
}

/// Paints row 11's icon while the row is mounted, as Java does once its overlay reports listening.
Future<void> _paintIcon(WidgetTester tester) async {
  await tester.runAsync(() async {
    final icon = heldImage(VImage()..imageData = (VImageData()..data = base64Decode(_png)));
    receive('GC/11/b', GcFrame().whole(VGC.empty()).opNamed('drawImageImageintint', [icon, 2, 2]).bytes);
    await deliverFrame('GC/11/gcDispose', {'fullRepaint': true});
    for (var i = 0; i < 50; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
  });
  await tester.pumpAndSettle();
}

ImageShape _icon(List<Shape> shapes) => shapes.whereType<ImageShape>().single;

void main() {
  testWidgets('a row shown again by an expand shows its painting from its first frame', (tester) async {
    await _mountPaintedAndCollapse(tester);

    await _expand(tester);

    expect(_childTextColor(tester), Colors.transparent,
        reason: 'Java sends no new painting for the row, so its own text would show until it '
            'answers the overlay reporting listening');
    expect(_shownOverlay(), findsOneWidget, reason: 'the row\'s last painting shows meanwhile');
    expect(_rowPaintOps(tester), isNotEmpty);
  });

  testWidgets('a row\'s painted icon survives its overlay being let go of and shows again',
      (tester) async {
    await _mount(tester, paintsIcon: true);
    await tester.pumpAndSettle();
    await _paintIcon(tester);
    final painted = _icon(_rowPaintOps(tester)).image!;

    await _collapse(tester);
    expect(painted.debugDisposed, isFalse, reason: 'the kept painting owns the icon now');

    await _expand(tester);
    final shown = _icon(_rowPaintOps(tester));
    expect(identical(shown.image, painted), isTrue);
    expect(painted.debugDisposed, isFalse);

    await _collapse(tester);
    VRegistry.instance.evictAt(WidgetKey.of(WireType.treeItem, 11));
    expect(painted.debugDisposed, isTrue, reason: 'forgetting the row frees the icon it kept');
  });

  testWidgets('a row Java disposed while hidden keeps no painting for an item that takes its id',
      (tester) async {
    await _mountPaintedAndCollapse(tester);

    VRegistry.instance.evictAt(WidgetKey.of(WireType.treeItem, 11));
    await _expand(tester);

    expect(_childTextColor(tester), isNot(Colors.transparent));
    expect(_shownOverlay(), findsNothing);
  });

  testWidgets('a row Java disposed while shown keeps no painting once its overlay is let go of',
      (tester) async {
    await paintRow(11);
    await _mount(tester);
    await tester.pumpAndSettle();

    VRegistry.instance.evictAt(WidgetKey.of(WireType.treeItem, 11));
    await _collapse(tester);

    expect(OwnerDrawnRowOverlay.isShown(11), isFalse,
        reason: 'the row is gone: nothing would forget a painting kept for it');
  });
}
