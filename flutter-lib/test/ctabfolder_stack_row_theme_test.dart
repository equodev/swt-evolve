// A workbench styles every stack's CTabFolder with a background of its own. A stack shows its own
// minimize and maximize controls, which sit on the theme's tab row colour, so the row they share
// takes that colour too; a folder without them keeps the application's background.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/ctabfolder.dart';
import 'package:swtflutter/src/gen/ctabitem.dart';
import 'package:swtflutter/src/gen/label.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
// ignore: unused_import
import 'package:swtflutter/src/impl/ctabfolder_evolve.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/theme/theme_extensions/ctabfolder_theme_extension.dart';

const _folderWidth = 500;
const _folderHeight = 300;
const _tabHeight = 24;
const _appGrey = 0xFF8A8A8A;

VRectangle _rect(int x, int y, int width, int height) => VRectangle()
  ..x = x
  ..y = y
  ..width = width
  ..height = height;

VCTabItem _tab(int id, String text) => VCTabItem()
  ..id = id
  ..text = text
  ..showClose = false
  ..showing = id == 10
  ..control = (VLabel()
    ..id = id + 1000
    ..visible = id == 10
    ..text = 'PAGE $id'
    ..bounds = _rect(1, _tabHeight + 1, _folderWidth - 2, _folderHeight - _tabHeight - 2));

VCTabFolder _folder({required bool stackControls}) => VCTabFolder()
  ..id = 1000
  ..style = SWT.BORDER
  ..tabHeight = _tabHeight
  ..selection = 0
  ..background = VColor.fromArgb(_appGrey)
  ..bounds = _rect(0, 0, _folderWidth, _folderHeight)
  ..minimizeVisible = stackControls
  ..maximizeVisible = stackControls
  ..items = [_tab(10, 'Data'), _tab(11, 'Sequences')];

Color? _paint(Widget w) {
  if (w is Container) {
    final d = w.decoration;
    return w.color ?? (d is BoxDecoration ? d.color : null);
  }
  if (w is DecoratedBox) {
    final d = w.decoration;
    return d is BoxDecoration ? d.color : null;
  }
  if (w is ColoredBox) return w.color;
  return null;
}

/// The colours the folder's tab strip paints, and the theme's tab-row colour.
Future<({Set<int> strip, int themeRow})> _rowColours(WidgetTester tester, {required bool stackControls}) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: _folderWidth.toDouble(),
        height: _folderHeight.toDouble(),
        child: CTabFolderSwt<VCTabFolder>(value: _folder(stackControls: stackControls)),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump();
  while (tester.takeException() != null) {}
  expect(find.text('Sequences'), findsOneWidget);
  // The tab strip only: the page below keeps the folder's background either way.
  final strip = find.ancestor(
      of: find.text('Sequences'), matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == '_CTabBar'));
  expect(strip, findsOneWidget);
  final themeRow =
      Theme.of(tester.element(strip)).extension<CTabFolderThemeExtension>()!.tabBarBackgroundColor.toARGB32();
  final colours = {
    for (final element in find.descendant(of: strip, matching: find.byWidgetPredicate((w) => _paint(w) != null)).evaluate())
      _paint(element.widget)!.toARGB32(),
  };
  return (strip: colours, themeRow: themeRow);
}

void main() {
  setUp(() => setConfigFlags(ConfigFlags()
    ..use_swt_colors = true
    ..use_swt_border = true));
  tearDown(resetConfigFlags);

  testWidgets('a stack with minimize and maximize controls paints its tab row in the theme colour',
      (tester) async {
    final colours = await _rowColours(tester, stackControls: true);
    expect(colours.strip, isNot(contains(_appGrey)));
    expect(colours.strip, contains(colours.themeRow));
  });

  testWidgets('a folder without them keeps the application background on its tab row', (tester) async {
    expect((await _rowColours(tester, stackControls: false)).strip, contains(_appGrey));
  });
}
