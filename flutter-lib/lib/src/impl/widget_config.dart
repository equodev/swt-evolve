import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:swtflutter/src/theme/named_theme.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:swtflutter/src/gen/menu.dart';
import 'package:swtflutter/src/gen/menuitem.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/theme/theme_extensions/color_scheme_extension.dart';

bool _useDarkTheme = false;
int? _parentBackgroundColor;

void setCurrentTheme(bool isDark) {
  _useDarkTheme = isDark;
}

/// The color scheme the running [MaterialApp] was built with, published here so the static helpers
/// that render without a [BuildContext] — [AppColors], the icon pipeline — resolve against the same
/// tokens as the widgets that do have one. Null until the first theme is built.
ColorSchemeExtension? _currentColorSchemeExtension;

void setCurrentColorSchemeExtension(ColorSchemeExtension? extension) {
  _currentColorSchemeExtension = extension;
}

ConfigFlags configFlags = ConfigFlags();

/// The factor the app is drawn at: how many of the view's logical pixels one SWT unit takes. The
/// one scale every conversion between Flutter and SWT space reads -- see `swt_zoom_scale.dart`.
/// The app sets it only through [refreshAppScale] and [setAppScaleOverride], which keep it in step
/// with its inputs.
final ValueNotifier<double> appScaleNotifier = ValueNotifier<double>(1.0);

/// The factor the scale control pinned, or null while the app follows SWT's zoom.
double? _appScaleOverride;

/// Pins the app's scale to [scale], or with null goes back to following SWT's zoom.
void setAppScaleOverride(double? scale) {
  _appScaleOverride = scale;
  refreshAppScale();
}

/// Brings [appScaleNotifier] in step with its inputs: the scale control's override, else the UI
/// zoom Java sent over the monitor zoom the view reports now. Called on every change of either --
/// the UI zoom stays put when the window moves to a monitor at another zoom, so Java sends nothing
/// then and only the view's own metrics tell. Answers whether the scale moved.
bool refreshAppScale() {
  final scale = _appScaleOverride ?? swtUiScale();
  if (scale == appScaleNotifier.value) return false;
  appScaleNotifier.value = scale;
  return true;
}

/// Bumped when the flags change; the root [MaterialApp] listens to it and rebuilds with the new theme.
final ValueNotifier<int> configFlagsVersion = ValueNotifier<int>(0);

Uint8List? _lastAppliedConfig;

/// Applies config flags from either source: the `config` field of a `Display/{id}` update, or the
/// `swt.evolve.properties` message. The flags repeat in every Display update, so the dedup keeps an
/// unchanged payload from rebuilding the whole [MaterialApp].
void applyConfigFlags(ConfigFlags? flags) {
  if (flags == null) return;
  final wire = flags.wire;
  if (wire != null && listEquals(wire, _lastAppliedConfig)) return;
  _lastAppliedConfig = wire;
  setConfigFlags(flags);
  refreshAppScale();
  configFlagsVersion.value++;
}

/// The factor the whole app is drawn at: the zoom SWT measures in, over the monitor zoom this side
/// natively draws at. 1.0 while the two agree or either is still unknown, which is every run that
/// leaves `swt.autoScale` alone.
double swtUiScale() => swtUiScaleFor(configFlags.ui_zoom ?? 0, monitorZoomPercent());

/// The monitor's own zoom in percent, as this side draws at it. 0 when it cannot be read yet.
///
/// Read straight off [PlatformDispatcher.instance] rather than through the binding: this runs from
/// [applyConfigFlags], which a widget test reaches without one, and `WidgetsBinding.instance` throws
/// rather than answering when no binding has been initialized.
int monitorZoomPercent() {
  final dispatcher = PlatformDispatcher.instance;
  if (dispatcher.views.isEmpty) return 0;
  final dpr = dispatcher.views.first.devicePixelRatio;
  return dpr > 0 ? (dpr * 100).round() : 0;
}

