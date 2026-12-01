// A close names its tab by the id of the tab whose button was pressed, not by the strip index:
// both presses of a double-click reach Java before the first close runs, so the second index holds
// the next tab; and a strip that shows other tabs than Java's list (a single-tab folder, a drag
// reorder Java has not applied yet) has indices that are not Java's.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/ctabfolder.dart';
import 'package:swtflutter/src/gen/ctabitem.dart';
import 'package:swtflutter/src/gen/event.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/widgets.dart' show wireChannelNames;

class _CapturingCTabFolderSwt extends CTabFolderSwt<VCTabFolder> {
  const _CapturingCTabFolderSwt({required super.value, required this.onEvent});

  final void Function(String ev, VEvent? payload) onEvent;

  @override
  void sendEvent(VCTabFolder val, int channel, VEvent? payload) =>
      onEvent(wireChannelNames[channel]!, payload);
}

VCTabFolder _folder(List<String> labels, {required int selection, bool single = false}) =>
    VCTabFolder()
      ..id = 1
      ..style = SWT.NONE
      ..enabled = true
      ..selection = selection
      ..single = single
      ..unselectedCloseVisible = true
      ..items = List.generate(
        labels.length,
        (i) => VCTabItem()
          ..id = 100 + i
          ..text = labels[i]
          ..showClose = true
          ..showing = true,
      );

/// Pumps [folder]; returns the events it sends Java.
Future<List<MapEntry<String, VEvent>>> _pump(WidgetTester tester, VCTabFolder folder) async {
  final events = <MapEntry<String, VEvent>>[];
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: SizedBox(
      width: 600,
      height: 200,
      child: _CapturingCTabFolderSwt(
        value: folder,
        onEvent: (ev, payload) => events.add(MapEntry(ev, payload ?? VEvent())),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  while (tester.takeException() != null) {}
  return events;
}

List<VEvent> _closes(List<MapEntry<String, VEvent>> events) =>
    events.where((e) => e.key == 'CTabFolder2/close').map((e) => e.value).toList();

/// The close button of the tab labelled [label]: the nearest one to its right.
Offset _closeOf(WidgetTester tester, String label) {
  final text = tester.getCenter(find.text(label)).dx;
  final xs = find.byIcon(Icons.close).evaluate().map((e) {
    final box = e.renderObject! as RenderBox;
    return box.localToGlobal(box.size.center(Offset.zero));
  }).where((c) => c.dx > text).toList()
    ..sort((a, b) => a.dx.compareTo(b.dx));
  expect(xs, isNotEmpty, reason: '$label shows a close button');
  return xs.first;
}

void main() {
  testWidgets('a double-click on a tab\'s close button names that tab in both closes',
      (WidgetTester tester) async {
    final events =
        await _pump(tester, _folder(['Sample A', 'Sample B', 'Sample C'], selection: 1));

    final x = _closeOf(tester, 'Sample B');
    expect(x.dx, lessThan(tester.getCenter(find.text('Sample C')).dx));
    await tester.tapAt(x);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(x);
    await tester.pumpAndSettle();

    final closes = _closes(events);
    expect(closes, hasLength(2));
    for (final close in closes) {
      expect(close.index, 1);
      expect(close.itemId, 101, reason: 'the close names Sample B, not whatever sits at index 1');
    }
  });

  testWidgets('a single-tab folder\'s close names the tab it shows', (WidgetTester tester) async {
    final events = await _pump(
        tester, _folder(['Sample A', 'Sample B', 'Sample C'], selection: 1, single: true));

    expect(find.text('Sample A'), findsNothing);
    await tester.tapAt(_closeOf(tester, 'Sample B'));
    await tester.pumpAndSettle();

    final closes = _closes(events);
    expect(closes, hasLength(1));
    expect(closes.single.itemId, 101,
        reason: 'the close names Sample B, not Sample A, the first tab in Java');
  });
}
