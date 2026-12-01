// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'scaling_scale_theme_extension.dart';

// **************************************************************************
// TailorAnnotationsGenerator
// **************************************************************************

mixin _$ScalingScaleThemeExtensionTailorMixin
    on ThemeExtension<ScalingScaleThemeExtension> {
  double get chevronIconSize;
  EdgeInsets get chevronPadding;
  Color get chevronIconColor;
  double get stepIconSize;
  EdgeInsets get stepButtonPadding;
  Color get stepIconColor;
  Color get stepIconDisabledColor;
  double get buttonRadius;
  double get fieldWidth;
  EdgeInsets get fieldPadding;
  Color get fieldRestBorderColor;
  Color get fieldHoverBorderColor;
  Color get fieldFocusedBorderColor;
  double get fieldBorderWidth;
  double get fieldBorderRadius;
  double get labelTextSize;
  Color get labelTextColor;
  double get trailingGap;
  double get scaleMin;
  double get scaleMax;
  double get scaleStep;
  String get decreaseTooltip;
  String get increaseTooltip;

  @override
  ScalingScaleThemeExtension copyWith({
    double? chevronIconSize,
    EdgeInsets? chevronPadding,
    Color? chevronIconColor,
    double? stepIconSize,
    EdgeInsets? stepButtonPadding,
    Color? stepIconColor,
    Color? stepIconDisabledColor,
    double? buttonRadius,
    double? fieldWidth,
    EdgeInsets? fieldPadding,
    Color? fieldRestBorderColor,
    Color? fieldHoverBorderColor,
    Color? fieldFocusedBorderColor,
    double? fieldBorderWidth,
    double? fieldBorderRadius,
    double? labelTextSize,
    Color? labelTextColor,
    double? trailingGap,
    double? scaleMin,
    double? scaleMax,
    double? scaleStep,
    String? decreaseTooltip,
    String? increaseTooltip,
  }) {
    return ScalingScaleThemeExtension(
      chevronIconSize: chevronIconSize ?? this.chevronIconSize,
      chevronPadding: chevronPadding ?? this.chevronPadding,
      chevronIconColor: chevronIconColor ?? this.chevronIconColor,
      stepIconSize: stepIconSize ?? this.stepIconSize,
      stepButtonPadding: stepButtonPadding ?? this.stepButtonPadding,
      stepIconColor: stepIconColor ?? this.stepIconColor,
      stepIconDisabledColor:
          stepIconDisabledColor ?? this.stepIconDisabledColor,
      buttonRadius: buttonRadius ?? this.buttonRadius,
      fieldWidth: fieldWidth ?? this.fieldWidth,
      fieldPadding: fieldPadding ?? this.fieldPadding,
      fieldRestBorderColor: fieldRestBorderColor ?? this.fieldRestBorderColor,
      fieldHoverBorderColor:
          fieldHoverBorderColor ?? this.fieldHoverBorderColor,
      fieldFocusedBorderColor:
          fieldFocusedBorderColor ?? this.fieldFocusedBorderColor,
      fieldBorderWidth: fieldBorderWidth ?? this.fieldBorderWidth,
      fieldBorderRadius: fieldBorderRadius ?? this.fieldBorderRadius,
      labelTextSize: labelTextSize ?? this.labelTextSize,
      labelTextColor: labelTextColor ?? this.labelTextColor,
      trailingGap: trailingGap ?? this.trailingGap,
      scaleMin: scaleMin ?? this.scaleMin,
      scaleMax: scaleMax ?? this.scaleMax,
      scaleStep: scaleStep ?? this.scaleStep,
      decreaseTooltip: decreaseTooltip ?? this.decreaseTooltip,
      increaseTooltip: increaseTooltip ?? this.increaseTooltip,
    );
  }

  @override
  ScalingScaleThemeExtension lerp(
    covariant ThemeExtension<ScalingScaleThemeExtension>? other,
    double t,
  ) {
    if (other is! ScalingScaleThemeExtension)
      return this as ScalingScaleThemeExtension;
    return ScalingScaleThemeExtension(
      chevronIconSize: t < 0.5 ? chevronIconSize : other.chevronIconSize,
      chevronPadding: t < 0.5 ? chevronPadding : other.chevronPadding,
      chevronIconColor: Color.lerp(
        chevronIconColor,
        other.chevronIconColor,
        t,
      )!,
      stepIconSize: t < 0.5 ? stepIconSize : other.stepIconSize,
      stepButtonPadding: t < 0.5 ? stepButtonPadding : other.stepButtonPadding,
      stepIconColor: Color.lerp(stepIconColor, other.stepIconColor, t)!,
      stepIconDisabledColor: Color.lerp(
        stepIconDisabledColor,
        other.stepIconDisabledColor,
        t,
      )!,
      buttonRadius: t < 0.5 ? buttonRadius : other.buttonRadius,
      fieldWidth: t < 0.5 ? fieldWidth : other.fieldWidth,
      fieldPadding: t < 0.5 ? fieldPadding : other.fieldPadding,
      fieldRestBorderColor: Color.lerp(
        fieldRestBorderColor,
        other.fieldRestBorderColor,
        t,
      )!,
      fieldHoverBorderColor: Color.lerp(
        fieldHoverBorderColor,
        other.fieldHoverBorderColor,
        t,
      )!,
      fieldFocusedBorderColor: Color.lerp(
        fieldFocusedBorderColor,
        other.fieldFocusedBorderColor,
        t,
      )!,
      fieldBorderWidth: t < 0.5 ? fieldBorderWidth : other.fieldBorderWidth,
      fieldBorderRadius: t < 0.5 ? fieldBorderRadius : other.fieldBorderRadius,
      labelTextSize: t < 0.5 ? labelTextSize : other.labelTextSize,
      labelTextColor: Color.lerp(labelTextColor, other.labelTextColor, t)!,
      trailingGap: t < 0.5 ? trailingGap : other.trailingGap,
      scaleMin: t < 0.5 ? scaleMin : other.scaleMin,
      scaleMax: t < 0.5 ? scaleMax : other.scaleMax,
      scaleStep: t < 0.5 ? scaleStep : other.scaleStep,
      decreaseTooltip: t < 0.5 ? decreaseTooltip : other.decreaseTooltip,
      increaseTooltip: t < 0.5 ? increaseTooltip : other.increaseTooltip,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is ScalingScaleThemeExtension &&
            const DeepCollectionEquality().equals(
              chevronIconSize,
              other.chevronIconSize,
            ) &&
            const DeepCollectionEquality().equals(
              chevronPadding,
              other.chevronPadding,
            ) &&
            const DeepCollectionEquality().equals(
              chevronIconColor,
              other.chevronIconColor,
            ) &&
            const DeepCollectionEquality().equals(
              stepIconSize,
              other.stepIconSize,
            ) &&
            const DeepCollectionEquality().equals(
              stepButtonPadding,
              other.stepButtonPadding,
            ) &&
            const DeepCollectionEquality().equals(
              stepIconColor,
              other.stepIconColor,
            ) &&
            const DeepCollectionEquality().equals(
              stepIconDisabledColor,
              other.stepIconDisabledColor,
            ) &&
            const DeepCollectionEquality().equals(
              buttonRadius,
              other.buttonRadius,
            ) &&
            const DeepCollectionEquality().equals(
              fieldWidth,
              other.fieldWidth,
            ) &&
            const DeepCollectionEquality().equals(
              fieldPadding,
              other.fieldPadding,
            ) &&
            const DeepCollectionEquality().equals(
              fieldRestBorderColor,
              other.fieldRestBorderColor,
            ) &&
            const DeepCollectionEquality().equals(
              fieldHoverBorderColor,
              other.fieldHoverBorderColor,
            ) &&
            const DeepCollectionEquality().equals(
              fieldFocusedBorderColor,
              other.fieldFocusedBorderColor,
            ) &&
            const DeepCollectionEquality().equals(
              fieldBorderWidth,
              other.fieldBorderWidth,
            ) &&
            const DeepCollectionEquality().equals(
              fieldBorderRadius,
              other.fieldBorderRadius,
            ) &&
            const DeepCollectionEquality().equals(
              labelTextSize,
              other.labelTextSize,
            ) &&
            const DeepCollectionEquality().equals(
              labelTextColor,
              other.labelTextColor,
            ) &&
            const DeepCollectionEquality().equals(
              trailingGap,
              other.trailingGap,
            ) &&
            const DeepCollectionEquality().equals(scaleMin, other.scaleMin) &&
            const DeepCollectionEquality().equals(scaleMax, other.scaleMax) &&
            const DeepCollectionEquality().equals(scaleStep, other.scaleStep) &&
            const DeepCollectionEquality().equals(
              decreaseTooltip,
              other.decreaseTooltip,
            ) &&
            const DeepCollectionEquality().equals(
              increaseTooltip,
              other.increaseTooltip,
            ));
  }

  @override
  int get hashCode {
    return Object.hashAll([
      runtimeType.hashCode,
      const DeepCollectionEquality().hash(chevronIconSize),
      const DeepCollectionEquality().hash(chevronPadding),
      const DeepCollectionEquality().hash(chevronIconColor),
      const DeepCollectionEquality().hash(stepIconSize),
      const DeepCollectionEquality().hash(stepButtonPadding),
      const DeepCollectionEquality().hash(stepIconColor),
      const DeepCollectionEquality().hash(stepIconDisabledColor),
      const DeepCollectionEquality().hash(buttonRadius),
      const DeepCollectionEquality().hash(fieldWidth),
      const DeepCollectionEquality().hash(fieldPadding),
      const DeepCollectionEquality().hash(fieldRestBorderColor),
      const DeepCollectionEquality().hash(fieldHoverBorderColor),
      const DeepCollectionEquality().hash(fieldFocusedBorderColor),
      const DeepCollectionEquality().hash(fieldBorderWidth),
      const DeepCollectionEquality().hash(fieldBorderRadius),
      const DeepCollectionEquality().hash(labelTextSize),
      const DeepCollectionEquality().hash(labelTextColor),
      const DeepCollectionEquality().hash(trailingGap),
      const DeepCollectionEquality().hash(scaleMin),
      const DeepCollectionEquality().hash(scaleMax),
      const DeepCollectionEquality().hash(scaleStep),
      const DeepCollectionEquality().hash(decreaseTooltip),
      const DeepCollectionEquality().hash(increaseTooltip),
    ]);
  }
}

