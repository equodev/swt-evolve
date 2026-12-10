// A shell Java presents as a notification (p2's Updates Available popup) is drawn as a toast card
// that slides in as it opens and out however it closes, hidden or disposed; with animations off
// it appears and goes at once.

import 'dart:typed_data';
import 'dart:ui' show AccessibilityFeatures;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/v_registry.dart';
import 'package:swtflutter/src/comm/widget_wire.dart';
import 'package:swtflutter/src/gen/display.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/shell.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/widgets.dart';
import 'package:swtflutter/src/gen/widgets.dart' as gen;
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/dialog_frame.dart';
import 'package:swtflutter/src/impl/notification_card.dart';
import 'package:swtflutter/src/impl/display_evolve.dart';
import 'package:swtflutter/src/impl/utils/widget_utils.dart' show ParentBackgroundScope;
import 'package:swtflutter/src/impl/widget_config.dart';
import 'package:swtflutter/src/theme/theme_extensions/display_theme_extension.dart';
import 'package:swtflutter/src/theme/theme_extensions/toast_theme_extension.dart';

import 'delivery/support/deliver.dart' show encodeFrame, encodeRecord;

const _viewport = Size(1280, 800);

class _NoAnimations implements AccessibilityFeatures {
  const _NoAnimations();

  @override
  bool get disableAnimations => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => false;
}

void _visible(WidgetWireWriter w, bool visible) => w
  ..key(WireKey.k_Control_visible)
  ..u8(visible ? 2 : 1);

/// A workbench shell and a notification shell over it. Each test has its own ids: the registry
/// keeps the last record of every holder across [VRegistry.clear].
class _Session {
  _Session(this.displayId)
      : mainId = displayId * 1000 + 1,
        popupId = displayId * 1000 + 2;

  final int displayId;
  final int mainId;
  final int popupId;

  Uint8List mainWhole(int stamp) => encodeRecord(wireWhole, (w) {
        w
          ..varint(WireType.shell * 2 + 1)
          ..int32(mainId)
          ..varint(stamp)
          ..key(WireKey.k_Control_bounds)
          ..rect(0, 0, _viewport.width.toInt(), _viewport.height.toInt());
        _visible(w, true);
        w
          ..key(WireKey.k_Decorations_text)
          ..string('Workbench')
          ..key(WireKey.k_Widget_style)
          ..int32(SWT.SHELL_TRIM);
      });

  /// The popup; with [notification] false it is a plain ON_TOP | TOOL shell, as a tooltip is.
  Uint8List popupWhole(int stamp,
          {Rect bounds = const Rect.fromLTWH(900, 640, 360, 120),
          int? alpha,
          bool notification = true,
          int style = SWT.ON_TOP | SWT.TOOL | SWT.NO_TRIM}) =>
      encodeRecord(wireWhole, (w) {
        w
          ..varint(WireType.shell * 2 + 1)
          ..int32(popupId)
          ..varint(stamp)
          ..key(WireKey.k_Control_bounds)
          ..rect(bounds.left.toInt(), bounds.top.toInt(), bounds.width.toInt(), bounds.height.toInt());
        _visible(w, true);
        if (alpha != null) {
          w
            ..key(WireKey.k_Shell_alpha)
            ..int32(alpha);
        }
        w
          ..key(WireKey.k_Decorations_text)
          ..string('Updates Available')
          ..key(WireKey.k_Widget_style)
          ..int32(style);
        if (notification) {
          w
            ..key(WireKey.k_Shell_presentation)
            ..int32(DialogPresentation.notification);
        }
      });

  /// A modal dialog over the workbench.
  int get dialogId => displayId * 1000 + 3;

  Uint8List dialogWhole(int stamp) => encodeRecord(wireWhole, (w) {
        w
          ..varint(WireType.shell * 2 + 1)
          ..int32(dialogId)
          ..varint(stamp)
          ..key(WireKey.k_Control_bounds)
          ..rect(300, 200, 320, 160);
        _visible(w, true);
        w
          ..key(WireKey.k_Decorations_text)
          ..string('Save changes?')
          ..key(WireKey.k_Widget_style)
          ..int32(SWT.DIALOG_TRIM | SWT.APPLICATION_MODAL);
      });

