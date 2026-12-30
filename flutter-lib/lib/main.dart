import 'src/impl/utils/translucent_chrome.dart';
import 'src/impl/utils/theme_mode_override.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'src/impl/widget_ops.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/widget.dart';
import 'package:swtflutter/src/custom/toolbar_composite.dart';
import 'package:swtflutter/src/custom/main_composite.dart';
import 'package:swtflutter/src/custom/theme_transition.dart';
import 'package:swtflutter/src/custom/ewt_evolve.dart';
import 'package:swtflutter/src/custom/swing_island_evolve.dart';
import 'package:swtflutter/src/custom/csd/csd_scaffold.dart';
import 'package:swtflutter/src/custom/csd/csd_state.dart';
import 'package:swtflutter/src/custom/csd/equo_window.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/theme/theme_extensions/color_scheme_extension.dart';
import 'src/styles.dart';
import 'src/theme/named_theme.dart';
import 'src/theme/theme_extensions/composite_theme_extension.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'native_platform.dart' if (dart.library.js_interop) 'web_platform.dart';
import 'src/impl/window_commands_native.dart'
    if (dart.library.js_interop) 'src/impl/window_commands_web.dart';

import 'src/comm/comm.dart';
import 'src/comm/v_registry.dart';
import 'src/gen/display.dart';
import 'src/gen/widgets.dart' as gen;
import 'src/impl/client_ready.dart';
import 'src/impl/menu_key_trace.dart';
import 'src/impl/display_evolve.dart';
import 'src/impl/focus_requests.dart';
import 'src/impl/window_views.dart';
import 'src/impl/utils/perf_inspect.dart';
import 'src/impl/utils/browser_park.dart';
import 'fontSize.dart' as font_size;
import 'imageSize.dart' as image_size;
import 'widgetSize.dart' as widget_size;
import 'test_harness.dart' as test_harness;
import 'semantics_ghost_guard_stub.dart'
    if (dart.library.js_interop) 'semantics_ghost_guard_web.dart';
import 'pointer_capture_stub.dart'
    if (dart.library.js_interop) 'pointer_capture_web.dart';
import 'src/gen/gc.dart';
import 'src/gen/image.dart' show forgetImage;
import 'src/impl/gcdrawer_evolve.dart';
import 'src/impl/utils/deferred_fonts.dart';
import 'src/impl/utils/test_anchors.dart';
import 'src/impl/utils/bundled_assets.dart';
import 'src/impl/utils/image_utils.dart';
import 'src/impl/control_evolve.dart' show ControlImpl;
import 'src/impl/utils/press_replay.dart';
import 'src/impl/utils/raw_pointer.dart';
import 'src/impl/utils/key_delivery_order.dart';
import 'src/impl/utils/evolve_binding.dart';
import 'src/impl/utils/swt_zoom_scale.dart';
import 'src/comm/widget_key.dart' show WidgetKey;
import 'src/impl/utils/traversal_veto_scope.dart';
import 'src/impl/system_appearance.dart' show systemThemeMode;
import 'src/testing/boot_trace.dart';

/// Clients an app built on this one adds, by the widget name Java opens them with. Each answers
/// in place of a window, as the size bridges do, and is reported ready once it is listening.
final Map<String, void Function(String bridge, int id)> clientBridges = {};

Completer<void>? _swtEvolvePropertiesCompleter;
bool _swtEvolvePropertiesListenerRegistered = false;

