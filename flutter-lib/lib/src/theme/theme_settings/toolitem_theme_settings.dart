import 'package:flutter/material.dart';
import '../../impl/utils/widget_utils.dart';
import '../theme_extensions/toolitem_theme_extension.dart';
import '../theme_extensions/color_scheme_extension.dart';
import 'button_theme_settings.dart' show toggleOnBorderColor, toggleOnColor;
import 'package:swtflutter/src/impl/widget_config.dart';

/// The size a ToolItem icon is drawn at. Java measures every ToolItem image at it under
/// `bigger_icon_size`, through `ToolItemSizes.java`, which `tool/measure_toolitem.dart` generates.
const double toolItemIconSize = 30.0;

ToolItemThemeExtension getToolItemLightTheme({
  required ColorScheme colorScheme,
  required TextTheme textTheme,
  required ColorSchemeExtension colorSchemeExtension,
}) {
  return _getToolItemTheme(
    isDark: false,
    colorScheme: colorScheme,
    textTheme: textTheme,
    colorSchemeExtension: colorSchemeExtension,
  );
}

ToolItemThemeExtension getToolItemDarkTheme({
  required ColorScheme colorScheme,
  required TextTheme textTheme,
  required ColorSchemeExtension colorSchemeExtension,
}) {
  return _getToolItemTheme(
    isDark: true,
    colorScheme: colorScheme,
    textTheme: textTheme,
    colorSchemeExtension: colorSchemeExtension,
  );
}

ToolItemThemeExtension _getToolItemTheme({
  required bool isDark,
  required ColorScheme colorScheme,
  required TextTheme textTheme,
  required ColorSchemeExtension colorSchemeExtension,
}) {
  return ToolItemThemeExtension(
    enabledColor: textTheme.bodyMedium!.color!,
    disabledColor: colorSchemeExtension.onSurfaceVariantDisabled,
    disabledOpacity: AppOpacities.disabled,
    hoverColor: colorSchemeExtension.stateDefaultHovered,
    // A selected CHECK or RADIO item reads like a toggle Button that is on.
    selectedBackgroundColor: toggleOnColor(colorScheme, colorSchemeExtension),
    selectedBorderColor: toggleOnBorderColor(colorScheme),
    separatorColor: colorScheme.outline,
    dropdownIconColor: colorScheme.onSurfaceVariant,
    borderRadius: 6.0,
    separatorWidth: 20.0,
    separatorThickness: 1.0,
    separatorIndent: 8.0,
    defaultIconSize: toolItemIconSize,
    hoverZoomEnabled: hoverZoom,
    hoverZoomScale: 1.5,
    hoverZoomDuration: const Duration(milliseconds: 120),
    iconSize: 20.0,
    emptyButtonSize: 20.0,
    dropdownArrowSize: 16.0,
    buttonPadding: const EdgeInsets.symmetric(
      horizontal: 2.0,
      vertical: 0.0,
    ),
    textPadding: const EdgeInsets.symmetric(horizontal: 4.0),
    splashOpacity: 0.3,
    highlightOpacity: 0.2,
    separatorOpacity: 0.3,
    separatorBarWidth: 1.0,
    separatorBarMargin: const EdgeInsets.symmetric(vertical: 4.0),
    tooltipMargin: const EdgeInsets.symmetric(horizontal: 20),
    tooltipWaitDuration: const Duration(seconds: 1),
    segmentSelectedBackgroundColor: colorScheme.primary,
    segmentInnerColor: colorSchemeExtension.primaryVariant,
    segmentUnselectedBackgroundColor: isDark
        ? colorScheme.surfaceContainerHigh
        : colorSchemeExtension.secondaryBold,
    segmentSelectedTextColor: colorSchemeExtension.onPrimaryVariant,
    segmentUnselectedTextColor: colorScheme.onSurfaceVariant,
    segmentBorderRadius: 8.0,
    segmentPadding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 2.0),
    loadingIndicatorSizeFactor: 0.5,
    loadingIndicatorStrokeWidth: 2.0,
    tooltipPreferBelow: true,
    tooltipVerticalOffset: 24.0,
    segmentAnimationDuration: const Duration(milliseconds: 200),
    segmentKeywordText: 'Keyword',
    segmentDebugText: 'Debug',
    specialDropdownTooltipText: 'Create new Test Case',
    specialDropdownImageFilename: 'new_24',
    specialDropdownText: 'New Test Case',
    specialDropdownBackgroundColor: colorSchemeExtension.primaryVariant,
    specialDropdownTextColor: colorSchemeExtension.onPrimaryVariant,
    specialDropdownSeparatorColor: colorSchemeExtension.onPrimaryVariant,
    specialDropdownArrowColor: colorSchemeExtension.onPrimaryVariant,
    specialDropdownPadding: const EdgeInsets.symmetric(
      horizontal: 4.0,
      vertical: 1.0,
    ),
    specialDropdownItemSpacing: 2.0,
    // Smaller than body text, so an item's text doesn't outweigh its 16 px image. No letter
    // spacing: the Java size mirror (ToolItemTheme) measures text without it.
    fontStyle: textTheme.bodySmall?.copyWith(letterSpacing: 0),
    minTextContrast: kMinTextContrast,
  );
}

Color getSegmentTextColor(ToolItemThemeExtension widgetTheme, bool isSelected) {
  return isSelected
      ? widgetTheme.segmentSelectedTextColor
      : widgetTheme.segmentUnselectedTextColor;
}

