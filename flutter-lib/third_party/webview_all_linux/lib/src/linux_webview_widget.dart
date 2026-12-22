import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

import 'linux_webview_controller.dart';
import 'linux_webview_creation_params.dart';

class LinuxWebViewWidget extends PlatformWebViewWidget {
  LinuxWebViewWidget(PlatformWebViewWidgetCreationParams params)
    : super.implementation(
        params is LinuxWebViewWidgetCreationParams
            ? params
            : LinuxWebViewWidgetCreationParams.fromPlatformWebViewWidgetCreationParams(
                params,
              ),
      );

  @override
  Widget build(BuildContext context) {
    final LinuxWebViewController controller =
        params.controller as LinuxWebViewController;
    return _LinuxPlatformWebView(controller: controller, key: params.key);
  }
}

class _LinuxPlatformWebView extends StatefulWidget {
  const _LinuxPlatformWebView({super.key, required this.controller});

  final LinuxWebViewController controller;

  @override
  State<_LinuxPlatformWebView> createState() => _LinuxPlatformWebViewState();
}

class _LinuxPlatformWebViewState extends State<_LinuxPlatformWebView>
    with WidgetsBindingObserver {
  /// Where the page is drawn in its view; null while it is not.
  Rect? _frame;

  /// Whether the page was last told that it is seen.
  final ValueNotifier<bool> _shown = ValueNotifier<bool>(false);
  bool _applicationVisible = true;
  bool _visibilityCheckScheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _applicationVisible = _isApplicationVisible(
      WidgetsBinding.instance.lifecycleState,
    );
    _scheduleVisibilityCheck();
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    _markGeometryNeedsUpdate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    final bool applicationVisible = _isApplicationVisible(state);
    if (_applicationVisible == applicationVisible) {
      return;
    }
    _applicationVisible = applicationVisible;
    if (applicationVisible) {
      // Keep the page hidden until Flutter paints it where it is now. The
      // window may have moved or resized while the app was suspended.
      _frame = null;
      _markGeometryNeedsUpdate();
      _scheduleVisibilityCheck();
    } else {
      _syncFrame(widget.controller);
    }
  }

  @override
  void didUpdateWidget(_LinuxPlatformWebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.controller, widget.controller)) {
      return;
    }

    _setFrameSafely(oldWidget.controller, null);
    _syncFrame(widget.controller);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _setFrameSafely(widget.controller, null);
    _shown.dispose();
    super.dispose();
  }

  void _pushFrame(Rect? frame) {
    _frame = frame;
    _syncFrame(widget.controller);
    _scheduleVisibilityCheck();
  }

  void _syncFrame(LinuxWebViewController controller) {
    final Rect? frame = _applicationVisible ? _frame : null;
    _setFrameSafely(controller, frame);
    _shown.value = frame != null;
  }

  void _markGeometryNeedsUpdate() {
    if (!mounted) {
      return;
    }
    context.findRenderObject()?.markNeedsPaint();
    // A lifecycle transition does not guarantee another Flutter frame. Make
    // sure the native view is restored without waiting for unrelated UI work.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _scheduleVisibilityCheck() {
    if (_visibilityCheckScheduled || !_applicationVisible) {
      return;
    }
    _visibilityCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      _visibilityCheckScheduled = false;
      if (!mounted || !_applicationVisible) {
        return;
      }
      final RenderObject? renderObject = context.findRenderObject();
      if (renderObject is _LinuxGeometryRenderBox) {
        renderObject.syncGeometry();
      }
      _scheduleVisibilityCheck();
    });
  }

  static bool _isApplicationVisible(AppLifecycleState? state) {
    return state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
  }

  void _setFrameSafely(LinuxWebViewController controller, Rect? frame) {
    unawaited(() async {
      try {
        await controller.setFrame(
          frame ?? Rect.zero,
          visible: frame != null,
          viewId: _viewId,
        );
      } on StateError catch (error) {
        if (!error.toString().contains('disposed')) {
          debugPrint(
            'webview_all_linux: failed to update the WebView frame: $error',
          );
        }
      } catch (error) {
        debugPrint(
          'webview_all_linux: failed to update the WebView frame: $error',
        );
      }
    }());
  }

  void _handleFrameChanged(Rect? frame) {
    if (frame != _frame) {
      _pushFrame(frame);
    }
  }

  /// The view this WebView is drawn in, read when it is built.
  int? _viewId;

  @override
  Widget build(BuildContext context) {
    _viewId = View.maybeOf(context)?.viewId;
    return _LinuxGeometryObserver(
      onFrameChanged: _handleFrameChanged,
      onDetached: () => _pushFrame(null),
      child: _LinuxPage(
        controller: widget.controller,
        shown: _shown,
        drawnSize: () => _frame?.size ?? Size.zero,
      ),
    );
  }
}

