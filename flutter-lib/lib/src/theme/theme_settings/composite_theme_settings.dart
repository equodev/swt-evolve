import 'package:flutter/material.dart';
import '../theme_extensions/composite_theme_extension.dart';
import '../theme_extensions/color_scheme_extension.dart';
import '../../gen/composite.dart';
import '../../impl/utils/widget_utils.dart';
import '../../impl/utils/translucent_chrome.dart';

CompositeThemeExtension getCompositeLightTheme({
  required ColorScheme colorScheme,
  required TextTheme textTheme,
  required ColorSchemeExtension colorSchemeExtension,
}) {
  return _getCompositeTheme(
    isDark: false,
    colorScheme: colorScheme,
    textTheme: textTheme,
    colorSchemeExtension: colorSchemeExtension,
  );
}

CompositeThemeExtension getCompositeDarkTheme({
  required ColorScheme colorScheme,
  required TextTheme textTheme,
  required ColorSchemeExtension colorSchemeExtension,
}) {
  return _getCompositeTheme(
    isDark: true,
    colorScheme: colorScheme,
    textTheme: textTheme,
    colorSchemeExtension: colorSchemeExtension,
  );
}

CompositeThemeExtension _getCompositeTheme({
  required bool isDark,
  required ColorScheme colorScheme,
  required TextTheme textTheme,
  required ColorSchemeExtension colorSchemeExtension,
}) {
  return CompositeThemeExtension(
    backgroundColor: colorScheme.surface,
    disabledBackgroundColor: colorScheme.surfaceVariant,
    // Matches TextThemeExtension's borderColor, so a SWT.BORDER Composite and Text read alike.
    borderColor: Colors.transparent,
    focusedBorderColor: colorSchemeExtension.surfaceBorderFocused,
    // A SWT.BORDER Composite draws this outline (see composite_evolve.dart); 0-width/0-radius
    // would have made that border invisible and square. Mirrors the existing panelBorderWidth/
    // panelBorderRadius values below, which already establish this theme's visible-border weight.
    borderWidth: 1.0,
    // Matches TextThemeExtension's own focusedBorderWidth (2.0): a SWT.BORDER Composite's
    // outline should thicken on focus by the same amount a SWT.BORDER Text's does.
    focusedBorderWidth: 2.0,
    borderRadius: 4.0,
    contentPadding: 0.0,
    workbenchAreaGapColor: colorSchemeExtension.surfaceToolbar,
    panelBorderColor: colorSchemeExtension.compositePanelBorderColor,
    panelBorderWidth: 1.0,
    panelBorderRadius: 7.0,
    panelChildGap: 3.0,
    panelOutlineOnWorkbenchEdge: true,
    panelShadowColor: colorScheme.shadow.withOpacity(0),
    panelShadowBlurRadius: 8.0,
    panelShadowDx: 0.0,
    panelShadowDy: 2.0,
  );
}

Color getCompositeBackgroundColor(
  BuildContext context,
  VComposite state,
  CompositeThemeExtension widgetTheme, {
  required bool isEnabled,
  bool isMain = false,
  Color? parentBackground,
  // True when state.background is the ground the composite sits on, which it then does not paint.
  bool showsParentGround = false,
}) {
  if (!isEnabled) {
    return widgetTheme.disabledBackgroundColor;
  }
  // Outside the panels, the main window's composites show the translucent ground under them.
  if (TranslucentChrome.of(context)) {
    if (!PanelContent.of(context) && !TranslucentChrome.insideFolderPage(context)) return Colors.transparent;
    // Inside a view, a ground inherited from the translucent chrome is the view's own.
    if (parentBackground == Colors.transparent && TranslucentChrome.insideFolderPage(context)) {
      parentBackground = null;
    }
  }

  final defaultColor = parentBackground ??
      (isMain ? widgetTheme.workbenchAreaGapColor : widgetTheme.backgroundColor);

  return getBackgroundColor(
    background: showsParentGround ? null : state.background,
    defaultColor: defaultColor,
    context: context,
  ) ?? defaultColor;
}
