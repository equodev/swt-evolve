// The pack replaces an application image by file name, so an SVG in it that was never drawn hides
// the application's own image behind a meaningless glyph. A name without a drawing must be absent
// from the pack: the application's image is then shown.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _placeholderPath = 'M3 3h16l-8 18z';

void main() {
  test('no icon in the pack is the undrawn placeholder triangle', () {
    final placeholders = Directory('assets/icons')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.svg'))
        .where((f) => f.readAsStringSync().contains(_placeholderPath))
        .map((f) => f.uri.pathSegments.last)
        .toList()
      ..sort();

    expect(placeholders, isEmpty);
  });
}
