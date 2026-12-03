// An EwtWidget region must be able to act as an SWT DnD drop target, so a workbench drag source
// (project explorer, data tree) can drop onto an EWT view the way it drops onto any Control. The
// region renders an EWT-built subtree and overrides buildComposite(), so it has to apply wrapDnd()
// itself — otherwise an attached SWT DropTarget is serialized onto the region but silently ignored,
// and the region never becomes a Flutter DragTarget. (The dropped data is resolved Java-side and
// never crosses into Flutter; this only proves the Flutter drop surface exists.)

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/comm_frame.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/custom/ewt_evolve.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/label.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/utils/dnd_utils.dart';

import 'support/drag_gesture.dart';

VComposite _region(int id, {int? dropTargetId}) => VComposite()
  ..id = id
  ..style = SWT.NONE
  ..enabled = true
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 200
    ..height = 120)
  ..dropTargetId = dropTargetId;

Future<void> _pumpRegion(WidgetTester tester, VComposite value) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: SizedBox(
      width: 200,
      height: 120,
      child: EwtWidgetSwt(value: value),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  // The region draws an EWT subtree via this hook; a bare keyed box stands in for it here.
  setUp(() => ewtRegionBuilder = (int id) => const SizedBox.expand(key: Key('ewt-subtree')));
  tearDown(() => ewtRegionBuilder = null);

  testWidgets('a region with a DropTarget attached becomes a Flutter DragTarget', (tester) async {
    await _pumpRegion(tester, _region(1, dropTargetId: 9));

    expect(find.byKey(const Key('ewt-subtree')), findsOneWidget,
        reason: 'the EWT subtree still renders');
    expect(find.byType(DragTarget<DndDragPayload>), findsOneWidget,
        reason: 'the region is wrapped as an SWT drop target so a drag can land on it');
  });

  testWidgets('a region with no DnD attached is not wrapped as a drop target', (tester) async {
    await _pumpRegion(tester, _region(1));

    expect(find.byKey(const Key('ewt-subtree')), findsOneWidget);
    expect(find.byType(DragTarget<DndDragPayload>), findsNothing,
        reason: 'wrapDnd stays a no-op when nothing is attached, so unrelated regions are unchanged');
  });

  // The end-to-end drop path: dragging a source onto the region fires the SWT DropTarget's drop
  // on Java (a '/Drop/drop' frame to the region's dropTargetId), exactly as it would for any
  // Control. Without wrapDnd on the region the drag has nothing to land on and no frame is sent.
  testWidgets('dropping on the region sends the drop to the region\'s Java DropTarget', (tester) async {
    EquoCommBase.recordSentFrames = true;
    addTearDown(() => EquoCommBase.recordSentFrames = false);

    final source = VLabel()
      ..id = 1
      ..style = SWT.NONE
      ..enabled = true
      ..text = 'well'
      ..bounds = (VRectangle()..x = 10..y = 10..width = 120..height = 30)
      ..dragSource = true;
    final region = _region(2, dropTargetId: 77)
      ..bounds = (VRectangle()..x = 40..y = 120..width = 220..height = 160);

    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: SizedBox(
        width: 320,
        height: 320,
        child: Stack(children: [
          Positioned(left: 10, top: 10, width: 120, height: 30, child: LabelSwt<VLabel>(value: source)),
          Positioned(left: 40, top: 120, width: 220, height: 160, child: EwtWidgetSwt(value: region)),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
    EquoCommService.commForTesting.clearSentFrames();

    await dragInSteps(tester, tester.getCenter(find.text('well')),
        tester.getCenter(find.byKey(const Key('ewt-subtree'))));
    await tester.pumpAndSettle();
    // Nothing answers the dragStart verdict here; let the fail-open timer run out.
    await tester.pump(const Duration(milliseconds: 400));

    final dropFrames = EquoCommService.commForTesting.sentFrames
        .map(EquoCommBase.decodeFrame)
        .where((f) => f.$1.endsWith('/Drop/drop'))
        .toList();
    expect(dropFrames, isNotEmpty,
        reason: 'the drop on the EWT region must reach its Java DropTarget');
  });
}
