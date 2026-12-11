import 'package:flutter/material.dart';
import '../theme/theme_settings/ctabitem_theme_settings.dart';
import 'package:flutter/material.dart' as material;
import 'package:flutter/widgets.dart';
import '../gen/ctabitem.dart';
import '../gen/widget.dart';
import '../gen/image.dart';
import '../impl/item_evolve.dart';
import './utils/image_utils.dart';
import 'widget_config.dart';
import 'utils/mnemonic_text.dart';
import 'utils/text_utils.dart';
import '../theme/theme_extensions/ctabitem_theme_extension.dart';
import '../theme/theme_extensions/ctabfolder_theme_extension.dart';
import 'utils/widget_utils.dart';
import 'ctabfolder_evolve.dart';
import 'ctab_tab_compression.dart';

class CTabItemImpl<T extends CTabItemSwt, V extends VCTabItem>
    extends ItemImpl<T, V> {
  /// True when Evolve draws its own icon for [image]: an external pack's arrives from Java as SVG
  /// content, and the bundled set and the icon map are resolved here by filename. That second answer
  /// is asynchronous, so the first build may read false and draw at the image's size; the tab
  /// rebuilds once the name is resolved.
  bool _isReplaced(VImage image) {
    if (image.svgContent?.isNotEmpty ?? false) return true;
    final filename = image.filename;
    if (filename == null || filename.isEmpty) return false;
    final known = ImageUtils.replacedByName(filename);
    if (known != null) return known;
    ImageUtils.resolveReplacedByName(filename).then((replaced) {
      if (replaced && mounted) setState(() {});
    });
    return false;
  }

  Widget? _buildImageWidget(
    BuildContext context,
    CTabItemThemeExtension itemTheme,
    CTabFolderThemeExtension folderTheme,
    VImage? image,
    Color? iconColor,
    bool enabled,
  ) {
    if (image == null) return null;
    final iconSize = ctabIconSize(image, folderTheme.tabIconSize, replaced: _isReplaced(image));
    final render = ImageUtils.buildVImageAsync(
      image,
      size: iconSize,
      color: iconColor,
      enabled: enabled,
      useBinaryImage: true,
      renderAsIcon: true,
    );
    // No key: a new colour, size or image swaps the future in place, and the icon already shown
    // stays until the new one is ready instead of the tab blinking empty.
    return FutureBuilder<Widget?>(
      future: render,
      initialData: ImageUtils.resolvedRender(render),
      builder: (context, snapshot) {
        final widget = snapshot.data;
        if (widget != null) return widget;
        if (snapshot.connectionState == ConnectionState.done) {
          return const SizedBox.shrink();
        }
        return SizedBox(width: iconSize, height: iconSize);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final itemTheme = Theme.of(context).extension<CTabItemThemeExtension>()!;
    final folderTheme = Theme.of(
      context,
    ).extension<CTabFolderThemeExtension>()!;
    return buildTabItemContent(context, itemTheme, folderTheme);
  }

  Widget buildTabItemContent(
    BuildContext context,
    CTabItemThemeExtension itemTheme,
    CTabFolderThemeExtension folderTheme,
  ) {
    final tabItemContext = TabItemContext.of(context);
    final isSelected = tabItemContext?.isSelected ?? false;
    final isEnabled = tabItemContext?.isEnabled ?? true;
    final isActive = tabItemContext?.isActive ?? false;
    final isDimmed = tabItemContext?.isDimmed ?? false;
    final compressTo = tabItemContext?.compressMinimumCharacters;
    final themeTextColor = getCTabItemTextColor(
      itemTheme,
      selected: isSelected,
      enabled: isEnabled,
      active: isActive,
      dimmed: isDimmed,
    );
    // SWT draws a selected tab in selectionForeground only -- the folder's foreground was chosen
    // against the folder's background, and the selected tab does not sit on it. An unselected
    // tab takes its own colour, else the folder's.
    final textColor = getForegroundColor(
      foreground: isSelected
          ? state.selectionForeground ?? ParentForegroundScope.selectionForegroundOf(context)
          : state.foreground ?? ParentForegroundScope.of(context),
      defaultColor: themeTextColor,
      context: context,
      minContrast: itemTheme.minTextContrast,
    );
    final baseStyle = isSelected
        ? folderTheme.tabSelectedTextStyle
        : folderTheme.tabTextStyle;
    final textStyle = getCTabItemTextStyle(
      itemTheme,
      getTextStyle(
        context: context,
        font: state.font ?? ParentForegroundScope.fontOf(context),
        textColor: textColor,
        baseTextStyle: baseStyle ?? itemTheme.tabItemTextStyle,
      ),
      active: isActive,
    );
    // Every tab is laid out as wide as its label is in the style the selected tab of the active
    // folder takes, so neither focus nor selection changes a tab's width, as in SWT.
    final layoutStyle = getCTabItemTextStyle(itemTheme, textStyle, active: true);
    final imageWidget = _buildImageWidget(
      context,
      itemTheme,
      folderTheme,
      state.image,
      preserveIconColors ? null : textColor,
      isEnabled,
    );

    return Padding(
      padding: EdgeInsets.only(right: itemTheme.tabItemHorizontalPadding),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (imageWidget != null)
            Padding(
              padding: EdgeInsets.only(
                bottom: itemTheme.tabItemVerticalPadding,
                right: itemTheme.tabItemImageTextSpacing,
              ),
              child: imageWidget,
            ),
          if (compressTo == null)
            Padding(
              padding: EdgeInsets.only(bottom: itemTheme.tabItemVerticalPadding),
              child: TabLabel(state.text ?? '', style: textStyle, layoutStyle: layoutStyle),
            )
          else
            Flexible(
              child: Padding(
                padding: EdgeInsets.only(bottom: itemTheme.tabItemVerticalPadding),
                child: ShrinkableTabLabel(state.text ?? '',
                    style: textStyle, layoutStyle: layoutStyle, minimumCharacters: compressTo),
              ),
            ),
        ],
      ),
    );
  }

  void onCloseRequest() {}

  void onTabSelected() {}
}
