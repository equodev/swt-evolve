import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/comm_frame.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/gen/browser.dart';
import 'package:swtflutter/src/gen/canvas.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/control.dart';
import 'package:swtflutter/src/gen/ctabfolder.dart';
import 'package:swtflutter/src/gen/ctabitem.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/shell.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

import 'delivery/support/deliver.dart';

/// Natively a Browser keeps its page whatever happens around it: an ancestor hidden and shown again,
/// or the Browser moved under another shell and back (an Eclipse 4 workbench keeps a hidden part
/// under a shell it never opens). Shown again it shows the same page, without loading it again, and
/// without asking Java to replay its navigation, which would go through LocationListener.changing.
void main() {
  late _FakeWebViewPlatform platform;

  setUp(() {
    platform = _FakeWebViewPlatform();
    _PlatformView.mounts = 0;
    _PlatformView.unmounts = 0;
    WebViewPlatform.instance = platform;
    EquoCommBase.recordSentFrames = true;
  });
  tearDown(() {
    EquoCommBase.recordSentFrames = false;
    EquoCommService.commForTesting.clearSentFrames();
  });

  for (final (name, holder, build) in <(String, VControl Function(bool, int), Widget Function(VControl))>[
    ('Composite', _composite, (v) => CompositeSwt<VComposite>(value: v as VComposite)),
    ('Canvas', _canvas, (v) => CanvasSwt<VCanvas>(value: v as VCanvas)),
    ('Shell', _shell, (v) => ShellSwt<VShell>(value: v as VShell)),
  ]) {
    testWidgets('a Browser in a $name hidden and shown again keeps its page', (tester) async {
      await tester.pumpWidget(_app(build(holder(true, 0))));
      await tester.pumpAndSettle();
      _expectLoadedOnce();

      await deliverWhole(holder(false, 10));
      await tester.pumpAndSettle();
      await deliverWhole(holder(true, 20));
      await tester.pumpAndSettle();

      _expectSamePage('showing the $name again');
    });
  }

  testWidgets('a Browser moved under a shell that is not shown and back keeps its page',
      (tester) async {
    await tester.pumpWidget(_app(CompositeSwt<VComposite>(value: _composite(true, 0))));
    await tester.pumpAndSettle();
    _expectLoadedOnce();

    // Java names the Browser in its new parent's record and drops it from the former one's; a
    // Browser no parent names any more is disposed.
    await deliverWhole(_otherShell(10, holdsBrowser: true));
    await deliverWhole(_composite(true, 11, children: const []));
    await tester.pumpAndSettle();
    await deliverWhole(_composite(true, 20));
    await deliverWhole(_otherShell(21, holdsBrowser: false));
    await tester.pumpAndSettle();

    _expectSamePage('moving the Browser back');
  });

  testWidgets('a Browser no parent holds any more lets its web view go', (tester) async {
    await tester.pumpWidget(_app(CompositeSwt<VComposite>(value: _composite(true, 0))));
    await tester.pumpAndSettle();

    await deliverWhole(_composite(true, 10, children: const []));
    await tester.pumpAndSettle();

    expect(_PlatformView.unmounts, _PlatformView.mounts, reason: 'a disposed Browser kept its web view');
  });

  testWidgets('a Browser disposed under a shell that is not shown lets its web view go',
      (tester) async {
    await tester.pumpWidget(_app(CompositeSwt<VComposite>(value: _composite(true, 0))));
    await tester.pumpAndSettle();
    await deliverWhole(_otherShell(10, holdsBrowser: true));
    await deliverWhole(_composite(true, 11, children: const []));
    await tester.pumpAndSettle();
    expect(_PlatformView.unmounts, 0, reason: 'the moved Browser lost its web view');

    await deliverWhole(_otherShell(20, holdsBrowser: false));
    await tester.pumpAndSettle();

    expect(_PlatformView.unmounts, _PlatformView.mounts, reason: 'a disposed Browser kept its web view');
  });

  // SWT keeps a disposed control in CTabItem.control, TabItem.control and ScrolledComposite.content,
  // so Java goes on naming it there; only its parent's children list drops it.
  for (final (name, folder) in <(String, VCTabFolder Function(int, {required bool alive}))>[
    ('a CTabItem\'s control', _folderShowingBrowser),
    ('in a Composite that is a CTabItem\'s control', _folderShowingComposite),
  ]) {
    testWidgets('a Browser $name, disposed under a shell that is not shown, lets its web view go',
        (tester) async {
      await tester.pumpWidget(
          _app(CompositeSwt<VComposite>(value: _composite(true, 0, children: [folder(0, alive: true)]))));
      await tester.pumpAndSettle();
      await deliverWhole(_otherShell(10, holding: [folder(10, alive: true)]));
      await deliverWhole(_composite(true, 11, children: const []));
      await tester.pumpAndSettle();
      expect(_PlatformView.unmounts, 0, reason: 'the moved Browser lost its web view');

      await deliverWhole(_otherShell(20, holding: [folder(20, alive: false)]));
      await tester.pumpAndSettle();

      expect(_PlatformView.unmounts, _PlatformView.mounts, reason: 'a disposed Browser kept its web view');
    });
  }

  testWidgets('a Browser moved to another window keeps its page when hidden there', (tester) async {
    Widget windows({required bool first}) => Directionality(
          textDirection: TextDirection.ltr,
          child: Row(children: [
            if (first)
              Expanded(
                  key: const ValueKey('first'),
                  child: _app(CompositeSwt<VComposite>(value: _composite(true, 0)))),
            Expanded(
                key: const ValueKey('second'),
                child: _app(CanvasSwt<VCanvas>(value: _canvas(true, 0, children: const [])))),
          ]),
        );
    await tester.pumpWidget(windows(first: true));
    await tester.pumpAndSettle();
    _expectLoadedOnce();

    await deliverWhole(_canvas(true, 10));
    await deliverWhole(_composite(true, 11, children: const []));
    await tester.pumpAndSettle();
    await tester.pumpWidget(windows(first: false));
    await tester.pumpAndSettle();
    await deliverWhole(_canvas(false, 20));
    await tester.pumpAndSettle();
    await deliverWhole(_canvas(true, 30));
    await tester.pumpAndSettle();

    _expectSamePage('hiding and showing the Browser in its new window');
  });
}

