// On Windows a navigation first asks Java's LocationListener.changing and waits for the answer. A
// setText that comes meanwhile replaces it: the page it shows must not be navigated away from once
// the earlier navigation's wait ends.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/browser.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

import 'support/fake_webview_platform.dart';
import 'support/sent_events.dart';

const _id = 9401;

void _navigate(Map<String, Object?> args) => deliverTagged('Browser/$_id/navigate', args);

void main() {
  late FakeWebViewPlatform platform;

  setUp(() {
    platform = FakeWebViewPlatform();
    WebViewPlatform.instance = platform;
  });

  testWidgets('a setText made while a setUrl waits on changing is the page that stays',
      (tester) async {
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 200, height: 100, child: BrowserSwt(value: _browser())),
      ),
    ));
    await tester.pump();

    _navigate({'url': 'https://example.com/', 'seq': 1});
    await tester.pump();
    _navigate({'text': '<p>replaces it</p>', 'seq': 2});
    await tester.pump();
    // Java never answers here, so the setUrl's wait ends on its timeout.
    await tester.pump(const Duration(seconds: 1));

    expect(platform.loads, ['html'], reason: 'the replaced setUrl was still loaded');
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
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
