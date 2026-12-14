// A workbench's part stacks are a MainComposite's panels. Each is drawn at the bounds Java gives it,
// which leave the gap around it out. Fitting it into a smaller slot instead would scale its content by
// a factor that changes with the size, and draw its text, icons and lines between pixels, differently
// at each step of a sash drag.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/custom/main_composite.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/tree.dart';
import 'package:swtflutter/src/gen/treeitem.dart';

VRectangle _rect(int x, int y, int width, int height) => VRectangle()
  ..x = x
  ..y = y
  ..width = width
  ..height = height;

VComposite _area(int width) => VComposite()
  ..swt = 'MainComposite'
  ..id = 1
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..bounds = _rect(0, 0, 700, 400)
  ..children = [
    VTree()
      ..swt = 'Tree'
      ..id = 2
      ..style = SWT.SINGLE
      ..enabled = true
      ..visible = true
      ..bounds = _rect(3, 3, width, 300)
      ..items = [
        VTreeItem()
          ..id = 3
          ..text = 'Binaries',
      ],
  ];

Future<void> _mount(WidgetTester tester, int width) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 700, height: 400, child: MainComposite(value: _area(width))),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  for (final width in [393, 401, 408]) {
    testWidgets('a panel $width wide draws its content unscaled, on whole pixels', (tester) async {
      await _mount(tester, width);

      expect(tester.getRect(find.byWidgetPredicate((w) => w is TreeSwt)),
          Rect.fromLTWH(3, 3, width.toDouble(), 300));
      final text = find.text('Binaries');
      final matrix = tester.renderObject(text).getTransformTo(null);
      expect([matrix.entry(0, 0), matrix.entry(1, 1)], [1, 1], reason: 'the scale the text is drawn at');
      expect(matrix.entry(0, 3), matrix.entry(0, 3).roundToDouble(), reason: 'the x its text starts at');
    });
  }
}
