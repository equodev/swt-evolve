import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/browser.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/control.dart';
import 'package:swtflutter/src/gen/expandbar.dart';
import 'package:swtflutter/src/gen/expanditem.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/nolayout.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

/// On Linux the web view of a Browser is a native overlay, which shows only where the tree above it
/// moves it and clips it to a rectangle: under a scale or a rounded clip the plugin hides it. A
/// workbench part is drawn as a panel, so a Browser in a view or an editor must reach the screen
/// through the panel with neither, and the part's other controls must still show whole.
void main() {
  setUp(() => WebViewPlatform.instance = _FakeWebViewPlatform());

  testWidgets('a Browser in a workbench part is placed where a native overlay can show it',
      (tester) async {
    await tester.pumpWidget(_workbench());
    await tester.pump();

    final webView = tester.renderObject<RenderBox>(find.byKey(_webViewKey));
    expect(_whyOverlayHidden(webView), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('the rest of a part holding a Browser shows whole', (tester) async {
    await tester.pumpWidget(_workbench());
    await tester.pump();

    final toolbar = tester.renderObject<RenderBox>(find.byKey(const ValueKey('toolbar')));
    final shown = _visibleRect(toolbar);
    final whole = MatrixUtils.transformRect(toolbar.getTransformTo(null), Offset.zero & toolbar.size);
    expect(shown, isNotNull);
    expect(shown!.width, moreOrLessEquals(whole.width, epsilon: 0.01),
        reason: 'the control at the right edge of the part is cut off');
    expect(shown.height, moreOrLessEquals(whole.height, epsilon: 0.01),
        reason: 'the control at the top edge of the part is cut off');
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('a Browser in a bordered composite of a part is placed where it can show', (tester) async {
    await tester.pumpWidget(_workbench(bordered: true));
    await tester.pump();

    final webView = tester.renderObject<RenderBox>(find.byKey(_webViewKey));
    expect(_whyOverlayHidden(webView), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('a Browser in an expanded ExpandBar item is placed where it can show', (tester) async {
    final browser = VBrowser()
      ..id = 602
      ..style = SWT.NONE
      ..enabled = true
      ..visible = true
      ..url = 'https://example.com/'
      ..bounds = _rect(1, 30, 398, 200);
    final bar = VExpandBar()
      ..id = 600
      ..style = SWT.NONE
      ..enabled = true
      ..visible = true
      ..bounds = _rect(0, 0, 400, 300)
      ..children = [browser]
      ..items = [
        VExpandItem()
          ..id = 601
          ..text = 'Item'
          ..expanded = true
          ..height = 200
          ..control = browser,
      ];
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 400, height: 300, child: NoLayout(composite: null, children: [bar])),
      ),
    ));
    await tester.pumpAndSettle();

    final webView = tester.renderObject<RenderBox>(find.byKey(_webViewKey));
    expect(_whyOverlayHidden(webView), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('a Browser opened in a part already shown is placed where it can show', (tester) async {
    await tester.pumpWidget(_workbench(withBrowser: false));
    await tester.pump();
    await tester.pumpWidget(_workbench());
    await tester.pump();

    final webView = tester.renderObject<RenderBox>(find.byKey(_webViewKey));
    expect(_whyOverlayHidden(webView), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('a part keeps its panel gap once its Browser is gone', (tester) async {
    await tester.pumpWidget(_workbench());
    await tester.pump();
    await tester.pumpWidget(_workbench(withBrowser: false));
    await tester.pump();

    expect(_drawnWidth(tester), lessThan(964));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('where the web view is part of the tree, a part holding a Browser keeps its panel gap',
      (tester) async {
    await tester.pumpWidget(_workbench());
    await tester.pump();

    expect(_drawnWidth(tester), lessThan(964));
    // There the Browser waits on Java before it loads its URL; nothing answers here.
    await tester.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}

/// How wide the part is drawn: as wide as its bounds when it fills its slot, narrower inset by the
/// panel gap.
double _drawnWidth(WidgetTester tester) {
  final part = tester.renderObject<RenderBox>(find.byKey(const ValueKey('part')));
  final rect = MatrixUtils.transformRect(part.getTransformTo(null), Offset.zero & part.size);
  return rect.width;
}

const _webViewKey = ValueKey('web view');

VRectangle _rect(int x, int y, int w, int h) => VRectangle()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

/// A part as a workbench lays it out: the part stack fills the sash slot, its toolbar sits at the
/// top right and the Browser fills the rest.
Widget _workbench({bool withBrowser = true, bool bordered = false}) {
  final toolbar = VComposite()
    ..id = 503
    ..style = SWT.NONE
    ..enabled = true
    ..visible = true
    ..bounds = _rect(904, 0, 60, 24)
    ..children = [];
  final browser = VBrowser()
    ..id = 502
    ..style = SWT.NONE
    ..enabled = true
    ..visible = true
    ..url = 'https://example.com/'
    ..bounds = bordered ? _rect(4, 4, 956, 660) : _rect(0, 24, 964, 668);
  // A form page holding its Browser in a bordered composite, as an editor's summary page does.
  final frame = VComposite()
    ..id = 504
    ..style = SWT.BORDER
    ..enabled = true
    ..visible = true
    ..bounds = _rect(0, 24, 964, 668)
    ..children = [browser];
  final partContent = <VControl>[toolbar, if (withBrowser) bordered ? frame : browser];
  final part = VComposite()
    ..id = 501
    ..style = SWT.NONE
    ..enabled = true
    ..visible = true
    ..bounds = _rect(0, 0, 964, 692)
    ..children = partContent;
  final sash = VComposite()
    ..id = 500
    ..style = SWT.NONE
    ..enabled = true
    ..visible = true
    ..bounds = _rect(0, 0, 964, 692)
    ..children = [part];
  return EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 964,
        height: 692,
        child: SashPanelMarker(
          active: true,
          child: NoLayout(
            composite: sash,
            children: [part],
            // A composite laid out as a panel lays its own children out plainly.
            childBuilder: (control) => control.id == 501
                ? SashPanelMarker(
                    active: false,
                    child: NoLayout(
                      key: const ValueKey('part'),
                      composite: part,
                      children: partContent,
                      childBuilder: (c) => c.id == 503 ? const SizedBox.expand(key: ValueKey('toolbar')) : null,
                    ),
                  )
                : null,
          ),
        ),
      ),
    ),
  );
}

/// What the Linux web view plugin finds above [box] that makes it hide the native view, or null when
/// it shows it: the same checks it runs each time it places the view.
String? _whyOverlayHidden(RenderBox box) {
  final transform = box.getTransformTo(null);
  final tl = MatrixUtils.transformPoint(transform, Offset.zero);
  final tr = MatrixUtils.transformPoint(transform, Offset(box.size.width, 0));
  final bl = MatrixUtils.transformPoint(transform, Offset(0, box.size.height));
  final br = MatrixUtils.transformPoint(transform, Offset(box.size.width, box.size.height));
  const epsilon = 0.000001;
  final translationOnly = (tl.dy - tr.dy).abs() <= epsilon &&
      (tl.dx - bl.dx).abs() <= epsilon &&
      (tr.dx - br.dx).abs() <= epsilon &&
      (bl.dy - br.dy).abs() <= epsilon &&
      ((tr.dx - tl.dx) - box.size.width).abs() <= epsilon &&
      ((bl.dy - tl.dy) - box.size.height).abs() <= epsilon;
  if (!translationOnly) return 'scaled: ${box.size} is drawn ${tr.dx - tl.dx} x ${bl.dy - tl.dy}';
  RenderObject child = box;
  for (var ancestor = box.parent; ancestor != null && ancestor is! RenderView; ancestor = ancestor.parent) {
    if (ancestor.describeApproximatePaintClip(child) != null &&
        (ancestor is RenderClipRRect ||
            ancestor is RenderClipRSuperellipse ||
            ancestor is RenderClipOval ||
            ancestor is RenderClipPath ||
            ancestor is RenderPhysicalShape ||
            (ancestor is RenderPhysicalModel &&
                (ancestor.shape != BoxShape.rectangle ||
                    (ancestor.borderRadius != null && ancestor.borderRadius != BorderRadius.zero))))) {
      return 'clipped by a ${ancestor.runtimeType} (${ancestor.debugCreator})';
    }
    child = ancestor;
  }
  return null;
}

/// The part of [box] left inside every clip above it, in global coordinates.
Rect? _visibleRect(RenderBox box) {
  var rect = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
  RenderObject child = box;
  for (var ancestor = box.parent; ancestor != null && ancestor is! RenderView; ancestor = ancestor.parent) {
    final clip = ancestor.describeApproximatePaintClip(child);
    if (clip != null) {
      rect = rect.intersect(MatrixUtils.transformRect(ancestor.getTransformTo(null), clip));
      if (rect.isEmpty) return null;
    }
    child = ancestor;
  }
  return rect;
}

class _FakeWebViewPlatform extends WebViewPlatform {
  @override
  PlatformWebViewController createPlatformWebViewController(PlatformWebViewControllerCreationParams params) =>
      _FakeController(params);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(PlatformNavigationDelegateCreationParams params) =>
      _FakeNavigationDelegate(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(PlatformWebViewWidgetCreationParams params) =>
      _FakeWebViewWidget(params);
}

class _FakeController extends PlatformWebViewController {
  _FakeController(super.params) : super.implementation();
  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}
  @override
  Future<void> setPlatformNavigationDelegate(PlatformNavigationDelegate handler) async {}
  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams javaScriptChannelParams) async {}
  @override
  Future<void> loadRequest(LoadRequestParams params) async {}
  @override
  Future<void> loadHtmlString(String html, {String? baseUrl}) async {}
  @override
  Future<String?> currentUrl() async => null;
  @override
  Future<String?> getTitle() async => null;
  @override
  Future<void> runJavaScript(String javaScript) async {}
  @override
  Future<Object> runJavaScriptReturningResult(String javaScript) async => '';
}

class _FakeNavigationDelegate extends PlatformNavigationDelegate {
  _FakeNavigationDelegate(super.params) : super.implementation();
  @override
  Future<void> setOnNavigationRequest(NavigationRequestCallback onNavigationRequest) async {}
  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) async {}
  @override
  Future<void> setOnPageFinished(PageEventCallback onPageFinished) async {}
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
  Widget build(BuildContext context) => const SizedBox.expand(key: _webViewKey);
}