void main(List<String> args) async {
  BootTrace.mark('main');
  int? port = getPort(args);
  if (port != null) {
    print("Using port $port");
    EquoCommService.setPort(port);
  }

  // Dormant test-support channel (no-op in production; see test_harness.dart).
  test_harness.registerTestQueryChannel();
  registerPerfInspector();
  // Every client holds widgets, whatever it was opened to show, so every client takes their changes.
  EquoCommService.onBytesAt(gen.WireChannel.swtEvolveWire, VRegistry.instance.applyWire);
  registerWidgetOps();

  int? widgetId = getWidgetId(args);
  String? widgetName = getWidgetName(args);
  if (widgetId == null || widgetName == null || widgetName.isEmpty) {
    return;
  }

  // Self-embed guard (web): refuse to boot when this document is running inside
  // an SWT Browser widget's own <iframe>. That happens when the iframe's src
  // resolved back to the app origin (empty src -> parent URL, then the server's
  // SPA fallback serves index.html), which would otherwise start a second full
  // copy of the app *inside* the Browser widget. A legitimate host embed is not
  // named `equo-browser-*`, so it is unaffected. See isSelfEmbeddedBrowserWidget.
  if (isSelfEmbeddedBrowserWidget()) {
    print("Refusing to boot: running inside an SWT Browser widget iframe");
    return;
  }

  final bindingStart = BootTrace.nowMicros();
  EvolveWidgetsBinding.ensureInitialized(followPlatformSemantics: getFollowPlatformSemantics(args));
  BootTrace.step('binding.ensureInitialized', bindingStart);
  unawaited(KeyDeliveryOrder.install(uiThreadOwn: getUiThreadOwn(args)));
  listenRawPointerMoves(ControlImpl.rawMove);
  PressReplay.ensureInstalled();
  BootTrace.recordFirstFrames(4);
  DeferredFonts.configure(getDeferredFontManifest());
  final assetsStart = BootTrace.nowMicros();
  final bundledAssets = BundledAssets.resolve();
  // Registered before the first await: Java hands a client what it sent before the comm connected
  // (setPort) as soon as it connects, possibly while the fonts load, and a frame nothing listens to is
  // replayed in order on its own channel only, so an Image GC's drawer has to exist first.
  // Every topology, not just under a Display: the Image channels are keyed by remoteRef rather than
  // by widget, and an off-screen engine never reaches the Display branch below.
  _registerImageReleaseListener();
  registerImageRestoreListener();
  registerImagePixelsListener();
  // Display-scoped: GC/create is one channel for the whole session, so a detached window listening
  // too would draw every GC a second time.
  if (widgetName == "Display") _registerGcCreateListener();
  await bundledAssets;
  BootTrace.step('bundledAssets', assetsStart);
  // This client is a window in its own right: the Display's window, or a shell Java put in a
  // window of its own (see WindowPolicy). Both get the window chrome, the window-state listeners
  // and the viewport handshake. Every other client — the size bridges, a child browser view — is
  // a view inside someone else's window and gets none of it.
  final bool isWindowRoot = widgetName == "Display" || widgetName == "Shell";
  // The window registers a deferred font when its text first asks for it. Every other client
  // measures or draws text once, so it has them all in first.
  if (!isWindowRoot) {
    final fontsStart = BootTrace.nowMicros();
    await DeferredFonts.all();
    BootTrace.step('deferredFonts', fontsStart);
  }
  // Keep browser-reserved shortcuts (Cmd/Ctrl+S/P/O) from triggering the browser's own action (e.g.
  // the Save-page dialog) so they reach the app; no-op off the web. See suppressBrowserShortcuts.
  suppressBrowserShortcuts();
  reloadOnRendererCrash();
  // Registers every tagged widget so a test can locate it from the render tree
  // (window.evolveTest.locate/nodes, see TestAnchors). Off by default: production does not pay for
  // the registry. A pure runtime toggle: the embedding app sets
  // -Ddev.equo.swt.web.enableTestSemantics=true on its own JVM and WebFlutterServer forwards it into
  // the served index.html as window.evolve.enableTestSemantics (read by getEnableTestSemantics).
  if (getEnableTestSemantics(args)) {
    TestAnchors.enabled = true;
  }
  startSemanticsGhostNodeGuard();
  startViewPointerCapture();
  if (getTraceMenuKeys(args)) MenuKeyTrace.enable();

  if (widgetName == "FontMeasureBridge") {
    font_size.measureRequest(widgetName, widgetId);
    sendClientReady(widgetName, widgetId);
    return;
  }
  else if (widgetName == "ImageSizeBridge") {
    image_size.measureRequest(widgetName, widgetId);
    sendClientReady(widgetName, widgetId);
    return;
  }
  else if (widgetName == "WidgetSizeBridge") {
    widget_size.measureRequest(widgetName, widgetId);
    sendClientReady(widgetName, widgetId, sendWindowSize: true);
    return;
  }
  else if (widgetName == "GCImageDrawer") {
    // Java channels use "GC/{id}/..." prefix, not "GCImageDrawer/{id}/..."
    final state = VGC()..swt = "GC"..id = widgetId!;
    GCDrawer.standalone(state);
    sendClientReady(widgetName, widgetId);
    return;
  }
  else if (clientBridges[widgetName] case final bridge?) {
    bridge(widgetName, widgetId);
    sendClientReady(widgetName, widgetId);
    return;
  }

  // The theme Java opened this window in; "system", or none, leaves it to this client's system.
  var theme = parseForcedThemeMode(getTheme(args)) ?? systemThemeMode;
  int? backgroundColor = getBackgroundColor(args);
  setCurrentTheme(theme == ThemeMode.dark);
  unawaited(initSwtEvolveProperties());
  FocusRequests.listen();

  if (isWindowRoot) {
    CsdWindow.primary
      ..widgetId = widgetId
      ..attach();
  }
  if (widgetName == "Display") {
    // Display-scoped, as GC/create is: one channel for the whole session, so a detached window
    // listening too would race this one to open every window.
    registerWindowCommands(widgetId);
    // Before the handshake: the view this window reports is the runner's own window's, which on one
    // engine is not the engine's first, and Java opens no other window until it has heard from it.
    await WindowViews.instance.ask();
    if (WindowViews.instance.multiView) await WindowViews.instance.primaryViewAppeared();
  }

  Widget contentWidget = createContentWidget(widgetName!, widgetId!);

  // The handshake is already under way. Java sends what it queued before the comm connected as soon
  // as it opens: the first frame, run after that, paints it instead of an empty window that a second
  // frame then has to replace. On the web the page opened the socket at navigation, so it is
  // normally open by now, with Java's first frames already in.
  final openStart = BootTrace.nowMicros();
  await EquoCommService.firstOpen;
  BootTrace.step('comm.firstOpen', openStart);

  final runAppStart = BootTrace.nowMicros();
  WidgetsBinding.instance.waitUntilFirstFrameRasterized
      .then((_) => BootTrace.mark('firstFrameRasterized'));
  final app = EvolveApp(
    contentWidget: contentWidget,
    theme: theme,
    backgroundColor: backgroundColor,
    isMainWindow: isWindowRoot,
    mayBeTranslucent: widgetName == "Display",
  );
  if (WindowViews.instance.multiView) {
    // Every window a view of this engine, the application's own included.
    runWidget(_DesktopWindows(
        primary: app, theme: theme, backgroundColor: backgroundColor));
  } else {
    runApp(app);
  }
  BootTrace.step('runApp', runAppStart);

  if (isWindowRoot) {
    _WindowMetricsReporter(widgetName, widgetId,
        () => WindowViews.appView(WidgetsBinding.instance.platformDispatcher));
  } else {
    sendClientReady(widgetName, widgetId);
  }
}

