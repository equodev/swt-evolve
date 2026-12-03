import 'dart:math';

import 'package:flutter/material.dart';
import '../theme_extensions/text_theme_extension.dart';
import '../theme_extensions/color_scheme_extension.dart';
import '../../gen/text.dart';
import '../../gen/swt.dart';
import '../../gen/color.dart';
import '../../gen/font.dart';
import '../../impl/color_utils.dart';
import '../../impl/utils/font_utils.dart';
import '../../impl/utils/widget_utils.dart';
import '../../impl/widget_config.dart';

/// The inset between a single-line Text's frame, or its bounds when it has none, and the text.
const EdgeInsets singleLineTextInset = EdgeInsets.symmetric(horizontal: 3.0);

/// The space on each side of a search Text's icon; its box replaces the frame padding on that side.
const double searchIconGap = 2.0;

TextThemeExtension getTextLightTheme({
  required ColorScheme colorScheme,
  required TextTheme textTheme,
  required ColorSchemeExtension colorSchemeExtension,
}) {
  return _getTextTheme(
    isDark: false,
    colorScheme: colorScheme,
    textTheme: textTheme,
    colorSchemeExtension: colorSchemeExtension,
  );
}

TextThemeExtension getTextDarkTheme({
  required ColorScheme colorScheme,
  required TextTheme textTheme,
  required ColorSchemeExtension colorSchemeExtension,
}) {
  return _getTextTheme(
    isDark: true,
    colorScheme: colorScheme,
    textTheme: textTheme,
    colorSchemeExtension: colorSchemeExtension,
  );
}

TextThemeExtension _getTextTheme({
  required bool isDark,
  required ColorScheme colorScheme,
  required TextTheme textTheme,
  required ColorSchemeExtension colorSchemeExtension,
}) {
  final baseTextStyle = textTheme.bodyMedium ?? const TextStyle();
  
  final backgroundColor = isDark ? colorScheme.surfaceContainer : colorScheme.surface;

  return TextThemeExtension(
    textColor: colorSchemeExtension.labelInputDefault,
    disabledTextColor: colorSchemeExtension.labelInputDisabled,
    placeholderColor: colorSchemeExtension.surfacePlaceholder,
    helperTextColor: colorScheme.onSurfaceVariant,
    errorTextColor: colorScheme.error,
    backgroundColor: backgroundColor,
    disabledBackgroundColor: colorScheme.surfaceVariant,
    hoverBackgroundColor: colorSchemeExtension.surfaceFocused,
    focusedBackgroundColor: colorSchemeExtension.surfaceFocused,
    // A dark theme's outline is too dim to frame a field on its own: an empty one would vanish.
    borderColor: isDark
        ? boundaryOn(colorScheme.outline, backgroundColor)
        : colorSchemeExtension.surfaceBorderEnabled,
    hoverBorderColor: colorSchemeExtension.surfaceBorderHovered,
    focusedBorderColor: colorSchemeExtension.surfaceBorderFocused,
    errorBorderColor: colorScheme.error,
    disabledBorderColor: colorSchemeExtension.surfaceBorderDisabled,    
    
    // Border properties
    borderRadius: 4.0,
    borderWidth: 1.0,
    hoverBorderWidth: 2.0,
    focusedBorderWidth: 2.0,
    errorBorderWidth: 1.0,
    
    // Padding and spacing
    contentPadding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 6.5),
    
    // Typography
    fontSize: baseTextStyle.fontSize ?? 14.0,
    fontWeight: baseTextStyle.fontWeight ?? FontWeight.w400,
    fontFamily: baseTextStyle.fontFamily,
    letterSpacing: baseTextStyle.letterSpacing ?? 0.0,
    lineHeight: baseTextStyle.height ?? 1.4,
    
    // Helper text
    helperTextFontSize: 12.0,
    helperTextSpacing: 4.0,
    
    // Interactive properties
    focusAnimationDuration: const Duration(milliseconds: 200),
    focusAnimationCurve: Curves.easeInOut,
    hoverAnimationDuration: const Duration(milliseconds: 150),
    hoverAnimationCurve: Curves.easeInOut,
    
    // Password field
    passwordToggleColor: colorScheme.onSurfaceVariant,
    passwordToggleHoverColor: colorScheme.onSurface,
    passwordToggleSize: 20.0,

    // Search field
    searchIconSize: 20.0,

    minTextContrast: kMinTextContrast,
  );
}

TextStyle getTextFieldTextStyle(
  BuildContext context,
  VText state,
  TextThemeExtension widgetTheme,
) {
  final enabled = state.enabled ?? false;
  
  final textColor = enabled 
      ? getForegroundColor(
          foreground: state.foreground,
          defaultColor: widgetTheme.textColor,
          context: context,
          minContrast: widgetTheme.minTextContrast,
          ground: state.background,
        )
      : widgetTheme.disabledTextColor;

  final baseStyle = TextStyle(
    color: textColor,
    fontSize: widgetTheme.fontSize,
    fontWeight: widgetTheme.fontWeight,
    fontFamily: widgetTheme.fontFamily,
    letterSpacing: widgetTheme.letterSpacing,
    height: widgetTheme.lineHeight,
  );

  return getTextStyle(
    context: context,
    font: state.font,
    textColor: textColor,
    baseTextStyle: baseStyle,
  );
}

