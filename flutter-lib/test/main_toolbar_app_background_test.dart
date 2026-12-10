// The main toolbar strip paints the theme's toolbar colour. A control in it whose background is the
// one the application gave the strip itself (an e4 CSS trim bar colours them all) paints the strip's
// ground too, so the row reads as one surface: a ToolBar, and the Composite, Canvas and Label a
// ToolBar hosts on a separator item (a ToolControl). Under use_swt_colors a control the application
// gave another colour keeps it.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/src/custom/toolbar_composite.dart';
import 'package:swtflutter/src/gen/canvas.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/label.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/toolbar.dart';
import 'package:swtflutter/src/gen/toolitem.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/theme/theme_extensions/toolbar_theme_extension.dart';

import 'support/painted_pixels.dart';

const _width = 600, _height = 40;

/// Colours no theme picks: the strip's (and its controls') application background, and the one a
/// ToolBar has of its own.
const _strip = [40, 120, 60];
const _own = [150, 30, 90];

/// A point of the strip outside the bars, and one inside each plain bar (as wide as its item) left
/// of the item's text.
const _onStrip = (20, 20);
const _onSameBar = (101, 20);
const _onOwnBar = (301, 20);

const _hostedId = 50, _canvasId = 51, _innerId = 52, _labelId = 53;

VToolBar _bar(int id, int x, List<int> background) => VToolBar()
  ..id = id
  ..style = SWT.FLAT | SWT.HORIZONTAL
  ..enabled = true
  ..visible = true
  ..background = vRgb(background)
  ..bounds = vRect(x, 8, 80, 24)
  ..items = [
    VToolItem()
      ..id = id + 1
      ..style = SWT.PUSH
      ..enabled = true
      ..text = 'x',
  ];

VComposite _composite(int id, int x, int y, int w, int h) => VComposite()
  ..id = id
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..background = vRgb(_strip)
  ..inheritsBackground = true
  ..bounds = vRect(x, y, w, h);

/// A ToolControl: a Composite holding a Canvas that holds a Composite and a Label, all coloured
/// like the strip and inheriting it, as an e4 trim's controls do. The Canvas publishes its ground
/// to what it holds.
VComposite _toolControl() => _composite(_hostedId, 0, 0, 110, 24)
  ..children = [
    VCanvas()
      ..id = _canvasId
      ..style = SWT.NONE
      ..enabled = true
      ..visible = true
      ..background = vRgb(_strip)
      ..hasOwnBackground = true
      ..inheritsBackground = true
      ..bounds = vRect(20, 0, 90, 24)
      ..children = [
        _composite(_innerId, 2, 2, 20, 20),
        VLabel()
          ..id = _labelId
          ..style = SWT.NONE
          ..enabled = true
          ..visible = true
          ..background = vRgb(_strip)
          ..inheritsBackground = true
          ..text = 'L'
          ..bounds = vRect(30, 4, 20, 16),
      ],
  ];

VToolBar _hostingBar() => VToolBar()
  ..id = 40
  ..style = SWT.FLAT | SWT.HORIZONTAL
  ..enabled = true
  ..visible = true
  ..background = vRgb(_strip)
  ..bounds = vRect(420, 8, 120, 24)
  ..items = [
    VToolItem()
      ..id = 41
      ..style = SWT.SEPARATOR
      ..enabled = true
      ..width = 110
      ..control = _toolControl(),
  ];

VComposite _mainToolbar() => VComposite()
  ..id = 1
  ..swt = 'MainToolbar'
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..background = vRgb(_strip)
  ..bounds = vRect(0, 0, _width, _height)
  ..children = [_bar(10, 100, _strip), _bar(20, 300, _own), _hostingBar()];

Future<PaintedPixels> _paint(WidgetTester tester, ThemeMode mode) => paintPixels(
    tester, ToolbarComposite(value: _mainToolbar(), useBoundsLayout: true),
    width: _width, height: _height, mode: mode);

List<int> _toolbarColour(PaintedPixels pixels) =>
    rgbOf(pixels.theme.extension<ToolBarThemeExtension>()!.toolbarBackgroundColor);

/// Where the control with [id] was laid out.
Rect _rectOf(WidgetTester tester, int id) => tester.getRect(find.byWidgetPredicate((w) =>
    (w is CompositeSwt && w.value.id == id) || (w is LabelSwt && w.value.id == id)).first);

/// A pixel just inside the top left corner of [r].
List<int> _cornerOf(PaintedPixels pixels, Rect r) => pixels.at(r.left.toInt() + 1, r.top.toInt() + 1);

void main() {
  tearDown(resetConfigFlags);

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('with use_swt_colors a control coloured like the strip paints the strip theme colour ($mode)',
        (tester) async {
      // The appearance buttons would paint over the control this places at the bar's right end.
      setConfigFlags(ConfigFlags()
        ..use_swt_colors = true
        ..disable_appearance_toggles = true);
      final pixels = await _paint(tester, mode);
      final theme = _toolbarColour(pixels);

      expect(pixels.at(_onStrip.$1, _onStrip.$2), theme, reason: 'the strip keeps the theme colour');
      expect(pixels.at(_onSameBar.$1, _onSameBar.$2), theme,
          reason: 'a ToolBar with the strip\'s application colour shows the strip\'s ground');
      expect(pixels.at(_onOwnBar.$1, _onOwnBar.$2), _own,
          reason: 'a ToolBar with a colour of its own keeps it');
      expect(_cornerOf(pixels, _rectOf(tester, _hostedId)), theme,
          reason: 'so does the Composite a ToolBar hosts');
      // The Canvas publishes its ground to what it holds: the strip's, not the application colour.
      expect(_cornerOf(pixels, _rectOf(tester, _innerId)), theme,
          reason: 'and a Composite inside the Canvas in it');
      // Right of its text, which starts at the left edge.
      final label = _rectOf(tester, _labelId);
      expect(pixels.at(label.right.toInt() - 2, label.top.toInt() + 1), theme, reason: 'and a Label inside it');
    });

    testWidgets('without use_swt_colors the strip and its controls paint the theme toolbar colour ($mode)',
        (tester) async {
      setConfigFlags(ConfigFlags()..use_swt_colors = false);
      final pixels = await _paint(tester, mode);
      final theme = _toolbarColour(pixels);

      expect(pixels.at(_onStrip.$1, _onStrip.$2), theme, reason: 'the strip keeps the theme colour');
      expect(pixels.at(_onSameBar.$1, _onSameBar.$2), theme, reason: 'the ToolBar matches the strip');
      expect(pixels.at(_onOwnBar.$1, _onOwnBar.$2), theme, reason: 'so does the other one');
    });
  }
}
