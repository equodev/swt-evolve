import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../comm/comm.dart';
import '../../gen/rectangle.dart';
import '../../impl/widget_config.dart';
import 'equo_window.dart';
import '../../gen/widgets.dart' show WireChannel, WireType;

/// The state of one window the client draws its title bar for, and the channel that drives it.
///
/// A client draws one window on the web. On the desktop it draws every window: the Display's own
/// and each shell Java gives a window of its own, each a view of the one engine. A window's
/// controls and strip read their window through [CsdWindow.of].
class CsdWindow {
  CsdWindow({this.channel, this.widgetId});

  /// The application's own window: the Display's, and the only one off the desktop.
  static final CsdWindow primary = CsdWindow();

  /// The window [context] is drawn in, the application's own when it is in no other.
  static CsdWindow of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CsdWindowScope>()?.window ?? primary;

  /// The runner's channel for this window, or null for the application's own window's.
  final String? channel;

  /// The id of the widget this window is rooted at, which window-control commands are addressed
  /// to (`Display/$id/...`): the Display's for the application's own window, a Shell's for one of
  /// its own. Null until known, in which case the direct `window.equo.*` API is used.
  int? widgetId;

  /// Shared maximize/restore state, so the window controls, the title-bar double-click and the
  /// resize layer all agree on whether the window is maximized. The host owns the real state.
  final ValueNotifier<bool> maximized = ValueNotifier<bool>(false);

  /// Whether the window is in full screen, where [maximized] stands for it rather than for a
  /// maximized window. A window in full screen shows no window controls, as a native one shows none.
  final ValueNotifier<bool> fullScreen = ValueNotifier<bool>(false);

  /// Whether the window is the active one. The macOS controls grey out when it is not.
  final ValueNotifier<bool> active = ValueNotifier<bool>(true);

  /// The title the overlay strip shows. The Display pushes the main shell's text into the
  /// application's own window's; a shell's own window keeps the native title.
  final ValueNotifier<String> title = ValueNotifier<String>('');

  /// The window's bounds captured just before maximizing, so restore returns there.
  VRectangle? preMaximizeBounds;

  /// Starts following the window: its focus and full screen as the runner reports them, and the
  /// full-screen state Java holds for its [widgetId].
  void attach() {
    EquoWindow.installWindowStateListeners(
      (isActive) => active.value = isActive,
      onFullScreen: (isFullScreen) => csdReportWindowFullScreen(isFullScreen, this),
      channel: channel,
    );
    if (widgetId case final id?) csdListenFullScreenState(id, this);
  }

  /// Stops what [attach] started.
  void detach() {
    EquoWindow.removeWindowStateListeners(channel: channel);
    if (widgetId case final id?) {
      EquoCommService.remove(WireType.display, id, WireChannel.winFullScreenState);
    }
  }

  void dispose() {
    maximized.dispose();
    fullScreen.dispose();
    active.dispose();
    title.dispose();
  }
}

/// Makes [window] the one its subtree's window controls act on.
class CsdWindowScope extends InheritedWidget {
  const CsdWindowScope({super.key, required this.window, required super.child});

  final CsdWindow window;

  @override
  bool updateShouldNotify(CsdWindowScope oldWidget) => window != oldWidget.window;
}

/// The application's own window's [CsdWindow.maximized].
ValueNotifier<bool> get csdMaximized => CsdWindow.primary.maximized;

/// The application's own window's [CsdWindow.widgetId], set from main() when this client renders
/// the Display.
int? get csdMainWindowId => CsdWindow.primary.widgetId;
set csdMainWindowId(int? id) => CsdWindow.primary.widgetId = id;

/// The window title (main shell text), pushed from Java on `Display/$id/WinTitle`. Shown in
/// the overlay title strip of the application's own window.
ValueNotifier<String> get csdWindowTitle => CsdWindow.primary.title;

/// The id of the Shell drawn as the window's main shell, or null while there is none. Only that
/// Shell's own strip can stand in for the main toolbar as the home of the window controls.
final ValueNotifier<int?> csdMainShellId = ValueNotifier<int?>(null);

/// The application's own window's [CsdWindow.active].
ValueNotifier<bool> get csdWindowActive => CsdWindow.primary.active;

/// The application's own window's [CsdWindow.fullScreen].
ValueNotifier<bool> get csdFullScreen => CsdWindow.primary.fullScreen;

/// Minimize: `window.equo.minimize()` works on all hosts, so use it directly.
void csdMinimize([CsdWindow? window]) => EquoWindow.minimize(channel: window?.channel);

/// Full screen: the window takes a Space of its own and the Dock hides, which is what the macOS
/// green traffic light does to a native window. Java applies it to the window's Shell
/// (`Shell.setFullScreen`), so SWT's own full-screen state follows the window.
void csdSetFullScreen(bool fullScreen, [CsdWindow? window]) {
  final w = window ?? CsdWindow.primary;
  w.maximized.value = fullScreen;
  w.fullScreen.value = fullScreen;
  final id = w.widgetId;
  if (id == null) return;
  EquoCommService.sendTo(
    WireType.display,
    id,
    fullScreen ? WireChannel.winFullScreen : WireChannel.winExitFullScreen,
  );
}

