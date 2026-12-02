// A press on a Slider's track, beside its thumb, pages the thumb towards the pointer, and keeps
// paging while held until the thumb reaches the pointer, as Win32's and Cocoa's scroll bars do.
// With Shift it centres the thumb under the pointer. A press on the thumb itself moves nothing.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/event.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/slider.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/widgets.dart' show wireChannelNames;
import 'package:swtflutter/src/impl/slider_evolve.dart';

class _CapturingSliderSwt extends SliderSwt<VSlider> {
  const _CapturingSliderSwt({required super.value, required this.onEvent});

  final void Function(String ev, VEvent? payload) onEvent;

  @override
  void sendEvent(VSlider val, int channel, VEvent? payload) =>
      onEvent(wireChannelNames[channel]!, payload);
}

// 0..100 with a thumb of 20 on a 200px track: the thumb is 40px and travels 160px over 80 steps.
VSlider _slider(int selection) => VSlider()
  ..id = 1
  ..style = SWT.HORIZONTAL
  ..enabled = true
  ..visible = true
  ..minimum = 0
  ..maximum = 100
  ..selection = selection
  ..thumb = 20
  ..increment = 1
  ..pageIncrement = 20
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 200
    ..height = 16);

String _detail(int? detail) => switch (detail) {
      SWT.PAGE_DOWN => 'PAGE_DOWN',
      SWT.PAGE_UP => 'PAGE_UP',
      SWT.DRAG => 'DRAG',
      _ => '$detail',
    };

/// The Selection events with their value and detail, or with [all] the name of every event sent.
Future<List<String>> _pump(WidgetTester tester,
    {int selection = 0, bool all = false}) async {
  final events = <String>[];
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 200,
        height: 16,
        child: _CapturingSliderSwt(
          value: _slider(selection),
          onEvent: (ev, payload) {
            if (all) {
              events.add(ev);
            } else if (ev == 'Selection/Selection') {
              events.add('$ev ${payload!.index} ${_detail(payload.detail)}');
            } else if (payload?.index != null) {
              events.add('$ev ${payload!.index}');
            }
          },
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return events;
}

Offset _at(WidgetTester tester, double x) =>
    tester.getTopLeft(find.byType(SliderScrollBar)) + Offset(x, 8);

Future<void> _click(WidgetTester tester, double x) async {
  await tester.tapAt(_at(tester, x));
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('a press on the track after the thumb pages down once', (tester) async {
    final events = await _pump(tester);
    await _click(tester, 140);
    expect(events, ['Selection/Selection 20 PAGE_DOWN']);
  });

  testWidgets('a press on the track before the thumb pages up once', (tester) async {
    // Selection 60: the thumb spans 120..160.
    final events = await _pump(tester, selection: 60);
    await _click(tester, 10);
    expect(events, ['Selection/Selection 40 PAGE_UP']);
  });

  testWidgets('a held press keeps paging until the thumb reaches the pointer', (tester) async {
    final events = await _pump(tester);
    final gesture = await tester.startGesture(_at(tester, 190));
    await tester.pump();
    expect(events, ['Selection/Selection 20 PAGE_DOWN']);
    // No repeat before the first delay.
    await tester.pump(const Duration(milliseconds: 150));
    expect(events, hasLength(1));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    // Selection 80 puts the thumb at 160..200, under the pointer: the paging stops there.
    expect(events, [
      'Selection/Selection 20 PAGE_DOWN',
      'Selection/Selection 40 PAGE_DOWN',
      'Selection/Selection 60 PAGE_DOWN',
      'Selection/Selection 80 PAGE_DOWN',
    ]);
    await gesture.up();
    await tester.pump(const Duration(seconds: 1));
    expect(events, hasLength(4), reason: 'a page reports nothing as the button comes up');
  });

  testWidgets('a press let go before the delay pages once', (tester) async {
    final events = await _pump(tester);
    final gesture = await tester.startGesture(_at(tester, 190));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await tester.pump(const Duration(seconds: 1));
    expect(events, ['Selection/Selection 20 PAGE_DOWN']);
  });

  testWidgets('a Shift press on the track centres the thumb under the pointer', (tester) async {
    final events = await _pump(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    // The thumb's centre at 140 puts its start at 120 of a 160px travel: selection 60.
    await _click(tester, 140);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(events, ['Selection/Selection 60 DRAG', 'Selection/DefaultSelection 60']);
  });

  testWidgets('a track press reports its Selection after its MouseDown', (tester) async {
    // Java takes the pressed button for the Selection's stateMask from the MouseDown.
    final events = await _pump(tester, all: true);
    await _click(tester, 140);
    final down = events.indexOf('Mouse/MouseDown');
    expect(down, isNot(-1), reason: '$events');
    expect(events.indexOf('Selection/Selection'), greaterThan(down), reason: '$events');
  });

  testWidgets('a press on the thumb moves nothing', (tester) async {
    final events = await _pump(tester);
    await _click(tester, 20);
    expect(events, isEmpty);
  });
}
