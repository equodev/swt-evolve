// A tab whose item is dirty (CTabItem.setShowDirty) in a folder that shows dirty items that way
// (CTabFolder.setDirtyIndicatorStyle) draws a dot where its close button is, as SWT's renderer does: an
// editor with unsaved changes. The dot gives way to the close button while the pointer is on it.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/comm/v_registry.dart';
import 'package:swtflutter/src/custom/view_rails.dart';
import 'package:swtflutter/src/gen/ctabfolder.dart';
import 'package:swtflutter/src/gen/ctabitem.dart';
import 'package:swtflutter/src/gen/label.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/impl/ctabfolder_evolve.dart';
import 'package:swtflutter/src/gen/widgets.dart' show WireKey;

import 'delivery/support/deliver.dart';

VCTabItem _item({required bool dirty, int seq = 0, bool showClose = true, int id = 10, String text = 'Editor.java'}) =>
    VCTabItem()
  ..id = id
  ..seq = seq
  ..text = text
  ..showClose = showClose
  ..showDirty = dirty
  ..showing = true;

VCTabFolder _folder({required bool indicatorStyle, required bool dirty, int seq = 0}) => VCTabFolder()
  ..id = 1
  ..seq = seq
  ..style = SWT.CLOSE
  ..enabled = true
  ..selection = 0
  ..dirtyIndicatorStyle = indicatorStyle
  ..items = [_item(dirty: dirty, seq: seq)];

Future<void> _pump(WidgetTester tester, VCTabFolder folder) async {
  await tester.pumpWidget(EvolveApp(
    theme: ThemeMode.light,
    contentWidget: SizedBox(width: 600, height: 240, child: CTabFolderSwt<VCTabFolder>(value: folder)),
  ));
  await tester.pumpAndSettle();
}

final _dot = find.byWidgetPredicate(
    (w) => w is DecoratedBox && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).shape == BoxShape.circle);
final _close = find.byIcon(Icons.close);

VLabel _page(int id, String text) => VLabel()
  ..swt = 'Label'
  ..id = id
  ..style = SWT.NONE
  ..visible = true
  ..text = text
  ..bounds = (VRectangle()
    ..x = 0
    ..y = 0
    ..width = 200
    ..height = 24);

/// The tabs the folder's strip was last built with.
List<CTabItem> _builtTabs(WidgetTester tester) =>
    (tester.widget(find.byWidgetPredicate((w) => w.runtimeType.toString() == '_CTabBar')) as dynamic).tabItems
        as List<CTabItem>;

int _listenersAt(VCTabItem item) => VRegistry.instance.nodeAt(VRegistry.keyOf(item))?.listeners.length ?? 0;

