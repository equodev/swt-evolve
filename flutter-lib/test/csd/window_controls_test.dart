import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/custom/csd/csd_state.dart';
import 'package:swtflutter/src/custom/csd/window_controls.dart';

void main() {
  // Records which window operation a control invoked.
  late List<String> calls;
  late WindowControlActions actions;

  setUp(() {
    csdMaximized.value = false;
    calls = [];
    actions = WindowControlActions(
      onMinimize: () => calls.add('min'),
      onMaxRestore: (max) => calls.add(max ? 'maximize' : 'restore'),
      onClose: () => calls.add('close'),
      onFullScreen: (on) => calls.add(on ? 'fullscreen' : 'exitfullscreen'),
    );
  });

  Future<void> pump(WidgetTester tester, String os) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            height: 32,
            child: WindowControls(osOverride: os, actions: actions),
          ),
        ),
      ),
    ));
  }

  for (final os in ['mac', 'windows', 'linux']) {
    group('$os controls', () {
      // mac traffic lights have no Tooltip and are keyed by their label; win/linux use Tooltips.
      Finder ctl(String label) =>
          os == 'mac' ? find.byKey(ValueKey(label)) : find.byTooltip(label);

      testWidgets('minimize / maximize / close fire the right action', (tester) async {
        await pump(tester, os);

        await tester.tap(ctl('Minimize'));
        // The mac green button enters full screen; elsewhere the middle control maximizes.
        await tester.tap(ctl(os == 'mac' ? 'Enter Full Screen' : 'Maximize'));
        await tester.tap(ctl('Close'));
        await tester.pump();

        expect(calls, ['min', os == 'mac' ? 'fullscreen' : 'maximize', 'close']);
      });

      testWidgets('reflects maximized state from csdMaximized', (tester) async {
        csdMaximized.value = true;
        await pump(tester, os);
        // When maximized, the middle control offers to restore; on mac the green light still
        // offers full screen, which a maximized window is not in.
        expect(ctl(os == 'mac' ? 'Enter Full Screen' : 'Restore'), findsOneWidget);
      });
    });
  }
}
