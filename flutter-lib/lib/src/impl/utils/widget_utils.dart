import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../gen/rectangle.dart';
import '../../gen/swt.dart';
import '../../gen/color.dart';
import '../../gen/font.dart';
import '../../gen/image.dart';
import '../../gen/item.dart';
import '../../gen/widget.dart';
import '../../impl/color_utils.dart';
import '../../impl/widget_config.dart';
import '../gcdrawer_evolve.dart' show UnpaintedGrounds;
import 'font_utils.dart';

/// Runs [callback] once the next frame has been laid out, scheduling that frame if none is pending.
void afterNextFrame(VoidCallback callback) {
  WidgetsBinding.instance.addPostFrameCallback((_) => callback());
  WidgetsBinding.instance.scheduleFrame();
}

/// Checks if a style flag is set in the given style value
bool hasStyle(int style, int flag) {
  return (style & flag) != 0;
}

/// The BorderSide a bordered, focus-aware Control's outline uses, normal or focused. Shared so
/// unrelated widget types (a Text field's own Material decoration, a Composite drawing SWT.BORDER
/// itself) that each want this same "swap color/width when focused" behavior stay in sync without
/// one borrowing the other's theme -- each caller supplies its own theme's values.
BorderSide focusAwareBorderSide({
  required bool focused,
  required Color color,
  required double width,
  required Color focusedColor,
  double? focusedWidth,
}) {
  return focused
      ? BorderSide(color: focusedColor, width: focusedWidth ?? width)
      : BorderSide(color: color, width: width);
}

/// Checks if a VRectangle has valid bounds (non-null and positive dimensions)
bool hasBounds(VRectangle? bounds) {
  return bounds != null && bounds.width > 0 && bounds.height > 0;
}

/// Converts VRectangle bounds to BoxConstraints with exact dimensions
BoxConstraints? getConstraintsFromBounds(VRectangle? bounds) {
  if (hasBounds(bounds)) {
    return BoxConstraints(
      minWidth: bounds!.width.toDouble(),
      maxWidth: bounds.width.toDouble(),
      minHeight: bounds.height.toDouble(),
      maxHeight: bounds.height.toDouble(),
    );
  }
  return null;
}

/// The alignment a style draws with. A style that carries several alignment bits is read LEFT
/// first, then CENTER, then RIGHT, which is what getAlignment() answers for it in Java.
TextAlign getTextAlignFromStyle(int style, TextAlign defaultAlign) {
  if (hasStyle(style, SWT.LEFT)) {
    return TextAlign.left;
  } else if (hasStyle(style, SWT.CENTER)) {
    return TextAlign.center;
  } else if (hasStyle(style, SWT.RIGHT)) {
    return TextAlign.right;
  }
  return defaultAlign;
}

/// Whether the application's own backgrounds are painted: `use_swt_colors`, or a [SwtColorScope].
bool appPaintsColors(BuildContext? context) =>
    (getConfigFlags().use_swt_colors ?? false) ||
    (context != null && SwtColorScope.isActive(context));

/// Whether the [background] the application gave a control is painted, by the rule of
/// [appPaintsColors].
bool paintsAppBackground(BuildContext? context, VColor? background) =>
    background != null &&
    appPaintsColors(context) &&
    !(context != null && SwtColorScope.leavesToTheme(context, background));

/// Gets background color with SWT color support
Color? getBackgroundColor({
  required VColor? background,
  required Color? defaultColor,
  BuildContext? context,
}) {
  if (paintsAppBackground(context, background)) {
    final color = colorFromVColor(background!, defaultColor: defaultColor);
    return (context == null ? null : SwtColorScope.drawnFor(context, color)) ?? color;
  }

  return defaultColor;
}

/// The background an item set for one cell (`TableItem.setBackground(int, Color)`), or null. It is
/// data the application shows, like a colour swatch, so it is painted whatever `use_swt_colors` says.
/// A [selected] item shows its selection highlight there instead.
Color? cellDataBackground(VColor? background, {required bool selected}) =>
    background == null || selected ? null : groundFromVColor(background);

