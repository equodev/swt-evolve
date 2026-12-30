// A control with a background of its own hides the background image an ancestor painted: SWT looks
// for a control's background up the parents and stops at the first that has one. One that has none
// goes on showing the image.

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/canvas.dart';
import 'package:swtflutter/src/gen/clabel.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/control.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/label.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/utils/widget_utils.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

const _behind = Color(0xFF00FF00);
const _fill = Color(0xFF808080);

VRectangle _rect(int x, int y, int w, int h) => VRectangle()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

VColor _grey(int v) => VColor()
  ..alpha = 0xFF
  ..red = v
  ..green = v
  ..blue = v;

/// The Composite an application fills by setting [own] on it, holding one that has no colour of its
/// own, which holds a label.
VComposite _box({required bool own}) => VComposite()
  ..id = 11
  ..style = SWT.NONE
  ..visible = true
  ..backgroundMode = SWT.INHERIT_FORCE
  ..hasOwnBackground = own
  ..inheritsBackground = !own
  ..background = _grey(0x80)
  ..bounds = _rect(0, 0, 100, 60)
  ..children = [
    VComposite()
      ..id = 12
      ..style = SWT.NONE
      ..visible = true
      ..inheritsBackground = true
      ..background = _grey(0x80)
      ..bounds = _rect(0, 0, 100, 40)
      ..children = [
        VLabel()
          ..id = 13
          ..style = SWT.NONE
          ..visible = true
          ..text = 'a'
          ..inheritsBackground = true
          ..background = _grey(0x80)
          ..bounds = _rect(10, 10, 20, 20)
      ]
  ];

VCanvas _canvasOwning(VControl child) => VCanvas()
  ..id = 10
  ..style = SWT.NONE
  ..visible = true
  ..hasOwnBackground = true
  ..background = _grey(0xFF)
  ..bounds = _rect(0, 0, 200, 100)
  ..children = [child];

VCLabel _clabel({required bool own}) => VCLabel()
  ..id = 14
  ..style = SWT.NONE
  ..visible = true
  ..text = 'a'
  ..hasOwnBackground = own
  ..inheritsBackground = !own
  ..background = _grey(0x80)
  ..bounds = _rect(0, 0, 100, 60);

/// [child] over the image an ancestor painted, which [_behind] stands for.
Future<void> _pumpOverImage(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: RepaintBoundary(
        key: const ValueKey('shot'),
        child: SizedBox(
          width: 200,
          height: 100,
          child: ColoredBox(
            color: _behind,
            child: ParentBackgroundScope(background: null, backgroundImage: VImage(), child: child),
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<Color> _pixel(WidgetTester tester, int x, int y) async {
  final boundary =
      tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final at = (y * image.width + x) * 4;
    image.dispose();
    return Color.fromARGB(bytes.getUint8(at + 3), bytes.getUint8(at), bytes.getUint8(at + 1),
        bytes.getUint8(at + 2));
  }))!;
}

const _outerOnly = (50, 50);
const _innerGap = (50, 5);
const _inLabel = (27, 27);

void main() {
  setUp(resetConfigFlags);
  tearDown(resetConfigFlags);

  Future<void> expectFilled(WidgetTester tester) async {
    for (final (x, y) in [_outerOnly, _innerGap, _inLabel]) {
      expect(await _pixel(tester, x, y), _fill, reason: 'at $x,$y');
    }
  }

  testWidgets('a box with a colour of its own is filled whole', (tester) async {
    setConfigFlags(ConfigFlags()..use_swt_colors = true);
    await _pumpOverImage(tester, CompositeSwt(value: _box(own: true)));
    await expectFilled(tester);
  });

  testWidgets('a box on a Canvas that keeps the application colours is filled whole',
      (tester) async {
    setConfigFlags(ConfigFlags()..disable_swt_canvas_colors = false);
    await _pumpOverImage(tester, CanvasSwt(value: _canvasOwning(_box(own: true))));
    await expectFilled(tester);
  });

  testWidgets('a box that only inherits its colour shows the image', (tester) async {
    setConfigFlags(ConfigFlags()..use_swt_colors = true);
    await _pumpOverImage(tester, CompositeSwt(value: _box(own: false)));
    expect(await _pixel(tester, _outerOnly.$1, _outerOnly.$2), _behind);
    expect(await _pixel(tester, _innerGap.$1, _innerGap.$2), _behind);
  });

  testWidgets('a colour left to the theme does not cover the image', (tester) async {
    await _pumpOverImage(tester, CompositeSwt(value: _box(own: true)));
    expect(await _pixel(tester, _outerOnly.$1, _outerOnly.$2), _behind);
  });

  testWidgets('a CLabel with a colour of its own is filled', (tester) async {
    setConfigFlags(ConfigFlags()..use_swt_colors = true);
    await _pumpOverImage(tester, CLabelSwt(value: _clabel(own: true)));
    expect(await _pixel(tester, 80, 50), _fill);
  });

  testWidgets('a CLabel on a Canvas that keeps the application colours is filled', (tester) async {
    setConfigFlags(ConfigFlags()..disable_swt_canvas_colors = false);
    await _pumpOverImage(tester, CanvasSwt(value: _canvasOwning(_clabel(own: true))));
    expect(await _pixel(tester, 80, 50), _fill);
  });

  testWidgets('a CLabel that only inherits its colour shows the image', (tester) async {
    setConfigFlags(ConfigFlags()..use_swt_colors = true);
    await _pumpOverImage(tester, CLabelSwt(value: _clabel(own: false)));
    expect(await _pixel(tester, 80, 50), _behind);
  });
}
