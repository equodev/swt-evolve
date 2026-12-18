import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/comm/channel_header.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/comm/tagged_values.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/gc.dart';
import 'package:swtflutter/src/gen/rgb.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/gcdrawer_evolve.dart';
import 'package:swtflutter/src/impl/utils/widget_utils.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/theme/theme_extensions/canvas_theme_extension.dart';
import 'support/channels.dart' as channels;

/// On a themed canvas a fill keeps its distance to the control's normal fill, and a declared hover
/// or selection takes the theme's color for that role.

const _gcId = 4250;

const _darkFill = Color(0xFF1D1C1F);
const _darkHighlight = Color(0xFFFF52A8);
const _lightFill = Color(0xFFEFECF3);
const _lightHighlight = Color(0xFFE0338A);

const _navy = 0xFF1F2937;
const _white = 0xFFFFFFFF;
const _lightGrey = 0xFFF0F0F0;
const _selectionGrey = 0xFFC0C0C0;
const _hoverYellow = 0xFFFFFF00;
// A table styled for a light background: warm banding, hover and selection, each a little darker.
const _warmBand = 0xFFFCF6ED;
const _warmHover = 0xFFF6E6D6;
const _warmSelection = 0xFFDBC7B4;

// A chart application's fills, and the theme it runs under.
const _chartFill = Color(0xFF0F1922);
const _chartHighlight = Color(0xFF63CDF6);
const _chartText = Color(0xFFE3EEF5);
const _minTextContrast = 3.0;
const _minGroundDistance = 0.05;
const _pieMinPairDistance = 0.05;
// Two of the application's own greens are only 0.063 apart, and readable text leaves them less.
const _barsMinPairDistance = 0.045;
// The only pairs that may be closer, each with its own minimum.
const _closerBarPairs = {
  (0xFF29CC35, 0xFF42CC29): 0.0315,
  (0xFF00C800, 0xFF29CC35): 0.0435,
};
const _chartDarkGround = 0xFF1E2023;
const _chartNeutralDarkGround = 0xFF2F2F2F;
const _chartLightGround = 0xFFF8F8F8;
const _pieSlices = [
  0xFFADAD37, 0xFF52CC29, 0xFF37AD72, 0xFF29A3CC, 0xFF3737AD,
  0xFFA329CC, 0xFFAD3772, 0xFFAD7237, 0xFFA3CC29, 0xFF808080,
];
const _stateBars = [
  0xFF00C800, 0xFF0000C8, 0xFFC86400, 0xFFC80064, 0xFFC8C8C8,
  0xFFCC294E, 0xFF29CCA6, 0xFF29CC35, 0xFF42CC29,
];
const _barsOnBothGrounds = [0xFF29CCA6, 0xFF00C800];
const _otherBars = [
  0xFFC8C800, 0xFFC89664, 0xFF68CC29, 0xFFCC7429, 0xFFCC2974, 0xFFCC9A29, 0xFFCCBF29, 0xFFB3CC29,
  0xFF6829CC, 0xFF4229CC, 0xFFCC299A, 0xFF29CCCC, 0xFF29CC81, 0xFF2935CC, 0xFF29A6CC, 0xFF2981CC,
  0xFF8DCC29, 0xFF295BCC, 0xFF8D29CC, 0xFF29CC5B, 0xFFCC4E29, 0xFFB329CC,
];
const _neutrals = [0xFF808080, 0xFFC8C8C8];
// Darker and lighter shades of one hue.
const _shades = [(0xFF3737AD, 0xFF7B7BD9), (0xFF006400, 0xFF00C800), (0xFF8B0000, 0xFFFF0000)];
// Data colors as a dark chart theme draws them.
const _drawnOnChart = {
  0xFF00C800: 0xFF14963A,
  0xFFC86400: 0xFFAD6A39,
  0xFFCC294E: 0xFFC64B63,
  0xFF29CC35: 0xFF239546,
};
// Fills around the saturated threshold: a warm selection, and a dark red on each side of it.
const _drawnAroundThreshold = {
  _warmSelection: 0xFF2F576D,
  0xFF400000: 0xFF4784A7,
  0xFF450000: 0xFF893D38,
};
const _commonestBlue = 0xFF0000C8;
// Neutral fills on a control with no background, painted after more of _commonestBlue.
const _neutralsAfterBlue = {
  _white: 0xFF46759E,
  _lightGrey: 0xFF45749D,
  0xFF808080: 0xFF396082,
};

