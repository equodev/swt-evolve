// A Canvas whose ground is a background image is a header (Eclipse Forms, Mylyn's Task List message
// area), not a grid the application draws its cells on. The labels on it are chrome: they follow the
// theme like every other Label and leave the header's ground showing, instead of painting the
// background an e4 CSS theme gave them as a block around their text.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/canvas.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/imagedata.dart';
import 'package:swtflutter/src/gen/label.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/impl/utils/force_live.dart';

// chevron_right_16.png, a 16x16 PNG.
const String _pngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAAXNSR0IArs4c6QAAAIlJ'
    'REFUOBFjYBgFtAuBromzNvdNnaNCyAYmXAoYGRi8//z+d7V74qy27kWLuHGpw2nAfyBg'
    'YPjPBqQqGd59vwk0KAKbITgNYGRkBBoAAf8ZGb4x/md8C+Mj0yzIHGQ22AWMjD8YGf63'
    'sTPKduXle/1EloexcRoAVLCFlZWluDAr6R5M8ShNoxAAAAyMK0qpGOZNAAAAAElFTkSu'
    'QmCC';

const String _title = 'Connect Mylyn';
const Color _cssLabelGround = Color(0xFF2F2F2F);

VRectangle _rect(int x, int y, int w, int h) => VRectangle()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

VImage _header() => VImage()
  ..filename = 'header.png'
  ..imageData = (VImageData()
    ..width = 16
    ..height = 16
    ..data = base64Decode(_pngBase64));

VCanvas _canvas({VImage? backgroundImage}) => VCanvas()
  ..id = 1
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..backgroundMode = SWT.INHERIT_DEFAULT
  ..backgroundImage = backgroundImage
  ..bounds = _rect(0, 0, 400, 60)
  ..children = [
    VLabel()
      ..id = 2
      ..style = SWT.NONE
      ..enabled = true
      ..visible = true
      ..bounds = _rect(4, 4, 120, 18)
      ..text = _title
      ..hasOwnBackground = true
      ..background = (VColor()
        ..alpha = 0xFF
        ..red = 0x2F
        ..green = 0x2F
        ..blue = 0x2F),
  ];

/// The colour the label paints behind its text, or null when it leaves its parent showing.
Future<Color?> _labelGround(WidgetTester tester, VCanvas canvas) async {
  await tester.pumpWidget(ForceLive(child: EvolveApp(
    theme: ThemeMode.dark,
    contentWidget: CanvasSwt<VCanvas>(value: canvas),
  )));
  await tester.pumpAndSettle();
  for (final c in tester.widgetList<Container>(
      find.ancestor(of: find.text(_title), matching: find.byType(Container)))) {
    final color = c.decoration is BoxDecoration ? (c.decoration as BoxDecoration).color : c.color;
    if (color != null) return color;
  }
  return null;
}

void main() {
  setUp(() => setConfigFlags(ConfigFlags()..disable_swt_canvas_colors = false));
  tearDown(resetConfigFlags);

  testWidgets('a label on a header Canvas leaves its ground showing', (tester) async {
    expect(await _labelGround(tester, _canvas(backgroundImage: _header())), isNull,
        reason: 'the header ground behind the label must show, with no block around the text');
  });

  testWidgets('a label on an application-drawn Canvas keeps the application colours', (tester) async {
    expect(await _labelGround(tester, _canvas()), _cssLabelGround);
  });
}