  /// The notification hidden or shown by a change on its own record, on top of the state the client holds.
  Uint8List popupHidden({bool visible = false}) => encodeRecord(wireChange, (w) {
        final base = (VRegistry.instance.valueOn('Shell/$popupId') as VShell).seq;
        w
          ..varint(WireType.shell * 2 + 1)
          ..int32(popupId)
          ..varint(base + 1)
          ..varint(1);
        _visible(w, visible);
      });

  /// The notification's alpha set by a change on its own record, as a fade job does.
  Uint8List popupAlpha(int alpha) => encodeRecord(wireChange, (w) {
        final base = (VRegistry.instance.valueOn('Shell/$popupId') as VShell).seq;
        w
          ..varint(WireType.shell * 2 + 1)
          ..int32(popupId)
          ..varint(base + 1)
          ..varint(1)
          ..key(WireKey.k_Shell_alpha)
          ..int32(alpha);
      });

  /// The display's record listing [shells].
  Uint8List display(int stamp, List<int> shells) => encodeRecord(wireHolder, (w) {
        w
          ..varint(WireType.display * 2 + 1)
          ..int32(displayId)
          ..varint(stamp)
          ..key(WireKey.k_Display_shells)
          ..varint(shells.length + 1);
        for (final id in shells) {
          w.ref(id);
        }
        w
          ..key(WireKey.k_Display_mainShellId)
          ..int64(mainId);
      });

  Finder get card => find.byKey(ValueKey('notificationCard.$popupId'));
}

double _opacity(WidgetTester tester, Finder card) =>
    tester.widget<FadeTransition>(find.ancestor(of: card, matching: find.byType(FadeTransition)).first).opacity.value;

bool _ignoresInput(WidgetTester tester, Finder card) => tester
    .widgetList<IgnorePointer>(find.ancestor(of: card, matching: find.byType(IgnorePointer)))
    .any((w) => w.ignoring);

