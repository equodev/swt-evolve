import 'dart:async';
import 'dart:ui' show FlutterView, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// On the desktop the client is one engine, and every OS window is a view of it: the Display's own
/// window and each shell Java gives a window of its own (see `WindowPolicy`).
///
/// The runner opens a shell's window as a view of the running engine and tells this client which
/// widget that view draws (`opened`), and when it goes (`closed`). A runner that cannot add views
/// gives each window an engine of its own instead, and says so by not answering [ask].
///
/// One channel serves every desktop runner the same way, and the web has none: [ask] returns at once
/// there. So it needs no stub/web pair, as `EquoWindow` does.
class WindowViews extends ChangeNotifier {
  WindowViews._();

  static final WindowViews instance = WindowViews._();

  /// The runner's side of the registry, on the one engine's messenger.
  static const MethodChannel channel = MethodChannel('dev.equo.swt/views');

  /// The view of the application's own window, as the runner named it; null where each window has
  /// an engine of its own.
  int? get primaryViewId => _primaryViewId;
  int? _primaryViewId;

  /// Whether this client draws every window, each in a view of its engine.
  bool get multiView => _primaryViewId != null;

  final Map<int, WindowView> _windows = <int, WindowView>{};

  /// The windows the runner opened as views, besides the application's own, in the order they opened.
  List<WindowView> get windows => List<WindowView>.unmodifiable(_windows.values);

  /// Asks the runner whether every window is a view of this engine, and which view is the
  /// application's own window's. The runner says it rather than the views: the macOS engine keeps
  /// an empty implicit view beside the windows' own once it takes several.
  ///
  /// The engine's id goes with it, because that is how the Windows runner finds the engine it adds
  /// views to (`FlutterDesktopEngineForId`).
  Future<void> ask() async {
    if (kIsWeb) return;
    channel.setMethodCallHandler(_onCall);
    try {
      final answer = await channel.invokeMethod<Object?>(
          'multiView', <String, Object?>{'engineId': PlatformDispatcher.instance.engineId});
      if (answer is! Map) return;
      final primary = answer['primary'];
      if (primary is! int) return;
      _primaryViewId = primary;
      for (final window in (answer['windows'] as List?) ?? const []) {
        _open(window);
      }
    } on MissingPluginException {
      // A runner with an engine per window.
    } on PlatformException {
      // The same.
    }
  }

  Future<Object?> _onCall(MethodCall call) async {
    switch (call.method) {
      case 'opened':
        _open(call.arguments);
      case 'closed':
        final viewId = (call.arguments as Map?)?['viewId'];
        if (viewId is int && _windows.remove(viewId) != null) {
          notifyListeners();
          // The answer tells the runner it may destroy the view: the engine is done with it once
          // two frames without it are out, since rasterizing runs at most one frame behind.
          await SchedulerBinding.instance.endOfFrame;
          await SchedulerBinding.instance.endOfFrame;
        }
    }
    return null;
  }

  void _open(Object? arguments) {
    if (arguments is! Map) return;
    final viewId = arguments['viewId'];
    final widgetName = arguments['widgetName'];
    final widgetId = arguments['widgetId'];
    final channelName = arguments['channel'];
    if (viewId is! int || widgetName is! String || widgetId is! int || channelName is! String) return;
    _windows[viewId] = WindowView(
        viewId: viewId, widgetName: widgetName, widgetId: widgetId, channel: channelName);
    notifyListeners();
  }

  /// The application's own window's view, once the engine has it.
  FlutterView? get primaryView {
    final id = _primaryViewId;
    return id == null ? null : PlatformDispatcher.instance.view(id: id);
  }

  /// Completes once the engine has the application's own window's view: the runner can start the
  /// engine before that view is added, so the app's first frame can come before there is anywhere
  /// to draw it.
  Future<FlutterView> primaryViewAppeared() {
    final present = primaryView;
    if (present != null) return Future.value(present);
    final appeared = Completer<FlutterView>();
    late final _MetricsObserver observer;
    observer = _MetricsObserver(() {
      final now = primaryView;
      if (now == null || appeared.isCompleted) return;
      WidgetsBinding.instance.removeObserver(observer);
      appeared.complete(now);
    });
    WidgetsBinding.instance.addObserver(observer);
    return appeared.future;
  }

  /// The view of the application's own window: the one the runner named on one engine, otherwise
  /// the engine's first. Read from [dispatcher], the binding's where there is one.
  static FlutterView? appView([PlatformDispatcher? dispatcher]) {
    dispatcher ??= PlatformDispatcher.instance;
    final primary = instance._primaryViewId;
    if (primary != null) return dispatcher.view(id: primary);
    final views = dispatcher.views;
    return views.isEmpty ? null : views.first;
  }

  @visibleForTesting
  void resetForTesting() {
    _primaryViewId = null;
    _windows.clear();
  }
}

/// A window the runner opened as a view of the one engine, and the widget it draws.
@immutable
class WindowView {
  const WindowView(
      {required this.viewId, required this.widgetName, required this.widgetId, required this.channel});

  final int viewId;

  /// What the window is rooted at, as Java opened it: `Shell`.
  final String widgetName;
  final int widgetId;

  /// The runner's channel for this window's controls (`dev.equo.swt/window` for an engine of its own).
  final String channel;
}

/// A view added or taken away is a change of the engine's metrics.
class _MetricsObserver with WidgetsBindingObserver {
  _MetricsObserver(this._changed);

  final VoidCallback _changed;

  @override
  void didChangeMetrics() => _changed();
}
