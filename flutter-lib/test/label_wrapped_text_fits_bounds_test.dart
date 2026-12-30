import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/font.dart';
import 'package:swtflutter/src/gen/fontdata.dart';
import 'package:swtflutter/src/gen/label.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

VLabel _wrapping(String text, int width, int height) => VLabel()
  ..id = 1
  ..style = SWT.WRAP
  ..visible = true
  ..text = text
  ..font = (VFont()..fontData = [VFontData()..height = 11..name = 'System'])
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = width
    ..height = height);

Future<void> _pump(WidgetTester tester, VLabel label) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
          width: label.bounds!.width.toDouble(),
          height: label.bounds!.height.toDouble(),
          child: LabelSwt<VLabel>(value: label)),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  // The text wraps where the theme's own face makes it wrap.
  setUpAll(() async {
    final inter = FontLoader('Inter');
    for (final weight in ['Regular', 'Medium']) {
      inter.addFont(rootBundle.load('assets/fonts/Inter_18pt-$weight.ttf'));
    }
    await inter.load();
  });
  setUp(resetConfigFlags);

  // An application may size a wrapping label for a number of lines of the font's own height, taken
  // from GC.getFontMetrics(). Without SWT fonts the label draws in the theme's text size, which
  // needs more room: the whole text still has to show.
  for (final text in [
    'm_queue0 Queue, Shared Data (m_que)',
    'Add the Driver for Large Messages [Suggested but optional]',
  ]) {
    testWidgets('a wrapping label sized for four lines of its font shows all of "$text"', (tester) async {
      await _pump(tester, _wrapping(text, 99, 58));

      final drawn = tester.getRect(find.text(text));
      final label = tester.getRect(find.byType(LabelSwt<VLabel>));
      final natural = tester.renderObject<RenderBox>(find.text(text));
      expect(natural.size.height, greaterThanOrEqualTo(natural.getMinIntrinsicHeight(natural.size.width) - 0.01),
          reason: 'the text is laid out shorter than it is, so its last line is cut');
      expect(drawn.bottom, lessThanOrEqualTo(label.bottom + 0.01), reason: 'the last line is cut');
      expect(drawn.right, lessThanOrEqualTo(label.right + 0.01), reason: 'the text leaves the label');
    });
  }

  testWidgets('a wrapping label with room for its text keeps its size and padding', (tester) async {
    await _pump(tester, _wrapping('Queue, Shared Data', 99, 80));

    final drawn = tester.getRect(find.text('Queue, Shared Data'));
    expect(drawn.topLeft, const Offset(4, 2));
    expect(drawn.size, tester.renderObject<RenderBox>(find.text('Queue, Shared Data')).size,
        reason: 'text that fits is not scaled');
  });

  testWidgets('a wrapping label far too small for its text keeps the text at its size', (tester) async {
    await _pump(tester, _wrapping('Queue, Shared Data', 60, 16));

    final text = find.text('Queue, Shared Data');
    expect(tester.getRect(text).height, tester.renderObject<RenderBox>(text).size.height,
        reason: 'scaling further would leave the text unreadable');
  });

  testWidgets('a centred wrapping label centres its text', (tester) async {
    await _pump(tester, _wrapping('Queue', 99, 40)..style = SWT.WRAP | SWT.CENTER);

    expect(tester.getRect(find.text('Queue')).center.dx, closeTo(99 / 2, 0.5));
  });
}
