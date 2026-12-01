// A ScrolledComposite resized at every step of a sash drag learns its viewport's new size only to
// fill it: its scroll views and scrollbars are laid out again, not built again, and its content
// still fills the new viewport. An axis that starts or stops filling builds them again.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/scrolledcomposite.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/utils/at_least.dart';

VRectangle _rect(int x, int y, int w, int h) => VRectangle()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

VScrolledComposite _sc() => VScrolledComposite()
  ..id = 1
  ..style = SWT.H_SCROLL | SWT.V_SCROLL
  ..enabled = true
  ..expandHorizontal = true
  ..expandVertical = true
  // Wider than the viewport: that axis scrolls. Not as tall: that one fills.
  ..minWidth = 200
  ..minHeight = 90
  ..bounds = _rect(0, 0, 100, 100)
  ..content = (VComposite()
    ..id = 2
    ..style = SWT.NONE
    ..enabled = true
    ..bounds = _rect(0, 0, 200, 90)
    ..children = [
      VComposite()
        ..id = 3
        ..style = SWT.NONE
        ..enabled = true
        ..bounds = _rect(0, 10, 50, 30),
    ]);

Future<ValueNotifier<Size>> _mount(WidgetTester tester) async {
  final size = ValueNotifier(const Size(100, 100));
  // One widget for the ScrolledComposite, as its parent keeps it while only laying it out again.
  final sc = ScrolledCompositeSwt<VScrolledComposite>(value: _sc());
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: ValueListenableBuilder<Size>(
        valueListenable: size,
        builder: (_, s, __) => SizedBox(width: s.width, height: s.height, child: sc),
      ),
    ),
  ));
  await tester.pump();
  return size;
}

void main() {
  testWidgets('a resized ScrolledComposite keeps its scroll views and fills the new viewport', (tester) async {
    final size = await _mount(tester);
    final views = tester.widgetList<SingleChildScrollView>(find.byType(SingleChildScrollView)).toList();
    expect(views, isNotEmpty);

    size.value = const Size(120, 140);
    await tester.pump();

    final now = tester.widgetList<SingleChildScrollView>(find.byType(SingleChildScrollView)).toList();
    for (var i = 0; i < views.length; i++) {
      expect(identical(now[i], views[i]), isTrue, reason: 'laid out again, not built again');
    }
    expect(tester.getSize(find.byType(AtLeast)).height, greaterThanOrEqualTo(140),
        reason: 'the content fills the taller viewport');
  });

  testWidgets('an axis that stops filling builds the scroll views again', (tester) async {
    final size = await _mount(tester);
    final views = tester.widgetList<SingleChildScrollView>(find.byType(SingleChildScrollView)).toList();

    // Shorter than the content's minimum height: that axis scrolls instead of filling.
    size.value = const Size(100, 80);
    await tester.pump();

    final now = tester.widgetList<SingleChildScrollView>(find.byType(SingleChildScrollView)).toList();
    expect(identical(now.first, views.first), isFalse);
    expect(find.byType(AtLeast), findsNothing, reason: 'no axis fills');
  });
}