String _hex(int argb) => (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0');

VRGB _vrgb(int argb) => VRGB()
  ..red = argb >> 16 & 0xFF
  ..green = argb >> 8 & 0xFF
  ..blue = argb & 0xFF;

const _roleHover = Color(0xFF336699);
const _roleSelection = Color(0xFF993366);

CanvasThemeExtension _canvasTheme(Color fill, Color highlight,
        {Color text = const Color(0xFF808080)}) =>
    CanvasThemeExtension(
      defaultWidth: 64.0,
      defaultHeight: 64.0,
      backgroundColor: fill,
      foregroundColor: const Color(0xFF808080),
      fillColor: fill,
      strokeColor: const Color(0xFF808080),
      lineColor: const Color(0xFF808080),
      pointColor: const Color(0xFF808080),
      textColor: text,
      textBackgroundColor: fill,
      focusColor: const Color(0xFF808080),
      gradientStartColor: const Color(0xFF808080),
      gradientEndColor: fill,
      patternStartColor: const Color(0xFF808080),
      patternEndColor: fill,
      imageTintColor: const Color(0xFF808080),
      highlightColor: highlight,
      hoverFillColor: _roleHover,
      selectionFillColor: _roleSelection,
      glyphTintMaxSide: 64,
      glyphTintChannelTolerance: 4,
    );

void main() {
  setUp(() {
    resetConfigFlags();
    setConfigFlags(ConfigFlags()..disable_swt_canvas_colors = true);
  });
  tearDown(resetConfigFlags);

  group('lstar', () {
    test('matches the CIE 1976 L* of known sRGB colors', () {
      expect(lstar(const Color(0xFF000000)), 0);
      expect(lstar(const Color(0xFFFFFFFF)), closeTo(100, 0.01));
      expect(lstar(const Color(0xFF808080)), closeTo(53.59, 0.05));
      expect(lstar(const Color(0xFF777777)), closeTo(50.03, 0.05));
      expect(lstar(const Color(0xFF010101)), closeTo(0.27, 0.01), reason: 'the linear segment');
    });

    test('withLstar keeps the hue and reaches the L* asked for', () {
      final moved = withLstar(const Color(0xFF336699), 70);

      expect(lstar(moved), closeTo(70, 0.1));
      expect(HSLColor.fromColor(moved).hue, closeTo(HSLColor.fromColor(const Color(0xFF336699)).hue, 1));
    });
  });

  /// Mounts a themed app and hands the drawer the context, as GCImpl.build() does. With no
  /// [ground], the drawer has no host control, so the fill it paints with most is its normal one.
  Future<GCDrawer> themedDrawer(WidgetTester tester, CanvasThemeExtension theme, {int? ground}) async {
    final drawer = GCDrawer.embedded(VGC()
      ..swt = 'GC'
      ..id = _gcId);
    addTearDown(drawer.dispose);

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(extensions: <ThemeExtension<dynamic>>[theme]),
      home: _Ground(ground == null ? null : _vColor(ground)),
    ));
    final host = tester.element(find.byType(_Ground));
    drawer.syncContext(host);
    if (ground != null) drawer.widgetContext = host;
    return drawer;
  }

  Color fill(GCDrawer drawer, int argb, {int times = 1}) {
    drawer.state.background = _vColor(argb);
    late Color color;
    for (var i = 0; i < times; i++) {
      color = drawer.fillColor;
    }
    return color;
  }

  testWidgets('the normal fill takes the theme fill unchanged', (tester) async {
    final drawer = await themedDrawer(tester, _canvasTheme(_darkFill, _darkHighlight));

    expect(fill(drawer, _navy, times: 5), _darkFill);
  });

  testWidgets('dark theme: neutral fills keep the order of their distance to the normal fill',
      (tester) async {
    final drawer = await themedDrawer(tester, _canvasTheme(_darkFill, _darkHighlight));
    final normal = fill(drawer, _navy, times: 10);

    final band = fill(drawer, _white);
    final selection = fill(drawer, _selectionGrey);

    expect(lstar(band), greaterThan(lstar(selection)));
    expect(lstar(selection), greaterThan(lstar(normal) + 15),
        reason: 'a selection must stand out from the normal fill');
    expect(lstar(band), lessThan(60), reason: 'the offset is compressed, never saturated');
  });

  testWidgets('dark theme: the darker highlights of a light application move up, not into black',
      (tester) async {
    final drawer = await themedDrawer(tester, _canvasTheme(_darkFill, _darkHighlight));
    final normal = fill(drawer, _white, times: 10);

    final band = fill(drawer, _warmBand);
    final hover = fill(drawer, _warmHover);
    final selection = fill(drawer, _warmSelection);

    expect(lstar(band) - lstar(normal), inInclusiveRange(2, 8),
        reason: 'subtle banding stays subtle');
    expect(lstar(hover), greaterThan(lstar(normal) + 10),
        reason: 'a subtle hover must still show on the dark fill');
    expect(lstar(selection), greaterThan(lstar(hover) + 8),
        reason: 'the selection was further from the normal fill than the hover, so it stays further');
  });

  testWidgets('light theme: neutral fills keep the order of their distance to the normal fill',
      (tester) async {
    final drawer = await themedDrawer(tester, _canvasTheme(_lightFill, _lightHighlight));
    final normal = fill(drawer, _white, times: 10);

    final band = fill(drawer, _lightGrey);
    final selection = fill(drawer, _selectionGrey);

    expect(lstar(normal), greaterThan(lstar(band)));
    expect(lstar(band), greaterThan(lstar(selection)));
    expect(lstar(normal) - lstar(selection), greaterThan(5),
        reason: 'a selection must stand out from the normal fill');
  });

  testWidgets('the control background is the normal fill from the first fill on', (tester) async {
    final drawer = await themedDrawer(tester, _canvasTheme(_darkFill, _darkHighlight), ground: _white);

    expect(lstar(fill(drawer, _warmHover)), greaterThan(lstar(_darkFill) + 10),
        reason: 'measured against the background, not against the first fill counted');
    expect(fill(drawer, _white), _darkFill);
  });

  testWidgets('an opaque text background keeps its contrast like a fill', (tester) async {
    final drawer = await themedDrawer(tester, _canvasTheme(_darkFill, _darkHighlight));
    fill(drawer, _white, times: 10);

    drawer.state.background = _vColor(_warmSelection);

    expect(drawer.textBackgroundColor, fill(drawer, _warmSelection));
    expect(lstar(drawer.textBackgroundColor), greaterThan(lstar(_darkFill) + 10));
  });

  testWidgets('within one paint an application color always paints the same way', (tester) async {
    final drawer = await themedDrawer(tester, _canvasTheme(_darkFill, _darkHighlight));
    fill(drawer, _white, times: 5);
    _endPaint();
    await tester.pump();

    final first = fill(drawer, _warmHover);
    final last = fill(drawer, _warmHover, times: 20);

    expect(first, isNot(_darkFill));
    expect(last, first,
        reason: 'the hover outnumbering the earlier normal fill must not change it mid-paint');
  });

  for (final (mode, theme, normal, band, maxHueShift) in [
    ('dark', _canvasTheme(_darkFill, _darkHighlight), _navy, _white, 7.0),
    ('light', _canvasTheme(_lightFill, _lightHighlight), _white, _lightGrey, 8.5),
  ]) {
    testWidgets('$mode theme: a saturated hover stays near its hue and stands out on every row',
        (tester) async {
      final drawer = await themedDrawer(tester, theme);
      final normalFill = fill(drawer, normal, times: 10);
      final bandFill = fill(drawer, band);

      final hover = fill(drawer, _hoverYellow);

      expect(_hueDistance(hover, const Color(_hoverYellow)), lessThan(maxHueShift),
          reason: 'the hover stays yellow, not the highlight');
      expect(_rgbDistance(hover, normalFill), greaterThan(0.15));
      expect(_rgbDistance(hover, bandFill), greaterThan(0.15),
          reason: 'a hover must not blend with a row of the banding');
    });
  }

  testWidgets('a fill declared a hover or a selection takes the theme color for that role',
      (tester) async {
    final drawer = await themedDrawer(tester, _canvasTheme(_darkFill, _darkHighlight));
    drawer.state
      ..hoverFills = [_vrgb(_warmHover)]
      ..selectionFills = [_vrgb(_warmSelection)];
    final normal = fill(drawer, _white, times: 10);

    expect(fill(drawer, _warmHover), _roleHover);
    expect(fill(drawer, _warmSelection), _roleSelection);
    expect(lstar(fill(drawer, _warmBand)), greaterThan(lstar(normal)),
        reason: 'a fill with no declared role still keeps its contrast');
  });

  testWidgets('declared roles only apply to a themed canvas', (tester) async {
    final drawer = await themedDrawer(tester, _canvasTheme(_darkFill, _darkHighlight));
    setConfigFlags(ConfigFlags()..disable_swt_canvas_colors = false);
    drawer.state.hoverFills = [_vrgb(_warmHover)];

    expect(fill(drawer, _warmHover), const Color(_warmHover));
  });

  for (final (chart, ground, colors, minPairDistance, closerPairs) in [
    ('pie chart on a dark ground', _chartDarkGround, _pieSlices, _pieMinPairDistance,
        const <(int, int), double>{}),
    ('state bars on a light ground', _chartLightGround, _stateBars, _barsMinPairDistance,
        _closerBarPairs),
  ]) {
    testWidgets('$chart: distinct data colors stay distinct from each other and from the ground',
        (tester) async {
      final drawer = await themedDrawer(
          tester, _canvasTheme(_chartFill, _chartHighlight, text: _chartText), ground: ground);
      final groundFill = fill(drawer, ground);
      final drawn = {for (final color in colors) color: fill(drawer, color)};

      final blended = [
        for (final (i, a) in colors.indexed) ...[
          if (_rgbDistance(drawn[a]!, groundFill) < _minGroundDistance) '${_hex(a)} and the ground',
          for (final b in colors.skip(i + 1))
            if (_rgbDistance(drawn[a]!, drawn[b]!) < (closerPairs[(a, b)] ?? minPairDistance))
              '${_hex(a)} and ${_hex(b)}',
        ],
      ];
      expect(blended, isEmpty);
    });
  }

  testWidgets('data colors draw a little toward the highlight', (tester) async {
    final drawer = await themedDrawer(
        tester, _canvasTheme(_chartFill, _chartHighlight, text: _chartText),
        ground: _chartLightGround);

    expect(_offColors(_drawnOnChart, (color) => fill(drawer, color)), isEmpty);
  });

  testWidgets('a data color paints the same over any control background', (tester) async {
    final theme = _canvasTheme(_chartFill, _chartHighlight, text: _chartText);
    final onLight = await themedDrawer(tester, theme, ground: _chartLightGround);
    final light = [for (final color in _barsOnBothGrounds) fill(onLight, color)];

    final onDark = await themedDrawer(tester, theme, ground: _chartNeutralDarkGround);
    final dark = [for (final color in _barsOnBothGrounds) fill(onDark, color)];

    expect(dark, light);
  });

  testWidgets('a saturated control background takes the theme fill', (tester) async {
    final drawer = await themedDrawer(
        tester, _canvasTheme(_chartFill, _chartHighlight, text: _chartText),
        ground: _pieSlices.first);

    expect(fill(drawer, _pieSlices.first), _chartFill);
    expect(drawer.textBackgroundColor, _chartFill);
    expect(_hueDistance(fill(drawer, _pieSlices[1]), Color(_pieSlices[1])), lessThan(20),
        reason: 'any other data color stays near its hue');
  });

  testWidgets('a data color painted most often stays near its hue', (tester) async {
    final drawer = await themedDrawer(
        tester, _canvasTheme(_chartFill, _chartHighlight, text: _chartText));
    final first = fill(drawer, _pieSlices.first, times: 10);
    _endPaint();
    await tester.pump();

    expect(fill(drawer, _pieSlices.first), first);
    expect(_hueDistance(first, Color(_pieSlices.first)), lessThan(10.5));
  });

  testWidgets('a data color painted most often is the normal fill of the neutral ones',
      (tester) async {
    final drawer = await themedDrawer(
        tester, _canvasTheme(_chartFill, _chartHighlight, text: _chartText));
    final blue = fill(drawer, _commonestBlue, times: 10);

    expect(_offColors(_neutralsAfterBlue, (color) => fill(drawer, color)), isEmpty);
    expect(blue, isNot(_chartFill));
    expect(fill(drawer, _commonestBlue), blue);
  });

  testWidgets('only fills from the saturated threshold on keep their hue', (tester) async {
    final drawer = await themedDrawer(
        tester, _canvasTheme(_chartFill, _chartHighlight, text: _chartText),
        ground: _chartLightGround);

    expect(_offColors(_drawnAroundThreshold, (color) => fill(drawer, color)), isEmpty);
  });

  testWidgets('a neutral fill follows a change of the normal fill', (tester) async {
    final drawer = await themedDrawer(
        tester, _canvasTheme(_chartFill, _chartHighlight, text: _chartText));
    fill(drawer, _white, times: 5);
    final overWhite = fill(drawer, _selectionGrey);

    fill(drawer, _navy, times: 10);

    expect(fill(drawer, _selectionGrey), isNot(overWhite));
  });

  testWidgets('a data color follows a change of the theme text alone', (tester) async {
    final drawer = await themedDrawer(
        tester, _canvasTheme(_chartFill, _chartHighlight, text: _chartText),
        ground: _chartLightGround);
    final before = fill(drawer, _stateBars.first);

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(extensions: [_canvasTheme(_chartFill, _chartHighlight)]),
      home: _Ground(_vColor(_chartLightGround)),
    ));
    await tester.pumpAndSettle();
    drawer.syncContext(tester.element(find.byType(_Ground)));

    expect(fill(drawer, _stateBars.first), isNot(before));
  });

  testWidgets('the control background takes the theme fill whatever its alpha', (tester) async {
    final drawer = await themedDrawer(
        tester, _canvasTheme(_chartFill, _chartHighlight, text: _chartText),
        ground: _pieSlices.first);

    expect(fill(drawer, _pieSlices.first & 0xFFFFFF), _chartFill);
  });

  testWidgets('the theme text stays readable on every data color', (tester) async {
    final drawer = await themedDrawer(
        tester, _canvasTheme(_chartFill, _chartHighlight, text: _chartText),
        ground: _chartLightGround);
    final data = {..._pieSlices, ..._stateBars, ..._otherBars}.difference(_neutrals.toSet());

    final unreadable = [
      for (final color in data)
        if (contrastRatio(_chartText, fill(drawer, color)) < _minTextContrast) _hex(color),
    ];
    expect(unreadable, isEmpty);
  });

  // The largest hue shift of the blues, the greens and the reds, in the order of _shades.
  for (final (mode, theme, minStep, maxHueShifts) in [
    ('dark theme', _canvasTheme(_chartFill, _chartHighlight, text: _chartText), 3.0,
        [9.5, 23.5, 4.5]),
    ('light theme', _canvasTheme(_lightFill, _lightHighlight, text: _darkFill), 3.0,
        [18.0, 29.0, 8.5]),
    ('dark theme with no room for readable text', _canvasTheme(_darkFill, _darkHighlight), 0.5,
        [17.5, 28.0, 8.0]),
    ('light theme with no room for readable text', _canvasTheme(_lightFill, _lightHighlight), 0.5,
        [17.5, 29.0, 8.5]),
  ]) {
    testWidgets('$mode: shades of one hue stay near it and in order, unless declared', (tester) async {
      final drawer = await themedDrawer(tester, theme, ground: _white);

      for (final (i, (darker, lighter)) in _shades.indexed) {
        final low = fill(drawer, darker);
        final high = fill(drawer, lighter);
        expect(drawer.textBackgroundColor, high);
        expect(_hueDistance(low, Color(darker)), lessThan(maxHueShifts[i]), reason: _hex(darker));
        expect(_hueDistance(high, Color(lighter)), lessThan(maxHueShifts[i]), reason: _hex(lighter));
        expect(lstar(high) - lstar(low), greaterThan(minStep), reason: _hex(darker));
        expect((lstar(low) - lstar(theme.fillColor)).abs(), greaterThan(19.5), reason: _hex(darker));
        expect((lstar(high) - lstar(theme.fillColor)).abs(), greaterThan(19.5), reason: _hex(lighter));
      }

      drawer.state.selectionFills = [_vrgb(_shades.first.$1)];
      expect(fill(drawer, _shades.first.$1), _roleSelection);
    });
  }

  testWidgets('without disable_swt_canvas_colors the application fills pass through',
      (tester) async {
    final drawer = await themedDrawer(tester, _canvasTheme(_darkFill, _darkHighlight));
    setConfigFlags(ConfigFlags()..disable_swt_canvas_colors = false);
    fill(drawer, _navy, times: 10);

    expect(fill(drawer, _hoverYellow), const Color(_hoverYellow));
  });
}

