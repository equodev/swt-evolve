import 'dart:io' show Platform;

import 'package:flutter/services.dart';

bool _refused = false;

/// Whether this desktop window can be made translucent: only the macOS runner can, until it answers
/// that this window cannot (one not created for it).
bool get translucentWindowSupported => !_refused && Platform.isMacOS;

/// Asks the runner to let the desktop show through the window; answers whether it did.
Future<bool> setWindowTranslucent(bool translucent) async {
  try {
    final done = await const MethodChannel('dev.equo.swt/window')
        .invokeMethod<bool>('setTranslucent', {'translucent': translucent});
    if (done == false && translucent) _refused = true;
    return done ?? true;
  } on MissingPluginException {
    _refused = true;
    return false;
  } on PlatformException {
    _refused = true;
    return false;
  }
}
