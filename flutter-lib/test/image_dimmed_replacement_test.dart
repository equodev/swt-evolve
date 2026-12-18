// An image the application made gray or disabled from a pack icon (`new Image(device, src,
// SWT.IMAGE_GRAY)`) shows that icon's pack artwork, dimmed as a disabled icon is; without a pack
// icon for the name, its own gray pixels.

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/imagedata.dart';
import 'package:swtflutter/src/impl/assets_manager.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/utils/image_utils.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

// A 1x1 PNG: the gray pixels Java sends with the image.
final _grayPng = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x00, 0x00, 0x00, 0x00, 0x3A, 0x7E, 0x9B,
  0x55, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x68, 0x00, 0x00, 0x00,
  0x82, 0x00, 0x81, 0x77, 0xCD, 0x72, 0xB6, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

VImage _dimmed(String name) => VImage()
  ..dimmedFilename = name
  ..imageData = (VImageData()..data = _grayPng);

Widget _hostAsync(VImage image) => MaterialApp(
      home: Center(
        child: FutureBuilder<Widget?>(
          future: ImageUtils.buildVImageAsync(image, size: 16),
          builder: (context, snapshot) => snapshot.data ?? const SizedBox(),
        ),
      ),
    );

Widget _hostSync(VImage image) => MaterialApp(
      home: Center(child: ImageUtils.buildVImage(image, size: 16) ?? const SizedBox()),
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
  }
}

/// The opacity the shown pack drawing is painted at: the product of the Opacity widgets above it.
double _svgOpacity(WidgetTester tester) {
  final opacities = tester.widgetList<Opacity>(
    find.ancestor(of: find.byType(SvgPicture), matching: find.byType(Opacity)),
  );
  return opacities.fold(1.0, (o, w) => o * w.opacity);
}

void main() {
  setUp(() {
    AssetsManager.resetForTesting();
    ImageUtils.clearCache();
    applyConfigFlags(ConfigFlags());
  });

  for (final (label, host) in [('async', _hostAsync), ('sync', _hostSync)]) {
    testWidgets('$label: a gray copy of a pack icon shows the pack icon, dimmed', (tester) async {
      await tester.pumpWidget(host(_dimmed('icons/full/wizban/import_wiz.png')));
      await _settle(tester);

      expect(find.byType(SvgPicture), findsOneWidget);
      expect(_svgOpacity(tester), AppOpacities.disabled);
    });

    testWidgets('$label: a gray copy of an icon the pack lacks shows its gray pixels', (tester) async {
      await tester.pumpWidget(host(_dimmed('no_such_icon_anywhere')));
      await _settle(tester);

      expect(find.byType(SvgPicture), findsNothing);
      expect(find.byType(Image), findsOneWidget);
    });
  }

  testWidgets('the same gray pixels shown first without a name do not hide the dimmed pack icon',
      (tester) async {
    await tester.pumpWidget(_hostAsync(VImage()..imageData = (VImageData()..data = _grayPng)));
    await _settle(tester);
    expect(find.byType(SvgPicture), findsNothing);

    await tester.pumpWidget(_hostAsync(_dimmed('icons/full/wizban/import_wiz.png')));
    await _settle(tester);
    expect(find.byType(SvgPicture), findsOneWidget);
  });
}
