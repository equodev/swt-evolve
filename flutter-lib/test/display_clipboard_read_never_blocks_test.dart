// A clipboard read asks the browser, which may hold the answer behind a permission prompt for as
// long as the user leaves it open. Java stops waiting after its own timeout; the client must not
// stop applying what Java sends meanwhile, or nothing Java sends afterwards is ever drawn.

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/comm_frame.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/comm/tagged_values.dart';
import 'package:swtflutter/src/comm/widget_wire.dart';
import 'package:swtflutter/src/gen/display.dart';
import 'package:swtflutter/src/impl/display_evolve.dart';
import 'support/channels.dart' as channels;

const _displayId = 7;

void _deliver(String channel, Map<String, dynamic> body) => EquoCommService.commForTesting
    .receiveBinary(channels.frame('Display/$_displayId/$channel', TaggedValues.encode(body)));

void main() {
  late Completer<Map<String, dynamic>?> browserRead;
  late List<String> written;
  late List<(String?, String?)> answers;

  Future<void> mount(WidgetTester tester) async {
    browserRead = Completer();
    written = [];
    answers = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) {
      if (call.method == 'Clipboard.getData') return browserRead.future;
      if (call.method == 'Clipboard.setData') written.add((call.arguments as Map)['text'] as String);
      return Future.value();
    });
    addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    EquoCommBase.sendObserverForTesting = (action, payload) {
      if (action == 'Display/$_displayId/Clipboard/contents') {
        final r = WidgetWireReader(payload as Uint8List);
        answers.add((r.string(), r.string()));
      }
    };
    addTearDown(() => EquoCommBase.sendObserverForTesting = null);
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: DisplaySwt(value: VDisplay()..id = _displayId),
    ));
    await tester.pump();
  }

  testWidgets('what Java sends after a read the browser has not answered still applies',
      (tester) async {
    await mount(tester);

    _deliver('Clipboard/read', {'reqId': 'r1'});
    _deliver('Clipboard/write', {'text': 'after'});
    await tester.pump();

    expect(written, ['after'],
        reason: 'the browser holds the read behind a permission prompt; Java gave up on it and '
            'went on, and the client must too');
  });

  testWidgets('the read is answered with its request and the text once the browser hands it over',
      (tester) async {
    await mount(tester);

    _deliver('Clipboard/read', {'reqId': 'r1'});
    await tester.pump();
    expect(answers, isEmpty);

    browserRead.complete({'text': 'pasted'});
    await tester.pump();

    expect(answers, [('r1', 'pasted')]);
  });

  testWidgets('a read the browser refuses is answered with no text', (tester) async {
    await mount(tester);

    _deliver('Clipboard/read', {'reqId': 'r2'});
    browserRead.completeError(PlatformException(code: 'NotAllowedError'));
    await tester.pump();

    expect(answers, [('r2', null)]);
  });
}
