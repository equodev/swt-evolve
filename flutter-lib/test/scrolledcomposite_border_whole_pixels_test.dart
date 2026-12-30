import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/scrolledcomposite.dart';
import 'package:swtflutter/src/gen/swt.dart';

VRectangle _rect(int x, int y, int w, int h) => VRectangle()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

/// The application places the content in whole pixels: off by a fraction, every fill in it has
/// blended edges, which cover half of a line drawn right beside it.
void main() {
  for (final border in [SWT.NONE, SWT.BORDER]) {
    testWidgets(
        'the content of a ScrolledComposite ${border == SWT.BORDER ? 'with' : 'without'} a border '
        'starts at its corner', (tester) async {
      await tester.pumpWidget(EvolveApp(
        theme: ThemeMode.light,
        contentWidget: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            height: 150,
            child: ScrolledCompositeSwt<VScrolledComposite>(
              value: VScrolledComposite()
                ..id = 1
                ..style = SWT.H_SCROLL | SWT.V_SCROLL | border
                ..enabled = true
                ..bounds = _rect(0, 0, 200, 150)
                ..content = (VComposite()
                  ..id = 2
                  ..style = SWT.NONE
                  ..enabled = true
                  ..bounds = _rect(0, 0, 120, 90)
                  ..children = [
                    VComposite()
                      ..id = 3
                      ..style = SWT.NONE
                      ..enabled = true
                      ..bounds = _rect(8, 8, 60, 40),
                  ]),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      Offset cornerOf(int id) => tester.getTopLeft(
          find.byWidgetPredicate((w) => w is CompositeSwt && w.value.id == id));
      expect(cornerOf(2) - cornerOf(1), Offset.zero);
      expect(cornerOf(3) - cornerOf(1), const Offset(8, 8));
    });
  }

  testWidgets('content as large as a bordered ScrolledComposite has nothing to scroll',
      (tester) async {
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 200,
          height: 150,
          child: ScrolledCompositeSwt<VScrolledComposite>(
            value: VScrolledComposite()
              ..id = 4
              ..style = SWT.H_SCROLL | SWT.V_SCROLL | SWT.BORDER
              ..enabled = true
              ..expandHorizontal = true
              ..expandVertical = true
              ..minWidth = 100
              ..minHeight = 100
              ..bounds = _rect(0, 0, 200, 150)
              ..content = (VComposite()
                ..id = 5
                ..style = SWT.NONE
                ..enabled = true
                ..bounds = _rect(0, 0, 200, 150)
                ..children = [
                  VComposite()
                    ..id = 6
                    ..style = SWT.NONE
                    ..enabled = true
                    ..bounds = _rect(8, 8, 60, 40),
                ]),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final extents = tester
        .stateList<ScrollableState>(find.byType(Scrollable))
        .map((s) => s.position.maxScrollExtent);
    expect(extents, [0, 0]);
  });
}
