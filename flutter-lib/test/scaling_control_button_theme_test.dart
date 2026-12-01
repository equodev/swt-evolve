// The toolbar's chevron and the scaling control's -/+ buttons take their look from
// ScalingScaleThemeExtension: one ink radius for all of them, and a disabled -/+ (at the ends of
// the range) the theme's disabled icon colour.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/custom/controls_item.dart';
import 'package:swtflutter/src/custom/scaling_control.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/theme/theme_extensions/scaling_scale_theme_extension.dart';
import 'package:swtflutter/src/theme/theme_settings/scaling_scale_theme_settings.dart';

const Color _enabled = Color(0xFF112233);
const Color _disabled = Color(0x55445566);
const double _radius = 7;

final ScalingScaleThemeExtension _theme = getScalingScaleLightTheme(
  colorScheme: const ColorScheme.light(),
).copyWith(stepIconColor: _enabled, stepIconDisabledColor: _disabled, buttonRadius: _radius);

Future<void> _pump(WidgetTester tester, Widget child, {double scale = 1.0}) async {
  setAppScaleOverride(scale);
  addTearDown(() => setAppScaleOverride(null));
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(extensions: [_theme]),
    home: Scaffold(body: Center(child: child)),
  ));
  await tester.pumpAndSettle();
}

Color? _iconColor(WidgetTester tester, IconData icon) => tester.widget<Icon>(find.byIcon(icon)).color;

InkWell _inkOf(WidgetTester tester, IconData icon) => tester.widget<InkWell>(
    find.ancestor(of: find.byIcon(icon), matching: find.byType(InkWell)).first);

void main() {
  setUp(resetConfigFlags);
  tearDown(resetConfigFlags);

  testWidgets('a disabled - or + takes the theme disabled icon colour', (tester) async {
    await _pump(tester, const ScalingScaleControl(), scale: 2.0);
    expect(_inkOf(tester, Icons.add).onTap, isNull);
    expect(_iconColor(tester, Icons.add), _disabled);
    expect(_iconColor(tester, Icons.remove), _enabled);

    setAppScaleOverride(0.5);
    await tester.pumpAndSettle();
    expect(_inkOf(tester, Icons.remove).onTap, isNull);
    expect(_iconColor(tester, Icons.remove), _disabled);
    expect(_iconColor(tester, Icons.add), _enabled);
  });

  testWidgets('the chevron and the -/+ buttons share the theme ink radius', (tester) async {
    setConfigFlags(ConfigFlags()..show_scaling_control = true);
    await _pump(tester, const ToolbarOptionalControlsRow(useBoundsLayout: true));
    expect(_inkOf(tester, Icons.chevron_left).borderRadius, BorderRadius.circular(_radius));

    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();
    expect(_inkOf(tester, Icons.chevron_right).borderRadius, BorderRadius.circular(_radius));
    expect(_inkOf(tester, Icons.add).borderRadius, BorderRadius.circular(_radius));
    expect(_inkOf(tester, Icons.remove).borderRadius, BorderRadius.circular(_radius));
  });
}
