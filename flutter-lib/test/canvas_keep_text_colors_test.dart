import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/gc.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/gcdrawer_evolve.dart';
import 'package:swtflutter/src/impl/utils/widget_utils.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/theme/theme_extensions/canvas_theme_extension.dart';

/// A themed canvas draws its text and lines in the theme's colours, except a saturated colour of the
/// application's (a link, a status) while canvas_keep_data_colors is on: it keeps its hue, at a
/// lightness readable on the theme's ground.

const _gcId = 4251;
const _darkGround = Color(0xFF1D1C1F);
const _lightGround = Color(0xFFEFECF3);
const _themeText = Color(0xFFE0E0E0);
const _themeLine = Color(0xFF909090);
const _black = 0xFF000000;
const _slate = 0xFF1F2937;
const _linkBlue = 0xFF0000FF;
const _readableBlue = 0xFF63CDF6;

CanvasThemeExtension _theme(Color ground) => CanvasThemeExtension(
      defaultWidth: 64.0,
      defaultHeight: 64.0,
      backgroundColor: ground,
      foregroundColor: _themeLine,
      fillColor: ground,
      strokeColor: _themeLine,
      lineColor: _themeLine,
      pointColor: _themeLine,
      textColor: _themeText,
      textBackgroundColor: ground,
      focusColor: _themeLine,
      gradientStartColor: _themeLine,
      gradientEndColor: ground,
      patternStartColor: _themeLine,
      patternEndColor: ground,
      imageTintColor: _themeLine,
      highlightColor: const Color(0xFFFF52A8),
      hoverFillColor: const Color(0xFF336699),
      selectionFillColor: const Color(0xFF993366),
      glyphTintMaxSide: 64,
      glyphTintChannelTolerance: 4,
    );

void main() {
  tearDown(resetConfigFlags);

  Future<GCDrawer> drawer(WidgetTester tester, {Color ground = _darkGround, bool themed = true, bool? keep}) async {
    resetConfigFlags();
    setConfigFlags(ConfigFlags()..disable_swt_canvas_colors = themed);
    final drawer = GCDrawer.embedded(
      VGC()
        ..swt = 'GC'
        ..id = _gcId,
    );
    addTearDown(drawer.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: <ThemeExtension<dynamic>>[_theme(ground)]),
        home: const SizedBox(),
      ),
    );
    drawer.syncContext(tester.element(find.byType(SizedBox)));
    drawer.state.keepDataColors = keep;
    return drawer;
  }

  Color textIn(GCDrawer drawer, int argb) {
    drawer.state.foreground = _vColor(argb);
    return drawer.textColor;
  }

  bool blueHue(Color c) => c.b > c.r && c.b > c.g;

  testWidgets('a grey or near-grey text colour takes the theme text colour', (tester) async {
    final d = await drawer(tester);

    expect(textIn(d, _black), _themeText);
    expect(textIn(d, _slate), _themeText);
  });

  testWidgets('a saturated text colour keeps its hue and becomes readable on a dark ground', (tester) async {
    final d = await drawer(tester);

    final link = textIn(d, _linkBlue);

    expect(blueHue(link), isTrue, reason: 'drawn as ${link.toARGB32().toRadixString(16)}');
    expect(contrastRatio(link, _darkGround), greaterThanOrEqualTo(kMinTextContrast - 0.1));
  });

  testWidgets('a saturated text colour readable on the ground is drawn as it is', (tester) async {
    final d = await drawer(tester);

    expect(textIn(d, _readableBlue).toARGB32(), _readableBlue);
  });

  testWidgets('on a light ground a light saturated colour is darkened to read', (tester) async {
    final d = await drawer(tester, ground: _lightGround);

    final link = textIn(d, _readableBlue);

    expect(blueHue(link), isTrue, reason: 'drawn as ${link.toARGB32().toRadixString(16)}');
    expect(contrastRatio(link, _lightGround), greaterThanOrEqualTo(kMinTextContrast - 0.1));
  });

  testWidgets('a link underline follows its text', (tester) async {
    final d = await drawer(tester);
    d.state.foreground = _vColor(_linkBlue);

    expect(d.lineColor, d.textColor);
  });

  testWidgets('with canvas_keep_data_colors off for the class, every text colour takes the theme one', (tester) async {
    final d = await drawer(tester, keep: false);

    expect(textIn(d, _linkBlue), _themeText);
  });

  testWidgets('an unthemed canvas draws the application colour unchanged', (tester) async {
    final d = await drawer(tester, themed: false);

    expect(textIn(d, _linkBlue).toARGB32(), _linkBlue);
  });
}

VColor _vColor(int argb) => VColor()
  ..alpha = (argb >> 24) & 0xFF
  ..red = (argb >> 16) & 0xFF
  ..green = (argb >> 8) & 0xFF
  ..blue = argb & 0xFF;
