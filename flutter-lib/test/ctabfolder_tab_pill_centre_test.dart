// A tab's button is centred in the strip its folder shows, with the tab's content in its middle, at
// any tabHeight: one below the row's natural height cuts the row on its page side. The folder's own
// buttons, a control in its top-right corner and the picture of a dragged tab keep to what is left of
// the row too.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/custom/toolbar_composite.dart';
import 'package:swtflutter/src/gen/composite.dart';
import 'package:swtflutter/src/gen/ctabfolder.dart';
import 'package:swtflutter/src/gen/ctabitem.dart';
import 'package:swtflutter/src/gen/event.dart';
import 'package:swtflutter/src/gen/image.dart';
import 'package:swtflutter/src/gen/imagedata.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/gen/toolbar.dart';
import 'package:swtflutter/src/gen/toolitem.dart';
import 'package:swtflutter/src/gen/widgets.dart' show wireChannelNames;
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/utils/pill_tab.dart';
import 'package:swtflutter/src/impl/utils/quiet_animations.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

const double _width = 600;
const double _height = 400;
const _toolBarHeight = 22;

final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

enum _Content {
  text('a label'),
  image('an image'),
  both('an image, a label and a close button');

  const _Content(this.description);
  final String description;

  bool get hasText => this != image;
  bool get hasImage => this != text;
  bool get hasClose => this == both;
}

/// The bounds the chevron asked Java for a list with.
final _listRequests = <VEvent>[];

/// A folder that keeps its events: a widget test has no transport to send them on.
class _Folder extends CTabFolderSwt<VCTabFolder> {
  const _Folder({required super.value});

  @override
  void sendEvent(VCTabFolder val, int channel, VEvent? payload) {
    if (wireChannelNames[channel] == 'CTabFolder2/showList') _listRequests.add(payload!);
  }
}

VRectangle _rect(int x, int y, int width, int height) => VRectangle()
  ..x = x
  ..y = y
  ..width = width
  ..height = height;

/// A tool bar in the folder's top-right corner, at the bounds Java gives it for a fixed
/// [tabHeight] (a strip one pixel higher than the one it was set to).
VComposite _topRight(int tabHeight, int position) => VComposite()
  ..swt = 'Composite'
  ..id = 20
  ..visible = true
  ..bounds = _rect(500, position == SWT.BOTTOM ? _height.toInt() - tabHeight : 1, 46, _toolBarHeight)
  ..children = [
    VToolBar()
      ..id = 21
      ..style = SWT.FLAT
      ..visible = true
      ..bounds = _rect(0, 0, 46, _toolBarHeight)
      ..items = [
        VToolItem()
          ..id = 22
          ..style = SWT.PUSH
          ..text = 'Run',
      ],
  ];

VCTabFolder _folder(int? tabHeight, int position, _Content content) => VCTabFolder()
  ..id = 10
  ..style = SWT.BORDER | (content.hasClose ? SWT.CLOSE : 0)
  ..enabled = true
  ..visible = true
  ..tabPosition = position
  ..tabHeight = tabHeight
  ..selection = 0
  ..items = [
    for (var i = 0; i < 2; i++)
      VCTabItem()
        ..id = 11 + i
        ..text = content.hasText ? 'View $i' : ''
        ..showClose = content.hasClose
        ..image = !content.hasImage
            ? null
            : (VImage()
              ..id = 100 + i
              ..imageData = (VImageData()
                ..width = 1
                ..height = 1
                ..data = _png)),
  ];

Future<void> _pump(WidgetTester tester, VCTabFolder folder) async {
  // Each folder mounts afresh: widgets of one id share state.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: SizedBox(
      width: _width,
      height: _height,
      child: _Folder(value: folder),
    ),
  ));
  await tester.pumpAndSettle();
}

/// The strip on screen, between the folder's edge and its page.
Rect _strip(WidgetTester tester, int position) {
  final folder = tester.getRect(find.byType(_Folder));
  final page = tester.getRect(find.byType(IndexedStack).first);
  return position == SWT.BOTTOM
      ? Rect.fromLTRB(folder.left, page.bottom, folder.right, folder.bottom)
      : Rect.fromLTRB(folder.left, folder.top, folder.right, page.top);
}

Finder get _pills => find.byWidgetPredicate((w) =>
    w is QuietAnimatedContainer &&
    w.decoration is BoxDecoration &&
    (w.decoration as BoxDecoration).borderRadius == BorderRadius.circular(pillTabRadius));

