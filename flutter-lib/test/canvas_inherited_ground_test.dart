// A Canvas that hosts controls and sets a background mode (an org.eclipse.ui.forms Form: the
// ScrolledForm of a form editor's page sets one) hands its children the background they inherit. A
// Canvas whose colour the theme discards has no ground of its own and paints none, so what it hands
// down must not be the Canvas theme's drawing surface: a Hyperlink below it erased to that surface,
// a block the size of the link around every link of the page, in a token the page is not painted
// in (light: a tinted neutral on a white page; dark: a lighter grey than the editor).

import 'dart:ui' show Color;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/comm/tagged_values.dart';
import 'package:swtflutter/src/gen/canvas.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/display.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/shell.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/display_evolve.dart';
import 'package:swtflutter/src/impl/gcdrawer_evolve.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'support/gc_frames.dart';

const _formId = 835773571;
const _linkId = 835773572;

VRectangle _rect(int x, int y, int w, int h) => VRectangle()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

/// FormToolkit gives every control the form's white.
VColor _white() => VColor()
  ..alpha = 0xFF
  ..red = 255
  ..green = 255
  ..blue = 255;

/// The Hyperlink: a childless Canvas wider than its text, as a GridLayout cell makes it.
VCanvas _link() => VCanvas()
  ..id = _linkId
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..background = _white()
  ..hasOwnBackground = true
  ..inheritsBackground = true
  ..bounds = _rect(20, 20, 110, 19);

/// The Form: a Canvas hosting the page, with the background mode the page set.
VCanvas _form(int backgroundMode, {bool ownBackground = false}) => VCanvas()
  ..id = _formId
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..background = _white()
  ..hasOwnBackground = ownBackground
  ..backgroundMode = backgroundMode
  ..bounds = _rect(0, 0, 400, 200)
  ..children = [_link()];

Future<void> _pump(WidgetTester tester, VCanvas form) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: DisplaySwt(
        value: VDisplay()
          ..shells = [
            VShell()
              ..id = 1
              ..style = SWT.SHELL_TRIM
              ..text = 'shell'
              ..bounds = _rect(0, 0, 500, 300)
              ..children = [form]
          ]),
  ));
  await tester.pumpAndSettle();
  // Hyperlink.paintText: GC.drawText(text, x, y, true), transparent.
  receive('GC/$_linkId/b', gcOp('drawTextStringintintint', ['Descriptor page', 0, 0, 7]));
  receive('GC/$_linkId/gcDispose', tagged({'fullRepaint': true}));
  await tester.pumpAndSettle();
}

/// The erase the link's GC paints under its label.
Color _linkErase(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint, skipOffstage: false))
    .map((p) => p.painter)
    .whereType<ScenePainter>()
    .singleWhere((s) => s.shapes.isNotEmpty)
    .bg;

void main() {
  setUp(resetConfigFlags);
  tearDown(resetConfigFlags);

  for (final mode in [SWT.INHERIT_DEFAULT, SWT.INHERIT_FORCE]) {
    testWidgets('a link erases to nothing under a Form with no ground of its own (mode $mode)',
        (tester) async {
      setConfigFlags(ConfigFlags()..use_swt_colors = false);
      await _pump(tester, _form(mode));

      expect(_linkErase(tester).a, 0,
          reason: 'the Form paints no ground (its colour is discarded), so the link has none to '
              'inherit: erasing to the Canvas theme surface draws a block around the link');
    });
  }

  testWidgets('a link still erases to the ground a Form paints when the application owns its colours',
      (tester) async {
    setConfigFlags(ConfigFlags()..use_swt_colors = true);
    await _pump(tester, _form(SWT.INHERIT_FORCE, ownBackground: true));

    expect(_linkErase(tester), const Color(0xFFFFFFFF),
        reason: 'where the Form has a ground it paints, that ground is what its children inherit');
  });
}
