import 'utils/test_anchors.dart';
import 'dart:convert';
import 'dart:typed_data' show Uint8List;
import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';
import 'package:swtflutter/src/impl/widget_config.dart';
import 'dart:math' as math;
import '../gen/swt.dart';
import '../gen/toolitem.dart';
import '../gen/widget.dart';
import '../gen/widgets.dart';
import '../gen/image.dart';
import '../impl/item_evolve.dart';
import './utils/image_utils.dart';
import './utils/text_utils.dart';
import './utils/viewport_clip.dart';
import './utils/widget_utils.dart';
import '../custom/main_toolbar_scope.dart';
import '../custom/toolbar_composite.dart';
import '../custom/rich_tooltip.dart';
import '../custom/toast.dart';
import '../theme/theme_extensions/toolitem_theme_extension.dart';
import '../theme/theme_extensions/toolbar_theme_extension.dart';
import 'toolbar_evolve.dart';
import 'utils/enter_to_the_shell.dart';
import 'utils/timed_layout_builder.dart';
import 'dart:ui';

/// The largest icon a ToolItem shows in the main toolbar, as Java measures it there
/// (`Sizes.MAIN_TOOLBAR_ICON_SIZE`): an Eclipse toolbar image's size.
const double mainToolbarIconSize = 16.0;

