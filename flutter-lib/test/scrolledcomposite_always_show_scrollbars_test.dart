// ScrolledComposite.setAlwaysShowScrollBars: a bar whose content fits is hidden by default and shown
// when the application asks for it, and one whose content does not fit is always shown.

import 'dart:math' show max;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/scrollbar.dart';
import 'package:swtflutter/src/gen/scrolledcomposite.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/utils/steady_scrollbar.dart';

const _width = 200;
const _height = 150;

/// Every widget gets an id of its own: the client keeps the state of an id it has seen.
int _lastId = 0;

VRectangle _rect(int w, int h) => VRectangle()
  ..x = 0
  ..y = 0
  ..width = w
  ..height = h;

/// [alwaysShow] is null when Java never sent the property, which is how its default arrives. The
/// content fills Java's client area, which leaves room for the bars asked for.
VScrolledComposite _scrolled({
  required bool? alwaysShow,
  required int contentSize,
  int bars = SWT.H_SCROLL | SWT.V_SCROLL,
  int border = SWT.NONE,
}) =>
    VScrolledComposite()
      ..id = ++_lastId
      ..style = bars | border
      ..enabled = true
      ..alwaysShowScrollBars = alwaysShow
      ..expandHorizontal = true
      ..expandVertical = true
      ..minWidth = contentSize
      ..minHeight = contentSize
      ..bounds = _rect(_width, _height)
      ..content = (VComposite()
        ..id = ++_lastId
        ..style = SWT.NONE
        ..enabled = true
        ..bounds = _rect(
            max(contentSize, _width - (alwaysShow == true && bars & SWT.V_SCROLL != 0 ? 17 : 0)),
            max(contentSize, _height - (alwaysShow == true && bars & SWT.H_SCROLL != 0 ? 17 : 0)))
        ..children = [
          VComposite()
            ..id = ++_lastId
            ..style = SWT.NONE
            ..enabled = true
            ..bounds = _rect(60, 40),
        ]);

Future<void> _pump(WidgetTester tester, VScrolledComposite value) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: Align(
      alignment: Alignment.topLeft,
      child: RepaintBoundary(
        key: const ValueKey('shot'),
        child: SizedBox(
          width: _width.toDouble(),
          height: _height.toDouble(),
          child: ScrolledCompositeSwt<VScrolledComposite>(key: ValueKey(value.id), value: value),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

/// Whether a bar is drawn at the bottom and at the right edge.
Future<({bool horizontal, bool vertical})> _bars(WidgetTester tester) async {
  final boundary =
      tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    int pixel(int x, int y) => bytes.getUint32((y * image.width + x) * 4);
    final shown = (
      horizontal: pixel(30, _height - 6) != pixel(30, _height ~/ 2),
      vertical: pixel(_width - 6, 30) != pixel(_width ~/ 2, 30),
    );
    image.dispose();
    return shown;
  }))!;
}

const _both = (horizontal: true, vertical: true);
const _none = (horizontal: false, vertical: false);

