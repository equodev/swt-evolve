// A DropTarget on a StyledText (a text editor accepting a dragged snippet) is entered and dropped on,
// although a StyledText is never wrapped as a drag source.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/comm_frame.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/gen/canvas.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/styledtext.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/styledtext_evolve.dart';

VRectangle _rect(int x, int y, int w, int h) => VRectangle()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

VCanvas _source() => VCanvas()
  ..id = 1
  ..style = SWT.BORDER
  ..enabled = true
  ..visible = true
  ..dragSource = true
  ..bounds = _rect(0, 0, 200, 200);

VStyledText _editor({int? dropTargetId = 9}) => VStyledText()
  ..swt = 'StyledText'
  ..id = 2
  ..style = SWT.BORDER | SWT.MULTI
  ..enabled = true
  ..visible = true
  ..editable = true
  ..caretOffset = 0
  ..text = 'void entry(void)\n{\n}\n'
  ..dropTargetId = dropTargetId
  ..bounds = _rect(300, 0, 300, 200);

Widget _placed(VRectangle b, Widget child) => Positioned(
      left: b.x.toDouble(),
      top: b.y.toDouble(),
      width: b.width.toDouble(),
      height: b.height.toDouble(),
      child: child,
    );

List<String> _dropEvents() => EquoCommService.commForTesting.sentFrames
    .map(EquoCommBase.decodeFrame)
    .map((f) => f.$1)
    .where((action) => action.startsWith('DropTarget/9/Drop/'))
    .map((action) => action.substring('DropTarget/9/Drop/'.length))
    .toList();

Widget _app(VCanvas source, VStyledText editor) => EvolveApp(
      theme: ThemeMode.light,
      contentWidget: SizedBox(
        width: 600,
        height: 200,
        child: Stack(children: [
          _placed(source.bounds!, CanvasSwt<VCanvas>(value: source)),
          _placed(editor.bounds!, StyledTextSwt<VStyledText>(value: editor)),
        ]),
      ),
    );

Future<void> _dragSourceToEditor(WidgetTester tester) async {
  const start = Offset(100, 20);
  const end = Offset(400, 30);
  final gesture = await tester.startGesture(start);
  await tester.pump(const Duration(milliseconds: 50));
  const steps = 8;
  for (var i = 1; i <= steps; i++) {
    await gesture.moveTo(Offset.lerp(start, end, i / steps)!);
    await tester.pump(const Duration(milliseconds: 20));
  }
  await gesture.up();
  await tester.pumpAndSettle();
  // Nothing answers the dragStart verdict here; let the fail-open timer run out.
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('a drag enters and drops on a StyledText DropTarget', (tester) async {
    EquoCommBase.recordSentFrames = true;
    addTearDown(() => EquoCommBase.recordSentFrames = false);
    await tester.pumpWidget(_app(_source(), _editor()));
    await tester.pumpAndSettle();
    EquoCommService.commForTesting.clearSentFrames();

    await _dragSourceToEditor(tester);

    final events = _dropEvents();
    expect(events, contains('dragEnter'));
    expect(events, contains('drop'));
  });

  testWidgets('a DropTarget attached to a focused StyledText later keeps its focus and takes drops',
      (tester) async {
    EquoCommBase.recordSentFrames = true;
    addTearDown(() => EquoCommBase.recordSentFrames = false);
    final source = _source();
    await tester.pumpWidget(_app(source, _editor(dropTargetId: null)));
    await tester.pumpAndSettle();
    final editorFocus = find.byWidgetPredicate((w) => w is Focus && w.focusNode?.debugLabel == 'StyledText');
    final focused = tester.widget<Focus>(editorFocus).focusNode!..requestFocus();
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, same(focused));

    // Applied as the registry applies a frame: into the held state, then setValue.
    final impl = tester.state<StyledTextImpl>(find.byType(StyledTextSwt<VStyledText>));
    impl.state.dropTargetId = 9;
    // ignore: invalid_use_of_protected_member
    impl.setValue(impl.state);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, same(focused));

    EquoCommService.commForTesting.clearSentFrames();
    await _dragSourceToEditor(tester);
    expect(_dropEvents(), contains('drop'));
  });
}
