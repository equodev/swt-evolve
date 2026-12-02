import 'package:flutter/material.dart';
import 'package:theme_tailor_annotation/theme_tailor_annotation.dart';

part 'slider_theme_extension.tailor.dart';

@TailorMixin()
class SliderThemeExtension extends ThemeExtension<SliderThemeExtension> with _$SliderThemeExtensionTailorMixin {
  // Default minimum sizes (used when no bounds provided)
  final double minWidth;
  final double minHeight;
  final double minVerticalWidth;
  final double minVerticalHeight;

  // Default slider values
  final int minimum;
  final int maximum;
  final int selection;
  final int increment;
  final int pageIncrement;
  final int thumb;

  final double minTextContrast;

  const SliderThemeExtension({
    required this.minWidth,
    required this.minHeight,
    required this.minVerticalWidth,
    required this.minVerticalHeight,
    required this.minimum,
    required this.maximum,
    required this.selection,
    required this.increment,
    required this.pageIncrement,
    required this.thumb,
    required this.minTextContrast,
  });
}
