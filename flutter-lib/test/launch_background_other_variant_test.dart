// The window's ground is the background Java opened it with, which is the system widget background
// of the variant it opened in. Once another variant is picked, that colour no longer belongs to the
// painted theme: the ground is that theme's own, or a light grey shows around a dark workbench
// wherever nothing else paints (the margins an e4 CSS gives the trimmed window).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/theme/theme_extensions/composite_theme_extension.dart';

const int _lightWidgetBackground = 0xF0F0F0;
const int _darkWidgetBackground = 0x1E1F22;

Future<Color?> _ground(WidgetTester tester, {required ThemeMode opened, required int? launch,
    String? forceTheme}) async {
  setConfigFlags(ConfigFlags()..force_theme = forceTheme);
  await tester.pumpWidget(EvolveApp(
    theme: opened,
    backgroundColor: launch,
    contentWidget: const SizedBox.expand(),
  ));
  await tester.pump();
  return tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor;
}

Color _themeGround(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(SizedBox).last)).extension<CompositeThemeExtension>()!.backgroundColor;

void main() {
  setUp(resetConfigFlags);
  tearDown(resetConfigFlags);

  testWidgets('a window opened light keeps the background it was opened with', (tester) async {
    final ground = await _ground(tester, opened: ThemeMode.light, launch: _lightWidgetBackground);
    expect(ground, const Color(0xFF000000 | _lightWidgetBackground));
  });

  testWidgets('a window opened light and switched to dark grounds in the dark theme', (tester) async {
    final ground = await _ground(tester,
        opened: ThemeMode.light, launch: _lightWidgetBackground, forceTheme: 'dark');
    expect(ground, isNot(const Color(0xFF000000 | _lightWidgetBackground)));
    expect(ground, _themeGround(tester));
    expect(ground!.computeLuminance(), lessThan(0.1));
  });

  testWidgets('a window opened dark and switched to light grounds in the light theme', (tester) async {
    final ground = await _ground(tester,
        opened: ThemeMode.dark, launch: _darkWidgetBackground, forceTheme: 'light');
    expect(ground, isNot(const Color(0xFF000000 | _darkWidgetBackground)));
    expect(ground, _themeGround(tester));
    expect(ground!.computeLuminance(), greaterThan(0.7));
  });

  testWidgets('a window opened dark keeps the background it was opened with', (tester) async {
    final ground = await _ground(tester, opened: ThemeMode.dark, launch: _darkWidgetBackground);
    expect(ground, const Color(0xFF000000 | _darkWidgetBackground));
  });

  testWidgets('a window opened with no background keeps the default ground in either variant',
      (tester) async {
    final light = await _ground(tester, opened: ThemeMode.light, launch: null, forceTheme: 'light');
    final dark = await _ground(tester, opened: ThemeMode.light, launch: null, forceTheme: 'dark');
    expect(light, const Color(0xFFF2F4F7));
    expect(dark, const Color(0xFF2C2C2C));
  });
}
