// With use_swt_border, a bordered CTabFolder paints its outline over its page. On macOS a platform
// view (a Browser's web view) takes no clicks under the bounds a layer above it records, so the
// outline's draws must record only the folder's edges, never its page.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/ctabfolder.dart';
import 'package:swtflutter/src/gen/ctabitem.dart';
import 'package:swtflutter/src/gen/label.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

import 'support/recorded_areas.dart';

VCTabFolder _folder() => VCTabFolder()
  ..id = 10
  ..style = SWT.BORDER
  ..enabled = true
  ..visible = true
  ..tabHeight = 24
  ..tabPosition = SWT.TOP
  ..selection = 0
  ..items = [VCTabItem()..id = 11..text = 'View A']
  ..children = [
    VLabel()
      ..id = 20
      ..style = SWT.NONE
      ..enabled = true
      ..visible = true
      ..text = 'page'
      ..bounds = (VRectangle()
        ..x = 0
        ..y = 0
        ..width = 300
        ..height = 100),
  ];

void main() {
  setUp(() => setConfigFlags(ConfigFlags()..use_swt_border = true));
  tearDown(resetConfigFlags);

  testWidgets('a folder outline records no bounds over its page past the stroke', (tester) async {
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 360, height: 160, child: CTabFolderSwt<VCTabFolder>(value: _folder())),
      ),
    ));
    await tester.pumpAndSettle();

    final outline = tester
        .renderObjectList<RenderCustomPaint>(find.byType(CustomPaint))
        .where((r) => r.foregroundPainter.runtimeType.toString() == '_FolderOutline')
        .single;
    final canvas = TestRecordingCanvas();
    outline.foregroundPainter!.paint(canvas, outline.size);
    final areas = recordedAreas(canvas.invocations);
    expect(areas, isNotEmpty, reason: 'the folder draws its outline');

    final size = outline.size;
    // Past a stroke up to 2 px wide and its antialiasing.
    const inset = 4.0;
    for (final p in [
      size.center(Offset.zero),
      Offset(inset, size.height / 2),
      Offset(size.width - inset, size.height / 2),
      Offset(size.width / 2, size.height - inset),
    ]) {
      expect(areas.where((a) => a.contains(p)), isEmpty,
          reason: 'what the folder outline records reaches $p');
    }
  });
}