/// The windows of a desktop client that draws them all, each in its view of the one engine: the
/// application's own, and every shell the runner opened a window for (`WindowViews`).
///
/// Each shell window has its shell as the root, its own title bar state and channel ([CsdWindow])
/// and its own viewport handshake.
class _DesktopWindows extends StatefulWidget {
  const _DesktopWindows(
      {required this.primary, required this.theme, required this.backgroundColor});

  final Widget primary;
  final ThemeMode theme;
  final int? backgroundColor;

  @override
  State<_DesktopWindows> createState() => _DesktopWindowsState();
}

class _DesktopWindowsState extends State<_DesktopWindows> with WidgetsBindingObserver {
  final Map<int, _ShellWindow> _shown = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WindowViews.instance.addListener(_changed);
    _changed();
  }

  void _changed() {
    final open = {for (final w in WindowViews.instance.windows) w.viewId: w};
    for (final viewId in [..._shown.keys]) {
      if (!open.containsKey(viewId)) _shown.remove(viewId)!.dispose();
    }
    for (final window in open.values) {
      _shown.putIfAbsent(window.viewId, () => _ShellWindow(window));
    }
    if (mounted) setState(() {});
  }

  /// A view added or taken away is a change of the engine's metrics.
  @override
  void didChangeMetrics() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WindowViews.instance.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
    for (final window in _shown.values) {
      window.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dispatcher = PlatformDispatcher.instance;
    final primary = WindowViews.instance.primaryView;
    return ViewCollection(views: [
      if (primary != null) View(view: primary, child: widget.primary),
      for (final shown in _shown.values)
        if (dispatcher.view(id: shown.window.viewId) case final view?)
          View(
            key: ValueKey<int>(shown.window.viewId),
            view: view,
            child: CsdWindowScope(
              window: shown.csd,
              child: EvolveApp(
                // A new window is a new app: nothing of the last one's state carries over.
                key: ValueKey<int>(shown.window.widgetId),
                contentWidget: createContentWidget(shown.window.widgetName, shown.window.widgetId),
                theme: widget.theme,
                backgroundColor: widget.backgroundColor,
                isMainWindow: true,
              ),
            ),
          ),
    ]);
  }
}

