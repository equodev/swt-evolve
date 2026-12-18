// A control that erases itself, or the cells it draws, fills with the background it was given or
// with the one around it. Where the theme paints the window that colour is painted nowhere else, so
// filling with it shows the control as a block on the ground around it.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/canvas.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/control.dart';
import 'package:swtflutter/src/gen/display.dart';
import 'package:swtflutter/src/gen/event.dart';
import 'package:swtflutter/src/gen/gc.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/imagedata.dart';
import 'package:swtflutter/src/gen/shell.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/text.dart';
import 'package:swtflutter/src/gen/widgets.dart' show WireChannel;
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/display_evolve.dart';
import 'package:swtflutter/src/impl/gcdrawer_evolve.dart';
import 'package:swtflutter/src/impl/utils/force_live.dart';
import 'package:swtflutter/src/impl/utils/widget_utils.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

import 'delivery/support/deliver.dart';
import 'support/gc_frames.dart';

const _canvasId = 835773590;
const _compositeId = 835773591;

const _dialogGround = Color(0xFF48484C);
const _listGround = Color(0xFF2F2F2F);
const _selection = Color(0xFF3060A0);
const _tabGrey = Color(0xFF4E4E4E);
const _farGrey = Color(0xFF707070);
const _tinted = Color(0xFF3F4A5E);
const _white = Color(0xFFFFFFFF);
const _tintedGround = Color(0xFF3A4A66);
const _tintedShade = Color(0xFF42526E);

const _pngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

VImage _image() => VImage()
  ..filename = 'ground.png'
  ..imageData = (VImageData()
    ..width = 1
    ..height = 1
    ..data = base64Decode(_pngBase64));

class _CapturingCanvasSwt extends CanvasSwt<VCanvas> {
  const _CapturingCanvasSwt({required super.value, required this.onEvent});

  final void Function(int channel) onEvent;

  @override
  void sendEvent(VCanvas val, int channel, VEvent? payload) => onEvent(channel);
}

VColor _v(Color c) => colourOf((c.r * 255).round(), (c.g * 255).round(), (c.b * 255).round());

T _control<T extends VControl>(T control, int id, {Color? background}) {
  control
    ..id = id
    ..style = SWT.NONE
    ..enabled = true
    ..visible = true
    ..bounds = rectOf(0, 0, 400, 200);
  if (background != null) {
    control
      ..background = _v(background)
      ..hasOwnBackground = true;
  }
  return control;
}

VCanvas _canvas({Color? background}) => _control(VCanvas(), _canvasId, background: background);

VComposite _composite(int id, Color? background, VControl child) =>
    _control(VComposite(), id, background: background)..children = [child];

Widget _app(VControl content) => EvolveApp(
  theme: ThemeMode.dark,
  contentWidget: DisplaySwt(
    value: VDisplay()
      ..shells = [
        _control(VShell(), 1, background: _dialogGround)
          ..style = SWT.SHELL_TRIM
          ..text = 'shell'
          ..children = [content],
      ],
  ),
);

Future<void> _pump(WidgetTester tester, VControl content) async {
  await tester.pumpWidget(ForceLive(child: _app(content)));
  await tester.pumpAndSettle();
}

Future<void> _fill(
  WidgetTester tester,
  Object color, {
  int id = _canvasId,
  String op = 'fillRectangleintintintint',
  List<Object?> args = const [0, 0, 60, 40],
}) async {
  receive(
    'GC/$id/b',
    GcFrame()
        .whole(
          VGC.empty()
            ..background = color is VColor ? color : _v(color as Color)
            ..foreground = _v(_white),
        )
        .opNamed(op, args)
        .bytes,
  );
  await deliverFrame('GC/$id/gcDispose', {'fullRepaint': true});
  await tester.pumpAndSettle();
}

Iterable<Shape> _shapes(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint, skipOffstage: false))
    .map((p) => p.painter)
    .whereType<ScenePainter>()
    .expand((s) => s.shapes);

Color _filled(WidgetTester tester) => _shapes(tester).whereType<RectShape>().single.color;

/// The ground a Composite paints in the theme of the window.
Color _themeGround(WidgetTester tester) =>
    (tester.state(find.byType(CompositeSwt<VComposite>).first) as GCGround).renderedGround!;

