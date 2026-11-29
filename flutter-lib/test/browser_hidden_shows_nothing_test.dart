import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/browser.dart';
import 'package:swtflutter/src/gen/canvas.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/control.dart';
import 'package:swtflutter/src/gen/ctabfolder.dart';
import 'package:swtflutter/src/gen/ctabitem.dart';
import 'package:swtflutter/src/gen/expandbar.dart';
import 'package:swtflutter/src/gen/expanditem.dart';
import 'package:swtflutter/src/gen/group.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/utils/out_of_sight.dart' show browserHiddenStaysPainted;
import 'package:webview_platform_interface/webview_platform_interface.dart';

import 'delivery/support/deliver.dart';

/// A Browser hidden with setVisible(false) shows nothing, as natively, and shown again it shows the
/// same page: its web view stays mounted, so the page is neither recreated nor reloaded.
///
/// Hidden, its web view is still painted, at one nearly transparent pixel: on web the iframe joins
/// the page only once painted, so a Browser hidden before its first load would never load it. On
/// the web the same holds for a Browser in a hidden page, Group, folder or ExpandBar.
void main() {
  late _FakeWebViewPlatform platform;

  setUp(() {
    platform = _FakeWebViewPlatform();
    _PlatformView.mounts = 0;
    WebViewPlatform.instance = platform;
  });

  testWidgets('a Browser created hidden still paints its web view, invisibly', (tester) async {
    await tester.pumpWidget(_app(_browser(visible: false)));
    await tester.pump();
    await _expectPaintedInvisibly(tester);
    expect(platform.loads, ['https://example.com/'], reason: 'a Browser created hidden loaded nothing');

    await deliverWhole(_browser(visible: true, seq: 10));
    await tester.pump();
    expect(_WebViewPainter.lastSize, const Size(200, 100));
    expect(_PlatformView.mounts, 1, reason: 'showing the Browser remounted its web view');
    expect(platform.loads, ['https://example.com/'], reason: 'showing the Browser reloaded its page');
  });

  testWidgets('a hidden Browser shows nothing and keeps its page for when it is shown',
      (tester) async {
    await tester.pumpWidget(_app(_browser(visible: true)));
    await tester.pump();
    expect(await _paintsAfterRepaint(tester), greaterThan(0));
    expect(_WebViewPainter.lastSize, const Size(200, 100));
    final loads = List.of(platform.loads);
    expect(loads, ['https://example.com/']);

    await deliverWhole(_browser(visible: false, seq: 10));
    await tester.pump();
    await _expectPaintedInvisibly(tester);

    await deliverWhole(_browser(visible: true, seq: 20));
    await tester.pump();
    expect(await _paintsAfterRepaint(tester), greaterThan(0));
    expect(_WebViewPainter.lastSize, const Size(200, 100));
    expect(platform.controllers, 1, reason: 'showing the Browser again recreated its web view');
    expect(_PlatformView.mounts, 1, reason: 'hiding the Browser unmounted its web view');
    expect(platform.loads, loads, reason: 'showing the Browser again reloaded its page');
  });

  // Natively a Browser loads in a tab that is not selected, whose page Composite is hidden: Eclipse
  // names its notification tabs after the titles of pages nobody has looked at yet.
  testWidgets('a Browser in a tab that is not selected loads its page, out of sight, on the web',
      (tester) async {
    browserHiddenStaysPainted = true;
    addTearDown(() => browserHiddenStaysPainted = kIsWeb);
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: SizedBox(
        width: 400,
        height: 300,
        child: CTabFolderSwt<VCTabFolder>(value: _folder(selection: 0)),
      ),
    ));
    await tester.pumpAndSettle();
    _drainPaintExceptions(tester);

    expect(platform.loads, ['https://example.com/'],
        reason: 'the Browser in the tab that is not selected loaded nothing');
    expect(await _paintsAfterRepaint(tester), greaterThan(0),
        reason: 'the Browser in the tab that is not selected left its web view out of the scene');
    expect(_subPixelClip(tester), isNotNull,
        reason: 'the tab that is not selected shows its page');
    expect(
        find.byWidgetPredicate((w) => w is CanvasSwt && w.value.id == _otherCanvasId), findsNothing,
        reason: 'a hidden page with no Browser in it is still built');

    await deliverWhole(_folder(selection: 1, seq: 10));
    await tester.pumpAndSettle();
    _drainPaintExceptions(tester);
    expect(_subPixelClip(tester), isNull, reason: 'the selected tab hides its page');
    final page = find.byWidgetPredicate((w) => w is CompositeSwt && w.value.id == 2002);
    final inPage = find
        .descendant(of: page, matching: find.byWidgetPredicate((_) => true))
        .evaluate()
        .map((e) => e.renderObject)
        .toSet();
    expect(
        tester.hitTestOnBinding(tester.getCenter(page)).path.any((e) => inPage.contains(e.target)),
        isTrue,
        reason: 'the selected tab takes no pointer in its page');
    expect(_PlatformView.mounts, 1, reason: 'selecting the tab remounted its web view');
    expect(platform.loads, ['https://example.com/'], reason: 'selecting the tab reloaded its page');
  });

  testWidgets('a Browser in a tab that is not selected loads its page on desktop', (tester) async {
    browserHiddenStaysPainted = false;
    addTearDown(() => browserHiddenStaysPainted = kIsWeb);
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: SizedBox(
        width: 400,
        height: 300,
        child: CTabFolderSwt<VCTabFolder>(value: _folder(selection: 0)),
      ),
    ));
    await tester.pumpAndSettle();
    _drainPaintExceptions(tester);

    expect(platform.loads, ['https://example.com/'],
        reason: 'the Browser in the tab that is not selected loaded nothing');
    expect(await _paintsAfterRepaint(tester), 0,
        reason: 'the Browser in the tab that is not selected paints its native view');
    expect(
        find.byWidgetPredicate((w) => w is CanvasSwt && w.value.id == _otherCanvasId), findsNothing,
        reason: 'a hidden page with no Browser in it is still built');

    await deliverWhole(_folder(selection: 1, seq: 10));
    await tester.pumpAndSettle();
    _drainPaintExceptions(tester);
    expect(await _paintsAfterRepaint(tester), greaterThan(0),
        reason: 'the selected tab paints no web view');
    expect(platform.controllers, 1, reason: 'selecting the tab recreated its web view');
    expect(_PlatformView.mounts, 1, reason: 'selecting the tab remounted its web view');
    expect(platform.loads, ['https://example.com/'], reason: 'selecting the tab reloaded its page');
  });

  // A hidden Group, folder or ExpandBar hides its Browser as a hidden page Composite does.
  for (final (name, hiddenHolder, build) in <(String, VControl Function(bool, int), Widget Function(VControl))>[
    ('Group', _group, (v) => GroupSwt<VGroup>(value: v as VGroup)),
    ('CTabFolder', (visible, seq) => _folder(selection: 1, seq: seq, visible: visible),
        (v) => CTabFolderSwt<VCTabFolder>(value: v as VCTabFolder)),
    ('ExpandBar', _expandBar, (v) => ExpandBarSwt<VExpandBar>(value: v as VExpandBar)),
  ]) {
    testWidgets('a Browser in a hidden $name loads its page, out of sight, on the web',
        (tester) async {
      browserHiddenStaysPainted = true;
      addTearDown(() => browserHiddenStaysPainted = kIsWeb);
      await tester.pumpWidget(EvolveApp(
        theme: ThemeMode.light,
        contentWidget: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 400, height: 300, child: build(hiddenHolder(false, 0))),
        ),
      ));
      await tester.pumpAndSettle();
      _drainPaintExceptions(tester);
      expect(platform.loads, ['https://example.com/'],
          reason: 'the Browser in the hidden $name loaded nothing');
      expect(_subPixelClip(tester), isNotNull, reason: 'the hidden $name shows its Browser');

      await deliverWhole(hiddenHolder(true, 10));
      await tester.pumpAndSettle();
      _drainPaintExceptions(tester);
      expect(_subPixelClip(tester), isNull, reason: 'the shown $name hides its Browser');
      expect(_PlatformView.mounts, 1, reason: 'showing the $name remounted its web view');
      expect(platform.loads, ['https://example.com/'],
          reason: 'showing the $name reloaded its page');
    });

    testWidgets('a Browser in a hidden $name loads its page, unpainted, on desktop',
        (tester) async {
      browserHiddenStaysPainted = false;
      addTearDown(() => browserHiddenStaysPainted = kIsWeb);
      await tester.pumpWidget(EvolveApp(
        theme: ThemeMode.light,
        contentWidget: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 400, height: 300, child: build(hiddenHolder(false, 0))),
        ),
      ));
      await tester.pumpAndSettle();
      _drainPaintExceptions(tester);
      expect(platform.loads, ['https://example.com/'],
          reason: 'the Browser in the hidden $name loaded nothing');
      expect(await _paintsAfterRepaint(tester), 0,
          reason: 'the hidden $name paints the native view of its Browser');

      await deliverWhole(hiddenHolder(true, 10));
      await tester.pumpAndSettle();
      _drainPaintExceptions(tester);
      expect(await _paintsAfterRepaint(tester), greaterThan(0),
          reason: 'the shown $name paints no web view');
      expect(_PlatformView.mounts, 1, reason: 'showing the $name remounted its web view');
      expect(platform.loads, ['https://example.com/'],
          reason: 'showing the $name reloaded its page');
    });
  }
}

