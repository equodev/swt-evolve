// A vertical SWT `Slider` has its minimum at the top: `selection == minimum`
// draws the thumb at the top of the track, and dragging the thumb down raises
// the selection. All three native backends agree — GTK builds a vertical
// `gtk_scrollbar` and only sets `gtk_range_set_inverted` for `SWT.RIGHT_TO_LEFT`,
// Win32 uses a bare `SB_VERT`, and Cocoa maps `selection == minimum` to an
// `NSScroller` `doubleValue` of 0, which is the knob at the top.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/slider.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/slider_evolve.dart';
import 'package:swtflutter/src/impl/utils/scroll_bar_painter.dart';

const double _sliderWidth = 24;
const double _sliderHeight = 200;

/// A vertical scrollbar-shaped Slider over 0..100.
VSlider _verticalSlider({required int selection}) => VSlider()
  ..id = 1
  ..style = SWT.VERTICAL
  ..enabled = true
  ..visible = true
  ..minimum = 0
  ..maximum = 100
  ..selection = selection
  ..thumb = 10
  ..increment = 1
  ..pageIncrement = 10
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = _sliderWidth.toInt()
    ..height = _sliderHeight.toInt());

Future<void> _pumpSlider(WidgetTester tester, VSlider value) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Center(
      child: SizedBox(
        width: _sliderWidth,
        height: _sliderHeight,
        child: SliderSwt<VSlider>(value: value),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

/// Where the thumb is drawn, relative to the bar.
Rect _thumb(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(find.descendant(
      of: find.byType(SliderScrollBar), matching: find.byType(CustomPaint)));
  return (paint.painter! as ScrollBarPainter)
      .thumbRect(tester.getSize(find.byType(SliderScrollBar)));
}

int _selection(WidgetTester tester) =>
    tester.state<SliderImpl>(find.byType(SliderSwt<VSlider>)).state.selection!;

void main() {
  testWidgets('a vertical Slider draws its minimum at the top',
      (WidgetTester tester) async {
    await _pumpSlider(tester, _verticalSlider(selection: 0));

    expect(_thumb(tester).top, 0,
        reason: 'the minimum end of a vertical Slider belongs above the maximum '
            'end; the thumb parks at the top when selection == minimum');
  });

  testWidgets('dragging a vertical Slider thumb up lowers the selection',
      (WidgetTester tester) async {
    // Mid-range, so the thumb sits at the centre of the track whichever way the
    // widget is oriented and the same upward drag is available either way.
    await _pumpSlider(tester, _verticalSlider(selection: 50));
    expect(_selection(tester), 50);

    final gesture =
        await tester.startGesture(tester.getCenter(find.byType(SliderScrollBar)));
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await gesture.moveBy(const Offset(0, -10));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();

    expect(_selection(tester), lessThan(40),
        reason: 'dragging the thumb towards the minimum at the top must lower '
            'the selection, so the content scrolls up with the thumb');
  });
}
