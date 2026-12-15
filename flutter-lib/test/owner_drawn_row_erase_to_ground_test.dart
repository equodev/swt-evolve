// An owner-drawing application that erases a row to the control's background fills the cell in the
// colour it set on the control. Native SWT paints the control in that colour, so the fill does not
// show; Evolve paints the theme's ground, so the fill shows the ground instead, or a box of the
// application's colour sits around the row's icon and text.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/comm/tagged_values.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/gc.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/tree.dart';
import 'package:swtflutter/src/gen/treeitem.dart';
import 'package:swtflutter/src/impl/gcdrawer_evolve.dart';
import 'package:swtflutter/src/impl/owner_draw_overlay.dart';
import 'package:swtflutter/src/impl/utils/widget_utils.dart' show contrastRatio;
import 'package:swtflutter/src/impl/widget_config.dart';
import 'support/channels.dart' as channels;

const _themeGround = Color(0xFF212329);
const _controlBackground = Color(0xFF2F2F2F);
const _gray = Color(0xFFAAAAAA);

VColor _v(Color c) => VColor()
  ..red = (c.r * 255).round()
  ..green = (c.g * 255).round()
  ..blue = (c.b * 255).round()
  ..alpha = 255;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var nextId = 1646001;

  setUp(resetConfigFlags);
  tearDown(resetConfigFlags);

  /// A row's GC on the theme's ground, on a control the application set [_controlBackground] on,
  /// with its background as the listeners find it.
  Future<List<Shape>> paintRow(Color fill) async {
    final id = nextId++;
    final state = VGC.empty()
      ..id = id
      ..foreground = _v(_gray)
      ..background = _v(fill);
    final drawer = GCDrawer.embedded(state, onShapesUpdated: (_) {})
      ..rowGround = (() => (ground: _themeGround, chosenOn: _controlBackground, minContrast: 4.5, width: null, asGiven: false))
      ..rowBackground = () => _controlBackground;
    addTearDown(drawer.dispose);
    drawer.onFillRectangleintintintint(VGCFillRectangleintintintint()
      ..x = 53
      ..y = 0
      ..width = 68
      ..height = 34);
    drawer.onDrawTextStringintintint(VGCDrawTextStringintintint()
      ..string = 'mifile'
      ..x = 77
      ..y = 8
      ..flags = SWT.DRAW_TRANSPARENT);
    EquoCommService.commForTesting.receiveBinary(
        channels.frame('GC/$id/gcDispose', TaggedValues.encode({'fullRepaint': true})));
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return drawer.shapes;
  }

  Color fillOf(List<Shape> shapes) => shapes.whereType<RectShape>().single.color;

  test('a row erased to the control\'s background shows the theme\'s ground', () async {
    final shapes = await paintRow(_controlBackground);

    expect(fillOf(shapes).a, 0, reason: 'the application\'s grey would box the icon and text');
    expect(contrastRatio(shapes.whereType<TextShape>().single.style.color!, _themeGround),
        greaterThanOrEqualTo(4.5),
        reason: 'the text is kept legible on the ground that shows');
  });

  test('a fill of the application\'s own colour is painted as given', () async {
    const own = Color(0xFF5A3A7A);

    expect(fillOf(await paintRow(own)), own);
  });

  group('a Tree hands its rows the background', () {
    Future<Color?> handed(WidgetTester tester, {VColor? tree, VColor? item}) async {
      await tester.pumpWidget(EvolveApp(
        theme: ThemeMode.dark,
        contentWidget: SizedBox(
          width: 400,
          height: 200,
          child: TreeSwt<VTree>(
            value: VTree()
              ..id = 1
              ..style = SWT.SINGLE
              ..enabled = true
              ..background = tree
              ..items = [
                VTreeItem()
                  ..id = 10
                  ..text = 'mifile'
                  ..background = item
                  ..paintedTexts = [0],
              ]
              ..bounds = (VRectangle()
                ..x = 0
                ..y = 0
                ..width = 400
                ..height = 200),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return tester.widget<OwnerDrawnRowOverlay>(find.byType(OwnerDrawnRowOverlay)).background;
    }

    testWidgets('the application set on the tree', (tester) async {
      expect(await handed(tester, tree: _v(_controlBackground)), _controlBackground);
    });

    testWidgets('the application set on the item, over the tree\'s', (tester) async {
      const item = Color(0xFF404040);
      expect(await handed(tester, tree: _v(_controlBackground), item: _v(item)), item);
    });

    testWidgets('none when the application set none', (tester) async {
      expect(await handed(tester), isNull);
    });
  });
}
