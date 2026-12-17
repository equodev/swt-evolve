// A disabled Label shows its text in the theme's disabled text colour, as native SWT greys the text
// of a disabled Label, and nothing fades it further: the label used to fade itself by the theme's
// disabled opacity and ControlImpl.wrap faded it by the same again, on top of a colour that is
// already the text colour at half strength. An Eclipse Forms section description, which
// applications disable to grey it (ACTIA's editors do), was left at an eighth of the text colour,
// barely visible in light and invisible in dark.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/main.dart';
import 'package:swtflutter/src/gen/label.dart';
import 'package:swtflutter/src/gen/rectangle.dart';
import 'package:swtflutter/src/gen/swt.dart';
import 'package:swtflutter/src/theme/theme_extensions/label_theme_extension.dart';

import 'delivery/support/deliver.dart';

const _description = 'This section describes exporting tool available on VCI Configuration Data file';

VLabel _label({required bool enabled, int style = SWT.NONE, String text = _description}) => VLabel()
  ..id = 1
  ..style = style
  ..seq = 10
  ..text = text
  ..enabled = enabled
  ..bounds = (VRectangle()
    ..width = 420
    ..height = 40);

Future<void> _mount(WidgetTester tester, VLabel value, ThemeMode mode) async {
  await tester.pumpWidget(const SizedBox());
  freshClient();
  await tester.pumpWidget(EvolveApp(
    theme: mode,
    contentWidget: SizedBox(width: 420, height: 40, child: LabelSwt<VLabel>(value: value)),
  ));
  await tester.pumpAndSettle();
}

Finder _text(String text) => find.byWidgetPredicate((w) => w is Text && w.data == text);

/// The opacity every fade between the label and its text multiplies to.
double _fade(WidgetTester tester, Finder text) => tester
    .widgetList<Opacity>(find.ancestor(of: text, matching: find.byWidgetPredicate((w) => w is Opacity)))
    .fold(1.0, (product, o) => product * o.opacity);

Color? _colour(WidgetTester tester, Finder text) => tester.widget<Text>(text).style?.color;

void main() {
  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    for (final (name, style) in [('one line', SWT.NONE), ('wrapping', SWT.WRAP)]) {
      testWidgets('a disabled $name label reads in the disabled text colour, unfaded ($mode)',
          (tester) async {
        await _mount(tester, _label(enabled: false, style: style), mode);
        final text = _text(_description);
        expect(text, findsOneWidget);
        final theme = Theme.of(tester.element(text)).extension<LabelThemeExtension>()!;

        expect(_colour(tester, text), theme.disabledTextColor,
            reason: 'a disabled label is greyed, as natively');
        expect(_fade(tester, text), 1.0,
            reason: 'the disabled colour is the whole disabled look: a fade on top of it leaves the '
                'text at a fraction of what the theme chose');
      });
    }
  }

  testWidgets('an enabled label is neither greyed nor faded', (tester) async {
    await _mount(tester, _label(enabled: true), ThemeMode.light);
    final text = _text(_description);
    final theme = Theme.of(tester.element(text)).extension<LabelThemeExtension>()!;

    expect(_colour(tester, text), isNot(theme.disabledTextColor));
    expect(_fade(tester, text), 1.0);
  });
}
