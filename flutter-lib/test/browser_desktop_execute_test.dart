// On the desktop a Browser runs an execute() script in its web view and answers Java with an error
// when the script threw, so execute() is false as on SWT's Browser.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/comm_frame.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/comm/tagged_values.dart';
import 'package:swtflutter/src/gen/browser.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

import 'support/channels.dart' as channels;
import 'support/fake_webview_platform.dart';

const _id = 9403;

void main() {
  late FakeWebViewPlatform platform;
  late List<Object?> replies;

  setUp(() {
    platform = FakeWebViewPlatform();
    WebViewPlatform.instance = platform;
    replies = [];
    EquoCommBase.sendObserverForTesting = (actionId, payload) {
      if (actionId == 'Browser/$_id/evaluate/result') replies.add(payload);
    };
  });

  tearDown(() => EquoCommBase.sendObserverForTesting = null);

  Future<Map> execute(WidgetTester tester, String script, int reqId) async {
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: SizedBox(width: 200, height: 100, child: BrowserSwt(value: _browser())),
    ));
    await tester.pump();
    EquoCommService.commForTesting.receiveBinary(channels.frame(
        'Browser/$_id/execute', TaggedValues.encode({'script': script, 'reqId': reqId})));
    await tester.pump();
    expect(platform.scripts, contains(script));
    expect(replies, hasLength(1));
    return replies.single as Map;
  }

  testWidgets('a script that runs answers with no error', (tester) async {
    final reply = await execute(tester, 'window.ok = 1;', 7);

    expect(reply['reqId'], 7);
    expect(reply.containsKey('error'), isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a script that throws answers with its error', (tester) async {
    platform.scriptError = PlatformException(code: 'WKErrorDomain', message: 'A JavaScript exception occurred');

    final reply = await execute(tester, "throw new Error('x');", 8);

    expect(reply['reqId'], 8);
    expect(reply['error'], contains('A JavaScript exception occurred'));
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
