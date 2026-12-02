// A Slider hovers and drags as every scroll bar Evolve draws: the thumb takes the theme's hover
// colour, and no track shows.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/slider.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/slider_evolve.dart';
import 'package:swtflutter/src/impl/utils/scroll_bar_painter.dart';
import 'package:swtflutter/src/theme/theme_extensions/scrolledcomposite_theme_extension.dart';

VSlider _slider({bool enabled = true}) => VSlider()
  ..id = 1
  ..style = SWT.HORIZONTAL
  ..enabled = enabled
  ..visible = true
  ..minimum = 0
  ..maximum = 100
  ..selection = 0
  ..thumb = 20
  ..increment = 1
  ..pageIncrement = 20
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 200
    ..height = 16);

Future<void> _pump(WidgetTester tester, {bool enabled = true}) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 200,
        height: 16,
        child: SliderSwt(value: _slider(enabled: enabled)),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

ScrollBarPainter _painter(WidgetTester tester) => tester
    .widget<CustomPaint>(find.descendant(
        of: find.byType(SliderScrollBar), matching: find.byType(CustomPaint)))
    .painter! as ScrollBarPainter;

ScrolledCompositeThemeExtension _theme(WidgetTester tester) => Theme.of(
        tester.element(find.byType(SliderScrollBar)))
    .extension<ScrolledCompositeThemeExtension>()!;

/// The thumb colour the bar paints now.
Color _thumb(WidgetTester tester) {
  final p = _painter(tester);
  return (p.active?.value ?? false) ? p.activeThumbColor! : p.thumbColor;
}

void main() {
  testWidgets('hover takes the scroll bars\' hover colour and exit restores it', (tester) async {
    await _pump(tester);
    final theme = _theme(tester);
    expect(_thumb(tester), scrollBarThumbColor(theme, active: false, enabled: true));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.byType(SliderScrollBar)));
    await tester.pump();
    expect(_thumb(tester), scrollBarThumbColor(theme, active: true, enabled: true));
    expect(_painter(tester).trackColor.alpha, 0, reason: 'no track shows on hover');

    await mouse.moveTo(const Offset(400, 300));
    await tester.pump();
    expect(_thumb(tester), scrollBarThumbColor(theme, active: false, enabled: true));
    await mouse.removePointer();
  });

  testWidgets('a dragged thumb keeps the hover colour, off the bar too, and no track shows',
      (tester) async {
    await _pump(tester);
    final theme = _theme(tester);
    final drag = await tester.startGesture(tester.getTopLeft(find.byType(SliderScrollBar)) +
        const Offset(20, 8));
    await drag.moveBy(const Offset(30, 0));
    await drag.moveBy(const Offset(0, 200));
    await tester.pump();
    expect(_thumb(tester), scrollBarThumbColor(theme, active: true, enabled: true));
    expect(_painter(tester).trackColor.alpha, 0);
    await drag.up();
    await tester.pump(const Duration(seconds: 1));
    expect(_thumb(tester), scrollBarThumbColor(theme, active: false, enabled: true));
  });

  testWidgets('a disabled bar keeps the scroll bars\' rest colour on hover', (tester) async {
    await _pump(tester, enabled: false);
    final theme = _theme(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.byType(SliderScrollBar)));
    await tester.pump();
    expect(_thumb(tester), scrollBarThumbColor(theme, active: false, enabled: false));
    expect(_thumb(tester), theme.scrollbarThumbColor);
    await mouse.removePointer();
  });
}
