// With the CSD placement that puts the window controls in the main toolbar, a window whose main
// toolbar is hidden draws them in the main shell's own strip, with a drag area, so it can still be
// closed, minimized and moved. Java gives that shell the strip (Sizes.ownMenuStripHeight) even with
// its menu in the OS menu bar.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/v_registry.dart';
import 'package:swtflutter/src/custom/controls_item.dart';
import 'package:swtflutter/src/custom/csd/csd_drag_view.dart';
import 'package:swtflutter/src/custom/csd/csd_state.dart';
import 'package:swtflutter/src/custom/csd/window_controls.dart';
import 'package:swtflutter/src/gen/decorations.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

import 'support/menu_bar_fixtures.dart';

Future<void> _pump(WidgetTester tester, VDecorations shell,
    {String placement = 'toolbar', String os = 'mac', bool systemMenuBar = true}) async {
  VRegistry.instance.clear();
  setConfigFlags(ConfigFlags()
    ..csd_placement = placement
    ..csd_os = os
    ..system_menu_bar = systemMenuBar);
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: SizedBox(
      width: viewportWidth,
      height: viewportHeight,
      child: DecorationsSwt<VDecorations>(value: shell),
    ),
  ));
  await tester.pump();
  await tester.pump();
}

void main() {
  setUp(() {
    resetConfigFlags();
    resetMainToolbars();
    csdMainShellId.value = 1;
  });
  tearDown(() {
    resetConfigFlags();
    csdMainShellId.value = null;
    csdFullScreen.value = false;
  });

  testWidgets('the main shell\'s own strip holds the window controls and a drag area',
      (tester) async {
    await _pump(tester, decorations(menuBar: fileMenuBar(), children: [mainToolbar(visible: false)],
        ownMenuStrip: true, menuStripHeight: 28));

    expect(find.byType(WindowControls), findsOneWidget);
    expect(find.byType(CsdDragView), findsOneWidget);
    expect(tester.getRect(find.byType(WindowControls)).left, lessThan(10),
        reason: 'leading on macOS, as in the main toolbar');
    expect(tester.getCenter(find.byType(WindowControls)).dy, lessThan(28),
        reason: 'in the strip above the client area');
  });

  testWidgets('elsewhere the controls go at the strip\'s trailing end, after the menu',
      (tester) async {
    await _pump(tester, decorations(menuBar: fileMenuBar(), children: [mainToolbar(visible: false)],
        ownMenuStrip: true, menuStripHeight: 28), os: 'windows', systemMenuBar: false);

    expect(find.byType(WindowControls), findsOneWidget);
    expect(tester.getRect(find.byType(WindowControls)).right, closeTo(viewportWidth, 1));
    expect(find.text('File'), findsOneWidget, reason: 'the menu still has the strip');
  });

  testWidgets('a shell that is not the window\'s main one draws no window controls',
      (tester) async {
    csdMainShellId.value = 99;
    await _pump(tester, decorations(menuBar: fileMenuBar(), children: [], ownMenuStrip: true,
        menuStripHeight: 28), systemMenuBar: false);

    expect(find.byType(WindowControls), findsNothing);
    expect(find.text('File'), findsOneWidget);
  });

  testWidgets('the title strip placement keeps the controls out of the shell\'s strip',
      (tester) async {
    await _pump(tester, decorations(menuBar: fileMenuBar(), children: [], ownMenuStrip: true,
        menuStripHeight: 28), placement: 'overlay', systemMenuBar: false);

    expect(find.byType(WindowControls), findsNothing);
  });

  testWidgets('a window in full screen draws no window controls, as a native one shows none',
      (tester) async {
    csdFullScreen.value = true;
    await _pump(tester, decorations(menuBar: fileMenuBar(), children: [mainToolbar(visible: false)],
        ownMenuStrip: true, menuStripHeight: 28), os: 'windows', systemMenuBar: false);

    expect(find.byType(WindowControls), findsOneWidget);
    expect(tester.getSize(find.byType(WindowControls)), Size.zero);
  });

  testWidgets('the window\'s main shell has the controls in its main toolbar', (tester) async {
    await _pump(tester, decorations(menuBar: fileMenuBar(), children: [mainToolbar(visible: true)]));

    expect(find.byType(WindowControls), findsOneWidget);
  });

  testWidgets('a workbench window drawn inside another one\'s window has none in its toolbar',
      (tester) async {
    csdMainShellId.value = 99;
    await _pump(tester, decorations(menuBar: fileMenuBar(), children: [mainToolbar(visible: true)]));

    expect(find.byType(WindowControls), findsNothing,
        reason: 'they would close, minimize and move the window around it');
  });
}