void main() {
  setUp(() {
    resetConfigFlags();
    setConfigFlags(ConfigFlags()..use_swt_colors = false);
  });
  tearDown(resetConfigFlags);

  testWidgets("a Canvas filled with its own background shows the window's ground", (tester) async {
    await _pump(
      tester,
      _composite(_compositeId, _dialogGround, _canvas(background: _dialogGround)),
    );
    final ground = _themeGround(tester);
    expect(ground, isNot(_dialogGround), reason: 'precondition: the theme paints the window');

    await _fill(tester, _dialogGround);

    expect(_filled(tester), ground);
  });

  testWidgets(
    'a Canvas with no background filled with that of a control around it shows the ground',
    (tester) async {
      // The colour is the dialog's, two levels up: the list around the Canvas has another.
      await _pump(
        tester,
        _composite(
          _compositeId,
          _dialogGround,
          _composite(_compositeId + 1, _listGround, _canvas()),
        ),
      );
      final ground = _themeGround(tester);

      await _fill(tester, _dialogGround);

      expect(_filled(tester), ground);
    },
  );

  testWidgets("a Composite filled with its own background shows the ground it paints", (
    tester,
  ) async {
    await _pump(tester, _control(VComposite(), _compositeId, background: _dialogGround));

    await _fill(tester, _dialogGround, id: _compositeId);

    expect(_filled(tester), _themeGround(tester));
  });

  testWidgets('a rounded fill and the ground behind a text follow the same rule', (tester) async {
    await _pump(
      tester,
      _composite(_compositeId, _dialogGround, _canvas(background: _dialogGround)),
    );
    final ground = _themeGround(tester);

    await _fill(
      tester,
      _dialogGround,
      op: 'fillRoundRectangleintintintintintint',
      args: [0, 0, 60, 40, 5, 5],
    );
    expect(_shapes(tester).whereType<RoundRectShape>().single.color, ground);

    await _fill(tester, _dialogGround, op: 'drawTextStringintintint', args: ['Item', 0, 0, 0]);
    expect(_filled(tester), ground);
  });

  testWidgets('a fill in a colour that is no ground keeps it', (tester) async {
    await _pump(
      tester,
      _composite(_compositeId, _dialogGround, _canvas(background: _dialogGround)),
    );

    await _fill(tester, _selection);

    expect(_filled(tester), _selection);
  });

  testWidgets("a grey next to a ground keeps its distance from it on the theme's", (tester) async {
    await _pump(tester, _composite(_compositeId, _dialogGround, _canvas(background: _listGround)));
    final ground = _themeGround(tester);

    await _fill(tester, _tabGrey);

    final shown = _filled(tester);
    expect(lstar(shown) - lstar(ground), closeTo(lstar(_tabGrey) - lstar(_dialogGround), 0.5));
    expect(
      HSLColor.fromColor(shown).hue,
      closeTo(HSLColor.fromColor(ground).hue, 8),
      reason: "it is a shade of the theme's ground, not a grey",
    );
  });

  testWidgets('a grey far from every ground keeps its colour', (tester) async {
    await _pump(
      tester,
      _composite(_compositeId, _dialogGround, _canvas(background: _dialogGround)),
    );

    await _fill(tester, _farGrey);

    expect(_filled(tester), _farGrey);
  });

  testWidgets('a tinted fill as light as a ground keeps its colour', (tester) async {
    await _pump(
      tester,
      _composite(_compositeId, _dialogGround, _canvas(background: _dialogGround)),
    );

    await _fill(tester, _tinted);

    expect(_filled(tester), _tinted);
  });

  testWidgets('the ground of a light drawing stays under a dark theme', (tester) async {
    await _pump(tester, _composite(_compositeId, _dialogGround, _canvas(background: _white)));

    await _fill(tester, _white);

    expect(
      _filled(tester),
      _white,
      reason:
          'what is drawn on it was coloured for a light ground and would not read on a dark one',
    );
  });

  testWidgets('a fill keeps its colour where the application owns the colours', (tester) async {
    setConfigFlags(ConfigFlags()..use_swt_colors = true);
    await _pump(
      tester,
      _composite(_compositeId, _dialogGround, _canvas(background: _dialogGround)),
    );

    await _fill(tester, _dialogGround);

    expect(_filled(tester), _dialogGround);
  });

  testWidgets("a grid's editor is painted on the ground its cells show", (tester) async {
    final editor = _control(VText(), 7, background: _dialogGround)
      ..style = SWT.SINGLE
      ..editable = true
      ..text = 'cell'
      ..bounds = rectOf(10, 10, 99, 19);
    await _pump(
      tester,
      _composite(
        _compositeId,
        _dialogGround,
        _canvas(background: _dialogGround)..children = [editor],
      ),
    );
    await _fill(tester, _dialogGround);

    final decoration = tester.widget<TextField>(find.byType(TextField)).decoration!;
    expect(decoration.filled, isTrue, reason: 'it covers the cell drawn under it');
    expect(decoration.fillColor, _filled(tester));
    expect(decoration.fillColor, _themeGround(tester));
  });

  testWidgets('a fill keeps its colour on a Canvas whose ground is an image', (tester) async {
    await _pump(
      tester,
      _composite(
        _compositeId,
        _dialogGround,
        _canvas(background: _dialogGround)..backgroundImage = _image(),
      ),
    );

    await _fill(tester, _dialogGround);

    expect(_filled(tester), _dialogGround);
  });

  testWidgets('a translucent fill keeps its colour', (tester) async {
    await _pump(
      tester,
      _composite(_compositeId, _dialogGround, _canvas(background: _dialogGround)),
    );

    await _fill(tester, colourOf(0x48, 0x48, 0x4C, 0x80));

    expect(_filled(tester), const Color(0x8048484C));
  });

  testWidgets('a tinted colour next to a tinted ground keeps it: only a grey is a shade', (
    tester,
  ) async {
    await _pump(
      tester,
      _composite(_compositeId, _dialogGround, _canvas(background: _tintedGround)),
    );

    await _fill(tester, _tintedShade);

    expect(_filled(tester), _tintedShade);
  });

  testWidgets('a fill that shows the ground is asked for again when the theme changes', (
    tester,
  ) async {
    final events = <int>[];
    Widget app(ThemeMode theme, Color ground) => EvolveApp(
      theme: theme,
      contentWidget: ParentBackgroundScope(
        background: ground,
        child: _CapturingCanvasSwt(
          value: _canvas(background: _dialogGround),
          onEvent: events.add,
        ),
      ),
    );
    await tester.pumpWidget(app(ThemeMode.dark, const Color(0xFF1A1613)));
    await tester.pumpAndSettle();
    await _fill(tester, _dialogGround);
    expect(_filled(tester), const Color(0xFF1A1613));
    events.clear();

    await tester.pumpWidget(app(ThemeMode.light, const Color(0xFFF7F3EF)));
    await tester.pumpAndSettle();

    expect(events, contains(WireChannel.paintPaint));
  });
}
