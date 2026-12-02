import 'package:flutter/material.dart';
import '../../impl/utils/widget_utils.dart';
import '../theme_extensions/slider_theme_extension.dart';
import '../theme_extensions/color_scheme_extension.dart';

SliderThemeExtension getSliderLightTheme({
  required ColorScheme colorScheme,
  required TextTheme textTheme,
  required ColorSchemeExtension colorSchemeExtension,
}) {
  return _getSliderTheme(
    isDark: false,
    colorScheme: colorScheme,
    textTheme: textTheme,
    colorSchemeExtension: colorSchemeExtension,
  );
}

SliderThemeExtension getSliderDarkTheme({
  required ColorScheme colorScheme,
  required TextTheme textTheme,
  required ColorSchemeExtension colorSchemeExtension,
}) {
  return _getSliderTheme(
    isDark: true,
    colorScheme: colorScheme,
    textTheme: textTheme,
    colorSchemeExtension: colorSchemeExtension,
  );
}

SliderThemeExtension _getSliderTheme({
  required bool isDark,
  required ColorScheme colorScheme,
  required TextTheme textTheme,
  required ColorSchemeExtension colorSchemeExtension,
}) {
  return SliderThemeExtension(
    // Default minimum sizes (used when no bounds provided)
    minWidth: 100.0,
    minHeight: 24.0,
    minVerticalWidth: 24.0,
    minVerticalHeight: 100.0,

    // Default slider values
    minimum: 0,
    maximum: 100,
    selection: 0,
    increment: 1,
    pageIncrement: 10,
    thumb: 10,

    minTextContrast: kMinTextContrast,
  );
}
