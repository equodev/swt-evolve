// SWT's Slider is a scroll bar (an NSScroller on Cocoa, a GtkScrollbar on GTK),
// not a value slider: its thumb is as long as `thumb` is of the range
// (`maximum - minimum`), and the track around it has no filled part.
// Read from the painted pixels, so the check holds whatever widget draws it.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/v_registry.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/slider.dart';
import 'package:swtflutter/src/gen/swt.dart';

const double _length = 200;
const double _thickness = 16;
const int _maximum = 100;
const _boundary = Key('slider-boundary');

VSlider _slider({required int thumb, required int selection, required bool vertical}) =>
    VSlider()
      ..id = 1
      ..style = vertical ? SWT.VERTICAL : SWT.HORIZONTAL
      ..enabled = true
      ..visible = true
      ..minimum = 0
      ..maximum = _maximum
      ..selection = selection
      ..thumb = thumb
      ..increment = 1
      ..pageIncrement = thumb
      ..bounds = (VRectangle()
        ..x = 0
        ..y = 0
        ..width = (vertical ? _thickness : _length).toInt()
        ..height = (vertical ? _length : _thickness).toInt());

/// The colours along the middle of the bar, from its minimum end to its maximum end.
Future<List<int>> _centreLine(WidgetTester tester, VSlider value) async {
  final vertical = value.style == SWT.VERTICAL;
  final width = vertical ? _thickness : _length;
  final height = vertical ? _length : _thickness;
  // The registry keeps a control's state by id; each value here is a new control.
  VRegistry.instance.clear();
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Center(
      child: RepaintBoundary(
        key: _boundary,
        child: SizedBox(
          width: width,
          height: height,
          child: SliderSwt<VSlider>(key: ObjectKey(value), value: value),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();

  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_boundary));
  final line = <int>[];
  // runAsync: rasterizing is real async work that the test's fake async never completes.
  await tester.runAsync(() async {
    final ui.Image image = await boundary.toImage();
    final ByteData bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final w = image.width;
    int at(int x, int y) => bytes.getUint32((y * w + x) * 4);
    if (vertical) {
      final x = image.width ~/ 2;
      for (var y = 0; y < image.height; y++) {
        line.add(at(x, y));
      }
    } else {
      final y = image.height ~/ 2;
      for (var x = 0; x < image.width; x++) {
        line.add(at(x, y));
      }
    }
    image.dispose();
  });
  return line;
}

bool _same(int a, int b) {
  for (var shift = 0; shift < 32; shift += 8) {
    if ((((a >> shift) & 0xff) - ((b >> shift) & 0xff)).abs() > 8) return false;
  }
  return true;
}

/// Length of the run of pixels that share the colour at [index].
int _runAround(List<int> line, int index) {
  final colour = line[index];
  var start = index;
  var end = index;
  while (start > 0 && _same(line[start - 1], colour)) {
    start--;
  }
  while (end < line.length - 1 && _same(line[end + 1], colour)) {
    end++;
  }
  return end - start + 1;
}

void main() {
  for (final vertical in [false, true]) {
    final orientation = vertical ? 'vertical' : 'horizontal';

    testWidgets('a $orientation Slider draws a thumb as long as the visible part',
        (WidgetTester tester) async {
      final lengths = <int, int>{};
      for (final thumb in [25, 50, 75]) {
        // At the minimum the thumb starts at the start of the track, so a point
        // 10% along lies inside it for every thumb tried here.
        final line = await _centreLine(
            tester, _slider(thumb: thumb, selection: 0, vertical: vertical));
        lengths[thumb] = _runAround(line, (_length * 0.1).round());
      }
      for (final entry in lengths.entries) {
        final expected = _length * entry.key / _maximum;
        expect(entry.value.toDouble(), closeTo(expected, expected * 0.15 + 4),
            reason: 'thumb ${entry.key} of $_maximum on a ${_length.toInt()}px '
                'track; measured lengths: $lengths');
      }
    });

    testWidgets('a $orientation Slider leaves no filled part on its track',
        (WidgetTester tester) async {
      // The thumb covers 40%..60%: the track before it and after it are the same.
      final line = await _centreLine(
          tester, _slider(thumb: 20, selection: 40, vertical: vertical));
      final before = line[(_length * 0.15).round()];
      final after = line[(_length * 0.85).round()];
      expect(_same(before, after), isTrue,
          reason: 'track before the thumb 0x${before.toRadixString(16)}, '
              'after it 0x${after.toRadixString(16)}');
    });
  }
}
