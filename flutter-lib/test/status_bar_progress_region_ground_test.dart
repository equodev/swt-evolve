// An IDE's progress region sits in the status bar as a drag-handle Canvas hosting a Composite that
// holds an owner-drawn Canvas (the progress readout) and the Composite of its running-job animation.
// None of them sets a colour, and every one inherits its background from its parent, so on a native
// bar the whole region shows the bar's one ground. In either theme it must not show the theme's
// drawing surface instead.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/comm/tagged_values.dart';
import 'package:swtflutter/src/custom/toolbar_composite.dart';
import 'package:swtflutter/src/gen/canvas.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/control.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/gcdrawer_evolve.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/theme/theme_extensions/toolbar_theme_extension.dart';
import 'support/gc_frames.dart';

const _readoutId = 170899621;
const _animationId = 5;

VRectangle _rect(int x, int y, int w, int h) => VRectangle()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

/// What the application reports for a control it never coloured: its platform default.
VColor _platformDefault() => VColor()
  ..alpha = 0xFF
  ..red = 0xF8
  ..green = 0xF8
  ..blue = 0xF8;

T _inheriting<T extends VControl>(T control, int id, int style, VRectangle bounds) => control
  ..id = id
  ..style = style
  ..enabled = true
  ..visible = true
  ..bounds = bounds
  ..background = _platformDefault()
  ..inheritsBackground = true;

VComposite _statusBar() =>
    _inheriting(VComposite(), 1, SWT.NONE, _rect(0, 0, 600, 26))
      ..children = [
        _inheriting(VComposite(), 2, SWT.NONE, _rect(0, 2, 314, 22)),
        _inheriting<VCanvas>(VCanvas(), 3, SWT.NONE, _rect(314, 2, 286, 22))
          ..children = [
            _inheriting<VComposite>(VComposite(), 4, SWT.NONE, _rect(5, 0, 281, 22))
              ..children = [
                _inheriting(VCanvas(), _readoutId, SWT.NO_FOCUS, _rect(0, 0, 216, 22)),
                _inheriting(VComposite(), _animationId, SWT.NONE, _rect(221, 0, 55, 22)),
              ],
          ],
      ];

void _paintReadout() {
  receive('GC/$_readoutId/b', gcOp('drawTextStringintintint', ['Indexing: (40%)', 0, 4, 7]));
  receive('GC/$_readoutId/gcDispose', tagged({'fullRepaint': true}));
}

void main() {
  setUp(() => setConfigFlags(ConfigFlags()..use_swt_colors = false));
  tearDown(resetConfigFlags);

  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('the progress region in a ${theme.name} status bar shows the bar\'s ground', (
      tester,
    ) async {
      await tester.pumpWidget(
        EvolveApp(
          theme: theme,
          contentWidget: SizedBox(
            width: 600,
            height: 26,
            child: StatusBarComposite(value: _statusBar()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      _paintReadout();
      await tester.pumpAndSettle();

      final context = tester.element(find.byType(StatusBarComposite));
      final barGround = Theme.of(
        context,
      ).extension<ToolBarThemeExtension>()!.compositeBackgroundColor;

      final readout = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint, skipOffstage: false))
          .map((p) => p.painter)
          .whereType<ScenePainter>()
          .where((s) => s.shapes.isNotEmpty)
          .toList();
      expect(
        readout,
        hasLength(1),
        reason: 'the readout Canvas\'s GC overlay must hold the drawn op',
      );
      expect(
        readout.single.bg,
        barGround,
        reason: 'the readout erases to what its parents paint, which is the bar',
      );

      final grounds = tester
          .widgetList<ColoredBox>(
            find.descendant(of: find.byType(StatusBarComposite), matching: find.byType(ColoredBox)),
          )
          .map((box) => box.color)
          .toSet();
      expect(
        grounds,
        everyElement(barGround),
        reason: 'nothing in the progress region may paint a block of another colour on the bar',
      );

      final animationGround = tester
          .widgetList<ColoredBox>(
            find.descendant(
              of: find.byWidgetPredicate((w) => w is CompositeSwt && w.value.id == _animationId),
              matching: find.byType(ColoredBox),
            ),
          )
          .map((box) => box.color);
      expect(animationGround, [
        barGround,
      ], reason: 'the running-job animation\'s Composite paints the bar\'s ground');
    });
  }
}
