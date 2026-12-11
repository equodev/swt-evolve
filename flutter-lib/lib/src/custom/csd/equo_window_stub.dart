import 'package:flutter/services.dart';

/// Desktop-native implementation of the Equo CSD window API.
///
/// On the web the host injects `window.equo.*` (see [equo_window_web.dart]); the
/// desktop-native embedder has no such host, so the equivalent operations are exposed
/// over a Flutter platform channel (`dev.equo.swt/window`) implemented by the native
/// runner (`flutter_bridge.swift` / `.cpp` / `.cc`). This is the desktop analogue of the
/// browser CSD API — it drives the same frameless top-level window the whole Display fills.
class EquoWindow {
  EquoWindow._();

  /// The application's own window's channel. A shell's window of its own has one of its own,
  /// named by the runner, which every call below takes as [channel].
  static const String channelName = 'dev.equo.swt/window';

  static MethodChannel _channelFor(String? channel) =>
      MethodChannel(channel ?? channelName);

  /// The native embedder always registers the channel for the Display window, so the
  /// desktop CSD path is available whenever this implementation is compiled in.
  static bool get available => true;

  /// Fire-and-forget: window controls must never throw into the gesture that triggered
  /// them (e.g. a channel not yet wired on the very first frame, or a non-Display client).
  static void _invoke(String method, String? channel, [Map<String, Object?>? args]) {
    _channelFor(channel).invokeMethod<void>(method, args).catchError((Object _) {});
  }

  static void minimize({String? channel}) => _invoke('minimize', channel);
  static void maximize({String? channel}) => _invoke('maximize', channel);
  static void restore({String? channel}) => _invoke('restore', channel);
  static void close({String? channel}) => _invoke('close', channel);

  /// Begins an OS-native window move. Coordinates are accepted for API parity with the web
  /// side; the native window manager drives the drag from the current pointer/event.
  static void beginMove(double screenX, double screenY, {String? channel}) =>
      _invoke('beginMove', channel);

  /// Begins an OS-native window resize from [edge] (one of TOP_LEFT, TOP, TOP_RIGHT, RIGHT,
  /// BOTTOM_RIGHT, BOTTOM, BOTTOM_LEFT, LEFT). No-op on platforms whose native frame still
  /// owns the resize edges (macOS).
  static void beginResize(double screenX, double screenY, String edge, {String? channel}) =>
      _invoke('beginResize', channel, {'edge': edge});

  // Geometry getters exist for the web "bounds" maximize strategy; desktop uses the
  // "direct" strategy (the native window maximizes itself), so these stay 0.
  static double get screenOriginX => 0;
  static double get screenOriginY => 0;
  static double get viewportWidth => 0;
  static double get viewportHeight => 0;
  static double get screenAvailLeft => 0;
  static double get screenAvailTop => 0;
  static double get screenAvailWidth => 0;
  static double get screenAvailHeight => 0;

  /// Wires window focus changes so the macOS controls grey out when inactive, and full-screen
  /// changes the window made on its own. The native embedder pushes `active(bool)` and
  /// `fullScreen(bool)` calls over the same channel.
  static void installWindowStateListeners(
    void Function(bool active) onActive, {
    void Function(bool fullScreen)? onFullScreen,
    String? channel,
  }) {
    _channelFor(channel).setMethodCallHandler((call) async {
      if (call.method == 'active') {
        onActive(call.arguments == true);
      } else if (call.method == 'fullScreen') {
        onFullScreen?.call(call.arguments == true);
      }
      return null;
    });
  }

  /// Stops what [installWindowStateListeners] started on [channel].
  static void removeWindowStateListeners({String? channel}) =>
      _channelFor(channel).setMethodCallHandler(null);
}
