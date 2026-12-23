// A scroll with the mouse wheel or a trackpad counts as the user's: a rebuild must keep the offset, and the
// offset is reported to Java as the selection of the matching scroll bar (what `getOrigin` reads).

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/scrollbar.dart';
import 'package:swtflutter/src/gen/scrolledcomposite.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/scrolledcomposite_evolve.dart';

VRectangle _rect(int x, int y, int w, int h) => VRectangle()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

VScrollBar _bar(int id, {int selection = 0, int? increment}) => VScrollBar()
  ..id = id
  ..selection = selection
  ..maximum = 500
  ..thumb = 150
  ..increment = increment;

VScrolledComposite _sc({
  int verticalSelection = 0,
  int? horizontalIncrement,
  int? verticalIncrement,
}) => VScrolledComposite()
  ..id = 1
  ..style = SWT.H_SCROLL | SWT.V_SCROLL
  ..enabled = true
  ..bounds = _rect(0, 0, 150, 150)
  ..horizontalBar = _bar(10, increment: horizontalIncrement)
  ..verticalBar = _bar(11, selection: verticalSelection, increment: verticalIncrement)
  ..content = (VComposite()
    ..id = 2
    ..style = SWT.NONE
    ..enabled = true
    ..bounds = _rect(0, 0, 500, 500)
    ..children = [
      VComposite()
        ..id = 3
        ..style = SWT.NONE
        ..enabled = true
        ..bounds = _rect(0, 0, 10, 10),
    ]);

class _CapturingImpl
    extends ScrolledCompositeImpl<_CapturingSc, VScrolledComposite> {
  final sent = <(int, int)>[];

  @override
  void sendBarSelection(VScrollBar bar, int selection) =>
      sent.add((bar.id!, selection));
}

class _CapturingSc extends ScrolledCompositeSwt<VScrolledComposite> {
  const _CapturingSc({required super.value});

  @override
  State createState() => _CapturingImpl();
}

class _Harness {
  _Harness(this.tester, this.rebuild, this.impl);

  final WidgetTester tester;
  final VoidCallback rebuild;
  final _CapturingImpl impl;

  ScrollPosition get vertical => _position(Axis.vertical);

  ScrollPosition get horizontal => _position(Axis.horizontal);

  ScrollPosition _position(Axis axis) => tester
      .stateList<ScrollableState>(find.byType(Scrollable))
      .map((s) => s.position)
      .firstWhere((p) => p.axis == axis);

  Future<void> wheel(
    double dy, {
    double dx = 0,
    PointerDeviceKind kind = PointerDeviceKind.mouse,
    Offset at = const Offset(75, 75),
  }) async {
    final pointer = TestPointer(1, kind);
    await tester.sendEventToBinding(pointer.hover(at));
    await tester.sendEventToBinding(pointer.scroll(Offset(dx, dy)));
    await tester.pump();
  }
}

Future<_Harness> _pump(WidgetTester tester, VScrolledComposite value) async {
  late StateSetter setter;
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: SizedBox(
      width: 150,
      height: 150,
      child: StatefulBuilder(builder: (context, setState) {
        setter = setState;
        return _CapturingSc(value: value);
      }),
    ),
  ));
  await tester.pump();
  final impl = tester.state<_CapturingImpl>(find.byType(_CapturingSc));
  return _Harness(tester, () => setter(() {}), impl);
}

void main() {
  testWidgets('an offset reached with the mouse wheel survives a rebuild',
      (tester) async {
    final h = await _pump(tester, _sc());

    await h.wheel(120);
    expect(h.vertical.pixels, greaterThan(0), reason: 'sanity: the wheel scrolled');
    final scrolled = h.vertical.pixels;

    h.rebuild();
    await tester.pump();

    expect(h.vertical.pixels, scrolled);
  });

  testWidgets('a wheel scroll is reported as the selection of the vertical bar',
      (tester) async {
    final h = await _pump(tester, _sc());

    await h.wheel(120);

    expect(h.impl.sent, isNotEmpty);
    expect(h.impl.sent.last, (11, h.vertical.pixels.round()));
    expect(h.impl.sent.every((e) => e.$1 == 11), isTrue,
        reason: 'only the vertical bar moved');
  });

  testWidgets('a scroll is not reported again once Java holds that offset',
      (tester) async {
    final h = await _pump(tester, _sc());

    await h.wheel(120);
    final count = h.impl.sent.length;
    h.rebuild();
    await tester.pump();

    expect(h.impl.sent.length, count);
  });

  testWidgets('a wheel notch scrolls three lines of the bar increment, whatever its delta',
      (tester) async {
    final h = await _pump(tester, _sc(verticalIncrement: 16));

    await h.wheel(100);
    expect(h.vertical.pixels, 48);

    await h.wheel(120);
    expect(h.vertical.pixels, 96);
    expect(h.impl.sent.last, (11, 96));

    await h.wheel(-100);
    expect(h.vertical.pixels, 48);
  });

  testWidgets('a sideways notch scrolls three steps of the horizontal bar increment',
      (tester) async {
    final h = await _pump(tester, _sc(horizontalIncrement: 7, verticalIncrement: 16));

    await h.wheel(0, dx: 100);

    expect(h.horizontal.pixels, 21);
    expect(h.vertical.pixels, 0);
  });

  testWidgets('a notch over the vertical bar scrolls three lines of its increment',
      (tester) async {
    final h = await _pump(tester, _sc(verticalIncrement: 16));

    // The thumb of the vertical bar, at the right edge from the top.
    await h.wheel(100, at: const Offset(147, 20));

    expect(h.vertical.pixels, 48);
  });

  testWidgets('a mouse delta below a notch scrolls by its own travel', (tester) async {
    final h = await _pump(tester, _sc(verticalIncrement: 16));

    await h.wheel(2);

    expect(h.vertical.pixels, 2);
  });

  testWidgets('a trackpad delta as large as a notch scrolls by its own travel', (tester) async {
    final h = await _pump(tester, _sc(verticalIncrement: 16));

    await h.wheel(30, kind: PointerDeviceKind.trackpad);

    expect(h.vertical.pixels, 30);
  });

  testWidgets('before any user scroll the view follows the selection of the bar',
      (tester) async {
    final h = await _pump(tester, _sc(verticalSelection: 80));

    expect(h.vertical.pixels, 80);
    expect(h.impl.sent, isEmpty, reason: 'a programmatic offset is not a user scroll');
  });
}
