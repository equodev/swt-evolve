// A toggle draws as a push button does and stays pressed while on: the theme's toggled-on fill and
// outline. Off, it is the push button's tile; a push button never takes the toggled-on outline, and a
// disabled toggle that is on keeps a faded outline, told apart from one that is off.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/button.dart';
import 'package:swtflutter/src/gen/event.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/utils/quiet_animations.dart';
import 'package:swtflutter/src/theme/theme_extensions/button_theme_extension.dart';

class _QuietButtonSwt extends ButtonSwt<VButton> {
  const _QuietButtonSwt({required super.value});

  @override
  void sendEvent(VButton val, int channel, VEvent? payload) {}
}

typedef _Look = ({Color fill, Color border, ButtonThemeExtension theme});

var _nextId = 1;

/// A fresh button each time: a widget of the same id would keep the state the last one left.
Future<_Look> _look(WidgetTester tester, {required int style, required bool selection, bool enabled = true}) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: _QuietButtonSwt(
        value: VButton()
          ..id = _nextId++
          ..style = style
          ..enabled = enabled
          ..visible = true
          ..selection = selection
          ..text = 'B'
          ..bounds = (VRectangle()
            ..x = 0
            ..y = 0
            ..width = 60
            ..height = 26),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  final fill = tester.widget(find.byWidgetPredicate((w) => w.runtimeType.toString() == '_ShapeFill'));
  final surface = tester.widget<QuietAnimatedContainer>(find.byType(QuietAnimatedContainer));
  final border = ((surface.decoration! as BoxDecoration).border! as Border).top.color;
  final theme = Theme.of(tester.element(find.byType(QuietAnimatedContainer))).extension<ButtonThemeExtension>()!;
  return (fill: (fill as dynamic).color as Color, border: border, theme: theme);
}

void main() {
  testWidgets('a toggle that is on stays pressed in the theme\'s toggled-on fill and outline', (tester) async {
    final on = await _look(tester, style: SWT.TOGGLE, selection: true);
    expect(on.fill, on.theme.toggleButtonOnColor);
    expect(on.border, on.theme.toggleButtonOnBorderColor);
  });

  testWidgets('a toggle that is off is the push button\'s tile', (tester) async {
    final off = await _look(tester, style: SWT.TOGGLE, selection: false);
    final push = await _look(tester, style: SWT.PUSH, selection: false);
    expect(off.fill, push.fill);
    expect(off.border, push.border);
    expect(off.border, isNot(off.theme.toggleButtonOnBorderColor));
  });

  testWidgets('a push button held selected never takes the toggled-on outline', (tester) async {
    final push = await _look(tester, style: SWT.PUSH, selection: true);
    expect(push.border, isNot(push.theme.toggleButtonOnBorderColor));
    expect(push.fill, isNot(push.theme.toggleButtonOnColor));
  });

  testWidgets('a disabled toggle that is on keeps a faded outline, unlike one that is off', (tester) async {
    final on = await _look(tester, style: SWT.TOGGLE, selection: true, enabled: false);
    final off = await _look(tester, style: SWT.TOGGLE, selection: false, enabled: false);
    expect(on.border, isNot(off.border));
    expect(on.border.a, lessThan(on.theme.toggleButtonOnBorderColor.a));
  });
}
