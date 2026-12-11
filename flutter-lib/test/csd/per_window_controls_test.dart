import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/custom/csd/csd_state.dart';
import 'package:swtflutter/src/custom/csd/equo_window_stub.dart';
import 'package:swtflutter/src/custom/csd/window_controls.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const shellChannel = MethodChannel('dev.equo.swt/window/7');
  const appChannel = MethodChannel(EquoWindow.channelName);
  late List<String> calls;
  late CsdWindow shell;

  setUp(() {
    calls = [];
    shell = CsdWindow(channel: shellChannel.name, widgetId: 70);
    csdMaximized.value = false;
    for (final channel in [shellChannel, appChannel]) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add('${channel.name} ${call.method}');
        return null;
      });
    }
  });

  tearDown(() {
    for (final channel in [shellChannel, appChannel]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
    shell.dispose();
  });

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(MaterialApp(
        home: CsdWindowScope(
          window: shell,
          child: const Scaffold(body: SizedBox(height: 32, child: WindowControls(osOverride: 'linux'))),
        ),
      ));

  testWidgets("a shell window's controls act on that window, not the app's", (tester) async {
    await pump(tester);

    await tester.tap(find.byTooltip('Minimize'));
    await tester.tap(find.byTooltip('Close'));
    await tester.pump();

    expect(calls, ['${shellChannel.name} minimize', '${shellChannel.name} close']);
  });

  testWidgets("a shell window's controls show that window's state", (tester) async {
    shell.maximized.value = true;
    await pump(tester);
    expect(find.byTooltip('Restore'), findsOneWidget);
    expect(csdMaximized.value, isFalse, reason: "the app's window stays as it was");
  });
}
