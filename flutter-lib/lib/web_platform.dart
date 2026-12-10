import 'dart:async';
import 'dart:js_interop';
import 'dart:ui' show Size;

import 'src/impl/key_forwarding.dart';
import 'src/impl/utils/resize_reports.dart';

@JS('window.equoCommPort')
external JSNumber? get _equoCommPort;

@JS('window.evolve.widgetId')
external JSNumber? get _widgetId;

@JS('window.evolve.widgetName')
external JSString? get _widgetName;

@JS('window.evolve.theme')
external JSString? get _theme;

@JS('window.evolve.enableTestSemantics')
external JSBoolean? get _enableTestSemantics;

@JS('window.evolve.confirmClose')
external JSBoolean? get _confirmClose;

/// The page's `window.evolve`, absent from a page the application's server did not write (a tool run
/// under `flutter run`).
@JS('window.evolve')
external _EvolvePage? get _evolvePage;

extension type _EvolvePage(JSObject _) implements JSObject {
  external JSString? get deferredFontManifest;
}

@JS('window.name')
external JSString? get _windowName;

@JS('window.innerWidth')
external JSNumber? get _innerWidth;

@JS('window.innerHeight')
external JSNumber? get _innerHeight;

@JS('window.navigator.maxTouchPoints')
external JSNumber? get _maxTouchPoints;

@JS('window.addEventListener')
external void _addWindowEventListener(JSString type, JSFunction listener);

@JS('window.addEventListener')
external void _addWindowEventListenerCapture(
    JSString type, JSFunction listener, JSBoolean useCapture);

@JS('window.requestAnimationFrame')
external JSNumber _requestAnimationFrame(JSFunction callback);

/// Minimal view of a DOM ErrorEvent: what tells a renderer crash from any other uncaught error.
extension type _ErrorEvent(JSObject _) implements JSObject {
  external String? get message;
  external String? get filename;
  external _JsError? get error;
}

extension type _JsError(JSObject _) implements JSObject {
  external String? get stack;
}

@JS('window.location.reload')
external void _reloadPage();

@JS('window.sessionStorage.getItem')
external JSString? _sessionGet(JSString key);

@JS('window.sessionStorage.setItem')
external void _sessionSet(JSString key, JSString value);

/// Minimal view of a DOM KeyboardEvent — just what shortcut suppression needs.
extension type _KeyboardEvent(JSObject _) implements JSObject {
  external String get key;
  external bool get metaKey;
  external bool get ctrlKey;
  external void preventDefault();
}

extension type _BeforeUnloadEvent(JSObject _) implements JSObject {
  external void preventDefault();
  external set returnValue(String value);
}

// --dart-define fallbacks for a `flutter run` dev launch (Phase 2 web introspection path): when the
// app is served by `flutter run` instead of WebFlutterServer, there is no runtime placeholder
// injection of window.equoCommPort / window.evolve.*, so these values arrive via
// --dart-define=equo.comm_port / equo.widget_id / equo.widget_name instead. See
// docs/design/flutter-dtd-introspection.md (Phase 2). 0 / "" mean "not provided".
const int _envCommPort = int.fromEnvironment("equo.comm_port", defaultValue: 0);
const int _envWidgetId = int.fromEnvironment("equo.widget_id", defaultValue: 0);
const String _envWidgetName = String.fromEnvironment("equo.widget_name", defaultValue: "");

int? getPort(List<String> _) {
  print("Using web port: $_equoCommPort (env fallback: $_envCommPort)");
  final injected = _equoCommPort?.toDartInt;
  if (injected != null && injected != 0) return injected;
  return _envCommPort != 0 ? _envCommPort : null;
}

int? getWidgetId(List<String> _) {
  final params = Uri.base.queryParameters;
  final value = params['widgetId'];
  if (value != null) return int.tryParse(value);
  final injected = _widgetId?.toDartInt;
  if (injected != null && injected != 0) return injected;
  return _envWidgetId != 0 ? _envWidgetId : null;
}

String? getWidgetName(List<String> _) {
  final params = Uri.base.queryParameters;
  final q = params['widgetName'];
  if (q != null) return q;
  final injected = _widgetName?.toDart;
  if (injected != null && injected.isNotEmpty) return injected;
  return _envWidgetName.isNotEmpty ? _envWidgetName : null;
}

String? getTheme(List<String> args) {
  final params = Uri.base.queryParameters;
  return params['theme'] ?? _theme?.toDart;
}

int? getBackgroundColor(List<String> args) {
  return null;
}

bool getEnableTestSemantics(List<String> args) {
  final params = Uri.base.queryParameters;
  return params['enableTestSemantics'] == 'true' ||
      (_enableTestSemantics?.toDart ?? false);
}

/// Whether to trace how keys are routed while a pop-up menu is up (`MenuKeyTrace`).
bool getTraceMenuKeys(List<String> args) => Uri.base.queryParameters['traceMenuKeys'] == 'true';

int? getParentBackgroundColor(List<String> args) {
  return null;
}

bool getUiThreadOwn(List<String> args) => false;

/// The browser engine asks for the semantics tree only once its accessibility is turned on.
bool getFollowPlatformSemantics(List<String> args) => true;

/// The font families flutter_bootstrap.js kept from the engine's start, for DeferredFonts.
String? getDeferredFontManifest() => _evolvePage?.deferredFontManifest?.toDart;

