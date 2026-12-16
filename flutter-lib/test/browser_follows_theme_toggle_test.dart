// A Browser shows a document the application built for the variant it chose its colours for, so
// when the main toolbar's light/dark button paints the other variant on this client, the document's
// colours follow it as the application's other colours do; a page that declares no scheme is left
// alone.
import 'dart:convert';
import 'dart:math' as math;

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
import 'package:swtflutter/src/impl/browser_color_remap_style.dart';
import 'package:swtflutter/src/impl/utils/theme_mode_override.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

import 'support/channels.dart' as channels;

const _id = 9406;

class _BrowserSwt extends BrowserSwt<VBrowser> {
  const _BrowserSwt({required super.value});

  @override
  void sendEvent(VBrowser val, int channel, VEvent? payload) {}
}

const _lightDocument = '[content~="light" i]:not([content~="dark" i])';

/// The lightness a grey of lightness [l] is shown with under the CSS filter chain in [css].
double _filtered(String css, double l) {
  final filter = RegExp(r'html:has\([^{]*\)\{filter:([^!]*)!important\}').firstMatch(css)!.group(1)!;
  var x = l;
  for (final m in RegExp(r'([a-z-]+)\(([-0-9.]+)(?:deg)?\)').allMatches(filter)) {
    final v = double.parse(m.group(2)!);
    switch (m.group(1)) {
      case 'invert':
        x = v * (1 - x) + (1 - v) * x;
      case 'hue-rotate':
        break; // a grey has no hue
      case 'brightness':
        x = x * v;
      case 'contrast':
        x = (x - 0.5) * v + 0.5;
    }
    x = math.min(1, math.max(0, x));
  }
  return x;
}

/// The stylesheet a document style script puts in the document.
String _cssOf(String script) {
  final start = script.lastIndexOf('})(');
  if (start < 0 || !script.endsWith(');')) return '';
  return jsonDecode(script.substring(start + 3, script.length - 2)) as String;
}

double _lightness(Color c) => HSLColor.fromColor(c).lightness;

void main() {
  late _FakeWebViewPlatform platform;

  setUp(() {
    platform = _FakeWebViewPlatform();
    WebViewPlatform.instance = platform;
    themeModeOverride.value = null;
  });

  tearDown(() => themeModeOverride.value = null);

  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.pump(kThemeAnimationDuration * 2);
  }

  Future<void> showLight(WidgetTester tester) async {
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: SizedBox(width: 200, height: 100, child: _BrowserSwt(value: _browser())),
    ));
    await settle(tester);
    EquoCommService.commForTesting.receiveBinary(channels.frame(
        'Browser/$_id/navigate', TaggedValues.encode({'url': 'https://example.com/', 'seq': 1})));
    await tester.pump();
    platform.onPageFinished!('https://example.com/');
    await tester.pump();
  }

  Iterable<String> documentStartStyles() => platform.userScripts.values
      .where((s) =>
          s.injectionTime == WebViewUserScriptInjectionTime.documentStart &&
          s.source.contains('::-webkit-scrollbar'))
      .map((s) => _cssOf(s.source));

  testWidgets('the light/dark button moves a light document to the dark theme', (tester) async {
    await showLight(tester);
    expect(documentStartStyles().single, isNot(contains('hue-rotate')),
        reason: 'a document is remapped while the application paints its own variant');
    final lightTheme = Theme.of(tester.element(find.byType(_BrowserSwt)));
    platform.scripts.clear();

    themeModeOverride.value = ThemeMode.dark;
    await settle(tester);
    final darkTheme = Theme.of(tester.element(find.byType(_BrowserSwt)));

    final style = documentStartStyles().single;
    expect(style, contains(_lightDocument),
        reason: 'the documents that start after the switch keep the light colours they were built with');
    expect(platform.scripts.map(_cssOf).where((s) => s.contains(_lightDocument)), isNotEmpty,
        reason: 'the document already shown keeps the light colours it was built with');
    expect(style, contains('video,canvas,iframe){filter:brightness'),
        reason: 'pictures are not to be inverted with the document');

    final css = platform.scripts.map(_cssOf).lastWhere((s) => s.contains(_lightDocument));
    final fromGround = _lightness(lightTheme.colorScheme.surface);
    final fromText = _lightness(lightTheme.colorScheme.onSurface);
    expect(_filtered(css, fromGround), closeTo(_lightness(darkTheme.colorScheme.surface), 0.01),
        reason: 'the light ground is not shown as the dark theme ground');
    expect(_filtered(css, fromText), closeTo(_lightness(darkTheme.colorScheme.onSurface), 0.01),
        reason: 'the light text is not shown as the dark theme text');
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('the document changes colour with the application, not after it settles',
      (tester) async {
    await showLight(tester);
    platform.scripts.clear();

    themeModeOverride.value = ThemeMode.dark;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(platform.scripts.map(_cssOf).where((s) => s.contains(_lightDocument)), isNotEmpty,
        reason: 'the document waited for the theme animation to end before changing colour');
    expect(platform.scripts.map(_cssOf).last, contains('transition:filter'),
        reason: 'the document jumps to its new colours instead of fading with the application');
    await settle(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('switching back shows the document as the application built it', (tester) async {
    await showLight(tester);
    themeModeOverride.value = ThemeMode.dark;
    await settle(tester);
    platform.scripts.clear();

    themeModeOverride.value = ThemeMode.light;
    await settle(tester);

    expect(documentStartStyles().single, isNot(contains('hue-rotate')));
    final restyles = platform.scripts.map(_cssOf).where((s) => s.isNotEmpty);
    expect(restyles, isNotEmpty, reason: 'the document already shown kept the remap');
    expect(restyles.last, isNot(contains('hue-rotate')));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  group('the remap stylesheet', () {
    const lightToDark = (from: (ground: 0.98, text: 0.10), to: (ground: 0.12, text: 0.90));
    List<String> rules(String css) =>
        css.split('}').where((r) => r.isNotEmpty).map((r) => '$r}').toList();

    test('moves only a document that declares the one scheme', () {
      final moving = rules(browserColorRemapCss(lightToDark)).where((r) => r.contains('filter:invert'));
      expect(moving, hasLength(1));
      expect(moving.single, contains(_lightDocument),
          reason: 'a page that declares both schemes, or none, is shown as it is');
    });

    test('icons and drawings change with the document, pictures keep their colours', () {
      final kept = rules(browserColorRemapCss(lightToDark))
          .where((r) => r.contains('filter:brightness'))
          .single;
      final selector = kept.substring(0, kept.indexOf('{filter'));
      expect(selector, contains('img'), reason: 'a photo keeps its colours');
      expect(selector, contains(':not([src*=".svg" i])'),
          reason: 'an SVG icon drawn for the light ground disappears on the dark one');
      expect(selector, contains(':not([src^="data:image/svg" i])'),
          reason: 'an inline SVG data icon drawn for the light ground disappears on the dark one');
      expect(RegExp(r'[(,]svg[,)]').hasMatch(selector), isFalse,
          reason: 'an SVG drawing in the page is drawn for its ground, and a nested one would be '
              'inverted twice');
    });

    test("the fade does not override the page's own transitions", () {
      for (final css in [browserColorRemapCss(null), browserColorRemapCss(lightToDark)]) {
        final fades = rules(css).where((r) => r.contains('transition:'));
        expect(fades, isNotEmpty);
        for (final fade in fades) {
          expect(fade, startsWith(':where('), reason: 'the fade must have no specificity');
          expect(fade, isNot(contains('[name="color-scheme" i])')),
              reason: 'a page that declares both schemes keeps its transitions');
        }
      }
    });
  });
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
