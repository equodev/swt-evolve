// A webview platform for widget tests of the desktop Browser: it records what the Browser asks of
// its web view and lets the test play the page's side.
import 'package:flutter/widgets.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

class FakeWebViewPlatform extends WebViewPlatform {
  String? title;
  final List<String> scripts = [];
  final List<WebViewUserScript> userScripts = [];
  final Map<String, void Function(JavaScriptMessage)> channels = {};
  PageEventCallback? onPageStarted;
  PageEventCallback? onPageFinished;

  /// What runJavaScript throws, as the platform does for a script that throws; null runs it.
  Object? scriptError;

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

  final FakeWebViewPlatform platform;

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
  Future<void> runJavaScript(String javaScript) async {
    platform.scripts.add(javaScript);
    final error = platform.scriptError;
    if (error != null) throw error;
  }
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

  final FakeWebViewPlatform platform;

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
