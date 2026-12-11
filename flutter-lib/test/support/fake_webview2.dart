import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_all_windows/src/windows_webview_api.g.dart';
import 'package:webview_all_windows/src/windows_webview_constants.dart';
import 'package:webview_all_windows/src/windows_webview_types.dart' show LoadingState;

/// Answers the Windows plugin as its native side does; `setSize` refuses an empty surface the way
/// WebView2's bridge does (`invalid_surface_size`), and [fail] makes a call fail as the bridge
/// reports a failure.
class FakeWebView2 {
  static const _pigeon = 'com.abandoft.pigeon.webview_all_windows.WindowsWebViewHostApi.';
  static const _codec = WindowsWebViewHostApi.pigeonChannelCodec;

  final List<Size> sizes = [];
  final List<bool> surfaceAttached = [];
  final List<String> loads = [];
  final Map<String, List<Object?>> _failures = {};
  final Map<String, int> _failuresLeft = {};

  /// Makes the later [method] calls fail with [code] and [message]: every one, or the next [times].
  void fail(String method, String code, String message, {int? times}) {
    _failures[method] = [code, message, null];
    if (times != null) _failuresLeft[method] = times;
  }

  /// The native side reporting a page load of [url], in the order WebView2 raises its events.
  Future<void> loadPage(String url) async {
    for (final event in [
      {'type': 'urlChanged', 'value': url},
      {'type': 'loadingStateChanged', 'value': LoadingState.loading.index},
      {'type': 'loadingStateChanged', 'value': LoadingState.navigationCompleted.index},
    ]) {
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
          '$windowsWebViewChannelPrefix/1/events',
          const StandardMethodCodec().encodeSuccessEnvelope(event),
          (_) {});
    }
  }

  Future<ByteData?>? handle(String channel, MessageHandler? handler, ByteData? message) async {
    if (channel.startsWith(_pigeon)) {
      final method = channel.substring(_pigeon.length).split('.').first;
      final args = (_codec.decodeMessage(message) as List<Object?>?) ?? const [];
      return _codec.encodeMessage(_failure(method) ?? _reply(method, args));
    }
    if (channel.contains('webview')) {
      return const StandardMethodCodec().encodeSuccessEnvelope(null);
    }
    return null;
  }

  List<Object?>? _failure(String method) {
    final failure = _failures[method];
    final left = _failuresLeft[method];
    if (failure != null && left != null) {
      if (left <= 1) _failures.remove(method);
      _failuresLeft[method] = left - 1;
    }
    return failure;
  }

  List<Object?> _reply(String method, List<Object?> args) {
    switch (method) {
      case 'createWebView':
        return [WindowsCreateWebViewResult(textureId: 1)];
      case 'setSize':
        final data = args[1]! as WindowsSizeData;
        sizes.add(Size(data.width, data.height));
        if (data.width <= 0 || data.height <= 0) {
          return ['invalid_surface_size', 'The WebView surface size is invalid.', null];
        }
        return [null];
      case 'setSurfaceAttached':
        surfaceAttached.add(args[1]! as bool);
        return [null];
      case 'loadRequest':
        loads.add((args[1]! as WindowsLoadRequestData).url);
        return [null];
      case 'getUserAgent':
        return [''];
      case 'executeScript':
        return ['null'];
      default:
        return [null];
    }
  }
}
