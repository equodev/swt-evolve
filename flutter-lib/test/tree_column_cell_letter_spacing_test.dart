// A multi-column tree's cell text keeps the font's own letter spacing, in every column and in both
// themes, as a native tree draws it: the small body style it is drawn in carries tracking meant for
// Evolve's own chrome.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/tree.dart';
import 'package:swtflutter/src/gen/treecolumn.dart';
import 'package:swtflutter/src/gen/treeitem.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

VTreeColumn _column(int id, String text) => VTreeColumn()
  ..id = id
  ..text = text
  ..width = 200;

VTree _tree() => VTree()
  ..id = 1
  ..style = SWT.SINGLE
  ..enabled = true
  ..headerVisible = true
  ..columns = [_column(2, 'Name'), _column(3, 'Version'), _column(4, 'Description')]
  ..items = [
    VTreeItem()
      ..id = 10
      ..text = 'module'
      ..texts = ['module', '2.4.1', 'Driver for the serial port'],
  ]
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 600
    ..height = 200);

Future<void> _pump(WidgetTester tester, ThemeMode theme) async {
  final reportError = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exceptionAsString().contains('overflowed')) return;
    reportError?.call(details);
  };
  addTearDown(() => FlutterError.onError = reportError);
  await tester.pumpWidget(EvolveApp(
    theme: theme,
    contentWidget: SizedBox(width: 600, height: 200, child: TreeSwt<VTree>(value: _tree())),
  ));
  await tester.pumpAndSettle();
}

double _letterSpacing(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style?.letterSpacing ?? 0;

void main() {
  setUp(() => setConfigFlags(ConfigFlags()));

  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('every cell of a columned tree draws with no letter spacing (${theme.name})',
        (tester) async {
      await _pump(tester, theme);

      for (final text in ['module', '2.4.1', 'Driver for the serial port']) {
        expect(_letterSpacing(tester, text), 0, reason: '"$text" is drawn with extra tracking');
      }
    });
  }
}
