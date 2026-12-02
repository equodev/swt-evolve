// A mouse click whose press and release reach the framework in one batch, with no microtask
// between them: what the web engine does with a press on a Semantics node, which it holds until
// its release.

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

/// Presses and releases a mouse at [at] in one batch.
void clickInOneBatch(WidgetTester tester, Offset at) {
  final pointer = TestPointer(7, PointerDeviceKind.mouse);
  tester.binding.handlePointerEvent(pointer.addPointer(location: at));
  tester.binding.handlePointerEvent(pointer.down(at));
  tester.binding.handlePointerEvent(pointer.up());
}
