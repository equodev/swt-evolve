// On Linux the Browser's page is a texture Flutter draws in the Browser's place, so a dialog, a menu,
// a list or a tooltip over a Browser is seen over the page, which stays shown around and behind it.
import 'dart:ui' show PointerDeviceKind, Rect;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/v_registry.dart';
import 'package:swtflutter/src/gen/browser.dart';
import 'package:swtflutter/src/gen/ccombo.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/control.dart';
import 'package:swtflutter/src/gen/display.dart';
import 'package:swtflutter/src/gen/menu.dart';
import 'package:swtflutter/src/gen/menuitem.dart';
import 'package:swtflutter/src/gen/point.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/shell.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/control_evolve.dart';
import 'package:swtflutter/src/impl/dialog_frame.dart';
import 'package:swtflutter/src/impl/display_evolve.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:webview_all_linux/webview_all_linux.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

import 'delivery/support/deliver.dart';
import 'support/menu_shown_ack.dart';

const _root = MethodChannel('com.abandoft.webview_all_linux');
const _view = MethodChannel('com.abandoft.webview_all_linux/1');

VRectangle _rect(int x, int y, int w, int h) => VRectangle()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

VShell _main() => VShell()
  ..id = 1
  ..style = SWT.SHELL_TRIM
  ..text = 'Workbench'
  ..visible = true
  ..bounds = _rect(0, 0, 1000, 700)
  ..children = [
    VBrowser()
      ..swt = 'Browser'
      ..id = 10
      ..style = SWT.NONE
      ..visible = true
      ..bounds = _rect(200, 40, 760, 640),
  ];

VShell _sheet() => VShell()
  ..id = 2
  ..style = SWT.DIALOG_TRIM | SWT.RESIZE | SWT.APPLICATION_MODAL
  ..text = 'New Session'
  ..visible = true
  ..presentation = DialogPresentation.sheet
  ..bounds = _rect(330, 60, 480, 560);

Widget _app(List<VShell> shells) => EvolveApp(
      theme: ThemeMode.light,
      contentWidget: SizedBox(
        width: 1000,
        height: 700,
        child: DisplaySwt(value: _display(shells)),
      ),
    );

/// A Display of its own in every test: the registry replays an id's last record to whoever mounts next.
int _displayId = 900;

VDisplay _display(List<VShell> shells) => VDisplay()
  ..id = _displayId
  ..mainShellId = 1
  ..shells = shells;

/// The Display showing [shells], as Java sends it when one opens or closes: the shells already shown
/// stay mounted.
Future<void> _show(WidgetTester tester, List<VShell> shells) async {
  for (final shell in shells) {
    await deliverWhole(shell);
  }
  VRegistry.instance.deliverHolderForTesting('Display', _displayId, _display(shells));
  await tester.pump();
}

/// [control] in the main shell beside the Browser, near enough for what it opens to reach over it.
VShell _mainWith(VControl control) {
  final main = _main();
  return main..children = [...main.children!, control];
}