@visibleForTesting
double swtUiScaleFor(int uiZoom, int monitorZoom) {
  if (uiZoom <= 0 || monitorZoom <= 0) return 1.0;
  return uiZoom / monitorZoom;
}

/// The application menu (macOS only) carried by every `Display/{id}` update. It belongs to the
/// Display rather than to any Shell, so it reaches the menu bar the Decorations draw through here
/// instead of down the widget tree.
VMenu? _systemMenu;

void applySystemMenu(VMenu? menu) {
  _systemMenu = menu;
}

/// The application menu's top-level entries, to be shown ahead of the Shell's own menus. Empty when
/// the OS owns the menu bar: the same items are already in the system bar there.
List<VMenuItem> applicationMenuItems() =>
    configFlags.system_menu_bar == true ? const [] : (_systemMenu?.items ?? const []);

/// Last theme config printed, so the line is emitted on every real change instead of once: the
/// flags arrive after the first build. Lives with the flags so that resetting them logs again.
String? loggedThemeConfig;

/// Back to the display state a client starts with: no flags, light theme, no color scheme yet.
@visibleForTesting
void resetConfigFlags() {
  _systemMenu = null;
  loggedThemeConfig = null;
  _useDarkTheme = false;
  _currentColorSchemeExtension = null;
  _parentBackgroundColor = null;
  configFlags = ConfigFlags();
  _lastAppliedConfig = null;
  configFlagsVersion.value = 0;
  _appScaleOverride = null;
  appScaleNotifier.value = 1.0;
}

bool getCurrentTheme() {
  return _useDarkTheme;
}

void setParentBackgroundColor(int? color) {
  _parentBackgroundColor = color;
}

int? getCurrentParentBackgroundColor() {
  return _parentBackgroundColor;
}

ConfigFlags getConfigFlags() {
  return configFlags;
}

/// True when Evolve may substitute an application icon with one of its own — the bundled icon set
/// and the name-to-Material-icon map. An `assets_path` override applies regardless.
bool get useEvolveIcons => !(getConfigFlags().disable_evolve_icons ?? false);

/// True when an icon keeps the colors it was authored in. False (the default) tints it with the
/// theme color. Both fall back to the same value the Java side sends when no config arrived yet.
bool get preserveIconColors => getConfigFlags().preserve_icon_colors ?? false;

/// True when Evolve grows what the pointer is over -- a ToolItem's icon, a Table cell's content --
/// which it does unless the application opts out. How far and how fast are theme values, per widget:
/// ToolItemThemeExtension.hoverZoom* and TableThemeExtension.cellHoverZoom*.
bool get hoverZoom => !(getConfigFlags().disable_hover_zoom ?? false);

/// True when ToolItem icons are drawn at the theme's icon size; false draws each at its image's size.
bool get biggerIconSize => getConfigFlags().bigger_icon_size ?? false;

/// Whether [widget] (an SWT class name) draws text in the foreground the application set rather
/// than the theme's: `-Dswt.evolve.use_swt_font_colors_<widget>`, else `-Dswt.use_swt_font_colors`, else
/// `use_swt_fonts`.
bool useSwtFontColors([String? widget]) {
  final flags = getConfigFlags();
  final own = widget == null
      ? null
      : flags.use_swt_font_colors_by_widget?[widget.toLowerCase()];
  return own ?? flags.use_swt_font_colors ?? flags.use_swt_fonts ?? false;
}

/// True when a bordered control draws the frame its `SWT.BORDER` style asks for rather than the
/// theme's flat one: `-Dswt.use_swt_border`.
bool get useSwtBorder => getConfigFlags().use_swt_border ?? false;

/// True when a vertical Scale has its minimum at the top, as on GTK and Win32, rather than at the
/// bottom, as on Cocoa: `-Dswt.evolve.scale_vertical_minimum_at_top`.
bool get scaleMinimumAtTop => getConfigFlags().scale_vertical_minimum_at_top ?? false;

