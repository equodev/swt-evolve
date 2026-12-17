// A control's tooltip goes down once the pointer is no longer over that control, including when it
// moves on to a child: natively the deepest control under the pointer owns the tooltip, so a parent
// keeps no tooltip up over a child that has none. A child hidden under the pointer stops being the
// control under it, as an editor's page does when another editor comes to the front; hiding it sends
// Java nothing by itself, and the next crossing reports the hover from where the pointer is then.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/canvas.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/comm/comm_frame.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/gen/widget.dart';
import 'package:swtflutter/src/gen/widgets.dart' show WireKey;
import 'package:swtflutter/src/impl/control_evolve.dart';
import 'package:swtflutter/testing/deliver.dart';

import 'support/sent_events.dart';

const String _tip = 'parent tip';

VRectangle _rect(int x, int y, int w, int h) => VRectangle()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

/// A Composite with a tooltip whose lower part is a Canvas without one: its top strip is its own.
VComposite _parent() => VComposite()
  ..swt = 'Composite'
  ..id = 21
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..toolTipText = _tip
  ..bounds = _rect(0, 0, 400, 200)
  ..children = [
    VCanvas()
      ..swt = 'Canvas'
      ..id = 22
      ..style = SWT.NONE
      ..enabled = true
      ..visible = true
      ..bounds = _rect(0, 40, 400, 160),
  ];

VCanvas _page(int id, {required bool visible, int seq = 0}) => VCanvas()
  ..swt = 'Canvas'
  ..id = id
  ..seq = seq
  ..style = SWT.NONE
  ..enabled = true
  ..visible = visible
  ..bounds = _rect(0, 40, 400, 160);

/// A Composite with a tooltip holding two pages in the same place below its top strip, as a folder
/// holds its editors: the first shown, the second hidden.
VComposite _folder({int seq = 0}) => VComposite()
  ..swt = 'Composite'
  ..id = 31
  ..seq = seq
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..toolTipText = _tip
  ..bounds = _rect(0, 0, 400, 200)
  ..children = [_page(32, visible: true, seq: seq), _page(33, visible: false, seq: seq)];

/// A Composite with two Canvases side by side below its top strip.
VComposite _pair({int seq = 0}) => VComposite()
  ..swt = 'Composite'
  ..id = 41
  ..seq = seq
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..bounds = _rect(0, 0, 400, 200)
  ..children = [_side(42, 0, seq: seq), _side(43, 200, seq: seq)];

VCanvas _side(int id, int x, {bool visible = true, int seq = 0}) => VCanvas()
  ..swt = 'Canvas'
  ..id = id
  ..seq = seq
  ..style = SWT.NONE
  ..enabled = true
  ..visible = visible
  ..bounds = _rect(x, 40, 200, 160);

/// The text of the tooltip control [id] has on screen, else null.
String? _shownTip(WidgetTester tester, int id) => tester
    .state<ControlImpl>(find.byWidgetPredicate((w) => w is WidgetSwt && w.value.id == id))
    .shownToolTipText;

final _restDelay = Duration(milliseconds: ControlImpl.hoverDelayMs + 50);

/// The MouseTrack events sent so far, as (channel, x, y).
List<(String, int?, int?)> _mouseTrack() => sentEvents()
    .where((e) => e.$1.contains('/MouseTrack/'))
    .map((e) => (e.$1, e.$2['x'] as int?, e.$2['y'] as int?))
    .toList();

void main() {
  setUp(() => EquoCommBase.recordSentFrames = true);
  tearDown(() {
    EquoCommBase.recordSentFrames = false;
    EquoCommService.commForTesting.clearSentFrames();
  });

  testWidgets('a tooltip goes down when the pointer moves on to a child without one',
      (tester) async {
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 400, height: 200, child: CompositeSwt<VComposite>(value: _parent())),
      ),
    ));
    await tester.pumpAndSettle();

    final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: const Offset(500, 500));
    addTearDown(g.removePointer);
    await g.moveTo(const Offset(30, 20));
    await tester.pump(_restDelay);
    await tester.pump();
    expect(_shownTip(tester, 21), _tip, reason: 'resting on the parent opens its tooltip');

    await g.moveTo(const Offset(30, 120));
    await tester.pump();
    await tester.pump(_restDelay);
    await tester.pump();

    expect(_shownTip(tester, 21), isNull,
        reason: 'the pointer is over the child, which has no tooltip of its own');
  });

  testWidgets('a tooltip goes down over a page shown in place of one hidden under the pointer',
      (tester) async {
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 400, height: 200, child: CompositeSwt<VComposite>(value: _folder())),
      ),
    ));
    await deliverWhole(_folder(seq: 10));
    await tester.pumpAndSettle();

    final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: const Offset(500, 500));
    addTearDown(g.removePointer);
    await g.moveTo(const Offset(30, 120));
    await tester.pumpAndSettle();

    await deliverChange(_page(32, visible: false, seq: 11), keys: [WireKey.k_Control_visible], base: 10);
    await deliverChange(_page(33, visible: true, seq: 11), keys: [WireKey.k_Control_visible], base: 10);
    await tester.pumpAndSettle();

    await g.moveTo(const Offset(30, 20));
    await tester.pump(_restDelay);
    await tester.pump();
    expect(_shownTip(tester, 31), _tip, reason: 'resting on the top strip opens its tooltip');

    await g.moveTo(const Offset(30, 120));
    await tester.pump();
    await tester.pump(_restDelay);
    await tester.pump();

    expect(_shownTip(tester, 31), isNull,
        reason: 'the pointer is over the page now shown, which has no tooltip of its own');
  });

  testWidgets('hiding the control under the pointer sends nothing until the pointer crosses again',
      (tester) async {
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 400, height: 200, child: CompositeSwt<VComposite>(value: _pair())),
      ),
    ));
    await deliverWhole(_pair(seq: 10));
    await tester.pumpAndSettle();

    final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: const Offset(500, 500));
    addTearDown(g.removePointer);
    await g.moveTo(const Offset(30, 120));
    await tester.pumpAndSettle();
    expect(_mouseTrack().map((e) => e.$1), contains('Canvas/42/MouseTrack/MouseEnter'));
    EquoCommService.commForTesting.clearSentFrames();

    await deliverChange(_side(42, 0, visible: false, seq: 11), keys: [WireKey.k_Control_visible], base: 10);
    await tester.pumpAndSettle();
    await tester.pump(_restDelay);
    expect(_mouseTrack(), isEmpty, reason: 'hiding a control is no pointer crossing');

    await g.moveTo(const Offset(250, 120));
    await tester.pumpAndSettle();
    expect(_mouseTrack().where((e) => !e.$1.endsWith('MouseHover')), [
      ('Canvas/42/MouseTrack/MouseExit', 250, 80),
      ('Canvas/43/MouseTrack/MouseEnter', 50, 80),
    ], reason: 'the crossing into the sibling ends the hidden one\'s hover, both at the pointer');
  });
}
