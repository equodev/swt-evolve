// Without use_swt_border a bordered CTabFolder draws the theme's flat frame round its page; the line
// under pill tabs belongs to the page, not to that frame.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/ctabfolder.dart';
import 'package:swtflutter/src/gen/ctabitem.dart';
import 'package:swtflutter/src/gen/label.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/ctabfolder_evolve.dart' show ctabFolderBodyBorderWidth;
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/theme/theme_extensions/ctabfolder_theme_extension.dart';

const double _folderWidth = 360;
const double _folderHeight = 160;

VCTabFolder _folder(int tabHeight, int tabPosition) => VCTabFolder()
  ..id = 10
  ..style = SWT.BORDER
  ..enabled = true
  ..visible = true
  ..tabHeight = tabHeight
  ..tabPosition = tabPosition
  ..selection = 0
  ..items = [VCTabItem()..id = 11..text = 'View A']
  ..children = [
    VLabel()
      ..id = 20
      ..style = SWT.NONE
      ..enabled = true
      ..visible = true
      ..text = ''
      ..bounds = (VRectangle()
        ..x = 0
        ..y = 0
        ..width = 354
        ..height = 133),
  ];

class _Shot {
  final ByteData bytes;
  final int width;
  _Shot(this.bytes, this.width);

  Color at(double x, double y) {
    final o = (y.floor() * width + x.floor()) * 4;
    return Color.fromARGB(
      bytes.getUint8(o + 3),
      bytes.getUint8(o),
      bytes.getUint8(o + 1),
      bytes.getUint8(o + 2),
    );
  }
}

final _boundary = GlobalKey();

Future<_Shot> _render(WidgetTester tester, {int tabHeight = 24, int tabPosition = SWT.TOP}) async {
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: RepaintBoundary(
        key: _boundary,
        child: ColoredBox(
          color: Colors.white,
          child: SizedBox(
            width: _folderWidth,
            height: _folderHeight,
            child: CTabFolderSwt<VCTabFolder>(value: _folder(tabHeight, tabPosition)),
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  while (tester.takeException() != null) {}
  late _Shot shot;
  await tester.runAsync(() async {
    final boundary = tester.renderObject(find.byKey(_boundary)) as RenderRepaintBoundary;
    final image = await boundary.toImage();
    shot = _Shot((await image.toByteData(format: ui.ImageByteFormat.rawRgba))!, image.width);
  });
  return shot;
}

bool _same(Color a, Color b) =>
    (a.red - b.red).abs() <= 4 && (a.green - b.green).abs() <= 4 && (a.blue - b.blue).abs() <= 4;

String _hex(Color c) => c.value.toRadixString(16).padLeft(8, '0');

void main() {
  setUp(resetConfigFlags);

  // 32 is the strip's full height; Java sends a lower one for a folder whose font is small, and
  // the strip is cut to it.
  for (final (position, name) in [(SWT.TOP, 'top'), (SWT.BOTTOM, 'bottom')]) {
    for (final tabHeight in [32, 24]) {
      testWidgets('the line along a $tabHeight px $name tab row spans the page, not the frame',
          (tester) async {
        final shot = await _render(tester, tabHeight: tabHeight, tabPosition: position);
        // The row of the strip next to the page.
        final lineY = position == SWT.TOP ? tabHeight - 1.0 : _folderHeight - tabHeight;
        final line = Theme.of(tester.element(find.byType(CTabFolderSwt<VCTabFolder>)))
            .extension<CTabFolderThemeExtension>()!
            .tabBarBorderColor;
        final frame = ctabFolderBodyBorderWidth(SWT.BORDER);

        for (final x in [frame, _folderWidth / 2, _folderWidth - frame - 1]) {
          expect(_same(shot.at(x, lineY), line), isTrue,
              reason: 'x=$x, y=$lineY is over the page, where the line (${_hex(line)}) has to '
                  'run; it shows ${_hex(shot.at(x, lineY))}');
        }
        for (final x in [0.0, frame - 1, _folderWidth - frame, _folderWidth - 1]) {
          expect(_same(shot.at(x, lineY), line), isFalse,
              reason: 'x=$x is in the folder\'s frame, yet the line runs over it');
        }
      });
    }
  }
}
