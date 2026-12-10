// CanvasTheme.java mirrors colours of the default theme that Java hands out as system colours
// (the dark canvas pair, the tooltip card's info pair); it must say what the theme draws now.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/measure.dart' show defaultSizeOutputDir;
import '../tool/measure_canvas.dart';

void main() {
  test('the committed CanvasTheme.java is what measure_canvas.dart writes from the theme', () {
    final tmp = Directory.systemTemp.createTempSync('swt-canvas-theme-');
    try {
      writeCanvasThemeFile(outputDir: tmp.path);
      final emitted = File('${tmp.path}/CanvasTheme.java').readAsStringSync();
      final committed = File('$defaultSizeOutputDir/CanvasTheme.java').readAsStringSync();
      expect(committed, emitted,
          reason: 'the theme changed: regenerate CanvasTheme.java with writeCanvasThemeFile() '
              '(tool/measure_canvas.dart, run from flutter-lib) and commit it');
    } finally {
      tmp.deleteSync(recursive: true);
    }
  });
}
