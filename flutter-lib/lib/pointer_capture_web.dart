import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Keeps a press that starts on a Flutter view delivering its moves and its release to that view
/// until the release, wherever the pointer goes on the page.
///
/// The web engine listens for the press on the view's element and for moves and releases on the
/// window, and never captures the pointer. A mouse has no implicit capture, so once the pointer
/// crosses an embedded `<iframe>` (a Browser widget) its events go to the iframe's own document and
/// the engine stops hearing them: a sash or scroll-bar drag freezes where the pointer entered the
/// iframe, and a release over it is never seen, so the press is still held when the pointer comes
/// back out.
///
/// Capturing the pointer on the view's element routes those events to that element, from where
/// they bubble to the window as usual. Their target is the view's element, the case where the engine
/// reads the event's own offset, so positions stay exact. The browser drops the capture by itself on
/// the release or a cancel.
///
/// Only a press whose target is the view's element itself is captured: what Flutter draws, which is
/// the target the engine treats as its own (see its focus handling on pointerdown). A press on a
/// platform view, a text-editing input or a semantics node keeps the browser's own routing.
bool _installed = false;

void startViewPointerCapture() {
  if (_installed) return;
  _installed = true;
  web.window.addEventListener(
    'pointerdown',
    _onPointerDown.toJS,
    web.AddEventListenerOptions(capture: true, passive: true),
  );
}

void _onPointerDown(web.PointerEvent event) {
  final target = event.target;
  if (target == null || !target.isA<web.Element>()) return;
  final element = target as web.Element;
  if (element.localName != 'flutter-view') return;
  try {
    element.setPointerCapture(event.pointerId);
  } catch (_) {
    // The pointer is already gone (released between dispatch and here): nothing to capture.
  }
}