class ToolItemImpl<T extends ToolItemSwt, V extends VToolItem>
    extends ItemImpl<T, V> {
  bool _isHovered = false;

  /// Counts the toolbar buttons this item built, and which one [_hoverable] was made for, at which
  /// shape of the width ([_buildToolbarButton]).
  int _builds = 0;
  int _hoverableBuild = -1;
  (bool, double)? _hoverableShape;
  Widget? _hoverable;

  final _buttonFocus = ToolItemFocusNode(debugLabel: 'ToolItem');
  final _arrowFocus = ToolItemFocusNode(debugLabel: 'ToolItem arrow', arrow: true);

  @override
  void dispose() {
    _buttonFocus.dispose();
    _arrowFocus.dispose();
    super.dispose();
  }

  /// The longest side [image] is drawn at: [defaultSize], or less where the item's box is smaller.
  /// Each side of the image is held to its own bound, so a wide image (a logo) is limited by the
  /// item's width along its long side and not squeezed into a square of the item's height.
  double _calculateIconSize(BoxConstraints? constraints, double defaultSize, [VImage? image]) {
    if (constraints == null) return defaultSize;
    final maxW = constraints.maxWidth.isFinite ? constraints.maxWidth : defaultSize;
    final maxH = constraints.maxHeight.isFinite ? constraints.maxHeight : defaultSize;
    final natural = ImageUtils.logicalSize(image);
    final widthShare = natural == null ? 1.0 : natural.width / natural.longestSide;
    final heightShare = natural == null ? 1.0 : natural.height / natural.longestSide;
    final cap = math.max(10.0, math.min(maxW / widthShare, maxH / heightShare));
    return math.min(defaultSize, cap);
  }

  /// The larger side of [image] as Java sent it: the icon is drawn in that square rather than at the theme's size.
  double? _imageSize(VImage? image) => ImageUtils.logicalSize(image)?.longestSide;

  /// Hover feedback asked for by applications whose toolbars are dense enough that the background
  /// highlight alone is easy to miss. The item keeps the box `Sizes.computeSize` laid the toolbar
  /// out from, so hovering never reflows it.
  Widget _applyHoverZoom(Widget icon, bool enabled) {
    final theme = Theme.of(context).extension<ToolItemThemeExtension>()!;
    if (!theme.hoverZoomEnabled) return icon;
    return _HoverZoom(
      zoomed: enabled && _isHovered,
      scale: theme.hoverZoomScale,
      duration: theme.hoverZoomDuration,
      child: icon,
    );
  }

  Widget _buildImageWidget(
    VImage? image,
    bool enabled,
    BoxConstraints? constraints,
    double defaultIconSize,
    Color iconColor,
    ToolItemThemeExtension widgetTheme,
  ) =>
      _applyHoverZoom(
        _buildImage(image, enabled, constraints, defaultIconSize, iconColor, widgetTheme),
        enabled,
      );

  Widget _buildImage(
    VImage? image,
    bool enabled,
    BoxConstraints? constraints,
    double defaultIconSize,
    Color iconColor,
    ToolItemThemeExtension widgetTheme,
  ) {
    final iconSize = _calculateIconSize(constraints, defaultIconSize, image);
    final render = ImageUtils.buildVImageAsync(
      image,
      size: iconSize,
      color: iconColor,
      enabled: enabled,
      constraints: constraints,
      useBinaryImage: true,
      renderAsIcon: true,
      disabledOpacity: widgetTheme.disabledOpacity,
    );

    // The icon is rendered into an iconSize square. A wide image (a logo) gets a box of its own
    // shape, or the bar's FittedBox would scale that whole square down to the item's height.
    final box = _imageBox(image, iconSize);
    final drawn = _buildImageFuture(render, iconSize, widgetTheme);
    return box == null ? drawn : SizedBox.fromSize(size: box, child: drawn);
  }

  /// The box a non-square [image] is drawn in, its longest side [longest]; null for a square one,
  /// and for one Evolve draws its own (square) artwork for.
  Size? _imageBox(VImage? image, double longest) {
    final natural = ImageUtils.logicalSize(image);
    if (natural == null || natural.width == natural.height || _isReplaced(image)) return null;
    return natural * (longest / natural.longestSide);
  }

  Widget _buildImageFuture(
    Future<Widget?> render,
    double iconSize,
    ToolItemThemeExtension widgetTheme,
  ) {
    // No key: a new colour, size or image swaps the future in place, and the icon already shown
    // stays until the new one is ready. The loading indicator is only for an item that has never
    // drawn its icon.
    return FutureBuilder<Widget?>(
      future: render,
      initialData: ImageUtils.resolvedRender(render),
      builder: (context, snapshot) {
        final widget = snapshot.data;
        if (widget != null) {
          return widget;
        }
        if (snapshot.connectionState == ConnectionState.done) {
          // Nothing could be drawn for this image; the item still keeps its footprint.
          return SizedBox(width: iconSize, height: iconSize);
        }
        return SizedBox(
          width: iconSize,
          height: iconSize,
          child: Center(
            child: SizedBox(
              width: iconSize * widgetTheme.loadingIndicatorSizeFactor,
              height: iconSize * widgetTheme.loadingIndicatorSizeFactor,
              child: CircularProgressIndicator(
                strokeWidth: widgetTheme.loadingIndicatorStrokeWidth,
              ),
            ),
          ),
        );
      },
    );
  }

  /// True when Evolve substitutes its own artwork for this image, by either route: an external pack
  /// is resolved in Java and arrives as SVG content, while the bundled set and the icon map are
  /// resolved here, by filename. The second answer is asynchronous, so [_warmReplacements] has to
  /// have run for it to be known — until then this reads false and the item draws what it always did.
  bool _isReplaced(VImage? image) {
    if (image == null) return false;
    if (image.svgContent?.isNotEmpty ?? false) return true;
    return ImageUtils.replacedByName(image.filename) ?? false;
  }

  /// Resolves the by-filename answer for every image this item can draw, so the choice made on the
  /// first hover is already informed. Rebuilds once per newly resolved name.
  void _warmReplacements() {
    for (final image in [state.image, state.hotImage, state.disabledImage]) {
      final filename = image?.filename;
      if (filename == null || filename.isEmpty) continue;
      if ((image!.svgContent?.isNotEmpty ?? false) ||
          ImageUtils.replacedByName(filename) != null) {
        continue;
      }
      ImageUtils.resolveReplacedByName(filename).then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  VImage? _getImageForState(bool enabled) {
    _warmReplacements();
    if (!enabled && state.disabledImage != null) {
      // An application names its disabled icon as a second file, which the pack often has no
      // counterpart for. Drawing it would put the application's own artwork next to siblings that
      // were replaced, so the replaced image serves both states — the dimming for disabled is
      // applied to whichever image this returns, not carried by the asset.
      final useOwn = _isReplaced(state.disabledImage) || !_isReplaced(state.image);
      return useOwn ? state.disabledImage : state.image;
    }
    if (enabled && _isHovered && state.hotImage != null) {
      // As the disabled state above: the pack rarely covers the application's second, hot filename,
      // and hover feedback is the zoom and the highlight, never a different picture.
      final useOwn = _isReplaced(state.hotImage) || !_isReplaced(state.image);
      return useOwn ? state.hotImage : state.image;
    }
    return state.image;
  }

  Widget _buildChildContent({
    required VImage? image,
    required bool enabled,
    required BoxConstraints? constraints,
    required double defaultIconSize,
    required Color iconColor,
    required ToolItemThemeExtension widgetTheme,
    required String? text,
    required TextStyle textStyle,
    bool textOnRight = false,
  }) {
    final hasImage = image != null;
    final hasText = text != null && text.isNotEmpty;
    if (hasImage && hasText) {
      if (textOnRight) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _buildImageWidget(image, enabled, constraints, defaultIconSize, iconColor, widgetTheme),
            const SizedBox(width: 4),
            Text(text, textAlign: TextAlign.center, style: textStyle),
          ],
        );
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _buildImageWidget(image, enabled, constraints, defaultIconSize, iconColor, widgetTheme),
          Text(text, textAlign: TextAlign.center, style: textStyle),
        ],
      );
    } else if (hasImage) {
      return _buildImageWidget(image, enabled, constraints, defaultIconSize, iconColor, widgetTheme);
    } else if (hasText) {
      return Padding(
        padding: widgetTheme.textPadding,
        child: Center(child: Text(text, textAlign: TextAlign.center, style: textStyle)),
      );
    } else {
      return SizedBox(width: widgetTheme.emptyButtonSize, height: widgetTheme.emptyButtonSize);
    }
  }

  Widget _buildClickableButton({
    required VoidCallback? onTap,
    required bool enabled,
    required ToolItemThemeExtension widgetTheme,
    required Widget child,
    required Color hoverBackgroundColor,
    bool hovered = false,
    BoxBorder? border,
    bool useMouseRegion = true,
  }) {
    Widget button = Material(
      color: Colors.transparent,
      child: InkWell(
        focusNode: _buttonFocus,
        onTap: enabled ? onTap : null,
        splashColor: widgetTheme.hoverColor.withOpacity(
          widgetTheme.splashOpacity,
        ),
        highlightColor: widgetTheme.hoverColor.withOpacity(
          widgetTheme.highlightOpacity,
        ),
        borderRadius: BorderRadius.circular(widgetTheme.borderRadius),
        child: Container(
          padding: widgetTheme.buttonPadding,
          decoration: BoxDecoration(
            color: hovered ? null : hoverBackgroundColor,
            gradient: hovered ? hoverGradient(widgetTheme.hoverColor) : null,
            border: border,
            borderRadius: BorderRadius.circular(widgetTheme.borderRadius),
          ),
          child: child,
        ),
      ),
    );

    if (useMouseRegion) {
      button = MouseRegion(
        onEnter: enabled ? (_) => setState(() => _isHovered = true) : null,
        onExit: enabled ? (_) => setState(() => _isHovered = false) : null,
        child: button,
      );
    }

    return button;
  }

  /// The custom tooltip card when this item gets one, the plain one-line strip otherwise.
  Widget _withTooltip(
    BuildContext context, {
    required ToolItemThemeExtension widgetTheme,
    required String message,
    required Widget child,
  }) =>
      EvolveToolTip.maybeWrap(
        context,
        item: state,
        message: message,
        leading: _itemArtwork(widgetTheme),
        child: child,
      ) ??
      Tooltip(
        message: stripAccelerators(message),
        preferBelow: widgetTheme.tooltipPreferBelow,
        verticalOffset: widgetTheme.tooltipVerticalOffset,
        margin: widgetTheme.tooltipMargin,
        waitDuration: widgetTheme.tooltipWaitDuration,
        child: child,
      );

  /// The item's own icon, so a card can lead with it. Null for an item that has no image, which
  /// then gets a text-only card.
  Widget? _itemArtwork(ToolItemThemeExtension widgetTheme) {
    final enabled = state.enabled ?? false;
    final image = _getImageForState(enabled);
    if (image == null) return null;
    return _buildImage(
      image, enabled, null, widgetTheme.iconSize, widgetTheme.enabledColor, widgetTheme);
  }

  Widget _buildToolbarButton({
    required BuildContext context,
    required ToolItemThemeExtension widgetTheme,
    required bool enabled,
    required Widget child,
    VoidCallback? onTap,
    Color? backgroundColor,
    BoxConstraints? constraints,
    String? tooltip,
    bool isDropdown = false,
    bool selected = false,
  }) {
    final textColor = getForegroundColor(
      foreground: state.foreground ?? ParentForegroundScope.of(context),
      defaultColor: enabled
          ? widgetTheme.enabledColor
          : widgetTheme.disabledColor,
      context: context,
      minContrast: widgetTheme.minTextContrast,
    );

    final toolbarTheme = Theme.of(context).extension<ToolBarThemeExtension>();
    final defaultBackgroundColor =
        toolbarTheme?.toolbarBackgroundColor ?? Colors.white;
    final bgColor = getBackgroundColor(
      background: ToolbarAreaMarker.controlBackground(context, state.background),
      defaultColor: backgroundColor ?? Colors.transparent,
      context: context,
    );

    // What the item builds depends on the width it is offered only through these two: the width
    // itself caps the item through the constraints it arrives in (and its padding caps the content
    // inside it), so a toolbar laid out at a new width lays its items out again without building them.
    (bool, double) widthShape(double availableWidth) {
      final hasFiniteW = availableWidth.isFinite && availableWidth > 0;
      const minArrow = 10.0;
      final arrowSize = isDropdown && hasFiniteW
          ? math.max(minArrow, math.min(widgetTheme.dropdownArrowSize, availableWidth * 0.28))
          : widgetTheme.dropdownArrowSize;
      return (hasFiniteW, arrowSize);
    }

    Widget buildHoverable((bool, double) shape) {
      final (hasFiniteW, arrowSize) = shape;

      Widget adaptChild(Widget baseChild) {
        if (!hasFiniteW) return baseChild;
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: baseChild,
        );
      }

      if (isDropdown) {
      // A drop-down item's two halves, each a target of its own for a test.
      Widget mainContentButton = tagSemantics(state, Material(
        color: Colors.transparent,
        child: InkWell(
          focusNode: _buttonFocus,
          onTap: enabled
              ? () {
                  setState(() => _isHovered = false);
                  if (onTap != null) {
                    onTap();
                  } else {
                    onPressed();
                  }
                }
              : null,
          splashColor: widgetTheme.hoverColor.withOpacity(
            widgetTheme.splashOpacity,
          ),
          highlightColor: widgetTheme.hoverColor.withOpacity(
            widgetTheme.highlightOpacity,
          ),
          borderRadius: BorderRadius.circular(widgetTheme.borderRadius),
          child: adaptChild(child),
        ),
      ), id: 'ToolItemButton/${state.id}');

      Widget dropdownArrow = tagSemantics(state, Material(
        color: Colors.transparent,
        child: InkWell(
          focusNode: _arrowFocus,
          onTap: enabled
              ? () {
                  setState(() => _isHovered = false);
                  openMenu();
                }
              : null,
          splashColor: widgetTheme.hoverColor.withOpacity(
            widgetTheme.splashOpacity,
          ),
          highlightColor: widgetTheme.hoverColor.withOpacity(
            widgetTheme.highlightOpacity,
          ),
          borderRadius: BorderRadius.circular(widgetTheme.borderRadius),
          child: MouseRegion(
            cursor: enabled
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            child: Icon(
              Icons.arrow_drop_down,
              size: arrowSize,
              color: textColor,
            ),
          ),
        ),
      ), id: 'ToolItemArrow/${state.id}');

      Widget separator = Container(
        width: widgetTheme.separatorBarWidth,
        margin: widgetTheme.separatorBarMargin,
        color: _isHovered && enabled
            ? textColor.withOpacity(widgetTheme.separatorOpacity)
            : Colors.transparent,
      );

      return MouseRegion(
        onEnter: enabled ? (_) => setState(() => _isHovered = true) : null,
        onExit: enabled ? (_) => setState(() => _isHovered = false) : null,
        child: Container(
          padding: widgetTheme.buttonPadding,
          decoration: BoxDecoration(
            gradient: enabled && _isHovered ? hoverGradient(widgetTheme.hoverColor) : null,
            borderRadius: BorderRadius.circular(widgetTheme.borderRadius),
          ),
          // The separator has no height of its own: sized to the item's content, not to whatever
          // height the item is offered.
          child: openMenuOnDown(
            enabled: enabled,
            openMenu: openMenu,
            child: IntrinsicHeight(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [Flexible(child: mainContentButton), separator, dropdownArrow],
              ),
            ),
          ),
        ),
      );
    } else {
      final isHovered = enabled && _isHovered;
      final effectiveBackgroundColor = isHovered
          ? widgetTheme.hoverColor
          : (selected ? widgetTheme.selectedBackgroundColor : Colors.transparent);
      final selectedBorder = selected
          ? Border.all(color: widgetTheme.selectedBorderColor, width: 1.0)
          : null;

      return _buildClickableButton(
        onTap: enabled
            ? () {
                setState(() => _isHovered = false);
                if (onTap != null) {
                  onTap();
                } else {
                  onPressed();
                }
              }
            : null,
        enabled: enabled,
        widgetTheme: widgetTheme,
        hoverBackgroundColor: effectiveBackgroundColor,
        hovered: isHovered,
        border: selectedBorder,
        child: adaptChild(child),
      );
    }
    }

    final generation = ++_builds;
    Widget hoverableContent = TimedLayoutBuilder(
      builder: (_, incoming) {
        final shape = widthShape(incoming.maxWidth);
        // The same widget as the last layout of this build is not built again.
        if (generation == _hoverableBuild && shape == _hoverableShape) return _hoverable!;
        _hoverableBuild = generation;
        _hoverableShape = shape;
        return _hoverable = buildHoverable(shape);
      },
    );

    hoverableContent = _withTooltip(
      context,
      widgetTheme: widgetTheme,
      message: tooltip ?? state.toolTipText ?? '',
      child: hoverableContent,
    );

    return Container(
      constraints: constraints,
      color: bgColor,
      child: hoverableContent,
    );
  }

  @override
  Widget build(BuildContext context) {
    final widgetTheme = Theme.of(context).extension<ToolItemThemeExtension>()!;
    final textOnRight = ToolBarConfig.of(context)?.textOnRight ?? true;
    var text = state.text == null ? null : stripAccelerators(state.text!);
    var enabled = state.enabled ?? false;
    var bits = SWT.PUSH | SWT.CHECK | SWT.RADIO | SWT.SEPARATOR | SWT.DROP_DOWN;

    BoxConstraints? constraints;
    if ((state.style & SWT.SEPARATOR) != 0 &&
        state.width != null &&
        state.width! > 0) {
      constraints = BoxConstraints(
        minWidth: state.width!.toDouble(),
        maxWidth: state.width!.toDouble(),
      );
    }

    final textColor = getForegroundColor(
      // A ToolItem with no colour of its own takes the ToolBar's.
      foreground: state.foreground ?? ParentForegroundScope.of(context),
      defaultColor: enabled
          ? widgetTheme.enabledColor
          : widgetTheme.disabledColor,
      context: context,
      minContrast: widgetTheme.minTextContrast,
    );

    final textStyle = getTextStyle(
      context: context,
      // VToolItem carries no font: the item letters in the ToolBar's.
      font: ParentForegroundScope.fontOf(context),
      textColor: textColor,
      baseTextStyle: widgetTheme.fontStyle,
    );

    // Java measures the item from `image` alone, so the hot or disabled image is drawn at that size,
    // and at most at the main toolbar's icon size in that bar (Sizes.MAIN_TOOLBAR_ICON_SIZE).
    final imageSize = _imageSize(state.image) ?? _imageSize(_getImageForState(enabled));
    final iconSize = imageSize == null
        ? widgetTheme.defaultIconSize
        : MainToolbarScope.of(context)
            ? math.min(imageSize, mainToolbarIconSize)
            : imageSize;
    final effectiveDefaultIconSize =
        constraints != null ? _calculateIconSize(constraints, iconSize, state.image) : iconSize;

    return tagSemantics(state, leaveEnterToTheShell(Container(
      constraints: constraints,
      child: switch (state.style & bits) {
        SWT.CHECK => () {
          final image = _getImageForState(enabled);
          final isChecked = state.selection ?? false;

          final Widget child;
          if (image != null) {
            child = _buildChildContent(
              image: image,
              enabled: enabled,
              constraints: constraints,
              defaultIconSize: effectiveDefaultIconSize,
              iconColor: textColor,
              widgetTheme: widgetTheme,
              text: text,
              textStyle: textStyle,
              textOnRight: textOnRight,
            );
          } else {
            final glyph = _applyHoverZoom(
              Icon(
                isChecked ? Icons.check_box : Icons.check_box_outline_blank,
                size: widgetTheme.iconSize,
                color: textColor,
              ),
              enabled,
            );
            child = (text != null && text.isNotEmpty)
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      glyph,
                      const SizedBox(width: 4),
                      Text(text, textAlign: TextAlign.center, style: textStyle),
                    ],
                  )
                : glyph;
          }

          final toolbarTheme = Theme.of(
            context,
          ).extension<ToolBarThemeExtension>();
          // Painted opaque so the unchecked/unhovered state still shows a surface under the
          // checkbox -- but that surface has to be the one the enclosing bar actually resolved
          // to (e.g. a CTabFolder topRight's tab color), which is exactly what the bar published
          // via ParentBackgroundScope; falling back to the theme default reads as a patch cut
          // out of the bar whenever that differs from it.
          final defaultBackgroundColor = ParentBackgroundScope.backgroundOf(context) ??
              toolbarTheme?.compositeBackgroundColor ??
              Colors.white;

          return _buildToolbarButton(
            context: context,
            widgetTheme: widgetTheme,
            enabled: enabled,
            backgroundColor: defaultBackgroundColor,
            constraints: constraints,
            selected: isChecked,
            onTap: () {
              setState(() {
                state.selection = !isChecked;
                _isHovered = false;
              });
              onPressed();
            },
            child: child,
          );
        }(),
        SWT.RADIO => () {
          final image = _getImageForState(enabled);
          final isSelected = state.selection ?? false;

          final Widget child;
          if (image != null) {
            child = _buildChildContent(
              image: image,
              enabled: enabled,
              constraints: constraints,
              defaultIconSize: effectiveDefaultIconSize,
              iconColor: textColor,
              widgetTheme: widgetTheme,
              text: text,
              textStyle: textStyle,
              textOnRight: textOnRight,
            );
          } else {
            final glyph = _applyHoverZoom(
              Icon(
                isSelected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                size: widgetTheme.iconSize,
                color: textColor,
              ),
              enabled,
            );
            child = (text != null && text.isNotEmpty)
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      glyph,
                      const SizedBox(width: 4),
                      Text(text, textAlign: TextAlign.center, style: textStyle),
                    ],
                  )
                : glyph;
          }

          return _buildToolbarButton(
            context: context,
            widgetTheme: widgetTheme,
            enabled: enabled,
            constraints: constraints,
            selected: isSelected,
            onTap: () {
              // In a radio group Java's sendSelection ends with the item selected, and the wire
              // never resends a value Java already sent, so a local flip to false would stay.
              // Under NO_RADIO_GROUP Java leaves the selection as it is.
              final toolBar = context.findAncestorStateOfType<ToolBarImpl>();
              final grouped =
                  toolBar == null || !hasStyle(toolBar.state.style, SWT.NO_RADIO_GROUP);
              setState(() {
                if (grouped) state.selection = true;
                _isHovered = false;
              });
              onPressed();
            },
            child: child,
          );
        }(),
        SWT.DROP_DOWN => () {
          final image = _getImageForState(enabled);
          return _buildToolbarButton(
            context: context,
            widgetTheme: widgetTheme,
            enabled: enabled,
            tooltip: state.toolTipText ?? text ?? '',
            constraints: constraints,
            child: _buildChildContent(
              image: image,
              enabled: enabled,
              constraints: constraints,
              defaultIconSize: effectiveDefaultIconSize,
              iconColor: textColor,
              widgetTheme: widgetTheme,
              text: text,
              textStyle: textStyle,
              textOnRight: textOnRight,
            ),
            isDropdown: true,
          );
        }(),
        SWT.PUSH => () {
          final image = _getImageForState(enabled);
          return _buildToolbarButton(
            context: context,
            widgetTheme: widgetTheme,
            enabled: enabled,
            tooltip: state.toolTipText ?? text ?? '',
            constraints: constraints,
            child: _buildChildContent(
              image: image,
              enabled: enabled,
              constraints: constraints,
              defaultIconSize: effectiveDefaultIconSize,
              iconColor: textColor,
              widgetTheme: widgetTheme,
              text: text,
              textStyle: textStyle,
              textOnRight: textOnRight,
            ),
          );
        }(),
        SWT.SEPARATOR when state.control != null =>
          mapWidgetFromValue(state.control!),
        SWT.SEPARATOR when (state.image != null || (state.text?.isNotEmpty == true)) => () {
          final image = _getImageForState(enabled);
          return _buildToolbarButton(
            context: context,
            widgetTheme: widgetTheme,
            enabled: enabled,
            tooltip: state.toolTipText ?? text ?? '',
            constraints: constraints,
            child: _buildChildContent(
              image: image,
              enabled: enabled,
              constraints: constraints,
              defaultIconSize: effectiveDefaultIconSize,
              iconColor: textColor,
              widgetTheme: widgetTheme,
              text: text,
              textStyle: textStyle,
              textOnRight: textOnRight,
            ),
          );
        }(),
        SWT.SEPARATOR => () {
          return VerticalDivider(
            width: widgetTheme.separatorWidth,
            thickness: widgetTheme.separatorThickness,
            indent: widgetTheme.separatorIndent,
            endIndent: widgetTheme.separatorIndent,
            color: widgetTheme.separatorColor,
          );
        }(),
        _ => () {
          final image = _getImageForState(enabled);
          return _buildToolbarButton(
            context: context,
            widgetTheme: widgetTheme,
            enabled: enabled,
            tooltip: state.toolTipText ?? text ?? '',
            constraints: constraints,
            child: _buildChildContent(
              image: image,
              enabled: enabled,
              constraints: constraints,
              defaultIconSize: effectiveDefaultIconSize,
              iconColor: textColor,
              widgetTheme: widgetTheme,
              text: text,
              textStyle: textStyle,
              textOnRight: textOnRight,
            ),
          );
        }(),
      },
    )));
  }

  void onPressed() {
    EvolveNotification.maybeRaiseFor(context, state);
    widget.sendSelectionSelection(state, null);
  }

  void openMenu() {
    EvolveNotification.maybeRaiseFor(context, state);
    widget.sendSelectionOpenMenu(state, toolItemGeometryEvent(context));
  }
}

