// A Browser's document shows the application's scroll bars, in the current theme's colours, not
// the web engine's default ones; switching the theme restyles the document already shown.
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
import 'package:swtflutter/src/theme/theme_extensions/scrolledcomposite_theme_extension.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

import 'support/channels.dart' as channels;

const _id = 9405;

class _BrowserSwt extends BrowserSwt<VBrowser> {
  const _BrowserSwt({required super.value});

  @override
  void sendEvent(VBrowser val, int channel, VEvent? payload) {}
}

String _rgba(Color c) {
  int ch(double v) => (v * 255).round();
  return 'rgba(${ch(c.r)},${ch(c.g)},${ch(c.b)},';
}

void main() {
  late _FakeWebViewPlatform platform;

  setUp(() {
    platform = _FakeWebViewPlatform();
    WebViewPlatform.instance = platform;
  });

  Future<ScrolledCompositeThemeExtension> show(WidgetTester tester, ThemeMode mode) async {
    await tester.pumpWidget(EvolveApp(
      theme: mode,
      contentWidget: SizedBox(width: 200, height: 100, child: _BrowserSwt(value: _browser())),
    ));
    await tester.pumpAndSettle();
    // The scroll bars follow the theme once its transition has settled.
    await tester.pump(kThemeAnimationDuration * 2);
    return Theme.of(tester.element(find.byType(_BrowserSwt)))
        .extension<ScrolledCompositeThemeExtension>()!;
  }

  Iterable<WebViewUserScript> scrollbarScripts() => platform.userScripts.values.where((s) =>
      s.injectionTime == WebViewUserScriptInjectionTime.documentStart &&
      s.source.contains('::-webkit-scrollbar'));

  testWidgets('each document starts with the theme scroll bars', (tester) async {
    final theme = await show(tester, ThemeMode.dark);

    expect(scrollbarScripts(), hasLength(1),
        reason: 'no document-start script styles the scroll bars: the engine draws its own');
    final source = scrollbarScripts().single.source;
    expect(source, contains(_rgba(theme.scrollbarThumbColor)));
    expect(source, contains(_rgba(theme.scrollbarThumbHoverColor)));
    expect(source, contains('::-webkit-scrollbar-button{display:none}'));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('switching the theme restyles the shown document and the next ones', (tester) async {
    final light = await show(tester, ThemeMode.light);
    EquoCommService.commForTesting.receiveBinary(channels.frame(
        'Browser/$_id/navigate', TaggedValues.encode({'url': 'https://example.com/', 'seq': 1})));
    await tester.pump();
    platform.onPageFinished!('https://example.com/');
    await tester.pump();
    platform.scripts.clear();

    final dark = await show(tester, ThemeMode.dark);
    final darkHover = _rgba(dark.scrollbarThumbHoverColor);

    expect(darkHover, isNot(_rgba(light.scrollbarThumbHoverColor)));
    expect(scrollbarScripts(), hasLength(1), reason: 'the light theme script was not replaced');
    expect(scrollbarScripts().single.source, contains(darkHover));
    expect(platform.scripts.where((s) => s.contains(darkHover)), isNotEmpty,
        reason: 'the document already shown kept the light theme scroll bars');
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('a theme switch restyles once, with the theme it settles on', (tester) async {
    await show(tester, ThemeMode.light);
    EquoCommService.commForTesting.receiveBinary(channels.frame(
        'Browser/$_id/navigate', TaggedValues.encode({'url': 'https://example.com/', 'seq': 1})));
    await tester.pump();
    platform.onPageFinished!('https://example.com/');
    await tester.pump();
    final addedBefore = platform.addedScripts;
    platform.scripts.clear();

    final dark = await show(tester, ThemeMode.dark);

    expect(platform.addedScripts - addedBefore, 1,
        reason: 'each frame of the theme transition replaced the document-start script');
    final restyles = platform.scripts.where((s) => s.contains('::-webkit-scrollbar')).toList();
    expect(restyles, hasLength(1), reason: 'each frame of the theme transition restyled the page');
    expect(restyles.single, contains(_rgba(dark.scrollbarThumbHoverColor)));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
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
  final List<String> scripts = [];
  final Map<String, WebViewUserScript> userScripts = {};
  int _nextScript = 0;
  int get addedScripts => _nextScript;
  PageEventCallback? onPageFinished;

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
  Future<void> addJavaScriptChannel(JavaScriptChannelParams params) async {}
  @override
  Future<void> loadRequest(LoadRequestParams params) async {}
  @override
  Future<void> loadHtmlString(String html, {String? baseUrl}) async {}
  @override
  Future<String?> currentUrl() async => null;
  @override
  Future<String?> getTitle() async => null;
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
      true;
  @override
  Future<String> addUserScript(WebViewUserScript userScript) async {
    final id = 'script-${platform._nextScript++}';
    platform.userScripts[id] = userScript;
    return id;
  }

  @override
  Future<void> removeUserScript(String identifier) async => platform.userScripts.remove(identifier);
}

class _FakeNavigationDelegate extends PlatformNavigationDelegate {
  _FakeNavigationDelegate(super.params, this.platform) : super.implementation();

  final _FakeWebViewPlatform platform;

  @override
  Future<void> setOnNavigationRequest(NavigationRequestCallback onNavigationRequest) async {}
  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) async {}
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
