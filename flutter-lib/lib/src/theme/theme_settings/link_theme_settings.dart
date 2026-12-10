import 'package:flutter/material.dart';
import '../../impl/utils/widget_utils.dart';
import '../theme_extensions/link_theme_extension.dart';
import '../theme_extensions/color_scheme_extension.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

LinkThemeExtension getLinkLightTheme({
  required ColorScheme colorScheme,
  required TextTheme textTheme,
  required ColorSchemeExtension colorSchemeExtension,
}) {
  return _getLinkTheme(
    isDark: false,
    colorScheme: colorScheme,
    textTheme: textTheme,
    colorSchemeExtension: colorSchemeExtension,
  );
}

LinkThemeExtension getLinkDarkTheme({
  required ColorScheme colorScheme,
  required TextTheme textTheme,
  required ColorSchemeExtension colorSchemeExtension,
}) {
  return _getLinkTheme(
    isDark: true,
    colorScheme: colorScheme,
    textTheme: textTheme,
    colorSchemeExtension: colorSchemeExtension,
  );
}

LinkThemeExtension _getLinkTheme({
  required bool isDark,
  required ColorScheme colorScheme,
  required TextTheme textTheme,
  required ColorSchemeExtension colorSchemeExtension,
}) {
  final baseTextStyle = textTheme.bodyMedium ?? const TextStyle();

  return LinkThemeExtension(
    // Text colors
    textColor: colorScheme.onSurface,
    // The accent, kept at its hue but as dark or light as text needs to read on the surface.
    linkTextColor: legibleOn(colorScheme.primary, colorScheme.surface, minRatio: kMinTextContrast),
    linkHoverTextColor: colorSchemeExtension.primaryHovered,
    disabledTextColor: colorSchemeExtension.onSurfaceVariantDisabled,

    // Background colors
    backgroundColor: null,
    hoverBackgroundColor: null,

    // Font styles
    textStyle: baseTextStyle,
    linkTextStyle: baseTextStyle,
    disabledTextStyle: baseTextStyle,

    // Spacing and padding
    // vertical: 2.0 adds 4px total (2 top + 2 bottom) to compensate for
    // font metrics difference between Flutter and Java/SWT
    padding: const EdgeInsets.symmetric(horizontal: 0.0, vertical: 2.0),

    // Interactive properties
    disabledOpacity: AppOpacities.disabled,
    hoverAnimationDuration: const Duration(milliseconds: 150),

    // Decoration properties
    linkDecoration: TextDecoration.none,
    linkHoverDecoration: TextDecoration.underline,

    // Alignment
    textAlign: TextAlign.start,

    minTextContrast: kMinTextContrast,
  );
}