void main() {
  for (final (position, side) in [(SWT.TOP, 'top'), (SWT.BOTTOM, 'bottom')]) {
    for (final tabHeight in [null, 20, 23, 27, 32, 44]) {
      for (final content in _Content.values) {
        testWidgets(
            'on the $side, tabHeight ${tabHeight ?? 'unset'}: a button centred in the strip round '
            '${content.description}', (tester) async {
          await _pump(tester, _folder(tabHeight, position, content));
          final strip = _strip(tester, position);
          if (tabHeight != null) expect(strip.height, tabHeight);

          expect(_pills, findsNWidgets(2));
          for (var i = 0; i < 2; i++) {
            final pill = tester.getRect(_pills.at(i));
            expect(pill.top, pill.top.roundToDouble(), reason: 'its outline is on whole pixels');
            expect(pill.center.dy, closeTo(strip.center.dy, 0.01));
            expect(pill.top, greaterThan(strip.top), reason: 'the whole button shows');
            expect(pill.bottom, lessThan(strip.bottom), reason: 'the whole button shows');

            final tab = find.ancestor(of: _pills.at(i), matching: find.byType(Stack)).first;
            void sitsInTheMiddle(Finder part, {bool inside = true}) {
              final rect = tester.getRect(find.descendant(of: tab, matching: part).first);
              expect(rect.height, greaterThan(0));
              // The theme may lift an icon by the odd pixel its box leaves over.
              expect(rect.center.dy, closeTo(pill.center.dy, 0.5));
              if (!inside) return;
              expect(rect.top, greaterThanOrEqualTo(pill.top));
              expect(rect.bottom, lessThanOrEqualTo(pill.bottom));
            }

            // A label's box is its line, taller than its glyphs and than the lowest button.
            if (content.hasText) sitsInTheMiddle(find.text('View $i'), inside: false);
            if (content.hasImage) {
              sitsInTheMiddle(find.byWidgetPredicate((w) => w is FutureBuilder<Widget?>));
            }
            // Only the selected tab shows its close button without the pointer.
            if (content.hasClose && i == 0) sitsInTheMiddle(find.byType(TabCloseIcon));
          }
        });
      }
    }

    for (final tabHeight in [null, 23, 27, 44]) {
      testWidgets(
          'on the $side, tabHeight ${tabHeight ?? 'unset'}: the folder\'s own buttons centred in the strip',
          (tester) async {
        setConfigFlags(ConfigFlags()..ctabfolder_topright_auto_hide = false);
        addTearDown(resetConfigFlags);
        await _pump(
            tester,
            _folder(tabHeight, position, _Content.text)
              ..minimizeVisible = true
              ..maximizeVisible = true
              ..showChevron = true);
        final strip = _strip(tester, position);

        for (final icon in [Icons.expand_more, Icons.minimize, Icons.fullscreen]) {
          expect(tester.getRect(find.byIcon(icon)).center.dy, closeTo(strip.center.dy, 0.01),
              reason: '$icon');
        }

        _listRequests.clear();
        await tester.tap(find.byIcon(Icons.expand_more));
        await tester.pumpAndSettle();
        final request = _listRequests.single;
        final folder = tester.getRect(find.byType(_Folder));
        expect(request.y, (strip.top - folder.top).round(),
            reason: 'Java opens its list under the button that shows');
        expect(request.height, strip.height.round());
      });
    }

    for (final tabHeight in [23, 27, 32]) {
      testWidgets(
          'on the $side, tabHeight $tabHeight: a top-right tool bar centred in the strip, pressed where it is drawn',
          (tester) async {
        setConfigFlags(ConfigFlags()..ctabfolder_topright_auto_hide = false);
        addTearDown(resetConfigFlags);
        await _pump(
            tester,
            _folder(tabHeight, position, _Content.text)
              ..bounds = _rect(0, 0, _width.toInt(), _height.toInt())
              ..minimizeVisible = true
              ..topRightAlignment = SWT.RIGHT
              ..topRight = _topRight(tabHeight, position));
        final strip = _strip(tester, position);

        final item = find.descendant(of: find.byType(ToolbarComposite), matching: find.text('Run'));
        expect(tester.getRect(item).center.dy, closeTo(strip.center.dy, 0.01));
        expect(tester.getRect(find.byIcon(Icons.minimize)).center.dy,
            closeTo(tester.getRect(item).center.dy, 0.01));

        final bar = tester.renderObject(find.byType(ToolBarSwt<VToolBar>));
        final x = tester.getCenter(item).dx;
        bool pressed(double y) =>
            tester.hitTestOnBinding(Offset(x, y)).path.any((entry) => entry.target == bar);
        expect(pressed(strip.top + 0.5), isTrue);
        expect(pressed(strip.bottom - 0.5), isTrue);
        expect(pressed(position == SWT.BOTTOM ? strip.top - 0.5 : strip.bottom + 0.5), isFalse,
            reason: 'the page takes over where the strip ends');
      });
    }

    testWidgets('on the $side, a tab dragged off a cut strip is pictured as high as the strip',
        (tester) async {
      await _pump(tester, _folder(23, position, _Content.text));
      final strip = _strip(tester, position);

      final drag = await tester.startGesture(tester.getCenter(find.text('View 1')));
      for (var i = 0; i < 4; i++) {
        await drag.moveBy(const Offset(10, 0));
        await tester.pump(const Duration(milliseconds: 50));
      }

      final picture = find.byWidgetPredicate((w) => w is Material && w.elevation == 4);
      expect(picture, findsOneWidget);
      final shown = tester.getRect(picture);
      expect(shown.height, strip.height);
      final label = find.descendant(of: picture, matching: find.text('View 1'));
      expect(tester.getRect(label).center.dy, closeTo(shown.center.dy, 0.01));

      await drag.up();
      await tester.pumpAndSettle();
    });
  }
}
