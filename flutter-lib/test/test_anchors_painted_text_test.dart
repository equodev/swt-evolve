// A widget found by what it paints answers the text a screen reader reads: an icon's glyph or a
// subtree kept out of semantics is not part of it.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/src/impl/utils/test_anchors.dart';

Future<String> _paintedText(WidgetTester tester, Widget content) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: Center(child: tagSemantics(null, id: 'Row/1', content))),
  ));
  final nodes = TestAnchors.nodes(['Row/1'], paintedText: true);
  return nodes.single['text']! as String;
}

void main() {
  setUpAll(() => TestAnchors.enabled = true);
  tearDownAll(() => TestAnchors.enabled = false);

  testWidgets('an icon next to the label is not part of the painted text', (tester) async {
    final text = await _paintedText(
        tester, const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.folder), Text('docs')]));
    expect(text, 'docs');
  });

  testWidgets('a subtree excluded from semantics is not part of the painted text', (tester) async {
    final text = await _paintedText(
        tester,
        const Column(mainAxisSize: MainAxisSize.min, children: [
          Text('shown'),
          ExcludeSemantics(child: Text('hidden')),
        ]));
    expect(text, 'shown');
  });

  testWidgets('a subtree whose semantics are kept is part of the painted text', (tester) async {
    final text = await _paintedText(
        tester,
        const Column(mainAxisSize: MainAxisSize.min, children: [
          Text('first'),
          ExcludeSemantics(excluding: false, child: Text('second')),
        ]));
    expect(text, 'first second');
  });
}
