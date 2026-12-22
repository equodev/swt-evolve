import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart' show Theme, kThemeAnimationDuration;
import 'package:flutter/widgets.dart';
import 'package:webview_all/webview_all.dart';

import '../comm/channel_header.dart';
import '../comm/comm.dart';
import '../comm/comm_api.dart' show WidgetOpHandler;
import '../comm/tagged_values.dart';
import '../gen/browser.dart';
import '../gen/event.dart';
import '../gen/widget.dart';
import '../gen/widgets.dart' show WireChannel, WireType;
import '../impl/composite_evolve.dart';
import '../theme/theme_extensions/scrolledcomposite_theme_extension.dart';
import 'browser_app_base.dart';
import 'browser_color_remap_style.dart';
import 'browser_inline_documents.dart';
import 'browser_scrollbar_style.dart';
import 'widget_config.dart';
import 'browser_frame_params_stub.dart'
    if (dart.library.js_interop) 'browser_frame_params_web.dart';
import 'key_mapping.dart';
import 'utils/browser_park.dart';
import 'utils/held_size.dart';
import 'utils/theme_mode_override.dart' show appColorRemapAnchors;
import 'utils/non_empty_size.dart';
import 'utils/timed_layout_builder.dart';
import 'utils/test_anchors.dart';

/// Browser implementation backed by the `webview_all` plugin (the federated
/// `webview_flutter` API), which provides a real embedded webview on every
/// platform:
///   web   -> webview_flutter_web      windows -> webview_windows (WebView2)
///   macos -> WKWebView                linux   -> WebKitGTK (webkit2gtk-4.1, or 4.0)
///
/// Navigation is driven imperatively from the SWT [VBrowser] state, and the
/// webview's navigation callbacks are mapped onto the SWT Browser events.
/// JavaScript run/evaluate and the cancellable locationchanging round-trip are
/// wired through the comm channel. Note that on web most controller APIs
/// (JavaScript mode, navigation delegate) are unavailable, so only URL loading
/// is active there.
class BrowserImpl<T extends BrowserSwt, V extends VBrowser>
    extends CompositeImpl<T, V> {

  late final WebViewController _controller;
  late final NavigationDelegate _navigationDelegate;
  // Whether the webview took [_navigationDelegate]; see [_ensureNavigationDelegate].
  late Future<bool> _navigationDelegateSet;
  String? _loadedUrl;
  String? _loadedText;
  Completer<bool>? _locationChangingCompleter;
  // Counts the navigations started here, so one still waiting to start knows it was replaced.
  int _navigations = 0;
  // The last navigation a completed was sent for, so it is not reported twice.
  int _endedNavigation = 0;
  // The Windows webview answers a navigation request by cancelling the navigation and restarting it
  // from its URL, which turns a form POST into a GET without its body. There only the loads started
  // here ask Java (see [_load]).
  static bool get _asksNavigationRequests => kIsWeb || defaultTargetPlatform != TargetPlatform.windows;
  // Navigation is op-driven once the first "navigate" op arrives. The op carries
  // a monotonic seq so a re-navigation to the *same* URL still loads (the
  // state-driven path dedups same-URL pushes on both sides, which would
  // otherwise drop reloads); the seq also makes the op idempotent.
  int _lastNavSeq = 0;
  bool _opNavigated = false;
  bool _loadedLocalFile = false;
  // Web: the /local-file/ URL the current file: document is served from (see _unproxyUrl).
  String? _localFileServedUrl;
  // Whether the document being loaded is served from this origin (the
  // /local-file/ endpoint or the /proxy one), and so must end up readable.
  bool _expectSameOrigin = false;
  // Web iframe creation params (null on non-web). Kept so execute/evaluate can
  // reach the iframe's contentWindow directly — webview_all_web's runJavaScript
  // is unconditionally unsupported, so DOM-level eval is the only option, and it
  // only works when the content is same-origin (or served through the proxy).
  PlatformWebViewControllerCreationParams? _params;
  // The URLs setText documents are loaded from where the string itself cannot be (see _loadText).
  late final InlineDocuments _inlineDocuments = InlineDocuments(browserInlineDocumentUrl,
      browserRevokeInlineDocumentUrl, browserInlineDocumentEndpoint());
  // Names of registered BrowserFunctions. Each is exposed in the iframe page as
  // a JS shim that round-trips to Java; they must be re-injected after every
  // navigation (a fresh document loses the previous window's globals).
  final Set<String> _functionNames = <String>{};
  // Desktop-only JS channel: native webviews have no sync JS<->Dart bridge, so
  // BrowserFunction calls go one-way through this instead. See _injectBrowserFunction.
  static const String _kFunctionChannel = 'EquoBrowserFunction';
  // Desktop-only JS channel the page posts its new title to when it changes it after load.
  static const String _kTitleChannel = 'EquoBrowserTitle';

  /// The lowest opacity Flutter still paints (one alpha step): a hidden Browser stays painted.
  static const double _hiddenOpacity = 1 / 255;
  // The documents' stylesheet (theme scroll bars and colour remap) and, on the desktop, the
  // document-start script that carries it, chained so a theme switch never registers two.
  String? _documentCss;
  String? _pendingThemeScrollbarCss;
  // The halves of [_documentCss]: the remap does not wait for the theme to settle, so that the
  // document fades with the application.
  String _themeScrollbarCss = '';
  String _remapCss = '';
  Timer? _scrollbarSettle;
  String? _scrollbarScriptId;
  Future<void> _scrollbarScriptUpdate = Future<void>.value();
  // Last values pushed to Java, to suppress duplicate Title/StatusText events.
  String? _lastTitle;
  String _lastStatus = '';

  @override
  void initState() {
    super.initState();
    appScaleNotifier.addListener(_applyContentZoom);
    _park = BrowserPark.maybeOf(context);

    // On web, stamp the iframe name so a hosting Chromium standalone window can
    // identify this Browser's sub-frame for cancellable LocationListener.changing.
    _params = browserWebViewParams(state.id);
    final controller = _params != null
        ? WebViewController.fromPlatformCreationParams(_params!)
        : WebViewController();
    // setJavaScriptMode / setNavigationDelegate are not implemented on web.
    // if (!kIsWeb) {
      // Fails only with a webview that could not start, which the first load reports.
      controller.setJavaScriptMode(
        (state.javascriptEnabled ?? true)
            ? JavaScriptMode.unrestricted
            : JavaScriptMode.disabled,
      ).ignore();
      _navigationDelegate = NavigationDelegate(
            onProgress: (p) {
              if (!_navigationRequested) return;
              widget.sendProgresschanged(state, VEvent()..x = p..y = 100);
            },
            onPageStarted: (url) {
              widget.sendProgresschanged(state, VEvent()..x = 0..y = 100);
              // New document: clear the dedup state so its title/status fire even
              // if they match the previous page's (SWT fires per navigation).
              _lastTitle = null;
              _lastStatus = '';
            },
            onPageFinished: (url) {
              if (_isPlaceholderLoad(url)) return;
              if (!_documentIsLive()) return;
              final real = _resolveReportedUrl(url);
              widget.sendLocationchanged(state, VEvent()..text = real);
              _endedNavigation = _navigations;
              widget.sendProgresscompleted(state, null);
              _emitTitle();
              _watchTitle();
              // A few pages set document.title just after load; re-check once.
              Future.delayed(const Duration(milliseconds: 150), () {
                if (mounted) _emitTitle();
              });
              _applyContentZoom();
              _styleDocument();
              // Re-expose BrowserFunctions in the freshly-loaded document.
              for (final name in _functionNames) {
                _injectBrowserFunction(name);
              }
              installBrowserFrameKeyHandling(_params, _forwardFrameKey);
              _pushNavState(real);
            },
            onUrlChange: (change) {
              if (_isPlaceholderLoad(change.url)) return;
              if (!_urlChangeIsLive()) return;
              final real = _resolveReportedUrl(change.url);
              if (real != null) {
                widget.sendLocationchanged(state, VEvent()..text = real);
              }
              _pushNavState(real);
            },
            onWebResourceError: (error) {
              if (!_navigationRequested) return;
              _endedNavigation = _navigations;
              widget.sendProgresscompleted(state, null);
            },
            onNavigationRequest: _asksNavigationRequests
                ? (request) async => await _locationChanging(request.url)
                    ? NavigationDecision.navigate
                    : NavigationDecision.prevent
                : null,
          );
    // }
    _controller = controller;
    _navigationDelegateSet = _setNavigationDelegate();

    // Web: the underlying iframe's native `load` event fires for every new
    // document (navigation, back/forward, reload), so re-inject every
    // registered BrowserFunction shim then. No-op on non-web (see
    // browser_frame_params_stub.dart) -- desktop gets its reinjection from
    // onPageFinished above.
    browserOnFrameLoad(_params, () {
      if (!mounted) return;
      _styleDocument();
      for (final name in _functionNames) {
        _injectBrowserFunction(name);
      }
      installBrowserFrameNavigationHandling(_params, _followFrameLink);
    });
    // Web: a document this server served reports its title while it is still loading.
    browserOnFrameTitle(_params, (title) {
      if (mounted && !_inlineDocuments.pending && _urlChangeIsLive()) _sendTitle(title);
    });

    // Desktop only (web uses the sync-XHR shim). Must be added before the first
    // load -- a channel only takes effect starting with the next navigation.
    if (_params == null) {
      controller.addJavaScriptChannel(
        _kFunctionChannel,
        onMessageReceived: _handleBrowserFunctionChannelMessage,
      ).catchError((e) {});
      controller.addJavaScriptChannel(
        _kTitleChannel,
        onMessageReceived: (message) {
          if (mounted) _sendTitle(message.message);
        },
      ).catchError((e) {});
      // The title watcher also runs as each document starts, so the title is sent once parsed,
      // not only at load.
      controller
          .isUserScriptInjectionSupported(WebViewUserScriptInjectionTime.documentStart)
          .then((supported) async {
        if (supported && mounted) {
          await controller.addUserScript(const WebViewUserScript(source: _titleWatchSource));
        }
      }).catchError((e) {});
    }

    _onOp(WireChannel.locationchangingResult, (args) {
      final doit = (args as Map)['doit'] as bool? ?? true;
      final c = _locationChangingCompleter;
      _locationChangingCompleter = null;
      c?.complete(doit);
    });
    // Explicit navigation command (one per setUrl/setText, even same-URL).
    // Bypasses the state-driven dedup so re-navigation actually reloads.
    _onOp(WireChannel.navigate, (args) {
      final m = args as Map;
      final seq = (m["seq"] as num?)?.toInt() ?? 0;
      if (seq <= _lastNavSeq) return;
      _lastNavSeq = seq;
      _opNavigated = true;
      final given = m["url"] as String?;
      final url = given == null || given.isEmpty ? given : againstAppBase(given, browserAppBaseUrl());
      final text = m["text"] as String?;
      final localFilePath = m["localFilePath"] as String?;
      if (url != null && url.isNotEmpty) {
        final uri = Uri.tryParse(url);
        if (uri != null && uri.hasScheme) {
          _loadedUrl = url;
          _loadedText = null;
          _inlineDocuments.cancel();
          final postData = m["postData"] as String?;
          if (postData != null) {
            _loadedLocalFile = false;
            _expectSameOrigin = false;
            // POST bypasses the proxy (which is GET-only); the web backend's
            // own XHR carries the body.
            _load(
              uri,
              method: LoadRequestMethod.post,
              headers: _parseHeaders(m["headers"]),
              body: Uint8List.fromList(utf8.encode(postData)),
            );
          } else if (kIsWeb && localFilePath != null && localFilePath.isNotEmpty) {
            _loadedLocalFile = true;
            _expectSameOrigin = true;
            _localFileServedUrl = localFileRewrite(localFilePath);
            _load(Uri.parse(_localFileServedUrl!));
          } else {
            _loadedLocalFile = false;
            final headers = _parseHeaders(m["headers"]);
            final resolved =
                _resolveLoadUri(url, uri, headers.isEmpty ? null : headers);
            _expectSameOrigin = resolved.toString() != url;
            _load(resolved);
          }
        }
      } else if (text != null) {
        _loadedLocalFile = false;
        _loadedText = text;
        _loadedUrl = null;
        // On web the document cannot reach the file: sub-resources an application may embed;
        // Java sends a copy with those rewritten to /local-file/ paths, loaded against this
        // origin so they resolve.
        final localFileText = m["localFileText"] as String?;
        if (kIsWeb && localFileText != null && localFileText.isNotEmpty) {
          _loadText(prefixLocalFilePaths(localFileText, browserAppBasePath()),
              baseUrl: localFileBaseRewrite(m["localFileBase"] as String?));
        } else {
          _loadText(text);
        }
      }
    });
    _onOp(WireChannel.back, (_) {
      _controller.goBack();
    });
    _onOp(WireChannel.forward, (_) {
      _controller.goForward();
    });
    _onOp(WireChannel.reload, (_) {
      final navigation = ++_navigations;
      _controller.reload().catchError((Object e) => _loadFailed(navigation, e));
    });
    // Java waits for the reply: execute() is false when the script threw.
    _onOp(WireChannel.execute, (args) async {
      final map = args as Map;
      final script = map["script"] as String?;
      final reqId = map["reqId"] as int?;
      if (script == null || reqId == null) return;
      Object? error;
      try {
        if (_params != null) {
          // Web: DOM-level eval (works for same-origin/proxied content).
          browserEvalInFrame(_params, script);
        } else {
          await _controller.runJavaScript(script);
        }
      } catch (e) {
        error = e;
      }
      // The script may have set window.status (SWT StatusTextListener).
      if (_params != null) _emitStatus();
      EquoCommService.sendTo(state.wireType, state.id, WireChannel.evaluateResult,
          {'reqId': reqId, if (error != null) 'error': '$error'});
    });
    _onOp(WireChannel.evaluate, (args) async {
      final map = args as Map;
      final script = map["script"] as String?;
      final reqId = map["reqId"] as int?;
      if (script == null || reqId == null) return;
      try {
        final Object? result = _params != null
            ? browserEvalInFrame(_params, script)
            : await _controller.runJavaScriptReturningResult(script);
        // The value as it is, so Java can restore the SWT evaluate() type contract
        // (null/Boolean/Double/String/Object[]).
        EquoCommService.sendTo(state.wireType, state.id, WireChannel.evaluateResult,
            {'reqId': reqId, 'value': _plainValue(result)});
      } catch (e) {
        EquoCommService.sendTo(
            state.wireType, state.id, WireChannel.evaluateResult, {'reqId': reqId, 'error': '$e'});
      }
    });

    // The static Browser.getCookie/setCookie, routed through whichever Browser Java picked: cookies
    // belong to the webview profile, not to this Browser.
    _onOp(WireChannel.getCookie, (args) async {
      final map = args as Map;
      final value =
          await browserGetCookie(map["name"] as String, map["url"] as String);
      EquoCommService.sendTo(state.wireType, state.id, WireChannel.cookie,
          VEvent()..detail = map["reqId"] as int..text = value);
    });
    _onOp(WireChannel.setCookie, (args) async {
      final map = args as Map;
      final set = await browserSetCookie(
        map["name"] as String,
        map["value"] as String,
        map["domain"] as String,
        map["path"] as String,
        expires: (map["expires"] as num?)?.toDouble(),
        secure: map["secure"] as bool? ?? false,
        httpOnly: map["httpOnly"] as bool? ?? false,
      );
      EquoCommService.sendTo(state.wireType, state.id, WireChannel.cookie,
          VEvent()..detail = map["reqId"] as int..text = '$set');
    });

    _applyContent();
    // Same reasoning as _applyContent above: extraSetState never runs for the very
    // first snapshot, so a BrowserFunction already registered by the time this
    // State is first built (e.g. one wired up during app startup, before the
    // Browser widget's first frame) needs its shim injected here too.
    _syncFunctionNames();

    // Ops only route once this State exists, so a Browser whose widget is built after Java sent its
    // one-shot "navigate" never learns where to go — and _applyContent can't stand in for it, since
    // a file: URL's loadable /local-file/ path travels only in that op. Ask Java to replay it, after
    // the first frame so the normal case (op already delivered) never loads the page twice.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_opNavigated) {
        EquoCommService.sendTo(state.wireType, state.id, WireChannel.navigateRequest, VEvent());
      }
    });
  }

  /// Mirrors SWT's cancellable LocationListener.changing: asks Java whether the navigation to [url]
  /// may proceed and honours event.doit. On native SWT this dispatch is synchronous and in-process,
  /// so it never blocks visible navigation; here it is a round trip over the comm channel, so every
  /// navigation -- including one with no LocationListener registered at all, the common case --
  /// stalls for up to this timeout before proceeding. Java's asyncExec reply normally lands in
  /// single-digit milliseconds, so 300ms is generous headroom for real UI-thread queueing while
  /// bounding the worst case: a Browser can issue several navigations back-to-back for one logical
  /// "open", each paying this wait.
  Future<bool> _locationChanging(String url,
      {Duration timeout = const Duration(milliseconds: 300)}) {
    _locationChangingCompleter = Completer<bool>();
    widget.sendLocationchanging(state, VEvent()..text = _unproxyUrl(url));
    return _locationChangingCompleter!.future.timeout(
      timeout,
      onTimeout: () {
        _locationChangingCompleter = null;
        return true;
      },
    );
  }

  /// Loads [uri] for a navigation Java asked for. Where the webview is not asked about its own
  /// navigations, LocationListener.changing is asked here first.
  Future<void> _load(Uri uri,
      {LoadRequestMethod method = LoadRequestMethod.get,
      Map<String, String> headers = const <String, String>{},
      Uint8List? body}) async {
    final navigation = ++_navigations;
    _followedLinkUrl = null;
    if (!_asksNavigationRequests && !await _locationChanging(uri.toString())) return;
    await _ensureNavigationDelegate();
    // A navigation started meanwhile replaces this one.
    if (navigation != _navigations) return;
    _awaitedFrameUrl = _expectSameOrigin ? uri : null;
    await _controller
        .loadRequest(uri, method: method, headers: headers, body: body)
        .catchError((Object e) => _loadFailed(navigation, e));
  }

  Future<bool> _setNavigationDelegate() => _controller
      .setNavigationDelegate(_navigationDelegate)
      .then((_) => true, onError: (Object _) => false);

  /// Gives the webview the handler of its page events again if it turned it down. The Windows plugin
  /// fails a call for its caller alone, so a later load can still go through, and its page would
  /// then never report completed.
  Future<void> _ensureNavigationDelegate() async {
    if (await _navigationDelegateSet) return;
    _navigationDelegateSet = _setNavigationDelegate();
    await _navigationDelegateSet;
  }

  /// A load the webview refuses (WebView2 failed to start, or turned the request down) is over all
  /// the same: completed says so, as for a page that fails to load. Not when a page event already
  /// reported it (the web plugin reports a failed request, then throws) or a newer navigation
  /// replaced it.
  void _loadFailed(int navigation, Object error) {
    developer.log('Browser ${state.id}: load failed', name: 'swt.browser', error: error);
    if (!mounted || navigation != _navigations || navigation == _endedNavigation) return;
    _endedNavigation = navigation;
    widget.sendProgresscompleted(state, null);
  }

  /// Loads a `setText` document. On web it is served from a same-origin URL so the page is
  /// scriptable (execute/evaluate/BrowserFunction), and on Windows one too large for WebView2 is
  /// loaded from a file — see `browserInlineDocumentUrl`; otherwise the native webviews render the
  /// string directly.
  Future<void> _loadText(String html, {String? baseUrl}) async {
    final navigation = ++_navigations;
    _followedLinkUrl = null;
    // False when a later setText or setUrl replaced this document while its URL was being made.
    if (!await _inlineDocuments.make(html, baseUrl)) return;
    final url = _inlineDocuments.current;
    if (url == null) {
      await _ensureNavigationDelegate();
      if (navigation != _navigations) return;
      _expectSameOrigin = false;
      _controller
          .loadHtmlString(html, baseUrl: baseUrl)
          .catchError((Object e) => _loadFailed(navigation, e));
      return;
    }
    _expectSameOrigin = true;
    _load(Uri.parse(url));
  }

  // Where this Browser waits out of the built tree, with its page (see BrowserPark).
  BrowserParkState? _park;

  @override
  void activate() {
    super.activate();
    // Moved into another window, it waits in that window's park from now on.
    final park = BrowserPark.maybeOf(context);
    if (!identical(park, _park)) {
      _park?.release(state.id);
      _park = park;
    }
    if (!BrowserParkState.holds(context)) _park?.release(state.id);
  }

  @override
  void deactivate() {
    _park?.keep(state, widget);
    super.deactivate();
  }

  @override
  void dispose() {
    _park?.release(state.id);
    appScaleNotifier.removeListener(_applyContentZoom);
    _scrollbarSettle?.cancel();
    _inlineDocuments.dispose();
    unawaited(browserReleaseWebView(_controller));
    super.dispose();
  }

  // Every navigation path records its target before handing it to the webview.
  bool get _navigationRequested => _loadedUrl != null || _loadedText != null;

  /// Whether a reported load is the placeholder document the web `<iframe>` is
  /// created with (see `browserWebViewParams`). Reporting it makes consumers
  /// run their `ProgressListener.completed` setup against an empty document.
  /// It can't be a blanket "ignore about:blank" — navigating there on purpose
  /// is legitimate — so it is identified by never having been asked for.
  /// Whether the document a load event just reported is really in the frame.
  ///
  /// The url carried by that event is not proof: the web backend reads it from
  /// the frame and, when the frame is not readable, falls back to the url that
  /// was *requested* — so a load event fired while the frame is still
  /// transitional arrives stamped with the very url we are waiting for. Passing
  /// it on gives consumers a `completed` for a document they then cannot script
  /// (`eval` on it fails as cross-origin).
  ///
  /// Only checkable when we serve the document ourselves, via `/local-file/` or
  /// `/proxy` — then unreadable means "not ours yet" and the real load event is
  /// still coming. A genuinely cross-origin page is never readable and must
  /// still report, so it is not gated.
  bool _documentIsLive() {
    // A load reported while a setText document has no URL yet is the document it replaces.
    if (_inlineDocuments.pending) return false;
    if (!_expectSameOrigin || _params == null) return true;
    try {
      final href = browserEvalInFrame(_params, _requestedUrlJs);
      if (!_isAwaitedDocument(href)) return false;
      // The placeholder about:blank shares our origin, so being readable does
      // not make it the setText document.
      final inline = _loadedText != null ? _inlineDocuments.current : null;
      if (inline != null && href != inline) return false;
      _awaitedFrameUrl = null;
      return true;
    } catch (_) {
      return false;
    }
  }

  /// The same-origin URL the frame was last sent to, until a load shows the frame holding it. A load
  /// event in between comes from the document being replaced, which then still answers to the
  /// requested url; reporting it hands the new navigation a completion that is not its own.
  Uri? _awaitedFrameUrl;

  /// The URL that requested the frame's document. A proxied page shows its own path instead
  /// (`ProxyHandler.injectLocationShim`) and keeps the requesting one aside.
  static const _requestedUrlJs = 'document.__equoRequestedUrl || location.href';

  /// Whether the frame, at [href], holds the document the last navigation is waiting for, or none is.
  bool _isAwaitedDocument(Object? href) {
    final awaited = _awaitedFrameUrl;
    if (awaited == null) return true;
    final at = href is String ? Uri.tryParse(href) : null;
    return at != null && at.removeFragment() == awaited.removeFragment();
  }

  /// Whether a url change the webview reports is the frame moving to the awaited document: a change
  /// reported while the frame still holds another one belongs to that one, not to the navigation.
  bool _urlChangeIsLive() {
    if (!_expectSameOrigin || _params == null || _awaitedFrameUrl == null) return true;
    try {
      return _isAwaitedDocument(browserEvalInFrame(_params, _requestedUrlJs));
    } catch (_) {
      return false;
    }
  }

  bool _isPlaceholderLoad(String? reportedUrl) {
    if (!_navigationRequested) return true;
    // A late placeholder load can still land just after a real navigation
    // started. The native webviews report a setText document under
    // about:blank too; on web it has its own URL instead.
    return reportedUrl == 'about:blank' &&
        (_loadedText == null || _inlineDocuments.current != null || _inlineDocuments.pending) &&
        _loadedUrl != 'about:blank';
  }

  /// Lets the frame follow a link the user clicked in it unless LocationListener.changing vetoes
  /// it or another navigation started while Java was being asked.
  Future<void> _followFrameLink(String url, void Function() proceed) async {
    final navigation = ++_navigations;
    // A link the user clicked waits for Java's answer as long as it takes: a LocationListener
    // that vetoes the link and opens a modal dialog inside `changing` (the workbench's Welcome
    // page does) answers only when that dialog closes, and following the link meanwhile
    // replaces the page with its pseudo URL.
    if (!await _locationChanging(url, timeout: const Duration(minutes: 10))) return;
    if (!mounted || navigation != _navigations) return;
    _followedLinkUrl = url;
    proceed();
  }

  /// The link the frame was last let follow, reported for the frame's document while it can't be
  /// read; cleared once a navigation is requested or the frame is readable again.
  String? _followedLinkUrl;

  /// Sends a key typed inside the iframe on this Browser's own channel, where `DartControl`
  /// dispatches it as SWT.KeyDown/KeyUp. Nothing else forwards these keys, so it cannot double up.
  void _forwardFrameKey(String key, bool ctrl, bool shift, bool alt, bool meta,
      bool down) {
    if (!mounted) return;
    final v =
        mapDomKeyToSwt(key, ctrl: ctrl, shift: shift, alt: alt, meta: meta);
    if (v.keyCode == 0 && v.character == 0) return;
    if (down) {
      widget.sendKeyKeyDown(state, v);
    } else {
      widget.sendKeyKeyUp(state, v);
    }
  }

  /// Emits the current document's title (on web, of a same-origin iframe only) as an SWT
  /// TitleEvent. Called on page load (with one short re-check, since a few pages set the title
  /// slightly after load).
  void _emitTitle() {
    if (_params == null) {
      _controller.getTitle().then((t) {
        if (mounted) _sendTitle(t);
      }).catchError((e) {});
      return;
    }
    try {
      _sendTitle(browserEvalInFrame(_params, 'document.title'));
    } catch (_) {}
  }

  /// Sends [title] as a TitleEvent unless it is empty or the last one sent for this document.
  void _sendTitle(Object? title) {
    if (title is String && title.isNotEmpty && title != _lastTitle) {
      _lastTitle = title;
      widget.sendTitlechanged(state, VEvent()..text = title);
    }
  }

  /// Desktop: posts the document's title to [_kTitleChannel] as soon as it is parsed and on each
  /// change, since the webviews report a title only when asked. It watches the whole document until
  /// the body starts, then only the head. The web's copy, which reports through an event on the
  /// iframe, is `BrowserFunctionBootstrap.SCRIPT` in swt_native: a change to one goes to both.
  static const String _titleWatchSource = '''
    (function() {
      if (window.__equoTitleWatched) return;
      window.__equoTitleWatched = true;
      var opts = {subtree: true, childList: true, characterData: true};
      var last = '', inHead = false, observer = new MutationObserver(report);
      function report() {
        var title = document.title;
        if (title && title !== last) {
          last = title;
          try { $_kTitleChannel.postMessage(title); } catch (e) {}
        }
        if (!inHead && document.body && document.head) {
          inHead = true;
          observer.disconnect();
          observer.observe(document.head, opts);
        }
      }
      observer.observe(document, opts);
      report();
    })();
  ''';

  /// Desktop: starts the title watcher in a loaded document the document-start user script did not
  /// reach.
  void _watchTitle() {
    if (_params != null) return;
    _controller.runJavaScript(_titleWatchSource).catchError((e) {});
  }

  /// Reads window.status from the same-origin iframe and emits StatusText on
  /// change. Driven from the execute path (the only place that can mutate
  /// window.status here) rather than a background poll.
  void _emitStatus() {
    if (_params == null) return;
    try {
      final s = browserEvalInFrame(_params, 'window.status');
      final str = s is String ? s : '';
      if (str != _lastStatus) {
        _lastStatus = str;
        widget.sendStatusTextchanged(state, VEvent()..text = str);
      }
    } catch (_) {}
  }

  /// The URL to report in Location/navigation events. With the proxy on, the
  /// iframe's own location is an opaque `/proxy?url=…` wrapper; the proxy injects
  /// a `<base href>` of the *final* fetched URL (after redirects), so the
  /// same-origin document's [baseURI] is the real address. Falls back to
  /// decoding the proxy wrapper, then to the raw URL. A `setText` document is
  /// `about:blank` whatever base it was given.
  String? _resolveReportedUrl(String? rawUrl) {
    if (_loadedLocalFile) return _loadedUrl;
    if (_params != null) {
      try {
        final href = browserEvalInFrame(_params, 'location.href');
        _followedLinkUrl = null;
        if (href is String && _inlineDocuments.isDocument(href)) return 'about:blank';
        final b = browserEvalInFrame(_params, 'document.baseURI');
        if (b is String &&
            (b.startsWith('http://') || b.startsWith('https://')) &&
            !b.contains('/proxy?url=')) {
          return b;
        }
      } catch (_) {
        // A cross-origin frame can't be read and the webview reports the previous document's URL.
        final followed = _followedLinkUrl;
        if (followed != null) return followed;
      }
    }
    return _unproxyUrl(rawUrl);
  }

  /// The mounted browsers by id, where an op's handler finds the browser a frame addresses.
  static final Map<int, BrowserImpl> _live = {};

  @override
  Map<int, WidgetSwtState> get liveOfKind => _live;

  /// The channels of the ops Java sends a browser, each answered by the handler at its index in [_ops].
  static const List<int> _opChannels = [
    WireChannel.locationchangingResult, WireChannel.navigate, WireChannel.back, WireChannel.forward,
    WireChannel.reload, WireChannel.stop, WireChannel.execute, WireChannel.evaluate,
    WireChannel.getCookie, WireChannel.setCookie,
  ];

  /// This browser's handler per op, by its index in [_opChannels].
  final List<FutureOr<void> Function(dynamic)?> _ops = List.filled(_opChannels.length, null);

  /// Registers what every browser answers (see `registerWidgetOps`).
  static void registerOps() {
    for (var slot = 0; slot < _opChannels.length; slot++) {
      EquoCommService.onWidgetOp(WireType.browser, _opChannels[slot], _opHandler(slot));
    }
  }

  static WidgetOpHandler _opHandler(int slot) => (int id, Uint8List frame, int start, int end) {
        final handler = _live[id]?._ops[slot];
        if (handler == null) return false;
        final applied = handler(TaggedValues.decodeAt(frame, start));
        return applied is Future ? applied.then((_) => true) : true;
      };

  /// Sets this browser's handler for the op on [channel], one of [_opChannels]; its payload arrives
  /// decoded.
  void _onOp(int channel, FutureOr<void> Function(dynamic) handler) {
    final slot = _opChannels.indexOf(channel);
    assert(slot >= 0, 'channel $channel is not a browser op');
    if (slot >= 0) _ops[slot] = handler;
  }

  /// Parses SWT-style request headers (a list of "Name: value" strings, as
  /// passed to Browser.setUrl(url, postData, headers)) into a header map.
  Map<String, String> _parseHeaders(dynamic raw) {
    final headers = <String, String>{};
    if (raw is List) {
      for (final h in raw) {
        final s = h.toString();
        final i = s.indexOf(':');
        if (i > 0) headers[s.substring(0, i).trim()] = s.substring(i + 1).trim();
      }
    }
    return headers;
  }

  /// Resolves the URI to actually load: routes external http(s) URLs through the
  /// same-origin /proxy endpoint when the proxy is enabled (so the iframe
  /// content is scriptable for execute/evaluate/BrowserFunction); otherwise
  /// loads directly. No-op on non-web.
  Uri _resolveLoadUri(String url, Uri uri, [Map<String, String>? headers]) {
    // Content the app server itself serves (a /local-file/ document reported back as the
    // Browser's location, say) is same-origin already; proxying it would only ask the server to
    // fetch itself through whatever address the page was opened at.
    final own = browserAppBaseUrl();
    if (own.isNotEmpty && url.startsWith(own)) {
      return uri;
    }
    if (browserProxyEnabled(url) && (uri.scheme == 'http' || uri.scheme == 'https')) {
      return Uri.parse(browserProxyRewrite(url, headers));
    }
    return uri;
  }

  /// Reverses [_resolveLoadUri]: if [url] is one of our `/proxy?url=<orig>`
  /// URLs, returns the original target so Location events report the real URL
  /// rather than the proxy wrapper. A `setText` document is reported as
  /// `about:blank`, as native SWT does, not as the URL it is served from,
  /// and a `file:` document as its `file:` URL, not its `/local-file/` path —
  /// a LocationListener that opens http(s) locations externally would otherwise
  /// cancel the local page and launch it in a new browser tab.
  /// Pass-through otherwise.
  String? _unproxyUrl(String? url) {
    if (url == null) return null;
    if (_inlineDocuments.isDocument(url)) return 'about:blank';
    final local = _localFileUrl(url);
    if (local != null) return local;
    final uri = Uri.tryParse(url);
    final orig = uri?.queryParameters['url'];
    if (uri != null && uri.path.endsWith('/proxy') && orig != null && orig.isNotEmpty) {
      return orig;
    }
    return url;
  }

  /// The `file:` URL a `/local-file/` [url] serves, resolved against the `file:` document Java
  /// navigated to; null when [url] is not under that document's served directory.
  String? _localFileUrl(String url) {
    final served = _localFileServedUrl;
    final file = _loadedUrl;
    if (!_loadedLocalFile || served == null || file == null) return null;
    if (url == served) return file;
    final servedDir = served.substring(0, served.lastIndexOf('/') + 1);
    if (!url.startsWith(servedDir)) return null;
    final filePath = file.split(RegExp('[?#]')).first;
    return filePath.substring(0, filePath.lastIndexOf('/') + 1) + url.substring(servedDir.length);
  }

  /// Installs the JS shim for a registered BrowserFunction into the iframe's
  /// current document. The shim performs a *synchronous* XHR to the hosting
  /// server's /equo-browser-function endpoint, which dispatches to the Java
  /// callback on the SWT thread and returns its (JSON) result — so the page sees
  /// a normal blocking function call. Only meaningful for same-origin (proxied)
  /// content; on a cross-origin iframe the eval throws and is swallowed.
  void _injectBrowserFunction(String name) {
    final nameLit = jsonEncode(name);
    if (_params != null) {
      final script = '''
        window[$nameLit] = function() {
          var xhr = new XMLHttpRequest();
          xhr.open('POST', ${jsonEncode(browserAppBaseUrl())} + 'equo-browser-function', false);
          xhr.setRequestHeader('Content-Type', 'application/json');
          xhr.send(JSON.stringify({
            browserId: ${state.id},
            name: $nameLit,
            args: Array.prototype.slice.call(arguments)
          }));
          if (xhr.status !== 200) throw new Error('browser function failed: ' + xhr.status);
          var r = JSON.parse(xhr.responseText);
          if (r && r.error != null) throw new Error(r.error);
          return r ? r.value : undefined;
        };
      ''';
      try {
        browserEvalInFrame(_params, script);
      } catch (_) {}
      return;
    }
    // Desktop: native JS channels are one-way (postMessage), so this is
    // fire-and-forget -- window[name](...) always returns undefined immediately,
    // a real gap versus SWT's synchronous BrowserFunction contract.
    final script = '''
      window[$nameLit] = function() {
        try {
          $_kFunctionChannel.postMessage(JSON.stringify({
            name: $nameLit,
            args: Array.prototype.slice.call(arguments)
          }));
        } catch (e) {}
        return undefined;
      };
    ''';
    _controller.runJavaScript(script).catchError((e) {});
  }

  /// [value] when it is made of maps, lists and scalars only, else null: what a script returns that
  /// is none of those (a DOM node, a function) has no SWT type to map to.
  static Object? _plainValue(Object? value) {
    bool plain(Object? v) =>
        v == null ||
        v is bool ||
        v is num ||
        v is String ||
        (v is List && v.every(plain)) ||
        (v is Map && v.keys.every((k) => k is String) && v.values.every(plain));
    return plain(value) ? value : null;
  }

  /// Handles a call posted to [_kFunctionChannel] (desktop only, see
  /// [_injectBrowserFunction]). Forwards it to Java as a one-way event; no
  /// result travels back to JS.
  void _handleBrowserFunctionChannelMessage(JavaScriptMessage message) {
    try {
      final data = jsonDecode(message.message);
      if (data is! Map) return;
      final name = data['name'];
      if (name is! String) return;
      final args = data['args'] is List ? data['args'] as List : const [];
      EquoCommService.sendTo(state.wireType, state.id, WireChannel.browserFunctionCall,
          {'name': name, 'args': _plainValue(args)});
    } catch (_) {}
  }

  /// Pushes the current SWT state (url or html text) into the webview. Driven
  /// from [extraSetState] whenever new state arrives from Java.
  void _applyContent() {
    // Initial render only: once the first navigate op arrives, navigation is
    // op-driven (see _onOp("navigate")) and incidental state pushes (bounds,
    // etc.) must not reload the page.
    if (_opNavigated) return;
    final given = state.url;
    final url = given == null || given.isEmpty ? given : againstAppBase(given, browserAppBaseUrl());
    // A freshly-created Browser has no URL yet (the SWT/VBrowser default is an
    // empty string, not null); Uri.parse('') yields a scheme-less uri that
    // loadRequest rejects, so only load once we have a real, absolute URL.
    final uri = (url != null && url.isNotEmpty) ? Uri.tryParse(url) : null;
    if (uri != null && uri.scheme == 'file') return;
    if (uri != null && uri.hasScheme && url != _loadedUrl) {
      _loadedUrl = url;
      _loadedText = null;
      _inlineDocuments.cancel();
      final resolved = _resolveLoadUri(url!, uri);
      _expectSameOrigin = resolved.toString() != url;
      _load(resolved);
    } else if (state.text != null && state.text != _loadedText) {
      // Like the file: url above: a document embedding file: sub-resources is only loadable in
      // the rewritten form the navigate op carries, so leave it to the op rather than rendering
      // the raw one -- which paints a resource-less page the op then has to replace.
      if (kIsWeb && state.text!.contains('file:')) return;
      _loadedText = state.text;
      _loadedUrl = null;
      _loadText(state.text!);
    }
  }

  /// Pushes the webview's canGoBack/canGoForward to Java (via x/y = 0/1) so
  /// Browser.isBackEnabled()/isForwardEnabled() reflect the history, plus the
  /// resolved current [url] (in `text`) so Browser.getUrl() tracks history
  /// navigation (back/forward) and redirects, not just the last setUrl.
  Future<void> _pushNavState([String? url]) async {
    final back = await _controller.canGoBack();
    final forward = await _controller.canGoForward();
    EquoCommService.sendTo(
      state.wireType,
      state.id,
      WireChannel.navigationState,
      VEvent()..x = back ? 1 : 0..y = forward ? 1 : 0..text = url,
    );
  }

  @override
  void extraSetState() {
    super.extraSetState();
    _applyContent();
    _syncFunctionNames();
  }

  /// Diffs [VBrowser.functionNames] against the locally tracked set: injects
  /// the JS shim for any name newly present (a fresh registration, or a State
  /// (re)hydrating into an already-populated field on reconnect) and runs the
  /// cleanup script for any name no longer present.
  void _syncFunctionNames() {
    final incoming = state.functionNames?.toSet() ?? const <String>{};
    for (final name in incoming) {
      if (_functionNames.add(name)) {
        _injectBrowserFunction(name);
      }
    }
    for (final name in _functionNames.difference(incoming)) {
      _functionNames.remove(name);
      final cleanup = 'try{delete window[${jsonEncode(name)}];}catch(e){}';
      if (_params != null) {
        try {
          browserEvalInFrame(_params, cleanup);
        } catch (_) {}
      } else {
        _controller.runJavaScript(cleanup);
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = Theme.of(context).extension<ScrolledCompositeThemeExtension>();
    if (theme == null) return;
    final scrollbars = browserScrollbarCss(theme);
    final remap = browserColorRemapCss(appColorRemapAnchors);
    if (_documentCss == null) {
      _themeScrollbarCss = scrollbars;
      _remapCss = remap;
      _applyDocumentCss(scrollbars + remap);
      return;
    }
    if (remap != _remapCss) {
      _remapCss = remap;
      _applyDocumentCss(_themeScrollbarCss + remap);
    }
    if (scrollbars == (_pendingThemeScrollbarCss ?? _themeScrollbarCss)) return;
    // A theme switch animates, changing the colours on every frame: only the theme it settles on
    // is applied.
    _pendingThemeScrollbarCss = scrollbars;
    _scrollbarSettle?.cancel();
    _scrollbarSettle = Timer(_scrollbarSettleDelay, () {
      final settled = _pendingThemeScrollbarCss;
      _pendingThemeScrollbarCss = null;
      if (!mounted || settled == null || settled == _themeScrollbarCss) return;
      _themeScrollbarCss = settled;
      _applyDocumentCss(settled + _remapCss);
    });
  }

  /// As long as the theme transition itself, so that even a frame that comes late does not let a
  /// colour from the middle of the transition through.
  static const Duration _scrollbarSettleDelay = kThemeAnimationDuration;

  void _applyDocumentCss(String css) {
    _documentCss = css;
    browserSetFrameScrollbarStyle(_params, css);
    if (_params == null) _replaceScrollbarScript(browserScrollbarStyleScript(css));
    if (_navigationRequested) _styleDocument();
  }

  /// Desktop: registers [script] to run as each document starts, in place of the previous theme's.
  void _replaceScrollbarScript(String script) {
    _scrollbarScriptUpdate = _scrollbarScriptUpdate.then((_) async {
      final previous = _scrollbarScriptId;
      _scrollbarScriptId = null;
      if (previous != null) await _controller.removeUserScript(previous);
      if (!mounted) return;
      if (await _controller
          .isUserScriptInjectionSupported(WebViewUserScriptInjectionTime.documentStart)) {
        _scrollbarScriptId = await _controller.addUserScript(WebViewUserScript(source: script));
      }
    }).catchError((Object e) {});
  }

  /// Gives the document shown now the theme's scroll bars: one loaded before the theme changed, or
  /// one the document-start styling did not reach.
  void _styleDocument() {
    final css = _documentCss;
    if (css == null) return;
    if (_params != null) {
      browserStyleFrameDocument(_params, css);
    } else {
      final script = browserScrollbarStyleScript(css);
      _controller.runJavaScript(script).catchError((Object e) {});
    }
  }

  /// Grows the page with the rest of the tree.
  ///
  /// [_unzoomed] hands the webview a viewport `zoom` times wider and takes the magnification back
  /// out, so on its own the page would keep the size it has unzoomed — which is what native SWT
  /// does, and which leaves the content looking small inside a UI drawn at 150 %. Zooming the
  /// document by the same factor spends that wider viewport on larger type instead, at the full
  /// pixel density the detour bought.
  ///
  /// Web has no `runJavaScript` (see the note on [_params]) and does not need this: its iframe is
  /// magnified by the tree's own transform.
  void _applyContentZoom() {
    if (kIsWeb || !_navigationRequested) return;
    final zoom = appScaleNotifier.value;
    final factor = zoom > 0 ? zoom : 1.0;
    try {
      _controller.runJavaScript(
          "document.documentElement.style.zoom=${factor.toStringAsFixed(6)};");
    } catch (_) {
      // No document to style yet; the next onPageFinished applies it.
    }
  }

  @override
  Widget build(BuildContext context) {
    // A hidden Browser keeps its web view painted, at one nearly transparent pixel, rather than
    // offstage: on web a platform view joins the page only once it is painted, and the engine skips
    // an empty one, so a Browser hidden before its first load would never load its URL, and code
    // that shows it once its page completes would wait forever. The tree is the same either way, so
    // showing it again neither recreates the web view nor reloads its page.
    return Align(
      alignment: AlignmentDirectional.topStart,
      child: Opacity(
        opacity: hidden ? _hiddenOpacity : 1,
        child: SizedBox(
          width: hidden ? 1 : double.infinity,
          height: hidden ? 1 : double.infinity,
          child: inOwnLayer(tagSemantics(state, ValueListenableBuilder<double>(
            valueListenable: appScaleNotifier,
            builder: (context, zoom, _) => _unzoomed(WebViewWidget(controller: _controller), zoom),
          ))),
        ),
      ),
    );
  }

  /// Renders the page at the pixel count it is displayed with, instead of stretching it.
  ///
  /// A native webview is composed as a texture sized for its own layout, so the tree's
  /// magnification blows those pixels up rather than re-rendering the page. Laying the webview out
  /// `zoom` times larger and scaling it back by the same factor leaves it exactly where it was on
  /// screen while the texture carries `zoom` times the pixels. The page is then zoomed by the same
  /// factor from the inside (see [_applyContentZoom]), so it ends up the size the rest of the tree
  /// is drawn at — and sharp, which is the point of the detour.
  ///
  /// Web is not zoomed: there the webview is an `<iframe>`, a live document the browser re-renders
  /// under the transform rather than a texture. It keeps its size while a drag keeps resizing it
  /// instead ([HeldSize]): the browser shows no frame of the window until a page from another
  /// process has drawn itself at its new size.
  Widget _unzoomed(Widget webview, double zoom) {
    if (kIsWeb) return HeldSize(child: webview);
    webview = NonEmptySize(child: webview);
    if (zoom <= 0 || zoom == 1.0) return webview;
    return TimedLayoutBuilder(builder: (context, constraints) {
      if (!constraints.hasBoundedWidth || !constraints.hasBoundedHeight) return webview;
      // OverflowBox, not a plain SizedBox: a Transform does not change layout, so a child sized
      // past its parent's constraints would simply be clamped back to them and then scaled down --
      // leaving the page in 1/zoom of the space it was given.
      return SizedBox(
        width: constraints.maxWidth,
        height: constraints.maxHeight,
        child: ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: constraints.maxWidth * zoom,
            maxWidth: constraints.maxWidth * zoom,
            minHeight: constraints.maxHeight * zoom,
            maxHeight: constraints.maxHeight * zoom,
            child: Transform.scale(
              scale: 1 / zoom,
              alignment: Alignment.topLeft,
              child: webview,
            ),
          ),
        ),
      );
    });
  }
}
