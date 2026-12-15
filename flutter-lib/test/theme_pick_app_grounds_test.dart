// After a palette pick of the other variant the application goes on handing out the grounds it chose
// for the variant it started in: a Table's alternate rows, the image its section titles are drawn
// on. They are painted as grounds of the picked variant, beside the colours that did follow the pick.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/comm/tagged_values.dart';
import 'package:swtflutter/src/gen/canvas.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/gc.dart';
import 'package:swtflutter/src/gen/gcdrawer.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/pattern.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/table.dart';
import 'package:swtflutter/src/gen/tableitem.dart';
import 'package:swtflutter/src/gen/tree.dart';
import 'package:swtflutter/src/gen/treeitem.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/gcdrawer_evolve.dart';
import 'package:swtflutter/src/impl/utils/image_utils.dart';
import 'package:swtflutter/src/impl/utils/theme_mode_override.dart';
import 'package:swtflutter/src/impl/utils/widget_utils.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'delivery/support/deliver.dart';
import 'support/channels.dart' as channels;

ThemeData _theme(Color surface, Color onSurface, Brightness brightness) => ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue, brightness: brightness)
        .copyWith(surface: surface, onSurface: onSurface));

const _darkGround = Color(0xFF1E1F22);
const _alternateRow = Color(0xFFF9F9F9);
const _selection = Color(0xFF3399FF);

VColor _v(Color c) => VColor()
  ..alpha = 255
  ..red = (c.r * 255).round()
  ..green = (c.g * 255).round()
  ..blue = (c.b * 255).round();

double _lightness(Color c) => HSLColor.fromColor(c).lightness;

