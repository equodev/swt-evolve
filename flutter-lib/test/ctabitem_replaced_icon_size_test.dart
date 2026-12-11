// An application's tab image can be larger than an icon (32 px artwork beside the label). When Evolve
// draws its own icon in that image's place, the icon is an outline made for the icon size: drawn at
// the image's size it reads heavier than the label, so it is drawn at the theme's icon size instead.
// An image Evolve does not replace is still drawn at its own size, as SWT does.

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/ctabfolder.dart';
import 'package:swtflutter/src/gen/ctabitem.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/ctabfolder_evolve.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

const _svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="24" height="24">'
    '<path d="M4 4h16v16H4z" fill="none" stroke="#000000" stroke-width="1.5"/></svg>';

VCTabFolder _folder(VImage image) => VCTabFolder()
  ..id = 1000
  ..style = SWT.NONE
  ..tabPosition = SWT.TOP
  ..selection = 0
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 400
    ..height = 300)
  ..items = [
    VCTabItem()
      ..id = 10
      ..text = 'Recipes'
      ..showing = true
      ..image = image,
  ];

Future<void> _pump(WidgetTester tester, VImage image) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        height: 300,
        child: CTabFolderSwt<VCTabFolder>(value: _folder(image)),
      ),
    ),
  ));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  while (tester.takeException() != null) {}
}

void main() {
  setUp(resetConfigFlags);

  testWidgets('a 32 px tab image replaced by an icon from a pack is drawn at 16 px', (tester) async {
    final image = VImage()
      ..id = 20
      ..width = 32
      ..height = 32
      ..filename = 'icon_recipes_32.png'
      ..svgContent = _svg;
    await tester.runAsync(() => _pump(tester, image));
    await _pump(tester, image);
    final icon = find.byType(SvgPicture);
    expect(icon, findsOneWidget);
    expect(tester.getSize(icon), const Size(16, 16));
  });

  test('an image Evolve does not replace keeps its own size', () {
    final image = VImage()
      ..width = 32
      ..height = 32;
    expect(ctabIconSize(image, 16), 32);
  });
}