/// The host window entered or left full screen on its own (the OS, accessibility tools). Java
/// updates the window's Shell and answers with [csdApplyFullScreenState].
void csdReportWindowFullScreen(bool fullScreen, [CsdWindow? window]) {
  final id = (window ?? CsdWindow.primary).widgetId;
  if (id == null) return;
  EquoCommService.sendTo(
    WireType.display,
    id,
    fullScreen ? WireChannel.winDidEnterFullScreen : WireChannel.winDidExitFullScreen,
  );
}

/// The Shell's full-screen state as Java holds it, whatever changed it, so the controls show
/// what the window really is.
void csdApplyFullScreenState(bool fullScreen, [CsdWindow? window]) {
  final w = window ?? CsdWindow.primary;
  if (fullScreen == w.fullScreen.value && w.maximized.value == fullScreen) return;
  w.fullScreen.value = fullScreen;
  w.maximized.value = fullScreen;
}

/// Listens for [csdApplyFullScreenState] updates addressed to the window [id].
void csdListenFullScreenState(int id, [CsdWindow? window]) {
  EquoCommService.on(WireType.display, id, WireChannel.winFullScreenState, (dynamic args) {
    if (args is Map && args['fullScreen'] is bool) {
      csdApplyFullScreenState(args['fullScreen'] as bool, window);
    }
  });
}

/// Maximize/restore. Routed through the SWT bridge (`Display/$id/WinMaximize|WinRestore`)
/// because `window.equo.maximize()` deadlocks the mac message pump. We compute the target
/// bounds here (the Dart side has the real screen + window geometry; the Java DartDisplay's
/// monitor is zero-sized) and Java just applies them via setWindowBounds. Falls back to the
/// direct API when the window's id is unknown.
void csdSetMaximized(bool maximize, [CsdWindow? window]) {
  final w = window ?? CsdWindow.primary;
  if (!maximize && w.fullScreen.value) {
    csdSetFullScreen(false, w);
    return;
  }
  w.maximized.value = maximize;
  final id = w.widgetId;
  final mode = getConfigFlags().csd_maximize ?? 'direct';

  // "direct": call window.equo.maximize()/restore() straight from Dart, like the plain-HTML
  // CSD snippet. Deferred out of the current gesture (mimics the snippet's eq(...) wrapper).
  // Note: the native zoom broke Flutter-web input on mac; "bounds" (default) avoids it.
  if (id == null || mode == 'direct') {
    Future<void>.delayed(Duration.zero, () {
      if (maximize) {
        EquoWindow.maximize(channel: w.channel);
      } else {
        EquoWindow.restore(channel: w.channel);
      }
    });
    return;
  }

  // bounds / native / fullscreen: the SWT bridge applies it (rect used only for "bounds").
  if (maximize) {
    w.preMaximizeBounds = VRectangle()
      ..x = EquoWindow.screenOriginX.round()
      ..y = EquoWindow.screenOriginY.round()
      ..width = EquoWindow.viewportWidth.round()
      ..height = EquoWindow.viewportHeight.round();
    final target = VRectangle()
      ..x = EquoWindow.screenAvailLeft.round()
      ..y = EquoWindow.screenAvailTop.round()
      ..width = EquoWindow.screenAvailWidth.round()
      ..height = EquoWindow.screenAvailHeight.round();
    EquoCommService.sendTo(WireType.display, id, WireChannel.winMaximize, target);
  } else {
    final restore =
        w.preMaximizeBounds ??
        (VRectangle()
          ..x = 100
          ..y = 100
          ..width = 1100
          ..height = 800);
    EquoCommService.sendTo(WireType.display, id, WireChannel.winRestore, restore);
  }
}

/// Toggles between maximized and restored.
void csdToggleMaximize([CsdWindow? window]) =>
    csdSetMaximized(!(window ?? CsdWindow.primary).maximized.value, window);

/// Close. On desktop the native embedder owns the top-level window, so close it directly
/// (the runner vetoes that and reports a close *request*, so SWT runs Shell.close() and a
/// listener can still refuse — the same path as the OS window-manager close). On the web it is
/// routed through the SWT bridge
/// (`Display/$id/WinClose` → existing shell teardown) because `window.equo.close()` freezes
/// the mac window; falls back to the direct API when the main window id is unknown.
void csdClose([CsdWindow? window]) {
  final w = window ?? CsdWindow.primary;
  if (!kIsWeb) {
    EquoWindow.close(channel: w.channel);
    return;
  }
  final id = w.widgetId;
  if (id != null) {
    EquoCommService.sendTo(WireType.display, id, WireChannel.winClose);
  } else {
    EquoWindow.close(channel: w.channel);
  }
}