final Matcher _isDark = predicate<Color>((c) => _lightness(c) < 0.25, 'a dark ground');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final dark = _theme(_darkGround, const Color(0xFFDFE1E5), Brightness.dark);
  final light = _theme(Colors.white, const Color(0xFF1F1F1F), Brightness.light);
  var nextId = 1864001;

  void reset() {
    setAppColorRemap(null, null);
    setAppGroundRemap(null, null);
    themeModeOverride.value = null;
    resetConfigFlags();
  }

  setUp(reset);
  tearDown(reset);

  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  // On an owner-drawn row, the clip Java sets is the cell, in a row wider than it.
  Future<List<Shape>> paint(VGC state, void Function(GCDrawer) draw,
      {bool row = false, bool asGiven = false, Color rowColor = _darkGround, int? cellWidth = 100}) async {
    state.id = nextId++;
    if (row) {
      state.clipping = VRectangle()
        ..width = cellWidth ?? 1 << 20
        ..height = 20;
    }
    final drawer = GCDrawer.embedded(state, onShapesUpdated: (_) {});
    if (row) {
      drawer.rowGround = () => (
            ground: rowColor,
            chosenOn: Colors.white,
            minContrast: 4.5,
            width: 300,
            asGiven: asGiven
          );
    }
    addTearDown(drawer.dispose);
    draw(drawer);
    EquoCommService.commForTesting.receiveBinary(channels.frame(
        'GC/${state.id}/gcDispose', TaggedValues.encode({'fullRepaint': true})));
    await settle();
    return drawer.shapes;
  }

  void fill(GCDrawer d, {int x = 0, int width = 4, int height = 4}) =>
      d.onFillRectangleintintintint(VGCFillRectangleintintintint()
        ..x = x
        ..y = 0
        ..width = width
        ..height = height);

  group('a colour', () {
    test('chosen as a ground of the starting variant is a ground of the picked one', () {
      setAppGroundRemap(light, dark);

      expect(_lightness(appGround(Colors.white)), closeTo(_lightness(_darkGround), 0.01));
      expect(appGround(_alternateRow), _isDark);
    });

    test('that followed the pick, or is no ground, is painted as given', () {
      setAppGroundRemap(light, dark);

      expect(appGround(_darkGround), _darkGround);
      expect(appGround(_selection), _selection);
    });

    test('of an application that started dark is a light ground after a light pick', () {
      setAppGroundRemap(dark, light);

      expect(_lightness(appGround(const Color(0xFF2B2D30))), greaterThan(0.85));
      expect(appGround(_alternateRow), _alternateRow);
    });

    test('is painted as given when the light/dark button brings the starting variant back', () {
      setAppColorRemap(dark, light);
      setAppGroundRemap(light, light);

      expect(appGround(_alternateRow), _alternateRow);
      expect(_lightness(appGround(_darkGround)), closeTo(1, 0.01));
    });
  });

  group('an owner-drawn row', () {
    Future<(Color, Color)> paintRow(Color ground, {bool asGiven = false}) async {
      final shapes = await paint(
          VGC.empty()
            ..foreground = _v(const Color(0xFF333333))
            ..background = _v(ground), (d) {
        fill(d, width: 100, height: 20);
        d.onDrawTextStringintintint(VGCDrawTextStringintintint()
          ..string = 'a'
          ..x = 0
          ..y = 0
          ..flags = SWT.DRAW_TRANSPARENT);
      }, row: true, asGiven: asGiven);
      return (
        shapes.whereType<RectShape>().single.color,
        shapes.whereType<TextShape>().single.style.color!,
      );
    }

    test('is filled dark after a dark pick, with its text legible on it', () async {
      setAppGroundRemap(light, dark);
      final (ground, text) = await paintRow(_alternateRow);

      expect(ground, _isDark);
      expect(contrastRatio(text, ground), greaterThanOrEqualTo(4.5));
    });

    test('whose colours are painted as given is filled dark all the same', () async {
      setAppGroundRemap(light, dark);
      final (ground, text) = await paintRow(_alternateRow, asGiven: true);

      expect(ground, _isDark);
      expect(contrastRatio(text, ground), greaterThanOrEqualTo(4.5));
      expect((await paintRow(_selection, asGiven: true)).$2, const Color(0xFF333333));
    });

    Future<Color> bar(Color color,
            {required int width, int x = 0, int height = 20, int? cellWidth = 100}) async =>
        (await paint(VGC.empty()..background = _v(color),
                (d) => fill(d, x: x, width: width, height: height),
                row: true, cellWidth: cellWidth))
            .whereType<RectShape>()
            .single
            .color;

    test('keeps a bar, a separator and a marker as given', () async {
      setAppGroundRemap(light, dark);
      expect(await bar(_alternateRow, width: 60), _alternateRow);
      expect(await bar(_alternateRow, width: 100, height: 1), _alternateRow);
      expect(await bar(_alternateRow, x: 96, width: 4), _alternateRow);
    });

    // The starting and the picked variant, and the text colours that followed the pick.
    for (final (name, from, to, followed) in [
      ('dark', light, dark, const [Color(0xFFDFE1E5), Color(0xFFE6E8EB)]),
      ('light', dark, light, const [Color(0xFF1F1F1F), Color(0xFF000000)]),
    ]) {
      test('keeps what it fills in the text colour after a $name pick, whatever it covers', () async {
        setAppGroundRemap(from, to);
        for (final color in followed) {
          expect(await bar(color, width: 60), color);
          expect(await bar(color, width: 100), color);
        }
      });
    }

    test('with no columns is covered by a fill as wide as the row', () async {
      setAppGroundRemap(light, dark);
      expect(await bar(_alternateRow, width: 300, cellWidth: null), _isDark);
      expect(await bar(_alternateRow, width: 120, cellWidth: null), _alternateRow);
    });

    test('paints a smaller fill in the colour under it as that one', () async {
      setAppGroundRemap(light, dark);
      final fills = (await paint(VGC.empty()..background = _v(_alternateRow), (d) {
        fill(d, width: 100, height: 20);
        fill(d, x: 10, width: 20, height: 10);
      }, row: true))
          .whereType<RectShape>()
          .toList();
      expect(fills.last.color, fills.first.color);
    });

    test('is filled as given before a pick and once the starting variant is back', () async {
      expect((await paintRow(_alternateRow)).$1, _alternateRow);
      setAppGroundRemap(light, dark);
      await paintRow(_alternateRow);
      setAppGroundRemap(null, light);
      expect((await paintRow(_alternateRow)).$1, _alternateRow);
    });
  });

  test('what a control draws of its own keeps the application\'s colours after a pick', () async {
    setAppGroundRemap(light, dark);
    final shapes = await paint(VGC.empty()..background = _v(_alternateRow), fill);

    expect(shapes.whereType<RectShape>().single.color, _alternateRow);
  });

  group('the first mark a Canvas paints', () {
    const chosen = Color(0xFF3D3D3D);
    const playButton = Color(0xFF2E7D32);

    Future<Color> mark(WidgetTester tester, Color color,
        {String? pick = 'dark', bool overAFill = false, bool ownColors = false}) async {
      freshClient();
      setConfigFlags(ConfigFlags()
        ..force_theme = pick ?? 'light'
        ..app_variant = pick == null ? null : 'light');
      final id = nextId++;
      final canvas = CanvasSwt(
          value: VCanvas()
            ..swt = 'Canvas'
            ..id = id
            ..style = SWT.NONE
            ..enabled = true
            ..visible = true
            ..background = _v(Colors.white)
            ..bounds = (VRectangle()
              ..width = 40
              ..height = 40));
      await tester.pumpWidget(EvolveApp(
          key: UniqueKey(),
          theme: ThemeMode.light,
          contentWidget: SizedBox(
              width: 40, height: 40, child: ownColors ? SwtColorScope(child: canvas) : canvas)));
      await tester.pumpAndSettle();
      final drawer = GCDrawerBase.live[id]! as GCDrawer;
      drawer.state.background = _v(color);
      if (overAFill) fill(drawer);
      drawer.onFillPolygonint(VGCFillPolygonint()..pointArray = [1, 3, 9, 3, 9, 5, 5, 7]);
      await deliverFrame('GC/$id/gcDispose', {'fullRepaint': true});
      await tester.pumpAndSettle();
      return drawer.shapes.whereType<PolygonShape>().single.color;
    }

    testWidgets('is visible on the ground the theme paints under it', (tester) async {
      final shown = await mark(tester, chosen);
      final ground = Theme.of(tester.element(find.byType(CanvasSwt<VCanvas>))).colorScheme.surface;
      expect(contrastRatio(shown, ground), greaterThanOrEqualTo(kMinBoundaryContrast));
    });

    testWidgets('stays as given where it is visible already, and without a pick', (tester) async {
      expect(await mark(tester, const Color(0xFFDFE1E5)), const Color(0xFFDFE1E5));
      expect(await mark(tester, playButton), playButton);
      expect(await mark(tester, chosen, pick: null), chosen);
    });

    testWidgets('stays as given over the application\'s own ground', (tester) async {
      expect(await mark(tester, chosen, overAFill: true), chosen);
      expect(await mark(tester, chosen, ownColors: true), chosen);
    });
  });

  testWidgets('a scene whose image was still decoding at the pick is drawn again', (tester) async {
    await tester.runAsync(() async {
      setAppGroundRemap(light, dark);
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 4, 4), Paint()..color = _alternateRow);
      final ref = nextId++;
      ImageUtils.registerRemotePicture(ref, recorder.endRecording(), 4, 4);
      var asked = 0;
      final drawer = GCDrawer.embedded(
          VGC.empty()
            ..id = nextId++
            ..backgroundPattern = (VPattern()
              ..ground = true
              ..image = (VImage()
                ..remoteRef = ref
                ..width = 4
                ..height = 4)),
          onShapesUpdated: (_) {},
          onFullRepaintNeeded: () => asked++);
      addTearDown(drawer.dispose);
      fill(drawer);
      EquoCommService.commForTesting.receiveBinary(channels.frame(
          'GC/${drawer.state.id}/gcDispose', TaggedValues.encode({'fullRepaint': true})));
      setAppGroundRemap(null, light);
      await settle();
      await tester.pumpWidget(Builder(builder: (context) {
        drawer.syncContext(context);
        return const SizedBox();
      }));
      expect(asked, 1);
    });
  });

  group('a fill with an image pattern', () {
    Future<Color> filledWith(Color painted, {required bool ground, ThemeData? drawnUnder}) async {
      setAppGroundRemap(drawnUnder == null ? null : light, drawnUnder);
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 4, 4), Paint()..color = painted);
      final ref = nextId++;
      ImageUtils.registerRemotePicture(ref, recorder.endRecording(), 4, 4);
      setAppGroundRemap(light, dark);
      final pattern = VPattern()
        ..ground = ground
        ..image = (VImage()
          ..remoteRef = ref
          ..width = 4
          ..height = 4);
      final shapes = await paint(VGC.empty()..backgroundPattern = pattern, fill);
      final tile = shapes.whereType<PatternFillShape>().single.image!;
      final bytes = (await tile.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
      return Color.fromARGB(
          bytes.getUint8(3), bytes.getUint8(0), bytes.getUint8(1), bytes.getUint8(2));
    }

    testWidgets('that is a control\'s background is dark after a dark pick', (tester) async {
      await tester.runAsync(() async {
        expect(await filledWith(_alternateRow, ground: true), _isDark);
      });
    });

    testWidgets('that is a control\'s background drawn after the pick stays as drawn',
        (tester) async {
      await tester.runAsync(() async {
        expect(await filledWith(_darkGround, ground: true, drawnUnder: dark), _darkGround);
        expect(await filledWith(_alternateRow, ground: true, drawnUnder: dark), _alternateRow);
      });
    });

    // A section title drawn after the pick runs from a colour the application still hands out for the
    // starting variant to the background, which followed the pick.
    Future<List<Color>> titleShownIn(ThemeData? launch, ThemeData? painted) async {
      setAppGroundRemap(light, dark);
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
          const Rect.fromLTWH(0, 0, 4, 16),
          Paint()
            ..shader = ui.Gradient.linear(
                Offset.zero, const Offset(0, 16), [const Color(0xFFE6E9E9), _darkGround]));
      final ref = nextId++;
      ImageUtils.registerRemotePicture(ref, recorder.endRecording(), 4, 16);
      setAppGroundRemap(launch, painted);
      final shown = (await ImageUtils.decodeGroundImage(VImage()
        ..remoteRef = ref
        ..width = 4
        ..height = 16))!;
      final bytes = (await shown.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
      return [
        for (var y = 0; y < 16; y++)
          Color.fromARGB(bytes.getUint8(y * 16 + 3), bytes.getUint8(y * 16),
              bytes.getUint8(y * 16 + 1), bytes.getUint8(y * 16 + 2))
      ];
    }

    testWidgets('that runs from a ground of the starting variant to one of the pick is dark',
        (tester) async {
      await tester.runAsync(() async {
        expect(await titleShownIn(light, dark), everyElement(_isDark));
      });
    });

    testWidgets('that was drawn under the pick is light once the starting variant is back',
        (tester) async {
      await tester.runAsync(() async {
        expect(await titleShownIn(null, null),
            everyElement(predicate<Color>((c) => _lightness(c) > 0.85, 'a light ground')));
      });
    });

    testWidgets('that is the application\'s own drawing stays as drawn', (tester) async {
      await tester.runAsync(() async {
        expect(await filledWith(_alternateRow, ground: false), _alternateRow);
      });
    });
  });

  group('the pixels of a control\'s background', () {
    Uint8List pixels(int width, int height, Color Function(int x, int y) at) => Uint8List.fromList([
          for (var y = 0; y < height; y++)
            for (var x = 0; x < width; x++)
              for (final c in [at(x, y)]) ...[
                (c.r * 255).round(),
                (c.g * 255).round(),
                (c.b * 255).round(),
                255
              ]
        ]);

    test('that hold a drawing stay as drawn', () {
      setAppGroundRemap(light, dark);
      final drawing = pixels(32, 32,
          (x, y) => x > 8 && x < 12 && y > 8 && y < 12 ? const Color(0xFFD32F2F) : const Color(0xFFF5F5F5));
      final given = Uint8List.fromList(drawing);
      expect(moveGroundPixels(drawing, 32), isFalse);
      expect(drawing, given);
    });

    test('that are a coloured band stay as drawn', () {
      const navy = Color(0xFF001A4D);
      setAppGroundRemap(dark, light);
      for (final end in [navy, Colors.white]) {
        final band = pixels(4, 16, (x, y) => Color.lerp(navy, end, y / 15)!);
        final given = Uint8List.fromList(band);
        expect(moveGroundPixels(band, 4, appGroundPick), isFalse);
        expect(moveGroundPixels(band, 4), isFalse);
        expect(band, given);
      }
    });

    test('that are a gradient the renderer dithers move', () {
      setAppGroundRemap(light, dark);
      // A section title's 2x56 ground as the desktop renderer rasterises it: two neighbours of a
      // row are up to three steps apart. Each row is red, green, blue at x = 0, then at x = 1.
      const rows = [
      [255, 255, 255, 255, 255, 255], [255, 255, 255, 255, 255, 255],
      [255, 255, 255, 255, 255, 255], [255, 255, 255, 255, 255, 255],
      [229, 232, 232, 232, 235, 235], [231, 234, 234, 230, 233, 233],
      [230, 233, 233, 233, 236, 236], [233, 235, 235, 232, 234, 234],
      [230, 233, 233, 233, 236, 236], [233, 236, 236, 232, 235, 235],
      [232, 235, 235, 235, 238, 238], [234, 237, 237, 233, 236, 236],
      [232, 235, 235, 235, 238, 238], [235, 237, 237, 234, 236, 236],
      [234, 236, 236, 237, 239, 239], [236, 239, 239, 235, 238, 238],
      [234, 237, 237, 237, 240, 240], [237, 239, 239, 236, 238, 238],
      [236, 238, 238, 239, 241, 241], [238, 240, 240, 237, 239, 239],
      [236, 238, 238, 239, 241, 241], [239, 241, 241, 238, 240, 240],
      [238, 240, 240, 241, 243, 243], [240, 242, 242, 239, 241, 241],
      [238, 240, 240, 241, 243, 243], [241, 242, 242, 240, 241, 241],
      [240, 241, 241, 243, 244, 244], [242, 244, 244, 241, 243, 243],
      [240, 242, 242, 243, 245, 245], [243, 244, 244, 242, 243, 243],
      [242, 243, 243, 245, 246, 246], [244, 246, 246, 243, 245, 245],
      [242, 243, 243, 245, 246, 246], [244, 246, 246, 243, 245, 245],
      [243, 245, 245, 246, 248, 248], [246, 247, 247, 245, 246, 246],
      [244, 245, 245, 247, 248, 248], [247, 248, 248, 246, 247, 247],
      [246, 247, 247, 249, 250, 250], [248, 249, 249, 247, 248, 248],
      [246, 247, 247, 249, 250, 250], [248, 249, 249, 247, 248, 248],
      [247, 248, 248, 250, 251, 251], [250, 251, 251, 249, 250, 250],
      [248, 249, 249, 251, 252, 252], [250, 251, 251, 249, 250, 250],
      [249, 250, 250, 252, 253, 253], [252, 252, 252, 251, 251, 251],
      [250, 250, 250, 253, 253, 253], [252, 253, 253, 251, 252, 252],
      [251, 252, 252, 254, 254, 254], [254, 254, 254, 253, 253, 253],
      [252, 252, 252, 254, 254, 254], [254, 254, 254, 253, 253, 253],
      [253, 253, 253, 255, 255, 255], [255, 255, 255, 254, 254, 254]
      ];
      final image = Uint8List.fromList([
        for (final row in rows) ...[...row.sublist(0, 3), 255, ...row.sublist(3), 255]
      ]);
      expect(moveGroundPixels(image, 2), isTrue);
      expect(image[0], lessThan(64));
    });

    test('that are larger than what is sampled move whole', () {
      setAppGroundRemap(light, dark);
      final image = pixels(400, 300, (x, y) => _alternateRow);
      expect(moveGroundPixels(image, 400), isTrue);
      expect(image[0], lessThan(64));
      expect([for (var i = 0; i < image.length; i += 4) image[i]], everyElement(image[0]));
    });
  });

  group('a cell', () {
    VRectangle bounds() => VRectangle()
      ..width = 300
      ..height = 200;

    final widgets = <String, Widget Function()>{
      'Table': () => TableSwt<VTable>(
          value: VTable()
            ..id = 1
            ..enabled = true
            ..itemCount = 1
            ..columns = []
            ..items = [
              VTableItem()
                ..id = 100
                ..texts = ['cell']
                ..foregrounds = [_v(const Color(0xFF333333))]
                ..backgrounds = [_v(_alternateRow)],
            ]
            ..bounds = bounds()),
      'Tree': () => TreeSwt<VTree>(
          value: VTree()
            ..id = 1
            ..enabled = true
            ..columns = []
            ..items = [
              VTreeItem()
                ..id = 10
                ..text = 'cell'
                ..texts = ['cell']
                ..foregrounds = [_v(const Color(0xFF333333))]
                ..backgrounds = [_v(_alternateRow)],
            ]
            ..bounds = bounds()),
    };

    for (final MapEntry(key: name, value: widget) in widgets.entries) {
      Future<List<Color>> fills(WidgetTester tester, ConfigFlags flags, {bool inCanvas = false}) async {
        freshClient();
        setConfigFlags(flags);
        await tester.pumpWidget(KeyedSubtree(
            key: UniqueKey(),
            child: EvolveApp(
                theme: ThemeMode.light,
                contentWidget: SizedBox(width: 300, height: 200, child: inCanvas ? SwtColorScope(child: widget()) : widget()))));
        await tester.pumpAndSettle();
        return [
          for (final box in tester.widgetList<Container>(
              find.ancestor(of: find.text('cell'), matching: find.byType(Container))))
            if (box.color ?? (box.decoration as BoxDecoration?)?.color case final color?) color,
        ];
      }

      testWidgets('of a $name is painted on a dark ground after a dark pick', (tester) async {
        expect(await fills(tester, ConfigFlags()..force_theme = 'light'), contains(_alternateRow));

        final picked = await fills(
            tester,
            ConfigFlags()
              ..force_theme = 'dark'
              ..app_variant = 'light');
        expect(picked, isNot(contains(_alternateRow)));
        expect(contrastRatio(tester.widget<Text>(find.text('cell')).style!.color!, picked.first),
            greaterThanOrEqualTo(kMinTextContrast));
      });

      testWidgets('of a $name in a Canvas is read on the ground it is painted', (tester) async {
        final picked = await fills(
            tester,
            ConfigFlags()
              ..force_theme = 'dark'
              ..app_variant = 'light',
            inCanvas: true);
        expect(picked, isNot(contains(_alternateRow)));
        expect(contrastRatio(tester.widget<Text>(find.text('cell')).style!.color!, picked.first),
            greaterThanOrEqualTo(kMinTextContrast));
      });

      testWidgets('of a $name is painted as given once the starting variant is picked again',
          (tester) async {
        final picked = await fills(
            tester,
            ConfigFlags()
              ..force_theme = 'light'
              ..app_variant = 'light');
        expect(picked, contains(_alternateRow));
      });

      testWidgets('of a $name is painted as given under use_swt_colors', (tester) async {
        final picked = await fills(
            tester,
            ConfigFlags()
              ..force_theme = 'dark'
              ..app_variant = 'light'
              ..use_swt_colors = true);
        expect(picked, contains(_alternateRow));
      });
    }
  });
}