VRectangle _rect(int width, int height) => VRectangle()
  ..x = 0
  ..y = 0
  ..width = width
  ..height = height;

VGroup _group(bool visible, int seq) => VGroup()
  ..id = 3000
  ..seq = seq
  ..style = SWT.NONE
  ..enabled = true
  ..visible = visible
  ..text = 'Group'
  ..bounds = _rect(400, 300)
  ..children = [_browser(visible: true)];

VExpandBar _expandBar(bool visible, int seq) {
  final browser = _browser(visible: true);
  return VExpandBar()
    ..id = 3001
    ..seq = seq
    ..style = SWT.NONE
    ..enabled = true
    ..visible = visible
    ..bounds = _rect(400, 300)
    ..children = [browser]
    ..items = [
      VExpandItem()
        ..id = 3002
        ..text = 'Item'
        ..expanded = true
        ..height = 100
        ..control = browser,
    ];
}

const _otherCanvasId = 81;

/// A folder of three tabs: the selected one's page, a hidden page holding a Browser, and a hidden
/// page holding nothing but a Canvas. SWT's CTabFolder hides every page but the selected one.
VCTabFolder _folder({required int selection, int seq = 0, bool visible = true}) {
  VRectangle body() => VRectangle()
    ..x = 1
    ..y = 33
    ..width = 398
    ..height = 266;
  VComposite page(int id, VControl child, {required bool visible}) => VComposite()
    ..id = id
    ..seq = seq
    ..style = SWT.NONE
    ..enabled = true
    ..visible = visible
    ..bounds = body()
    ..children = [child];
  VCanvas canvas(int id) => VCanvas()
    ..id = id
    ..style = SWT.NONE
    ..enabled = true
    ..visible = true
    ..bounds = (VRectangle()
      ..x = 0
      ..y = 0
      ..width = 10
      ..height = 10);
  final pages = [
    page(2001, canvas(80), visible: selection == 0),
    page(2002, _browser(visible: true), visible: selection == 1),
    page(2003, canvas(_otherCanvasId), visible: false),
  ];
  return VCTabFolder()
    ..id = 1000
    ..seq = seq
    ..style = SWT.NONE
    ..enabled = true
    ..visible = visible
    ..selection = selection
    ..children = pages
    ..items = [
      for (final (i, text) in ['Selected', 'Browser', 'Other'].indexed)
        VCTabItem()
          ..id = 10 + i
          ..text = text
          ..control = pages[i],
    ];
}

