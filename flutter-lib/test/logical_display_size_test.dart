// The monitor size a desktop client reports to Java is in the view's logical pixels, whatever units
// and scale the embedder put in Display.size.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/main.dart';

void main() {
  test('a Linux display is already logical, so a scale of 2 leaves it whole', () {
    expect(logicalDisplaySize(const Size(1536, 960), 2, 2, platform: TargetPlatform.linux),
        const Size(1536, 960));
  });

  test('a Linux view whose scale dropped to 1 sees the whole monitor in its own pixels', () {
    // The display was measured at 2 and the embedder does not measure it again.
    expect(logicalDisplaySize(const Size(1536, 960), 2, 1, platform: TargetPlatform.linux),
        const Size(3072, 1920));
  });

  test('a Linux view with no scale yet takes the display as it was measured', () {
    expect(logicalDisplaySize(const Size(1536, 960), 2, 0, platform: TargetPlatform.linux),
        const Size(1536, 960));
  });

  test('a Windows display is physical, so a scale of 2 halves it', () {
    expect(logicalDisplaySize(const Size(3840, 2160), 2, 2, platform: TargetPlatform.windows),
        const Size(1920, 1080));
  });

  test('a macOS display is physical, so a scale of 2 halves it', () {
    expect(logicalDisplaySize(const Size(3024, 1964), 2, 2, platform: TargetPlatform.macOS),
        const Size(1512, 982));
  });

  test('no display scale yet means no size', () {
    expect(logicalDisplaySize(const Size(1536, 960), 0, 2, platform: TargetPlatform.linux), isNull);
  });
}
