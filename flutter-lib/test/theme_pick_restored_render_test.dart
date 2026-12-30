// A page that is reloaded is handed copies of the small GC renders another page drew. One used as a
// control's ground has to be moved between the variants as the page that drew it moved it, which
// depends on the theme pick it was drawn under, not on the one in force when the copy arrives.

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/main.dart' show registerImagePixelsListener, registerImageRestoreListener;
import 'package:swtflutter/src/comm/comm_ws.dart';
import 'package:swtflutter/src/comm/comm_frame.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/impl/utils/image_utils.dart';
import 'package:swtflutter/src/impl/utils/theme_mode_override.dart';
import 'support/channels.dart' as channels;

ThemeData _theme(Color surface, Color onSurface, Brightness brightness) => ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue, brightness: brightness)
        .copyWith(surface: surface, onSurface: onSurface));

const _size = 8;
const _lightGround = Color(0xFFF9F9F9);
const _darkGround = Color(0xFF1E1F22);

final Matcher _isDark =
    predicate<Color>((c) => HSLColor.fromColor(c).lightness < 0.25, 'a dark ground');
final Matcher _isLight =
    predicate<Color>((c) => HSLColor.fromColor(c).lightness > 0.85, 'a light ground');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final dark = _theme(_darkGround, const Color(0xFFDFE1E5), Brightness.dark);
  final light = _theme(Colors.white, const Color(0xFF1F1F1F), Brightness.light);
  var nextRef = 886001;

  void reset() {
    setAppColorRemap(null, null);
    setAppGroundRemap(null, null);
  }

  setUp(() {
    reset();
    registerImagePixelsListener();
    registerImageRestoreListener();
  });
  tearDown(() {
    reset();
    EquoCommBase.sendObserverForTesting = null;
  });

  Uint8List refBytes(int ref) => (ByteData(8)..setInt64(0, ref, Endian.big)).buffer.asUint8List();

  void receive(String channel, List<int> body) => EquoCommService.commForTesting
      .receiveBinary(channels.frame(channel, Uint8List.fromList(body)));

  /// A render of [colour] drawn now.
  int draw(Color colour) {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 8, 8), Paint()..color = colour);
    final ref = nextRef++;
    ImageUtils.registerRemotePicture(ref, recorder.endRecording(), _size, _size);
    return ref;
  }

  /// What this page answers when Java reads the render behind [ref].
  Future<Uint8List> readBack(int ref) {
    final answered = Completer<Uint8List>();
    EquoCommBase.sendObserverForTesting = (channel, payload) {
      if (channel == 'Image/$ref/pixelsResult') answered.complete(payload as Uint8List);
    };
    receive('Image/requestPixels', refBytes(ref));
    return answered.future.timeout(const Duration(seconds: 5));
  }

  /// This page forgets [ref], as a new one holds nothing, and is handed [copy] of it.
  Future<void> reload(int ref, Uint8List copy) async {
    ImageUtils.releaseRemoteImage(ref);
    await Future<void>.delayed(Duration.zero);
    expect(ImageUtils.hasRemoteImage(ref), isFalse);
    receive('Image/restoreRender', [...refBytes(ref), ...copy]);
    for (var i = 0; i < 100 && !ImageUtils.hasRemoteImage(ref); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  Future<Color> shownAsGround(int ref) async {
    final shown = (await ImageUtils.decodeGroundImage(VImage()
      ..remoteRef = ref
      ..width = _size
      ..height = _size))!;
    final bytes = (await shown.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
    shown.dispose();
    return Color.fromARGB(bytes.getUint8(3), bytes.getUint8(0), bytes.getUint8(1), bytes.getUint8(2));
  }

  /// Checks the ground is [expected] on the page that drew it and on two reloads of it, each handed
  /// the copy read from the first.
  Future<void> expectKept(int ref, Uint8List copy, Matcher expected) async {
    final first = await shownAsGround(ref);
    expect(first, expected, reason: 'on the page that drew it');
    for (final page in ['the reloaded page', 'the page reloaded again']) {
      await reload(ref, copy);
      expect(await shownAsGround(ref), first, reason: 'on $page');
    }
    ImageUtils.releaseRemoteImage(ref);
  }

  testWidgets('a light ground drawn before a dark pick is still dark after a reload', (tester) async {
    await tester.runAsync(() async {
      final ref = draw(_lightGround);
      final copy = await readBack(ref);
      setAppGroundRemap(light, dark);
      await expectKept(ref, copy, _isDark);
    });
  });

  testWidgets('a dark ground drawn before a light pick is still light after a reload', (tester) async {
    await tester.runAsync(() async {
      final ref = draw(_darkGround);
      final copy = await readBack(ref);
      setAppGroundRemap(dark, light);
      await expectKept(ref, copy, _isLight);
    });
  });

  testWidgets('a ground redrawn after the pick stays as drawn after a reload', (tester) async {
    await tester.runAsync(() async {
      setAppGroundRemap(light, dark);
      for (final (colour, expected) in [(_darkGround, _isDark), (_lightGround, _isLight)]) {
        final ref = draw(colour);
        await expectKept(ref, await readBack(ref), expected);
      }
    });
  });

  testWidgets('a ground drawn under a dark pick is light after light is back and a reload',
      (tester) async {
    await tester.runAsync(() async {
      setAppGroundRemap(light, dark);
      final ref = draw(_darkGround);
      final copy = await readBack(ref);
      setAppGroundRemap(null, light);
      await expectKept(ref, copy, _isLight);
    });
  });

  testWidgets('a copy read from a reloaded page keeps the pick of the page that drew it',
      (tester) async {
    await tester.runAsync(() async {
      final ref = draw(_lightGround);
      final copy = await readBack(ref);
      setAppGroundRemap(light, dark);
      await reload(ref, copy);
      await expectKept(ref, await readBack(ref), _isDark);
    });
  });
}