extension ScalingScaleThemeExtensionBuildContextProps on BuildContext {
  ScalingScaleThemeExtension get scalingScaleThemeExtension =>
      Theme.of(this).extension<ScalingScaleThemeExtension>()!;
  double get chevronIconSize => scalingScaleThemeExtension.chevronIconSize;
  EdgeInsets get chevronPadding => scalingScaleThemeExtension.chevronPadding;
  Color get chevronIconColor => scalingScaleThemeExtension.chevronIconColor;
  double get stepIconSize => scalingScaleThemeExtension.stepIconSize;
  EdgeInsets get stepButtonPadding =>
      scalingScaleThemeExtension.stepButtonPadding;
  Color get stepIconColor => scalingScaleThemeExtension.stepIconColor;
  Color get stepIconDisabledColor =>
      scalingScaleThemeExtension.stepIconDisabledColor;

  /// Corner radius of the chevron's and the step buttons' ink.
  double get buttonRadius => scalingScaleThemeExtension.buttonRadius;
  double get fieldWidth => scalingScaleThemeExtension.fieldWidth;
  EdgeInsets get fieldPadding => scalingScaleThemeExtension.fieldPadding;

  /// The field's border at rest; transparent so the number shows without a box while the border
  /// still takes its width and the field keeps its size.
  Color get fieldRestBorderColor =>
      scalingScaleThemeExtension.fieldRestBorderColor;
  Color get fieldHoverBorderColor =>
      scalingScaleThemeExtension.fieldHoverBorderColor;
  Color get fieldFocusedBorderColor =>
      scalingScaleThemeExtension.fieldFocusedBorderColor;
  double get fieldBorderWidth => scalingScaleThemeExtension.fieldBorderWidth;
  double get fieldBorderRadius => scalingScaleThemeExtension.fieldBorderRadius;
  double get labelTextSize => scalingScaleThemeExtension.labelTextSize;
  Color get labelTextColor => scalingScaleThemeExtension.labelTextColor;
  double get trailingGap => scalingScaleThemeExtension.trailingGap;
  double get scaleMin => scalingScaleThemeExtension.scaleMin;
  double get scaleMax => scalingScaleThemeExtension.scaleMax;
  double get scaleStep => scalingScaleThemeExtension.scaleStep;
  String get decreaseTooltip => scalingScaleThemeExtension.decreaseTooltip;
  String get increaseTooltip => scalingScaleThemeExtension.increaseTooltip;
}
