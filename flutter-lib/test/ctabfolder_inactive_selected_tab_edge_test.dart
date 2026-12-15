// The selected pill tab of a stack that does not hold focus is framed, so it reads as selected next
// to its unselected neighbours even when its fill matches the strip's ground.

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

VCTabFolder _folder({required bool active, VColor? selectionBackground}) => VCTabFolder()
  ..id = active ? 20 : 10
  ..style = SWT.CLOSE
  ..enabled = true
  ..visible = true
  ..selection = 0
  ..highlightEnabled = true
  ..highlight = active
  ..selectionBackground = selectionBackground
  ..items = [
    VCTabItem()
      ..id = active ? 21 : 11
      ..text = active ? 'Package Explorer' : 'Outline',
    VCTabItem()
      ..id = active ? 22 : 12
      ..text = active ? 'Project Explorer' : 'Task List',
  ];

Future<void> _show(WidgetTester tester, VColor? selectionBackground, ThemeMode theme) async {
  await tester.pumpWidget(EvolveApp(
    theme: theme,
    contentWidget: Column(children: [
      for (final active in [true, false])
        SizedBox(
          width: 360,
          height: 120,
          child: CTabFolderSwt<VCTabFolder>(
              value: _folder(active: active, selectionBackground: selectionBackground)),
        ),
    ]),
  ));
  await tester.pumpAndSettle();
}

/// The pill behind the tab labelled [label].
BoxDecoration _pill(WidgetTester tester, String label) {
  final at = tester.getCenter(find.text(label));
  return tester
      .widgetList<QuietAnimatedContainer>(find.byType(QuietAnimatedContainer))
      .map((c) => (c, c.decoration))
      .where((p) => p.$2 is BoxDecoration &&
          (p.$2! as BoxDecoration).borderRadius == BorderRadius.circular(pillTabRadius) &&
          tester.getRect(find.byWidget(p.$1)).contains(at))
      .map((p) => p.$2! as BoxDecoration)
      .first;
}

double _edgeAlpha(WidgetTester tester, String label) =>
    (_pill(tester, label).border! as Border).top.color.opacity;

void main() {
  setUp(resetConfigFlags);
  tearDown(resetConfigFlags);

  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    for (final fill in [null, VColor.fromArgb(0xFFFFFFFF)]) {
      final what = fill == null ? 'theme fill' : 'application fill';
      testWidgets('an inactive stack frames its selected tab ($what, $theme)', (tester) async {
        await _show(tester, fill, theme);

        expect(_edgeAlpha(tester, 'Outline'), greaterThan(0),
            reason: 'the selected tab of an inactive stack needs a cue of its own');
        expect(_edgeAlpha(tester, 'Task List'), 0);
      });

      testWidgets('the active stack frames its selected tab more strongly ($what, $theme)', (tester) async {
        await _show(tester, fill, theme);
        final idle = _pill(tester, 'Outline').border! as Border;
        final active = _pill(tester, 'Package Explorer').border! as Border;

        expect(active.top.color.a, greaterThan(idle.top.color.a));
      });
    }
  }
}
