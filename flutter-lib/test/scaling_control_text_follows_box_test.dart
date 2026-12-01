// The scaling control sits inside the app's zoom, which grows boxes and icons but shrinks every Text
// widget back to its unzoomed size. The control's number and % have to grow with the field around
// them and with the -/+ icons, so the control keeps its proportions at every scale.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/custom/scaling_control.dart';
import 'package:swtflutter/src/impl/utils/swt_zoom_scale.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/theme/theme_settings/scaling_scale_theme_settings.dart';

/// The on-screen heights of the field's box, its % and the + icon at [scale].
Future<({double box, double text, double icon})> _heightsAt(
  WidgetTester tester,
  double scale,
) async {
  setAppScaleOverride(scale);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        extensions: [getScalingScaleLightTheme(colorScheme: const ColorScheme.light())],
      ),
      builder: (context, child) => SwtZoomScale(child: child!),
      home: const Scaffold(
        body: Align(alignment: Alignment.topLeft, child: ScalingScaleControl()),
      ),
    ),
  );
  await tester.pumpAndSettle();

  Finder inControl(Finder f) => find.descendant(of: find.byType(ScalingScaleControl), matching: f);
  final box = inControl(find.byType(DecoratedBox)).first;
  return (
    box: tester.getRect(box).height,
    text: tester.getRect(inControl(find.text('%'))).height,
    icon: tester.getRect(inControl(find.byIcon(Icons.add))).height,
  );
}

void main() {
  tearDown(() => setAppScaleOverride(null));

  testWidgets('the number grows and shrinks with its box and the -/+ icons', (tester) async {
    final plain = await _heightsAt(tester, 1.0);
    for (final scale in [0.5, 2.0]) {
      final zoomed = await _heightsAt(tester, scale);
      expect(zoomed.box, closeTo(plain.box * scale, 0.01), reason: 'box at $scale');
      expect(zoomed.icon, closeTo(plain.icon * scale, 0.01), reason: 'icon at $scale');
      expect(
        zoomed.text / zoomed.box,
        closeTo(plain.text / plain.box, 0.01),
        reason: 'text-to-box ratio at $scale',
      );
    }
  });
}