/// The page's texture, and the input handed to the page.
class _LinuxPage extends StatefulWidget {
  const _LinuxPage({
    required this.controller,
    required this.shown,
    required this.drawnSize,
  });

  final LinuxWebViewController controller;

  /// Whether the page is seen. One that is not leaves the keyboard alone.
  final ValueListenable<bool> shown;

  /// The size the page is laid out at. Not this widget's when it is drawn
  /// scaled.
  final Size Function() drawnSize;

  @override
  State<_LinuxPage> createState() => _LinuxPageState();
}

class _LinuxPageState extends State<_LinuxPage> {
  final FocusNode _focus = FocusNode(debugLabel: 'LinuxWebView');
  int _buttons = 0;

  /// What the page was last told. The node has lost its focus by [dispose].
  bool _focused = false;

  /// The pixels Flutter scrolls for one step of GDK's scroll delta.
  static const double _scrollStep = 53;

  @override
  void initState() {
    super.initState();
    widget.controller.onTakeFocus = _takeFocus;
    widget.shown.addListener(_syncFocus);
  }

  @override
  void didUpdateWidget(_LinuxPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.onTakeFocus = null;
      widget.controller.onTakeFocus = _takeFocus;
    }
  }

  @override
  void dispose() {
    widget.controller.onTakeFocus = null;
    widget.shown.removeListener(_syncFocus);
    if (_focused) {
      // The page outlives this widget, and would go on taking the window's keys.
      widget.controller.setFocused(false).ignore();
    }
    _focus.dispose();
    super.dispose();
  }

  void _syncFocus() {
    final bool focused = _focus.hasFocus && widget.shown.value;
    if (focused != _focused) {
      _focused = focused;
      widget.controller.setFocused(focused).ignore();
    }
  }

  void _takeFocus(bool forward) {
    if (_focus.hasFocus) {
      forward ? _focus.nextFocus() : _focus.previousFocus();
    }
  }

  void _send(
    String type,
    PointerEvent event, {
    int button = 0,
    Offset scroll = Offset.zero,
    bool stop = false,
  }) {
    final Size box = context.size ?? Size.zero;
    final Size drawn = widget.drawnSize();
    if (box.isEmpty || drawn.isEmpty) {
      return;
    }
    widget.controller
        .sendPointer(
          type,
          Offset(
            event.localPosition.dx * drawn.width / box.width,
            event.localPosition.dy * drawn.height / box.height,
          ),
          button: button,
          buttons: _buttons,
          scroll: scroll,
          stop: stop,
        )
        .ignore();
  }

  /// Sends a press or a release for each button that changed.
  void _sendButtons(PointerEvent event, int buttons) {
    for (final (int flutter, int gdk) in const <(int, int)>[
      (kPrimaryButton, 1),
      (kSecondaryButton, 3),
      (kMiddleMouseButton, 2),
      (kBackMouseButton, 8),
      (kForwardMouseButton, 9),
    ]) {
      if ((buttons ^ _buttons) & flutter != 0) {
        _send(buttons & flutter != 0 ? 'down' : 'up', event, button: gdk);
      }
    }
    _buttons = buttons;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focus,
      onFocusChange: (bool _) => _syncFocus(),
      child: MouseRegion(
        cursor: MouseCursor.uncontrolled,
        onEnter: (PointerEnterEvent event) => _send('enter', event),
        onExit: (PointerExitEvent event) => _send('leave', event),
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (PointerDownEvent event) {
            _focus.requestFocus();
            _sendButtons(event, event.buttons);
          },
          onPointerMove: (PointerMoveEvent event) {
            _sendButtons(event, event.buttons);
            _send('move', event);
          },
          onPointerHover: (PointerHoverEvent event) => _send('move', event),
          onPointerUp: (PointerUpEvent event) => _sendButtons(event, 0),
          onPointerCancel: (PointerCancelEvent event) => _sendButtons(event, 0),
          onPointerSignal: (PointerSignalEvent event) {
            if (event is PointerScrollEvent) {
              GestureBinding.instance.pointerSignalResolver.register(
                event,
                (PointerSignalEvent _) => _send(
                  'scroll',
                  event,
                  scroll: event.scrollDelta / _scrollStep,
                ),
              );
            }
          },
          onPointerPanZoomUpdate: (PointerPanZoomUpdateEvent event) => _send(
            'scroll',
            event,
            scroll: -event.localPanDelta / _scrollStep,
          ),
          onPointerPanZoomEnd: (PointerPanZoomEndEvent event) =>
              _send('scroll', event, stop: true),
          child: ValueListenableBuilder<int?>(
            valueListenable: widget.controller.textureId,
            builder: (BuildContext context, int? id, Widget? _) => id == null
                ? const SizedBox.expand()
                : Texture(textureId: id),
          ),
        ),
      ),
    );
  }
}