/// One window of a shell drawn in a view of the one engine: its title bar state and the handshake
/// that slaves the shell to the window, as the Display's window has them.
class _ShellWindow {
  _ShellWindow(this.window) : csd = CsdWindow(channel: window.channel, widgetId: window.widgetId) {
    csd.attach();
    _reporter = _WindowMetricsReporter(window.widgetName, window.widgetId,
        () => WidgetsBinding.instance.platformDispatcher.view(id: window.viewId));
  }

  final WindowView window;
  final CsdWindow csd;
  late final _WindowMetricsReporter _reporter;

  void dispose() {
    _reporter.dispose();
    csd.detach();
    csd.dispose();
  }
}

// Keeps each standalone GCDrawer alive (it has no other strong reference) until its own
// gcDispose handler removes it.
final Map<int, GCDrawer> _activeGcDrawers = {};

// ByteData.getInt64 throws "Int64 accessor not supported by dart2js" on web, so the value is read
// as its two 32-bit halves and combined arithmetically: on web, bit operators work on 32 bits and
// `hi << 32` is 0. The high half is signed because the value can be negative: a GC id is a Java
// identity hash, which some JVMs give the full 32-bit range, sent sign-extended to 64 bits.
int _readInt64BE(ByteData v, int offset) =>
    v.getInt32(offset, Endian.big) * 0x100000000 + v.getUint32(offset + 4, Endian.big);

/// [_readInt64BE] of the 8 bytes at [at] in [d], read in place.
int _int64At(Uint8List d, int at) {
  final hi = ((d[at] << 24) | (d[at + 1] << 16) | (d[at + 2] << 8) | d[at + 3]).toSigned(32);
  final lo = d[at + 4] * 0x1000000 + ((d[at + 5] << 16) | (d[at + 6] << 8) | d[at + 7]);
  return hi * 0x100000000 + lo;
}

/// Listens for the drawers of Images' GCs. The first one has every deferred font registered and
/// waits for them, as do those after it until they are in: what a GC draws into an Image is laid
/// out once.
/// Waiting here holds the frames behind it too, so its state and ops still apply in order after it.
void _registerGcCreateListener() {
  var fontsIn = false;
  Future<void>? fonts;
  // Raw-bytes path: Java sends the gcId as 8 big-endian bytes.
  EquoCommService.onBytesAt(gen.WireChannel.gcCreate, (data, start, end) {
    final gcId = _int64At(data, start);
    void create() {
      final state = VGC()
        ..swt = "GC"
        ..id = gcId;
      _activeGcDrawers[gcId] = GCDrawer.standalone(
        state,
        onDisposed: () => _activeGcDrawers.remove(gcId),
      );
    }

    if (fontsIn) {
      create();
      return null;
    }
    fonts ??= DeferredFonts.all().whenComplete(() => fontsIn = true);
    return fonts!.then((_) => create(), onError: (Object _) => create());
  });
}

// The one path back to the pixels, for Image#getImageData() (see GCHelper#fetchRemotePixels).
// The answer always goes out, empty included: the caller is blocked on it until its timeout.
void registerImagePixelsListener() {
  Future<void> answer(int ref) async {
    final render = await ImageUtils.encodeRemoteImage(ref);
    EquoCommService.sendTo(gen.WireType.image, ref, gen.WireChannel.pixelsResult, render ?? Uint8List(0));
  }

  // The caller blocks on this with a timeout, so making it wait out a queue of unrelated frames is
  // what turns a read into a timeout — and an unanswered read is indistinguishable from a black
  // image. When the picture is already rendered, answer without queueing; the encode runs detached
  // so it does not hold the queue either.
  EquoCommService.onArrival(0, 0, gen.WireChannel.imageRequestPixels, (bytes) {
    final ref = _readInt64BE(ByteData.sublistView(bytes), 0);
    if (!ImageUtils.hasRemoteImage(ref)) return false;
    unawaited(answer(ref));
    return true;
  });

  // Not rendered yet: the render is a frame still in the queue, so this takes its turn, then waits
  // for the render without holding the queue the render may still be behind.
  EquoCommService.onBytes(0, 0, gen.WireChannel.imageRequestPixels, (bytes) {
    unawaited(answer(_readInt64BE(ByteData.sublistView(bytes), 0)));
  });
}

void _registerImageReleaseListener() {
  // Raw-bytes path: Java sends the remoteRef as 8 big-endian bytes when it disposes an Image
  // whose offscreen render was cached here (see GCImageDrawer.java / DartImage#destroy()).
  EquoCommService.onBytesAt(gen.WireChannel.imageReleaseRemoteRef, (data, start, end) {
    ImageUtils.releaseRemoteImage(_int64At(data, start));
  });
  EquoCommService.onBytesAt(gen.WireChannel.imageForget, (data, start, end) {
    forgetImage(_int64At(data, start));
  });
}