/// The text colour of a cell whose item set it [cell] as background, on a row painted [ground]:
/// [foreground] or [defaultColor], legible on the cell's colour unless the application owns its
/// colours and that one is painted as it gave it.
Color cellTextColor(BuildContext context,
    {required VColor? foreground,
    required Color defaultColor,
    required VColor? cell,
    required bool selected,
    required Color ground,
    required double minContrast}) {
  final cellBackground = cellDataBackground(cell, selected: selected);
  final on = cellBackground == null ? ground : Color.alphaBlend(cellBackground, ground);
  final text = getForegroundColor(
      context: context,
      foreground: foreground,
      defaultColor: defaultColor,
      minContrast: minContrast,
      background: on);
  if (cellBackground == null ||
      (appPaintsColors(context) && cellBackground == colorFromVColor(cell))) {
    return text;
  }
  return legibleOn(text, on, minRatio: minContrast);
}

/// What an item set for one column (`TreeItem.setForeground(int, Color)` and the like), or null
/// when it set nothing there and the item's own value applies.
T? cellValue<T>(List<T?>? cells, int column) =>
    cells != null && column >= 0 && column < cells.length ? cells[column] : null;

/// The WCAG 2 contrast ratio between two opaque colours, from 1 to 21.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// The default minimum contrast for application text on the theme's ground: WCAG AA for body text.
const double kMinTextContrast = 4.5;

/// The minimum contrast of a control's boundary (a text field's border, a check box's outline) on
/// its ground: WCAG's 3:1 for user interface components.
const double kMinBoundaryContrast = 3.0;

/// [color] when it reads on [ground] at [minRatio], else the same hue and saturation at the
/// lightness nearest to it that does, on the side of the ground with more room. A colour on the
/// wrong side is mirrored first, so black on a dark ground turns white, not grey.
///
/// With [chosenOn], the ground the application picked [color] for, [color] is only made as legible
/// on [ground] as it is on that one, and is not mirrored for it: a pale colour the application drew
/// on white stays pale.
///
/// Remembered: an owner-drawn row asks it about every string it draws, with the same few colours
/// on every paint, and each answer takes several luminances.
Color legibleOn(Color color, Color ground, {required double minRatio, Color? chosenOn}) {
  final key = (color, ground, minRatio, chosenOn);
  final known = _legible[key];
  if (known != null) return known;
  if (_legible.length >= 512) _legible.clear();
  return _legible[key] = _legibleOn(color, ground, minRatio: minRatio, chosenOn: chosenOn);
}

final Map<(Color, Color, double, Color?), Color> _legible = {};

Color _legibleOn(Color color, Color ground, {required double minRatio, Color? chosenOn}) {
  final pickedPale = chosenOn != null && contrastRatio(color, chosenOn) < minRatio;
  if (pickedPale) minRatio = contrastRatio(color, chosenOn);
  if (contrastRatio(color, ground) >= minRatio) return color;
  final hsl = HSLColor.fromColor(color);
  final lighten = contrastRatio(Colors.white, ground) >= contrastRatio(Colors.black, ground);
  final extreme = lighten ? 1.0 : 0.0;
  Color at(double lightness) => hsl.withLightness(lightness).toColor();

  final mirrored = 1 - hsl.lightness;
  final start = pickedPale
      ? hsl.lightness
      : lighten
          ? math.max(hsl.lightness, mirrored)
          : math.min(hsl.lightness, mirrored);
  if (contrastRatio(at(start), ground) >= minRatio) return at(start);
  if (contrastRatio(at(extreme), ground) < minRatio) return at(extreme);
  return at(_bisectLightness(hsl,
      holds: extreme, fails: start, test: (c) => contrastRatio(c, ground) >= minRatio));
}

/// [color] when it reads on [ground] at [minRatio], else [color] moved away from the ground just far
/// enough to: a boundary keeps the theme's shade rather than turning into text.
Color boundaryOn(Color color, Color ground, {double minRatio = kMinBoundaryContrast}) {
  if (contrastRatio(color, ground) >= minRatio) return color;
  final hsl = HSLColor.fromColor(color);
  final lighten = contrastRatio(Colors.white, ground) >= contrastRatio(Colors.black, ground);
  final extreme = lighten ? 1.0 : 0.0;
  if (contrastRatio(hsl.withLightness(extreme).toColor(), ground) < minRatio) {
    return hsl.withLightness(extreme).toColor();
  }
  return hsl
      .withLightness(_bisectLightness(hsl,
          holds: extreme, fails: hsl.lightness, test: (c) => contrastRatio(c, ground) >= minRatio))
      .toColor();
}

