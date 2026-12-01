// The scaling control's percentage field draws its box only while the pointer is over it or while it
// is being edited; at rest the number and % show alone. The box never moves or resizes between those
// states.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/custom/scaling_control.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/theme/theme_settings/scaling_scale_theme_settings.dart';

Finder _fieldBox() => find
    .descendant(of: find.byType(ScalingScaleControl), matching: find.byType(DecoratedBox))
    .first;

Border _border(WidgetTester tester) {
  final box = tester.widget<DecoratedBox>(_fieldBox());
  return (box.decoration as BoxDecoration).border! as Border;
}

bool _outlineVisible(Border border) {
  final sides = [border.top, border.right, border.bottom, border.left];
  return sides.every((s) => s.style != BorderStyle.none && s.width > 0 && s.color.a > 0);
}

void main() {
  tearDown(() => setAppScaleOverride(null));

  testWidgets('the field box shows only on hover or focus, at one size', (tester) async {
    setAppScaleOverride(1.0);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: [getScalingScaleLightTheme(colorScheme: const ColorScheme.light())],
        ),
        home: const Scaffold(
          body: Center(child: ScalingScaleControl()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(_outlineVisible(_border(tester)), isFalse, reason: 'at rest');
    final restRect = tester.getRect(_fieldBox());

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(_fieldBox()));
    await tester.pumpAndSettle();

    expect(_outlineVisible(_border(tester)), isTrue, reason: 'hovered');
    expect(tester.getRect(_fieldBox()), restRect, reason: 'hovered');

    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(_outlineVisible(_border(tester)), isFalse, reason: 'after the pointer left');

    await tester.tap(find.byType(TextField));
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.focusNode!.hasFocus, isTrue);
    expect(_outlineVisible(_border(tester)), isTrue, reason: 'focused');
    expect(tester.getRect(_fieldBox()), restRect, reason: 'focused');
  });
}