// A page that connected after a GC render was drawn on another is handed its pixels under the
// render's ref (see RenderCopies.java). The frames behind wait for the decode, so one that names the
// ref finds the render.
void registerImageRestoreListener() {
  EquoCommService.onBytesAt(gen.WireChannel.imageRestoreRender, (data, start, end) {
    return ImageUtils.restoreRemoteImage(_int64At(data, start), data.sublist(start + 8, end));
  });
}

void sendClientReady(String widgetName, int widgetId, {bool sendWindowSize = false}) {
  if (sendWindowSize) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _sendWindowSizedClientReady(widgetName, widgetId, null);
    });
  } else {
    EquoCommService.sendTo(WidgetKey.typeOf(widgetName), widgetId, gen.WireChannel.clientReady);
  }
}

/// The viewport handshake for a client that is a window of its own.
///
/// [widgetName] is what that window is rooted at — `Display` for the application's own window,
/// `Shell` for one Java detached into a window of its own — and every channel below is addressed
/// to it, because that is the widget whose geometry this window reports and whose teardown its
/// closing means.
class _WindowMetricsReporter {
  _WindowMetricsReporter(this.widgetName, this.widgetId, this.view) {
    _live.add(this);
    if (!_observing) {
      _observing = true;
      // Once for every window: the platform's viewport and reconnect hooks take one listener each.
      observeViewportChanges(() {
        for (final reporter in [..._live]) {
          reporter._sendCurrentSize();
        }
      });
      EquoCommService.onReconnect(() {
        for (final reporter in [..._live]) {
          reporter._resyncAfterReconnect();
        }
      });
    } else {
      // The hook above reported the windows there were when it was set; this one is new.
      _sendCurrentSize();
      WidgetsBinding.instance.addPostFrameCallback((_) => _sendCurrentSize());
    }
    if (widgetName == 'Display') {
      observeWindowClose(_sendWindowClose);
      if (getConfirmClose()) confirmLeavingPage();
    }
    // Config flags land after the first frame, so the first report is made before
    // csd_placement is known. Re-report when they arrive, or the inset above is missed.
    configFlagsVersion.addListener(_sendCurrentSize);
    // The area SWT lays out in is the view over the scale, so a new scale is a new area.
    appScaleNotifier.addListener(_sendCurrentSize);
  }

  /// The windows reporting now, the application's own and every shell's of its own.
  static final Set<_WindowMetricsReporter> _live = {};
  static bool _observing = false;

  final String widgetName;
  final int widgetId;

  /// The view this window is drawn in, null while the engine has none.
  final FlutterView? Function() view;
  bool _windowCloseSent = false;

  /// The window is gone: it reports nothing more.
  void dispose() {
    _live.remove(this);
    configFlagsVersion.removeListener(_sendCurrentSize);
    appScaleNotifier.removeListener(_sendCurrentSize);
  }

  // The comm socket dropped and came back (an idle timeout, sleep/resume, a network blip).
  // Everything Java pushed meanwhile went nowhere, so this client's tree is arbitrarily
  // stale: announce it as a fresh one. A ClientReady with isFirst makes Java re-broadcast the
  // properties and re-serialize the whole Display — the same resync a page refresh gets —
  // and cancels any tab-close it had deferred.
  void _resyncAfterReconnect() {
    _clientReady.restart(WidgetKey.typeOf(widgetName), widgetId);
    _sendWindowSizedClientReady(widgetName, widgetId, view());
  }

  // The window/tab is tearing down (pagehide): ask Java to close the SWT shells (no-op on
  // desktop-native, where the close is detected natively). This fires for a *refresh* exactly as it does
  // for a real close — the browser can't tell them apart here — so it is sent on the dedicated WinUnload
  // channel, which Java defers by a grace period and cancels if the refreshed page reconnects (vs the
  // CSD close button, which uses WinClose for an immediate, unambiguous close). Sent at most once:
  // a duplicate would race the Java side.
  void _sendWindowClose() {
    if (_windowCloseSent) return;
    _windowCloseSent = true;
    print('[WinUnload] $widgetName/$widgetId');
    EquoCommService.sendTo(WidgetKey.typeOf(widgetName), widgetId, gen.WireChannel.winUnload);
  }

  void _sendCurrentSize() {
    // A metrics change can be a move to a monitor at another zoom. When the scale moves, its
    // listener above has already reported the area it leaves.
    if (refreshAppScale()) return;
    final drawnIn = view();
    final rounded = currentSwtViewSize(drawnIn);
    if (rounded == null) return;
    _sendWindowSizedClientReady(widgetName, widgetId, drawnIn, sizeOverride: rounded);
  }
}