VCTabFolder _folder(int seq, VControl page, {required bool alive}) => VCTabFolder()
  ..id = 3010
  ..seq = seq
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..bounds = _rect(400, 300)
  ..selection = 0
  ..items = [_tab(page)]
  ..children = alive ? [page] : [];

VCTabFolder _folderShowingBrowser(int seq, {required bool alive}) => _folder(seq, _browser(), alive: alive);

VCTabFolder _folderShowingComposite(int seq, {required bool alive}) => _folder(
    seq,
    VComposite()
      ..id = 3020
      ..seq = seq
      ..style = SWT.NONE
      ..enabled = true
      ..visible = true
      ..bounds = _rect(400, 300)
      ..children = [_browser()],
    alive: alive);

VCTabItem _tab(VControl control) => VCTabItem()
  ..id = 3011
  ..text = 'Tab'
  ..control = control;

void _expectLoadedOnce() {
  expect(platform().loads, ['https://example.com/'], reason: 'the Browser loaded nothing');
  // With no Java behind the test the first State asks for its navigation; only a later ask counts.
  EquoCommService.commForTesting.clearSentFrames();
}

void _expectSamePage(String what) {
  expect(_navigateRequests(), 0,
      reason: '$what asked Java to replay its navigation, through LocationListener.changing');
  expect(platform().loads, ['https://example.com/'], reason: '$what reloaded its page');
  expect(platform().controllers, 1, reason: '$what recreated its web view');
  expect(_PlatformView.mounts, 1, reason: '$what remounted its web view');
}

_FakeWebViewPlatform platform() => WebViewPlatform.instance! as _FakeWebViewPlatform;

int _navigateRequests() => EquoCommService.commForTesting.sentFrames
    .where((frame) => EquoCommBase.decodeFrame(frame).$1.toLowerCase().contains('navigaterequest'))
    .length;

Widget _app(Widget holder) => EvolveApp(
      theme: ThemeMode.light,
      contentWidget: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 400, height: 300, child: holder),
      ),
    );

VRectangle _rect(int width, int height) => VRectangle()
  ..x = 0
  ..y = 0
  ..width = width
  ..height = height;

VComposite _composite(bool visible, int seq, {List<VControl>? children}) => VComposite()
  ..id = 3000
  ..seq = seq
  ..style = SWT.NONE
  ..enabled = true
  ..visible = visible
  ..bounds = _rect(400, 300)
  ..children = children ?? [_browser()];

VCanvas _canvas(bool visible, int seq, {List<VControl>? children}) => VCanvas()
  ..id = 3001
  ..seq = seq
  ..style = SWT.NONE
  ..enabled = true
  ..visible = visible
  ..bounds = _rect(400, 300)
  ..children = children ?? [_browser()];

VShell _shell(bool visible, int seq) => VShell()
  ..id = 3002
  ..seq = seq
  ..style = SWT.SHELL_TRIM
  ..enabled = true
  ..visible = visible
  ..text = 'Shell'
  ..bounds = _rect(400, 300)
  ..children = [_browser()];

/// A shell Java never opens, which nothing here builds.
VShell _otherShell(int seq, {bool holdsBrowser = false, List<VControl>? holding}) => VShell()
  ..id = 3003
  ..seq = seq
  ..style = SWT.SHELL_TRIM
  ..enabled = true
  ..visible = false
  ..text = 'Other'
  ..bounds = _rect(400, 300)
  ..children = holding ?? (holdsBrowser ? [_browser()] : []);

VBrowser _browser() => VBrowser()
  ..id = 78
  ..style = SWT.NONE
  ..visible = true
  ..url = 'https://example.com/'
  ..bounds = _rect(200, 100);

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

/// Stands for the platform view: a remount builds a new one, which loads its page again.
class _PlatformView extends StatefulWidget {
  const _PlatformView();

  static int mounts = 0;
  static int unmounts = 0;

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
  void dispose() {
    _PlatformView.unmounts++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
