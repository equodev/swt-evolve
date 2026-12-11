// The workbench marks where a dragged view will dock with a window-sized shell clipped to rings of
// thin bars. Evolve draws each ring as the box it surrounds, tinted and edged, and a bar alone as a
// line; Java names such a shell by its presentation.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/custom/view_rails.dart';
import 'package:swtflutter/src/gen/display.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/region.dart';
import 'package:swtflutter/src/gen/shell.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/dialog_frame.dart';
import 'package:swtflutter/src/impl/display_evolve.dart';
import 'package:swtflutter/src/impl/drop_feedback.dart';
import 'package:swtflutter/src/impl/utils/region_clip.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

/// A ring 3 pixels wide around (100, 50, 200 x 120), as the workbench's region gives it.
const _ring = [
  100, 50, 200, 3, //
  100, 167, 200, 3,
  100, 53, 3, 114,
  297, 53, 3, 114,
];

VRectangle _rect(int x, int y, int w, int h) => VRectangle()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

VShell _feedback(List<int> rects) => VShell()
  ..id = 2
  ..style = SWT.NO_TRIM | SWT.ON_TOP
  ..bounds = _rect(0, 0, 800, 600)
  ..presentation = DialogPresentation.dragFeedback
  ..region = (VRegion()..rects = rects)
  ..children = [];

Future<void> _pump(WidgetTester tester, VShell feedback) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: DisplaySwt(
        value: VDisplay()
          ..shells = [
            VShell()
              ..id = 1
              ..style = SWT.SHELL_TRIM
              ..text = 'workbench'
              ..bounds = _rect(0, 0, 800, 600)
              ..children = [],
            feedback,
          ]
          ..mainShellId = 1),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUp(resetConfigFlags);
  tearDown(() {
    resetConfigFlags();
    ViewRails.drop.value = null;
  });

  test('a ring is one box, the one it surrounds', () {
    expect(DropFeedback.boxes(_ring), [const Rect.fromLTWH(100, 50, 200, 120)]);
  });

  test('a bar alone stays a line, and a pixel alone marks nothing', () {
    expect(DropFeedback.boxes(const [400, 10, 2, 40, 0, 0, 1, 1]), [const Rect.fromLTWH(400, 10, 2, 40)]);
  });

  test('two rings apart are two boxes', () {
    final second = [for (var i = 0; i < _ring.length; i++) i % 4 == 0 ? _ring[i] + 300 : _ring[i]];
    expect(DropFeedback.boxes([..._ring, ...second]), hasLength(2));
  });

  testWidgets('a drag feedback shell is drawn as tinted boxes, not clipped to its bars', (tester) async {
    await _pump(tester, _feedback(_ring));

    expect(find.byType(DropFeedback), findsOneWidget);
    expect(find.byType(RegionClip), findsNothing);
  });

  testWidgets('a drag feedback shell takes no pointer', (tester) async {
    await _pump(tester, _feedback(_ring));

    expect(find.descendant(of: find.byType(DropFeedback), matching: find.byType(IgnorePointer)), findsOneWidget);
  });
}
