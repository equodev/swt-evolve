// A control whose image changes from one pack icon to another shows the second one, as a wizard's
// title image does going from the wizard selection page to the chosen wizard's page.

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/impl/assets_manager.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/utils/image_utils.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

VImage _image(String path) => VImage()..filename = path;

Widget _host(VImage image) => MaterialApp(
      home: Center(child: ImageUtils.buildVImage(image, size: 48) ?? const SizedBox()),
    );

Future<String> _shownSvg(WidgetTester tester) async {
  final picture = tester.widget<SvgPicture>(find.byType(SvgPicture));
  return (picture.bytesLoader as SvgStringLoader).provideSvg(null);
}

void main() {
  setUp(() {
    AssetsManager.resetForTesting();
    ImageUtils.clearCache();
    applyConfigFlags(ConfigFlags());
  });

  testWidgets('the second pack icon replaces the first', (tester) async {
    // A stroke only the first drawing has, and one only the second has.
    const first = 'M12 4v10M8 10l4 4 4-4';
    const second = 'M14.5 19.5v2.5h8v-2.5';

    await tester.pumpWidget(_host(_image('icons/full/wizban/import_wiz.png')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(await _shownSvg(tester), allOf(contains(first), isNot(contains(second))));

    await tester.pumpWidget(_host(_image('icons/full/wizban/importpref_wiz.png')));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
    }
    expect(await _shownSvg(tester), allOf(contains(second), isNot(contains(first))));
  });
}