/// Focus rings and focus-coloured borders: `-Dswt.evolve.focus_indicators` when set, else the theme's default.
bool get focusIndicators {
  final flags = getConfigFlags();
  return flags.focus_indicators ?? namedThemeFor(flags.theme_name).focusIndicators;
}

/// True when a main-toolbar ToolItem draws its tooltip as a card instead of the one-line strip.
/// Scope is checked separately, so both have to hold -- see `EvolveToolTip.maybeWrap`.
bool get customToolTip => getConfigFlags().custom_tooltip ?? false;

/// True when clicking a main-toolbar item raises a notification card. See
/// `EvolveNotification.maybeRaiseFor`.
bool get notificationPopup => getConfigFlags().notification_popup ?? false;
bool get modernDialogs => getConfigFlags().modern_dialogs ?? false;

/// True when the bundled icon set may stand in for an image the application blits with
/// `GC#drawImage`. Off by default: the set is keyed by the bare filename stem, so an application
/// image sharing a name with one of ours would otherwise be replaced by it.
bool get gcIconsReplacement => getConfigFlags().gc_icons_replacement ?? false;

/// True when a Canvas is drawn in the theme's colors instead of the ones the application painted
/// with. `use_swt_colors` asks for the application's colors everywhere, so it wins.
bool get canvasUsesThemeColors => gcUsesThemeColors(null);

/// [canvasUsesThemeColors] for one GC. `VGC.themedCanvas` carries a
/// `disable_swt_canvas_colors_<class>` override that covers the control the GC draws on, in either
/// direction; null leaves the global flag to decide.
bool gcUsesThemeColors(bool? themedCanvas) {
  final flags = getConfigFlags();
  return (themedCanvas ?? flags.disable_swt_canvas_colors ?? false) &&
      !(flags.use_swt_colors ?? false);
}

/// Whether a themed GC keeps its saturated fills' hue: `VGC.keepDataColors` (a per-class override) or the global flag, on by default.
bool gcKeepsDataColors(bool? keepDataColors) =>
    keepDataColors ?? getConfigFlags().canvas_keep_data_colors ?? true;

/// The shared double-click pairing window, used by every `DoubleTapDetector` whose call site does
/// not pass an explicit one: Java's `Display.getDoubleClickTime()`, sent in the config flags
/// (`-Dswt.evolve.double_click_timeout_ms=<ms>` overrides it). Before the flags arrive, Flutter's
/// [kDoubleTapTimeout].
/// How long the pointer rests before a control reports MouseHover and shows its tooltip: Java's
/// `Display.getToolTipTime()`, sent in the config flags (`-Dswt.evolve.hover_delay_ms=<ms>`
/// overrides it). Before the flags arrive, 560ms.
Duration get hoverDelay {
  final ms = getConfigFlags().hover_delay_ms ?? 0;
  return Duration(milliseconds: ms > 0 ? ms : 560);
}

Duration get doubleClickTimeout {
  final ms = getConfigFlags().double_click_timeout_ms ?? 0;
  return ms > 0 ? Duration(milliseconds: ms) : kDoubleTapTimeout;
}

/// How far apart, in logical pixels, two clicks of a double-click may land: a mouse's tolerance, as
/// the platforms use (GTK 5, Windows 4). Flutter's [kDoubleTapSlop] is a finger's, 100px, which pairs
/// clicks on neighbouring characters of a text.
const double doubleClickSlop = 5.0;

void setConfigFlags(ConfigFlags newFlags) {
  final prev = configFlags;
  String? mergeString(String? incoming, String? previous) {
    final inc = incoming?.trim();
    if (inc != null && inc.isNotEmpty) return inc;
    final prevTrim = previous?.trim();
    if (prevTrim != null && prevTrim.isNotEmpty) return prevTrim;
    return null;
  }

  newFlags.theme_name = mergeString(newFlags.theme_name, prev.theme_name);
  newFlags.force_theme = mergeString(newFlags.force_theme, prev.force_theme);
  // CSD flags arrive in the first broadcast and change rarely; preserve them across any
  // later partial re-broadcast so the controls don't flicker off/restyle mid-session.
  newFlags.csd_placement = mergeString(newFlags.csd_placement, prev.csd_placement);
  newFlags.csd_os = mergeString(newFlags.csd_os, prev.csd_os);
  newFlags.csd_titlebar_color =
      mergeString(newFlags.csd_titlebar_color, prev.csd_titlebar_color);
  final scale = newFlags.font_point_scale;
  if (scale == null || scale <= 0) {
    newFlags.font_point_scale = prev.font_point_scale;
  }
  configFlags = newFlags;
}