// CIE 1976: below this luminance L* is linear in it.
const double _cieEpsilon = 216 / 24389;
const double _cieKappa = 24389 / 27;

/// The CIE 1976 L* of [color], from 0 (black) to 100 (white).
double lstar(Color color) => _lstarOf(color.computeLuminance());

double _lstarOf(double y) => y > _cieEpsilon ? 116 * math.pow(y, 1 / 3) - 16 : _cieKappa * y;

/// The L* whose contrast ratio with [text] is [ratio], on its [darker] side or its lighter one.
double lstarAtContrast(Color text, double ratio, {required bool darker}) {
  final y = text.computeLuminance() + 0.05;
  return _lstarOf(((darker ? y / ratio : y * ratio) - 0.05).clamp(0.0, 1.0));
}

/// The spread between the strongest and the weakest channel of [color]: 0 for a grey.
double chroma(Color color) =>
    math.max(color.r, math.max(color.g, color.b)) - math.min(color.r, math.min(color.g, color.b));

/// [color]'s hue and saturation at the HSL lightness whose L* is [target].
Color withLstar(Color color, double target) {
  final hsl = HSLColor.fromColor(color);
  return hsl
      .withLightness(_bisectLightness(hsl, holds: 1, fails: 0, test: (c) => lstar(c) >= target))
      .toColor();
}

/// The opaque color [t] of the way from [a] to [b] in OKLab, clamped to sRGB.
Color mixOklab(Color a, Color b, double t) {
  double mix(double x, double y) => x + (y - x) * t;
  final (la, aa, ba) = _toOklab(a);
  final (lb, ab, bb) = _toOklab(b);
  return _fromOklab(mix(la, lb), mix(aa, ab), mix(ba, bb));
}

