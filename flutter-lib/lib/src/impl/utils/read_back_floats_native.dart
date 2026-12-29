import 'dart:ui' as ui;

/// The format of an image's unpremultiplied float pixels, where the engine gives them (see
/// ImageUtils.readBackBytes).
const ui.ImageByteFormat? readBackFloatFormat = ui.ImageByteFormat.rawExtendedRgba128;

/// Whether the engine renders pictures into more than 8 bits a channel (the 10-bit extended range
/// of a wide-gamut Metal surface), which its PNG encoder writes as 16-bit samples. Read once, from a
/// one-pixel render stored as the engine stores renders: such a pixel is 8 bytes.
Future<bool> rendersDeep() => _deep ??= _readDeep();

Future<bool>? _deep;

Future<bool> _readDeep() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawPaint(ui.Paint());
  final picture = recorder.endRecording();
  final image = picture.toImageSync(1, 1);
  picture.dispose();
  try {
    final stored = await image.toByteData(format: ui.ImageByteFormat.rawUnmodified);
    return stored != null && stored.lengthInBytes == 8;
  } finally {
    image.dispose();
  }
}
