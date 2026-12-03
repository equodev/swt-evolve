import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/impl/colordialog_evolve.dart';
import 'package:swtflutter/src/impl/filedialog_evolve.dart';
import 'package:swtflutter/src/impl/utils/test_anchors.dart';
import 'package:swtflutter/src/theme/theme.dart';

Future<ServerListing> _fs(String path, int filterIndex) async => const ServerListing(
    path: '/home', parent: '/', roots: ['/'], dirs: ['docs'], files: ['a.txt', 'b.txt']);

Future<void> _pump(
  WidgetTester tester,
  ChooserMode mode, {
  String? semanticsIdentifier,
  bool overwrite = false,
  Future<ServerListing> Function(String path, int filterIndex) list = _fs,
  Future<ServerListing> Function(String path, String name, int filterIndex)? createFolder,
}) async {
  await tester.pumpWidget(MaterialApp(
    theme: createLightNonDefaultTheme(null),
    home: Scaffold(
      body: FileDialogContent(
        key: UniqueKey(),
        overwrite: overwrite,
        title: 'Save Batch Job',
        mode: mode,
        startPath: '/home',
        fileName: '',
        filterNames: const ['All'],
        filterExtensions: const ['*.*'],
        filterIndex: 0,
        semanticsIdentifier: semanticsIdentifier,
        list: list,
        createFolder: createFolder ?? (path, name, filterIndex) => list(path, filterIndex),
        onResult: (_) {},
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

/// The texts of every anchor a test can find, as `evolveTest.nodes([])` lists them.
List<String> _anchorTexts() =>
    TestAnchors.nodes(const [], paintedText: true).map((n) => '${n['id']}: ${n['text']}').toList();

/// The anchors of one kind (`FileDialogRow/`), each as `id: painted text`.
List<String> _anchorsOf(String kind) => _anchorTexts().where((t) => t.startsWith(kind)).toList();

bool _anchored(WidgetTester tester, String key) => find
    .ancestor(
      of: find.byKey(ValueKey(key)),
      matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == '_TestAnchor'),
    )
    .evaluate()
    .isNotEmpty;

void main() {
  setUpAll(() => TestAnchors.enabled = true);
  tearDownAll(() => TestAnchors.enabled = false);

  testWidgets('every control of a SAVE chooser is found by a test anchor', (tester) async {
    await _pump(tester, ChooserMode.save);
    final texts = _anchorTexts();
    for (final label in ['Save', 'Cancel', 'New Folder', 'docs', 'a.txt', 'b.txt']) {
      expect(texts.any((t) => t.endsWith(': $label')), isTrue,
          reason: 'no anchor paints "$label"; the anchors are $texts');
    }
    for (final key in ['fileDialog.up', 'fileDialog.path', 'fileDialog.name']) {
      expect(_anchored(tester, key), isTrue, reason: '$key has no anchor');
    }
    expect(_anchorsOf('FileDialogFilter/'), hasLength(1), reason: 'the anchors are $texts');
  });

  testWidgets('a DIRECTORY chooser\'s Choose button and rows are found by a test anchor', (tester) async {
    await _pump(tester, ChooserMode.directory);
    final texts = _anchorTexts();
    for (final label in ['Choose', 'Cancel', 'docs']) {
      expect(texts.any((t) => t.endsWith(': $label')), isTrue,
          reason: 'no anchor paints "$label"; the anchors are $texts');
    }
    expect(_anchorsOf('FileDialogRow/').where((t) => t.endsWith(': docs')), hasLength(1),
        reason: 'the anchors are $texts');
    expect(_anchorsOf('FileDialogOpen/'), hasLength(1), reason: 'docs\' Open arrow has no anchor; $texts');
  });

  testWidgets('the chooser is found by its dialog\'s identifier', (tester) async {
    await _pump(tester, ChooserMode.directory, semanticsIdentifier: 'DirectoryDialog/7');
    expect(TestAnchors.nodes(const ['DirectoryDialog/7']), hasLength(1), reason: 'the anchors are ${_anchorTexts()}');
  });

  testWidgets('a chooser with no dialog behind it is found as a FileDialog', (tester) async {
    await _pump(tester, ChooserMode.open);
    final frames = TestAnchors.nodes(const ['FileDialog/']);
    expect(frames, hasLength(1), reason: 'the anchors are ${_anchorTexts()}');
    expect(frames.single['id'], matches(RegExp(r'^FileDialog/-?\d+$')));
  });

  testWidgets('the Roots menu is found by a test anchor when there are several roots', (tester) async {
    await _pump(tester, ChooserMode.open,
        list: (path, filterIndex) async =>
            const ServerListing(path: '/home', parent: '/', roots: ['/', '/mnt'], dirs: ['docs']));
    expect(_anchorsOf('FileDialogRoots/'), hasLength(1), reason: 'the anchors are ${_anchorTexts()}');
  });

  testWidgets('the New Folder prompt and its name field are found by test anchors', (tester) async {
    await _pump(tester, ChooserMode.save);
    await tester.tap(find.text('New Folder'));
    await tester.pumpAndSettle();
    final prompts = _anchorsOf('FileDialogPrompt/');
    expect(prompts, hasLength(1), reason: 'the anchors are ${_anchorTexts()}');
    expect(prompts.single, contains('New Folder'));
    expect(_anchorsOf('FileDialogName/'), hasLength(2), reason: 'the anchors are ${_anchorTexts()}');
  });

  testWidgets('the prompt telling a New Folder failed is found by a test anchor', (tester) async {
    await _pump(tester, ChooserMode.save,
        createFolder: (path, name, filterIndex) async => const ServerListing(path: '/home', created: false));
    await tester.tap(find.text('New Folder'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('fileDialog.newFolder.name')), 'x');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final prompts = _anchorsOf('FileDialogPrompt/');
    expect(prompts, hasLength(1), reason: 'the anchors are ${_anchorTexts()}');
    expect(prompts.single, contains('could not be created'));
  });

  testWidgets('the prompt asking to replace a file is found by a test anchor', (tester) async {
    await _pump(tester, ChooserMode.save, overwrite: true);
    await tester.enterText(find.byKey(const ValueKey('fileDialog.name')), 'a.txt');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final prompts = _anchorsOf('FileDialogPrompt/');
    expect(prompts, hasLength(1), reason: 'the anchors are ${_anchorTexts()}');
    expect(prompts.single, contains('Do you want to replace it?'));
  });

  testWidgets('a ColorDialog\'s buttons are found by test anchors', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: createLightNonDefaultTheme(null),
      home: Scaffold(
        body: ColorDialogContent(
          title: 'Color',
          initial: const Color(0xFF000000),
          customColors: const [],
          onResult: (_) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final buttons = _anchorsOf('DialogButton/');
    expect(buttons.map((t) => t.substring(t.indexOf(': ') + 2)), unorderedEquals(['Cancel', 'OK']),
        reason: 'the anchors are ${_anchorTexts()}');
  });
}
