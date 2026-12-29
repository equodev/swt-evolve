// A render stored deeper than 8 bits a channel is read back as the bytes Java's PNG reader would take
// from the engine's PNG of it, laid out as its ImageData holds them: the high byte of each 16-bit sample
// the encoder makes of a float (Skia's to_unorm: clamp v * 65535 to 0..65535 in float32, round half to
// even).

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/impl/utils/image_utils.dart';

/// The encoder's sample, one float at a time.
int _sample(double v) {
  final f = Float32List(1);
  f[0] = v;
  f[0] = f[0] * 65535;
  var p = f[0];
  if (!(p > 0)) p = 0;
  if (p > 65535) p = 65535;
  final floor = p.floorToDouble();
  final fraction = p - floor;
  var n = floor.toInt();
  if (fraction > 0.5 || (fraction == 0.5 && n.isOdd)) n++;
  return n;
}

/// [floats] (four a pixel, [width] a row) as [ImageUtils.swtRowsOf16BitSamples] lays them out, one
/// sample at a time: padded RGB rows, then alpha.
Uint8List _rows(Float32List floats, int width) {
  final pixels = floats.length ~/ 4, height = pixels ~/ width;
  final bytesPerLine = (width * 3 + 3) ~/ 4 * 4;
  final out = Uint8List(bytesPerLine * height + pixels);
  for (var p = 0; p < pixels; p++) {
    final at = p ~/ width * bytesPerLine + p % width * 3;
    for (var k = 0; k < 3; k++) {
      out[at + k] = _sample(floats[p * 4 + k]) >> 8;
    }
    out[bytesPerLine * height + p] = _sample(floats[p * 4 + 3]) >> 8;
  }
  return out;
}

void main() {
  // An odd width, so rows are padded.
  const width = 7;

  (Uint8List, bool) convert(Float32List floats) {
    final height = floats.length ~/ 4 ~/ width;
    final rgb = (width * 3 + 3) ~/ 4 * 4 * height;
    final out = Uint8List(rgb + floats.length ~/ 4);
    final opaque = ImageUtils.swtRowsOf16BitSamples(Float32x4List.view(floats.buffer), width, out, 0, rgb);
    return (out, opaque);
  }

  test('every 10-bit extended-range value, ties, and out-of-range values give the encoder\'s high byte, in SWT\'s rows', () {
    final values = <double>[
      // The values a 10-bit extended-range channel holds.
      for (var n = 0; n < 1024; n++) (n - 384) / 510,
      // Samples that land exactly half-way, both parities.
      for (var k = 0; k < 600; k++) (k + 0.5) / 65535,
      0, 1, -0.0, -1, 2, 1e-9, 0.99999994, 1.0000001,
    ];
    final random = math.Random(7);
    for (var k = 0; k < 20000; k++) {
      values.add(random.nextDouble() * 1.6 - 0.3);
    }
    while (values.length % (4 * width) != 0) {
      values.add(0.5);
    }
    final floats = Float32List.fromList(values);
    final (out, opaque) = convert(floats);
    final expected = _rows(floats, width);
    var differing = 0;
    for (var i = 0; i < out.length; i++) {
      if (out[i] != expected[i]) differing++;
    }
    expect(differing, 0);
    expect(opaque, isFalse);
  });

  test('a sample half-way between two values rounds to the even one', () {
    // Ties at a byte edge: 32767.5 is 32768 (high byte 128), not 32767 (127).
    final ties = [32767.5 / 65535, 255.5 / 65535, 256.5 / 65535, 511.5 / 65535];
    final floats = Float32List.fromList([for (var p = 0; p < width; p++) ...ties]);
    final (out, _) = convert(floats);
    expect(out, _rows(floats, width));
  });

  test('an image whose every alpha byte is 255 says so; one short of it does not', () {
    final floats = Float32List.fromList([for (var p = 0; p < width * 3; p++) ...[0.2, 0.5, 0.9, 1.0]]);
    expect(convert(floats).$2, isTrue);
    // 65407 / 65535 still has a high byte of 255; 65279 has 254.
    floats[4 * 10 + 3] = 65407 / 65535;
    expect(convert(floats).$2, isTrue);
    floats[4 * 10 + 3] = 65279 / 65535;
    expect(convert(floats).$2, isFalse);
  });
}