/// Pumps the frames a new web view takes to be created and placed.
Future<void> _webViewReady(WidgetTester tester) async {
  await tester.pumpAndSettle();
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// Where the page is laid out after its last frame: null when it is hidden.
Rect? _shownWebView(List<Map<Object?, Object?>> frames) {
  final last = frames.lastOrNull;
  if (last == null || last['visible'] != true) return null;
  double d(String key) => (last[key] as num).toDouble();
  return Rect.fromLTWH(d('x'), d('y'), d('width'), d('height'));
}

/// The page, drawn by Flutter inside the Browser.
Finder _page() => find.descendant(of: find.byType(BrowserSwt), matching: find.byType(Texture));

/// Whether [finder]'s widget is over the page where they overlap: what is hit first is painted last.
bool _isOverPage(WidgetTester tester, Finder finder) {
  final over = tester.getRect(finder).intersect(tester.getRect(_page()));
  expect(over.isEmpty, isFalse, reason: 'they do not overlap');
  final hit = tester.hitTestOnBinding(over.center).path.map((e) => e.target).toList();
  final page = hit.indexOf(tester.renderObject(_page()));
  final widget = hit.indexOf(tester.renderObject(finder));
  return widget >= 0 && (page < 0 || widget < page);
}

/// Whether [finder]'s widget is painted after the page where they overlap, for one the pointer goes through.
/// The children of a widget that stacks them, an Overlay's too, are visited in the order they are painted.
bool _isPaintedOverPage(WidgetTester tester, Finder finder) {
  expect(tester.getRect(finder).overlaps(tester.getRect(_page())), isTrue, reason: 'they do not overlap');
  List<RenderObject> branch(RenderObject? object) => [for (; object != null; object = object.parent) object].reversed.toList();
  final over = branch(tester.renderObject(finder));
  final page = branch(tester.renderObject(_page()));
  var split = 0;
  while (identical(over[split], page[split])) {
    split++;
  }
  final painted = <RenderObject>[];
  over[split - 1].visitChildren(painted.add);
  return painted.indexOf(over[split]) > painted.indexOf(page[split]);
}

void main() {
  final linux = TargetPlatformVariant.only(TargetPlatform.linux);
  late List<Map<Object?, Object?>> frames;
  late List<Map<Object?, Object?>> pointers;
  late List<bool> focus;

  setUp(() {
    freshClient();
    _displayId++;
    resetConfigFlags();
    applyConfigFlags(ConfigFlags()..modern_dialogs = true);
    WebViewPlatform.instance = LinuxWebViewPlatform();
  });
  tearDown(resetConfigFlags);

  void expectShown(String when) {
    expect(_page(), findsOneWidget, reason: 'the page is drawn by Flutter $when');
    expect(_shownWebView(frames), isNotNull, reason: 'the page is shown $when');
  }

  void recordFrames(WidgetTester tester) {
    frames = [];
    pointers = [];
    focus = [];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_root, (call) async => call.method == 'createWebView' ? {'id': 1, 'textureId': 7} : null);
    messenger.setMockMethodCallHandler(_view, (call) async {
      if (call.method == 'setFrame') frames.add(Map<Object?, Object?>.from(call.arguments as Map));
      if (call.method == 'setFocused') focus.add((call.arguments as Map)['focused'] as bool);
      if (call.method == 'pointer') pointers.add(Map<Object?, Object?>.from(call.arguments as Map));
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(_root, null);
      messenger.setMockMethodCallHandler(_view, null);
    });
  }

  testWidgets('a modal sheet is drawn over the page of a Browser, which stays shown', (tester) async {
    recordFrames(tester);
    await tester.pumpWidget(_app([_main()]));
    await _webViewReady(tester);
    expectShown('with no dialog');
    final browser = tester.state(find.byType(BrowserSwt));
    final page = _shownWebView(frames);

    await _show(tester, [_main(), _sheet()]);
    await _webViewReady(tester);
    expectShown('behind the dialog');
    expect(_shownWebView(frames), page, reason: 'the page keeps its place');
    expect(_isOverPage(tester, find.byWidgetPredicate((w) => w is ShellSwt && w.value.id == 2)), isTrue);

    pointers.clear();
    final pane = tester.getRect(find.byWidgetPredicate((w) => w is ShellSwt && w.value.id == 2));
    await tester.tapAt(pane.center, kind: PointerDeviceKind.mouse);
    await tester.tapAt(Offset(page!.right - 5, page.bottom - 5), kind: PointerDeviceKind.mouse);
    expect(pointers.where((p) => p['type'] == 'down'), isEmpty, reason: 'a modal dialog is open');

    await _show(tester, [_main()]);
    await _webViewReady(tester);
    expectShown('once the dialog is closed');
    expect(tester.state(find.byType(BrowserSwt)), same(browser), reason: 'the same Browser, not a new one');
  }, variant: linux);

  testWidgets('the page takes the pointer, in its own coordinates', (tester) async {
    recordFrames(tester);
    await tester.pumpWidget(_app([_main()]));
    await _webViewReady(tester);
    expectShown('at start');
    final page = _shownWebView(frames)!;
    pointers.clear();
    await tester.tapAt(page.topLeft + const Offset(30, 40), kind: PointerDeviceKind.mouse);
    final down = pointers.singleWhere((p) => p['type'] == 'down');
    expect([down['x'], down['y'], down['button']], [30, 40, 1]);
    expect(pointers.where((p) => p['type'] == 'up'), hasLength(1));
  }, variant: linux);

  testWidgets('a focused page gives the keyboard back when its Browser goes away', (tester) async {
    recordFrames(tester);
    await tester.pumpWidget(_app([_main()]));
    await _webViewReady(tester);
    expectShown('at start');
    await tester.tapAt(_shownWebView(frames)!.center, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(focus, [true]);
    await _show(tester, [_main()..children = []]);
    await tester.pumpAndSettle();
    expect(focus, [true, false]);
  }, variant: linux);

  testWidgets('a page that is hidden leaves the keyboard alone, and takes it back once it is seen', (tester) async {
    recordFrames(tester);
    final hidden = ValueNotifier(false);
    addTearDown(hidden.dispose);
    final app = _app([_main()]);
    await tester.pumpWidget(ValueListenableBuilder(
        valueListenable: hidden, builder: (_, offstage, child) => Offstage(offstage: offstage, child: child), child: app));
    await _webViewReady(tester);
    expectShown('at start');
    final page = _shownWebView(frames);
    await tester.tapAt(page!.center, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(focus, [true]);

    hidden.value = true;
    await _webViewReady(tester);
    expect(_shownWebView(frames), isNull, reason: 'the page is told that it is hidden');
    expect(focus, [true, false]);

    hidden.value = false;
    await _webViewReady(tester);
    expect(_shownWebView(frames), page);
    expect(focus, [true, false, true]);

    hidden.value = true;
    await _webViewReady(tester);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    hidden.value = false;
    await _webViewReady(tester);
    expect(focus, [true, false, true, false], reason: 'the focus went elsewhere meanwhile');
  }, variant: linux);

  testWidgets('Tab past the last field of the page moves the focus on', (tester) async {
    recordFrames(tester);
    await tester.pumpWidget(_app([
      _mainWith(VCCombo()
        ..swt = 'CCombo'
        ..id = 80
        ..style = SWT.NONE
        ..enabled = true
        ..visible = true
        ..bounds = _rect(300, 10, 200, 24))
    ]));
    await _webViewReady(tester);
    expectShown('at start');
    await tester.tapAt(_shownWebView(frames)!.center, kind: PointerDeviceKind.mouse);
    await tester.pump();
    final inPage = FocusManager.instance.primaryFocus;
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        '${_view.name}/events',
        const StandardMethodCodec().encodeSuccessEnvelope({'type': 'takeFocus', 'forward': true}),
        (_) {});
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, isNot(same(inPage)));
    expect(focus, [true, false]);
  }, variant: linux);

  testWidgets('a context menu is drawn over the page of a Browser, which stays shown', (tester) async {
    recordFrames(tester);
    const menuId = 50;
    await tester.pumpWidget(_app([
      _mainWith(VComposite()
        ..swt = 'Composite'
        ..id = 40
        ..style = SWT.NONE
        ..enabled = true
        ..visible = true
        ..bounds = _rect(0, 40, 190, 400)
        ..menu = (VMenu()
          ..id = menuId
          ..style = SWT.POP_UP
          ..enabled = true
          ..visible = false
          ..location = (VPoint()
            ..x = 150
            ..y = 150)
          ..items = [
            VMenuItem()
              ..id = menuId + 1
              ..style = SWT.PUSH
              ..enabled = true
              ..text = 'Open the selected session',
          ]))
    ]));
    await _webViewReady(tester);
    expectShown('before anything is over it');
    final webView = _shownWebView(frames);

    await tester.tapAt(const Offset(150, 150), buttons: kSecondaryButton);
    await tester.pump();
    await ackMenuShown(tester, menuId);
    await tester.pump();
    expect(tester.getRect(find.text('Open the selected session')).overlaps(webView!), isTrue);
    expectShown('under the menu');
    expect(_isOverPage(tester, find.text('Open the selected session')), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.pump();
    expect(find.text('Open the selected session').hitTestable(), findsNothing);
    expect(_shownWebView(frames), isNotNull, reason: 'the menu is closed');
  }, variant: linux);

  testWidgets('the open list of a CCombo is drawn over the page, which stays shown', (tester) async {
    recordFrames(tester);
    await tester.pumpWidget(_app([
      _mainWith(VCCombo()
        ..swt = 'CCombo'
        ..id = 60
        ..style = SWT.NONE
        ..enabled = true
        ..visible = true
        ..items = ['MD', 'TVD', 'TVDSS', 'TWT']
        ..text = 'TVD'
        ..listVisible = false
        ..bounds = _rect(300, 10, 200, 24))
    ]));
    await _webViewReady(tester);
    expectShown('before anything is over it');
    final webView = _shownWebView(frames);

    await tester.tap(find.byIcon(Icons.arrow_drop_down).first);
    await tester.pumpAndSettle();
    await tester.pump();
    final item = find.text('TWT').hitTestable();
    expect(tester.getRect(item).overlaps(webView!), isTrue);
    expectShown('under the list');
    expect(_isOverPage(tester, item), isTrue);

    await tester.tap(item);
    await tester.pumpAndSettle();
    await tester.pump();
    expect(_shownWebView(frames), isNotNull, reason: 'the list is closed');
  }, variant: linux);

  testWidgets('a control tooltip is drawn over the page, which stays shown', (tester) async {
    recordFrames(tester);
    await tester.pumpWidget(_app([
      _mainWith(VComposite()
        ..swt = 'Composite'
        ..id = 70
        ..style = SWT.NONE
        ..enabled = true
        ..visible = true
        ..toolTipText = 'Reload'
        ..bounds = _rect(0, 5, 600, 30))
    ]));
    await _webViewReady(tester);
    expectShown('before anything is over it');
    final webView = _shownWebView(frames);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(990, 690));
    addTearDown(mouse.removePointer);
    Future<Rect> restAt(Offset at) async {
      await mouse.moveTo(at);
      await tester.pump(Duration(milliseconds: ControlImpl.hoverDelayMs + 50));
      await tester.pump();
      await tester.pump();
      return tester.getRect(find.text('Reload'));
    }

    expect((await restAt(const Offset(400, 25))).overlaps(webView!), isTrue);
    expectShown('under the tooltip');
    expect(_isPaintedOverPage(tester, find.text('Reload')), isTrue);
  }, variant: linux);

  testWidgets('a Browser inside a modal sheet shows its page', (tester) async {
    recordFrames(tester);
    final main = _main()..children = [];
    final sheet = _sheet()
      ..children = [
        VBrowser()
          ..swt = 'Browser'
          ..id = 20
          ..style = SWT.NONE
          ..visible = true
          ..bounds = _rect(20, 20, 300, 300),
      ];
    await tester.pumpWidget(_app([main, sheet]));
    await tester.pumpAndSettle();
    await tester.pump();
    expectShown('in the sheet');
  }, variant: linux);
}
