// An application may keep its Browser hidden until ProgressListener.completed fires for the page it
// loads, and show it then. On Windows, a page WebView2 loads must report completed, and once shown
// the Browser must hand WebView2 its full size.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/comm_frame.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/gen/browser.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:webview_all_windows/webview_all_windows.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

import 'delivery/support/deliver.dart';
import 'support/fake_webview2.dart';
import 'support/sent_events.dart';

const _welcome = 'https://example.com/welcome';
const _noCache = ['Cache-Control: no-cache, no-store, must-revalidate', 'Pragma: no-cache', 'Expires: 0'];

void main() {
  // Each test mounts its own Browser: the client keeps what it learned of a widget by its id.
  var nextId = 9601;
  late FakeWebView2 host;

  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  setUp(() {
    EquoCommBase.recordSentFrames = true;
    host = FakeWebView2();
    WebViewPlatform.instance = WindowsWebViewPlatform();
  });

  tearDown(() {
    EquoCommBase.recordSentFrames = false;
    EquoCommService.commForTesting.clearSentFrames();
  });

  testWidgets('a hidden Browser reports the page WebView2 loads completed', (tester) async {
    final id = nextId++;
    await _mount(tester, id, host);

    _navigate(id);
    await _settle(tester);
    await host.loadPage(_welcome);
    await _settle(tester);

    expect(host.loads, [_welcome]);
    expect(_completions(id), 1, reason: 'sent: ${_sentChannels()}');
  }, variant: windows);

  // The plugin reports a failed WebView2 call to its caller only; the calls after it go through.
  testWidgets('a hidden Browser whose navigation delegate first failed to register reports the page '
      'WebView2 loads completed', (tester) async {
    final id = nextId++;
    // One failure for the JavaScript mode the Browser sets first, one for its navigation delegate.
    host.fail('setDevToolsEnabled', 'method_failed', 'Setting the WebView2 option failed.', times: 2);
    await _mount(tester, id, host);

    _navigate(id);
    await _settle(tester);
    await host.loadPage(_welcome);
    await _settle(tester);

    expect(host.loads, [_welcome]);
    expect(_completions(id), 1, reason: 'sent: ${_sentChannels()}');
  }, variant: windows);

  testWidgets('a hidden Browser whose navigation delegate first failed to register reports its '
      'setText document completed', (tester) async {
    final id = nextId++;
    host.fail('setDevToolsEnabled', 'method_failed', 'Setting the WebView2 option failed.', times: 2);
    await _mount(tester, id, host);

    deliverTagged('Browser/$id/navigate', {'text': '<p>offline</p>', 'seq': 1});
    await _settle(tester);
    await host.loadPage('about:blank');
    await _settle(tester);

    expect(_completions(id), 1, reason: 'sent: ${_sentChannels()}');
  }, variant: windows);

  testWidgets('a Browser created hidden hands WebView2 its full size once shown', (tester) async {
    final id = nextId++;
    await _mount(tester, id, host);
    _navigate(id);
    await _settle(tester);
    await host.loadPage(_welcome);
    await _settle(tester);

    await deliverWhole(_browser(id, visible: true, seq: 10));
    await _settle(tester);

    expect(host.sizes.lastOrNull, const Size(400, 300), reason: 'sizes: ${host.sizes}');
    expect(host.surfaceAttached.lastOrNull, isTrue, reason: 'attached: ${host.surfaceAttached}');
    expect(find.text('WebView rendering failed.'), findsNothing);
  }, variant: windows);
}

Future<void> _mount(WidgetTester tester, int id, FakeWebView2 host) async {
  tester.binding.defaultBinaryMessenger.allMessagesHandler = host.handle;
  addTearDown(() => tester.binding.defaultBinaryMessenger.allMessagesHandler = null);
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: 300, child: BrowserSwt(value: _browser(id, visible: false))),
    ),
  ));
  await tester.pump();
  EquoCommService.commForTesting.clearSentFrames();
}

/// Past the Windows Browser's wait on LocationListener.changing, which nothing answers here.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.pump();
}

void _navigate(int id) =>
    deliverTagged('Browser/$id/navigate', {'url': _welcome, 'headers': _noCache, 'seq': 1});

List<String> _sentChannels() => sentEvents().map((e) => e.$1).toList();

int _completions(int id) => _sentChannels().where((c) => c == 'Browser/$id/Progress/completed').length;

VBrowser _browser(int id, {required bool visible, int seq = 0}) => VBrowser()
  ..id = id
  ..seq = seq
  ..style = SWT.NONE
  ..visible = visible
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 400
    ..height = 300);