class AppSizes {
  static const double fontAwesomeIcon = 10.0;
  static const double icon = 12.0;
  static const double toolbarIconLarge = 16.0;
  static const double toolbarTextSize = 10.0;
  static const double toolbarMinSize = 20.0;
  static const double tabIconSize = 16.0;
  static const double tabTextSize = 12.0;
  static const double tabCloseIconSize = 14.0;
  static const double controlButtonSize = 16.0;
  static const double borderRadius = 4.0;
  static const double separatorWidth = 20.0;
  static const double separatorThickness = 1.0;
  static const double separatorIndent = 8.0;
}

/// The single disabled opacity. Every widget that renders a disabled state by fading it reads this,
/// so how faded "disabled" looks is one number rather than a literal per call site.
class AppOpacities {
  static const double disabled = 0.5;
}

class AppConstraints {
  static const BoxConstraints toolbarConstraints = BoxConstraints(
    minWidth: 20,
    minHeight: 20,
  );

  static const BoxConstraints toolbarSmallConstraints = BoxConstraints(
    minWidth: 10,
    minHeight: 10,
  );
}

class AppColors {
  static const Color lightDisabled = Color(0xFFBDBDBD);
  static const Color darkDisabled = Color(0xFF3D3D3D);

  static const Color lightHover = Color(0xFFE0E0E0);
  static const Color darkHover = Color(0xFF3D3D3D);

  static const Color darkBackground = Color(0xFF1E1E1E);
  static const Color lightBackground = Color(0xFFF2F2F2);

  static const Color darkSelected = Color(0xFF2D2D2D);
  static const Color lightSelected = Color(0xFFFFFFFF);

  static const Color lightBorder = Color(0xFFDDDDDD);
  static const Color darkBorder = Color(0xFF333333);
  static const Color highlight = Color(0xFF6366F1);

  static const Color darkTextColor = Color(0xFFBDBDBD);
  static const Color lightTextColor = Color(0xFF616161);

  static const Color darkSelectedTextColor = Color(0xFFFFFFFF);
  static const Color lightSelectedTextColor = Color(0xFF212121);

  static const Color darkEnabledColor = Color(0xFFF2F2F2);
  static const Color lightEnabledColor = Color(0xFF1E1E1E);

  static const Color toolbarBackground = Colors.transparent;

  static Color getHoverColor() => _useDarkTheme ? darkHover : lightHover;
  static Color getBackgroundColor() =>
      _useDarkTheme ? darkBackground : lightBackground;
  static Color getSelectedColor() =>
      _useDarkTheme ? darkSelected : lightSelected;
  static Color getBorderColor() => _useDarkTheme ? darkBorder : lightBorder;
  static Color getEnabledColor() =>
      _useDarkTheme ? darkEnabledColor : lightEnabledColor;
  /// The theme's disabled foreground, the same token every widget uses for disabled text. The
  /// constants below are the fallback for before the first theme is built.
  static Color getDisabledColor() =>
      _currentColorSchemeExtension?.onSurfaceVariantDisabled ??
      (_useDarkTheme ? darkDisabled : lightDisabled);
  static Color getTextColor() => _useDarkTheme ? darkTextColor : lightTextColor;
  static Color getColor(bool enabled) =>
      enabled ? getEnabledColor() : getDisabledColor();
  static Color getSelectedTextColor() =>
      _useDarkTheme ? darkSelectedTextColor : lightSelectedTextColor;
}