/// True only for real, usable dimensions. Guards the `.toInt()` in
/// [_sendWindowSizedClientReady]: on Windows early init the view's
/// devicePixelRatio can be 0, so `physicalSize / dpr` yields Infinity/NaN — and
/// `Infinity <= 0` / `NaN <= 0` are both false, so a bare `<= 0` check lets them
/// through and `.toInt()` then throws "Unsupported operation: Infinity or NaN toInt".
bool _isFinitePositiveSize(double w, double h) =>
    w.isFinite && h.isFinite && w > 0 && h > 0;

/// Takes the CSD chrome off a raw view size. The strip sits above the app content, so the
/// SWT side must be told the area it actually gets -- reporting the whole window pushes the
/// shell's bottom trim (the status bar) off the screen by exactly the strip's height.
Size _withoutCsdChrome(double width, double height) {
  final inset = csdContentInsetTop();
  final h = height - inset;
  return Size(width.roundToDouble(), (h > 0 ? h : height).roundToDouble());
}

/// The area the app lays out in, which is what SWT is told. In SWT units rather than the view's
/// own: the whole tree is drawn at [appScaleNotifier]'s factor, so it lays out in the view over it.
/// [view] is the window's, the application's own by default.
@visibleForTesting
Size? currentSwtViewSize([FlutterView? view]) {
  final viewportSize = getViewportSize();
  if (viewportSize != null &&
      _isFinitePositiveSize(viewportSize.width, viewportSize.height)) {
    final size = logicalToSwtSize(viewportSize);
    return _withoutCsdChrome(size.width, size.height);
  }
  view ??= WindowViews.appView(WidgetsBinding.instance.platformDispatcher);
  if (view == null || view.devicePixelRatio <= 0) {
    return null;
  }
  final size = logicalToSwtSize(view.physicalSize / view.devicePixelRatio);
  if (!_isFinitePositiveSize(size.width, size.height)) {
    return null;
  }
  return _withoutCsdChrome(size.width, size.height);
}

/// The logical size of the monitor [view]'s window is currently on. Drives the SWT
/// `Display`/`Monitor` bounds on desktop (where the Display is the screen, not the
/// window). Uses the window's own [FlutterView.display] — not `displays.first` —
/// so it stays correct on multi-monitor setups. On web this is the (synthetic)
/// browser display, which the Java web bridge ignores (there the viewport IS the
/// Display). Returns null when no plausible display size is available.
Size? _currentLogicalMonitorSize(FlutterView? view) {
  view ??= WindowViews.appView(WidgetsBinding.instance.platformDispatcher);
  if (view == null) {
    return null;
  }
  final display = _displayOf(view) ?? _displayOf(WindowViews.appView(view.platformDispatcher));
  if (display == null) {
    return null;
  }
  final logical = logicalDisplaySize(display.size, display.devicePixelRatio, view.devicePixelRatio);
  if (logical == null) {
    return null;
  }
  final size = logicalToSwtSize(logical);
  if (!_isFinitePositiveSize(size.width, size.height)) {
    return null;
  }
  return Size(size.width.roundToDouble(), size.height.roundToDouble());
}

/// A [Display.size] in the view's logical pixels. Flutter documents it as physical, and the Windows
/// and macOS embedders send it so, but the Linux one sends the GDK monitor geometry, which is already
/// logical at [displayRatio]. That embedder reads the monitors again only when one is added or removed,
/// so once a library resets GDK's window scale the view's [viewRatio] is the one in force.
@visibleForTesting
Size? logicalDisplaySize(Size reported, double displayRatio, double viewRatio,
    {TargetPlatform? platform}) {
  if (displayRatio <= 0) {
    return null;
  }
  final sentLogical = !kIsWeb && (platform ?? defaultTargetPlatform) == TargetPlatform.linux;
  if (!sentLogical) return reported / displayRatio;
  return viewRatio > 0 ? reported * (displayRatio / viewRatio) : reported;
}

/// The display [view] is on. A view added to a running engine may have none until it is first
/// placed, and [FlutterView.display] throws for it.
Display? _displayOf(FlutterView? view) {
  if (view == null) return null;
  try {
    return view.display;
  } on TypeError {
    return null;
  }
}

final _clientReady = ClientReadyReporter();

