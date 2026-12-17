import 'package:flutter/material.dart';
import 'package:theme_tailor_annotation/theme_tailor_annotation.dart';

part 'composite_theme_extension.tailor.dart';

@TailorMixin()
class CompositeThemeExtension extends ThemeExtension<CompositeThemeExtension> with _$CompositeThemeExtensionTailorMixin {
  final Color backgroundColor;
  final Color disabledBackgroundColor;
  final Color borderColor;
  final Color focusedBorderColor;
  final double borderWidth;
  final double focusedBorderWidth;
  final double borderRadius;
  final double contentPadding;

  final Color workbenchAreaGapColor;
  final Color panelBorderColor;
  final double panelBorderWidth;
  final double panelBorderRadius;
  final double panelChildGap;
  /// Whether a panel side on the MainComposite's own edge draws its outline. A theme whose
  /// workbench edge is framed already turns it off, so that side does not read as a double border.
  final bool panelOutlineOnWorkbenchEdge;
  final Color panelShadowColor;
  final double panelShadowBlurRadius;
  final double panelShadowDx;
  final double panelShadowDy;

  const CompositeThemeExtension({
    required this.backgroundColor,
    required this.disabledBackgroundColor,
    required this.borderColor,
    required this.focusedBorderColor,
    required this.borderWidth,
    required this.focusedBorderWidth,
    required this.borderRadius,
    required this.contentPadding,
    required this.workbenchAreaGapColor,
    required this.panelBorderColor,
    required this.panelBorderWidth,
    required this.panelBorderRadius,
    required this.panelChildGap,
    required this.panelOutlineOnWorkbenchEdge,
    required this.panelShadowColor,
    required this.panelShadowBlurRadius,
    required this.panelShadowDx,
    required this.panelShadowDy,
  });
}
