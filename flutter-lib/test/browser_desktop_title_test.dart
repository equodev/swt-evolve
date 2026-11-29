// On the desktop a Browser fires a TitleEvent with its page's title as soon as the page's title is
// parsed or, failing that, once the page has loaded, and again each time the page changes it, as
// SWT's Browser does.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/comm/tagged_values.dart';
import 'package:swtflutter/src/gen/browser.dart';
import 'package:swtflutter/src/gen/event.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/widgets.dart' show wireChannelNames;
import 'package:webview_platform_interface/webview_platform_interface.dart';

import 'support/channels.dart' as channels;

const _id = 9402;

class _CapturingBrowserSwt extends BrowserSwt<VBrowser> {
  const _CapturingBrowserSwt({required super.value, required this.titles});

  final List<String?> titles;

  @override
  void sendEvent(VBrowser val, int channel, VEvent? payload) {
    if (wireChannelNames[channel] == 'Title/changed') titles.add(payload?.text);
  }
}

void _navigate(Map<String, Object?> args) => EquoCommService.commForTesting
    .receiveBinary(channels.frame('Browser/$_id/navigate', TaggedValues.encode(args)));

void main() {
  late _FakeWebViewPlatform platform;
  late List<String?> titles;

  setUp(() {
    platform = _FakeWebViewPlatform();
    WebViewPlatform.instance = platform;
    titles = [];
  });

  Future<void> loadPage(WidgetTester tester, String title) async {
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
            width: 200,
            height: 100,
            child: _CapturingBrowserSwt(value: _browser(), titles: titles)),
      ),
    ));
    await tester.pump();
    _navigate({'url': 'https://example.com/', 'seq': 1});
    await tester.pump();
    platform.title = title;
    platform.onPageStarted!('https://example.com/');
    platform.onPageFinished!('https://example.com/');
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('a loaded page fires its title', (tester) async {
    await loadPage(tester, 'Sponsor the Eclipse IDE');

    expect(titles, ['Sponsor the Eclipse IDE']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a page that changes its title after load fires each new title', (tester) async {
    await loadPage(tester, 't0');

    expect(platform.scripts.where((s) => s.contains(platform.titleChannel ?? '\u0000')), isNotEmpty,
        reason: 'the page was never told to report its title changes');
    platform.channels[platform.titleChannel]!(const JavaScriptMessage(message: 't1'));
    platform.channels[platform.titleChannel]!(const JavaScriptMessage(message: 't1'));
    platform.channels[platform.titleChannel]!(const JavaScriptMessage(message: 't2'));
    await tester.pump();

    expect(titles, ['t0', 't1', 't2']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a page fires its title once parsed, before it finishes loading', (tester) async {
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: SizedBox(
          width: 200, height: 100, child: _CapturingBrowserSwt(value: _browser(), titles: titles)),
    ));
    await tester.pump();

    final atStart = platform.userScripts.where((s) =>
        s.injectionTime == WebViewUserScriptInjectionTime.documentStart &&
        s.source.contains(platform.titleChannel ?? '\u0000'));
    expect(atStart, isNotEmpty,
        reason: 'no script reports the title as the document starts, so it waits for load');

    _navigate({'url': 'https://example.com/', 'seq': 1});
    await tester.pump();
    platform.onPageStarted!('https://example.com/');
    platform.channels[platform.titleChannel]!(const JavaScriptMessage(message: 'Early'));
    await tester.pump();

    expect(titles, ['Early']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}

VBrowser _browser() => VBrowser()
  ..id = _id
  ..style = SWT.NONE
  ..visible = true
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 200
    ..height = 100);

class _FakeWebViewPlatform extends WebViewPlatform {
  String? title;
  final List<String> scripts = [];
  final List<WebViewUserScript> userScripts = [];
  final Map<String, void Function(JavaScriptMessage)> channels = {};
  PageEventCallback? onPageStarted;
  PageEventCallback? onPageFinished;

  /// The channel registered for title changes: the one that is not BrowserFunction's.
  String? get titleChannel =>
      channels.keys.where((n) => n != 'EquoBrowserFunction').firstOrNull;

  @override
  PlatformWebViewController createPlatformWebViewController(
          PlatformWebViewControllerCreationParams params) =>
      _FakeController(params, this);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
          PlatformNavigationDelegateCreationParams params) =>
      _FakeNavigationDelegate(params, this);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
          PlatformWebViewWidgetCreationParams params) =>
      _FakeWebViewWidget(params);
}

class _FakeController extends PlatformWebViewController {
  _FakeController(super.params, this.platform) : super.implementation();

  final _FakeWebViewPlatform platform;

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}
  @override
  Future<void> setPlatformNavigationDelegate(PlatformNavigationDelegate handler) async {}
  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams params) async =>
      platform.channels[params.name] = params.onMessageReceived;
  @override
  Future<void> loadRequest(LoadRequestParams params) async {}
  @override
  Future<void> loadHtmlString(String html, {String? baseUrl}) async {}
  @override
  Future<String?> currentUrl() async => null;
  @override
  Future<String?> getTitle() async => platform.title;
  @override
  Future<bool> canGoBack() async => false;
  @override
  Future<bool> canGoForward() async => false;
  @override
  Future<void> runJavaScript(String javaScript) async => platform.scripts.add(javaScript);
  @override
  Future<Object> runJavaScriptReturningResult(String javaScript) async => '';
  @override
  Future<bool> isUserScriptInjectionSupported(WebViewUserScriptInjectionTime injectionTime) async =>
      injectionTime == WebViewUserScriptInjectionTime.documentStart;
  @override
  Future<String> addUserScript(WebViewUserScript userScript) async {
    platform.userScripts.add(userScript);
    return 'script-${platform.userScripts.length}';
  }
}

class _FakeNavigationDelegate extends PlatformNavigationDelegate {
  _FakeNavigationDelegate(super.params, this.platform) : super.implementation();

  final _FakeWebViewPlatform platform;

  @override
  Future<void> setOnNavigationRequest(NavigationRequestCallback onNavigationRequest) async {}
  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) async =>
      platform.onPageStarted = onPageStarted;
  @override
  Future<void> setOnPageFinished(PageEventCallback onPageFinished) async =>
      platform.onPageFinished = onPageFinished;
  @override
  Future<void> setOnProgress(ProgressCallback onProgress) async {}
  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback onWebResourceError) async {}
  @override
  Future<void> setOnUrlChange(UrlChangeCallback onUrlChange) async {}
  @override
  Future<void> setOnHttpAuthRequest(HttpAuthRequestCallback onHttpAuthRequest) async {}
  @override
  Future<void> setOnHttpError(HttpResponseErrorCallback onHttpError) async {}
}

class _FakeWebViewWidget extends PlatformWebViewWidget {
  _FakeWebViewWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
