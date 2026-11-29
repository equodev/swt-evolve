import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/browser.dart';
import 'package:swtflutter/src/gen/canvas.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/control.dart';
import 'package:swtflutter/src/gen/ctabfolder.dart';
import 'package:swtflutter/src/gen/ctabitem.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:webview_all_windows/src/windows_webview_api.g.dart';
import 'package:webview_all_windows/webview_all_windows.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

import 'delivery/support/deliver.dart';

/// A Browser laid out at no size before its first layout (a control in a tab not shown yet) shows
/// its page once it gets a size, on Windows as elsewhere. WebView2 rejects an empty surface, and the
/// Windows plugin keeps that rejection until the user presses its Refresh button.
void main() {
  late _FakeWebView2 host;

  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  setUp(() {
    host = _FakeWebView2();
    WebViewPlatform.instance = WindowsWebViewPlatform();
  });

  tearDown(() => appScaleNotifier.value = 1.0);

  testWidgets('a Windows Browser first laid out at no size renders once it has one', (
    tester,
  ) async {
    await _layOut(tester, host, [Size.zero]);
  }, variant: windows);

  testWidgets('a Windows Browser laid out at a size from the start renders', (tester) async {
    await _layOut(tester, host, [const Size(120, 80)]);
  }, variant: windows);

  testWidgets('a Windows Browser shrunk to no size renders again once it has one', (tester) async {
    await _layOut(tester, host, [const Size(120, 80), Size.zero]);
  }, variant: windows);

  testWidgets('a zoomed Windows Browser first laid out at no size renders once it has one', (
    tester,
  ) async {
    await _layOut(tester, host, [Size.zero], zoom: 2);
  }, variant: windows);

  // The WebView2 surface sits above Flutter's, so one attached for a tab that is not selected would
  // cover the selected page.
  for (final (name, hidden) in [('at its size', const Size(200, 100)), ('at no size', Size.zero)]) {
    testWidgets('a Windows Browser in a tab that is not selected, laid out $name, loads its page '
        'with no surface, and shows it once the tab is selected', (tester) async {
      tester.binding.defaultBinaryMessenger.allMessagesHandler = host.handle;
      await tester.pumpWidget(EvolveApp(
        theme: ThemeMode.light,
        contentWidget: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 300,
            child: CTabFolderSwt<VCTabFolder>(value: _folder(selection: 0, hidden: hidden)),
          ),
        ),
      ));
      await _settle(tester);

      expect(host.loads, ['https://example.com/'],
          reason: 'the Browser in the tab that is not selected loaded nothing');
      expect(host.surfaceAttached, isNot(contains(true)),
          reason: 'the surface of the Browser in the tab that is not selected is attached');

      await deliverWhole(_folder(selection: 1, hidden: hidden, seq: 10));
      await _settle(tester);

      expect(host.surfaceAttached.lastOrNull, isTrue,
          reason: 'the surface of the selected tab\'s Browser is not attached: ${host.surfaceAttached}');
      expect(
        host.sizes.where((s) => s.width <= 0 || s.height <= 0),
        isEmpty,
        reason: 'an empty surface size reached WebView2: ${host.sizes}',
      );
      expect(host.sizes.lastOrNull, const Size(200, 100));
      expect(find.text('WebView rendering failed.'), findsNothing);
      expect(host.loads, ['https://example.com/'], reason: 'selecting the tab reloaded its page');
      tester.binding.defaultBinaryMessenger.allMessagesHandler = null;
    }, variant: windows);
  }
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  // Past the Browser's location-changing timeout, so no timer outlives the test.
  await tester.pump(const Duration(seconds: 1));
  await tester.pump();
  // The tab strip trips an unrelated debug-only paint assertion in the isolated harness.
  while (tester.takeException() != null) {}
}

VRectangle _rect(Size size, {double x = 0, double y = 0}) => VRectangle()
  ..x = x.toInt()
  ..y = y.toInt()
  ..width = size.width.toInt()
  ..height = size.height.toInt();