// The tab strip trips an unrelated debug-only paint assertion in the isolated harness.
void _drainPaintExceptions(WidgetTester tester) {
  while (tester.takeException() != null) {}
}

/// The clip above the web view's layer that leaves less than a pixel of it on screen, if any.
Rect? _subPixelClip(WidgetTester tester) {
  final boundary = tester.renderObject(find
      .ancestor(of: find.byType(_PlatformView), matching: find.byType(RepaintBoundary))
      .first);
  for (Layer? layer = boundary.debugLayer; layer != null; layer = layer.parent) {
    final rect = layer is ClipRectLayer ? layer.clipRect : null;
    // Not an empty one: the web engine skips a layer whose clipped bounds are empty, iframe included.
    if (rect != null && !rect.isEmpty && rect.width < 1 && rect.height < 1) return rect;
  }
  return null;
}

Widget _app(VBrowser browser) => EvolveApp(
      theme: ThemeMode.light,
      contentWidget: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 200, height: 100, child: BrowserSwt(value: browser)),
      ),
    );

/// The web view is painted, so on web its iframe is in the page and loads, but within one pixel
/// at the lowest alpha Flutter paints, so nothing of the page shows.
Future<void> _expectPaintedInvisibly(WidgetTester tester) async {
  expect(await _paintsAfterRepaint(tester), greaterThan(0),
      reason: 'a hidden web view that is not painted never loads on web');
  expect(_WebViewPainter.lastSize.width, lessThanOrEqualTo(1), reason: 'a hidden Browser shows its page');
  expect(_WebViewPainter.lastSize.height, lessThanOrEqualTo(1), reason: 'a hidden Browser shows its page');
  final opacity = tester.renderObject<RenderOpacity>(
      find.ancestor(of: find.byType(_PlatformView), matching: find.byType(Opacity)).first);
  expect(opacity.opacity, lessThanOrEqualTo(1 / 255), reason: 'a hidden Browser shows its page');
}

