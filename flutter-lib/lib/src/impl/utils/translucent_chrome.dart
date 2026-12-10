import 'package:flutter/material.dart';

import '../../theme/theme_extensions/color_scheme_extension.dart';
import '../../theme/theme_extensions/composite_theme_extension.dart';
import '../../theme/theme_extensions/sash_theme_extension.dart';
import '../../theme/theme_extensions/toolbar_theme_extension.dart';
import '../../theme/theme_extensions/ctabfolder_theme_extension.dart';
import '../widget_config.dart';
import 'translucent_window_native.dart' if (dart.library.js_interop) 'translucent_window_web.dart';

/// How much of the chrome's ground covers the desktop behind a translucent window.
const double translucentChromeOpacity = 0.78;

/// What the main toolbar's translucency button switched this run to, over
/// `ConfigFlags.translucent_window`; null until then.
final ValueNotifier<bool?> translucentOverride = ValueNotifier(null);

/// Whether the main window's chrome lets the desktop show through.
bool get translucentChrome =>
    translucentWindowSupported && (translucentOverride.value ?? getConfigFlags().translucent_window == true);

/// [theme] for a translucent window. The chrome is painted once, by the window's own ground, so its
/// toolbar, status bar, side bars, the gaps between panels and the sashes paint nothing over it:
/// stacked, each translucent layer would darken the one under it.
ThemeData translucentChromeTheme(ThemeData theme) {
  final scheme = theme.extension<ColorSchemeExtension>()!;
  final toolbar = theme.extension<ToolBarThemeExtension>()!;
  final composite = theme.extension<CompositeThemeExtension>()!;
  final sash = theme.extension<SashThemeExtension>()!;
  final folder = theme.extension<CTabFolderThemeExtension>()!;
  final List<ThemeExtension<dynamic>> replaced = [
    TranslucentChrome(theme.copyWith(extensions: [...theme.extensions.values])),
    folder.copyWith(tabBarBackgroundColor: Colors.transparent, tabBarBorderColor: Colors.transparent),
    toolbar.copyWith(compositeBackgroundColor: Colors.transparent, toolbarBackgroundColor: Colors.transparent),
    composite.copyWith(workbenchAreaGapColor: Colors.transparent),
    sash.copyWith(backgroundColor: Colors.transparent),
  ];
  final kept = theme.extensions.values.where((e) => !replaced.any((r) => r.type == e.type));
  return theme.copyWith(
    scaffoldBackgroundColor: _ground(theme, scheme.surfaceToolbar).withOpacity(translucentChromeOpacity),
    extensions: [...kept, ...replaced],
  );
}

/// A window opens opaque.
bool _applied = false;

/// How far toward white the dark ground is lifted, so the panels still stand apart from it over a
/// black backdrop.
const double translucentDarkGroundLift = 0.08;

Color _ground(ThemeData theme, Color chrome) => theme.brightness == Brightness.dark
    ? Color.lerp(chrome, Colors.white, translucentDarkGroundLift)!
    : chrome;

/// Tells the window whether to let the desktop show through; once per change. A window that cannot
/// goes back to opaque, and the toolbar drops its translucency button.
void applyTranslucentWindow(bool translucent) {
  if (_applied == translucent) return;
  _applied = translucent;
  setWindowTranslucent(translucent).then((done) {
    if (!done && translucent) translucentOverride.value = false;
  });
}

/// Marks a theme whose window ground is translucent.
class TranslucentChrome extends ThemeExtension<TranslucentChrome> {
  const TranslucentChrome(this.opaque);

  /// The theme the window would have if it were opaque.
  final ThemeData opaque;

  /// Whether [context] is drawn in a translucent window.
  static bool of(BuildContext context) => Theme.of(context).extension<TranslucentChrome>() != null;

  /// [child] drawn as in an opaque window, when [context] is inside a tab folder's page: only the
  /// folders that are panels themselves stand on the window's ground.
  static Widget opaqueInsideFolder(BuildContext context, Widget Function(BuildContext context) child) {
    final translucent = Theme.of(context).extension<TranslucentChrome>();
    if (translucent == null || context.getInheritedWidgetOfExactType<_FolderPage>() == null) return child(context);
    return Theme(data: translucent.opaque, child: Builder(builder: child));
  }

  /// Whether [context] is inside a tab folder's page, which keeps its own ground.
  static bool insideFolderPage(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_FolderPage>() != null;

  /// [page] marked as a tab folder's page.
  static Widget folderPage(Widget page) => _FolderPage(child: page);

  @override
  TranslucentChrome copyWith() => this;

  @override
  TranslucentChrome lerp(TranslucentChrome? other, double t) => this;
}

/// Whether [context] lies inside one of the workbench's panels, which keep their own ground.
class PanelContent extends InheritedWidget {
  const PanelContent({super.key, required super.child});

  static bool of(BuildContext context) => context.getInheritedWidgetOfExactType<PanelContent>() != null;

  @override
  bool updateShouldNotify(PanelContent oldWidget) => false;
}

class _FolderPage extends InheritedWidget {
  const _FolderPage({required super.child});

  @override
  bool updateShouldNotify(_FolderPage oldWidget) => false;
}