/// Grows [child] around its centre while [zoomed]. A grown icon reaches past its item, and every
/// control up to the Shell is clipped to its own bounds, as in SWT, so for as long as it is grown it
/// is drawn in the [Overlay] instead, over the spot it occupies at rest, clipped only to the scroll
/// viewports around it. That spot keeps the rest size meanwhile.
/// A hovered item's highlight: the theme's hover colour, solid at its centre, fading out completely by
/// its edges into whatever background the toolbar shows behind it, so the item draws no outline.
Gradient hoverGradient(Color hover) => RadialGradient(
      radius: 0.5,
      colors: [hover, hover, hover.withValues(alpha: hover.a * 0.5), hover.withValues(alpha: 0)],
      stops: const [0.0, 0.2, 0.6, 1.0],
      transform: const _StretchToBounds(),
    );

/// Stretches a radial gradient from a circle into the ellipse of its bounds, so a wide item fades
/// out at its sides as a square one does.
class _StretchToBounds extends GradientTransform {
  const _StretchToBounds();

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    final c = bounds.center;
    final side = bounds.shortestSide;
    if (side <= 0) return Matrix4.identity();
    return Matrix4.translationValues(c.dx, c.dy, 0)
        .multiplied(Matrix4.diagonal3Values(bounds.width / side, bounds.height / side, 1))
        .multiplied(Matrix4.translationValues(-c.dx, -c.dy, 0));
  }
}

