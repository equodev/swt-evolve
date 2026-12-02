// An app's own MouseListener on the underlying SWT List can open the selected item directly
// on mouseUp (mouseUp -> performCommand()), not via Selection/DefaultSelection.
// A List item click must therefore emit SWT MouseDown/MouseUp, in native order around the
// Selection, or the item never opens. Before the fix the item's tap detector consumed the
// pointer and only Selection was sent.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/event.dart';
import 'package:swtflutter/src/gen/list.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/utils/double_tap_detector.dart';
import 'support/batched_click.dart';

/// Records the events the List impl fires on `widget`, so the test can assert both that
/// MouseUp is emitted and that it comes after the selection is applied.
class _RecordingListSwt extends ListSwt<VList> {
  final List<String> calls;
  const _RecordingListSwt({required VList value, required this.calls})
      : super(value: value);

  @override
  void sendMouseMouseDown(VList val, VEvent? payload) => calls.add('MouseDown');

  @override
  void sendMouseMouseUp(VList val, VEvent? payload) => calls.add('MouseUp');

  @override
  void sendMouseMouseDoubleClick(VList val, VEvent? payload) => calls.add('MouseDoubleClick');

  @override
  void sendSelectionSelection(VList val, VEvent? payload) =>
      calls.add('Selection:${val.selection}');

  @override
  void sendSelectionDefaultSelection(VList val, VEvent? payload) =>
      calls.add('DefaultSelection:${payload?.segments}:${payload?.stateMask}');
}

/// One press and release with explicit timestamps: the click count chains on PointerEvent.timeStamp,
/// which tester.tap leaves at a constant.
Future<void> _click(WidgetTester tester, Offset at, Duration when) async {
  final gesture = await tester.createGesture(buttons: kPrimaryButton);
  await gesture.down(at, timeStamp: when);
  await gesture.up(timeStamp: when + const Duration(milliseconds: 20));
}

VList _list(List<String> items) => VList()
  ..id = 1
  ..style = SWT.SINGLE
  ..enabled = true
  ..items = items
  ..selection = <int>[]
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 300
    ..height = 200);

void main() {
  testWidgets('a press released in the same batch still selects its item before the MouseUp', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: SizedBox(
        width: 300,
        height: 200,
        child: _RecordingListSwt(value: _list(['Alpha', 'Bravo', 'Charlie']), calls: calls),
      ),
    ));
    await tester.pump();

    clickInOneBatch(tester, tester.getCenter(find.text('Bravo')));
    await tester.pump(Duration.zero);

    expect(calls, ['MouseDown', 'Selection:[1]', 'MouseUp']);
  });

  testWidgets(
    'clicking a List item emits MouseDown, then Selection, then MouseUp',
    (tester) async {
      final calls = <String>[];
      final value = _list(['Alpha', 'Bravo', 'Charlie']);

      await tester.pumpWidget(EvolveApp(
        theme: ThemeMode.light,
        contentWidget: SizedBox(
          width: 300,
          height: 200,
          child: _RecordingListSwt(value: value, calls: calls),
        ),
      ));
      await tester.pump();

      // The selected/hover overlay Container sits above the Text in the item's Stack, so the
      // Text's exact centre is covered; the tap still lands on the item's tap detector.
      await tester.tap(find.text('Bravo'), warnIfMissed: false);
      await tester.pump(Duration.zero);

      expect(
        calls,
        equals(['MouseDown', 'Selection:[1]', 'MouseUp']),
        reason: "App MouseListeners open the item on the List's mouseUp, with the "
            'selection already applied.',
      );
    },
  );

  testWidgets(
    'the second press of a double click reports DefaultSelection, with the button held, and no '
    'Selection',
    (tester) async {
      final calls = <String>[];
      final value = _list(['Alpha', 'Bravo', 'Charlie']);

      await tester.pumpWidget(EvolveApp(
        theme: ThemeMode.light,
        contentWidget: SizedBox(
          width: 300,
          height: 200,
          child: _RecordingListSwt(value: value, calls: calls),
        ),
      ));
      await tester.pump();

      final bravo = tester.getCenter(find.text('Bravo'));
      await _click(tester, bravo, const Duration(seconds: 1));
      await _click(tester, bravo, const Duration(seconds: 1, milliseconds: 150));
      await tester.pump(Duration.zero);

      expect(
        calls,
        equals([
          'MouseDown', 'Selection:[1]', 'MouseUp',
          'MouseDown', 'MouseDoubleClick', 'DefaultSelection:[1]:${SWT.BUTTON1}', 'MouseUp',
        ]),
        reason: 'Win32 and GTK report the double click before its release, with the button held, '
            'and the second press selects nothing new',
      );
    },
  );

}