/// Whether this document is running inside an SWT Browser widget's own
/// `<iframe>`. The Browser widget stamps its iframe's browsing-context name as
/// `equo-browser-<id>` (see browser_frame_params_web.dart), and that name
/// persists on `window.name` for whatever document loads in the frame. If the
/// app itself ends up loaded there — because the iframe's `src` resolved back to
/// the app origin (an empty `src` resolves to the parent document URL, and the
/// server's SPA fallback then serves index.html) — booting would paint a second
/// copy of the whole app inside the Browser widget. A legitimate host embed
/// (chromium/remote) does not use this frame name, so it is unaffected.
bool isSelfEmbeddedBrowserWidget() {
  final n = _windowName?.toDart;
  return n != null && n.startsWith('equo-browser-');
}

/// Whether the host has a touch-aware pointer device attached, which is what
/// `Display.getTouchEnabled` answers. `navigator.maxTouchPoints` is the browser's own count of
/// simultaneous touch points the hardware supports, and 0 on a machine with none.
bool isTouchDeviceAttached() => (_maxTouchPoints?.toDartInt ?? 0) > 0;

Size? getViewportSize() {
  final width = _innerWidth?.toDartDouble;
  final height = _innerHeight?.toDartDouble;
  if (width == null || height == null || width <= 0 || height <= 0) {
    return null;
  }
  return Size(width, height);
}

void observeViewportChanges(void Function() onChange) {
  final reports = ResizeReports.pacedByFrames(onChange);

  _addWindowEventListener('resize'.toJS, reports.changed.toJS);

  _requestAnimationFrame(
    (JSNumber _) {
      onChange();
    }.toJS,
  );
}

/// Fires [onClose] when the browser tab/window is being torn down, so Java can run the SWT shell
/// close — mirroring the desktop-native window-close path. `pagehide` is the teardown itself (tab
/// close, navigation, bfcache), which a `beforeunload` the user cancelled never reaches; a socket
/// drop is deliberately NOT used as the signal, since a dropped socket may just be a transient
/// disconnect that reconnects.
///
/// NOTE: this fires for a *refresh* too — the browser exposes no way to tell a reload from a real
/// close at unload time. Disambiguation is deferred to Java: the teardown is sent on `WinUnload`
/// (see main.dart), which Java closes only after a grace period, cancelling it if the reloaded page
/// reconnects and re-sends ClientReady. So a refresh keeps the shells alive; a real close ends them.
void observeWindowClose(void Function() onClose) {
  _addWindowEventListener('pagehide'.toJS, (() { onClose(); }).toJS);
}

/// Whether the page asks the browser to confirm leaving it (`WebFlutterServer.Builder.confirmClose`).
bool getConfirmClose() => _confirmClose?.toDart ?? false;

/// Has the browser ask the user to confirm a tab close or a reload, as a page with unsaved work
/// does. Once the page is left, the application's own close questions have no client to answer
/// them, so Java ends the session instead of waiting on them.
void confirmLeavingPage() {
  _addWindowEventListener(
    'beforeunload'.toJS,
    ((_BeforeUnloadEvent event) {
      event.preventDefault();
      event.returnValue = '';
    }).toJS,
  );
}

/// Stops the browser from acting on a small set of reserved shortcuts (Ctrl/Cmd + S, P, O) so they
/// reach the app instead — e.g. Cmd+S otherwise opens the browser's "Save page" dialog. Also stops
/// the browser's own Tab-key DOM focus traversal while [canvasEditorFocused]. Runs in the
/// capture phase and only calls preventDefault; it never stops propagation, so Flutter still
/// receives the key. The editing shortcuts (Ctrl/Cmd + C/V/X/A/Z) are left alone.
void suppressBrowserShortcuts() {
  const reserved = {'s', 'p', 'o'};
  _addWindowEventListenerCapture(
    'keydown'.toJS,
    ((_KeyboardEvent event) {
      if (event.key == 'Tab' && canvasEditorFocused) {
        event.preventDefault();
        return;
      }
      if (!(event.metaKey || event.ctrlKey)) return;
      if (reserved.contains(event.key.toLowerCase())) {
        event.preventDefault();
      }
    }).toJS,
    true.toJS,
  );
}

/// Reloads the page when the renderer's own wasm traps. A trapped Skwasm or CanvasKit draws and
/// reads back nothing from then on, so the page is dead; a reload reconnects as a refresh does, and
/// Java re-sends the whole Display. At most twice a minute, so a renderer that traps on every boot
/// does not reload forever.
void reloadOnRendererCrash() {
  const key = 'evolve.rendererReloads';
  _addWindowEventListener(
    'error'.toJS,
    ((_ErrorEvent event) {
      final source = event.filename ?? '';
      final fromRenderer = source.contains('skwasm') || source.contains('canvaskit');
      if (!fromRenderer || !(event.message ?? '').contains('RuntimeError')) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      String? stored;
      try {
        stored = _sessionGet(key.toJS)?.toDart;
      } catch (_) {}
      final recent = (stored ?? '')
          .split(',')
          .map(int.tryParse)
          .whereType<int>()
          .where((t) => now - t < 60000)
          .toList();
      if (recent.length >= 2) return;
      try {
        _sessionSet(key.toJS, [...recent, now].join(',').toJS);
      } catch (_) {
        // Without storage there is no bound on the reloads, so none happens.
        return;
      }
      print('[Renderer] trapped ($source): reloading the page\n${event.error?.stack ?? ''}');
      _reloadPage();
    }).toJS,
  );
}

void close() {
  //if (listener != null) {
  //  windowManager.removeListener(listener!);
  //}
  //windowManager.close();
}

//class ShellListener extends WindowListener {
//  @override
//  void onWindowClose() {
//    print("onWindowClose");
//    EquoCommService.send("close");
//  }
//}
