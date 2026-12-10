// A part stack of a sash container is drawn as a panel whose outline is painted over its content.
// On macOS a platform view (a Browser's web view) takes no clicks under the bounds a layer above it
// records, so the outline's draws must record only the panel's edges, never its middle.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/custom/main_composite.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/control.dart';
import 'package:swtflutter/src/gen/label.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/utils/edge_bands.dart';
import 'package:swtflutter/src/theme/theme_extensions/composite_theme_extension.dart';

import 'support/recorded_areas.dart';

VRectangle _rect(int x, int y, int w, int h) => VRectangle()
  ..x = x
  ..y = y
  ..width = w
  ..height = h;

VLabel _part(int id, VRectangle bounds) => VLabel()
  ..swt = 'Label'
  ..id = id
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..text = 'part $id'
  ..bounds = bounds;

VComposite _container() => VComposite()
  ..swt = 'MainComposite'
  ..id = 90
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..bounds = _rect(0, 0, 400, 300)
  ..children = <VControl>[
    _part(91, _rect(0, 0, 196, 300)),
    _part(92, _rect(200, 0, 200, 300)),
  ];

void main() {
  testWidgets('a panel outline records no bounds over the panel middle', (tester) async {
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      // A top-level sash container, as the workbench's, draws its part stacks as panels.
      contentWidget: SizedBox(width: 400, height: 300, child: MainComposite(value: _container())),
    ));
    await tester.pumpAndSettle();

    final theme = Theme.of(tester.element(find.text('part 91')))
        .extension<CompositeThemeExtension>()!;
    expect(theme.panelBorderWidth, greaterThan(0));

    final outlines = tester
        .renderObjectList<RenderCustomPaint>(find.byType(CustomPaint))
        .where((r) => r.foregroundPainter is EdgeBandsDecorationPainter)
        .toList();
    expect(outlines, hasLength(2), reason: 'each panel draws its outline over its content');

    for (final outline in outlines) {
      final canvas = TestRecordingCanvas();
      outline.foregroundPainter!.paint(canvas, outline.size);
      final areas = recordedAreas(canvas.invocations);
      expect(areas, isNotEmpty, reason: 'the panel draws its outline');
      final panel = Offset.zero & outline.size;
      // Only the corners need the radius: past the stroke, the straight edges take the pointer.
      final inset = theme.panelBorderWidth + 2;
      for (final p in [
        panel.center,
        Offset(panel.center.dx, panel.top + inset),
        Offset(panel.center.dx, panel.bottom - inset),
        Offset(panel.left + inset, panel.center.dy),
        Offset(panel.right - inset, panel.center.dy),
      ]) {
        expect(areas.where((a) => a.contains(p)), isEmpty,
            reason: 'what a panel outline records reaches $p, past its stroke');
      }
    }
  });
}
