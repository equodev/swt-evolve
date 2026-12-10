// The optional controls row (the controls an app adds, the scaling control) renders at the trailing
// end of the main toolbar on the Flutter side only. Java reserves room for it in
// DartMainToolbar.widthReserve() so the trim layout never hands that strip to a contribution —
// and a reserve is only correct while both sides agree on the number.
//
// This pins the collapsed width the Java constant assumes:
// dev.equo.swt.size.ToolbarControlsSizes.COLLAPSED_WIDTH.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/custom/controls_item.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/utils/translucent_window_native.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

/// Keep in sync with ToolbarControlsSizes.COLLAPSED_WIDTH.
const double _collapsedWidth = 26;

/// Keep in sync with ToolbarControlsSizes.THEME_MODE_WIDTH.
const double _themeModeWidth = 26;

/// Keep in sync with ToolbarControlsSizes.TRANSLUCENCY_WIDTH; reserved where
/// DisplayBridge.supportsTranslucentWindow().
final double _translucencyWidth = translucentWindowSupported ? 26 : 0;

ConfigFlags _withoutAppearance() => ConfigFlags()..disable_appearance_toggles = true;

Future<double> _rowWidth(WidgetTester tester, ConfigFlags flags) async {
  setConfigFlags(flags);
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: const Align(
      alignment: Alignment.topLeft,
      child: ToolbarOptionalControlsRow(useBoundsLayout: true),
    ),
  ));
  await tester.pump();
  final finder = find.byType(ToolbarOptionalControlsRow);
  return tester.getSize(finder).width;
}

void main() {
  setUp(resetConfigFlags);
  tearDown(resetConfigFlags);

  testWidgets('the collapsed row is exactly the width Java reserves', (tester) async {
    final width = await _rowWidth(tester, _withoutAppearance()..show_scaling_control = true);

    expect(width, _collapsedWidth,
        reason: 'ToolbarControlsSizes.COLLAPSED_WIDTH must match what this actually renders');
  });

  testWidgets('a control an app adds reserves the same chevron', (tester) async {
    // Every control shares one chevron, which is why a single Java constant covers any of them.
    toolbarControls.add(ToolbarControl(shown: (_) => true, builder: (_) => const SizedBox(width: 40)));
    addTearDown(toolbarControls.clear);
    final width = await _rowWidth(tester, _withoutAppearance());

    expect(width, _collapsedWidth);
  });

  testWidgets('a control an app adds shows only under the flags it names', (tester) async {
    toolbarControls.add(ToolbarControl(shown: (_) => false, builder: (_) => const SizedBox(width: 40)));
    addTearDown(toolbarControls.clear);
    final width = await _rowWidth(tester, _withoutAppearance());

    expect(width, 0);
  });

  testWidgets('the appearance buttons show by default, in the width Java reserves for them', (tester) async {
    final width = await _rowWidth(tester, ConfigFlags());

    expect(width, _themeModeWidth + _translucencyWidth,
        reason: 'ToolbarControlsSizes.THEME_MODE_WIDTH and TRANSLUCENCY_WIDTH must match what this renders');
  });

  testWidgets('the translucency button shows whether or not the window opens translucent', (tester) async {
    final width = await _rowWidth(tester, ConfigFlags()..translucent_window = true);

    expect(width, _themeModeWidth + _translucencyWidth);
  });

  testWidgets('the appearance buttons sit beside the chevron', (tester) async {
    final width = await _rowWidth(tester, ConfigFlags()..show_scaling_control = true);

    expect(width, _collapsedWidth + _themeModeWidth + _translucencyWidth);
  });

  testWidgets('with no control and the appearance buttons left out the row takes no width at all', (tester) async {
    final width = await _rowWidth(tester, _withoutAppearance());

    expect(width, 0, reason: 'nothing to reserve when no build flag asked for these controls');
  });
}
