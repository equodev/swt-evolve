import 'package:flutter/material.dart';
import '../../impl/utils/widget_utils.dart';
import '../../impl/utils/pill_tab.dart' show pillTabs;
import '../../impl/widget_config.dart';
import '../theme_extensions/ctabfolder_theme_extension.dart';
import '../theme_extensions/color_scheme_extension.dart';

CTabFolderThemeExtension getCTabFolderLightTheme({
  required ColorScheme colorScheme,
  required TextTheme textTheme,
  required ColorSchemeExtension colorSchemeExtension,
}) {
  return _getCTabFolderTheme(
    isDark: false,
    colorScheme: colorScheme,
    textTheme: textTheme,
    colorSchemeExtension: colorSchemeExtension,
  );
}

CTabFolderThemeExtension getCTabFolderDarkTheme({
  required ColorScheme colorScheme,
  required TextTheme textTheme,
  required ColorSchemeExtension colorSchemeExtension,
}) {
  return _getCTabFolderTheme(
    isDark: true,
    colorScheme: colorScheme,
    textTheme: textTheme,
    colorSchemeExtension: colorSchemeExtension,
  );
}

CTabFolderThemeExtension _getCTabFolderTheme({
  required bool isDark,
  required ColorScheme colorScheme,
  required TextTheme textTheme,
  required ColorSchemeExtension colorSchemeExtension,
}) {
  final baseTextStyle = textTheme.bodyLarge ?? const TextStyle();
  // The selected tab stands out by background and frame, not by its text colour.
  final textColor = colorScheme.onSurfaceVariant;
  final highlightColor = colorSchemeExtension.ctabFolderHighlightColor;
  final unselectedColor = colorSchemeExtension.ctabFolderUnselectedColor;

  return CTabFolderThemeExtension(
    // Tab bar colors
    tabBarBackgroundColor: pillTabs ? colorScheme.surface : unselectedColor,
    tabBarBorderColor: pillTabs ? colorSchemeExtension.toolbarDivider : colorSchemeExtension.surfaceBorderEnabled,
    
    // Tab colors
    tabBackgroundColor: pillTabs ? colorScheme.surface : unselectedColor,
    tabSelectedBackgroundColor: colorScheme.surface,
    tabHoverBackgroundColor: pillTabs
        ? colorScheme.surface
        : Color.alphaBlend(colorScheme.onSurface.withOpacity(0.08), unselectedColor),
    tabDisabledBackgroundColor: colorScheme.surfaceVariant,

    // Tab border colors
    tabBorderColor: colorSchemeExtension.stateDefaultEnabled,
    tabSelectedBorderColor: colorScheme.primary,
    tabHoverBorderColor: colorSchemeExtension.surfaceBorderHovered,
    tabDisabledBorderColor: colorSchemeExtension.surfaceBorderDisabled,

    // Tab text colors
    tabTextColor: textColor,
    tabSelectedTextColor: textColor,
    tabHoverTextColor: colorScheme.onSurface,
    tabDisabledTextColor: colorSchemeExtension.onSurfaceVariantDisabled,
    
    tabUnselectedTextOpacity: 1.0,
    
    // Tab close button
    tabCloseButtonColor: colorScheme.onSurface,
    tabCloseButtonSelectedOpacity: 0.9,
    tabCloseButtonUnselectedOpacity: 0.7,
    
    // Highlight color (for selected tab top border)
    tabHighlightColor: highlightColor,
    tabFocusRingColor: focusIndicators ? colorSchemeExtension.surfaceBorderFocused : colorSchemeExtension.stateDefaultEnabled,
    tabFocusRingWidth: 2.0,
    
    // Tab border properties
    tabBorderWidth: 0.0,
    tabSelectedBorderWidth: 1.0,
    tabHighlightBorderWidth: 2.0,
    tabBorderRadius: 3.0,
    
    // Tab padding
    tabHorizontalPadding: 6.0,
    coveredTabFadeWidth: 24.0,
    tabVerticalPadding: 0.0,
    
    // Tab typography
    tabTextStyle: baseTextStyle,
    tabSelectedTextStyle: baseTextStyle,
    
    // Tab content area
    tabContentBackgroundColor: colorScheme.surface,
    tabContentBorderColor: pillTabs ? colorScheme.surface : colorSchemeExtension.surfaceBorderEnabled,
    outlineColor: colorScheme.outlineVariant,
    
    // Tab sizes
    tabIconSize: 16.0,
    // CTabFolderRenderer's BUTTON_SIZE: what SWT gives a tab's close button.
    tabCloseIconSize: 16.0,
    controlButtonSize: 14.0,
    
    // Tab spacing
    tabIconTextSpacing: 14.0,
    // CTabFolderRenderer's INTERNAL_SPACING between the label and the close button.
    tabCloseButtonSpacing: 4.0,
    
    // Tab icon/text padding
    tabIconBottomPadding: 1.0,
    tabTextBottomPadding: 0.0,
    tabCloseIconBottomPadding: 1.0,
    
    // Control buttons
    controlButtonColor: colorScheme.onSurface,
    controlButtonHoverColor: colorSchemeExtension.stateDefaultHovered,
    controlButtonHorizontalPadding: 2.0,
    controlButtonSpacing: 2.0,
    controlButtonScale: 1,
    
    // Hover reveal animation
    hoverRevealDuration: const Duration(milliseconds: 250),
    hoverHideDuration: const Duration(milliseconds: 500),
    
    // Scrollbar
    tabScrollbarThickness: 2.0,
    
    // Top right controls overlay shadow
    topRightControlsShadowColor: colorScheme.shadow,
    topRightControlsShadowOpacity: 0.1,
    topRightControlsShadowBlurRadius: 4.0,
    topRightControlsShadowOffset: const Offset(0, 2),
    
    // Top right controls padding
    topRightControlsPadding: const EdgeInsets.symmetric(horizontal: 4.0),
    
    // Scrollbar hide delay
    scrollbarHideDelay: const Duration(milliseconds: 800),

    // Drag threshold
    tabDragThreshold: 8.0,

    // Chevron overflow menu
    chevronMenuItemHeight: 28.0,
    chevronMenuItemPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),

    minTextContrast: kMinTextContrast,
  );
}