InputDecoration getInputDecoration(
  BuildContext context,
  VText state,
  TextThemeExtension widgetTheme,
  TextEditingController controller,
  Function() onClear,
) {
  final enabled = state.enabled ?? false;
  
  final defaultBgColor = enabled
      ? widgetTheme.backgroundColor
      : widgetTheme.disabledBackgroundColor;
  final bgColor = getBackgroundColor(
    background: state.background,
    defaultColor: defaultBgColor,
    context: context,
  ) ?? defaultBgColor;
  
  final hintColor = widgetTheme.placeholderColor;
  
  final disabledBorderColor = widgetTheme.disabledBorderColor;
  final borderWidth = widgetTheme.borderWidth;
  final borderRadius = widgetTheme.borderRadius;

  final isSearch = hasStyle(state.style, SWT.SEARCH);
  final hasSearchIcon = isSearch && hasStyle(state.style, SWT.ICON_SEARCH);
  final hasCancelIcon = isSearch && hasStyle(state.style, SWT.ICON_CANCEL);
  final isBorderless = !hasStyle(state.style, SWT.BORDER);
  // SWT.TRANSPARENT means "paint nothing of my own" (the same convention already honored for
  // CLabel/Canvas/Composite) -- filled was unconditional here, keyed off nothing at all, so a
  // TRANSPARENT-styled Text (e.g. this app's username/password fields) always painted an opaque
  // fill anyway. state.background is Java's already-resolved (never-null) color regardless of
  // whether this Control set one itself, so hasOwnBackground is what actually distinguishes "I
  // have a real color of my own" from "this is just an inherited default".
  final shouldFill = !hasStyle(state.style, SWT.TRANSPARENT) ||
      (state.hasOwnBackground ?? false);
  final isReadOnly =
      !(state.editable ?? true) || hasStyle(state.style, SWT.READ_ONLY);
  // A read-only Text with no frame and no scroll bars is text on its parent, as a Label is:
  // enabled or not, it paints only a background the application gave it.
  final isBare = isReadOnly &&
      isBorderless &&
      !hasStyle(state.style, SWT.H_SCROLL) &&
      !hasStyle(state.style, SWT.V_SCROLL);
  final paintsOwnGround =
      !isBare || (paintsAppBackground(context, state.background) && (state.hasOwnBackground ?? false));

  final iconColor = enabled ? widgetTheme.textColor : widgetTheme.disabledTextColor;

  final textHeight = widgetTheme.fontSize * widgetTheme.lineHeight;
  final iconSize = min(widgetTheme.searchIconSize, textHeight);
  // Flutter's default icon boxes are 48 px wide, which leaves a narrow search field no room for its text.
  final iconBox = BoxConstraints.tightFor(width: iconSize + 2 * searchIconGap);
  final framePadding = isBorderless ? singleLineTextInset : widgetTheme.contentPadding;
  final contentPadding = framePadding.copyWith(
    left: hasSearchIcon ? 0 : null,
    right: hasCancelIcon ? 0 : null,
  );

  final transparentBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(borderRadius),
    borderSide: BorderSide.none,
  );
  final outlineBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(borderRadius),
    borderSide: focusAwareBorderSide(
      focused: false,
      color: widgetTheme.borderColor,
      width: widgetTheme.borderWidth,
      focusedColor: widgetTheme.focusedBorderColor,
      focusedWidth: widgetTheme.focusedBorderWidth,
    ),
  );
  final outlineEnabled = outlineBorder;
  final outlineFocused = OutlineInputBorder(
    borderRadius: BorderRadius.circular(borderRadius),
    borderSide: focusAwareBorderSide(
      focused: true,
      color: widgetTheme.borderColor,
      width: widgetTheme.borderWidth,
      focusedColor: widgetTheme.focusedBorderColor,
      focusedWidth: widgetTheme.focusedBorderWidth,
    ),
  );
  final outlineDisabled = OutlineInputBorder(
    borderRadius: BorderRadius.circular(borderRadius),
    borderSide: BorderSide(color: disabledBorderColor, width: borderWidth),
  );

  return InputDecoration(
    hintText: state.message,
    hintStyle: TextStyle(color: hintColor),
    isDense: true,
    // Without SWT.BORDER there is no frame, so none of the frame's padding either, as natively.
    contentPadding: contentPadding,
    prefixIcon: hasSearchIcon
        ? Icon(Icons.search, color: iconColor, size: iconSize)
        : null,
    prefixIconConstraints: hasSearchIcon ? iconBox : null,
    suffixIcon: hasCancelIcon
        ? IconButton(
            icon: Icon(Icons.close, color: iconColor, size: iconSize),
            onPressed: enabled ? onClear : null,
            splashRadius: iconSize / 2 + searchIconGap,
            padding: EdgeInsets.zero,
            constraints: iconBox,
          )
        : null,
    suffixIconConstraints: hasCancelIcon ? iconBox : null,
    border: isBorderless ? transparentBorder : outlineBorder,
    enabledBorder: isBorderless ? transparentBorder : outlineEnabled,
    focusedBorder: isBorderless ? transparentBorder : outlineFocused,
    disabledBorder: isBorderless ? transparentBorder : outlineDisabled,
    fillColor: bgColor,
    filled: shouldFill && paintsOwnGround,
    counterText: '',
    hoverColor: isReadOnly ? widgetTheme.backgroundColor.withOpacity(0) : null,
  );
}


