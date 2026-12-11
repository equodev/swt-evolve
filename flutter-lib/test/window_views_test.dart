import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swtflutter/src/impl/window_views.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const codec = StandardMethodCodec();
  final views = WindowViews.instance;

  Future<void> fromRunner(String method, Object? arguments) => messenger.handlePlatformMessage(
      WindowViews.channel.name, codec.encodeMethodCall(MethodCall(method, arguments)), (_) {});

  Map<String, Object?> window(int viewId, int widgetId) => {
        'viewId': viewId,
        'widgetName': 'Shell',
        'widgetId': widgetId,
        'channel': 'dev.equo.swt/window/$viewId',
      };

  setUp(views.resetForTesting);
  tearDown(() => messenger.setMockMethodCallHandler(WindowViews.channel, null));

  test('a runner with an engine per window leaves the client single-view', () async {
    await views.ask();
    expect(views.multiView, isFalse);
    expect(views.windows, isEmpty);
  });

  test('the answer names the primary view and the windows already open', () async {
    Object? asked;
    messenger.setMockMethodCallHandler(WindowViews.channel, (call) async {
      asked = call.arguments;
      return {
        'primary': 0,
        'windows': [window(3, 42)],
      };
    });

    await views.ask();

    expect(asked, containsPair('engineId', anything), reason: 'the Windows runner finds its engine by id');
    expect(views.multiView, isTrue);
    expect(views.primaryViewId, 0);
    expect(views.windows.single.widgetId, 42);
    expect(views.windows.single.channel, 'dev.equo.swt/window/3');
  });

  testWidgets('opened and closed keep the windows in step with the runner', (tester) async {
    messenger.setMockMethodCallHandler(WindowViews.channel, (_) async => {'primary': 0, 'windows': []});
    await views.ask();
    var changes = 0;
    void count() => changes++;
    views.addListener(count);
    addTearDown(() => views.removeListener(count));

    await fromRunner('opened', window(1, 10));
    await fromRunner('opened', window(2, 20));
    expect(views.windows.map((w) => w.widgetId), [10, 20]);

    final closing = fromRunner('closed', {'viewId': 1});
    await tester.pump();
    await tester.pump();
    await closing;
    expect(views.windows.map((w) => w.widgetId), [20]);

    await fromRunner('closed', {'viewId': 1});
    expect(changes, 3, reason: 'closing a view already gone changes nothing');
  });

  testWidgets('closed is answered once two frames without the view are out', (tester) async {
    messenger.setMockMethodCallHandler(WindowViews.channel, (_) async => {'primary': 0, 'windows': []});
    await views.ask();
    await fromRunner('opened', window(1, 10));

    var answered = false;
    fromRunner('closed', {'viewId': 1}).then((_) => answered = true);
    await tester.pump();
    expect(views.windows, isEmpty);
    expect(answered, isFalse, reason: 'the raster thread can still be presenting the last frame with the view');
    await tester.pump();
    expect(answered, isTrue, reason: 'the runner destroys the view on this answer');
  });
}
