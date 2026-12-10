// CTabFolder tabs are rounded buttons over the strip unless `disable_pill_tabs` is set, which
// brings back folder tabs framed with their page.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/ctabfolder.dart';
import 'package:swtflutter/src/gen/ctabitem.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/utils/pill_tab.dart';
import 'package:swtflutter/src/impl/utils/quiet_animations.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/theme/theme_extensions/ctabfolder_theme_extension.dart';

VCTabFolder _folder() => VCTabFolder()
  ..id = 10
  ..style = SWT.BORDER | SWT.CLOSE
  ..enabled = true
  ..visible = true
  ..tabHeight = 24
  ..selection = 0
  ..items = [
    for (var i = 0; i < 3; i++)
      VCTabItem()
        ..id = 11 + i
        ..text = 'View $i',
  ];

Future<void> _show(WidgetTester tester) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 360, height: 160, child: CTabFolderSwt<VCTabFolder>(value: _folder())),
    ),
  ));
  await tester.pumpAndSettle();
}

/// The tab buttons the folder draws: decorations rounded as a pill tab is.
Iterable<BoxDecoration> _pills(WidgetTester tester) => tester
    .widgetList<QuietAnimatedContainer>(
        find.descendant(of: find.byType(CTabFolderSwt<VCTabFolder>), matching: find.byType(QuietAnimatedContainer)))
    .map((box) => box.decoration)
    .whereType<BoxDecoration>()
    .where((d) => d.borderRadius == BorderRadius.circular(pillTabRadius));

CTabFolderThemeExtension _theme(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(CTabFolderSwt<VCTabFolder>))).extension<CTabFolderThemeExtension>()!;

void main() {
  setUp(resetConfigFlags);
  tearDown(resetConfigFlags);

  testWidgets('the tabs are rounded buttons by default', (tester) async {
    await _show(tester);
    expect(_pills(tester), isNotEmpty);
  });

  testWidgets('disable_pill_tabs draws folder tabs, with the strip in its own colour', (tester) async {
    await _show(tester);
    final pillStrip = _theme(tester).tabBarBackgroundColor;

    applyConfigFlags(ConfigFlags()..disable_pill_tabs = true);
    await _show(tester);
    expect(_pills(tester), isEmpty);
    expect(_theme(tester).tabBarBackgroundColor, isNot(pillStrip));
  });
}
