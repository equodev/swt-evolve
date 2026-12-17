import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/comm/channel_header.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/comm/tagged_values.dart';
import 'package:swtflutter/src/impl/menu_evolve.dart';
import 'channels.dart' as channels;
import 'menu_detect_ack.dart';

/// Delivers the `shown` ack that MenuHelper sends once SWT.Show has rebuilt the popup.
/// A context menu no longer opens on the click itself — it waits for this — so a test that
/// asserts the menu is visible has to stand in for Java and send it.
///
/// A right-click's menu waits for Java's MenuDetect verdict before it asks for SWT.Show, so the
/// verdicts still held are delivered first, as Java sends them.
Future<void> ackMenuShown(WidgetTester tester, int menuId) async {
  await ackHeldMenuDetects(tester);
  deliverMenuShown(menuId);
  await _pumpAfterAck(tester);
}

/// Three pumps: the microtask that dispatches the ack, the post-frame callback that opens the
/// menu, and the overlay's own first frame.
Future<void> _pumpAfterAck(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pumpAndSettle();
}

/// The ack alone, for a test that drives the frames after it itself.
void deliverMenuShown(int menuId) {
  final body = TaggedValues.encode(<String, Object?>{});
  EquoCommService.commForTesting.receiveBinary(channels.frame('Menu/$menuId/shown', body));
}

/// Stands in for Java answering every Show a menu still waits on: a cascade's submenu offers its
/// items only once its Show is answered, as a drop-down opens only then.
Future<void> ackPendingMenuShows(WidgetTester tester) async {
  // A menu shown twice before its first answer waits on two.
  for (var round = 0; round < 4 && MenuImpl.awaitingShown.isNotEmpty; round++) {
    for (final id in MenuImpl.awaitingShown) {
      deliverMenuShown(id);
    }
    await _pumpAfterAck(tester);
  }
  expect(MenuImpl.awaitingShown, isEmpty, reason: 'a Show is still unanswered after every answer was given');
}
