import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/gen/gc.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/imagedata.dart';
import 'package:swtflutter/src/impl/assets_manager.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/gcdrawer_evolve.dart';
import 'package:swtflutter/src/impl/utils/image_utils.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

/// Evolve's artwork stands in for an application icon by name, and Eclipse names a wizard's banner
/// like the toolbar icon it goes with: `new_wiz` is both the 16 px toolbar icon and the 75x66 banner
/// of the New wizard. The banner keeps its own artwork; drawn as the toolbar glyph at banner size it
/// showed as one oversized symbol.
void main() {
  setUp(() {
    resetConfigFlags();
    AssetsManager.resetForTesting();
  });
  tearDown(() {
    resetConfigFlags();
    AssetsManager.resetForTesting();
  });

  VImage anImage(String filename, int width, int height) => VImage()
    ..filename = filename
    ..width = width
    ..height = height
    ..imageData = (VImageData()..data = _onePixelPng);

  testWidgets('a wizard banner draws its own artwork', (tester) async {
    await _pumpAsync(tester, anImage('new_wiz.png', 75, 66));

    expect(_evolveArtwork, findsNothing);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('the toolbar icon of the same name still takes Evolve\'s', (tester) async {
    await _pumpAsync(tester, anImage('new_wiz.png', 16, 16));

    expect(_evolveArtwork, findsOneWidget);
  });

  testWidgets('an image of unknown size is still taken as an icon', (tester) async {
    await _pumpAsync(tester, VImage()
      ..filename = 'new_wiz.png'
      ..imageData = (VImageData()..data = _onePixelPng));

    expect(_evolveArtwork, findsOneWidget);
  });

  testWidgets('the synchronous builder agrees', (tester) async {
    final banner = anImage('new_wiz.png', 75, 66);
    // Resolved outside the fake clock first: the builder shares this lookup, and one started under
    // the fake clock would never complete.
    expect(await tester.runAsync(() => ImageUtils.loadReplacementFor(banner)), isNull);
    await tester.pumpWidget(_host(ImageUtils.buildVImage(banner, size: 16)));
    await tester.pump();

    expect(_evolveArtwork, findsNothing);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('a control switching from the icon to the banner of one name drops the icon',
      (tester) async {
    final icon = anImage('new_wiz.png', 16, 16);
    final banner = anImage('new_wiz.png', 75, 66);
    await tester.runAsync(() async {
      await ImageUtils.loadReplacementFor(icon);
      await ImageUtils.loadReplacementFor(banner);
    });
    await tester.pumpWidget(_host(ImageUtils.buildVImage(icon, size: 16)));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(find.byType(SvgPicture), findsOneWidget);

    await tester.pumpWidget(_host(ImageUtils.buildVImage(banner, size: 16)));

    expect(_evolveArtwork, findsNothing);
    expect(find.byType(Image), findsOneWidget);
  });

  test('an image is sized by what it is laid out at', () {
    // Drawn with a GC at 200%: a 24 pt image whose buffer is 48 px.
    expect(ImageUtils.isIconSized(VImage()
      ..width = 48
      ..height = 48
      ..logicalWidth = 24
      ..logicalHeight = 24), isTrue);
    // Known only from its pixel data.
    expect(ImageUtils.isIconSized(VImage()
      ..imageData = (VImageData()
        ..width = 75
        ..height = 66)), isFalse);
  });

  testWidgets('the product\'s own artwork still stands in for a banner', (tester) async {
    final dir = Directory.systemTemp.createTempSync('banner_assets_path');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/new_wiz.svg').writeAsStringSync(_productSvg);
    applyConfigFlags(ConfigFlags()..assets_path = dir.path);

    await _pumpAsync(tester, anImage('new_wiz.png', 75, 66));

    expect(find.byType(SvgPicture), findsOneWidget);
  });

  test('a toolbar asking whether an image is replaced gets the answer for its size', () async {
    expect(await ImageUtils.resolveReplacedByName(anImage('new_wiz.png', 16, 16)), isTrue);
    expect(await ImageUtils.resolveReplacedByName(anImage('new_wiz.png', 75, 66)), isFalse);
    expect(ImageUtils.replacedByName(anImage('new_wiz.png', 16, 16)), isTrue);
    expect(ImageUtils.replacedByName(anImage('new_wiz.png', 75, 66)), isFalse);
  });

  // A gray copy (`new Image(device, banner, SWT.IMAGE_GRAY)`) is looked up by the name of the
  // image it was made from, so it follows the same size rule.
  VImage aGrayCopy(String filename, int width, int height) => VImage()
    ..dimmedFilename = filename
    ..width = width
    ..height = height
    ..imageData = (VImageData()..data = _onePixelPng);

  testWidgets('a gray copy of a wizard banner draws its own pixels', (tester) async {
    await _pumpAsync(tester, aGrayCopy('icons/full/wizban/new_wiz.png', 75, 66));

    expect(_evolveArtwork, findsNothing);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('the synchronous builder agrees for a gray copy of a banner', (tester) async {
    final banner = aGrayCopy('icons/full/wizban/new_wiz.png', 75, 66);
    expect(await tester.runAsync(() => ImageUtils.loadReplacementFor(banner)), isNull);
    await tester.pumpWidget(_host(ImageUtils.buildVImage(banner, size: 16)));
    await tester.pump();

    expect(_evolveArtwork, findsNothing);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('a gray copy of the toolbar icon of the same name still takes Evolve\'s',
      (tester) async {
    await _pumpAsync(tester, aGrayCopy('icons/full/wizban/new_wiz.png', 16, 16));

    expect(_evolveArtwork, findsOneWidget);
  });

  group('drawn with a GC, with gc_icons_replacement on', () {
    setUp(() => applyConfigFlags(ConfigFlags()..gc_icons_replacement = true));

    Future<ImageShape> draw(VImage image) => ImageShape.fromVImageDetailed(
        image, _naturalSizeBlit, null, useThemeColors: canvasUsesThemeColors);

    test('a wizard banner draws its own artwork', () async {
      final shape = await draw(anImage('new_wiz.png', 75, 66));

      expect(shape.type, ImageType.raster);
      expect(shape.image, isNotNull);
    });

    test('the toolbar icon of the same name still takes Evolve\'s', () async {
      final shape = await draw(anImage('new_wiz.png', 16, 16));

      expect(shape.type, ImageType.svg);
      expect(shape.destRect.size, const Size(16, 16));
    });
  });
}

/// What GC.drawImage(image, 0, 0) sends: no explicit geometry, so the image's own size wins.
final _naturalSizeBlit = VGCDrawImageImageintintintintintintintint(
  destX: 0,
  destY: 0,
  destWidth: -1,
  destHeight: -1,
  srcX: 0,
  srcY: 0,
  srcWidth: -1,
  srcHeight: -1,
);

/// Evolve's artwork for an image: its bundled SVG, or the icon map's glyph.
final Finder _evolveArtwork =
    find.byWidgetPredicate((widget) => widget is SvgPicture || widget is Icon);

const String _productSvg =
    '<svg xmlns="http://www.w3.org/2000/svg" width="75" height="66"><rect width="75" height="66"/></svg>';

/// The async builder resolves the whole chain before returning, so its result is already final.
Future<void> _pumpAsync(WidgetTester tester, VImage image) async {
  Widget? built;
  await tester.runAsync(() async {
    built = await ImageUtils.buildVImageAsync(image, size: 16);
  });
  expect(built, isNotNull);
  await tester.pumpWidget(_host(built));
  await tester.pump();
}

Widget _host(Widget? built) => MaterialApp(home: Scaffold(body: Center(child: built)));

/// The smallest valid PNG, standing in for the application's own artwork.
final List<int> _onePixelPng = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
];
