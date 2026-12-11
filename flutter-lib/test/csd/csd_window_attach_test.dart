import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/comm/comm_frame.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/comm/tagged_values.dart';
import 'package:swtflutter/src/custom/csd/csd_state.dart';

import '../support/channels.dart' as channels;

/// A shell's own window follows its own runner channel and its own Shell in Java, and lets go of
/// both when it closes; the application's window is untouched by either.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const shellChannel = MethodChannel('dev.equo.swt/window/7');
  const shellId = 70;
  late CsdWindow shell;

  Future<void> fromRunner(String method, Object? arguments) => messenger.handlePlatformMessage(
      shellChannel.name, shellChannel.codec.encodeMethodCall(MethodCall(method, arguments)), (_) {});

  Future<void> fromJava(bool fullScreen) {
    EquoCommService.commForTesting.receiveBinary(channels.frame(
        'Display/$shellId/WinFullScreenState', TaggedValues.encode({'fullScreen': fullScreen})));
    return pumpEventQueue();
  }

  List<String> sentChannels() => EquoCommService.commForTesting.sentFrames
      .map((f) => EquoCommBase.decodeFrame(f).$1)
      .toList();

  setUp(() {
    EquoCommBase.recordSentFrames = true;
    EquoCommService.commForTesting.clearSentFrames();
    csdWindowActive.value = true;
    csdFullScreen.value = false;
    shell = CsdWindow(channel: shellChannel.name, widgetId: shellId)..attach();
  });

  tearDown(() {
    shell
      ..detach()
      ..dispose();
  });

  test("the runner's focus and full screen reach that window alone", () async {
    await fromRunner('active', false);
    await fromRunner('fullScreen', true);

    expect(shell.active.value, isFalse);
    expect(csdWindowActive.value, isTrue);
    expect(sentChannels(), ['Display/$shellId/WinDidEnterFullScreen']);
  });

  test("Java's full-screen state for the shell reaches that window alone", () async {
    await fromJava(true);

    expect((shell.fullScreen.value, shell.maximized.value), (true, true));
    expect(csdFullScreen.value, isFalse);
  });

  test('a detached window hears neither the runner nor Java', () async {
    shell.detach();

    await fromRunner('active', false);
    await fromJava(true);

    expect(shell.active.value, isTrue);
    expect(shell.fullScreen.value, isFalse);
    expect(sentChannels(), isEmpty);
  });
}
