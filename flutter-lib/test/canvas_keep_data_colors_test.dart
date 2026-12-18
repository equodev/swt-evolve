import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/gc.dart';
import 'package:swtflutter/src/gen/rgb.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/gcdrawer_evolve.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/theme/theme_extensions/canvas_theme_extension.dart';

/// canvas_keep_data_colors off draws every fill of a themed canvas as the drawer did before
/// saturated fills kept their hue; VGC.keepDataColors overrides the global flag either way.

const _gcId = 4250;
const _lightFill = Color(0xFFEFECF3);
const _lightHighlight = Color(0xFFE0338A);
const _darkFill = Color(0xFF1D1C1F);
const _darkHighlight = Color(0xFFFF52A8);
const _navy = 0xFF1F2937;
const _hoverYellow = 0xFFFFFF00;
const _warmBand = 0xFFFCF6ED;
const _warmHover = 0xFFF6E6D6;
const _warmSelection = 0xFFDBC7B4;
const _chartFill = Color(0xFF0F1922);
const _chartHighlight = Color(0xFF63CDF6);
const _chartText = Color(0xFFE3EEF5);
const _chartDarkGround = 0xFF1E2023;
const _chartLightGround = 0xFFF8F8F8;
const _pieSlices = [
  0xFFADAD37,
  0xFF52CC29,
  0xFF37AD72,
  0xFF29A3CC,
  0xFF3737AD,
  0xFFA329CC,
  0xFFAD3772,
  0xFFAD7237,
  0xFFA3CC29,
  0xFF808080,
];
const _stateBars = [
  0xFF00C800,
  0xFF0000C8,
  0xFFC86400,
  0xFFC80064,
  0xFFC8C8C8,
  0xFFCC294E,
  0xFF29CCA6,
  0xFF29CC35,
  0xFF42CC29,
];
const _otherBars = [
  0xFFC8C800,
  0xFFC89664,
  0xFF68CC29,
  0xFFCC7429,
  0xFFCC2974,
  0xFFCC9A29,
  0xFFCCBF29,
  0xFFB3CC29,
  0xFF6829CC,
  0xFF4229CC,
  0xFFCC299A,
  0xFF29CCCC,
  0xFF29CC81,
  0xFF2935CC,
  0xFF29A6CC,
  0xFF2981CC,
  0xFF8DCC29,
  0xFF295BCC,
  0xFF8D29CC,
  0xFF29CC5B,
  0xFFCC4E29,
  0xFFB329CC,
];
const _neutrals = [0xFF808080, 0xFFC8C8C8];

const _paletteFills = [
  ..._pieSlices,
  ..._stateBars,
  ..._otherBars,
  ..._neutrals,
  _warmBand,
  _warmHover,
  _warmSelection,
  _hoverYellow,
];

CanvasThemeExtension _canvasTheme(Color fill, Color highlight, {Color text = const Color(0xFF808080)}) =>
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
      hoverFillColor: const Color(0xFF336699),
      selectionFillColor: const Color(0xFF993366),
      glyphTintMaxSide: 64,
      glyphTintChannelTolerance: 4,
    );

