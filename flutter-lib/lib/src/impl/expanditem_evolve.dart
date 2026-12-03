import 'package:flutter/material.dart';
import '../gen/expanditem.dart';
import '../gen/widgets.dart';
import '../impl/item_evolve.dart';
import '../theme/theme_extensions/expanditem_theme_extension.dart';
import 'expanditem_header.dart';
import 'utils/native_overlay.dart';
import 'utils/widget_utils.dart';

class ExpandItemImpl<T extends ExpandItemSwt, V extends VExpandItem>
    extends ItemImpl<T, V> {
  @override
  Widget build(BuildContext context) {
    final widgetTheme = Theme.of(
      context,
    ).extension<ExpandItemThemeExtension>()!;

    final textColor = widgetTheme.foregroundColor;
    final backgroundColor = widgetTheme.backgroundColor;
    final borderColor = widgetTheme.borderColor;

    final textStyle = getTextStyle(
      context: context,
      font: null,
      textColor: textColor,
      baseTextStyle: widgetTheme.headerTextStyle,
    );

    Widget? content;
    if (state.control != null) {
      content = mapWidgetFromValue(state.control!);
    }

    final radius = BorderRadius.circular(widgetTheme.borderRadius);
    final decoration = BoxDecoration(
      color: backgroundColor,
      border: Border.all(color: borderColor, width: widgetTheme.borderWidth),
      borderRadius: radius,
    );
    return NativeOverlayScope(
      builder: (context, holdsOverlay, child) => DecoratedBox(
        decoration: decoration,
        child: RoundedOrSquareClip(
          borderRadius: radius,
          square: holdsOverlay,
          child: Padding(padding: decoration.padding, child: child),
        ),
      ),
      child: IntrinsicHeight(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            ExpandItemHeader(
              item: state,
              theme: widgetTheme,
              textStyle: textStyle,
              color: widgetTheme.headerBackgroundColor,
            ),
            // Content
            if (content != null)
              Flexible(
                child: Container(
                  color: widgetTheme.contentBackgroundColor,
                  padding: widgetTheme.contentPadding,
                  constraints: (state.height != null && state.height! > 0)
                      ? BoxConstraints(
                          minHeight: state.height!.toDouble(),
                          maxHeight: state.height!.toDouble(),
                        )
                      : null,
                  alignment: Alignment.topLeft,
                  child: content,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
