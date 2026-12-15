// Owner-drawn text is kept legible on the ground actually under it: the application's own fill, else
// the row Evolve paints.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/comm/tagged_values.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/font.dart';
import 'package:swtflutter/src/gen/fontdata.dart';
import 'package:swtflutter/src/gen/gc.dart';
import 'package:swtflutter/src/gen/path.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/table.dart';
import 'package:swtflutter/src/gen/tableitem.dart';
import 'package:swtflutter/src/gen/tree.dart';
import 'package:swtflutter/src/gen/treeitem.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/gcdrawer_evolve.dart';
import 'package:swtflutter/src/impl/owner_draw_overlay.dart';
import 'package:swtflutter/src/impl/utils/widget_utils.dart' show SwtColorScope, contrastRatio;
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/theme/theme_extensions/table_theme_extension.dart';
import 'support/channels.dart' as channels;

const _darkRow = Color(0xFF1F2937);
const _black = Color(0xFF000000);
const _lightBlue = Color(0xFFCCE5FF);
const _red = Color(0xFFFF0000);
const _white = Color(0xFFFFFFFF);
const _listSelection = Color(0xFF3399FF);

VColor _v(Color c) => VColor()
  ..red = (c.r * 255).round()
  ..green = (c.g * 255).round()
  ..blue = (c.b * 255).round()
  ..alpha = 255;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var nextId = 1645001;

  setUp(resetConfigFlags);
  tearDown(resetConfigFlags);

  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  /// A row's GC on [ground], drawing what [draw] does with the cell's [foreground] and [background],
  /// as the listeners find them.
  Future<List<Shape>> paintRow(Color ground, Color foreground, Color background,
      void Function(GCDrawer) draw, {Color chosenOn = _white}) async {
    final id = nextId++;
    final state = VGC.empty()
      ..id = id
      ..foreground = _v(foreground)
      ..background = _v(background);
    final drawer = GCDrawer.embedded(state, onShapesUpdated: (_) {})
      ..rowGround = () => (ground: ground, chosenOn: chosenOn, minContrast: 4.5, width: null, asGiven: false);
    addTearDown(drawer.dispose);
    draw(drawer);
    EquoCommService.commForTesting.receiveBinary(
        channels.frame('GC/$id/gcDispose', TaggedValues.encode({'fullRepaint': true})));
    await settle();
    return drawer.shapes;
  }

  void fillCell(GCDrawer d) => d.onFillRectangleintintintint(VGCFillRectangleintintintint()
    ..x = 0
    ..y = 0
    ..width = 200
    ..height = 20);

  void drawLabel(GCDrawer d) => d.onDrawTextStringintintint(VGCDrawTextStringintintint()
    ..string = 'Result'
    ..x = 4
    ..y = 2
    ..flags = SWT.DRAW_TRANSPARENT);

  Color textOf(List<Shape> shapes) => shapes.whereType<TextShape>().single.style.color!;

  test('black text on the application\'s own light fill is kept, and so is the fill', () async {
    final shapes = await paintRow(_darkRow, _black, _lightBlue, (d) {
      fillCell(d);
      drawLabel(d);
    });

    expect(textOf(shapes), _black);
    expect(shapes.whereType<RectShape>().single.color, _lightBlue);
  });

  test('black text on no fill of its own is drawn light on the dark row Evolve paints', () async {
    final shapes = await paintRow(_darkRow, _black, Colors.white, drawLabel);

    expect(contrastRatio(textOf(shapes), _darkRow), greaterThanOrEqualTo(4.5),
        reason: 'the cell\'s black was chosen for the white Evolve does not paint');
  });

  test('an application\'s red text keeps its hue while it is made legible', () async {
    final shapes = await paintRow(_darkRow, _red, Colors.white, drawLabel);

    final text = HSLColor.fromColor(textOf(shapes));
    expect(contrastRatio(textOf(shapes), _darkRow),
        greaterThanOrEqualTo(contrastRatio(_red, Colors.white)),
        reason: 'as legible as on the white it was picked for');
    expect(text.hue, anyOf(lessThan(15), greaterThan(345)));
    expect(text.saturation, greaterThan(0.5));
  });

  test('text that reads on the row is drawn as given', () async {
    final shapes = await paintRow(Colors.white, _black, Colors.white, drawLabel);

    expect(textOf(shapes), _black);
  });

  test('SWT.COLOR_GRAY text on the light row stays grey, as native draws it', () async {
    const gray = Color(0xFFC0C0C0);
    final shapes = await paintRow(Colors.white, gray, Colors.white, drawLabel);

    expect(textOf(shapes), gray);
  });

  test('selection text on a near-white selected row reads as on SWT.COLOR_LIST_SELECTION',
      () async {
    const selectedRow = Color(0xFFD6EBFF);
    final shapes =
        await paintRow(selectedRow, _white, _white, drawLabel, chosenOn: _listSelection);

    expect(contrastRatio(textOf(shapes), selectedRow),
        greaterThanOrEqualTo(contrastRatio(_white, _listSelection)),
        reason: 'SWT.COLOR_LIST_SELECTION_TEXT on the selection it was picked for');
  });

  test('SWT.COLOR_GRAY text on the application\'s own white fill stays grey on the dark row',
      () async {
    const gray = Color(0xFFC0C0C0);
    final shapes = await paintRow(_darkRow, gray, _white, (d) {
      fillCell(d);
      drawLabel(d);
    });

    expect(textOf(shapes), gray, reason: 'it lies on the fill it was picked for');
  });

  test('pale text is made only as legible on the row as on the white it was picked for', () async {
    const gray = Color(0xFFC0C0C0);
    const paleRow = Color(0xFFD8D8D8);
    final shapes = await paintRow(paleRow, gray, Colors.white, drawLabel);

    final ratio = contrastRatio(textOf(shapes), paleRow);
    expect(ratio, greaterThanOrEqualTo(contrastRatio(gray, Colors.white)));
    expect(ratio, lessThan(2.5), reason: 'the application drew it at 1.8:1, not at 4.5:1');
  });

  test('text in the next cell is read against the row, not against another cell\'s fill', () async {
    final shapes = await paintRow(_darkRow, _black, _lightBlue, (d) {
      fillCell(d);
      d.onDrawTextStringintintint(VGCDrawTextStringintintint()
        ..string = 'Other'
        ..x = 204
        ..y = 2
        ..flags = SWT.DRAW_TRANSPARENT);
    });

    expect(contrastRatio(textOf(shapes), _darkRow), greaterThanOrEqualTo(4.5));
  });

  test('a string the application adds to a path is made legible as drawn text is', () async {
    final path = VPath()
      ..textStrings = ['Result']
      ..textOrigins = [4, 2]
      ..textFonts = [
        VFont()
          ..fontData = [
            VFontData()
              ..name = 'System'
              ..height = 9
          ]
      ];
    final shapes = await paintRow(_darkRow, _black, _black,
        (d) => d.onFillPathPath(VGCFillPathPath()..path = path));

    final text = shapes.whereType<TextShape>().single.style.foreground!.color;
    expect(contrastRatio(text, _darkRow), greaterThanOrEqualTo(4.5));
  });

  group('the row the overlay reads on', () {
    VTable table({List<int>? selection}) => VTable()
      ..id = 1
      ..style = SWT.SINGLE
      ..enabled = true
      ..headerVisible = false
      ..linesVisible = false
      ..columns = []
      ..selection = selection
      ..items = [
        VTableItem()
          ..id = 10
          ..texts = ['owner-drawn']
          ..paintedTexts = [0],
      ]
      ..bounds = (VRectangle()
        ..x = 0
        ..y = 0
        ..width = 200
        ..height = 100);

    Future<TableThemeExtension> pump(WidgetTester tester, VTable value) async {
      await tester.pumpWidget(EvolveApp(
        theme: ThemeMode.dark,
        contentWidget: SizedBox(width: 200, height: 100, child: TableSwt<VTable>(value: value)),
      ));
      await tester.pumpAndSettle();
      return Theme.of(tester.element(find.byType(OwnerDrawnRowOverlay)))
          .extension<TableThemeExtension>()!;
    }

    testWidgets('is the theme\'s row', (tester) async {
      final theme = await pump(tester, table());

      final overlay = tester.widget<OwnerDrawnRowOverlay>(find.byType(OwnerDrawnRowOverlay));
      expect(overlay.ground, theme.backgroundColor);
      expect(overlay.minContrast, theme.minTextContrast);
      expect(overlay.chosenOn, Colors.white, reason: 'SWT\'s list background, not the dark row');
    });

    testWidgets('was picked for the item\'s own background when it set one', (tester) async {
      final value = table();
      value.items!.single.background = _v(_lightBlue);
      await pump(tester, value);

      final overlay = tester.widget<OwnerDrawnRowOverlay>(find.byType(OwnerDrawnRowOverlay));
      expect(overlay.chosenOn, _lightBlue);
    });

    testWidgets('is the selection colour on a selected row', (tester) async {
      final theme = await pump(tester, table(selection: [0]));

      final overlay = tester.widget<OwnerDrawnRowOverlay>(find.byType(OwnerDrawnRowOverlay));
      expect(overlay.ground,
          Color.alphaBlend(theme.selectedBackgroundColor, theme.backgroundColor));
    });

    testWidgets('was picked for SWT.COLOR_LIST_SELECTION on a selected row', (tester) async {
      final value = table(selection: [0]);
      value.items!.single.background = _v(_lightBlue);
      await pump(tester, value);

      final overlay = tester.widget<OwnerDrawnRowOverlay>(find.byType(OwnerDrawnRowOverlay));
      expect(overlay.chosenOn, _listSelection,
          reason: 'an application draws a selected row\'s text for the selection, not the item');
    });

    testWidgets('is none when the application\'s colours are painted as given', (tester) async {
      setConfigFlags(ConfigFlags()..use_swt_colors = true);
      await pump(tester, table());

      final row = tester.state<OwnerDrawnRowOverlayState>(find.byType(OwnerDrawnRowOverlay));
      expect(row.textGround, isNull);
    });

    testWidgets('is there in a Canvas once a pick moves the grounds its application chose',
        (tester) async {
      Future<OwnerDrawnRowGround?> inCanvas(ConfigFlags flags) async {
        setConfigFlags(flags);
        await tester.pumpWidget(EvolveApp(
          key: UniqueKey(),
          theme: ThemeMode.light,
          contentWidget: SwtColorScope(
              child: SizedBox(width: 200, height: 100, child: TableSwt<VTable>(value: table()))),
        ));
        await tester.pumpAndSettle();
        return tester
            .state<OwnerDrawnRowOverlayState>(find.byType(OwnerDrawnRowOverlay))
            .textGround;
      }

      expect(await inCanvas(ConfigFlags()..force_theme = 'dark'), isNull);
      final row = await inCanvas(ConfigFlags()
        ..force_theme = 'dark'
        ..app_variant = 'light');
      expect(row!.asGiven, isTrue);
      expect(row.width, 200);
    });
  });

  group('the tree row the overlay reads on', () {
    VTree tree() => VTree()
      ..id = 1
      ..style = SWT.SINGLE
      ..enabled = true
      ..items = [
        VTreeItem()
          ..id = 10
          ..text = 'owner-drawn'
          ..paintedTexts = [0],
      ]
      ..bounds = (VRectangle()
        ..x = 0
        ..y = 0
        ..width = 200
        ..height = 100);

    Future<OwnerDrawnRowOverlay> pump(WidgetTester tester, VTree value) async {
      await tester.pumpWidget(EvolveApp(
        theme: ThemeMode.light,
        contentWidget: SizedBox(width: 200, height: 100, child: TreeSwt<VTree>(value: value)),
      ));
      await tester.pumpAndSettle();
      return tester.widget<OwnerDrawnRowOverlay>(find.byType(OwnerDrawnRowOverlay));
    }

    testWidgets('was picked for white, SWT\'s list background, by default', (tester) async {
      expect((await pump(tester, tree())).chosenOn, _white);
    });

    testWidgets('was picked for the tree\'s background when it set one', (tester) async {
      expect((await pump(tester, tree()..background = _v(_lightBlue))).chosenOn, _lightBlue);
    });

    testWidgets('was picked for the item\'s own background over the tree\'s', (tester) async {
      final value = tree()..background = _v(_red);
      value.items!.single.background = _v(_lightBlue);
      expect((await pump(tester, value)).chosenOn, _lightBlue);
    });

    testWidgets('was picked for SWT.COLOR_LIST_SELECTION on a selected row', (tester) async {
      final value = tree();
      value.items!.single.background = _v(_lightBlue);
      value.selection = [value.items!.single];
      expect((await pump(tester, value)).chosenOn, _listSelection);
    });
  });
}