/// Stands in for the control a GC draws on, whose background is [ground].
class _Ground extends StatefulWidget {
  const _Ground(this.ground);

  final VColor? ground;

  @override
  State<_Ground> createState() => _GroundState();
}

class _GroundState extends State<_Ground> implements GCGround {
  @override
  VColor? get swtGround => widget.ground;

  @override
  Color? get renderedGround => null;

  @override
  VColor? get unpaintedGround => null;

  @override
  bool get showsGroundAround => false;

  @override
  bool get isWindowGround => false;

  @override
  Widget build(BuildContext context) => const SizedBox();
}

/// Ends the paint in flight, as Java's gcDispose does.
void _endPaint() {
  EquoCommService.commForTesting
      .receiveBinary(channels.frame('GC/$_gcId/gcDispose', TaggedValues.encode({'fullRepaint': true})));
}

double _hueDistance(Color a, Color b) {
  final d = (HSLColor.fromColor(a).hue - HSLColor.fromColor(b).hue).abs() % 360;
  return math.min(d, 360 - d);
}

double _rgbDistance(Color a, Color b) {
  final dr = a.r - b.r, dg = a.g - b.g, db = a.b - b.b;
  return math.sqrt(dr * dr + dg * dg + db * db) / math.sqrt(3);
}

double _maxChannelDifference(Color a, Color b) =>
    [a.r - b.r, a.g - b.g, a.b - b.b].map((d) => (d * 255).abs()).reduce(math.max);

/// The colors of [expected] that [draw] draws more than one step of a channel away.
List<String> _offColors(Map<int, int> expected, Color Function(int) draw) => [
      for (final MapEntry(key: app, value: color) in expected.entries)
        if (draw(app) case final drawn when _maxChannelDifference(drawn, Color(color)) > 1)
          '${_hex(app)} drew ${_hex(drawn.toARGB32())}, not ${_hex(color)}',
    ];

VColor _vColor(int argb) => VColor()
  ..alpha = (argb >> 24) & 0xFF
  ..red = (argb >> 16) & 0xFF
  ..green = (argb >> 8) & 0xFF
  ..blue = argb & 0xFF;
