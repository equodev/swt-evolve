// Java focuses a Text and starts typing as soon as it hears the FocusIn, as an application typing
// into a dialog it just opened does. The keys only reach the field through the platform's text
// input, so by the time the FocusIn is sent that input must be connected to the field.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/event.dart';
import 'package:swtflutter/src/gen/point.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/text.dart';
import 'package:swtflutter/src/impl/focus_requests.dart';

import 'delivery/support/deliver.dart';

class _RecordingTextSwt extends TextSwt<VText> {
  const _RecordingTextSwt({required super.value, required this.onFocusIn});

  final VoidCallback onFocusIn;

  @override
  void sendFocusFocusIn(VText val, VEvent? payload) => onFocusIn();

  @override
  void sendFocusFocusOut(VText val, VEvent? payload) {}
}

VText _value() => VText()
  ..id = 7
  ..seq = 10
  ..style = SWT.SINGLE | SWT.BORDER
  ..enabled = true
  ..editable = true
  ..visible = true
  ..text = 'fPIE'
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 160
    ..height = 24);

/// Builds the Text and returns whether the text input was shown each time it reported FocusIn.
Future<List<bool>> _pumpText(WidgetTester tester, VText value) async {
  final inputAtFocusIn = <bool>[];
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: _RecordingTextSwt(
        value: value,
        onFocusIn: () => scheduleMicrotask(() => inputAtFocusIn.add(tester.testTextInput.isVisible)),
      ),
    ),
  ));
  return inputAtFocusIn;
}

void _expectTakesTyping(WidgetTester tester, List<bool> inputAtFocusIn, {required int base, required int extent}) {
  expect(inputAtFocusIn, [true],
      reason: 'a key pressed as Java hears the FocusIn has to reach the field, not a field '
          'still being mounted');
  expect(tester.testTextInput.editingState?['text'], 'fPIE');
  expect(tester.testTextInput.editingState?['selectionBase'], base,
      reason: 'the field opens with the selection Java holds');
  expect(tester.testTextInput.editingState?['selectionExtent'], extent);
}

void main() {
  setUp(() => FocusRequests.instance.reset());
  tearDown(() => FocusRequests.instance.reset());

  testWidgets('a focus request from Java reports FocusIn once the field takes typing', (tester) async {
    freshClient();
    final inputAtFocusIn = await _pumpText(tester, _value());
    await tester.pumpAndSettle();
    expect(find.byType(EditableText), findsNothing, reason: 'the field is not at rest');

    FocusRequests.instance.request(7);
    await tester.pumpAndSettle();

    _expectTakesTyping(tester, inputAtFocusIn, base: 0, extent: 0);
  });

  testWidgets('a focus request that arrives with the Text it focuses reports FocusIn once the field '
      'takes typing', (tester) async {
    freshClient();
    // Java creates the dialog and focuses its Text in one batch: the request is pending when the
    // Text is first built.
    FocusRequests.instance.request(7);
    final inputAtFocusIn = await _pumpText(tester, _value());
    await tester.pumpAndSettle();

    _expectTakesTyping(tester, inputAtFocusIn, base: 0, extent: 0);
  });

  testWidgets('the field a focus request opens holds the selection Java set', (tester) async {
    freshClient();
    final value = _value()
      ..selection = (VPoint()
        ..x = 1
        ..y = 3);
    final inputAtFocusIn = await _pumpText(tester, value);
    await tester.pumpAndSettle();

    FocusRequests.instance.request(7);
    await tester.pumpAndSettle();

    _expectTakesTyping(tester, inputAtFocusIn, base: 1, extent: 3);
  });
}
