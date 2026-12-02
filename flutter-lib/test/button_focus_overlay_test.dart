// SWT gives a clicked button the focus. Its tile shows hover in its own colours and its focus as the
// button's own ring: no Material focus or hover shade may cover the tile, which made a toggle just
// switched off look disabled beside its neighbours.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/button.dart';
import 'package:swtflutter/src/gen/event.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';

class _QuietButtonSwt extends ButtonSwt<VButton> {
  const _QuietButtonSwt({required super.value});

  @override
  void sendEvent(VButton val, int channel, VEvent? payload) {}
}

VButton _button(int id, int style) => VButton()
  ..id = id
  ..style = style
  ..enabled = true
  ..visible = true
  ..text = 'B$id'
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 60
    ..height = 26);

void main() {
  for (final (name, style) in [('toggle', SWT.TOGGLE), ('push button', SWT.PUSH)]) {
    testWidgets('a $name clicked on and off paints no focus or hover shade over its tile', (tester) async {
      await tester.pumpWidget(EvolveApp(
        theme: ThemeMode.light,
        contentWidget: Align(
          alignment: Alignment.topLeft,
          child: _QuietButtonSwt(value: _button(1, style)),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('B1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('B1'));
      await tester.pumpAndSettle();

      // SWT gives a clicked button the focus: Java's focus request lands on its node.
      final ink = tester.widget<InkWell>(find.byType(InkWell));
      ink.focusNode!.requestFocus();
      await tester.pumpAndSettle();
      expect(ink.focusNode!.hasFocus, isTrue, reason: 'sanity: the button holds the focus');
      expect(ink.focusColor?.a, 0, reason: 'no Material focus shade');
      expect(ink.hoverColor?.a, 0, reason: 'no Material hover shade');
    });
  }
}
