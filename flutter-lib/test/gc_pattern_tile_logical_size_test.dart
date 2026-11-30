// A pattern's tile is laid out at the size the application made its image: at a UI zoom of 200 the
// image's width and height on the wire are its buffer's pixels, its logical size is beside them.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/impl/gcdrawer_evolve.dart';

void main() {
  testWidgets('a pattern image rendered at a zoom of 200 tiles at its own size', (tester) async {
    final decoded = (await tester.runAsync(() => createTestImage(width: 32, height: 32)))!;
    final zoomed = VImage()
      ..width = 32
      ..height = 32
      ..logicalWidth = 16
      ..logicalHeight = 16;

    final matrix = Matrix4.fromFloat64List(tileMatrix(zoomed, decoded));

    expect(matrix.getRow(0)[0], 0.5);
    expect(matrix.getRow(1)[1], 0.5);
  });

  testWidgets('a pattern image without a logical size tiles at its width and height',
      (tester) async {
    final decoded = (await tester.runAsync(() => createTestImage(width: 32, height: 32)))!;
    final image = VImage()
      ..width = 16
      ..height = 16;

    final matrix = Matrix4.fromFloat64List(tileMatrix(image, decoded));

    expect(matrix.getRow(0)[0], 0.5);
    expect(matrix.getRow(1)[1], 0.5);
  });
}