void main() {
  tearDown(resetConfigFlags);

  void setGlobal(bool? keep) {
    resetConfigFlags();
    setConfigFlags(
      ConfigFlags()
        ..disable_swt_canvas_colors = true
        ..canvas_keep_data_colors = keep,
    );
  }

  Future<GCDrawer> themedDrawer(WidgetTester tester, CanvasThemeExtension theme, {int? ground}) async {
    final drawer = GCDrawer.embedded(
      VGC()
        ..swt = 'GC'
        ..id = _gcId,
    );
    addTearDown(drawer.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: <ThemeExtension<dynamic>>[theme]),
        home: _Ground(ground == null ? null : _vColor(ground)),
      ),
    );
    final host = tester.element(find.byType(_Ground));
    drawer.syncContext(host);
    if (ground != null) drawer.widgetContext = host;
    return drawer;
  }

  // Draws the palette, with _hoverYellow declared a hover, after the ground or 10 navy fills.
  Map<int, int> drawPalette(GCDrawer drawer, {int? ground}) {
    drawer.state.hoverFills = [
      VRGB()
        ..red = 0xFF
        ..green = 0xFF
        ..blue = 0,
    ];
    int draw(int argb) {
      drawer.state.background = _vColor(argb);
      return drawer.fillColor.toARGB32();
    }

    final drawn = <int, int>{};
    for (var i = 0; i < 10; i++) {
      drawn[ground ?? _navy] = draw(ground ?? _navy);
    }
    for (final argb in _paletteFills) {
      drawn[argb] = draw(argb);
    }
    return drawn;
  }

  final scenarios = {
    'chartDarkGround': (_canvasTheme(_chartFill, _chartHighlight, text: _chartText), _chartDarkGround),
    'lightGround': (_canvasTheme(_lightFill, _lightHighlight), _chartLightGround),
    'darkNoGround': (_canvasTheme(_darkFill, _darkHighlight), null),
  };

  // The palette drawn under the global flag [global] with the GC's override [perClass].
  Future<Map<int, int>> drawn(
    WidgetTester tester,
    String scenario, {
    required bool? global,
    required bool? perClass,
  }) async {
    setGlobal(global);
    final (theme, ground) = scenarios[scenario]!;
    final drawer = await themedDrawer(tester, theme, ground: ground);
    drawer.state.keepDataColors = perClass;
    return drawPalette(drawer, ground: ground);
  }

  for (final scenario in scenarios.keys) {
    final recorded = _recorded[scenario]!;

    testWidgets('$scenario: turned off globally, every fill draws as before', (tester) async {
      expect(_hexMap(await drawn(tester, scenario, global: false, perClass: null)), _hexMap(recorded));
    });

    testWidgets('$scenario: turned off for the class under the global default, every fill draws as before', (
      tester,
    ) async {
      expect(_hexMap(await drawn(tester, scenario, global: true, perClass: false)), _hexMap(recorded));
      expect(_hexMap(await drawn(tester, scenario, global: null, perClass: false)), _hexMap(recorded));
    });

    testWidgets('$scenario: on by default, saturated fills keep their hue', (tester) async {
      final unset = await drawn(tester, scenario, global: null, perClass: null);

      expect(_hexMap(await drawn(tester, scenario, global: true, perClass: null)), _hexMap(unset));
      expect(
        [for (final c in _pieSlices.take(9)) unset[c] == recorded[c]],
        everyElement(isFalse),
        reason: 'a saturated pie slice draws as before',
      );
    });

    testWidgets('$scenario: turned on for the class under a global off, it draws as the default', (tester) async {
      final unset = await drawn(tester, scenario, global: null, perClass: null);

      expect(_hexMap(await drawn(tester, scenario, global: false, perClass: true)), _hexMap(unset));
    });
  }

  test('a GC with no class override follows the global flag, on when unset', () {
    setGlobal(null);
    expect(gcKeepsDataColors(null), isTrue);
    setGlobal(false);
    expect(gcKeepsDataColors(null), isFalse);
    expect(gcKeepsDataColors(true), isTrue);
    setGlobal(true);
    expect(gcKeepsDataColors(null), isTrue);
    expect(gcKeepsDataColors(false), isFalse);
  });
}

Map<String, String> _hexMap(Map<int, int> colors) => {
  for (final MapEntry(:key, :value) in colors.entries) _hex(key): _hex(value),
};

String _hex(int argb) => argb.toRadixString(16).toUpperCase().padLeft(8, '0');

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

VColor _vColor(int argb) => VColor()
  ..alpha = (argb >> 24) & 0xFF
  ..red = (argb >> 16) & 0xFF
  ..green = (argb >> 8) & 0xFF
  ..blue = argb & 0xFF;