Color getCTabTextColor(
  CTabFolderThemeExtension widgetTheme,
  bool isSelected,
  bool enabled, {
  Color? resolvedSelectionForeground,
  bool isHovered = false,
}) {
  if (!enabled) return widgetTheme.tabDisabledTextColor;
  if (isSelected) return resolvedSelectionForeground ?? widgetTheme.tabSelectedTextColor;
  if (isHovered) return widgetTheme.tabHoverTextColor;
  return widgetTheme.tabTextColor.withOpacity(widgetTheme.tabUnselectedTextOpacity);
}

Color getCTabBackgroundColor(
  CTabFolderThemeExtension widgetTheme,
  bool isSelected,
  bool enabled, {
  Color? resolvedSelectionBackground,
  bool useDefaultTheme = false,
  bool isHovered = false,
}) {
  if (!enabled) return widgetTheme.tabDisabledBackgroundColor;
  if (isSelected) {
    if (useDefaultTheme) return widgetTheme.tabSelectedBackgroundColor;
    return resolvedSelectionBackground ?? widgetTheme.tabSelectedBackgroundColor;
  }
  if (isHovered) return widgetTheme.tabHoverBackgroundColor;
  return widgetTheme.tabBackgroundColor;
}

Color getCTabBorderColor(
  CTabFolderThemeExtension widgetTheme,
  bool enabled, {
  bool isHovered = false,
}) {
  if (!enabled) return widgetTheme.tabDisabledBorderColor;
  if (isHovered) return widgetTheme.tabHoverBorderColor;
  return widgetTheme.tabBorderColor;
}

TextStyle? getCTabTextStyle(
  CTabFolderThemeExtension widgetTheme,
  bool isSelected,
  bool enabled,
) {
  return (isSelected && enabled)
      ? widgetTheme.tabSelectedTextStyle
      : widgetTheme.tabTextStyle;
}

Color getCTabCloseButtonColor(CTabFolderThemeExtension widgetTheme, bool isSelected) {
  return widgetTheme.tabCloseButtonColor.withOpacity(
    isSelected
        ? widgetTheme.tabCloseButtonSelectedOpacity
        : widgetTheme.tabCloseButtonUnselectedOpacity,
  );
}

bool showsCTabFocusRing(CTabFolderThemeExtension theme) => theme.tabFocusRingColor.a > 0;

/// The ring side for the selected tab of the active folder, or null when no ring is drawn.
BorderSide? getCTabFocusRingSide(
  CTabFolderThemeExtension theme, {
  required bool selected,
  required bool enabled,
  required bool active,
}) =>
    selected && enabled && active && showsCTabFocusRing(theme)
        ? BorderSide(color: theme.tabFocusRingColor, width: theme.tabFocusRingWidth)
        : null;
