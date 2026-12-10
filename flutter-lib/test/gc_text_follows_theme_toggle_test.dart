// Text a GC paints in an application colour takes the colour the light/dark button moves it to,
// paint after paint: a style built for the colour before the switch is not handed back after it.


import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/comm/tagged_values.dart';
import 'package:swtflutter/src/gen/color.dart';
import 'package:swtflutter/src/gen/font.dart';
import 'package:swtflutter/src/gen/fontdata.dart';
import 'package:swtflutter/src/gen/gc.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/gcdrawer_evolve.dart';
import 'package:swtflutter/src/impl/utils/theme_mode_override.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'support/channels.dart' as channels;

ThemeData _theme(Color surface, Color onSurface, Brightness brightness) => ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue, brightness: brightness)
        .copyWith(surface: surface, onSurface: onSurface));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final dark = _theme(const Color(0xFF1E1F22), const Color(0xFFDFE1E5), Brightness.dark);
  final light = _theme(Colors.white, const Color(0xFF1F1F1F), Brightness.light);
  const linkGrey = Color(0xFFAAAAAA);
  var nextId = 1532001;

  setUp(resetConfigFlags);
  tearDown(() {
    setAppColorRemap(null, null);
    resetConfigFlags();
  });

  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  /// Paints one string in [linkGrey] with a new GC, as a double-buffered control does on every
  /// paint, and returns the colour it was painted in.
  Future<Color?> paintedColor() async {
    final id = nextId++;
    final state = VGC.empty()
      ..id = id
      ..foreground = (VColor()
        ..alpha = 255
        ..red = 0xAA
        ..green = 0xAA
        ..blue = 0xAA)
      ..font = (VFont()
        ..fontData = [
          VFontData()
            ..name = 'System'
            ..height = 11
            ..style = 0
        ]);
    final drawer = GCDrawer.embedded(state, onShapesUpdated: (_) {});
    addTearDown(drawer.dispose);
    drawer.onDrawTextStringintintint(VGCDrawTextStringintintint()
      ..string = 'All'
      ..x = 2
      ..y = 2
      ..flags = 6);
    EquoCommService.commForTesting
        .receiveBinary(channels.frame('GC/$id/gcDispose', TaggedValues.encode({'fullRepaint': true})));
    await settle();
    return drawer.shapes.whereType<TextShape>().single.style.color;
  }

  test('text painted after the light/dark button is in the moved colour, not the one before', () async {
    setAppColorRemap(null, dark);
    expect(await paintedColor(), linkGrey);

    setAppColorRemap(dark, light);
    expect(await paintedColor(), remapAppColor(linkGrey));

    setAppColorRemap(null, dark);
    expect(await paintedColor(), linkGrey);
  });
}
