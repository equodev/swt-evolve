// A Link's anchors are what the reader can act on, so they read as a different colour from the
// text around them, in either variant of the theme.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/link.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';

VLink _link() => VLink()
  ..id = 1
  ..style = SWT.NONE
  ..enabled = true
  ..visible = true
  ..text = '<a>Connect</a> to your task tools'
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 400
    ..height = 20);

/// The colours of the anchor and of the plain text after it, as painted.
Future<(Color, Color)> _colors(WidgetTester tester, ThemeMode theme) async {
  await tester.pumpWidget(EvolveApp(
    theme: theme,
    contentWidget: SizedBox(width: 400, height: 20, child: LinkSwt<VLink>(value: _link())),
  ));
  await tester.pumpAndSettle();
  final root = tester.renderObject<RenderParagraph>(find.byType(RichText).last).text;
  Color? anchor, plain;
  root.visitChildren((span) {
    if (span is TextSpan && span.text != null) {
      final color = span.style?.color ?? root.style?.color;
      if (span.text!.contains('Connect')) anchor ??= color;
      if (span.text!.contains('task')) plain ??= color;
    }
    return true;
  });
  return (anchor!, plain!);
}

/// The largest per-channel difference between two colours, 0..255.
int _distance(Color a, Color b) => [
      ((a.r - b.r) * 255).abs(),
      ((a.g - b.g) * 255).abs(),
      ((a.b - b.b) * 255).abs(),
    ].reduce((x, y) => x > y ? x : y).round();

void main() {
  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('an anchor stands out from the text around it in the ${theme.name} theme', (tester) async {
      final (anchor, plain) = await _colors(tester, theme);
      expect(_distance(anchor, plain), greaterThan(80),
          reason: 'anchor $anchor against the text $plain');
    });
  }
}
