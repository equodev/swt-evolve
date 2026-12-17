// A part stack of the workbench's sash container is drawn as a panel with an outline. By default
// every side draws it. A theme that turns off panelOutlineOnWorkbenchEdge frames the container's
// own edge already, so a panel there leaves that side of its outline out; the sides facing another
// panel keep it.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/v_registry.dart';
import 'package:swtflutter/src/custom/main_composite.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/control.dart';
import 'package:swtflutter/src/gen/label.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/widgets.dart' show WireKey;
import 'package:swtflutter/src/theme/theme_extensions/composite_theme_extension.dart';
import 'package:swtflutter/testing/deliver.dart';

const int _width = 400;
const int _height = 300;
const int _panelChildGap = 3;
const Color _outline = Color(0xFF3050A0);

VRectangle _rect(int x, int y, int w, int h) => VRectangle()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

/// The bounds Java gives a panel in this slot of its MainComposite: the gap around it left out.
VRectangle _panel(int x, int y, int w, int h) =>
    _rect(x + _panelChildGap, y + _panelChildGap, w - 2 * _panelChildGap, h - 2 * _panelChildGap);

VLabel _part(int id, VRectangle bounds) => VLabel()
  ..swt = 'Label'
  ..id = id
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..text = ''
  ..bounds = bounds;

// Two stacks side by side, split at x = 200.
VComposite _container() => VComposite()
  ..swt = 'MainComposite'
  ..id = 90
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..bounds = _rect(0, 0, _width, _height)
  ..children = <VControl>[
    _part(91, _panel(0, 0, 200, _height)),
    _part(92, _panel(200, 0, _width - 200, _height)),
  ];

final _boundary = GlobalKey();

bool _same(Color a, Color b) =>
    (a.red - b.red).abs() <= 4 && (a.green - b.green).abs() <= 4 && (a.blue - b.blue).abs() <= 4;

String _hex(Color c) => c.value.toRadixString(16).padLeft(8, '0');

