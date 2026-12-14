// A Tree keeps its rows a share of its width from its edges. At most widths that share is a fraction
// of a pixel, and rows laid out from it put every icon, text and highlight between pixels: a resize
// then draws them differently at each step. The gap is rounded up to whole pixels, as Java rounds
// it for the cells it places (TreeSizes.getEdgeGap).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/tree.dart';
import 'package:swtflutter/src/gen/treeitem.dart';

VTree _tree(int width) => VTree()
  ..id = 1
  ..style = SWT.SINGLE
  ..enabled = true
  ..items = [
    VTreeItem()
      ..id = 11
      ..text = 'Binaries',
  ]
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = width
    ..height = 200);

Future<void> _mount(WidgetTester tester, int width) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width.toDouble(), height: 200, child: TreeSwt<VTree>(value: _tree(width))),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  // 0.0275 of the width: 8.525 at 310, 8.8 at 320, 9.075 at 330.
  for (final width in [310, 320, 330]) {
    testWidgets('a row\'s text starts on a whole pixel in a Tree $width wide', (tester) async {
      await _mount(tester, width);

      final left = tester.getTopLeft(find.text('Binaries')).dx;
      expect(left, left.roundToDouble(), reason: 'the row\'s text starts at x $left');
    });
  }
}
