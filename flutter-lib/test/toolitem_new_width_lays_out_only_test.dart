// A sash drag offers every tool item of a resized view a new width at each step. The button an item
// builds depends on that width only through whether it is bounded and, for a drop-down item, the
// size of its arrow when it is very narrow: any other new width lays the item out again without
// building its button again.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/toolitem.dart';

VToolItem _item(int style) => VToolItem()
  ..id = 7
  ..style = style
  ..enabled = true
  ..text = 'Run';

Future<ValueNotifier<double>> _mount(WidgetTester tester, VToolItem item) async {
  final width = ValueNotifier<double>(160);
  // One widget for the item, as its toolbar keeps it while it only lays the row out again.
  final toolItem = ToolItemSwt(value: item);
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: ValueListenableBuilder<double>(
        valueListenable: width,
        builder: (_, w, __) => ConstrainedBox(
          constraints: BoxConstraints(maxWidth: w, maxHeight: 40),
          child: toolItem,
        ),
      ),
    ),
  ));
  await tester.pump();
  return width;
}

void main() {
  testWidgets('a push item offered a new width keeps the button it built', (tester) async {
    final width = await _mount(tester, _item(SWT.PUSH));
    final built = tester.widget<InkWell>(find.byType(InkWell));

    for (final w in [150.0, 120.0, 90.0, 170.0]) {
      width.value = w;
      await tester.pump();
      expect(identical(tester.widget<InkWell>(find.byType(InkWell)), built), isTrue,
          reason: 'offered $w wide, the item is laid out again, not built again');
      expect(tester.getSize(find.byType(ToolItemSwt)).width, lessThanOrEqualTo(w),
          reason: 'the width it is offered still caps it');
    }
  });

  testWidgets('a drop-down item narrowed past its arrow builds the smaller arrow', (tester) async {
    final width = await _mount(tester, _item(SWT.DROP_DOWN));
    double arrow() => tester.widget<Icon>(find.byIcon(Icons.arrow_drop_down)).size!;
    final full = arrow();
    final built = tester.widget<InkWell>(find.byType(InkWell).first);

    width.value = 140;
    await tester.pump();
    expect(identical(tester.widget<InkWell>(find.byType(InkWell).first), built), isTrue);
    expect(arrow(), full);

    width.value = 40;
    await tester.pump();
    expect(arrow(), lessThan(full), reason: 'a narrow item draws its arrow smaller, as before');
  });
}
