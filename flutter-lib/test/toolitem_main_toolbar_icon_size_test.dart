import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/custom/main_toolbar_scope.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/imagedata.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/toolbar.dart';
import 'package:swtflutter/src/gen/toolitem.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'support/icon_renders.dart';

const List<int> _pngBytes = <int>[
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

VToolBar _toolBar(int imageSize) => VToolBar()
  ..id = 1
  ..style = SWT.HORIZONTAL | SWT.FLAT
  ..enabled = true
  ..visible = true
  ..items = [
    VToolItem()
      ..id = 2
      ..style = SWT.PUSH
      ..enabled = true
      ..image = (VImage()
        ..imageData = (VImageData()
          ..width = imageSize
          ..height = imageSize
          ..data = _pngBytes))
  ]
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 400
    ..height = 60);

Future<double> _iconWidth(WidgetTester tester, int imageSize, {required bool inMainToolbar}) async {
  Widget bar = ToolBarSwt(value: _toolBar(imageSize));
  if (inMainToolbar) bar = MainToolbarScope(child: bar);
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: SizedBox(width: 400, height: 60, child: bar),
  ));
  await settleIconRenders(tester);
  return tester.getSize(find.byType(Image)).width;
}

void main() {
  setUp(() => setConfigFlags(ConfigFlags()));
  tearDown(resetConfigFlags);

  testWidgets('in the main toolbar a larger image is drawn at the row\'s icon size', (tester) async {
    expect(await _iconWidth(tester, 32, inMainToolbar: true), 16.0);
  });

  testWidgets('in the main toolbar a smaller image keeps its own size', (tester) async {
    expect(await _iconWidth(tester, 12, inMainToolbar: true), 12.0);
  });

  testWidgets('out of the main toolbar an image is drawn at its own size', (tester) async {
    expect(await _iconWidth(tester, 32, inMainToolbar: false), 32.0);
  });
}