void main() {
  setUp(() {
    resetConfigFlags();
    applyConfigFlags(ConfigFlags()..modern_dialogs = true);
  });
  tearDown(() {
    resetConfigFlags();
    VRegistry.instance.clear();
  });

  Future<void> open(WidgetTester tester, _Session s,
      {Rect? bounds,
      ThemeMode theme = ThemeMode.light,
      int? alpha,
      bool notification = true,
      int style = SWT.ON_TOP | SWT.TOOL | SWT.NO_TRIM}) async {
    tester.view.physicalSize = _viewport;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final popup = bounds == null
        ? s.popupWhole(11, alpha: alpha, notification: notification, style: style)
        : s.popupWhole(11, bounds: bounds, alpha: alpha, notification: notification, style: style);
    VRegistry.instance.applyWire(encodeFrame([s.mainWhole(10), popup, s.display(12, [s.mainId, s.popupId])]));
    await tester.pumpWidget(EvolveApp(
      theme: theme,
      contentWidget: DisplaySwt(value: VDisplay()..id = s.displayId),
    ));
  }

  testWidgets('a notification card takes the toast look of the dark theme too', (tester) async {
    BoxDecoration cardIn(ThemeMode mode, _Session s) {
      final toast = Theme.of(tester.element(s.card)).extension<ToastThemeExtension>()!;
      final look = tester.widget<Container>(s.card).decoration! as BoxDecoration;
      expect((look.border! as Border).top.color, toast.borderColor, reason: '$mode: the toast border');
      expect(look.boxShadow!.single.color, toast.shadowColor, reason: '$mode: the toast shadow');
      return look;
    }

    final light = _Session(45);
    await open(tester, light);
    await tester.pumpAndSettle();
    final lightLook = cardIn(ThemeMode.light, light);
    await tester.pumpWidget(const SizedBox());

    final dark = _Session(46);
    await open(tester, dark, theme: ThemeMode.dark);
    await tester.pumpAndSettle();
    final darkLook = cardIn(ThemeMode.dark, dark);
    expect(darkLook.color, isNot(lightLook.color), reason: 'the dark card is drawn on the dark background');
    expect((darkLook.border! as Border).top.color, isNot((lightLook.border! as Border).top.color));
  });

  testWidgets('an ON_TOP | TOOL notification is drawn on the card surface, a tooltip shell on the tooltip colour',
      (tester) async {
    Finder scopeOn(Color c) => find.byWidgetPredicate((w) => w is ParentBackgroundScope && w.background == c);

    for (final (mode, id) in [(ThemeMode.light, 47), (ThemeMode.dark, 48)]) {
      final s = _Session(id);
      await open(tester, s, theme: mode);
      await tester.pumpAndSettle();
      final display = Theme.of(tester.element(s.card)).extension<DisplayThemeExtension>()!;
      final look = tester.widget<Container>(s.card).decoration! as BoxDecoration;
      expect(look.color, display.dialogBackgroundColor, reason: '$mode: the card surface, as on any other card');
      expect(scopeOn(display.tooltipShellBackgroundColor), findsNothing, reason: '$mode: no tooltip colour inside');
      await tester.pumpWidget(const SizedBox());
    }

    final tip = _Session(49);
    await open(tester, tip, notification: false);
    await tester.pumpAndSettle();
    final display = Theme.of(tester.element(find.byType(DisplaySwt))).extension<DisplayThemeExtension>()!;
    expect(tip.card, findsNothing);
    expect(scopeOn(display.tooltipShellBackgroundColor), findsOneWidget, reason: 'a tooltip shell keeps its colour');
  });

  testWidgets('a JFace ToolTip shell is drawn as the notification card in the tooltip colour', (tester) async {
    const jfaceToolTip = SWT.ON_TOP | SWT.TOOL | SWT.NO_FOCUS;
    Finder tooltipCard(_Session s) => find.byKey(ValueKey('tooltipCard.${s.popupId}'));

    for (final (mode, id) in [(ThemeMode.light, 50), (ThemeMode.dark, 51)]) {
      final s = _Session(id);
      await open(tester, s, theme: mode, notification: false, style: jfaceToolTip);
      await tester.pumpAndSettle();
      final theme = Theme.of(tester.element(tooltipCard(s)));
      final toast = theme.extension<ToastThemeExtension>()!;
      final look = tester.widget<Container>(tooltipCard(s)).decoration! as BoxDecoration;
      expect(look.color, theme.extension<DisplayThemeExtension>()!.tooltipShellBackgroundColor, reason: '$mode');
      expect(look.borderRadius, BorderRadius.circular(toast.borderRadius), reason: '$mode: the card corners');
      expect((look.border! as Border).top.color, toast.borderColor, reason: '$mode: the card border');
      expect(look.boxShadow!.single.color, toast.shadowColor, reason: '$mode: the card shadow');
      await tester.pumpWidget(const SizedBox());
    }

    final trimless = _Session(52);
    await open(tester, trimless, notification: false);
    await tester.pumpAndSettle();
    expect(tooltipCard(trimless), findsNothing, reason: 'a NO_TRIM shell draws no frame of its own');
    await tester.pumpWidget(const SizedBox());

    applyConfigFlags(ConfigFlags()..modern_dialogs = false);
    final classic = _Session(53);
    await open(tester, classic, notification: false, style: jfaceToolTip);
    await tester.pumpAndSettle();
    expect(tooltipCard(classic), findsNothing, reason: 'without modern dialogs a shell keeps its frame');
  });

  testWidgets('a JFace ToolTip card draws the border width the shell frame leaves around its body',
      (tester) async {
    const jfaceToolTip = SWT.ON_TOP | SWT.TOOL | SWT.NO_FOCUS;
    final s = _Session(54);
    tester.view.physicalSize = _viewport;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    VRegistry.instance.applyWire(encodeFrame([
      s.mainWhole(10),
      s.popupWhole(11, notification: false, style: jfaceToolTip),
      s.display(12, [s.mainId, s.popupId]),
    ]));
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: Builder(builder: (context) {
        final theme = Theme.of(context);
        final display = theme.extension<DisplayThemeExtension>()!;
        final toast = theme.extension<ToastThemeExtension>()!;
        return Theme(
          data: theme.copyWith(extensions: [
            ...theme.extensions.values.where((e) => e is! DisplayThemeExtension),
            display.copyWith(dialogBorderWidth: toast.borderWidth + 2),
          ]),
          child: DisplaySwt(value: VDisplay()..id = s.displayId),
        );
      }),
    ));
    await tester.pumpAndSettle();
    final card = find.byKey(ValueKey('tooltipCard.${s.popupId}'));
    final display = Theme.of(tester.element(card)).extension<DisplayThemeExtension>()!;
    final look = tester.widget<Container>(card).decoration! as BoxDecoration;
    expect((look.border! as Border).top.width, display.dialogBorderWidth);
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('the default theme fills a tooltip a tone apart from its surface, ${mode.name}', (tester) async {
      late ThemeData theme;
      await tester.pumpWidget(EvolveApp(
        theme: mode,
        contentWidget: Builder(builder: (context) {
          theme = Theme.of(context);
          return const SizedBox();
        }),
      ));
      // Java's twin is COLOR_INFO_BACKGROUND, which a hover page fills its content with.
      const fill = {ThemeMode.light: Color(0xFFF6F6F6), ThemeMode.dark: Color(0xFF2C2D30)};
      const surface = {ThemeMode.light: Color(0xFFFFFFFF), ThemeMode.dark: Color(0xFF1E1F22)};
      expect(theme.extension<DisplayThemeExtension>()!.tooltipShellBackgroundColor, fill[mode]);
      expect(theme.colorScheme.surface, surface[mode]);
    });
  }

  testWidgets('a Display builds under a theme with no toast look', (tester) async {
    final s = _Session(41);
    VRegistry.instance.applyWire(encodeFrame([s.mainWhole(10), s.display(12, const [])]));
    await tester.pumpWidget(MaterialApp(theme: ThemeData(), home: DisplaySwt(value: VDisplay()..id = s.displayId)));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a notification is drawn as a card that slides in as it opens', (tester) async {
    final s = _Session(31);
    await open(tester, s);
    expect(s.card, findsOneWidget);
    final start = tester.getTopLeft(s.card);
    expect(_opacity(tester, s.card), lessThan(0.5), reason: 'it fades in, not drawn whole at once');
    await tester.pumpAndSettle();
    expect(_opacity(tester, s.card), 1.0);
    expect(tester.getTopLeft(s.card).dx, lessThan(start.dx), reason: 'it slides in from the window side');
  });

  testWidgets('a notification popup fading in through its alpha is drawn whole while it slides', (tester) async {
    // JFace's and Mylyn's popups open at alpha 0 and raise it from a job.
    final s = _Session(37);
    await open(tester, s, alpha: 0);
    await tester.pumpAndSettle();
    final alphas = tester
        .widgetList<Opacity>(find.ancestor(of: s.card, matching: find.byType(Opacity)))
        .map((o) => o.opacity);
    expect(alphas, everyElement(1.0));
    expect(_opacity(tester, s.card), 1.0);
  });

  testWidgets('a notification popup slides out as its alpha starts to fall, and back in if it rises', (tester) async {
    // JFace's closeFade lowers the alpha from a job and closes the shell only once it reaches 0.
    final s = _Session(39);
    await open(tester, s, alpha: 0);
    for (final alpha in [15, 120, 255]) {
      VRegistry.instance.applyWire(encodeFrame([s.popupAlpha(alpha)]));
      await tester.pump(const Duration(milliseconds: 80));
    }
    await tester.pumpAndSettle();
    expect(_opacity(tester, s.card), 1.0);

    for (final alpha in [235, 215]) {
      VRegistry.instance.applyWire(encodeFrame([s.popupAlpha(alpha)]));
      await tester.pump(const Duration(milliseconds: 80));
    }
    await tester.pump(const Duration(milliseconds: 90));
    expect(_opacity(tester, s.card), allOf(greaterThan(0.0), lessThan(1.0)), reason: 'it slides out from the second falling step');
    expect(_ignoresInput(tester, s.card), isTrue);
    await tester.pumpAndSettle();
    expect(_opacity(tester, s.card), 0.0);

    // The mouse over it: the popup fades back in.
    VRegistry.instance.applyWire(encodeFrame([s.popupAlpha(255)]));
    await tester.pumpAndSettle();
    expect(_opacity(tester, s.card), 1.0);
    expect(_ignoresInput(tester, s.card), isFalse);
  });

  testWidgets('a notification whose alpha is set lower once stays shown', (tester) async {
    // An application giving its popup a fixed translucency, not a fade.
    final s = _Session(43);
    await open(tester, s);
    await tester.pumpAndSettle();
    VRegistry.instance.applyWire(encodeFrame([s.popupAlpha(230)]));
    await tester.pumpAndSettle();
    expect(_opacity(tester, s.card), 1.0);
    expect(_ignoresInput(tester, s.card), isFalse);
  });

  testWidgets('a notification under a theme with no toast look is drawn as a plain shell', (tester) async {
    final s = _Session(45);
    tester.view.physicalSize = _viewport;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    VRegistry.instance.applyWire(encodeFrame([s.mainWhole(10), s.popupWhole(11), s.display(12, [s.mainId, s.popupId])]));
    await tester.pumpWidget(EvolveApp(
      theme: ThemeMode.light,
      contentWidget: Builder(builder: (context) {
        final theme = Theme.of(context);
        return Theme(
          data: theme.copyWith(extensions: theme.extensions.values.where((e) => e is! ToastThemeExtension)),
          child: DisplaySwt(value: VDisplay()..id = s.displayId),
        );
      }),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(s.card, findsNothing);
    expect(find.byType(NotificationSlide), findsNothing);
  });

  testWidgets('a notification placed against the window corner shows its whole card', (tester) async {
    final s = _Session(35);
    await open(tester, s, bounds: Rect.fromLTWH(_viewport.width - 360, _viewport.height - 120, 360, 120));
    await tester.pumpAndSettle();
    final card = tester.getRect(s.card);
    expect(card.right, lessThanOrEqualTo(_viewport.width));
    expect(card.bottom, lessThanOrEqualTo(_viewport.height));
  });

  testWidgets('a notification near the window corner keeps the toast margin through its whole slide', (tester) async {
    // Past the corner, as when Java placed it from a client area larger than the window, and
    // 20 px inside it, as once the window's size is known: the card lands in the same place.
    final placements = [
      Rect.fromLTWH(_viewport.width - 200, _viewport.height - 40, 280, 90),
      Rect.fromLTWH(_viewport.width - 300, _viewport.height - 110, 280, 90),
    ];
    for (var i = 0; i < placements.length; i++) {
      final s = _Session(37 + i);
      await open(tester, s, bounds: placements[i]);
      final toast = Theme.of(tester.element(s.card)).extension<ToastThemeExtension>()!;
      for (var step = 0; step < 12; step++) {
        expect(_viewport.height - tester.getRect(s.card).bottom, toast.margin.bottom,
            reason: 'placement $i, step $step: the bottom margin');
        await tester.pump(const Duration(milliseconds: 40));
      }
      await tester.pumpAndSettle();
      expect(_viewport.width - tester.getRect(s.card).right, toast.margin.right, reason: 'placement $i: the right margin');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a notification card adds only its compact padding and border to the shell', (tester) async {
    final s = _Session(36);
    await open(tester, s, bounds: const Rect.fromLTWH(400, 300, 280, 90));
    await tester.pumpAndSettle();
    final toast = Theme.of(tester.element(s.card)).extension<ToastThemeExtension>()!;
    final edge = 2 * toast.borderWidth;
    expect(toast.notificationPadding.horizontal, lessThan(toast.padding.horizontal));
    expect(toast.notificationPadding.vertical, lessThan(toast.padding.vertical));
    expect(tester.getSize(s.card), Size(280 + toast.notificationPadding.horizontal + edge, 90 + toast.notificationPadding.vertical + edge));
  });

  testWidgets('a notification hidden by Java slides out, ignoring input, then goes', (tester) async {
    final s = _Session(32);
    await open(tester, s);
    await tester.pumpAndSettle();

    VRegistry.instance.applyWire(encodeFrame([s.popupHidden()]));
    await tester.pump();
    expect(s.card, findsOneWidget, reason: 'still drawn while it slides out');
    expect(_ignoresInput(tester, s.card), isTrue);
    await tester.pump(const Duration(milliseconds: 90));
    expect(_opacity(tester, s.card), allOf(greaterThan(0.0), lessThan(1.0)));
    await tester.pumpAndSettle();
    expect(s.card, findsNothing);
  });

  testWidgets('a notification disposed by Java slides out, then goes', (tester) async {
    final s = _Session(33);
    await open(tester, s);
    await tester.pumpAndSettle();

    VRegistry.instance.applyWire(encodeFrame([s.display(1000, [s.mainId])]));
    await tester.pump();
    expect(s.card, findsOneWidget, reason: 'still drawn while it slides out');
    expect(_ignoresInput(tester, s.card), isTrue);
    await tester.pumpAndSettle();
    expect(s.card, findsNothing);
  });

  testWidgets('a notification shown again while it slides out slides back in and takes input', (tester) async {
    final s = _Session(42);
    await open(tester, s);
    await tester.pumpAndSettle();

    VRegistry.instance.applyWire(encodeFrame([s.popupHidden()]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final midway = _opacity(tester, s.card);
    expect(midway, allOf(greaterThan(0.0), lessThan(1.0)));

    VRegistry.instance.applyWire(encodeFrame([s.popupHidden(visible: true)]));
    await tester.pump();
    expect(_ignoresInput(tester, s.card), isFalse);
    await tester.pump(const Duration(milliseconds: 40));
    expect(_opacity(tester, s.card), greaterThan(midway), reason: 'it turns back from where it was');
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(s.card, findsOneWidget, reason: 'the slide-out it cancelled does not remove it');
    expect(_opacity(tester, s.card), 1.0);
  });

  testWidgets('a dialog opened while a notification slides out is drawn over it', (tester) async {
    final s = _Session(43);
    await open(tester, s);
    await tester.pumpAndSettle();

    VRegistry.instance.applyWire(encodeFrame([s.dialogWhole(1000), s.display(1001, [s.mainId, s.dialogId])]));
    await tester.pump();
    expect(s.card, findsOneWidget, reason: 'still drawn while it slides out');
    final order = tester
        .widgetList<KeyedSubtree>(find.byWidgetPredicate(
            (w) => w is KeyedSubtree && (w.key == ValueKey(s.popupId) || w.key == ValueKey(s.dialogId))))
        .map((w) => w.key)
        .toList();
    expect(order, [ValueKey(s.popupId), ValueKey(s.dialogId)], reason: 'bottom first: the card stays under the newer dialog');
    await tester.pumpAndSettle();
  });

  testWidgets('a notification among a window\'s own shells slides out, then goes', (tester) async {
    tester.view.physicalSize = _viewport;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    VRectangle rect(int x, int y, int w, int h) => VRectangle()
      ..x = x
      ..y = y
      ..width = w
      ..height = h;
    final window = VShell()
      ..swt = 'Shell'
      ..id = 44001
      ..style = SWT.SHELL_TRIM
      ..bounds = rect(0, 0, _viewport.width.toInt(), _viewport.height.toInt())
      ..visible = true;
    final popup = VShell()
      ..swt = 'Shell'
      ..id = 44002
      ..style = SWT.ON_TOP | SWT.TOOL | SWT.NO_TRIM
      ..presentation = DialogPresentation.notification
      ..bounds = rect(900, 640, 280, 90)
      ..visible = true;
    final card = find.byKey(const ValueKey('notificationCard.44002'));
    await tester.pumpWidget(EvolveApp(theme: ThemeMode.light, contentWidget: gen.mapWidgetFromValue(window)));
    void drawInside(List<VShell> shells) =>
        VRegistry.instance.deliverHolderForTesting('WindowShells', window.id!, VWindowShells()..shells = shells);

    drawInside([popup]);
    await tester.pumpAndSettle();
    expect(card, findsOneWidget);

    drawInside(const []);
    await tester.pump();
    expect(card, findsOneWidget, reason: 'still drawn while it slides out');
    expect(_ignoresInput(tester, card), isTrue);
    await tester.pumpAndSettle();
    expect(card, findsNothing);
  });

  testWidgets('with animations off a notification appears and goes at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const _NoAnimations();
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final s = _Session(34);
    await open(tester, s);
    await tester.pump();
    expect(_opacity(tester, s.card), 1.0);

    VRegistry.instance.applyWire(encodeFrame([s.popupHidden()]));
    await tester.pump();
    expect(s.card, findsNothing);
  });
}