Future<void> _pump(WidgetTester tester, VComposite container, {required bool outlineOnEdge}) async {
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: RepaintBoundary(
        key: _boundary,
        child: SizedBox(
          width: _width.toDouble(),
          height: _height.toDouble(),
          // A theme that draws the outline, as the named themes do.
          child: Builder(builder: (context) {
            final base = Theme.of(context);
            final composite = base.extension<CompositeThemeExtension>()!;
            return Theme(
              data: base.copyWith(extensions: [
                ...base.extensions.values.where((e) => e is! CompositeThemeExtension),
                composite.copyWith(
                    panelBorderColor: _outline,
                    panelOutlineOnWorkbenchEdge: outlineOnEdge ? null : false),
              ]),
              child: MainComposite(value: container),
            );
          }),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

/// The colour at a pixel of what is on screen now.
Future<Color Function(int x, int y)> _shot(WidgetTester tester) async {
  late ByteData bytes;
  late int stride;
  await tester.runAsync(() async {
    final boundary = tester.renderObject(find.byKey(_boundary)) as RenderRepaintBoundary;
    final image = await boundary.toImage();
    bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    stride = image.width;
  });
  return (x, y) {
    final o = (y * stride + x) * 4;
    return Color.fromARGB(
        bytes.getUint8(o + 3), bytes.getUint8(o), bytes.getUint8(o + 1), bytes.getUint8(o + 2));
  };
}

Color _border(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(MainComposite))).extension<CompositeThemeExtension>()!.panelBorderColor;

void main() {
  testWidgets('by default a panel on the workbench edge keeps its outline there', (tester) async {
    await _pump(tester, _container(), outlineOnEdge: true);

    final theme = Theme.of(tester.element(find.byType(MainComposite)))
        .extension<CompositeThemeExtension>()!;
    expect(theme.panelOutlineOnWorkbenchEdge, isTrue);
    final border = theme.panelBorderColor;

    final at = await _shot(tester);
    const midY = _height ~/ 2;
    const midX = 100;
    final sides = {
      'left panel, left side': at(_panelChildGap, midY),
      'left panel, top side': at(midX, _panelChildGap),
      'left panel, bottom side': at(midX, _height - _panelChildGap - 1),
      'left panel, side toward the right one': at(200 - _panelChildGap - 1, midY),
      'right panel, right side': at(_width - _panelChildGap - 1, midY),
    };
    sides.forEach((side, colour) {
      expect(_same(colour, border), isTrue,
          reason: 'the $side has no outline (${_hex(colour)}, outline ${_hex(border)})');
    });
  });

  testWidgets('with the switch off, a panel on the workbench edge leaves its outline out there, '
      'not between panels', (tester) async {
    await _pump(tester, _container(), outlineOnEdge: false);

    final theme = Theme.of(tester.element(find.byType(MainComposite)))
        .extension<CompositeThemeExtension>()!;
    final border = theme.panelBorderColor;
    expect(border, _outline);
    expect(_same(border, theme.workbenchAreaGapColor), isFalse,
        reason: 'the outline shows against the ground');

    final at = await _shot(tester);
    const midY = _height ~/ 2;
    const midX = 100;
    // The left panel spans 3..197 by 3..297.
    final outer = {
      'left side': at(_panelChildGap, midY),
      'top side': at(midX, _panelChildGap),
      'bottom side': at(midX, _height - _panelChildGap - 1),
    };
    outer.forEach((side, colour) {
      expect(_same(colour, border), isFalse,
          reason: 'the $side lies on the workbench edge, yet draws the outline (${_hex(colour)})');
    });
    final inner = at(200 - _panelChildGap - 1, midY);
    expect(_same(inner, border), isTrue,
        reason: 'the side facing the other panel keeps its outline (${_hex(inner)}, '
            'outline ${_hex(border)})');
    // The right panel spans 203..397: its left side faces the first panel, its right is the edge.
    expect(_same(at(200 + _panelChildGap, midY), border), isTrue,
        reason: 'the right panel keeps its outline toward the left one');
    expect(_same(at(_width - _panelChildGap - 1, midY), border), isFalse,
        reason: 'the right panel leaves its outline out on the workbench edge');
  });

  // A sash drag or a maximize moves a panel without the composite being described again.
  testWidgets('with the switch off, a panel moved onto the workbench edge leaves its outline out '
      'there', (tester) async {
    freshClient();
    addTearDown(freshClient);
    final container = _container();
    applyWhole(container..seq = 1);
    await _pump(tester, VRegistry.instance.valueOn(VRegistry.channelOf(container))! as VComposite,
        outlineOnEdge: false);

    const lowY = _height * 3 ~/ 4;
    expect(_same((await _shot(tester))(200 + _panelChildGap, lowY), _border(tester)), isTrue,
        reason: 'sanity: the right panel starts with its outline toward the left one');

    // The left stack keeps the top half; the right one takes the bottom half, edge to edge.
    applyChange(_part(91, _panel(0, 0, 200, _height ~/ 2))..seq = 2,
        keys: [WireKey.k_Control_bounds], base: 1);
    applyChange(_part(92, _panel(0, _height ~/ 2, _width, _height ~/ 2))..seq = 2,
        keys: [WireKey.k_Control_bounds], base: 1);
    await tester.pumpAndSettle();

    final at = await _shot(tester);
    final border = _border(tester);
    final left = at(_panelChildGap, lowY);
    expect(_same(left, border), isFalse,
        reason: 'the moved panel\'s left side now lies on the workbench edge, yet draws the '
            'outline (${_hex(left)})');
    expect(_same(at(_width ~/ 2, _height ~/ 2 + _panelChildGap), border), isTrue,
        reason: 'its top side faces the other panel and keeps the outline');
  });

  testWidgets('with the switch off, a panel on the workbench edge keeps its rounded corners',
      (tester) async {
    await _pump(tester, _container(), outlineOnEdge: false);

    final theme = Theme.of(tester.element(find.byType(MainComposite)))
        .extension<CompositeThemeExtension>()!;
    expect(theme.panelBorderRadius, greaterThan(2));
    final at = await _shot(tester);
    // The left panel's top-left corner, on two edges of the workbench, and its top-right one.
    final ground = at(0, 0);
    for (final (name, colour) in [
      ('top-left', at(_panelChildGap, _panelChildGap)),
      ('top-right', at(200 - _panelChildGap - 1, _panelChildGap)),
    ]) {
      expect(_same(colour, ground), isTrue,
          reason: 'the $name corner is square: ${_hex(colour)} where the ground ${_hex(ground)} '
              'shows past a rounded one');
    }
    // A corner on the edge draws no arc of the outline: alone, it reads as a second border.
    final r = theme.panelBorderRadius.ceil() + 2;
    for (final (name, x0) in [('top-left', _panelChildGap), ('top-right', 200 - _panelChildGap - r)]) {
      for (var y = _panelChildGap; y < _panelChildGap + r; y++) {
        for (var x = x0; x < x0 + r; x++) {
          expect(_same(at(x, y), theme.panelBorderColor), isFalse,
              reason: 'the $name corner on the edge draws the outline at ($x, $y)');
        }
      }
    }
  });
}
