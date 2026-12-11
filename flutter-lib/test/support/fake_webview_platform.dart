// A webview platform for widget tests of the desktop Browser: it records what the Browser asks of
// its web view and lets the test play the page's side.
import 'package:flutter/widgets.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

class FakeWebViewPlatform extends WebViewPlatform {
  String? title;
  final List<String> scripts = [];
  final List<WebViewUserScript> userScripts = [];
  final Map<String, void Function(JavaScriptMessage)> channels = {};

  /// The URLs given to `loadRequest`, and 'html' for each `loadHtmlString`.
  final List<String> loads = [];

  /// Runs in each `loadRequest` once it is recorded: what it throws, the load throws.
  Future<void> Function(LoadRequestParams params)? onLoadRequest;

  /// What runJavaScript throws, as the platform does for a script that throws; null runs it.
  Object? scriptError;

  /// The navigation delegate the last controller was given.
  FakeNavigationDelegate? delegate;

  PageEventCallback? get onPageStarted => delegate?.onPageStarted;
  PageEventCallback? get onPageFinished => delegate?.onPageFinished;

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
      FakeNavigationDelegate(params);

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
  Future<void> setPlatformNavigationDelegate(PlatformNavigationDelegate handler) async =>
      platform.delegate = handler as FakeNavigationDelegate;
  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams params) async =>
      platform.channels[params.name] = params.onMessageReceived;
  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    platform.loads.add('${params.uri}');
    await platform.onLoadRequest?.call(params);
  }

  @override
  Future<void> loadHtmlString(String html, {String? baseUrl}) async => platform.loads.add('html');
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

/// Keeps the callbacks the Browser registers, for a test to call.
class FakeNavigationDelegate extends PlatformNavigationDelegate {
  FakeNavigationDelegate(super.params) : super.implementation();

  PageEventCallback? onPageStarted;
  PageEventCallback? onPageFinished;
  WebResourceErrorCallback? onWebResourceError;

  @override
  Future<void> setOnNavigationRequest(NavigationRequestCallback onNavigationRequest) async {}
  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) async =>
      this.onPageStarted = onPageStarted;
  @override
  Future<void> setOnPageFinished(PageEventCallback onPageFinished) async =>
      this.onPageFinished = onPageFinished;
  @override
  Future<void> setOnProgress(ProgressCallback onProgress) async {}
  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback onWebResourceError) async =>
      this.onWebResourceError = onWebResourceError;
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