VBrowser _browser({required bool visible, int seq = 0}) => VBrowser()
  ..id = 78
  ..seq = seq
  ..style = SWT.NONE
  ..visible = visible
  ..url = 'https://example.com/'
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 200
    ..height = 100);

/// How many times the web view painted after asking it to repaint.
Future<int> _paintsAfterRepaint(WidgetTester tester) async {
  _WebViewPainter.paints = 0;
  _WebViewPainter.repaint.value++;
  await tester.pump();
  return _WebViewPainter.paints;
}

class _FakeWebViewPlatform extends WebViewPlatform {
  int controllers = 0;
  final List<String> loads = [];

  @override
  PlatformWebViewController createPlatformWebViewController(
      PlatformWebViewControllerCreationParams params) {
    controllers++;
    return _FakeController(params, loads);
  }

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
          PlatformNavigationDelegateCreationParams params) =>
      _FakeNavigationDelegate(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
          PlatformWebViewWidgetCreationParams params) =>
      _FakeWebViewWidget(params);
}

class _FakeController extends PlatformWebViewController {
  _FakeController(super.params, this.loads) : super.implementation();

  final List<String> loads;

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}
  @override
  Future<void> setPlatformNavigationDelegate(PlatformNavigationDelegate handler) async {}
  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams javaScriptChannelParams) async {}
  @override
  Future<void> loadRequest(LoadRequestParams params) async => loads.add('${params.uri}');
  @override
  Future<void> loadHtmlString(String html, {String? baseUrl}) async => loads.add('html');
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
  Widget build(BuildContext context) => const _PlatformView();
}

/// Stands for the platform view (the iframe on web): a remount builds a new one, which loads its
/// page again.
class _PlatformView extends StatefulWidget {
  const _PlatformView();

  static int mounts = 0;

  @override
  State<_PlatformView> createState() => _PlatformViewState();
}

class _PlatformViewState extends State<_PlatformView> {
  @override
  void initState() {
    super.initState();
    _PlatformView.mounts++;
  }

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _WebViewPainter(), size: Size.infinite);
}

/// Stands for the page: counts the frames it is drawn in.
class _WebViewPainter extends CustomPainter {
  _WebViewPainter() : super(repaint: repaint);

  static final ValueNotifier<int> repaint = ValueNotifier(0);
  static int paints = 0;
  static Size lastSize = Size.zero;

  @override
  void paint(Canvas canvas, Size size) {
    paints++;
    lastSize = size;
  }

  @override
  bool shouldRepaint(_WebViewPainter oldDelegate) => true;
}
