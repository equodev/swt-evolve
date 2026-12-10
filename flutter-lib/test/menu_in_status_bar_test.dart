// A Shell whose status bar takes its menu (`menuInStatusBar`) opens it from a button on that bar.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/src/comm/v_registry.dart';
import 'package:swtflutter/src/custom/controls_item.dart';
import 'package:swtflutter/src/custom/toolbar_composite.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/control.dart';
import 'package:swtflutter/src/gen/decorations.dart';
import 'package:swtflutter/src/gen/label.dart';
import 'package:swtflutter/src/gen/menu.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/decorations_align.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

import 'delivery/support/deliver.dart';
import 'support/menu_bar_fixtures.dart';

const int _stripHeight = 28;
const int _barHeight = 30;
const int _barTop = 300 - _barHeight;

/// Where Java puts the bar's first contribution: past the room it keeps for the menu button.
const int _statusLineX = 36;

VLabel _label(int id, String text, VRectangle bounds) => VLabel()
  ..id = id
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..bounds = bounds
  ..text = text;

VLabel _body() => _label(20, 'Body', rect(0, 0, 200, 20));

VComposite _statusBar({bool withContribution = true}) => VComposite()
  ..id = 30
  ..swt = 'StatusBar'
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..bounds = rect(0, _barTop, viewportWidth.toInt(), _barHeight)
  ..children = withContribution
      ? <VControl>[_label(31, 'Status line', rect(_statusLineX, 5, 200, 20))]
      : <VControl>[];

VDecorations _shell({
  required List<VControl> children,
  required bool ownMenuStrip,
  required bool menuInStatusBar,
}) =>
    decorations(
      menuBar: fileMenuBar(),
      children: children,
      ownMenuStrip: ownMenuStrip,
      menuStripHeight: _stripHeight,
    )..menuInStatusBar = menuInStatusBar;

Future<void> _pump(WidgetTester tester, VDecorations shell,
    {DecorationsAlign align = DecorationsAlign.vleft}) async {
  VRegistry.instance.clear();
  resetMainToolbars();
  setConfigFlags(ConfigFlags()
    ..decorations_align = align
    ..show_scaling_control = true
    // The chevron is the rightmost control without the appearance buttons after it.
    ..disable_appearance_toggles = true
    ..csd_placement = 'false');
  freshClient();
  await pumpDecorations(tester, shell);
  // The optional controls follow the main toolbar's tracking, which settles a frame later.
  await tester.pump();
}

final _bar = find.byType(StatusBarComposite);
final _menuIcon = find.byIcon(Icons.menu);
final _iconInBar = find.descendant(of: _bar, matching: _menuIcon);
final _chevron = find.byTooltip('Expand controls');
final _chevronInBar = find.descendant(of: _bar, matching: _chevron);
final _stripItem = find.text('File');

void main() {
  setUp(resetConfigFlags);
  tearDown(() {
    resetConfigFlags();
    resetMainToolbars();
  });

  for (final align in [DecorationsAlign.vleft, DecorationsAlign.hleft]) {
    group('$align', () {
      testWidgets('the menu button sits at the left end of the status bar and no strip is drawn',
          (tester) async {
        await _pump(
            tester,
            _shell(
                children: [_body(), _statusBar()], ownMenuStrip: false, menuInStatusBar: true),
            align: align);

        expect(_iconInBar, findsOneWidget);
        expect(_menuIcon, findsOneWidget, reason: 'one menu button in the window');
        final bar = tester.getRect(_bar);
        final button = tester.getRect(_iconInBar);
        expect(button.left - bar.left, lessThan(8), reason: 'at the left end of the bar');
        expect(button.right, lessThanOrEqualTo(tester.getTopLeft(find.text('Status line')).dx),
            reason: 'in the room Java keeps for it, clear of the status line');
        expect(_stripItem, findsNothing, reason: 'no strip above the client area');
        expect(tester.getTopLeft(find.text('Body')).dy, lessThan(_stripHeight),
            reason: 'the client area starts at the top of the Shell');
      });
    });
  }

  testWidgets('the menu opens upwards from the button', (tester) async {
    await _pump(tester,
        _shell(children: [_body(), _statusBar()], ownMenuStrip: false, menuInStatusBar: true));

    await tester.tap(_iconInBar);
    await tester.pumpAndSettle();

    expect(_stripItem, findsOneWidget, reason: 'the button opens the menu bar\'s items');
    expect(tester.getRect(_stripItem).bottom, lessThanOrEqualTo(tester.getRect(_iconInBar).top),
        reason: 'above the button, inside the page');
  });

  testWidgets('the theme palette and scaling control sit at the right end of the status bar',
      (tester) async {
    await _pump(tester,
        _shell(children: [_body(), _statusBar()], ownMenuStrip: false, menuInStatusBar: true));

    expect(_chevron, findsOneWidget, reason: 'once in the window');
    expect(_chevronInBar, findsOneWidget);
    expect(tester.getRect(_bar).right - tester.getRect(_chevronInBar).right, lessThan(8),
        reason: 'at the right end of the bar');
  });

  testWidgets('a Shell whose status bar is empty keeps its own strip and its controls',
      (tester) async {
    await _pump(
        tester,
        _shell(
            children: [_body(), _statusBar(withContribution: false)],
            ownMenuStrip: true,
            menuInStatusBar: false));

    expect(_stripItem, findsOneWidget);
    expect(_menuIcon, findsNothing);
    expect(tester.getTopLeft(find.text('Body')).dy, greaterThanOrEqualTo(_stripHeight));
    expect(_chevron, findsOneWidget);
    expect(_chevronInBar, findsNothing);
  });

  testWidgets('a Shell with no status bar keeps its own strip and its controls', (tester) async {
    await _pump(
        tester, _shell(children: [_body()], ownMenuStrip: true, menuInStatusBar: false));

    expect(_stripItem, findsOneWidget);
    expect(_menuIcon, findsNothing);
    expect(_chevron, findsOneWidget);
  });
}
