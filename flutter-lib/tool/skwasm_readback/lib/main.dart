// Checks that a Skwasm pixel read-back never takes the place of a frame.
//
// Every frame repaints the whole view and starts `?reads=N` (default 3) read-backs of a 14x11
// picture, with no wait for the frame and no queue: ImageUtils.toBytes reads images back that
// way. On an engine where a read-back and a frame share one offscreen surface (Flutter before
// 3.50), frames come out at the read-back's size and the view shows blank. check.mjs counts
// those frames; run it on every Flutter upgrade.
//
// From tool/skwasm_readback, with the Flutter in ../../.fvmrc:
//   flutter build web --wasm --release
//   HEADLESS_SHELL=<chrome-headless-shell> node check.mjs build/web
import 'dart:js_interop';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

@JS('skwasmReadBack.report')
external void _report(bool rightSize);

const int _width = 14;
const int _height = 11;

void main() {
  final reads = int.tryParse(Uri.base.queryParameters['reads'] ?? '') ?? 3;
  runApp(_ReadBackLoop(reads));
}

class _ReadBackLoop extends StatefulWidget {
  const _ReadBackLoop(this.readsPerFrame);

  final int readsPerFrame;

  @override
  State<_ReadBackLoop> createState() => _ReadBackLoopState();
}

class _ReadBackLoopState extends State<_ReadBackLoop> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  double _offset = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      setState(() => _offset = elapsed.inMilliseconds / 4.0);
      for (var i = 0; i < widget.readsPerFrame; i++) {
        _readBack(i);
      }
    })..start();
  }

  Future<void> _readBack(int i) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(
      const Rect.fromLTWH(0, 0, _width + 0.0, _height + 0.0),
      Paint()..color = Color(0xFF000000 | (i * 0x404040)),
    );
    final image = await recorder.endRecording().toImage(_width, _height);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    _report(data != null && data.lengthInBytes == _width * _height * 4);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _Scene(_offset), size: Size.infinite);
}

class _Scene extends CustomPainter {
  _Scene(this.offset);

  final double offset;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF2E7D32));
    final stripe = Paint()..color = const Color(0xFFFFFFFF);
    for (double y = -(offset % 40); y < size.height; y += 40) {
      canvas.drawRect(Rect.fromLTWH(20, y, size.width - 40, 12), stripe);
    }
  }

  @override
  bool shouldRepaint(_Scene old) => old.offset != offset;
}