void main() {
  final macOS = TargetPlatformVariant.only(TargetPlatform.macOS);

  for (final border in [SWT.NONE, SWT.BORDER]) {
    final name = border == SWT.BORDER ? 'with a border' : 'without a border';

    testWidgets('$name, content that fits shows the bars only when asked', (tester) async {
      await _pump(tester, _scrolled(alwaysShow: null, contentSize: 100, border: border));
      expect(await _bars(tester), _none);
      await _pump(tester, _scrolled(alwaysShow: false, contentSize: 100, border: border));
      expect(await _bars(tester), _none);
      await _pump(tester, _scrolled(alwaysShow: true, contentSize: 100, border: border));
      expect(await _bars(tester), _both);
    }, variant: macOS);

    testWidgets('$name, content that does not fit shows the bars in any case', (tester) async {
      for (final alwaysShow in [null, false, true]) {
        await _pump(tester, _scrolled(alwaysShow: alwaysShow, contentSize: 400, border: border));
        expect(await _bars(tester), _both, reason: 'alwaysShow $alwaysShow');
      }
    }, variant: macOS);
  }

  testWidgets('only the bars the style has are shown', (tester) async {
    await _pump(tester, _scrolled(alwaysShow: true, contentSize: 100, bars: SWT.V_SCROLL));
    expect(await _bars(tester), (horizontal: false, vertical: true));
    await _pump(tester, _scrolled(alwaysShow: true, contentSize: 100, bars: SWT.H_SCROLL));
    expect(await _bars(tester), (horizontal: true, vertical: false));
  }, variant: macOS);

  testWidgets('without content the bars are shown when asked', (tester) async {
    await _pump(tester, _scrolled(alwaysShow: true, contentSize: 300)..content = null);
    expect(await _bars(tester), _both);
    await _pump(tester, _scrolled(alwaysShow: null, contentSize: 300)..content = null);
    expect(await _bars(tester), _none);
  }, variant: macOS);

  testWidgets('without content a bar Java keeps visible stays when no longer asked for', (tester) async {
    final value = _scrolled(alwaysShow: false, contentSize: 300)
      ..content = null
      ..verticalBar = (VScrollBar()
        ..id = ++_lastId
        ..visible = true);
    await _pump(tester, value);
    expect(await _bars(tester), (horizontal: false, vertical: true));
  }, variant: macOS);

  testWidgets('the content leaves room for the bars asked for, whether or not it scrolls', (tester) async {
    Size view() => tester.getSize(find.byType(SingleChildScrollView).last);
    const whole = Size(200, 150);
    await _pump(tester, _scrolled(alwaysShow: null, contentSize: 100));
    expect(view(), whole);
    for (final contentSize in [100, 190, 400]) {
      await _pump(tester, _scrolled(alwaysShow: true, contentSize: contentSize));
      final horizontal = tester.state<ScrollableState>(find.byType(Scrollable).last).position;
      final vertical = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      expect(Size(horizontal.viewportDimension, vertical.viewportDimension), const Size(200 - 17, 150 - 17),
          reason: 'content $contentSize');
      expect(horizontal.maxScrollExtent, contentSize > 183 ? contentSize - 183 : 0);
    }
    await _pump(tester, _scrolled(alwaysShow: true, contentSize: 100, bars: SWT.V_SCROLL));
    expect(view(), const Size(200 - 17, 150));
  }, variant: macOS);

  testWidgets('a scroll inside the content does not paint the bars again', (tester) async {
    for (final controller in [null, ScrollController()]) {
      if (controller != null) addTearDown(controller.dispose);
      final inner = ScrollController();
      addTearDown(inner.dispose);
      await tester.pumpWidget(MaterialApp(
        home: FullScrollbars(
          vertical: controller,
          child: RepaintBoundary(
            child: ListView.builder(
              controller: inner,
              itemCount: 500,
              itemBuilder: (_, i) => SizedBox(height: i.isEven ? 20 : 60),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final bars = tester.renderObject(
          find.descendant(of: find.byType(FullScrollbars), matching: find.byType(CustomPaint)).first);
      var painted = false;
      for (var offset = 100.0; offset <= 1000; offset += 100) {
        inner.jumpTo(offset);
        await tester.pump(null, EnginePhase.compositingBits);
        painted |= bars.debugNeedsPaint;
        await tester.pump();
        painted |= bars.debugNeedsPaint;
      }
      expect(painted, isFalse, reason: controller == null ? 'no bar asked for' : 'the bar asked for stays');
    }
  }, variant: macOS);

  testWidgets('a bar follows its content past the view and back', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final contentHeight = ValueNotifier<double>(50);
    addTearDown(contentHeight.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: const ValueKey('shot'),
          child: SizedBox(
            width: _width.toDouble(),
            height: _height.toDouble(),
            child: FullScrollbars(
              vertical: controller,
              child: RepaintBoundary(
                child: SingleChildScrollView(
                  controller: controller,
                  child: ValueListenableBuilder(
                    valueListenable: contentHeight,
                    builder: (_, height, __) => SizedBox(height: height),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect((await _bars(tester)).vertical, isTrue);

    contentHeight.value = 500;
    await tester.pumpAndSettle();
    expect((await _bars(tester)).vertical, isFalse, reason: 'its own scroll bar draws it now');

    contentHeight.value = 50;
    await tester.pumpAndSettle();
    expect((await _bars(tester)).vertical, isTrue);
  }, variant: macOS);
}
