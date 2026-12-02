// A theme switch shows as one cross-fade: the window is covered with a picture of it until the theme
// echo Java sends once the application has repainted, and the picture then fades out.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/src/custom/theme_transition.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

Finder _picture() => find.descendant(of: find.byType(ThemeTransition), matching: find.byType(RawImage));

Future<void> _pumpWindow(WidgetTester tester) => tester.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: ThemeTransition(child: ColoredBox(color: Color(0xFF336699), child: SizedBox.expand())),
    ));

void main() {
  late int flagsVersion;
  setUp(() => flagsVersion = configFlagsVersion.value);
  tearDown(() => configFlagsVersion.value = flagsVersion);

  testWidgets('the window stays covered until the theme echo, then the picture fades out', (tester) async {
    await _pumpWindow(tester);

    await tester.runAsync(() => ThemeTransition.begin());
    await tester.pump();
    expect(_picture(), findsOneWidget, reason: 'covered once the switch is asked for');

    await tester.pump(const Duration(seconds: 1));
    expect(_picture(), findsOneWidget, reason: 'still covered while Java has not echoed the theme');

    configFlagsVersion.value++;
    await tester.pumpAndSettle();
    expect(_picture(), findsNothing, reason: 'faded out once the echo was drawn');
  });

  testWidgets('an echo that does not answer the switch leaves the window covered', (tester) async {
    await _pumpWindow(tester);
    var answered = false;

    await tester.runAsync(() => ThemeTransition.begin(answered: () => answered));
    await tester.pump();
    configFlagsVersion.value++;
    await tester.pump();
    await tester.pump(ThemeTransition.fadeDuration * 2);
    expect(_picture(), findsOneWidget, reason: 'the late echo of an earlier switch');

    answered = true;
    configFlagsVersion.value++;
    await tester.pumpAndSettle();
    expect(_picture(), findsNothing, reason: 'faded once the echo answered this switch');
  });

  testWidgets('a switch asked for with no window to cover goes ahead at once', (tester) async {
    await expectLater(ThemeTransition.begin(), completes);
  });
}
