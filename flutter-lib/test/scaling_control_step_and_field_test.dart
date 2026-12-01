// The toolbar's scaling control sets the app's scale in exact steps: - and + move it to the
// previous or next multiple of 5 %, and the percentage between them is a field whose typed value
// applies on submit or focus loss, clamped to the theme's range. Typing 100 is the reset.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/custom/scaling_control.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/theme/theme_settings/scaling_scale_theme_settings.dart';

Future<void> _pumpControl(WidgetTester tester, {required double scale, double? fieldWidth}) async {
  setAppScaleOverride(scale);
  addTearDown(() => setAppScaleOverride(null));
  final ext = getScalingScaleLightTheme(colorScheme: const ColorScheme.light());
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(
      extensions: [fieldWidth == null ? ext : ext.copyWith(fieldWidth: fieldWidth)],
    ),
    home: const Scaffold(body: Center(child: ScalingScaleControl())),
  ));
  await tester.pumpAndSettle();
}

int _scalePercent() => (appScaleNotifier.value * 100).round();

Finder get _field => find.descendant(
    of: find.byType(ScalingScaleControl), matching: find.byType(TextField));

/// The percentage the field shows, without any '%' it carries.
String _fieldValue(WidgetTester tester) =>
    tester.widget<TextField>(_field).controller!.text.replaceAll('%', '').trim();

Future<void> _tapStep(WidgetTester tester, IconData icon) async {
  await tester.tap(find.descendant(of: find.byType(ScalingScaleControl), matching: find.byIcon(icon)));
  await tester.pumpAndSettle();
}

Future<void> _typeAndSubmit(WidgetTester tester, String text) async {
  await tester.enterText(_field, text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the control is a - button, a percentage field and a + button, no slider',
      (tester) async {
    await _pumpControl(tester, scale: 1.0);

    expect(find.byType(Slider), findsNothing);
    expect(find.byIcon(Icons.remove), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(_field, findsOneWidget);
    expect(_fieldValue(tester), '100');
  });

  testWidgets('+ and - from a scale off the 5 % grid snap to the next or previous multiple',
      (tester) async {
    await _pumpControl(tester, scale: 1.12);

    await _tapStep(tester, Icons.add);
    expect(_scalePercent(), 115);
    expect(appScaleNotifier.value, closeTo(1.15, 1e-9));
    expect(_fieldValue(tester), '115');

    setAppScaleOverride(1.12);
    await tester.pumpAndSettle();
    await _tapStep(tester, Icons.remove);
    expect(_scalePercent(), 110);
    expect(appScaleNotifier.value, closeTo(1.10, 1e-9));
    expect(_fieldValue(tester), '110');
  });

  testWidgets('+ and - from a multiple of 5 % move by 5 %', (tester) async {
    await _pumpControl(tester, scale: 1.25);

    await _tapStep(tester, Icons.add);
    expect(_scalePercent(), 130);
    await _tapStep(tester, Icons.remove);
    await _tapStep(tester, Icons.remove);
    expect(_scalePercent(), 120);
    expect(_fieldValue(tester), '120');
  });

  testWidgets('+ and - stop at the ends of the range', (tester) async {
    await _pumpControl(tester, scale: 2.0);
    await _tapStep(tester, Icons.add);
    expect(_scalePercent(), 200);

    setAppScaleOverride(0.5);
    await tester.pumpAndSettle();
    await _tapStep(tester, Icons.remove);
    expect(_scalePercent(), 50);
  });

  testWidgets('a typed value applies on submit', (tester) async {
    await _pumpControl(tester, scale: 1.0);

    await _typeAndSubmit(tester, '125');

    expect(appScaleNotifier.value, closeTo(1.25, 1e-9));
    expect(_fieldValue(tester), '125');
  });

  testWidgets('a typed value applies on focus loss', (tester) async {
    await _pumpControl(tester, scale: 1.0);

    await tester.enterText(_field, '130');
    await tester.pump();
    expect(_scalePercent(), 100, reason: 'nothing applies while the user is still typing');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    expect(appScaleNotifier.value, closeTo(1.30, 1e-9));
    expect(_fieldValue(tester), '130');
  });

  testWidgets('a typed value out of range clamps to 50-200 %', (tester) async {
    await _pumpControl(tester, scale: 1.0);

    await _typeAndSubmit(tester, '300');
    expect(_scalePercent(), 200);
    expect(_fieldValue(tester), '200');

    await _typeAndSubmit(tester, '10');
    expect(_scalePercent(), 50);
    expect(_fieldValue(tester), '50');
  });

  testWidgets('non-numeric input reverts to the previous value', (tester) async {
    await _pumpControl(tester, scale: 1.25);

    await _typeAndSubmit(tester, 'abc');

    expect(_scalePercent(), 125);
    expect(_fieldValue(tester), '125');
  });

  testWidgets('typing 100 resets the scale', (tester) async {
    await _pumpControl(tester, scale: 1.5);

    await _typeAndSubmit(tester, '100');

    expect(appScaleNotifier.value, 1.0);
    expect(_fieldValue(tester), '100');
  });

  testWidgets('the field follows a scale set elsewhere', (tester) async {
    await _pumpControl(tester, scale: 1.0);

    setAppScaleOverride(1.75);
    await tester.pumpAndSettle();

    expect(_fieldValue(tester), '175');
  });

  testWidgets('a focused field that was not edited follows a scale set elsewhere and keeps it',
      (tester) async {
    await _pumpControl(tester, scale: 1.0);

    await tester.tap(_field);
    await tester.pumpAndSettle();
    setAppScaleOverride(1.75);
    await tester.pumpAndSettle();
    expect(_fieldValue(tester), '175');

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(_scalePercent(), 175, reason: 'focus loss must not re-apply text the user did not type');
    expect(_fieldValue(tester), '175');
  });

  // The test font draws every glyph as wide as the font size, so '100%' needs a wider field than
  // the theme's to fit.
  const wideField = 80.0;
  for (final typed in [null, '137', '5']) {
    testWidgets('the % sits right after the number, centred in the field (${typed ?? 'at rest'})',
        (tester) async {
      await _pumpControl(tester, scale: 1.0, fieldWidth: wideField);
      if (typed != null) {
        await tester.enterText(_field, typed);
        await tester.pumpAndSettle();
      }

      final editable = tester.state<EditableTextState>(
          find.descendant(of: _field, matching: find.byType(EditableText))).renderEditable;
      final text = editable.text!.toPlainText();
      final numberLeft = editable
          .localToGlobal(editable.getLocalRectForCaret(const TextPosition(offset: 0)).topLeft)
          .dx;
      final numberRight = editable
          .localToGlobal(editable.getLocalRectForCaret(TextPosition(offset: text.length)).topLeft)
          .dx;
      final percent = tester.getRect(
          find.descendant(of: find.byType(ScalingScaleControl), matching: find.text('%')));
      final box = tester.getRect(find
          .ancestor(
              of: _field,
              matching: find.byWidgetPredicate((w) => w is SizedBox && w.width == wideField))
          .first);

      // The gap is at most the caret's margin after the last character.
      expect(percent.left - numberRight, inInclusiveRange(0, 4),
          reason: 'the % follows the number with no gap');
      expect((numberLeft + percent.right) / 2, closeTo(box.center.dx, 1.5),
          reason: 'number and % are centred together in the field');
    });
  }
}