class _LinuxGeometryObserver extends SingleChildRenderObjectWidget {
  const _LinuxGeometryObserver({
    required this.onFrameChanged,
    required this.onDetached,
    required Widget child,
  }) : super(child: child);

  final ValueChanged<Rect?> onFrameChanged;
  final VoidCallback onDetached;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _LinuxGeometryRenderBox(
      onFrameChanged: onFrameChanged,
      onDetached: onDetached,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _LinuxGeometryRenderBox renderObject,
  ) {
    renderObject
      ..onFrameChanged = onFrameChanged
      ..onDetached = onDetached;
  }
}

class _LinuxGeometryRenderBox extends RenderProxyBox {
  _LinuxGeometryRenderBox({
    required this.onFrameChanged,
    required this.onDetached,
  });

  ValueChanged<Rect?> onFrameChanged;
  VoidCallback onDetached;

  bool get isEffectivelyPainted {
    RenderObject child = this;
    RenderObject? ancestor = parent;
    while (ancestor != null) {
      if (!ancestor.paintsChild(child)) {
        return false;
      }
      child = ancestor;
      ancestor = ancestor.parent;
    }
    return true;
  }

  RenderView? get _renderView {
    RenderObject root = this;
    RenderObject? ancestor = parent;
    while (ancestor != null) {
      root = ancestor;
      ancestor = ancestor.parent;
    }
    return root is RenderView ? root : null;
  }

  @override
  void detach() {
    onDetached();
    super.detach();
  }

  /// Reports where this box is drawn in its view, or null when no part of it is.
  ///
  /// Called from [paint] and from each already-scheduled Flutter frame, so the
  /// page follows a movement that repaints nothing, and is laid out again once
  /// it is back in sight.
  void syncGeometry() => onFrameChanged(_drawnRect());

  Rect? _drawnRect() {
    if (!attached || size.isEmpty || !isEffectivelyPainted) {
      return null;
    }
    final RenderView? renderView = _renderView;
    final RenderBox? renderRoot = renderView?.child;
    if (renderView == null || renderRoot == null) {
      return null;
    }
    // GTK and RenderView layout both use logical pixels. Targeting the
    // RenderView child deliberately excludes RenderView's root DPR transform.
    final Rect frame = MatrixUtils.transformRect(
      getTransformTo(renderRoot),
      Offset.zero & size,
    );
    if (!frame.isFinite || frame.isEmpty) {
      return null;
    }
    Rect seen = frame.intersect(Offset.zero & renderView.size);
    RenderObject child = this;
    RenderObject? ancestor = parent;
    while (ancestor != null && ancestor != renderView && !seen.isEmpty) {
      final Rect? clip = ancestor.describeApproximatePaintClip(child);
      if (clip != null) {
        seen = seen.intersect(
          MatrixUtils.transformRect(ancestor.getTransformTo(renderRoot), clip),
        );
      }
      child = ancestor;
      ancestor = ancestor.parent;
    }
    return seen.isEmpty ? null : frame;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    syncGeometry();
  }
}
