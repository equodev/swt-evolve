// A navigation that the webview cannot even start is over all the same: ProgressListener.completed
// fires for it, once, as it does for a page that fails to load. An application that keeps its
// Browser hidden until its page completes would otherwise wait for it forever.
import 'dart:async';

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

import 'support/fake_webview2.dart';
import 'support/fake_webview_platform.dart';
import 'support/sent_events.dart';

const _noCache = ['Cache-Control: no-cache, no-store, must-revalidate', 'Pragma: no-cache', 'Expires: 0'];

void main() {
  // Each test mounts its own Browser: the client keeps what it learned of a widget by its id.
  var nextId = 9501;

  setUp(() => EquoCommBase.recordSentFrames = true);

  tearDown(() {
    EquoCommBase.recordSentFrames = false;
    EquoCommService.commForTesting.clearSentFrames();
  });

  group('on Windows', () {
    late FakeWebView2 host;

    final windows = TargetPlatformVariant.only(TargetPlatform.windows);

    setUp(() {
      host = FakeWebView2();
      WebViewPlatform.instance = WindowsWebViewPlatform();
    });

    testWidgets('a hidden Browser whose WebView2 fails to start reports its setUrl completed',
        (tester) async {
      final id = nextId++;
      host.fail('createWebView', 'webview_creation_failed', 'Creating the WebView2 controller failed.');
      await _mount(tester, id, visible: false, host: host);

      _navigate(id, {'url': 'https://example.com/welcome', 'headers': _noCache, 'seq': 1});
      await _settle(tester);

      expect(_completions(id), 1, reason: 'sent: ${_sentChannels()}');
    }, variant: windows);

    testWidgets('a Browser whose webview refuses the request reports its setUrl completed',
        (tester) async {
      final id = nextId++;
      host.fail('loadRequest', 'method_failed', 'Loading the request failed.');
      await _mount(tester, id, visible: true, host: host);

      _navigate(id, {'url': 'https://example.com/welcome', 'headers': _noCache, 'seq': 1});
      await _settle(tester);

      expect(_completions(id), 1, reason: 'sent: ${_sentChannels()}');
    }, variant: windows);

    testWidgets('a Browser whose WebView2 fails to start reports its setText completed',
        (tester) async {
      final id = nextId++;
      host.fail('createWebView', 'webview_creation_failed', 'Creating the WebView2 controller failed.');
      await _mount(tester, id, visible: true, host: host);

      _navigate(id, {'text': '<p>offline</p>', 'seq': 1});
      await _settle(tester);

      expect(_completions(id), 1, reason: 'sent: ${_sentChannels()}');
    }, variant: windows);

    testWidgets('a Browser whose WebView2 fails to start reports its refresh completed',
        (tester) async {
      final id = nextId++;
      host.fail('createWebView', 'webview_creation_failed', 'Creating the WebView2 controller failed.');
      await _mount(tester, id, visible: true, host: host);
      _navigate(id, {'url': 'https://example.com/welcome', 'seq': 1});
      await _settle(tester);

      deliverTagged('Browser/$id/reload', {});
      await _settle(tester);

      expect(_completions(id), 2, reason: 'sent: ${_sentChannels()}');
    }, variant: windows);
  });

  group('with a webview that reports page events', () {
    late FakeWebViewPlatform platform;

    setUp(() {
      platform = FakeWebViewPlatform();
      WebViewPlatform.instance = platform;
    });

    testWidgets('a load the webview reports failed and then throws for completes once',
        (tester) async {
      final id = nextId++;
      platform.onLoadRequest = (_) async {
        platform.delegate!.onWebResourceError!(
            const WebResourceError(errorCode: -1, description: 'The request failed.'));
        throw Exception('The request failed.');
      };
      await _mount(tester, id, visible: true);

      _navigate(id, {'url': 'https://example.com/form', 'seq': 1});
      await _settle(tester);

      expect(_completions(id), 1, reason: 'sent: ${_sentChannels()}');
    });

    testWidgets('two loads that fail together complete once, for the newer one', (tester) async {
      final id = nextId++;
      final start = Completer<void>();
      platform.onLoadRequest = (_) => start.future;
      await _mount(tester, id, visible: true);

      _navigate(id, {'url': 'https://example.com/first', 'seq': 1});
      await tester.pump();
      _navigate(id, {'url': 'https://example.com/second', 'seq': 2});
      await tester.pump();
      start.completeError(Exception('The webview failed to start.'));
      await _settle(tester);

      expect(platform.loads, ['https://example.com/first', 'https://example.com/second']);
      expect(_completions(id), 1, reason: 'sent: ${_sentChannels()}');
    });
  });
}

Future<void> _mount(WidgetTester tester, int id, {required bool visible, FakeWebView2? host}) async {
  if (host != null) {
    tester.binding.defaultBinaryMessenger.allMessagesHandler = host.handle;
    addTearDown(() => tester.binding.defaultBinaryMessenger.allMessagesHandler = null);
  }
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: 300, child: BrowserSwt(value: _browser(id, visible))),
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

void _navigate(int id, Map<String, Object?> args) => deliverTagged('Browser/$id/navigate', args);

List<String> _sentChannels() => sentEvents().map((e) => e.$1).toList();

int _completions(int id) => _sentChannels().where((c) => c == 'Browser/$id/Progress/completed').length;

VBrowser _browser(int id, bool visible) => VBrowser()
  ..id = id
  ..style = SWT.NONE
  ..visible = visible
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 400
    ..height = 300);