/// A folder whose first page holds a Canvas and whose second a Browser, laid out at [hidden] while
/// its tab is not selected and at 200x100 once it is.
VCTabFolder _folder({required int selection, required Size hidden, int seq = 0}) {
  final size = selection == 1 ? const Size(200, 100) : hidden;
  VComposite page(int id, VControl child) => VComposite()
    ..id = id
    ..seq = seq
    ..style = SWT.NONE
    ..enabled = true
    ..visible = selection == id - 2001
    ..bounds = _rect(selection == 1 || id == 2001 ? const Size(398, 266) : hidden, x: 1, y: 33)
    ..children = [child];
  final pages = [
    page(
        2001,
        VCanvas()
          ..id = 80
          ..style = SWT.NONE
          ..enabled = true
          ..visible = true
          ..bounds = _rect(const Size(10, 10))),
    page(
        2002,
        _browser()
          ..seq = seq
          ..bounds = _rect(size)),
  ];
  return VCTabFolder()
    ..id = 1000
    ..seq = seq
    ..style = SWT.NONE
    ..enabled = true
    ..visible = true
    ..selection = selection
    ..children = pages
    ..items = [
      for (final (i, text) in ['Selected', 'Browser'].indexed)
        VCTabItem()
          ..id = 10 + i
          ..text = text
          ..control = pages[i],
    ];
}

/// Lays a Browser out at each of [sizes], then at 200x100, and checks the page is shown at that
/// size, [zoom] times larger: a zoomed webview is laid out at the zoomed size and scaled back.
Future<void> _layOut(
  WidgetTester tester,
  _FakeWebView2 host,
  List<Size> sizes, {
  double zoom = 1,
}) async {
  appScaleNotifier.value = zoom;
  tester.binding.defaultBinaryMessenger.allMessagesHandler = host.handle;
  final size = ValueNotifier(sizes.first);
  await tester.pumpWidget(
    EvolveApp(
      theme: ThemeMode.light,
      contentWidget: Align(
        alignment: Alignment.topLeft,
        child: ValueListenableBuilder<Size>(
          valueListenable: size,
          builder: (context, s, _) => SizedBox(
            width: s.width,
            height: s.height,
            child: BrowserSwt(value: _browser()),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  for (final s in sizes.skip(1)) {
    size.value = s;
    await tester.pump();
    await tester.pump();
  }

  size.value = const Size(200, 100);
  await tester.pump();
  await tester.pump();
  // Past the Browser's location-changing timeout, so no timer outlives the test.
  await tester.pump(const Duration(seconds: 1));

  expect(
    host.sizes.where((s) => s.width <= 0 || s.height <= 0),
    isEmpty,
    reason: 'an empty surface size reached WebView2: ${host.sizes}',
  );
  expect(host.sizes, isNotEmpty, reason: 'the laid-out size never reached WebView2');
  expect(host.sizes.last, const Size(200, 100) * zoom);
  expect(find.text('WebView rendering failed.'), findsNothing);
  expect(
    host.surfaceAttached,
    [true],
    reason: 'the webview was unmounted and its surface detached: ${host.surfaceAttached}',
  );
  tester.binding.defaultBinaryMessenger.allMessagesHandler = null;
}

VBrowser _browser() => VBrowser()
  ..id = 79
  ..style = SWT.NONE
  ..visible = true
  ..url = 'https://example.com/'
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 0
    ..height = 0);

/// Answers the Windows plugin as its native side does; `setSize` refuses an empty surface the way
/// WebView2's bridge does (`invalid_surface_size`).
class _FakeWebView2 {
  static const _pigeon = 'com.abandoft.pigeon.webview_all_windows.WindowsWebViewHostApi.';
  static const _codec = WindowsWebViewHostApi.pigeonChannelCodec;

  final List<Size> sizes = [];
  final List<bool> surfaceAttached = [];
  final List<String> loads = [];

  Future<ByteData?>? handle(String channel, MessageHandler? handler, ByteData? message) async {
    if (channel.startsWith(_pigeon)) {
      final method = channel.substring(_pigeon.length).split('.').first;
      final args = (_codec.decodeMessage(message) as List<Object?>?) ?? const [];
      return _codec.encodeMessage(_reply(method, args));
    }
    if (channel.contains('webview')) {
      return const StandardMethodCodec().encodeSuccessEnvelope(null);
    }
    return null;
  }

  List<Object?> _reply(String method, List<Object?> args) {
    switch (method) {
      case 'createWebView':
        return [WindowsCreateWebViewResult(textureId: 1)];
      case 'setSize':
        final data = args[1]! as WindowsSizeData;
        sizes.add(Size(data.width, data.height));
        if (data.width <= 0 || data.height <= 0) {
          return ['invalid_surface_size', 'The WebView surface size is invalid.', null];
        }
        return [null];
      case 'setSurfaceAttached':
        surfaceAttached.add(args[1]! as bool);
        return [null];
      case 'loadRequest':
        loads.add((args[1]! as WindowsLoadRequestData).url);
        return [null];
      case 'getUserAgent':
        return [''];
      case 'executeScript':
        return ['null'];
      default:
        return [null];
    }
  }
}
