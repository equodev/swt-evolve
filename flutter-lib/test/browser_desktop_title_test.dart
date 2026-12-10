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
import 'support/fake_webview_platform.dart';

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
  late FakeWebViewPlatform platform;
  late List<String?> titles;

  setUp(() {
    platform = FakeWebViewPlatform();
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