class _HoverZoom extends StatefulWidget {
  const _HoverZoom({
    required this.zoomed,
    required this.scale,
    required this.duration,
    required this.child,
  });

  final bool zoomed;
  final double scale;
  final Duration duration;
  final Widget child;

  @override
  State<_HoverZoom> createState() => _HoverZoomState();
}

class _HoverZoomState extends State<_HoverZoom> with SingleTickerProviderStateMixin {
  final _portal = OverlayPortalController();
  final _restKey = GlobalKey();
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: widget.duration)..addStatusListener(_onStatus);

  /// The size [widget.child] had at rest, held while the child is drawn in the overlay.
  Size? _restSize;

  @override
  void initState() {
    super.initState();
    if (widget.zoomed) _syncAfterFrame();
  }

  @override
  void didUpdateWidget(_HoverZoom oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.duration = widget.duration;
    if (widget.zoomed != oldWidget.zoomed) _syncAfterFrame();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// The overlay is shown outside the build that changed [widget.zoomed], once the rest size of the
  /// child has been laid out.
  void _syncAfterFrame() => WidgetsBinding.instance.addPostFrameCallback((_) => _sync());

  void _sync() {
    if (!mounted) return;
    if (!widget.zoomed) {
      _controller.reverse();
      return;
    }
    if (!_portal.isShowing) {
      final size = _restKey.currentContext?.size;
      if (size == null) return;
      setState(() => _restSize = size);
      _portal.show();
    }
    _controller.forward();
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.dismissed || !mounted || !_portal.isShowing) return;
    setState(() => _restSize = null);
    _portal.hide();
  }

  @override
  Widget build(BuildContext context) {
    final scale = _controller
        .drive(CurveTween(curve: Curves.easeOut))
        .drive(Tween(begin: 1.0, end: widget.scale));
    final restSize = _restSize;
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portal,
      overlayChildBuilder: (_, info) {
        Widget grown = IgnorePointer(
          child: SizedBox.fromSize(
            size: info.childSize,
            child: ScaleTransition(scale: scale, child: widget.child),
          ),
        );
        final rest = context.findRenderObject();
        final viewport =
            rest is RenderBox && rest.hasSize ? visibleViewportRect(context, rest) : null;        if (viewport != null) {
          grown = ClipRect(clipper: FixedRectClipper(viewport), child: grown);
        }
        return Align(
          alignment: Alignment.topLeft,
          child: Transform(transform: info.childPaintTransform, child: grown),
        );
      },
      child: restSize == null
          ? KeyedSubtree(key: _restKey, child: widget.child)
          : SizedBox.fromSize(size: restSize),
    );
  }
}