void _sendWindowSizedClientReady(String widgetName, int widgetId, FlutterView? view, {Size? sizeOverride}) {
  final size = sizeOverride ?? currentSwtViewSize(view);
  // The monitor the window is on (0 when unknown → Java keeps its default/viewport).
  final monitor = _currentLogicalMonitorSize(view);
  _clientReady.report(WidgetKey.typeOf(widgetName), widgetId,
      width: size?.width.toInt() ?? 1280,
      height: size?.height.toInt() ?? 720,
      displayWidth: monitor?.width.toInt() ?? 0,
      displayHeight: monitor?.height.toInt() ?? 0,
      zoom: monitorZoomPercent(),
      insetTop: csdContentInsetTop().round(),
      touchEnabled: isTouchDeviceAttached());
}

Future<void> initSwtEvolveProperties() async {
  _swtEvolvePropertiesCompleter ??= Completer<void>();

  if (!_swtEvolvePropertiesListenerRegistered) {
    _swtEvolvePropertiesListenerRegistered = true;
    // The flags as the widget wire writes an object's fields.
    EquoCommService.onBytes(0, 0, gen.WireChannel.swtEvolveProperties, (bytes) {
      try {
        applyConfigFlags(ConfigFlags.read(bytes));
      } catch (e) {
        print('Error parsing properties: $e');
      } finally {
        if (!(_swtEvolvePropertiesCompleter?.isCompleted ?? true)) {
          _swtEvolvePropertiesCompleter!.complete();
        }
      }
    });
  }

  await _swtEvolvePropertiesCompleter!.future.timeout(
    const Duration(seconds: 2),
    onTimeout: () {
      print('swt.evolve.properties timeout; continuing startup');
    },
  );
}

Widget createContentWidget(String widgetName, int widgetId) =>
    customWidget(widgetName, widgetId) ?? gen.mapWidget(widgetName, widgetId);

Widget? customWidget(String type, int id) {
  VComposite composite() => VComposite()
    ..swt = type
    ..id = id;
  return switch (type) {
    "MainToolbar" => ToolbarComposite(
        key: ValueKey(id),
        value: composite(),
        useBoundsLayout: true,
    ),
    "SideBar" => SideBarComposite(key: ValueKey(id), value: composite()),
    "StatusBar" => StatusBarComposite(key: ValueKey(id), value: composite()),
    "MainComposite" => MainComposite(key: ValueKey(id), value: composite()),
    "EwtWidget" => EwtWidgetSwt(key: ValueKey(id), value: composite()),
    "SwingIsland" => SwingIslandSwt(key: ValueKey(id), value: composite()),
    "Display" => DisplaySwt(key: ValueKey(id), value: VDisplay()..swt = "Display"..id = id),
    _ => null
  };
}

Widget? customWidgetFromValue(VWidget child) {
  var type = child.swt;
  var id = child.id;
  return switch (type) {
    "MainToolbar" => ToolbarComposite(
        key: ValueKey(id),
        value: child as VComposite,
        useBoundsLayout: true,
    ),
    "SideBar" => SideBarComposite(key: ValueKey(id), value: child as VComposite),
    "StatusBar" => StatusBarComposite(key: ValueKey(id), value: child as VComposite),
    "MainComposite" => MainComposite(key: ValueKey(id), value: child as VComposite),
    "EwtWidget" => EwtWidgetSwt(key: ValueKey(id), value: child as VComposite),
    "SwingIsland" => SwingIslandSwt(key: ValueKey(id), value: child as VComposite),
    _ => null
  };
}

class EvolveApp extends StatelessWidget {
  final Widget contentWidget;
  final ThemeMode theme;
  final int? backgroundColor;

  /// Only the top-level window (widgetName == "Display") gets CSD window chrome; other
  /// Flutter clients (size bridges, child browser views) must not grow resize edges.
  final bool isMainWindow;

  /// The Display's window, the one Java creates able to turn translucent.
  final bool mayBeTranslucent;

  const EvolveApp({
    Key? key,
    required this.contentWidget,
    required this.theme,
    this.backgroundColor,
    this.isMainWindow = false,
    this.mayBeTranslucent = false,
  }) : super(key: key);

  static ThemeData _groundedInTheme(ThemeData theme) {
    final ground = theme.extension<CompositeThemeExtension>()?.backgroundColor;
    return ground == null ? theme : theme.copyWith(scaffoldBackgroundColor: ground);
  }

  /// Wraps the main window's body with CSD chrome (resize edges, optional title strip /
  /// floating controls). Sub-view clients pass through unchanged.
  Widget _maybeWrapCsd(Widget body) =>
      isMainWindow ? CsdShell(child: body) : body;

