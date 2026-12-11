// The main toolbar places each contribution at the bounds it holds. A contribution laid out after
// the bar was built changes only its own bounds, so the bar has to move it then, not at its own next
// change.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/custom/toolbar_composite.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/control.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/widgets.dart' show WireKey;

import 'delivery/support/deliver.dart';

VRectangle _rect(int x, int y, int width, int height) => VRectangle()
  ..x = x
  ..y = y
  ..width = width
  ..height = height;

VComposite _contribution(int id, VRectangle bounds, {int seq = 10}) => VComposite()
  ..id = id
  ..style = SWT.NONE
  ..seq = seq
  ..enabled = true
  ..visible = true
  ..bounds = bounds;

Finder _placed(int id) => find.byWidgetPredicate((w) => w is CompositeSwt && w.value.id == id);

void main() {
  testWidgets('a contribution whose bounds change on their own moves to them', (tester) async {
    freshClient();
    final bar = VComposite()
      ..id = 700
      ..swt = 'MainToolbar'
      ..style = SWT.NONE
      ..seq = 10
      ..enabled = true
      ..visible = true
      ..bounds = _rect(0, 0, 600, 40)
      ..children = <VControl>[
        _contribution(701, _rect(0, 6, 100, 28)),
        _contribution(702, _rect(300, 6, 100, 28)),
      ];
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 600, height: 40, child: ToolbarComposite(value: bar, useBoundsLayout: true)),
      ),
    ));
    await tester.pumpAndSettle();
    final origin = tester.getTopLeft(find.byType(ToolbarComposite).first).dx;
    expect(tester.getRect(_placed(702)).left - origin, 300);

    await deliverChange(
      _contribution(702, _rect(120, 6, 100, 28), seq: 11),
      keys: [WireKey.k_Control_bounds],
      base: 10,
    );
    await tester.pumpAndSettle();

    expect(tester.getRect(_placed(702)).left - origin, 120);
  });
}
