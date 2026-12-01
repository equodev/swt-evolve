// flutter test --platform chrome --wasm test/web/
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/pointer_capture_web.dart';
import 'package:web/web.dart' as web;

/// A synthetic event has no live pointer, so a real setPointerCapture would throw; each element's
/// own is replaced by one that records the pointer it was asked to capture.
List<int> _recordCaptures(web.Element element) {
  final captured = <int>[];
  (element as JSObject).setProperty('setPointerCapture'.toJS, ((JSNumber id) => captured.add(id.toDartInt)).toJS);
  return captured;
}

void _press(web.Element target, int pointerId) {
  final init = {'pointerId': pointerId, 'buttons': 1, 'bubbles': true, 'composed': true}.jsify() as web.PointerEventInit;
  target.dispatchEvent(web.PointerEvent('pointerdown', init));
}

void main() {
  late web.Element view;
  late web.Element platformView;

  setUp(() {
    startViewPointerCapture();
    view = web.document.createElement('flutter-view');
    platformView = web.document.createElement('iframe');
    view.appendChild(platformView);
    web.document.body!.appendChild(view);
  });

  tearDown(() => view.remove());

  // Without it the moves of a drag stop reaching the engine once the pointer crosses an iframe.
  test('a press on a Flutter view captures its pointer on that view', () {
    final captured = _recordCaptures(view);
    _press(view, 7);
    expect(captured, [7]);
  });

  test('a press on an element inside the view (a platform view) keeps the browser routing', () {
    final onView = _recordCaptures(view);
    final onChild = _recordCaptures(platformView);
    _press(platformView, 8);
    expect(onView, isEmpty);
    expect(onChild, isEmpty);
  });

  test('starting it again does not capture a press twice', () {
    startViewPointerCapture();
    final captured = _recordCaptures(view);
    _press(view, 9);
    expect(captured, [9]);
  });
}
