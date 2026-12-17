// Every test starts against a fresh client.
//
// A widget's state now lives in the registry rather than in the State that renders it, and it
// deliberately outlives that State - a hidden subtree has to keep receiving. In one process running
// many tests, that means state registered under `Label/9` by one test would still be there when the
// next test mounts its own `Label/9`, and the second test would render the first one's widget.
//
// So the registry is emptied between tests, which is what a new client is. The delivery gate goes
// with it: what a client last saw is only meaningful about the values it saw them on. So do the
// image caches and the asset bundle's: they hold futures created in the previous test's fake-async
// zone, which never complete in the next one and leave its image loading forever. And so does the
// display config (flags, light/dark, color scheme), which drawing outside a build reads. And so do
// the focus requests: one a test left pending, or gave back as its field went away, would be
// claimed by the next test's widget of the same id. And so do the frames a test recorded as sent,
// which a later test reading what it sent would read too. And so does the count of frames being
// applied: a test that ends with a drain scheduled in its fake-async zone would leave every later
// wait for an apply hanging. And so does the verdict on the drag in flight: a drag a test left
// refused would keep every later test's drops from reaching their targets. And so does the
// `assets_path` the icon replacements resolved: a test that pointed it at a directory it then
// deleted would leave the next test loading icons from a path that is gone. And so do the menus
// waiting for Java's `shown`: an answer a test never gave would go to the next test's opener.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/comm/comm_frame.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/comm/delivery_gate.dart';
import 'package:swtflutter/src/comm/v_registry.dart';
import 'package:swtflutter/src/impl/assets_manager.dart';
import 'package:swtflutter/src/impl/focus_requests.dart';
import 'package:swtflutter/src/impl/menu_evolve.dart';
import 'package:swtflutter/src/impl/utils/image_utils.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/impl/utils/dnd_session.dart';
import 'package:swtflutter/src/impl/widget_ops.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // As the app does before any frame arrives: a frame for a widget not created yet is held for it
  // only when its kind is listening.
  registerWidgetOps();
  setUp(() {
    VRegistry.instance.clear();
    deliveryGate.reset();
    ImageUtils.clearCache();
    rootBundle.clear();
    resetConfigFlags();
    FocusRequests.instance.reset();
    EquoCommService.commForTesting.clearSentFrames();
    EquoCommBase.resetForTesting();
    DragStartVeto.reset();
    AssetsManager.resetForTesting();
    MenuImpl.forgetAwaitingShown();
  });
  await testMain();
}