  @override
  Widget build(BuildContext context) {
    registerWidgetOps();
    return AnimatedBuilder(
      animation: Listenable.merge([configFlagsVersion, themeModeOverride, translucentOverride]),
      builder: (context, _) {
        final flags = getConfigFlags();
        final forcedThemeMode = parseForcedThemeMode(flags.force_theme);
        final appThemeMode = forcedThemeMode ?? theme;
        final effectiveThemeMode = themeModeOverride.value ?? appThemeMode;
        setCurrentTheme(effectiveThemeMode == ThemeMode.dark);
        final themeName = flags.theme_name?.trim();
        final themeConfig = 'Theme config -> theme_name=$themeName, '
            'force_theme=${flags.force_theme}, '
            'effective_theme_mode=${effectiveThemeMode.name}';
        if (themeConfig != loggedThemeConfig) {
          loggedThemeConfig = themeConfig;
          print(themeConfig);
        }
        final unnamed = (themeName == null || themeName.isEmpty) ? unnamedThemeBuilder : null;
        ThemeData lightTheme;
        ThemeData darkTheme;
        if (unnamed != null) {
          lightTheme = unnamed(backgroundColor, dark: false);
          darkTheme = unnamed(backgroundColor, dark: true);
        } else {
          // A name nothing registered draws the default theme, as Java sizes it in the default scale.
          final namedTheme = namedThemeFor(themeName);
          lightTheme = namedTheme.build(backgroundColor, dark: false);
          darkTheme = namedTheme.build(backgroundColor, dark: true);
        }
        // backgroundColor is the system widget background of the variant Java opened the window
        // in; the other variant grounds the window in its own theme.
        if (backgroundColor != null) {
          if (theme == ThemeMode.dark) {
            lightTheme = _groundedInTheme(lightTheme);
          } else {
            darkTheme = _groundedInTheme(darkTheme);
          }
        }
        final translucent = mayBeTranslucent && translucentChrome;
        if (translucent) {
          lightTheme = translucentChromeTheme(lightTheme);
          darkTheme = translucentChromeTheme(darkTheme);
        }
        if (mayBeTranslucent) applyTranslucentWindow(translucent);

        // Publish the scheme the app is actually rendering with, so the static helpers that have
        // no BuildContext (AppColors, the icon pipeline) resolve disabled against the same token
        // the widgets do.
        final activeTheme =
            effectiveThemeMode == ThemeMode.dark ? darkTheme : lightTheme;
        final chosenFor = appThemeMode == ThemeMode.dark ? darkTheme : lightTheme;
        setAppColorRemap(effectiveThemeMode == appThemeMode ? null : chosenFor, activeTheme);
        final launchMode = parseForcedThemeMode(flags.app_variant);
        // use_swt_colors paints the application's colours as given.
        final groundsMoved = launchMode != null &&
            launchMode != appThemeMode &&
            flags.use_swt_colors != true;
        setAppGroundRemap(
            groundsMoved ? (launchMode == ThemeMode.dark ? darkTheme : lightTheme) : null,
            activeTheme);
        setCurrentColorSchemeExtension(
          activeTheme.extension<ColorSchemeExtension>(),
        );

        return MaterialApp(
          title: 'Evolve',
          theme: lightTheme,
          darkTheme: darkTheme,
          themeMode: effectiveThemeMode,
          debugShowCheckedModeBanner: false,
          actions: {...WidgetsApp.defaultActions, ...TraversalVetoScope.appActions},
          // The navigator's overlay is repainted whenever one of its entries moves, a drag image
          // with every frame of a drag; the layer stops that at the overlay, not the whole window.
          builder: (ctx, navigator) {
            final window = RepaintBoundary(child: navigator!);
            return SwtZoomScale(child: isMainWindow ? ThemeTransition(child: window) : window);
          },
          home: Scaffold(
            backgroundColor: effectiveThemeMode == ThemeMode.dark
                ? darkTheme.scaffoldBackgroundColor
                : lightTheme.scaffoldBackgroundColor,
            body: BrowserPark(child: _maybeWrapCsd(contentWidget)),
          ),
        );
      },
    );
  }

}

ThemeMode? parseForcedThemeMode(String? forceTheme) {
  if (forceTheme == null) {
    return null;
  }
  final normalized = forceTheme.trim().toLowerCase();
  if (normalized == 'dark') {
    return ThemeMode.dark;
  }
  if (normalized == 'light') {
    return ThemeMode.light;
  }
  return null;
}
//  vim: set ts=2 sw=2 tw=0 et :
