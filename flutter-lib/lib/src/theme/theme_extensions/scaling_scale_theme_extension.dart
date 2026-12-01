import 'package:flutter/material.dart';
import 'package:theme_tailor_annotation/theme_tailor_annotation.dart';


part 'scaling_scale_theme_extension.tailor.dart';

@TailorMixin()
class ScalingScaleThemeExtension
    extends ThemeExtension<ScalingScaleThemeExtension>
    with _$ScalingScaleThemeExtensionTailorMixin {
  final double chevronIconSize;
  final EdgeInsets chevronPadding;
  final Color chevronIconColor;
  final double stepIconSize;
  final EdgeInsets stepButtonPadding;
  final Color stepIconColor;
  final Color stepIconDisabledColor;

  /// Corner radius of the chevron's and the step buttons' ink.
  final double buttonRadius;
  final double fieldWidth;
  final EdgeInsets fieldPadding;
  /// The field's border at rest; transparent so the number shows without a box while the border
  /// still takes its width and the field keeps its size.
  final Color fieldRestBorderColor;
  final Color fieldHoverBorderColor;
  final Color fieldFocusedBorderColor;
  final double fieldBorderWidth;
  final double fieldBorderRadius;
  final double labelTextSize;
  final Color labelTextColor;
  final double trailingGap;
  final double scaleMin;
  final double scaleMax;
  final double scaleStep;
  final String decreaseTooltip;
  final String increaseTooltip;

  const ScalingScaleThemeExtension({
    required this.chevronIconSize,
    required this.chevronPadding,
    required this.chevronIconColor,
    required this.stepIconSize,
    required this.stepButtonPadding,
    required this.stepIconColor,
    required this.stepIconDisabledColor,
    required this.buttonRadius,
    required this.fieldWidth,
    required this.fieldPadding,
    required this.fieldRestBorderColor,
    required this.fieldHoverBorderColor,
    required this.fieldFocusedBorderColor,
    required this.fieldBorderWidth,
    required this.fieldBorderRadius,
    required this.labelTextSize,
    required this.labelTextColor,
    required this.trailingGap,
    required this.scaleMin,
    required this.scaleMax,
    required this.scaleStep,
    required this.decreaseTooltip,
    required this.increaseTooltip,
  });
}