(double, double, double) _toOklab(Color color) {
  double linear(double c) =>
      c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  double root(double v) => math.pow(v, 1 / 3).toDouble();
  final r = linear(color.r), g = linear(color.g), b = linear(color.b);
  final l = root(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  final m = root(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  final s = root(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  return (
    0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
    1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
    0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
  );
}

Color _fromOklab(double lightness, double a, double b) {
  double encode(double c) =>
      (c <= 0.0031308 ? 12.92 * c : 1.055 * math.pow(c, 1 / 2.4) - 0.055).clamp(0.0, 1.0);
  final l = math.pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3);
  final m = math.pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3);
  final s = math.pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3);
  return Color.from(
    alpha: 1,
    red: encode(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
    green: encode(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
    blue: encode(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s),
  );
}

/// The lightness between [holds], where [test] passes, and [fails], where it does not, closest to
/// where it stops passing.
double _bisectLightness(HSLColor hsl,
    {required double holds, required double fails, required bool Function(Color) test}) {
  for (var i = 0; i < 16; i++) {
    final mid = (holds + fails) / 2;
    if (test(hsl.withLightness(mid).toColor())) {
      holds = mid;
    } else {
      fails = mid;
    }
  }
  return holds;
}

/// The text colour: [foreground] when the control [context] builds for honours the application's
/// (see `useSwtFontColors`), else [defaultColor].
///
/// The application picked its colour against its own ground, so on the theme's -- [background],
/// what is painted behind the text, else the theme's surface -- it is kept legible at the widget
/// theme's [minContrast] ([legibleOn]). Where the application's backgrounds are painted too
/// (use_swt_colors, a [SwtColorScope]) the pair is its own choice and the colour is drawn as given,
/// unless [ground], the control's own background, is one that is left unpainted
/// ([paintsAppBackground]): the text then sits on the theme's ground and is kept legible there.
Color getForegroundColor({
  required BuildContext context,
  required VColor? foreground,
  required Color defaultColor,
  required double minContrast,
  Color? background,
  VColor? ground,
}) {
  final useSwtForeground =
      useSwtFontColors(SwtControlScope.nameOf(context)) || SwtColorScope.isActive(context);

  if (useSwtForeground && foreground != null) {
    final color = colorFromVColor(foreground, defaultColor: defaultColor);
    if (appPaintsColors(context) && (ground == null || paintsAppBackground(context, ground))) {
      return color;
    }
    return legibleOn(color, background ?? Theme.of(context).colorScheme.surface,
        minRatio: minContrast);
  }

  return defaultColor;
}

/// The style a widget's text draws with. With `use_swt_fonts` off the theme keeps its family and size and
/// [font] adds only weight and slant; the `*Sizes` classes `tool/measure.dart` emits follow the same rule.
TextStyle getTextStyle({
  required BuildContext context,
  required VFont? font,
  required Color textColor,
  TextStyle? baseTextStyle,
}) {
  final useSwtFonts = getConfigFlags().use_swt_fonts ?? false;

  if (useSwtFonts && font != null) {
    return FontUtils.textStyleFromVFont(font, context, color: textColor, inherit: false);
  }

  TextStyle result =
      baseTextStyle?.copyWith(color: textColor) ?? TextStyle(color: textColor);
  if (font != null &&
      font.fontData != null &&
      font.fontData!.isNotEmpty &&
      (font.fontData!.first.style) != 0) {
    final (fontWeight, fontStyle) = FontUtils.convertSwtFontStyle(
      font.fontData!.first.style,
    );
    result = result.copyWith(fontWeight: fontWeight, fontStyle: fontStyle);
  }

  return result;
}

/// Determines if text should wrap based on style
bool shouldWrapText({
  required int style,
  required bool hasValidBounds,
  required String text,
}) {
  return hasStyle(style, SWT.WRAP);
}

/// Whether the text carries explicit line delimiters.
///
/// SWT breaks text on its delimiters regardless of SWT.WRAP: the style only
/// governs whether the widget also wraps on its own once the text runs past the
/// available width. So a widget without SWT.WRAP still has to lay the text out
/// over as many lines as it has delimiters.
bool hasLineDelimiter(String text) =>
    text.contains('\n') || text.contains('\r');

/// Converts TextAlign to MainAxisAlignment
MainAxisAlignment getMainAxisAlignmentFromTextAlign(
  TextAlign textAlign,
  MainAxisAlignment defaultAlign,
) {
  switch (textAlign) {
    case TextAlign.center:
      return MainAxisAlignment.center;
    case TextAlign.right:
    case TextAlign.end:
      return MainAxisAlignment.end;
    case TextAlign.left:
    case TextAlign.start:
    default:
      return defaultAlign;
  }
}

/// Converts TextAlign to Alignment
Alignment getAlignmentFromTextAlign(TextAlign textAlign) {
  switch (textAlign) {
    case TextAlign.center:
      return Alignment.center;
    case TextAlign.right:
    case TextAlign.end:
      return Alignment.centerRight;
    case TextAlign.left:
    case TextAlign.start:
    default:
      return Alignment.centerLeft;
  }
}

/// [padding] shrunk so [contentWidth] fits in [available]: the horizontal padding yields first,
/// evenly on both sides, down to zero.
EdgeInsets fitCellPadding(
  EdgeInsets padding, {
  required double available,
  required double contentWidth,
}) {
  final double room = available - contentWidth;
  if (room >= padding.horizontal) return padding;
  final double half = room > 0 ? room / 2 : 0;
  return padding.copyWith(left: half, right: half);
}

EdgeInsets adjustPaddingForAlignment({
  required EdgeInsets basePadding,
  required int? alignment,
  double leftPadding = 0.0,
  double extraPadding = 0.0,
}) {
  if (alignment == null || alignment == SWT.LEFT) {
    return EdgeInsets.only(
      left: basePadding.left + leftPadding + extraPadding,
      right: basePadding.right,
      top: basePadding.top,
      bottom: basePadding.bottom,
    );
  } else if (alignment == SWT.RIGHT) {
    return EdgeInsets.only(
      left: basePadding.left + leftPadding,
      right: basePadding.right + extraPadding,
      top: basePadding.top,
      bottom: basePadding.bottom,
    );
  } else {
    // CENTER or other
    return EdgeInsets.only(
      left: basePadding.left + leftPadding,
      right: basePadding.right,
      top: basePadding.top,
      bottom: basePadding.bottom,
    );
  }
}

/// Marks a subtree whose Controls keep the colors the application gave them instead of the
/// theme's, published by a Canvas that paints with those colors itself ([canvasUsesThemeColors]).
/// A Control the application hosts over such a Canvas -- a grid's cell editor is the usual case --
/// is part of that drawing, so a themed editor would otherwise land on an application-colored grid.
///
/// The ground of a Canvas that draws nothing itself is the exception: where the theme paints the
/// window, that Canvas leaves the background it was given unpainted ([unpaintedGround]), and a
/// control given that same colour, as Eclipse Forms gives every control of a section, leaves it
/// unpainted too. Painting it would show a block of a colour the Canvas around it does not have.
///
/// A Canvas that draws gives the grounds its fills show in the theme's colours as [drawnGrounds]: a
/// control given such a colour is painted in what the fill shows, as it covers what is drawn there.
class SwtColorScope extends InheritedWidget {
  final VColor? unpaintedGround;
  final UnpaintedGrounds? drawnGrounds;

  const SwtColorScope({super.key, this.unpaintedGround, this.drawnGrounds, required super.child});

  static bool isActive(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SwtColorScope>() != null;

  /// Whether [background] is the ground of the publishing Canvas, which that Canvas leaves to the theme.
  static bool leavesToTheme(BuildContext context, VColor background) {
    final ground = context.dependOnInheritedWidgetOfExactType<SwtColorScope>()?.unpaintedGround;
    return ground != null && _sameColor(ground, background);
  }

  /// What the publishing Canvas shows where it fills with [color], when not that colour.
  static Color? drawnFor(BuildContext context, Color color) =>
      context.dependOnInheritedWidgetOfExactType<SwtColorScope>()?.drawnGrounds?.shownFor(color);

  static bool _sameColor(VColor? a, VColor? b) =>
      a?.alpha == b?.alpha && a?.red == b?.red && a?.green == b?.green && a?.blue == b?.blue;

  @override
  bool updateShouldNotify(SwtColorScope oldWidget) =>
      !_sameColor(unpaintedGround, oldWidget.unpaintedGround) ||
      drawnGrounds != oldWidget.drawnGrounds;
}

/// The SWT control a subtree is built for, published by `ControlImpl.wrap`. An item drawn inside a
/// control, or a builder below its build, answers to that control.
class SwtControlScope extends InheritedWidget {
  final String? swt;

  const SwtControlScope({super.key, required this.swt, required super.child});

  /// The control's own name when [context] is that control's, since its build runs above the scope
  /// it publishes; otherwise the enclosing control's.
  static String? nameOf(BuildContext context) {
    if (context is StatefulElement) {
      final owner = context.state;
      if (owner is WidgetSwtState && owner.state is! VItem) return owner.state.swt;
    }
    return context.dependOnInheritedWidgetOfExactType<SwtControlScope>()?.swt;
  }

  @override
  bool updateShouldNotify(SwtControlScope oldWidget) => swt != oldWidget.swt;
}

/// Carries a container's own foreground down to the items it draws inline. An item with no
/// colour of its own takes the control's, the way SWT resolves it, and an item is built far
/// enough from its parent's build() that passing it by argument reaches only some of the paths.
class ParentForegroundScope extends InheritedWidget {
  final VColor? foreground;
  final VFont? font;
  /// What a container that draws its selected item in a colour of its own (CTabFolder) gives
  /// that item instead of [foreground].
  final VColor? selectionForeground;

  const ParentForegroundScope({
    super.key,
    required this.foreground,
    this.font,
    this.selectionForeground,
    required super.child,
  });

  static VColor? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ParentForegroundScope>()?.foreground;

  static VFont? fontOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ParentForegroundScope>()?.font;

  static VColor? selectionForegroundOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<ParentForegroundScope>()
      ?.selectionForeground;

  @override
  bool updateShouldNotify(ParentForegroundScope oldWidget) =>
      oldWidget.foreground != foreground ||
      oldWidget.font != font ||
      oldWidget.selectionForeground != selectionForeground;
}

class ParentBackgroundScope extends InheritedWidget {
  final Color? background;
  final VImage? backgroundImage;

  const ParentBackgroundScope({
    super.key,
    required this.background,
    this.backgroundImage,
    required super.child,
  });

  static Color? backgroundOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ParentBackgroundScope>()?.background;

  static VImage? backgroundImageOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<ParentBackgroundScope>()
      ?.backgroundImage;

  // Same as backgroundImageOf but doesn't subscribe -- for a one-time build-time read.
  static VImage? peekBackgroundImageOf(BuildContext context) {
    final element = context.getElementForInheritedWidgetOfExactType<ParentBackgroundScope>();
    return (element?.widget as ParentBackgroundScope?)?.backgroundImage;
  }

  /// Whether a control shows the background image an ancestor painted behind it: it has no image of
  /// its own, and no colour of its own to paint over that one ([paintsOwnColor]).
  static bool showsImageBehind(BuildContext context,
          {required VImage? ownImage, required bool paintsOwnColor}) =>
      ownImage == null && !paintsOwnColor && backgroundImageOf(context) != null;

  @override
  bool updateShouldNotify(ParentBackgroundScope oldWidget) =>
      background != oldWidget.background ||
      backgroundImage != oldWidget.backgroundImage;
}

/// Re-publishes background *color* inheritance for a Composite/Canvas's own children, mirroring
/// SWT's per-Composite backgroundMode instead of leaving a single ancestor's ParentBackgroundScope
/// (e.g. a Shell's) visible unchanged to every descendant no matter how many plain composites sit
/// in between. INHERIT_NONE (the default) stops the color here, so a composite that never opted in
/// doesn't leak a distant ancestor's color to its own children; INHERIT_DEFAULT/FORCE passes this
/// composite's own effective color onward instead.
///
/// [inheritsBackground] is Java's resolved answer to "does this control take its background from an
/// ancestor?" -- SWT's PARENT_BACKGROUND bit, which setBackgroundMode() propagates down the whole
/// subtree. It has to override the INHERIT_NONE stop above: a composite left at the default mode
/// still inherits when an ancestor forced, and treating its own mode as the whole answer would cut
/// the chain at that level and leave its children painting their own color instead.
///
/// backgroundImage is a different concern -- purely "don't repaint/occlude what an ancestor
/// already tiled" -- and is not gated by backgroundMode: it always keeps propagating (this
/// composite's own image if it set one, otherwise whatever was already in scope), so a plain,
/// INHERIT_NONE composite sitting between an image-painting Shell and a deeper transparent child
/// doesn't block that child from seeing the image and staying transparent for it.
Widget wrapBackgroundInheritanceScope({
  required BuildContext context,
  required int? backgroundMode,
  required Color? effectiveBackground,
  required VImage? backgroundImage,
  required Widget child,
  bool inheritsBackground = false,
}) {
  final inheritable =
      (backgroundMode ?? SWT.INHERIT_NONE) != SWT.INHERIT_NONE || inheritsBackground;
  return ParentBackgroundScope(
    background: inheritable ? effectiveBackground : null,
    backgroundImage: backgroundImage ?? ParentBackgroundScope.backgroundImageOf(context),
    child: child,
  );
}

/// Whether the enclosing part of the SWT tree is enabled.
///
/// SWT's `isEnabled()` is a widget's own flag AND every ancestor's, so it describes a *position in
/// the tree* rather than a widget. That makes it a poor thing to send: disabling one Composite
/// changes the answer for every descendant, and nothing on the Java side can name that in an update
/// without walking the whole subtree to say so.
///
/// Here it costs nothing, because the tree the answer depends on is the tree being built. Each
/// Control publishes its own effective enablement for the subtree below it, and anything that needs
/// the answer — including items drawn inline by a parent, which have no Control of their own — reads
/// it from where it is standing.
class EnabledScope extends InheritedWidget {
  final bool enabled;

  const EnabledScope({
    super.key,
    required this.enabled,
    required super.child,
  });

  /// Whether ancestors leave this position enabled; true when nothing said otherwise.
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EnabledScope>()?.enabled ??
      true;

  @override
  bool updateShouldNotify(EnabledScope oldWidget) =>
      enabled != oldWidget.enabled;
}

/// Depth of the nearest Control ancestor in the SWT widget tree (root Shell
/// is 0), used by HoverExclusivityArbiter to pick the deepest hovered one.
class ControlNestingScope extends InheritedWidget {
  final int depth;

  const ControlNestingScope({
    super.key,
    required this.depth,
    required super.child,
  });

  static int depthOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ControlNestingScope>()?.depth ??
      0;

  @override
  bool updateShouldNotify(ControlNestingScope oldWidget) =>
      depth != oldWidget.depth;
}

extension ScrolledBy on ScrollController? {
  /// How far the controller's view is scrolled; 0 while no view is attached.
  double get scrolledBy {
    final controller = this;
    return controller != null && controller.hasClients ? controller.offset : 0.0;
  }
}
