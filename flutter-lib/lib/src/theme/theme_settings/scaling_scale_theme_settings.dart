import 'package:flutter/material.dart';

import '../theme_extensions/scaling_scale_theme_extension.dart';

ScalingScaleThemeExtension getScalingScaleLightTheme({
  required ColorScheme colorScheme,
}) {
  return _build(colorScheme: colorScheme);
}

ScalingScaleThemeExtension getScalingScaleDarkTheme({
  required ColorScheme colorScheme,
}) {
  return _build(colorScheme: colorScheme);
}

// The step buttons share the toolbar chevron's size so the row reads as one strip.
const double _toolbarIconSize = 18.0;
const EdgeInsets _toolbarButtonPadding = EdgeInsets.symmetric(horizontal: 4, vertical: 2);

ScalingScaleThemeExtension _build({required ColorScheme colorScheme}) {
  return ScalingScaleThemeExtension(
    chevronIconSize: _toolbarIconSize,
    chevronPadding: _toolbarButtonPadding,
    chevronIconColor: colorScheme.onSurfaceVariant,
    stepIconSize: _toolbarIconSize,
    stepButtonPadding: _toolbarButtonPadding,
    stepIconColor: colorScheme.onSurfaceVariant,
    stepIconDisabledColor: colorScheme.onSurfaceVariant.withValues(alpha: 0.38),
    buttonRadius: 4.0,
    fieldWidth: 44.0,
    fieldPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
    fieldRestBorderColor: Colors.transparent,
    fieldHoverBorderColor: colorScheme.outlineVariant,
    fieldFocusedBorderColor: colorScheme.primary,
    fieldBorderWidth: 1.0,
    fieldBorderRadius: 4.0,
    labelTextSize: 11.0,
    labelTextColor: colorScheme.onSurfaceVariant,
    trailingGap: 4.0,
    scaleMin: 0.5,
    scaleMax: 2.0,
    scaleStep: 0.05,
    decreaseTooltip: 'Decrease scale',
    increaseTooltip: 'Increase scale',
  );
}
