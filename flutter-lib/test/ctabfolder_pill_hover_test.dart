// A pill tab lights under the pointer, the selected one too when the application set its
// selection background, and a glow follows the pointer inside the hovered tab only.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/ctabfolder.dart';
import 'package:swtflutter/src/gen/ctabitem.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/utils/pill_tab.dart';
import 'package:swtflutter/src/impl/utils/quiet_animations.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

VCTabFolder _folder({int selectionBackground = 0xFF2A4D6E}) => VCTabFolder()
  ..id = 10
  ..style = SWT.BORDER | SWT.CLOSE
  ..enabled = true
  ..visible = true
  ..tabHeight = 24
  ..selection = 0
  ..selectionBackground = VColor.fromArgb(selectionBackground)
  ..items = [
    for (var i = 0; i < 3; i++)
      VCTabItem()
        ..id = 11 + i
        ..text = 'View $i',
  ];

Future<void> _show(WidgetTester tester, {ThemeMode theme = ThemeMode.dark, VCTabFolder? folder}) async {
  await tester.pumpWidget(EvolveApp(
    theme: theme,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 360, height: 160, child: CTabFolderSwt<VCTabFolder>(value: folder ?? _folder())),
    ),
  ));
  await tester.pumpAndSettle();
}

/// The fill of the pill behind the tab labelled [label].
Color? _pillFill(WidgetTester tester, String label) {
  final pills = tester
      .widgetList<QuietAnimatedContainer>(find.byType(QuietAnimatedContainer))
      .where((c) => c.decoration is BoxDecoration &&
          (c.decoration! as BoxDecoration).borderRadius == BorderRadius.circular(pillTabRadius));
  final at = tester.getCenter(find.text(label));
  for (final pill in pills) {
    final rect = tester.getRect(find.byWidget(pill));
    if (rect.contains(at)) return (pill.decoration! as BoxDecoration).color;
  }
  return null;
}

/// How visible the glow inside the tab labelled [label] is.
double _glow(WidgetTester tester, String label) {
  final at = tester.getCenter(find.text(label));
  for (final element in find.byType(PillGlow).evaluate()) {
    if (tester.getRect(find.byElementPredicate((e) => e == element)).contains(at)) {
      return tester
          .widget<AnimatedOpacity>(
              find.descendant(of: find.byElementPredicate((e) => e == element), matching: find.byType(AnimatedOpacity)))
          .opacity;
    }
  }
  return -1;
}

void main() {
  setUp(resetConfigFlags);
  tearDown(resetConfigFlags);

  testWidgets('the selected tab lights under the pointer when the application set its colour', (tester) async {
    await _show(tester);
    final still = _pillFill(tester, 'View 0');

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('View 0')));
    await tester.pumpAndSettle();

    expect(_pillFill(tester, 'View 0'), isNot(still));
  });

  testWidgets('the glow shows in the hovered tab only, and leaves with the pointer', (tester) async {
    await _show(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);

    await mouse.moveTo(tester.getCenter(find.text('View 1')));
    await tester.pumpAndSettle();
    expect(_glow(tester, 'View 1'), 1);
    expect(_glow(tester, 'View 2'), 0);

    await mouse.moveTo(const Offset(350, 150));
    await tester.pumpAndSettle();
    expect(_glow(tester, 'View 1'), 0);
  });

  testWidgets('a tab losing or taking the selection fades in its own colour, never through grey',
      (tester) async {
    const ground = 0xFFFFFFFF;
    await _show(tester, theme: ThemeMode.light, folder: _folder(selectionBackground: ground));
    await tester.tap(find.text('View 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));

    for (final label in ['View 0', 'View 1']) {
      final fill = _pillFill(tester, label)!;
      expect(fill.value & 0xFFFFFF, ground & 0xFFFFFF, reason: '$label mid-fade is $fill');
    }
  });
}