// What the drawer painted before saturated fills kept their hue, recorded from that drawer.
const _recorded = <String, Map<int, int>>{
  'chartDarkGround': {
    0xFF1E2023: 0xFF0F1922,
    0xFFADAD37: 0xFF468AAA,
    0xFF52CC29: 0xFF4A94B6,
    0xFF37AD72: 0xFF4589A8,
    0xFF29A3CC: 0xFF4992B3,
    0xFF3737AD: 0xFF397089,
    0xFFA329CC: 0xFF458AA9,
    0xFFAD3772: 0xFF407E9B,
    0xFFAD7237: 0xFF4385A3,
    0xFFA3CC29: 0xFF4B95B6,
    0xFF808080: 0xFF3F6A8F,
    0xFF00C800: 0xFF559BB9,
    0xFF0000C8: 0xFF3F7F99,
    0xFFC86400: 0xFF4E97B6,
    0xFFC80064: 0xFF4992B1,
    0xFFC8C8C8: 0xFF45749D,
    0xFFCC294E: 0xFF458BAA,
    0xFF29CCA6: 0xFF4B95B6,
    0xFF29CC35: 0xFF4A94B5,
    0xFF42CC29: 0xFF4A94B6,
    0xFFC8C800: 0xFF569CBA,
    0xFFC89664: 0xFF4685A6,
    0xFF68CC29: 0xFF4B95B6,
    0xFFCC7429: 0xFF4891B1,
    0xFFCC2974: 0xFF468BAB,
    0xFFCC9A29: 0xFF4993B4,
    0xFFCCBF29: 0xFF4B95B6,
    0xFFB3CC29: 0xFF4B95B6,
    0xFF6829CC: 0xFF4183A0,
    0xFF4229CC: 0xFF3F7F9B,
    0xFFCC299A: 0xFF468CAB,
    0xFF29CCCC: 0xFF4B95B6,
    0xFF29CC81: 0xFF4B94B6,
    0xFF2935CC: 0xFF3F7F9C,
    0xFF29A6CC: 0xFF4992B4,
    0xFF2981CC: 0xFF478FAF,
    0xFF8DCC29: 0xFF4B95B6,
    0xFF295BCC: 0xFF4488A6,
    0xFF8D29CC: 0xFF4387A5,
    0xFF29CC5B: 0xFF4A94B6,
    0xFFCC4E29: 0xFF478DAD,
    0xFFB329CC: 0xFF458BAB,
    0xFFFCF6ED: 0xFF4678A1,
    0xFFF6E6D6: 0xFF447BA1,
    0xFFDBC7B4: 0xFF457BA0,
    0xFFFFFF00: 0xFF336699,
  },
  'lightGround': {
    0xFFF8F8F8: 0xFFEFECF3,
    0xFFADAD37: 0xFFD66EAA,
    0xFF52CC29: 0xFFDB6BA9,
    0xFF37AD72: 0xFFD468A6,
    0xFF29A3CC: 0xFFD85FA2,
    0xFF3737AD: 0xFFCF569C,
    0xFFA329CC: 0xFFD5539B,
    0xFFAD3772: 0xFFD05A9E,
    0xFFAD7237: 0xFFD15FA2,
    0xFFA3CC29: 0xFFDC72AD,
    0xFF808080: 0xFF9784B1,
    0xFF00C800: 0xFFDD60A4,
    0xFF0000C8: 0xFFD84996,
    0xFFC86400: 0xFFD9529B,
    0xFFC80064: 0xFFD84E99,
    0xFFC8C8C8: 0xFFB6A8C8,
    0xFFCC294E: 0xFFD5549C,
    0xFF29CCA6: 0xFFDB6DAA,
    0xFF29CC35: 0xFFDB6AA9,
    0xFF42CC29: 0xFFDB6BA9,
    0xFFC8C800: 0xFFDF6CAA,
    0xFFC89664: 0xFFD16FAA,
    0xFF68CC29: 0xFFDB6DAA,
    0xFFCC7429: 0xFFD75BA0,
    0xFFCC2974: 0xFFD5559C,
    0xFFCC9A29: 0xFFD963A5,
    0xFFCCBF29: 0xFFDC71AD,
    0xFFB3CC29: 0xFFDD74AE,
    0xFF6829CC: 0xFFD4519A,
    0xFF4229CC: 0xFFD4509A,
    0xFFCC299A: 0xFFD5559D,
    0xFF29CCCC: 0xFFDC6EAB,
    0xFF29CC81: 0xFFDB6BAA,
    0xFF2935CC: 0xFFD4509A,
    0xFF29A6CC: 0xFFD860A3,
    0xFF2981CC: 0xFFD6579E,
    0xFF8DCC29: 0xFFDC6FAC,
    0xFF295BCC: 0xFFD5529B,
    0xFF8D29CC: 0xFFD5529B,
    0xFF29CC5B: 0xFFDB6BA9,
    0xFFCC4E29: 0xFFD6569D,
    0xFFB329CC: 0xFFD5559C,
    0xFFFCF6ED: 0xFFEDE4EE,
    0xFFF6E6D6: 0xFFE0C4DB,
    0xFFDBC7B4: 0xFFD09BC2,
    0xFFFFFF00: 0xFF336699,
  },
  'darkNoGround': {
    0xFF1F2937: 0xFF1D1C1F,
    0xFFADAD37: 0xFFAE608A,
    0xFF52CC29: 0xFFB8618F,
    0xFF37AD72: 0xFFAD5D88,
    0xFF29A3CC: 0xFFB75D8C,
    0xFF3737AD: 0xFF854467,
    0xFFA329CC: 0xFFB04F82,
    0xFFAD3772: 0xFF9D5079,
    0xFFAD7237: 0xFFAA5683,
    0xFFA3CC29: 0xFFB9628F,
    0xFF808080: 0xFF6B6773,
    0xFF00C800: 0xFFBF6191,
    0xFF0000C8: 0xFF963D6C,
    0xFFC86400: 0xFFBC598C,
    0xFFC80064: 0xFFB85086,
    0xFFC8C8C8: 0xFF77737F,
    0xFFCC294E: 0xFFB15183,
    0xFF29CCA6: 0xFFB9618F,
    0xFF29CC35: 0xFFB8618F,
    0xFF42CC29: 0xFFB8618F,
    0xFFC8C800: 0xFFBF6393,
    0xFFC89664: 0xFFA76087,
    0xFF68CC29: 0xFFB9618F,
    0xFFCC7429: 0xFFB65A8A,
    0xFFCC2974: 0xFFB25184,
    0xFFCC9A29: 0xFFB75F8D,
    0xFFCCBF29: 0xFFB9628F,
    0xFFB3CC29: 0xFFB9628F,
    0xFF6829CC: 0xFFA34978,
    0xFF4229CC: 0xFF9B4573,
    0xFFCC299A: 0xFFB25385,
    0xFF29CCCC: 0xFFB9618F,
    0xFF29CC81: 0xFFB8618F,
    0xFF2935CC: 0xFF9D4673,
    0xFF29A6CC: 0xFFB75D8D,
    0xFF2981CC: 0xFFB45788,
    0xFF8DCC29: 0xFFB9618F,
    0xFF295BCC: 0xFFAD4D80,
    0xFF8D29CC: 0xFFAB4D7E,
    0xFF29CC5B: 0xFFB8618F,
    0xFFCC4E29: 0xFFB35586,
    0xFFB329CC: 0xFFB25184,
    0xFFFCF6ED: 0xFF797581,
    0xFFF6E6D6: 0xFF817285,
    0xFFDBC7B4: 0xFF876E83,
    0xFFFFFF00: 0xFF336699,
  },
};