void main() {
  tearDown(() {
    VRegistry.instance.clear();
    ViewRails.current.value = ViewRails.empty;
  });

  testWidgets('a dirty tab shows a dot instead of its close button', (tester) async {
    await _pump(tester, _folder(indicatorStyle: true, dirty: true));

    expect(_dot, findsOneWidget);
    expect(_close, findsNothing);
  });

  testWidgets('the dot gives way to the close button under the pointer', (tester) async {
    await _pump(tester, _folder(indicatorStyle: true, dirty: true));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);

    await mouse.moveTo(tester.getCenter(_dot));
    await tester.pumpAndSettle();

    expect(_close, findsOneWidget);
    expect(_dot, findsNothing);
  });

  testWidgets('a clean tab shows its close button', (tester) async {
    await _pump(tester, _folder(indicatorStyle: true, dirty: false));

    expect(_close, findsOneWidget);
    expect(_dot, findsNothing);
  });

  testWidgets('a folder that does not use the dot style shows no dot for a dirty tab', (tester) async {
    await _pump(tester, _folder(indicatorStyle: false, dirty: true));

    expect(_dot, findsNothing);
    expect(_close, findsOneWidget);
  });

  testWidgets('a tab marked dirty by an update of its item alone shows the dot', (tester) async {
    await _pump(tester, _folder(indicatorStyle: true, dirty: false, seq: 1));
    expect(_close, findsOneWidget);

    // An editor that gets dirty while it has focus: only the item changes, the folder is not sent.
    await deliverChange(_item(dirty: true, seq: 2), keys: [WireKey.k_CTabItem_showDirty], base: 1);
    await tester.pumpAndSettle();

    expect(_dot, findsOneWidget);
    expect(_close, findsNothing);
  });

  testWidgets('a tab saved by an update of its item alone shows its close button again', (tester) async {
    await _pump(tester, _folder(indicatorStyle: true, dirty: true, seq: 1));
    expect(_dot, findsOneWidget);

    await deliverChange(_item(dirty: false, seq: 2), keys: [WireKey.k_CTabItem_showDirty], base: 1);
    await tester.pumpAndSettle();

    expect(_close, findsOneWidget);
    expect(_dot, findsNothing);
  });

  testWidgets('a close button turned on by an update of its item alone is drawn', (tester) async {
    await _pump(
        tester,
        _folder(indicatorStyle: true, dirty: false, seq: 1)
          ..style = SWT.NONE
          ..items = [_item(dirty: false, seq: 1, showClose: false)]);
    expect(_close, findsNothing);

    await deliverChange(_item(dirty: false, seq: 2, showClose: true), keys: [WireKey.k_CTabItem_showClose], base: 1);
    await tester.pumpAndSettle();

    expect(_close, findsOneWidget);
  });

  testWidgets('the render facts report the dot of a tab marked dirty by its item alone', (tester) async {
    await _pump(tester, _folder(indicatorStyle: true, dirty: false, seq: 1));
    final folder = tester.state<CTabFolderImpl>(find.byType(CTabFolderSwt<VCTabFolder>));
    expect(folder.debugRenderFacts()['tabs'], [
      {'id': 10, 'dirty': false, 'close': true},
    ]);

    await deliverChange(_item(dirty: true, seq: 2), keys: [WireKey.k_CTabItem_showDirty], base: 1);
    await tester.pumpAndSettle();

    expect(folder.debugRenderFacts()['tabs'], [
      {'id': 10, 'dirty': true, 'close': true},
    ]);
  });

  testWidgets('a page set on a tab by an update of its item alone is shown', (tester) async {
    // Both pages are the folder's children already, as SWT creates a page on its folder before
    // setControl: the client holds both, and only the item changes.
    final first = _page(20, 'First page');
    final second = _page(21, 'Second page');
    await _pump(
        tester,
        _folder(indicatorStyle: true, dirty: false, seq: 1)
          ..children = [first, second]
          ..items = [_item(dirty: false, seq: 1)..control = first]);
    expect(find.text('Second page'), findsNothing);

    await deliverChange(_item(dirty: false, seq: 2)..control = second, keys: [WireKey.k_CTabItem_control], base: 1);
    await tester.pumpAndSettle();

    expect(find.text('Second page'), findsOneWidget);
  });

  testWidgets('a change to a tab whose label is not drawn rebuilds the folder', (tester) async {
    // A view stack's header draws its selected tab only: the other tab's label is not mounted.
    ViewRails.start();
    final folder = _folder(indicatorStyle: true, dirty: false, seq: 1)
      ..items = [_item(dirty: false, seq: 1), _item(dirty: false, seq: 1, id: 11, text: 'Console')];
    VRegistry.instance.register(folder);
    VRegistry.instance.deliverHolderForTesting('ViewRails', 7, VViewRails()
      ..stacks = [folder]
      ..places = [1, ViewRailPlace.leftTop]);
    await _pump(tester, folder);
    expect(find.text('Console'), findsNothing);

    await deliverChange(_item(dirty: false, seq: 2, id: 11, text: 'Terminal'), keys: [WireKey.k_Item_text], base: 1);
    await tester.pump();

    expect(_builtTabs(tester).map((tab) => tab.label), ['Editor.java', 'Terminal']);
  });

  testWidgets('a tab added to the folder is watched, and a removed one is not', (tester) async {
    final first = _item(dirty: false, seq: 1);
    final second = _item(dirty: false, seq: 1, id: 11, text: 'Other.java');
    await _pump(tester, _folder(indicatorStyle: true, dirty: false, seq: 1));

    await deliverChange(_folder(indicatorStyle: true, dirty: false, seq: 2)..items = [first, second],
        keys: [WireKey.k_CTabFolder_items], base: 1);
    await tester.pumpAndSettle();
    await deliverChange(_item(dirty: true, seq: 3, id: 11, text: 'Other.java'),
        keys: [WireKey.k_CTabItem_showDirty], base: 1);
    await tester.pumpAndSettle();
    expect(_dot, findsOneWidget);

    await deliverChange(_folder(indicatorStyle: true, dirty: false, seq: 4)..items = [second],
        keys: [WireKey.k_CTabFolder_items], base: 2);
    await tester.pumpAndSettle();
    expect(_listenersAt(first), 0);
  });

  testWidgets('a disposed folder stops watching its tabs', (tester) async {
    await _pump(tester, _folder(indicatorStyle: true, dirty: false, seq: 1));
    final item = _item(dirty: false, seq: 1);
    expect(_listenersAt(item), greaterThan(0));

    await tester.pumpWidget(const SizedBox());

    expect(_listenersAt(item), 0);
  });
}
