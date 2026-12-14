import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:swtflutter/src/theme/theme.dart';
import 'dart:ui' as ui;

import 'package:swtflutter/screenshot.dart';
import 'package:swtflutter/src/theme/theme_extensions/table_theme_extension.dart';
import 'package:swtflutter/src/theme/theme_extensions/tree_theme_extension.dart';
import 'package:swtflutter/src/comm/v_registry.dart';
import 'package:swtflutter/src/impl/ctabfolder_evolve.dart' show CTabFolderImpl;
import 'package:swtflutter/src/impl/treecolumn_evolve.dart' show TreeColumnImpl;
import 'package:swtflutter/src/impl/utils/cached_text.dart'
    show RenderCachedText;

import 'java_value_class.dart';
import 'measure_all.dart' show getThemes;
import 'measure_data.dart';

// Configuration
const bool ENABLE_SCREENSHOTS = true;
// When true, starts paused with controls. `--dart-define=MEASURE_INTERACTIVE=false` runs every case
// unattended and exits when done.
const bool ENABLE_INTERACTIVITY = bool.fromEnvironment(
  'MEASURE_INTERACTIVE',
  defaultValue: true,
);
const FromTheme = -1;

/// Supported font weights for theme extraction and font metrics IDs (align with FontList.kt / FontMetricsUtil).
const List<int> supportedFontWeights = [300, 400, 500, 600, 700];

int snapToSupportedWeight(int? weight) {
  if (weight == null) return 400;
  if (supportedFontWeights.contains(weight)) return weight;
  int nearest = supportedFontWeights.first;
  for (final w in supportedFontWeights) {
    if ((w - weight).abs() < (nearest - weight).abs()) nearest = w;
  }
  return nearest;
}

/// The family Java measures a theme font with: the platform UI faces Flutter resolves to are all
/// Java's "System".
String javaFontFamily(String? family) => (family ?? 'System')
    .replaceAll('.AppleSystemUIFont', 'System')
    .replaceAll('Roboto', 'System')
    .replaceAll('Segoe UI', 'System');

int fontWeightFromStyle(TextStyle? style) {
  final fw = style?.fontWeight;
  final w = fw != null ? (fw.index + 1) * 100 : null;
  return snapToSupportedWeight(w);
}

bool fontItalicFromStyle(TextStyle? style) {
  return style?.fontStyle == FontStyle.italic;
}

// Theme configuration for multi-theme measurement
class ThemeConfig {
  final String name; // e.g., "Default", "NonDefault"
  final ThemeData Function() themeFactory;

  ThemeConfig(this.name, this.themeFactory);
}

String widgetName(String fqn) => fqn.split('.').last;

/// Where the emitters write the Java they generate. Overridable so a check can re-emit into a
/// temp directory and compare, instead of overwriting the source tree it is checking.
const String defaultSizeOutputDir =
    '../swt_native/src/main/java/dev/equo/swt/size';

/// The analysis a measurement run derived, committed so the emitters can re-run without a screen.
///
/// The Java under `dev/equo/swt/size` is a function of two things: these numbers and the emitters
/// below. Only the numbers need a real window, real fonts and a GPU — so committing them is what
/// lets a machine without one re-emit the Java and check it (`tool/emit_sizes.dart`).
const String sizesModelPath = 'tool/sizes-model.json';

/// Hand-written answers the emitted Java asks instead of deciding itself. What they compute is
/// application state or the column order, which no measurement sees.
const String _tableUsesApplicationFont =
    'org.eclipse.swt.widgets.TableHelper.usesApplicationFont';
const String _treeColumnLeft = 'org.eclipse.swt.widgets.Sizes.treeColumnLeft';

/// Bumped when the shape below changes, so a stale model fails loudly instead of emitting
/// half-populated Java.
const int sizesModelVersion = 2;

// Measurement test case - generic for any widget
class MeasurementCase {
  final String fqn;
  String name;
  final String
  style; // Style name like "LEFT", "READ_ONLY", "HORIZONTAL|SEPARATOR"
  final Map<String, dynamic> expectedComponents;
  final Widget Function(GlobalKey key) widgetBuilder;
  final bool useFontTheme;
  final String? itemsAccessor;

  /// The widget letters in its parent's font, having none of its own (a ToolItem in its ToolBar's).
  final bool fontFromParent;

  MeasurementCase({
    required String descr,
    required this.fqn,
    required this.style,
    required this.expectedComponents,
    required this.widgetBuilder,
    this.useFontTheme = false,
    this.itemsAccessor,
    this.fontFromParent = false,
  }) : name = "${widgetName(fqn)}_${style}_$descr";

  Widget buildWidget(GlobalKey key) {
    return RepaintBoundary(child: widgetBuilder(key));
  }
}

// Result of measuring a single case
class MeasurementResult {
  final String fqn;
  final String name;
  final String
  style; // Style name like "LEFT", "READ_ONLY", "HORIZONTAL|SEPARATOR"
  final Size finalSize;
  final Map<String, dynamic> expectedComponents;
  final Map<String, dynamic> discoveredComponents;
  final Map<String, RenderBoxInfo> renderBoxHierarchy;
  final bool useFontTheme;

  MeasurementResult(
    this.fqn,
    this.name,
    this.style,
    this.finalSize,
    this.expectedComponents,
    this.discoveredComponents,
    this.renderBoxHierarchy,
    this.useFontTheme,
  );

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'finalSize': {'width': finalSize.width, 'height': finalSize.height},
      'discoveredComponents': discoveredComponents,
      'renderBoxes': renderBoxHierarchy.map((k, v) => MapEntry(k, v.toJson())),
    };
  }
}

// Information about a RenderBox in the hierarchy
class RenderBoxInfo {
  final String type;
  final Size size;

  /// Top-left of this box relative to the measured root. Sizes alone cannot express where a
  /// widget's parts sit, and some Java-side geometry is about position rather than extent — the
  /// x of a Tree's expander arrow, for instance, is what `Tree.getItem(Point)` hit-tests against.
  final Offset offset;
  final EdgeInsetsGeometry? padding;
  final EdgeInsets? border;
  final EdgeInsets? margin;
  final int depth;
  final List<RenderBoxInfo> children;
  final String? textContent;
  final String? imageSource;
  final TextStyle? textStyle;
  final bool? softWrap;
  final String? sizeProbeName;

  /// The chain of widgets that created this render object, e.g.
  /// `SizedBox ← MouseRegion ← ... ← TreeItemSwt ← ...`. Debug-only Flutter data, which is all
  /// the measurement tool ever runs in — it lets the tool find a widget's parts by the code that
  /// built them, instead of the widget having to mark them for it.
  final String? creator;

  RenderBoxInfo(
    this.type,
    this.size,
    this.depth, {
    this.offset = Offset.zero,
    this.padding,
    this.border,
    this.margin,
    this.textContent,
    this.imageSource,
    this.textStyle,
    this.softWrap,
    this.sizeProbeName,
    this.creator,
    this.children = const [],
  });

  bool createdBy(String widgetType) => creator?.contains(widgetType) ?? false;

  /// Whether [widgetType] is in the creator chain nearer this box than [ancestor] is.
  bool createdBelow(String widgetType, String ancestor) {
    final chain = creator;
    if (chain == null) return false;
    final at = chain.indexOf(widgetType);
    final ancestorAt = chain.indexOf(ancestor);
    return at >= 0 && (ancestorAt < 0 || at < ancestorAt);
  }

  Map<String, dynamic> toJson() {
    return {
      'type': type,
      'size': {'width': size.width, 'height': size.height},
      'offset': {'x': offset.dx, 'y': offset.dy},
      'depth': depth,
      if (textContent != null) 'textContent': textContent,
      if (imageSource != null) 'imageSource': imageSource,
      if (softWrap != null) 'softWrap': softWrap,
      if (sizeProbeName != null) 'sizeProbeName': sizeProbeName,
      if (textStyle != null)
        'textStyle': {
          'fontFamily': textStyle!.fontFamily,
          'fontSize': textStyle!.fontSize,
          'fontWeight': textStyle!.fontWeight?.index,
          'fontStyle': textStyle!.fontStyle?.index,
          'height': textStyle!.height ?? 0.0,
        },
      if (padding != null)
        'padding': {
          'left': (padding is EdgeInsetsDirectional)
              ? (padding as EdgeInsetsDirectional)!.start
              : (padding as EdgeInsets)!.left,
          'top': (padding is EdgeInsetsDirectional)
              ? (padding as EdgeInsetsDirectional)!.top
              : (padding as EdgeInsets)!.top,
          'right': (padding is EdgeInsetsDirectional)
              ? (padding as EdgeInsetsDirectional)!.end
              : (padding as EdgeInsets)!.right,
          'bottom': (padding is EdgeInsetsDirectional)
              ? (padding as EdgeInsetsDirectional)!.bottom
              : (padding as EdgeInsets)!.bottom,
        },
      if (border != null)
        'border': {
          'left': border!.left,
          'top': border!.top,
          'right': border!.right,
          'bottom': border!.bottom,
        },
      if (margin != null)
        'margin': {
          'left': margin!.left,
          'top': margin!.top,
          'right': margin!.right,
          'bottom': margin!.bottom,
        },
      if (children.isNotEmpty)
        'children': children.map((c) => c.toJson()).toList(),
    };
  }
}

/// Tree widths the row-geometry cases are measured at. Two are needed because the tree's left
/// edge gap is a fraction of the tree width: a single sample cannot tell that fraction apart from
/// the fixed row padding beside it.
const List<int> geometryWidths = [300, 600];

/// Font height the row-geometry cases are re-measured at, to find out whether a widget's row and
/// header heights follow the font (Table) or are fixed theme values (Tree).
const int fontProbeSize = 28;

/// Fallback widths for `computeSize` when no width hint is given, as `(perColumn, noColumns)`.
///
/// These are *not* measurements and cannot be: a row widget fills the width it is given, so an
/// unbounded measurement returns the measurement window, not a property of the widget (that is
/// exactly how the generic emitter used to produce MIN_WIDTH = 1264). They are SWT layout policy,
/// carried over verbatim from what Sizes.java did by hand, so generating computeSize preserves
/// the sizes every existing layout already gets.
const Map<String, (int, int)> rowWidgetFallbackWidth = {
  'Tree': (30, 200),
  'Table': (70, 70),
};

/// Length along the bar of a widget that fills the length it is given, when no hint gives one.
///
/// Like [rowWidgetFallbackWidth] this is SWT layout policy, not a measurement: an unbounded Sash
/// measures its thickness only. 64 is SWT's default size of a widget with nothing to measure.
const Map<String, int> barWidgetDefaultLength = {'Sash': 64};

/// Widgets whose `computeSize` reads a negative hint other than `SWT.DEFAULT` as 0, as Win32 and
/// GTK do.
const Set<String> negativeHintIsZero = {'Sash'};

/// Width of the frame a row widget draws inside its own bounds for `SWT.BORDER`, read from the
/// theme that draws it. A widget absent here draws no frame — Tree's only border is the line
/// between columns, which is not an inset — and gets no `getFrameBorder` at all.
double? declaredFrameBorder(String widgetType, ThemeData theme) =>
    widgetType == 'Table'
    ? theme.extension<TableThemeExtension>()?.borderWidth
    : null;

/// What the native `Scrollable.computeTrim` reserves on each axis for the scroll bars and the
/// frame, whether or not they end up showing (on macOS, `NSScrollView.frameSizeForContentSize`
/// with legacy scrollers). Like the fallback widths above these are not measurements and cannot
/// be: Flutter reserves nothing there, but callers size themselves against the native numbers —
/// code that subtracts a fixed slack from `computeSize` to fit a list in a popup, for instance,
/// loses its last row when the preferred size is the exact content size.
const int nativeScrollerSize = 15;
const int nativeBezelSize = 2;

/// Row geometry read off a rendered row widget (Tree, Table), for one column-count variant.
/// The expander fields are only populated for a widget that draws one.
class _RowGeometry {
  final double rowHeight;
  final double rowPaddingVertical;
  final double? cellPaddingHorizontal;
  final double? borderWidth;
  final double? arrowWidth;
  final double? gapFraction;
  final double? paddingLeft;
  final double? indent;

  _RowGeometry({
    required this.rowHeight,
    required this.rowPaddingVertical,
    this.cellPaddingHorizontal,
    this.borderWidth,
    this.arrowWidth,
    this.gapFraction,
    this.paddingLeft,
    this.indent,
  });

  bool get hasExpander => arrowWidth != null;
}

/// What a tab costs beyond its label, measured rather than copied from the theme it is drawn from.
class _TabGeometry {
  final double surround;

  /// Null for a widget whose tabs have no close button.
  final double? closeExtra;
  final double imageExtra;
  final double imageHeight;

  const _TabGeometry({
    required this.surround,
    this.closeExtra,
    required this.imageExtra,
    required this.imageHeight,
  });
}

// Analysis results for a widget type
class WidgetAnalysis {
  final String widgetType;
  final List<MeasurementResult> measurements;
  final Map<String, dynamic> derivedConstants;
  final String algorithm;

  WidgetAnalysis(
    this.widgetType,
    this.measurements,
    this.derivedConstants,
    this.algorithm,
  );

  Map<String, dynamic> toJson() {
    return {
      'widgetType': widgetType,
      'measurements': measurements.map((m) => m.toJson()).toList(),
      'derivedConstants': derivedConstants,
      'algorithm': algorithm,
    };
  }
}

// Main measurement orchestrator
class WidgetMeasurer {
  final List<MeasurementCase> testCases = [];
  final List<MeasurementCase> themeSamplingCases = [];
  // Map from case name to result - allows re-running without duplicates
  final Map<String, MeasurementResult> resultsMap = {};
  int currentCaseIndex = 0;

  // Threshold for determining if padding is consistent (low variance = consistent padding)
  static const double VARIANCE_THRESHOLD = 5.0;

  // Multi-theme support
  List<ThemeConfig> themesToMeasure = getThemes();
  int currentPhase = 1; // 1 = sizing measurements, 2 = theme sampling
  int currentThemeIndex = 0;
  // Map: themeName -> widgetType:style -> textStyle
  Map<String, Map<String, Map<String, dynamic>>> extractedThemes = {};
  // Map: themeName -> widgetType:style -> the frame drawn around the widget's page, per edge
  Map<String, Map<String, Map<String, double>>> extractedChrome = {};

  // Interactive controls state
  bool isPaused = ENABLE_INTERACTIVITY;
  bool isFinished = false;

  /// Where the generated Java goes.
  String outputDir = defaultSizeOutputDir;

  /// False for a re-emit from the committed model: it has no raw render boxes to dump under
  /// `build/`, and must not write the model it was just handed back over itself.
  bool isMeasuring = true;

  /// `widget.<expr>` that a widget's `computeSize` walks for its widest item, by fqn. Declared on
  /// the measurement cases, so it has to be carried for a re-emit that has none.
  final Map<String, String> itemsAccessorByFqn = {};

  /// Fqn of every widget that letters in its parent's font. Declared on the measurement cases, so
  /// it has to be carried for a re-emit that has none.
  final Set<String> fontFromParentFqns = {};

  /// Fqn of every widget that has a theme-sampling case, by simple name. A widget whose cases draw
  /// no text still gets a theme file, derived from this.
  final Map<String, String> themeCaseFqnByWidget = {};

  WidgetMeasurer();

  List<MeasurementResult> get results => resultsMap.values.toList();

  /// Themes in the order `getThemes()` declares them, which is the order the generated
  /// `get<Theme>Theme()` methods come out in. Map iteration order would instead make the emitted
  /// Java depend on the order the themes happened to reach the measurer, which a re-emit from the
  /// committed model cannot reproduce.
  Iterable<String> get themeOrder {
    final declared = themesToMeasure.map((t) => t.name).toList();
    return [
      ...declared,
      ...{
        ...extractedThemes.keys,
        ...extractedChrome.keys,
      }.where((n) => !declared.contains(n)),
    ];
  }

  void addTestCase(MeasurementCase testCase) {
    testCases.add(testCase);
    if (testCase.itemsAccessor != null) {
      itemsAccessorByFqn[testCase.fqn] = testCase.itemsAccessor!;
    }
    if (testCase.fontFromParent) fontFromParentFqns.add(testCase.fqn);
  }

  void addThemeCase(MeasurementCase testCase) {
    themeSamplingCases.add(testCase);
    themeCaseFqnByWidget[widgetName(testCase.fqn)] = testCase.fqn;
  }

  Widget buildCurrentCase(GlobalKey key) {
    if (currentPhase == 1) {
      // Phase 1: Regular sizing measurements
      if (currentCaseIndex >= testCases.length) {
        return Container();
      }
      return testCases[currentCaseIndex].buildWidget(key);
    } else {
      // Phase 2: Theme sampling
      if (currentCaseIndex >= themeSamplingCases.length) {
        return Container();
      }
      var tCase = themeSamplingCases[currentCaseIndex];
      tCase.name =
          "${widgetName(tCase.fqn)}_${tCase.style}_theme${getCurrentThemeName()}";
      return tCase.buildWidget(key);
    }
  }

  /// The theme the sizing phase renders under, which is the one the emitted constants describe.
  ///
  /// Some of what the Java needs is *declared* on the render side rather than measurable: the gap
  /// beside a tree item's icon, the width of its checkbox, the frame a bordered Table draws. Those
  /// are read off this theme and compiled into the Java, the same way measure_canvas.dart reads the
  /// ColorScheme — one declaration, so the side that measures and the side that draws cannot drift.
  ThemeData get sizingTheme => themesToMeasure.isEmpty
      ? ThemeData()
      : themesToMeasure.first.themeFactory();

  ThemeData getCurrentTheme() {
    if (themesToMeasure.isEmpty ||
        currentThemeIndex >= themesToMeasure.length) {
      return ThemeData();
    }
    return themesToMeasure[currentThemeIndex].themeFactory();
  }

  String getCurrentThemeName() {
    if (themesToMeasure.isEmpty ||
        currentThemeIndex >= themesToMeasure.length) {
      return '';
    }
    return themesToMeasure[currentThemeIndex].name;
  }

  /// A widget that decodes its image asynchronously shows a progress indicator until it resolves;
  /// measured before then, the case reads the placeholder's size instead of the image's.
  Future<void> _waitForPendingImages(GlobalKey key) async {
    for (var i = 0; i < 100; i++) {
      final element = key.currentContext as Element?;
      if (element == null || !_hasProgressIndicator(element)) return;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      WidgetsBinding.instance.scheduleFrame();
      await WidgetsBinding.instance.endOfFrame;
    }
    print('WARNING: an image was still loading when the case was measured');
  }

  bool _hasProgressIndicator(Element root) {
    var found = false;
    void visit(Element e) {
      if (found) return;
      if (e.widget is ProgressIndicator) {
        found = true;
        return;
      }
      e.visitChildren(visit);
    }

    root.visitChildren(visit);
    return found;
  }

  Future<void> measureCurrentCase(GlobalKey key) async {
    final testCasesList = currentPhase == 1 ? testCases : themeSamplingCases;

    if (currentCaseIndex >= testCasesList.length) {
      if (currentPhase == 1) {
        _finishPhase1();
      } else {
        _finishPhase2();
      }
      return;
    }

    if (testCasesList[currentCaseIndex].expectedComponents['image'] != null) {
      await _waitForPendingImages(key);
    }

    final renderBox = key.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) {
      print(
        'ERROR: Could not find render box for case ${testCasesList[currentCaseIndex].name}',
      );
      _nextCase(key);
      return;
    }

    final size = renderBox.size;
    final testCase = testCasesList[currentCaseIndex];

    final phaseLabel = currentPhase == 1
        ? 'SIZING'
        : 'THEME:${getCurrentThemeName()}';
    print('=== [$phaseLabel] Measuring: ${testCase.name} ===');
    print('Final size: $size');

    if (ENABLE_SCREENSHOTS) {
      await captureScreenshot(renderBox, testCase.fqn, testCase.name);
    }

    final hierarchy = <String, RenderBoxInfo>{};
    final rootInfo = _analyzeRenderBox(renderBox, 0);
    hierarchy['root'] = rootInfo;

    final discoveredComponents = _discoverComponents(
      rootInfo,
      testCase.expectedComponents,
    );

    print('Expected components: ${testCase.expectedComponents}');
    print('Discovered components: $discoveredComponents');

    if (currentPhase == 1) {
      // Phase 1: Store full results for sizing analysis (map allows re-running)
      final result = MeasurementResult(
        testCase.fqn,
        testCase.name,
        testCase.style,
        size,
        testCase.expectedComponents,
        discoveredComponents,
        hierarchy,
        testCase.useFontTheme,
      );
      resultsMap[testCase.name] = result;
    } else {
      // Phase 2: a widget measured for its chrome keeps the frame it drew under this theme, and
      // the tab it drew, if it has tabs.
      final page = discoveredComponents['page'];
      final chrome = {
        if (page is Map) ..._frameAround(page, size),
        ..._tabProbe(discoveredComponents),
      };
      if (chrome.isNotEmpty) {
        final widgetType = widgetName(testCase.fqn);
        extractedChrome.putIfAbsent(
          getCurrentThemeName(),
          () => {},
        )['$widgetType:${testCase.style}'] = chrome;
      }
      // Otherwise it keeps its TextStyle only
      if (discoveredComponents.containsKey('text')) {
        final textInfo = discoveredComponents['text'];
        if (textInfo['textStyle'] != null) {
          final textStyleMap = textInfo['textStyle'] as Map<String, dynamic>;

          // Use style from test case directly (no parsing needed)
          final widgetType = widgetName(testCase.fqn);
          final style = testCase.style;
          final key = '$widgetType:$style';

          final themeName = getCurrentThemeName();
          extractedThemes.putIfAbsent(themeName, () => {});
          final rawWeight = textStyleMap['fontWeight'] != null
              ? ((textStyleMap['fontWeight'] as int).clamp(0, 8) + 1) * 100
              : 400;
          final fontWeight = snapToSupportedWeight(rawWeight);
          final fontItalic =
              textStyleMap['fontStyle'] != null &&
              (textStyleMap['fontStyle'] as int) == FontStyle.italic.index;
          extractedThemes[themeName]![key] = {
            'fontFamily': textStyleMap['fontFamily'] ?? 'System',
            'fontSize': (textStyleMap['fontSize'] as double?)?.toInt() ?? 12,
            'fontWeight': fontWeight,
            'fontItalic': fontItalic,
            'height': textStyleMap['height'] as double? ?? 0.0,
          };

          print(
            '  Extracted TextStyle for $themeName/$key: ${extractedThemes[themeName]![key]}',
          );
        }
      }
    }

    print('Captured ${hierarchy.length} render box entries\n');

    _nextCase(key);

    // Check if we just completed the current phase (after incrementing index)
    if (currentCaseIndex >= testCasesList.length) {
      if (currentPhase == 1) {
        _finishPhase1();
      } else {
        _finishPhase2();
      }
    }
  }

  void _nextCase(GlobalKey key) {
    currentCaseIndex++;
  }

  bool hasMoreCases() {
    if (currentPhase == 1) {
      return currentCaseIndex < testCases.length;
    } else {
      return currentCaseIndex < themeSamplingCases.length;
    }
  }

  // Get all cases for the current phase (for dropdown)
  List<MeasurementCase> get currentPhaseCases {
    return currentPhase == 1 ? testCases : themeSamplingCases;
  }

  // Get total case count for current phase
  int get totalCasesInPhase {
    return currentPhaseCases.length;
  }

  // Get all cases across all phases (for unified dropdown)
  List<(int phase, int themeIdx, MeasurementCase case_)> get allCases {
    final result = <(int, int, MeasurementCase)>[];
    // Phase 1: sizing cases
    for (var c in testCases) {
      result.add((1, 0, c));
    }
    // Phase 2: theme sampling cases for each theme
    for (int t = 0; t < themesToMeasure.length; t++) {
      for (var c in themeSamplingCases) {
        result.add((2, t, c));
      }
    }
    return result;
  }

  // Get total case count across all phases
  int get totalAllCases {
    return testCases.length +
        (themeSamplingCases.length * themesToMeasure.length);
  }

  // Get current global index (across all phases)
  int get globalIndex {
    if (currentPhase == 1) {
      return currentCaseIndex;
    } else {
      return testCases.length +
          (currentThemeIndex * themeSamplingCases.length) +
          currentCaseIndex;
    }
  }

  // Navigate to previous case (across phases)
  void goToPrevious() {
    // Handle finished state - go to last valid case
    if (isFinished ||
        (currentPhase == 2 && currentThemeIndex >= themesToMeasure.length)) {
      currentPhase = 2;
      currentThemeIndex = themesToMeasure.length - 1;
      currentCaseIndex = themeSamplingCases.length - 1;
      isFinished = false;
      return;
    }

    if (currentCaseIndex > 0) {
      currentCaseIndex--;
    } else if (currentPhase == 2 && currentThemeIndex > 0) {
      // Go to previous theme's last case
      currentThemeIndex--;
      currentCaseIndex = themeSamplingCases.length - 1;
    } else if (currentPhase == 2 && currentThemeIndex == 0) {
      // Go back to phase 1's last case
      currentPhase = 1;
      currentCaseIndex = testCases.length - 1;
    }
    isFinished = false;
  }

  // Navigate to next case (across phases)
  void goToNext() {
    isFinished = false;
    if (currentPhase == 1) {
      if (currentCaseIndex < testCases.length - 1) {
        currentCaseIndex++;
      } else if (themeSamplingCases.isNotEmpty && themesToMeasure.isNotEmpty) {
        // Move to phase 2
        currentPhase = 2;
        currentThemeIndex = 0;
        currentCaseIndex = 0;
      }
    } else {
      if (currentCaseIndex < themeSamplingCases.length - 1) {
        currentCaseIndex++;
      } else if (currentThemeIndex < themesToMeasure.length - 1) {
        // Move to next theme
        currentThemeIndex++;
        currentCaseIndex = 0;
      }
      // At the very end, don't advance further
    }
  }

  // Jump to specific global index (across all phases)
  void goToGlobalIndex(int globalIdx) {
    if (globalIdx < 0) return;

    if (globalIdx < testCases.length) {
      // Phase 1
      currentPhase = 1;
      currentCaseIndex = globalIdx;
      isFinished = false;
    } else {
      // Phase 2
      final phase2Idx = globalIdx - testCases.length;
      if (themeSamplingCases.isEmpty) return;
      final themeIdx = phase2Idx ~/ themeSamplingCases.length;
      final caseIdx = phase2Idx % themeSamplingCases.length;

      if (themeIdx < themesToMeasure.length) {
        currentPhase = 2;
        currentThemeIndex = themeIdx;
        currentCaseIndex = caseIdx;
        isFinished = false;
      }
    }
  }

  // Toggle play/pause
  void togglePause() {
    isPaused = !isPaused;
  }

  // Reset to beginning of current phase
  void reset() {
    currentCaseIndex = 0;
    isFinished = false;
  }

  void _finishPhase1() {
    print('=== PHASE 1 COMPLETE (Sizing Analysis) ===');
    print('Total sizing cases measured: ${resultsMap.length}');

    // Analyze sizing and export (but don't generate themes yet)
    final analyses = _analyzeResultsByStyle();
    _exportSizingResults(analyses);

    // Check if we need Phase 2 (theme sampling)
    if (themesToMeasure.isNotEmpty && themeSamplingCases.isNotEmpty) {
      print('\n=== STARTING PHASE 2 (Theme Sampling) ===');
      print(
        'Themes to measure: ${themesToMeasure.map((t) => t.name).join(', ')}',
      );
      print('Sampling cases per theme: ${themeSamplingCases.length}');

      currentPhase = 2;
      currentThemeIndex = 0;
      currentCaseIndex = 0;

      // Phase 2 will be triggered by _MeasurementAppState detecting hasMoreCases() = true
    } else {
      // No theme sampling needed, finish immediately
      print('No theme sampling configured, measurements complete.');
      saveSizesModel();
      isFinished = true;
      if (!ENABLE_INTERACTIVITY) exit(0);
    }
  }

  void _finishPhase2() {
    print('=== Theme sampling complete for ${getCurrentThemeName()} ===');

    // Move to next theme
    currentThemeIndex++;

    if (currentThemeIndex < themesToMeasure.length) {
      // More themes to measure
      print('\n=== Switching to theme: ${getCurrentThemeName()} ===');
      currentCaseIndex = 0;
      // Continue Phase 2 with next theme
    } else {
      // All themes measured, finish
      _finishAllMeasurements();
    }
  }

  void _finishAllMeasurements() {
    print('\n=== ALL MEASUREMENTS COMPLETE ===');
    print('Total sizing cases: ${resultsMap.length}');
    print('Total themes sampled: ${extractedThemes.length}');

    // Now generate theme files from extractedThemes
    _exportThemeResults();
    saveSizesModel();

    isFinished = true;
    if (!ENABLE_INTERACTIVITY) exit(0);
  }

  /// What this run measured, in the shape [sizesModelPath] carries.
  ///
  /// The per-case sizes and the components discovered in them — not the constants derived from
  /// them. Deriving is pure arithmetic over exactly this, so it re-runs on the way back out and
  /// stays under the check: a fix to the analysis has to show up in the Java or the check fails.
  ///
  /// `renderBoxHierarchy` is the one thing left out. Only discovery reads it, discovery is what
  /// produced `discoveredComponents` here, and it is the bulk of a run's output.
  Map<String, dynamic> toSizesModel() {
    Object? jsonSafe(Object? v) {
      if (v == null || v is num || v is bool || v is String) return v;
      // An image probe is declared as a record of its nominal size.
      if (v is (int, int)) return [v.$1, v.$2];
      if (v is List) return v.map(jsonSafe).toList();
      if (v is Map) {
        return {for (final e in v.entries) '${e.key}': jsonSafe(e.value)};
      }
      return '$v';
    }

    final widgets = <String, dynamic>{};
    for (final m in results) {
      final entry =
          widgets.putIfAbsent(m.fqn, () {
                return <String, dynamic>{
                  if (itemsAccessorByFqn.containsKey(m.fqn))
                    'itemsAccessor': itemsAccessorByFqn[m.fqn],
                  if (fontFromParentFqns.contains(m.fqn))
                    'fontFromParent': true,
                  'cases': <dynamic>[],
                };
              })
              as Map<String, dynamic>;
      (entry['cases'] as List).add({
        'name': m.name,
        'style': m.style,
        'width': m.finalSize.width,
        'height': m.finalSize.height,
        'useFontTheme': m.useFontTheme,
        'expectedComponents': jsonSafe(m.expectedComponents),
        'discoveredComponents': jsonSafe(m.discoveredComponents),
      });
    }
    return {
      'version': sizesModelVersion,
      'widgets': widgets,
      'themeCaseFqnByWidget': themeCaseFqnByWidget,
      'themes': extractedThemes,
      'chrome': extractedChrome,
    };
  }

  /// Load [model] into this measurer so the emitters can run against it.
  void applySizesModel(Map<String, dynamic> model) {
    final version = model['version'];
    if (version != sizesModelVersion) {
      throw StateError(
        '$sizesModelPath is version $version, this tool writes '
        '$sizesModelVersion — re-run the measurement to rewrite it.',
      );
    }
    for (final widget in (model['widgets'] as Map).entries) {
      final fqn = widget.key as String;
      final entry = widget.value as Map;
      final itemsAccessor = entry['itemsAccessor'];
      if (itemsAccessor is String) itemsAccessorByFqn[fqn] = itemsAccessor;
      if (entry['fontFromParent'] == true) fontFromParentFqns.add(fqn);
      for (final c in (entry['cases'] as List).cast<Map>()) {
        final name = c['name'] as String;
        resultsMap[name] = MeasurementResult(
          fqn,
          name,
          c['style'] as String,
          Size((c['width'] as num).toDouble(), (c['height'] as num).toDouble()),
          Map<String, dynamic>.from(c['expectedComponents'] as Map),
          Map<String, dynamic>.from(c['discoveredComponents'] as Map),
          const {},
          c['useFontTheme'] as bool,
        );
      }
    }
    themeCaseFqnByWidget.addAll(
      Map<String, String>.from(model['themeCaseFqnByWidget'] as Map),
    );
    for (final theme in (model['themes'] as Map).entries) {
      extractedThemes[theme.key as String] = {
        for (final e in (theme.value as Map).entries)
          e.key as String: Map<String, dynamic>.from(e.value as Map),
      };
    }
    for (final theme in (model['chrome'] as Map).entries) {
      extractedChrome[theme.key as String] = {
        for (final e in (theme.value as Map).entries)
          e.key as String: {
            for (final f in (e.value as Map).entries)
              f.key as String: (f.value as num).toDouble(),
          },
      };
    }
  }

  /// Re-run the emitters alone, against a model a measurement run derived earlier.
  void emitFromSizesModel(Map<String, dynamic> model) {
    isMeasuring = false;
    applySizesModel(model);
    _exportSizingResults(_analyzeResultsByStyle());
    _exportThemeResults();
  }

  /// Merge what this run measured into the committed model.
  ///
  /// A per-widget run (`measure_button.dart`) measures a few widgets, so it replaces their entries
  /// and leaves every other widget's alone — overwriting would reduce the model to one widget and
  /// take the rest of the Java out of the check with it.
  void saveSizesModel({String path = sizesModelPath}) {
    if (!isMeasuring) return;
    final file = File(path);
    final fresh = toSizesModel();
    final merged = file.existsSync()
        ? mergeSizesModel(
            jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
            fresh,
          )
        : fresh;
    file.writeAsStringSync(_encodeSizesModel(merged));
    print('Updated: ${file.path}');
  }

  /// [fresh] on top of [committed]: the widgets this run measured replace their entries, every
  /// other widget's is kept.
  Map<String, dynamic> mergeSizesModel(
    Map<String, dynamic> committed,
    Map<String, dynamic> fresh,
  ) {
    if (committed['version'] != sizesModelVersion) return fresh;
    final widgets = Map<String, dynamic>.from(committed['widgets'] as Map)
      ..addAll(fresh['widgets'] as Map<String, dynamic>);
    final themeCases = Map<String, dynamic>.from(
      committed['themeCaseFqnByWidget'] as Map,
    )..addAll((fresh['themeCaseFqnByWidget'] as Map).cast<String, dynamic>());

    // A theme's entries are keyed `Widget:STYLE`. Every key of a re-measured widget is dropped
    // before the fresh ones go in, so each theme ends up holding exactly the styles this run found.
    final measuredWidgets = {
      for (final fqn in (fresh['widgets'] as Map).keys)
        widgetName(fqn as String),
      ...(fresh['themeCaseFqnByWidget'] as Map).keys.cast<String>(),
    };
    Map<String, dynamic> mergeByStyle(String section) {
      final out = <String, dynamic>{};
      for (final theme in (committed[section] as Map).entries) {
        out[theme.key as String] = {
          for (final e in (theme.value as Map).entries)
            if (!measuredWidgets.contains((e.key as String).split(':').first))
              e.key as String: e.value,
        };
      }
      for (final theme in (fresh[section] as Map).entries) {
        (out.putIfAbsent(theme.key as String, () => <String, dynamic>{})
                as Map<String, dynamic>)
            .addAll(Map<String, dynamic>.from(theme.value as Map));
      }
      return out;
    }

    return {
      'version': sizesModelVersion,
      'widgets': widgets,
      'themeCaseFqnByWidget': themeCases,
      'themes': mergeByStyle('themes'),
      'chrome': mergeByStyle('chrome'),
    };
  }

  /// Keys sorted at every level, so two runs that measured the same thing produce the same file
  /// and a merge shows only what actually moved.
  String _encodeSizesModel(Map<String, dynamic> model) {
    Object? sorted(Object? v) => v is Map
        ? {
            for (final k in v.keys.map((k) => k as String).toList()..sort())
              k: sorted(v[k]),
          }
        : v is List
        ? v.map(sorted).toList()
        : v;
    return '${JsonEncoder.withIndent('  ').convert(sorted(model))}\n';
  }

  void _exportSizingResults(List<WidgetAnalysis> analyses) {
    // Group analyses by FQN
    final byFqn = <String, List<WidgetAnalysis>>{};
    for (var analysis in analyses) {
      final fqn = analysis.measurements.first.fqn;
      byFqn.putIfAbsent(fqn, () => []).add(analysis);
    }

    // Generate per-widget JSON files and Java sizing files
    for (var entry in byFqn.entries) {
      final fqn = entry.key;
      final widgetAnalyses = entry.value;
      final widgetType = widgetName(fqn).toLowerCase();

      // Write per-widget JSON file
      if (isMeasuring) {
        final widgetJson = {
          'analyses': widgetAnalyses.map((a) => a.toJson()).toList(),
        };
        final json = JsonEncoder.withIndent('  ').convert(widgetJson);
        final file = File('./build/measurements_$widgetType.json');
        file.writeAsStringSync(json);
        print('Exported: ${file.path}');
      }

      // Generate Java sizing file
      _generateJavaWidgetSizes(fqn, widgetAnalyses);
    }

    print('\n======== SIZING ALGORITHMS BY STYLE ========\n');
    for (var analysis in analyses) {
      print(analysis.algorithm);
      print('Constants: ${analysis.derivedConstants}\n');
    }
  }

  void _exportThemeResults() {
    print('\n=== Generating Theme Files ===');

    // Group by widget type
    final byWidgetType = <String, Map<String, Map<String, dynamic>>>{};

    for (var themeName in themeOrder) {
      final stylesMap = extractedThemes[themeName];
      if (stylesMap == null) continue;

      for (var styleEntry in stylesMap.entries) {
        final key = styleEntry.key; // e.g., "label:HORIZONTAL"
        final textStyle = styleEntry.value;

        final parts = key.split(':');
        final widgetType = parts[0]; // e.g., "label"
        final style = parts[1]; // e.g., "HORIZONTAL"

        byWidgetType.putIfAbsent(widgetType, () => {});
        byWidgetType[widgetType]!.putIfAbsent(themeName, () => {});
        byWidgetType[widgetType]![themeName]![style] = textStyle;
      }
    }

    // Widget types that have theme sampling cases but no extracted text need a default theme with
    // TextStyle.def().
    final widgetTypesWithThemeCases = themeCaseFqnByWidget;

    // A widget measured for its chrome gets a theme of frames rather than of text styles.
    final chromeWidgetTypes = {
      for (final byStyle in extractedChrome.values)
        for (final key in byStyle.keys) key.split(':').first,
    };

    // Generate theme file per widget type
    for (var entry in byWidgetType.entries) {
      final widgetType = entry.key;
      final themesByStyle = entry.value;
      if (chromeWidgetTypes.contains(widgetType)) continue;

      // Get FQN from first result
      final fqn = results.firstWhere((r) => r.name.startsWith(widgetType)).fqn;

      _generateJavaWidgetThemeFromExtracted(fqn, widgetType, themesByStyle);
    }

    for (final widgetType in chromeWidgetTypes) {
      _generateJavaChromeTheme(widgetType);
    }

    // Generate default theme for widgets without text
    for (var entry in widgetTypesWithThemeCases.entries) {
      final widgetType = entry.key;
      final fqn = entry.value;

      if (!byWidgetType.containsKey(widgetType) &&
          !chromeWidgetTypes.contains(widgetType)) {
        print('Generating default theme for $widgetType (no text component)');
        _generateJavaWidgetThemeFromExtracted(fqn, widgetType, null);
      }
    }
  }

  RenderBoxInfo _analyzeRenderBox(
    RenderBox renderBox,
    int depth, {
    Offset? rootOrigin,
  }) {
    final type = renderBox.runtimeType.toString();
    final size = renderBox.size;

    Offset origin = Offset.zero;
    Offset offset = Offset.zero;
    if (renderBox.attached && renderBox.hasSize) {
      final global = renderBox.localToGlobal(Offset.zero);
      origin = rootOrigin ?? global;
      offset = global - origin;
    } else {
      origin = rootOrigin ?? Offset.zero;
    }

    EdgeInsetsGeometry? padding;
    EdgeInsets? border;
    EdgeInsets? margin;
    String? textContent;
    String? imageSource;
    String? sizeProbeName;

    if (renderBox is RenderSemanticsAnnotations) {
      final identifier = renderBox.properties.identifier;
      if (identifier != null && identifier.startsWith('sizeprobe:')) {
        sizeProbeName = identifier.substring('sizeprobe:'.length);
      }
    }

    String? creator;
    final debugCreator = renderBox.debugCreator;
    if (debugCreator is DebugCreator) {
      creator = debugCreator.element.debugGetCreatorChain(20);
    }

    if (renderBox is RenderPadding) {
      padding = renderBox.padding as EdgeInsetsGeometry?;
    }

    if (renderBox is RenderDecoratedBox) {
      final decoration = renderBox.decoration;
      if (decoration is BoxDecoration) {
        if (decoration.border != null) {
          final b = decoration.border!;
          border = EdgeInsets.only(
            left: (b as dynamic).left?.width ?? 0,
            top: (b as dynamic).top?.width ?? 0,
            right: (b as dynamic).right?.width ?? 0,
            bottom: (b as dynamic).bottom?.width ?? 0,
          );
        }
      }
    }

    TextStyle? textStyle;
    bool? softWrap;
    if (renderBox is RenderParagraph) {
      final inlineSpan = renderBox.text;
      textContent = inlineSpan.toPlainText();

      // Extract TextStyle from the TextSpan
      if (inlineSpan is TextSpan) {
        textStyle = inlineSpan.style;
        softWrap = renderBox.softWrap;
      }
    } else if (renderBox is RenderCachedText) {
      textContent = renderBox.text;
      textStyle = renderBox.style;
      softWrap = renderBox.softWrap;
    } else if (renderBox is RenderEditable) {
      // Handle TextField/TextFormField which use RenderEditable
      final inlineSpan = renderBox.text;
      if (inlineSpan != null) {
        textContent = inlineSpan.toPlainText();
        if (inlineSpan is TextSpan) {
          textStyle = inlineSpan.style;
        }
      }
    }

    if (type.contains('RenderImage')) {
      imageSource = 'image_found';
    }

    final children = <RenderBoxInfo>[];
    // Descend through render objects that are not boxes (a ListView's viewport reaches its rows
    // through a RenderSliver) — stopping at them would hide every scrolled child, which is where
    // a Tree keeps its rows.
    void collect(RenderObject node) {
      node.visitChildren((child) {
        if (child is RenderBox) {
          children.add(_analyzeRenderBox(child, depth + 1, rootOrigin: origin));
        } else {
          collect(child);
        }
      });
    }

    collect(renderBox);

    return RenderBoxInfo(
      type,
      size,
      depth,
      offset: offset,
      padding: padding,
      border: border,
      margin: margin,
      textContent: textContent,
      imageSource: imageSource,
      textStyle: textStyle,
      softWrap: softWrap,
      sizeProbeName: sizeProbeName,
      creator: creator,
      children: children,
    );
  }

  Map<String, dynamic> _discoverComponents(
    RenderBoxInfo root,
    Map<String, dynamic> expectedComponents,
  ) {
    final discovered = <String, dynamic>{};

    if (expectedComponents.containsKey('text')) {
      final expectedText = expectedComponents['text'];
      final textBox = _findTextBox(root, expectedText);
      if (textBox != null) {
        discovered['text'] = {
          'content': textBox.textContent,
          'width': textBox.size.width,
          'height': textBox.size.height,
          'softWrap': textBox.softWrap ?? false,
          if (textBox.textStyle != null)
            'textStyle': {
              'fontFamily': textBox.textStyle!.fontFamily,
              'fontSize': textBox.textStyle!.fontSize,
              'fontWeight': textBox.textStyle!.fontWeight?.index,
              'fontStyle': textBox.textStyle!.fontStyle?.index,
              'height': textBox.textStyle!.height ?? 0.0,
            },
        };
      }
    }

    if (expectedComponents.containsKey('image')) {
      final imageBox = _findImageBox(root);
      if (imageBox != null) {
        discovered['image'] = {
          'width': imageBox.size.width,
          'height': imageBox.size.height,
        };
      } else if (expectedComponents['image'] != null) {
        final img = expectedComponents['image'] as (int, int);
        // An unresolved image still occupies the slot the widget reserved for it. Only when no box
        // has the image's own size is it drawn at an icon size instead; any square leaf is a weaker
        // guess, since a check box's indicator is one too.
        final placeholder =
            _findBoxOfSize(root, Size(img.$1.toDouble(), img.$2.toDouble())) ??
            _findIconBox(root);
        if (placeholder != null) {
          discovered['image'] = {
            'width': placeholder.size.width,
            'height': placeholder.size.height,
          };
        } else {
          discovered['image'] = {
            'width': img.$1.toDouble(),
            'height': img.$2.toDouble(),
          };
        }
      }
    }

    final namedComponents = expectedComponents['named'];
    if (namedComponents is List) {
      for (final name in namedComponents) {
        final namedBox = _findNamedBox(root, name as String);
        if (namedBox != null) {
          discovered[name] = _probeJson(namedBox);
        }
      }
    }

    // Row geometry, found from the render tree itself rather than from markers the widget has to
    // carry for us: the rows of a row widget, and (for a Tree) the expander arrow in each.
    final rowWidget = expectedComponents['rowsOf'];
    if (rowWidget is String) {
      final header = _findNamedBox(root, 'header');
      final rows = _findRowBoxes(root, rowWidget, header);
      if (rows.isNotEmpty) {
        discovered['row'] = rows.map(_probeJson).toList();
        final expanders = rows
            .map(_findExpanderBox)
            .whereType<RenderBoxInfo>()
            .toList();
        if (expanders.isNotEmpty) {
          discovered['expander'] = expanders.map(_probeJson).toList();
        }
      }
      final borderWidth = _totalBorderWidth(root);
      if (borderWidth > 0) {
        discovered['frame'] = {
          'width': root.size.width,
          'height': root.size.height,
          'left': root.offset.dx,
          'top': root.offset.dy,
          'borderWidth': borderWidth,
        };
      }
    }

    // The area a container lays the page it shows out in. `Sizes.getClientArea` reserves exactly
    // this, so the two are one number on two sides, and a drift lays the page -- and everything
    // the page positions from its own client area -- off by that much.
    final pageWidget = expectedComponents['pageOf'];
    if (pageWidget is String) {
      final page = _findBoxCreatedBy(root, pageWidget);
      if (page != null) discovered['page'] = _probeJson(page);
    }

    // The tabs a CTabFolder draws, which is what Java has to size to answer which one a point is
    // over. A tab is assembled by the row rather than being a widget of its own, so it is found the
    // way the row itself holds on to one: the keyed subtree per tab, inside that row and nowhere
    // else. The item widget's own box is no use here - it is the label, without the padding and the
    // close button the folder draws around it.
    final tabRow = expectedComponents['tabsOf'];
    if (tabRow is String) {
      final row = _findBoxCreatedBy(root, tabRow);
      if (row != null) {
        final tabs = <RenderBoxInfo>[];
        _collectOutermostCreatedBy(row, 'KeyedSubtree', tabs, under: tabRow);
        if (tabs.isNotEmpty) discovered['tab'] = tabs.map(_probeJson).toList();
      }
      // The chevron the folder draws, which Java lays its chevron's ToolBar out as wide as.
      final chevron = _findBoxCreatedBy(root, CTabFolderImpl.chevronProbe);
      if (chevron != null) discovered['tabChevron'] = _probeJson(chevron);
    }

    // The headers of a bar sized from them, found through the widget that lays one out. The chevron
    // is the last icon in a header: an image, when there is one, comes before the label.
    final headerWidget = expectedComponents['headersOf'];
    if (headerWidget is String) {
      final headers = <RenderBoxInfo>[];
      _collectOutermostCreatedBy(root, headerWidget, headers);
      if (headers.isNotEmpty) {
        discovered['header'] = headers.map(_probeJson).toList();
        final icons = <RenderBoxInfo>[];
        _collectOutermostCreatedBy(headers.first, 'Icon', icons);
        if (icons.isNotEmpty) discovered['chevron'] = _probeJson(icons.last);
      }
    }

    return discovered;
  }

  /// The laid-out rows of a row widget, outermost box per row, top to bottom.
  ///
  /// Two shapes, because the two widgets build rows differently and neither needs to know this
  /// tool exists: a Tree renders each row as its own `{Widget}ItemSwt`, while a Table builds one
  /// Flutter `Table` whose cells are the rows (its items are not widgets of their own). The
  /// header is excluded — it is a row of the same `Table`.
  List<RenderBoxInfo> _findRowBoxes(
    RenderBoxInfo root,
    String rowWidget,
    RenderBoxInfo? header,
  ) {
    final byWidget = <RenderBoxInfo>[];
    void collectOutermost(RenderBoxInfo box) {
      if (identical(box, header)) return;
      if (box.createdBy(rowWidget)) {
        byWidget.add(box);
        return; // outermost box of the row; its children are the row's parts
      }
      for (final child in box.children) {
        collectOutermost(child);
      }
    }

    collectOutermost(root);
    if (byWidget.isNotEmpty) {
      byWidget.sort((a, b) => a.offset.dy.compareTo(b.offset.dy));
      return byWidget;
    }

    // Table: take the first cell of each row of the body's RenderTable.
    final tables = <RenderBoxInfo>[];
    void collectTables(RenderBoxInfo box) {
      if (identical(box, header)) return;
      if (box.type.contains('RenderTable')) tables.add(box);
      for (final child in box.children) {
        collectTables(child);
      }
    }

    collectTables(root);
    if (tables.isEmpty) return const [];
    final cells = <double, RenderBoxInfo>{};
    for (final cell in tables.first.children) {
      final existing = cells[cell.offset.dy];
      if (existing == null || cell.offset.dx < existing.offset.dx) {
        cells[cell.offset.dy] = cell;
      }
    }
    final tops = cells.keys.toList()..sort();
    return [for (final top in tops) cells[top]!];
  }

  /// The expand/collapse arrow inside a row: the first square icon box in it. A widget without
  /// one (a Table, or a leaf row) simply yields none.
  RenderBoxInfo? _findExpanderBox(RenderBoxInfo row) {
    if (row.createdBy('Icon') &&
        row.size.width > 0 &&
        row.size.width == row.size.height) {
      return row;
    }
    for (final child in row.children) {
      final found = _findExpanderBox(child);
      if (found != null) return found;
    }
    return null;
  }

  Map<String, dynamic> _probeJson(RenderBoxInfo box) {
    final paddingVertical = _firstPaddingVertical(box);
    final paddingHorizontal = _firstPaddingHorizontal(box);
    final borderWidth = _firstBorderWidth(box);
    return {
      'width': box.size.width,
      'height': box.size.height,
      'left': box.offset.dx,
      'top': box.offset.dy,
      // The padding inside a probed box is the part of its height that is *not* text. A widget
      // whose rows grow with the font needs it as a constant, with the text measured in Java.
      if (paddingVertical != null) 'paddingVertical': paddingVertical,
      // The horizontal counterpart, for a widget that has to size itself to its widest item:
      // the text is measured in Java, the cell's own inset is this constant.
      if (paddingHorizontal != null) 'paddingHorizontal': paddingHorizontal,
      if (borderWidth != null) 'borderWidth': borderWidth,
    };
  }

  /// The first padding that insets anything: a zero Padding a wrapper adds is not the box's own.
  double? _firstPaddingVertical(RenderBoxInfo box) {
    final padding = box.padding;
    if (padding is EdgeInsets && padding != EdgeInsets.zero) return padding.vertical;
    for (final child in box.children) {
      final found = _firstPaddingVertical(child);
      if (found != null) return found;
    }
    return null;
  }

  double? _firstPaddingHorizontal(RenderBoxInfo box) {
    final padding = box.padding;
    if (padding is EdgeInsets && padding != EdgeInsets.zero) return padding.horizontal;
    for (final child in box.children) {
      final found = _firstPaddingHorizontal(child);
      if (found != null) return found;
    }
    return null;
  }

  /// Every border between a widget's bounds and its content, summed: a control with SWT.BORDER
  /// nests the generic frame and its own, and both inset what it can draw rows in.
  double _totalBorderWidth(RenderBoxInfo box) {
    final border = box.border;
    final own = (border != null && border.left > 0) ? border.left : 0.0;
    var deepest = 0.0;
    for (final child in box.children) {
      final found = _totalBorderWidth(child);
      if (found > deepest) deepest = found;
    }
    return own + deepest;
  }

  double? _firstBorderWidth(RenderBoxInfo box) {
    final border = box.border;
    if (border != null && border.left > 0) return border.left;
    for (final child in box.children) {
      final found = _firstBorderWidth(child);
      if (found != null) return found;
    }
    return null;
  }

  RenderBoxInfo? _findNamedBox(RenderBoxInfo box, String name) {
    if (box.sizeProbeName == name) {
      return box;
    }

    for (var child in box.children) {
      final found = _findNamedBox(child, name);
      if (found != null) return found;
    }

    return null;
  }

  /// The outermost box built by [widget], found from the render tree itself rather than from a
  /// marker the widget has to carry — the same way rows are located.
  /// Every box created by [widget], outermost only: once one matches, its children are its parts.
  /// With [under], only a [widget] that sits below that one: a [widget] wrapping [under] is in the
  /// creator chain of every box inside it.
  void _collectOutermostCreatedBy(
    RenderBoxInfo box,
    String widget,
    List<RenderBoxInfo> into, {
    String? under,
  }) {
    if (under == null ? box.createdBy(widget) : box.createdBelow(widget, under)) {
      into.add(box);
      return;
    }
    for (final child in box.children) {
      _collectOutermostCreatedBy(child, widget, into, under: under);
    }
  }

  RenderBoxInfo? _findBoxCreatedBy(RenderBoxInfo box, String widget) {
    if (box.createdBy(widget)) return box;
    for (final child in box.children) {
      final found = _findBoxCreatedBy(child, widget);
      if (found != null) return found;
    }
    return null;
  }

  void _collectNamedBoxes(
    RenderBoxInfo box,
    String name,
    List<RenderBoxInfo> into,
  ) {
    if (box.sizeProbeName == name) into.add(box);
    for (var child in box.children) {
      _collectNamedBoxes(child, name, into);
    }
  }

  RenderBoxInfo? _findTextBox(RenderBoxInfo box, String expectedText) {
    if (box.textContent != null && box.textContent == expectedText) {
      return box;
    }

    for (var child in box.children) {
      final found = _findTextBox(child, expectedText);
      if (found != null) return found;
    }

    return null;
  }

  RenderBoxInfo? _findImageBox(RenderBoxInfo box) {
    if (box.imageSource != null) {
      return box;
    }

    for (var child in box.children) {
      final found = _findImageBox(child);
      if (found != null) return found;
    }

    return null;
  }

  // A box holding text is not an image slot: an Icon glyph (a drop-down arrow) can have the
  // image's size.
  RenderBoxInfo? _findBoxOfSize(RenderBoxInfo box, Size size) {
    if ((box.size.width - size.width).abs() < 0.5 &&
        (box.size.height - size.height).abs() < 0.5 &&
        !_containsText(box)) {
      return box;
    }
    for (var child in box.children) {
      final found = _findBoxOfSize(child, size);
      if (found != null) return found;
    }
    return null;
  }

  bool _containsText(RenderBoxInfo box) =>
      box.textContent != null || box.children.any(_containsText);

  // Finds an icon-sized placeholder: a square leaf box (FutureBuilder SizedBox fallback for icon images).
  RenderBoxInfo? _findIconBox(RenderBoxInfo box) {
    if (box.imageSource == null &&
        box.size.width == box.size.height &&
        box.size.width > 0 &&
        box.children.isEmpty) {
      return box;
    }
    for (var child in box.children) {
      final found = _findIconBox(child);
      if (found != null) return found;
    }
    return null;
  }

  List<WidgetAnalysis> _analyzeResultsByStyle() {
    final groupedResults = <String, List<MeasurementResult>>{};

    for (var result in results) {
      // Use the style field directly instead of parsing from name
      final widgetType = widgetName(result.fqn);
      final style = result.style;
      final key = '$widgetType:$style';
      groupedResults.putIfAbsent(key, () => []).add(result);
    }

    final analyses = <WidgetAnalysis>[];
    for (var entry in groupedResults.entries) {
      final parts = entry.key.split(':');
      final widgetType = parts[0];
      final style = parts[1];
      final styleResults = entry.value;

      print(
        'Analyzing $widgetType:${style.toUpperCase()} (${styleResults.length} cases)',
      );
      final analysis = _analyzeResultsForStyle(widgetType, style, styleResults);
      analyses.add(analysis);
    }

    return analyses;
  }

  WidgetAnalysis _analyzeResultsForStyle(
    String widgetType,
    String style,
    List<MeasurementResult> styleResults,
  ) {
    final constants = <String, dynamic>{};

    // How much of the size it was given does the image actually take? Answered by how the widget's
    // width responds to a larger image: cases that differ only in the image share a text width, so
    // the slope across two image sizes says it. 1 means the image is laid out at the size it was
    // given; 0 means it was not laid out at all, and the extra width is only the gap beside it.
    //
    // This has to be measured rather than assumed, because `_discoverComponents` reports the size
    // the case *asked* for when it finds no image box. Subtracting that nominal width from a width
    // that never contained it is what used to derive a negative image spacing.
    final slopes = <double>[];
    final byTextWidth = <double, List<MeasurementResult>>{};
    for (final r in styleResults) {
      final text = r.discoveredComponents['text'];
      final image = r.discoveredComponents['image'];
      if (text is! Map || image is! Map) continue;
      byTextWidth
          .putIfAbsent((text['width'] as num).toDouble(), () => [])
          .add(r);
    }
    for (final group in byTextWidth.values) {
      for (final a in group) {
        for (final b in group) {
          final aw = ((a.discoveredComponents['image'] as Map)['width'] as num)
              .toDouble();
          final bw = ((b.discoveredComponents['image'] as Map)['width'] as num)
              .toDouble();
          if (bw - aw < 1) continue;
          slopes.add((b.finalSize.width - a.finalSize.width) / (bw - aw));
        }
      }
    }
    // Every pair, not the first one: a case whose image had not resolved by the time it was
    // measured reads as its own slope, and one of those must not decide the answer.
    final imageWidthSlope = _median(slopes);
    // Only the two ends are conclusive; a slope in between is left to the arithmetic below rather
    // than guessed at.
    final imageRendersNothing =
        imageWidthSlope != null && imageWidthSlope.abs() < 0.1;

    double? minWidth;
    double? minHeight;
    // The smallest case of all, including ones that drew nothing. Only the image heuristics below
    // read it; it is kept separate from the floor emitted into the Java so that excluding a
    // drew-nothing case from one does not silently move the other.
    double? smallestHeight;
    for (var result in styleResults) {
      if (smallestHeight == null || result.finalSize.height < smallestHeight) {
        smallestHeight = result.finalSize.height;
      }
      // A case given an image the widget never laid out, with no text to lay out either, measured
      // the widget's padding and nothing else. That is not a floor for one that shows content.
      if (imageRendersNothing &&
          !result.discoveredComponents.containsKey('text') &&
          result.discoveredComponents.containsKey('image')) {
        continue;
      }
      if (minWidth == null || result.finalSize.width < minWidth) {
        minWidth = result.finalSize.width;
      }
      if (minHeight == null || result.finalSize.height < minHeight) {
        minHeight = result.finalSize.height;
      }
    }

    constants['minWidth'] = minWidth;
    constants['minHeight'] = minHeight;
    final defaultLength = barWidgetDefaultLength[widgetType]?.toDouble();
    if (defaultLength != null) {
      constants[style.split('|').contains('VERTICAL')
              ? 'minHeight'
              : 'minWidth'] =
          defaultLength;
    }

    // Extract TextStyle from cases that have useFontTheme=true
    // Only consider results where useFontTheme is true
    final resultsWithFontTheme = styleResults
        .where((r) => r.useFontTheme)
        .toList();

    Map<String, dynamic>? textStyleMap;
    if (resultsWithFontTheme.isNotEmpty) {
      for (var result in resultsWithFontTheme) {
        if (result.discoveredComponents.containsKey('text')) {
          final textInfo = result.discoveredComponents['text'];
          if (textInfo['textStyle'] != null) {
            textStyleMap = textInfo['textStyle'] as Map<String, dynamic>;
            break;
          }
        }
      }
      if (textStyleMap != null) {
        final rawWeight = textStyleMap['fontWeight'] != null
            ? ((textStyleMap['fontWeight'] as int).clamp(0, 8) + 1) * 100
            : 400;
        final fontWeight = snapToSupportedWeight(rawWeight);
        final fontItalic =
            textStyleMap['fontStyle'] != null &&
            (textStyleMap['fontStyle'] as int) == FontStyle.italic.index;
        constants['textStyle'] = {
          'fontFamily': textStyleMap['fontFamily'] ?? 'System',
          'fontSize': (textStyleMap['fontSize'] as double?)?.toInt() ?? 12,
          'fontWeight': fontWeight,
          'fontItalic': fontItalic,
          'height': textStyleMap['height'] as double? ?? 0.0,
        };
      }
    }

    // Check if empty text affects sizing (e.g., Label measures empty text "", Button CHECK/RADIO have indicator padding)
    // This is true if: the expected text was empty AND either:
    //   1. Empty text was discovered (widget renders empty text), OR
    //   2. Widget size indicates a fixed element like checkbox/radio indicator is present
    bool emptyTextAffectsSizing = false;
    for (var result in styleResults) {
      // Check if this was an empty text test case
      if (result.expectedComponents.containsKey('text')) {
        final expectedText = result.expectedComponents['text'] as String?;
        if (expectedText != null && expectedText.isEmpty) {
          // Empty text was expected
          if (result.discoveredComponents.containsKey('text')) {
            // Text was discovered even when empty - definitely affects sizing (e.g., Label)
            emptyTextAffectsSizing = true;
            break;
          }
        }
      }
    }
    constants['emptyTextAffectsSizing'] = emptyTextAffectsSizing;

    // Determine if this is a VERTICAL style (affects code generation due to dimension swap)
    final isVerticalStyle = style.toUpperCase() == 'VERTICAL';
    constants['isVerticalStyle'] = isVerticalStyle;

    // Analyze padding from text-only cases (clean baseline)
    final paddingTextOnly = <String, dynamic>{};

    for (var result in styleResults) {
      if (result.discoveredComponents.containsKey('text') &&
          !result.discoveredComponents.containsKey('image')) {
        final textInfo = result.discoveredComponents['text'];
        var textWidth = textInfo['width'] as double;
        var textHeight = textInfo['height'] as double;

        // For VERTICAL labels, text is rotated, so swap dimensions
        final isVertical = style.toUpperCase() == 'VERTICAL';
        if (isVertical) {
          final temp = textWidth;
          textWidth = textHeight;
          textHeight = temp;
        }

        // Text-only: padding = finalSize - textSize
        paddingTextOnly[result.name] = {
          'horizontalExtra': result.finalSize.width - textWidth,
          'verticalExtra': result.finalSize.height - textHeight,
        };
      }
    }

    final paddingAnalysis = paddingTextOnly;

    if (paddingAnalysis.isNotEmpty) {
      final horizontalExtras = paddingAnalysis.values
          .map((v) => v['horizontalExtra'] as double)
          .toList();
      final verticalExtras = paddingAnalysis.values
          .map((v) => v['verticalExtra'] as double)
          .toList();

      final avgHorizontal =
          horizontalExtras.reduce((a, b) => a + b) / horizontalExtras.length;
      final avgVertical =
          verticalExtras.reduce((a, b) => a + b) / verticalExtras.length;

      constants['horizontalPadding'] = avgHorizontal;
      constants['verticalPadding'] = avgVertical;
      constants['paddingVariance'] = {
        'horizontal':
            horizontalExtras
                .map((e) => (e - avgHorizontal).abs())
                .reduce((a, b) => a + b) /
            horizontalExtras.length,
        'vertical':
            verticalExtras
                .map((e) => (e - avgVertical).abs())
                .reduce((a, b) => a + b) /
            verticalExtras.length,
      };
    } else {
      // No text component found - widget has constant size
      constants['horizontalPadding'] = 0.0;
      constants['verticalPadding'] = 0.0;
      constants['paddingVariance'] = null; // Indicates constant-size widget
    }

    // Analyze image contribution if images are present
    final imageAnalysis = <String, dynamic>{};
    for (var result in styleResults) {
      if (result.discoveredComponents.containsKey('image')) {
        final imageInfo = result.discoveredComponents['image'];
        final imageWidth = imageInfo['width'];
        final imageHeight = imageInfo['height'];

        imageAnalysis[result.name] = {
          'imageWidth': imageWidth,
          'imageHeight': imageHeight,
          'finalWidth': result.finalSize.width,
          'finalHeight': result.finalSize.height,
        };
      }
    }

    if (imageAnalysis.isNotEmpty) {
      // Check if image affects widget size by comparing cases with and without images
      final withImage = imageAnalysis.values.toList();
      final avgImageWidth =
          withImage
              .map((v) => v['imageWidth'] as double)
              .reduce((a, b) => a + b) /
          withImage.length;
      final avgImageHeight =
          withImage
              .map((v) => v['imageHeight'] as double)
              .reduce((a, b) => a + b) /
          withImage.length;

      // Simple heuristic: if any widget with image is significantly larger than minWidth/minHeight, image affects size
      final maxWidthWithImage = withImage
          .map((v) => v['finalWidth'] as double)
          .reduce((a, b) => a > b ? a : b);
      final maxHeightWithImage = withImage
          .map((v) => v['finalHeight'] as double)
          .reduce((a, b) => a > b ? a : b);

      final imageAffectsWidth =
          (maxWidthWithImage - minWidth!) > avgImageWidth * 0.5;
      final imageAffectsHeight =
          (maxHeightWithImage - smallestHeight!) > avgImageHeight * 0.5;

      // Analyze layout orientation for cases with both text and image
      String? imageLayout; // 'horizontal', 'vertical', or null
      double? imageSpacing;
      bool? imageUsesMax; // true if height uses MAX, false if uses SUM
      final horizontalSpacings = <double>[];
      final verticalSpacings = <double>[];

      for (var result in styleResults) {
        if (result.discoveredComponents.containsKey('text') &&
            result.discoveredComponents.containsKey('image')) {
          final textInfo = result.discoveredComponents['text'];
          final imageInfo = result.discoveredComponents['image'];
          var textWidth = textInfo['width'] as double;
          var textHeight = textInfo['height'] as double;
          final imageWidth = imageInfo['width'];
          final imageHeight = imageInfo['height'];
          final finalWidth = result.finalSize.width;
          final finalHeight = result.finalSize.height;

          // For VERTICAL labels, text is rotated 90°, so swap width/height
          final isVertical = style.toUpperCase() == 'VERTICAL';
          if (isVertical) {
            final temp = textWidth;
            textWidth = textHeight;
            textHeight = temp;
          }

          // Get padding from constants (already calculated from text-only cases)
          final hPad = constants['horizontalPadding'] as double;
          final vPad = constants['verticalPadding'] as double;

          // Analyze width: finalWidth = textWidth + imageWidth + spacing + hPad
          final widthForComponents = finalWidth - hPad;
          final widthSpacing =
              widthForComponents -
              textWidth -
              (imageRendersNothing ? 0 : imageWidth);

          // Analyze height: could be MAX(text, image) + vPad OR textHeight + imageHeight + spacing + vPad
          final heightForComponents = finalHeight - vPad;
          final maxHeight = textHeight > imageHeight ? textHeight : imageHeight;
          final sumHeight = textHeight + imageHeight;

          final diffFromMax = (heightForComponents - maxHeight).abs();
          final diffFromSum = (heightForComponents - sumHeight).abs();

          if (diffFromMax < 5) {
            horizontalSpacings.add(widthSpacing);
          } else if (diffFromSum < 5) {
            verticalSpacings.add(heightForComponents - sumHeight);
          }
        }
      }
      // The layout the cases mostly agree on, and the median of what they measured for it — for
      // the same reason the slope above takes every pair: one unresolved image must not set it.
      if (horizontalSpacings.length >= verticalSpacings.length &&
          horizontalSpacings.isNotEmpty) {
        imageLayout = 'horizontal';
        imageSpacing = _median(horizontalSpacings);
        imageUsesMax = true;
      } else if (verticalSpacings.isNotEmpty) {
        imageLayout = 'vertical';
        imageSpacing = _median(verticalSpacings);
        imageUsesMax = false;
      }
      print(
        '  Layout analysis: $imageLayout, spacing=$imageSpacing '
        '(${horizontalSpacings.length} horizontal / ${verticalSpacings.length} vertical cases)',
      );

      constants['imageAffectsWidth'] = imageAffectsWidth;
      constants['imageAffectsHeight'] = imageAffectsHeight;
      constants['imageLayout'] =
          imageLayout ?? 'horizontal'; // default to horizontal
      constants['imageSpacing'] = imageSpacing ?? 0.0;
      constants['imageUsesMax'] = imageUsesMax ?? true; // default to MAX

      // Detect icon-type image: image width ≈ text height for all cases (image renders at fontSize).
      bool isIconImage = false;
      bool isFixedIconSize = false;
      double fixedIconWidth = 16.0;
      final iconPairs = styleResults
          .where(
            (r) =>
                r.discoveredComponents.containsKey('image') &&
                r.discoveredComponents.containsKey('text'),
          )
          .toList();
      if (iconPairs.isNotEmpty) {
        int iconCount = 0;
        for (var r in iconPairs) {
          final imgW = r.discoveredComponents['image']!['width'] as double;
          final txtH = r.discoveredComponents['text']!['height'] as double;
          if (txtH > 0 && (imgW / txtH - 1.0).abs() < 0.3) iconCount++;
        }
        isIconImage = iconCount >= iconPairs.length * 0.5;

        if (isIconImage) {
          // Distinguish font-scaled icons (TableItem) from fixed-size ones (TreeItem) by checking whether image width varies across discovered font sizes.
          final byFontSize = <int, List<double>>{};
          for (var r in iconPairs) {
            final imgW = r.discoveredComponents['image']!['width'] as double;
            final fontSize =
                (r.discoveredComponents['text']!['textStyle']?['fontSize']
                        as double?)
                    ?.round();
            if (fontSize != null) {
              byFontSize.putIfAbsent(fontSize, () => []).add(imgW);
            }
          }
          if (byFontSize.length > 1) {
            final avgByFontSize = byFontSize.map(
              (k, v) => MapEntry(k, v.reduce((a, b) => a + b) / v.length),
            );
            final widths = avgByFontSize.values.toList();
            final maxW = widths.reduce((a, b) => a > b ? a : b);
            final minW = widths.reduce((a, b) => a < b ? a : b);
            if ((maxW - minW).abs() < 2.0) {
              isFixedIconSize = true;
              fixedIconWidth = widths.reduce((a, b) => a + b) / widths.length;
            }
          }
        }
      }
      // The size this style draws its image at whatever the image it was given, or null when it
      // follows the image: the rendered size holds across images of different sizes, and fonts.
      // A widget's image is a fixed icon only when every style showing one agrees (see
      // _fixedIconByImage); one style's glyph alone (a check box) says nothing about its image.
      if (!isIconImage) {
        final rendered = <double>[];
        final requested = <double>{};
        for (final r in styleResults) {
          final image = r.discoveredComponents['image'];
          final nominal = _nominalImageWidth(r.expectedComponents['image']);
          if (image is! Map || nominal == null) continue;
          rendered.add((image['width'] as num).toDouble());
          requested.add(nominal);
        }
        if (requested.length > 1 &&
            rendered.reduce(max) - rendered.reduce(min) < 2.0) {
          constants['fixedIconByImage'] = _median(rendered);
        }
      }
      constants['isIconImage'] = isIconImage;
      constants['isFixedIconSize'] = isFixedIconSize;
      constants['fixedIconWidth'] = fixedIconWidth;
      if (isIconImage) {
        print(
          isFixedIconSize
              ? '  Icon-type image detected (fixed size ≈ $fixedIconWidth, independent of font)'
              : '  Icon-type image detected (size ≈ fontSize)',
        );
      }

      if (imageAffectsWidth || imageAffectsHeight) {
        print(
          '  Image affects sizing: width=$imageAffectsWidth, height=$imageAffectsHeight, layout=$imageLayout, spacing=$imageSpacing, usesMax=$imageUsesMax',
        );
      }
    } else {
      constants['imageAffectsWidth'] = false;
      constants['imageAffectsHeight'] = false;
      constants['imageLayout'] = null;
      constants['imageSpacing'] = 0.0;
      constants['imageUsesMax'] = true;
      constants['isIconImage'] = false;
    }

    final softWrapCount = styleResults
        .where((r) => r.discoveredComponents['text']?['softWrap'] == true)
        .length;
    // A style that declares WRAP wraps at the width it is given, even where the probe finds no
    // soft-wrapping Text: a Text draws an EditableText, whose wrapping it does not see.
    final declaresWrap = style.toUpperCase().split('|').contains('WRAP');
    constants['wrapsMode'] = declaresWrap
        ? 'whenWrapStyle'
        : softWrapCount == 0
        ? 'none'
        : softWrapCount == styleResults.length
        ? 'always'
        : 'whenWrapStyle';

    final algorithm = _deriveAlgorithm(widgetType, style, constants);

    // Capitalize widget type for display (e.g., "btn" -> "Button")
    final capitalizedWidgetType =
        widgetType[0].toUpperCase() + widgetType.substring(1);
    return WidgetAnalysis(
      '${capitalizedWidgetType}-${style.toUpperCase()}',
      styleResults,
      constants,
      algorithm,
    );
  }

  String _deriveAlgorithm(
    String widgetType,
    String style,
    Map<String, dynamic> constants,
  ) {
    final capitalizedWidgetType =
        widgetType[0].toUpperCase() + widgetType.substring(1);
    final buffer = StringBuffer();
    buffer.writeln(
      '${style.toUpperCase()} $capitalizedWidgetType sizing algorithm (inferred):',
    );

    final paddingVariance = constants['paddingVariance'];

    // Check if this is a constant-size widget (no text component)
    if (paddingVariance == null) {
      buffer.writeln('width = ${constants['minWidth']}');
      buffer.writeln('  ↳ Constant-size widget (no text component)');
      buffer.writeln('height = ${constants['minHeight']}');
      buffer.writeln('  ↳ Constant-size widget (no text component)');
      buffer.writeln('');

      // Set flags for code generation
      constants['useHorizontalPadding'] = false;
      constants['useVerticalPadding'] = false;
      constants['isConstantSize'] = true;

      return buffer.toString();
    }

    // Widget has text component - analyze padding variance
    final varianceMap = paddingVariance as Map<String, dynamic>;
    final horizontalVariance = varianceMap['horizontal'] as double;
    final verticalVariance = varianceMap['vertical'] as double;

    final bool useHorizontalPadding = horizontalVariance < VARIANCE_THRESHOLD;
    final bool useVerticalPadding = verticalVariance < VARIANCE_THRESHOLD;
    constants['useHorizontalPadding'] = useHorizontalPadding;
    constants['useVerticalPadding'] = useVerticalPadding;
    constants['isConstantSize'] = false;

    if (useHorizontalPadding) {
      buffer.writeln(
        'width = max(textWidth + ${constants['horizontalPadding']}, ${constants['minWidth']})',
      );
      buffer.writeln(
        '  ↳ Horizontal padding is CONSISTENT (variance: ${horizontalVariance.toStringAsFixed(2)})',
      );
    } else {
      buffer.writeln('width = max(textWidth, ${constants['minWidth']})');
      buffer.writeln(
        '  ↳ Horizontal padding is VARIABLE (variance: ${horizontalVariance.toStringAsFixed(2)}), not adding to textWidth',
      );
    }

    if (useVerticalPadding) {
      buffer.writeln(
        'height = max(textHeight + ${constants['verticalPadding']}, ${constants['minHeight']})',
      );
      buffer.writeln(
        '  ↳ Vertical padding is CONSISTENT (variance: ${verticalVariance.toStringAsFixed(2)})',
      );
    } else {
      buffer.writeln('height = max(textHeight, ${constants['minHeight']})');
      buffer.writeln(
        '  ↳ Vertical padding is VARIABLE (variance: ${verticalVariance.toStringAsFixed(2)}), not adding to textHeight',
      );
    }

    // buffer.writeln('');
    return buffer.toString();
  }

  void _generateJavaWidgetSizes(String fqn, List<WidgetAnalysis> analyses) {
    // Extract simple class name from FQN (e.g., "Button" from "org.eclipse.swt.widgets.Button")
    final widgetType = widgetName(fqn);

    // A row widget (Tree, Table) does not size itself from its own text — it fills what it is
    // given — so the "constant-size widget" inference below reduces it to the measurement window.
    // What Java needs from these is the row geometry it cannot ask Flutter for synchronously.
    // Keyed on the probes the measurement actually produced, not on the class name.
    if (_hasRowGeometry(analyses)) {
      _generateJavaRowWidgetSizes(fqn, analyses);
      return;
    }

    // A bar sized from its item headers: what Java needs is what a header adds to its label.
    if (_hasHeaderGeometry(analyses)) {
      _generateJavaHeaderBarSizes(fqn, analyses);
      return;
    }

    // A container measured for its chrome reports where it put its page, not how big it wants to
    // be. What Java needs from it are the insets it has to reserve, not a computeSize.
    if (_hasClientAreaGeometry(analyses)) {
      _generateJavaClientAreaSizes(fqn, analyses);
      return;
    }

    final buffer = StringBuffer();

    // Extract package and class name to create DartClassName import
    final lastDotIndex = fqn.lastIndexOf('.');
    final packageName = fqn.substring(0, lastDotIndex);
    final className = fqn.substring(lastDotIndex + 1);
    final dartFqn = '$packageName.Dart$className';

    // Check if any analysis uses images
    final hasAnyImageSupport = analyses.any(
      (a) =>
          a.derivedConstants['imageAffectsWidth'] == true ||
          a.derivedConstants['imageAffectsHeight'] == true,
    );

    buffer.writeln('package dev.equo.swt.size;');
    buffer.writeln();
    buffer.writeln('import dev.equo.swt.Config;');
    buffer.writeln('import dev.equo.swt.FontMetricsUtil;');
    final fixedIconByImage = _fixedIconByImage(analyses);
    final isIconImageWidget =
        hasAnyImageSupport &&
        (fixedIconByImage != null ||
            analyses.any((a) => a.derivedConstants['isIconImage'] == true));
    final isFixedIconSizeWidget =
        isIconImageWidget &&
        (fixedIconByImage != null ||
            analyses.any((a) => a.derivedConstants['isFixedIconSize'] == true));
    final fixedIconWidthValue = !isFixedIconSizeWidget
        ? null
        : fixedIconByImage ??
              analyses
                  .firstWhere(
                    (a) => a.derivedConstants['isFixedIconSize'] == true,
                  )
                  .derivedConstants['fixedIconWidth'];
    if (hasAnyImageSupport && !isIconImageWidget) {
      buffer.writeln('import dev.equo.swt.ImageMetricUtil;');
    }
    buffer.writeln('import org.eclipse.swt.SWT;');
    buffer.writeln('import org.eclipse.swt.graphics.FontData;');
    if (hasAnyImageSupport) {
      buffer.writeln('import org.eclipse.swt.graphics.Image;');
    }
    buffer.writeln('import org.eclipse.swt.graphics.Point;');
    if (fontFromParentFqns.contains(fqn)) {
      buffer.writeln('import org.eclipse.swt.widgets.DartControl;');
    }
    buffer.writeln('import $dartFqn;');
    buffer.writeln();
    buffer.writeln('import static dev.equo.swt.Styles.hasFlags;');
    buffer.writeln();
    buffer.writeln('/**');
    buffer.writeln(' * Auto-generated sizing for $widgetType widgets.');
    buffer.writeln(' * Generated from Flutter measurements.');
    buffer.writeln(' *');
    buffer.writeln(' * DO NOT EDIT MANUALLY - regenerate from measure.dart');
    buffer.writeln(' */');
    buffer.writeln('public class ${widgetType}Sizes {');
    buffer.writeln();
    // Group analyses by their constants to avoid duplicating identical sizing logic: styles of
    // equal values share one class and one branch.
    // IMPORTANT: VERTICAL styles must never be grouped with HORIZONTAL styles due to dimension swap.
    // A constant-size style uses none of the padding or wrapping values, so only its size and the
    // orientation its style declares tell it from another. A style that wraps only with the WRAP
    // bit shares its branch with the ones that never wrap: the branch tests the bit.
    String getConstantsKey(WidgetAnalysis analysis) {
      final constants = analysis.derivedConstants;
      final size = '${constants['minWidth']}_${constants['minHeight']}';
      if (constants['isConstantSize'] == true) {
        final vertical = analysis.widgetType
            .split('-')[1]
            .split('|')
            .contains('VERTICAL');
        return '${size}_constant_vertical:$vertical';
      }
      final useHorizontalPadding = constants['useHorizontalPadding'] as bool;
      final useVerticalPadding = constants['useVerticalPadding'] as bool;
      final wrap = constants['wrapsMode'] == 'always' ? 'always' : 'byStyle';
      return '${size}_${useHorizontalPadding}_${useVerticalPadding}_'
          '${constants['horizontalPadding']}_${constants['verticalPadding']}_'
          'vertical:${constants['isVerticalStyle'] == true}_wrap:$wrap';
    }

    final Map<String, List<WidgetAnalysis>> groupsByConstants = {};
    for (var analysis in analyses) {
      final key = getConstantsKey(analysis);
      groupsByConstants.putIfAbsent(key, () => []).add(analysis);
    }
    for (final group in groupsByConstants.values) {
      if (group.any(
        (a) => a.derivedConstants['wrapsMode'] == 'whenWrapStyle',
      )) {
        for (final a in group) {
          a.derivedConstants['wrapsMode'] = 'whenWrapStyle';
        }
      }
    }

    // Map from style to class name (for merged groups)
    final Map<String, String> styleToClassName = {};

    // Generate inner classes only for unique constant sets
    for (var group in groupsByConstants.values) {
      // Use the simplest (shortest) style name for the class
      final styles = group.map((a) => a.widgetType.split('-')[1]).toList();
      styles.sort((a, b) => a.length.compareTo(b.length));
      final representativeStyle = styles.first;
      final javaClassName = representativeStyle.replaceAll('|', '_');

      // Map all styles in this group to the same class name
      for (var style in styles) {
        styleToClassName[style] = javaClassName;
      }

      final constants = group.first.derivedConstants;
      final isConstantSize = constants['isConstantSize'] == true;
      final useHorizontalPadding = constants['useHorizontalPadding'] as bool;
      final useVerticalPadding = constants['useVerticalPadding'] as bool;

      buffer.writeln('    static class $javaClassName {');
      buffer.writeln(
        '        static final double MIN_WIDTH = ${constants['minWidth']};',
      );
      buffer.writeln(
        '        static final double MIN_HEIGHT = ${constants['minHeight']};',
      );

      // Only generate padding constants if they're used by the algorithm
      if (!isConstantSize && useHorizontalPadding) {
        buffer.writeln(
          '        static final double HORIZONTAL_PADDING = ${constants['horizontalPadding']};',
        );
      }
      if (!isConstantSize && useVerticalPadding) {
        buffer.writeln(
          '        static final double VERTICAL_PADDING = ${constants['verticalPadding']};',
        );
      }

      // Generate IMAGE_SPACING constant if images affect sizing
      final imageAffectsWidth = constants['imageAffectsWidth'] as bool;
      final imageAffectsHeight = constants['imageAffectsHeight'] as bool;
      if (imageAffectsWidth || imageAffectsHeight) {
        final imageSpacing = constants['imageSpacing'] as double;
        if (imageSpacing > 0) {
          buffer.writeln(
            '        static final double IMAGE_SPACING = ${imageSpacing.toStringAsFixed(1)};',
          );
        }
      }

      // Generate EMPTY_TEXT_AFFECTS_SIZING constant for text-based widgets
      if (!isConstantSize) {
        final emptyTextAffectsSizing =
            constants['emptyTextAffectsSizing'] as bool;
        buffer.writeln(
          '        static final boolean EMPTY_TEXT_AFFECTS_SIZING = $emptyTextAffectsSizing;',
        );
      }

      if (!isConstantSize &&
          widgetType == 'Button' &&
          javaClassName == 'CHECK') {
        buffer.writeln('        static final double TEXT_SLACK = 1.0;');
      }

      buffer.writeln('    }');
      buffer.writeln();
    }

    // Check if any style is constant-size
    final hasAnyTextBasedWidget = analyses.any(
      (a) => a.derivedConstants['isConstantSize'] != true,
    );

    // Check if any style is VERTICAL
    final hasVerticalStyle = analyses.any(
      (a) => a.widgetType.split('-')[1] == 'VERTICAL',
    );

    // What a widget draws is what it is measured from, and Drawn (hand-written, next to these classes)
    // says what that is for each widget: without the mnemonic marker, without a Link's markup, a
    // password as stars, a Label's text or image, whichever it shows.
    const drawnText = 'Drawn.text(widget)';
    const drawnImage = 'Drawn.image(widget)';

    // Generate computeSize method (public API)
    buffer.writeln(
      '    public static Point computeSize(Dart$widgetType widget, int wHint, int hHint, boolean changed) {',
    );
    buffer.writeln(
      '        return computeSizes(widget, wHint, hHint, changed).widget;',
    );
    buffer.writeln('    }');
    buffer.writeln();

    // Generate computeSizes method (internal implementation)
    buffer.writeln(
      '    static Measure computeSizes(Dart$widgetType widget, int wHint, int hHint, boolean changed) {',
    );
    buffer.writeln('        int style = widget.getStyle();');
    buffer.writeln();
    buffer.writeln('        Measure m = new Measure();');
    buffer.writeln();
    buffer.writeln('        double width, height;');
    buffer.writeln();
    if (negativeHintIsZero.contains(widgetType)) {
      buffer.writeln(
        '        if (wHint != SWT.DEFAULT && wHint < 0) wHint = 0;',
      );
      buffer.writeln(
        '        if (hHint != SWT.DEFAULT && hHint < 0) hHint = 0;',
      );
      buffer.writeln();
    }

    void generateSizeCalculation(
      String styleName,
      bool isConstantSize,
      bool useHorizontalPadding,
      bool useVerticalPadding,
      bool imageAffectsWidth,
      bool imageAffectsHeight,
      Map<String, dynamic> constants,
      bool isVertical, {
      String indent = '            ',
    }) {
      if (isConstantSize) {
        // Constant-size widget - just use the constants directly
        buffer.writeln(
          '${indent}width = wHint != SWT.DEFAULT ? wHint : $styleName.MIN_WIDTH;',
        );
        buffer.writeln(
          '${indent}height = hHint != SWT.DEFAULT ? hHint : $styleName.MIN_HEIGHT;',
        );
      } else {
        // Make padding conditional on text/image existence when empty text doesn't affect sizing
        final emptyTextAffectsSizing =
            constants['emptyTextAffectsSizing'] as bool;

        // Text-based widget - calculate size based on text, image, spacing, and padding.
        //
        // CLabel goes image-first: it renders only its image when the text is empty, so whether
        // there is one decides whether empty text is measured at all. Sound only while the image
        // call does not itself read m.textStyle.
        final imageBeforeText =
            widgetType == 'CLabel' &&
            hasAnyImageSupport &&
            (isFixedIconSizeWidget || !isIconImageWidget);

        void writeImage() {
          if (!hasAnyImageSupport) return;
          if (isFixedIconSizeWidget) {
            buffer.writeln('${indent}m.image = computeImage(widget);');
          } else if (isIconImageWidget) {
            buffer.writeln(
              '${indent}m.image = computeImage(widget, m.textStyle);',
            );
          } else {
            buffer.writeln('${indent}m.image = computeImage(widget);');
          }
        }

        if (imageBeforeText) writeImage();
        if (hasAnyTextBasedWidget) {
          // A Label with an image and no text draws only the image, as CLabel does: an empty
          // line is held only without an image.
          if (imageBeforeText ||
              (widgetType == 'Label' && hasAnyImageSupport)) {
            if (imageBeforeText) {
              buffer.writeln(
                "$indent// With an image set, Dart's empty-text branch never runs (it shows only the image) --",
              );
              buffer.writeln(
                "$indent// so empty text reserves a line only when there's no image to take that branch instead.",
              );
            }
            buffer.writeln(
              '${indent}m.text = computeText(widget, m, $styleName.EMPTY_TEXT_AFFECTS_SIZING && $drawnImage == null);',
            );
          } else {
            buffer.writeln(
              '${indent}m.text = computeText(widget, m, $styleName.EMPTY_TEXT_AFFECTS_SIZING);',
            );
          }
        }
        if (!imageBeforeText) writeImage();

        final imageUsesMax = constants['imageUsesMax'] as bool;
        final imageSpacing = constants['imageSpacing'] as double;
        final hasImageSpacing = imageSpacing > 0;

        // For VERTICAL styles, text dimensions are swapped (text is rotated 90°)
        final textX = isVertical ? 'm.text.y()' : 'm.text.x()';
        final textY = isVertical ? 'm.text.x()' : 'm.text.y()';

        // The gap sits between the image and the text, so it only exists when both do — which is
        // how the render side lays it out (`clabel_evolve.dart`, `label_evolve.dart`: the
        // SizedBox(iconTextSpacing) is inside an `if (text.isNotEmpty)`).
        String textWidthExpr;
        if (imageAffectsWidth && hasImageSpacing) {
          textWidthExpr =
              '($textX + m.image.x() + (m.image.x() > 0 && $textX > 0 ? $styleName.IMAGE_SPACING : 0))';
        } else if (imageAffectsWidth) {
          textWidthExpr = '($textX + m.image.x())';
        } else {
          textWidthExpr = textX;
        }

        // Height calculation: MAX for horizontal layout, SUM for vertical
        String textHeightExpr;
        if (imageAffectsHeight) {
          if (imageUsesMax) {
            // Horizontal layout - no spacing needed in height
            textHeightExpr = 'Math.max($textY, m.image.y())';
          } else if (hasImageSpacing) {
            // Same reasoning as the width case above, on the stacking axis.
            textHeightExpr =
                '($textY + m.image.y() + (m.image.y() > 0 && $textY > 0 ? $styleName.IMAGE_SPACING : 0))';
          } else {
            // Vertical layout without spacing
            textHeightExpr = '($textY + m.image.y())';
          }
        } else {
          textHeightExpr = textY;
        }

        // HORIZONTAL_PADDING applies whenever any content (image or text) exists.
        final widthCondition = (hasAnyImageSupport && imageAffectsWidth)
            ? '($textX > 0 || m.image.x() > 0)'
            : '$textX > 0';

        final slackTerm = (widgetType == 'Button' && styleName == 'CHECK')
            ? ' + ($textX > 0 ? $styleName.TEXT_SLACK : 0)'
            : '';
        final String naturalBase;
        if (useHorizontalPadding) {
          naturalBase =
              'Math.max($textWidthExpr + ($widthCondition ? $styleName.HORIZONTAL_PADDING : 0)$slackTerm, $styleName.MIN_WIDTH)';
        } else {
          naturalBase =
              'Math.max($textWidthExpr$slackTerm, $styleName.MIN_WIDTH)';
        }
        final bool zeroWhenEmpty = widgetType == 'Label';
        final String naturalExpr = zeroWhenEmpty
            ? '($widthCondition ? $naturalBase : 0.0)'
            : naturalBase;

        if (widgetType == 'Text') {
          // SWT's computeSize(wHint, hHint) contract: once wHint is given (e.g. GridLayout
          // handing this Text its already-decided column width), the returned width IS wHint --
          // not wHint plus more padding on top. Adding HORIZONTAL_PADDING here (previously done
          // for single-line Text only) inflated every Text past whatever width its layout had
          // already settled on (e.g. GridData's minimumWidth), independent of the actual text
          // content. Match the general (non-Text) branch below instead.
          buffer.writeln('${indent}double naturalWidth = $naturalExpr;');
          buffer.writeln(
            '${indent}width = wHint != SWT.DEFAULT ? wHint : naturalWidth;',
          );
        } else {
          buffer.writeln(
            '${indent}width = wHint != SWT.DEFAULT ? wHint : $naturalExpr;',
          );
        }

        final wrapsMode = constants['wrapsMode'] as String? ?? 'none';
        if (wrapsMode != 'none' && !isConstantSize) {
          if (wrapsMode == 'whenWrapStyle') {
            buffer.writeln(
              '${indent}boolean wraps = hasFlags(style, SWT.WRAP);',
            );
          }
          final wrapCondition = wrapsMode == 'whenWrapStyle'
              ? 'wHint != SWT.DEFAULT && wraps && m.textStyle != null'
              : 'wHint != SWT.DEFAULT && m.textStyle != null';
          buffer.writeln('${indent}if (hHint != SWT.DEFAULT) {');
          buffer.writeln('${indent}    height = hHint;');
          buffer.writeln('${indent}} else if ($wrapCondition) {');
          if (wrapsMode == 'always') {
            final aw = useHorizontalPadding
                ? 'wHint - $styleName.HORIZONTAL_PADDING'
                : '(double) wHint';
            buffer.writeln(
              '${indent}    double availableWidth = Math.max(1.0, $aw);',
            );
            buffer.writeln(
              '${indent}    PointD wrapped = FontMetricsUtil.getFontSizeWrapped($drawnText, m.textStyle, availableWidth);',
            );
            final hExpr = useVerticalPadding
                ? 'wrapped.y() + $styleName.VERTICAL_PADDING'
                : 'wrapped.y()';
            buffer.writeln(
              '${indent}    height = Math.max($hExpr, $styleName.MIN_HEIGHT);',
            );
          } else {
            if (imageAffectsWidth) {
              final sp = hasImageSpacing
                  ? 'imageWidth > 0 ? $styleName.IMAGE_SPACING : 0'
                  : '0';
              buffer.writeln('${indent}    double imageWidth = m.image.x();');
              buffer.writeln('${indent}    double imageSpacing = $sp;');
              final pad = useHorizontalPadding
                  ? '(m.text.x() > 0 || imageWidth > 0) ? $styleName.HORIZONTAL_PADDING : 0'
                  : '0';
              buffer.writeln(
                '${indent}    double availableWidth = Math.max(1.0, wHint - ($pad) - imageWidth - imageSpacing);',
              );
            } else {
              final aw = useHorizontalPadding
                  ? 'wHint - $styleName.HORIZONTAL_PADDING'
                  : '(double) wHint';
              buffer.writeln(
                '${indent}    double availableWidth = Math.max(1.0, $aw);',
              );
            }
            buffer.writeln(
              '${indent}    PointD wrapped = FontMetricsUtil.getFontSizeWrapped($drawnText, m.textStyle, availableWidth);',
            );
            // A widget whose empty text still takes a line keeps that line when it wraps.
            if (emptyTextAffectsSizing) {
              buffer.writeln(
                '${indent}    wrapped = new PointD(wrapped.x(), Math.max(wrapped.y(), $textY));',
              );
            }
            if (imageAffectsHeight && useVerticalPadding) {
              buffer.writeln(
                '${indent}    height = Math.max(Math.max(wrapped.y(), m.image.y()) + (wrapped.y() > 0 || m.image.y() > 0 ? $styleName.VERTICAL_PADDING : 0), $styleName.MIN_HEIGHT);',
              );
            } else if (useVerticalPadding) {
              buffer.writeln(
                '${indent}    height = Math.max(wrapped.y() + $styleName.VERTICAL_PADDING, $styleName.MIN_HEIGHT);',
              );
            } else {
              buffer.writeln(
                '${indent}    height = Math.max(wrapped.y(), $styleName.MIN_HEIGHT);',
              );
            }
          }
          buffer.writeln('${indent}} else {');
          if (useVerticalPadding) {
            if (emptyTextAffectsSizing) {
              buffer.writeln(
                '${indent}    height = Math.max($textHeightExpr + $styleName.VERTICAL_PADDING, $styleName.MIN_HEIGHT);',
              );
            } else {
              final hc = (hasAnyImageSupport && imageAffectsHeight)
                  ? '($textY > 0 || m.image.y() > 0)'
                  : '$textY > 0';
              buffer.writeln(
                '${indent}    height = Math.max($textHeightExpr + ($hc ? $styleName.VERTICAL_PADDING : 0), $styleName.MIN_HEIGHT);',
              );
            }
          } else {
            buffer.writeln(
              '${indent}    height = Math.max($textHeightExpr, $styleName.MIN_HEIGHT);',
            );
          }
          buffer.writeln('${indent}}');
        } else {
          if (useVerticalPadding) {
            if (emptyTextAffectsSizing) {
              buffer.writeln(
                '${indent}height = hHint != SWT.DEFAULT ? hHint : Math.max($textHeightExpr + $styleName.VERTICAL_PADDING, $styleName.MIN_HEIGHT);',
              );
            } else {
              final heightCondition = (hasAnyImageSupport && imageAffectsHeight)
                  ? '($textY > 0 || m.image.y() > 0)'
                  : '$textY > 0';
              buffer.writeln(
                '${indent}height = hHint != SWT.DEFAULT ? hHint : Math.max($textHeightExpr + ($heightCondition ? $styleName.VERTICAL_PADDING : 0), $styleName.MIN_HEIGHT);',
              );
            }
          } else {
            buffer.writeln(
              '${indent}height = hHint != SWT.DEFAULT ? hHint : Math.max($textHeightExpr, $styleName.MIN_HEIGHT);',
            );
          }
        }
      }
    }

    // Sort groups by specificity (number of styles in the simplest member)
    // This ensures combinations like HORIZONTAL|SEPARATOR are checked before HORIZONTAL alone
    final sortedGroups = groupsByConstants.values.toList()
      ..sort((a, b) {
        final aMinStyles = a
            .map(
              (analysis) => analysis.widgetType.split('-')[1].split('|').length,
            )
            .reduce((min, count) => count < min ? count : min);
        final bMinStyles = b
            .map(
              (analysis) => analysis.widgetType.split('-')[1].split('|').length,
            )
            .reduce((min, count) => count < min ? count : min);
        final aMaxStyles = a
            .map(
              (analysis) => analysis.widgetType.split('-')[1].split('|').length,
            )
            .reduce((max, count) => count > max ? count : max);
        final bMaxStyles = b
            .map(
              (analysis) => analysis.widgetType.split('-')[1].split('|').length,
            )
            .reduce((max, count) => count > max ? count : max);
        // Sort by max styles descending, then by min styles descending
        if (bMaxStyles != aMaxStyles) return bMaxStyles.compareTo(aMaxStyles);
        return bMinStyles.compareTo(aMinStyles);
      });

    // Determine fallback (use first analysis as fallback)
    final fallbackAnalysis = analyses.first;
    final fallbackStyle = fallbackAnalysis.widgetType.split('-')[1];
    final fallbackJavaClassName = fallbackStyle.replaceAll('|', '_');
    final fallbackClassName = styleToClassName[fallbackStyle]!;

    int branchCount = 0;
    final List<String> fallbackStyles = [];

    for (int i = 0; i < sortedGroups.length; i++) {
      final group = sortedGroups[i];
      final styles = group.map((a) => a.widgetType.split('-')[1]).toList();

      // Get the representative class name
      final javaClassName = styleToClassName[styles.first]!;

      // Skip if this is the fallback branch (will be in else)
      if (javaClassName == fallbackClassName) {
        fallbackStyles.addAll(styles);
        continue;
      }

      // Build condition: OR non-redundant styles in the group.
      // A style is redundant if another style in the group has fewer flags that are
      // all contained in it — e.g. CHECK already subsumes CHECK|FLAT and CHECK|WRAP.
      final styleFlags = styles.map((s) => s.split('|').toSet()).toList();
      final minimalStyles = [
        for (int i = 0; i < styles.length; i++)
          if (!styleFlags.any(
            (other) =>
                other.length < styleFlags[i].length &&
                other.every((f) => styleFlags[i].contains(f)),
          ))
            styles[i],
      ];

      // The flags every style of the group shares say it alone when no style outside it holds them
      // all: a Text wraps whatever its other bits, so its WRAP branch tests WRAP, not each style.
      final common = styleFlags.reduce((a, b) => a.intersection(b));
      final groupStyles = styles.toSet();
      final sharedSaysIt =
          common.isNotEmpty &&
          analyses
              .map((a) => a.widgetType.split('-')[1])
              .where((s) => !groupStyles.contains(s))
              .every((s) => !s.split('|').toSet().containsAll(common));
      final testedStyles = sharedSaysIt && minimalStyles.length > 1
          ? [(common.toList()..sort()).join('|')]
          : minimalStyles;

      final conditions = testedStyles.map((style) {
        final styleCheck = style.contains('|')
            ? '(${style.split('|').map((s) => 'SWT.$s').join(' | ')})'
            : 'SWT.$style';
        return 'hasFlags(style, $styleCheck)';
      }).toList();

      final constants = group.first.derivedConstants;
      final isConstantSize = constants['isConstantSize'] == true;
      final useHorizontalPadding = constants['useHorizontalPadding'] as bool;
      final useVerticalPadding = constants['useVerticalPadding'] as bool;
      final imageAffectsWidth = constants['imageAffectsWidth'] as bool;
      final imageAffectsHeight = constants['imageAffectsHeight'] as bool;
      final isVertical =
          styles.first.contains('VERTICAL') &&
          !styles.first.contains('SEPARATOR');

      final prefix = branchCount == 0 ? '        if' : '        } else if';
      final condition = conditions.length == 1
          ? conditions.first
          : conditions.join(' || ');
      buffer.writeln('$prefix ($condition) {');
      generateSizeCalculation(
        javaClassName,
        isConstantSize,
        useHorizontalPadding,
        useVerticalPadding,
        imageAffectsWidth,
        imageAffectsHeight,
        constants,
        isVertical,
      );
      branchCount++;
    }

    // Generate fallback branch with comment showing what styles it covers
    final fallbackConstants = fallbackAnalysis.derivedConstants;
    final fallbackIsConstantSize = fallbackConstants['isConstantSize'] == true;
    final fallbackUseHorizontalPadding =
        fallbackConstants['useHorizontalPadding'] as bool;
    final fallbackUseVerticalPadding =
        fallbackConstants['useVerticalPadding'] as bool;
    final fallbackImageAffectsWidth =
        fallbackConstants['imageAffectsWidth'] as bool;
    final fallbackImageAffectsHeight =
        fallbackConstants['imageAffectsHeight'] as bool;
    final fallbackIsVertical =
        fallbackStyle.contains('VERTICAL') &&
        !fallbackStyle.contains('SEPARATOR');

    final fallbackComment = fallbackStyles.isNotEmpty
        ? ' // ${fallbackStyles.join(', ')}'
        : ' // default';

    if (branchCount > 0) {
      // There were if/else if branches, so we need an else block
      buffer.writeln('        } else {$fallbackComment');
      generateSizeCalculation(
        fallbackClassName,
        fallbackIsConstantSize,
        fallbackUseHorizontalPadding,
        fallbackUseVerticalPadding,
        fallbackImageAffectsWidth,
        fallbackImageAffectsHeight,
        fallbackConstants,
        fallbackIsVertical,
      );
      buffer.writeln('        }');
    } else {
      // No branches - all styles use the same constants, just generate the code directly
      generateSizeCalculation(
        fallbackClassName,
        fallbackIsConstantSize,
        fallbackUseHorizontalPadding,
        fallbackUseVerticalPadding,
        fallbackImageAffectsWidth,
        fallbackImageAffectsHeight,
        fallbackConstants,
        fallbackIsVertical,
        indent: '        ',
      );
    }
    buffer.writeln();
    buffer.writeln(
      '        m.widget = new Point((int) Math.ceil(width), (int) Math.ceil(height));',
    );
    buffer.writeln('        return m;');
    buffer.writeln('    }');
    buffer.writeln();

    // Generate computeImage helper if any style supports images
    if (hasAnyImageSupport) {
      if (isFixedIconSizeWidget) {
        // Image renders as an icon at a fixed theme size, independent of the widget's font.
        buffer.writeln(
          '    /** The size the icon is drawn at, whatever the size of the image. */',
        );
        buffer.writeln(
          '    public static final double ICON_SIZE = $fixedIconWidthValue;',
        );
        buffer.writeln();
        buffer.writeln(
          '    private static PointD computeImage(Dart$widgetType widget) {',
        );
        buffer.writeln('        if ($drawnImage == null) return PointD.zero;');
        buffer.writeln('        return new PointD(ICON_SIZE, ICON_SIZE);');
        buffer.writeln('    }');
      } else if (isIconImageWidget) {
        // Image renders as icon at fontSize — use textStyle.size() instead of pixel dimensions.
        buffer.writeln(
          '    private static PointD computeImage(Dart$widgetType widget, TextStyle ts) {',
        );
        buffer.writeln('        if ($drawnImage == null) return PointD.zero;');
        buffer.writeln(
          '        double iconSize = ts != null ? (double) ts.size() : 16.0;',
        );
        buffer.writeln('        return new PointD(iconSize, iconSize);');
        buffer.writeln('    }');
      } else {
        buffer.writeln(
          '    private static PointD computeImage(Dart$widgetType widget) {',
        );
        buffer.writeln(
          '        return ImageMetricUtil.getImageSize($drawnImage);',
        );
        buffer.writeln('    }');
      }
      buffer.writeln();
    }

    // Generate computeText helper if any style is text-based
    if (hasAnyTextBasedWidget) {
      buffer.writeln(
        '    private static PointD computeText(Dart$widgetType widget, Measure m, boolean emptyTextAffectsSizing) {',
      );
      buffer.writeln('        String text = $drawnText;');

      // Use parameter to decide whether empty text should be measured
      buffer.writeln(
        '        if (text != null && (emptyTextAffectsSizing || !text.isEmpty())) {',
      );

      // A table row is measured in the application's font when its table was given one too, which
      // only the table knows; every other widget answers from its own font, or from its parent's when
      // it has none of its own.
      final fontOwner = fontFromParentFqns.contains(fqn)
          ? '((DartControl) widget.getParent().getImpl())'
          : 'widget';
      buffer.writeln(
        widgetType == 'TableItem'
            ? '            if (!$_tableUsesApplicationFont(widget)) {'
            : '            if (!Config.getConfigFlags().use_swt_fonts || $fontOwner.getExplicitFont() == null) {',
      );
      buffer.writeln(
        '                m.textStyle = ${widgetType}Theme.get().textStyle().withStyleFrom($fontOwner.getFont());',
      );
      buffer.writeln('            } else {');
      buffer.writeln(
        '                m.textStyle = TextStyle.from($fontOwner.getFont());',
      );
      buffer.writeln('            }');
      final itemsExpr = itemsAccessorByFqn[fqn];
      if (itemsExpr == null) {
        buffer.writeln(
          '            return FontMetricsUtil.getFontSize(text, m.textStyle);',
        );
      } else {
        buffer.writeln(
          '            PointD widest = FontMetricsUtil.getFontSize(text, m.textStyle);',
        );
        buffer.writeln('            String[] items = widget.$itemsExpr;');
        buffer.writeln('            if (items != null) {');
        buffer.writeln('                for (String item : items) {');
        buffer.writeln('                    if (item == null) continue;');
        buffer.writeln(
          '                    PointD size = FontMetricsUtil.getFontSize(item, m.textStyle);',
        );
        buffer.writeln('                    if (size.x() > widest.x()) {');
        buffer.writeln('                        widest = size;');
        buffer.writeln('                    }');
        buffer.writeln('                }');
        buffer.writeln('            }');
        buffer.writeln('            return widest;');
      }
      buffer.writeln('        }');
      buffer.writeln('        return PointD.zero;');
      buffer.writeln('    }');
    }

    buffer.writeln('}');

    final javaFile = File('$outputDir/${widgetType}Sizes.java');
    javaFile.writeAsStringSync(buffer.toString());
    print('Generated: ${javaFile.path}');
  }

  /// Middle value of [values], or null when there are none. Used wherever several cases measured
  /// the same thing: the median ignores a case the render side had not finished laying out, which
  /// a mean or a first-match would carry straight into the generated constant.
  double? _median(List<double> values) {
    if (values.isEmpty) return null;
    final sorted = [...values]..sort();
    final mid = sorted.length ~/ 2;
    return sorted.length.isOdd
        ? sorted[mid]
        : (sorted[mid - 1] + sorted[mid]) / 2;
  }

  /// The size every style that shows an image draws it at, when they all draw it at one size
  /// whatever the image; null when any style follows the image.
  double? _fixedIconByImage(List<WidgetAnalysis> analyses) {
    final withImage = analyses.where(
      (a) =>
          a.derivedConstants['imageAffectsWidth'] == true ||
          a.derivedConstants['imageAffectsHeight'] == true,
    );
    if (withImage.isEmpty) return null;
    final sizes = withImage.map(
      (a) => a.derivedConstants['fixedIconByImage'] as double?,
    );
    if (sizes.any((s) => s == null)) return null;
    final values = sizes.cast<double>().toList();
    return values.reduce(max) - values.reduce(min) < 2.0
        ? _median(values)
        : null;
  }

  /// The width a case asked its image to be: a record live, a two-element list once read back
  /// from the model.
  double? _nominalImageWidth(Object? image) => switch (image) {
    (int w, int _) => w.toDouble(),
    [num w, num _] => w.toDouble(),
    _ => null,
  };

  /// Number formatted as a Java `double` literal, with float noise from the layout rounded off.
  String _d(double v) {
    final rounded = double.parse(v.toStringAsFixed(6));
    return rounded == rounded.roundToDouble()
        ? rounded.toStringAsFixed(1)
        : '$rounded';
  }

  MeasurementResult? _caseNamed(List<MeasurementResult> all, String suffix) {
    for (final m in all) {
      if (m.name.endsWith(suffix)) return m;
    }
    return null;
  }

  /// Reads the geometry of a tree row: the height of a row and the x/width of the expander arrow
  /// at each nesting level, for a given column count, at each measured width.
  _RowGeometry? _readRowGeometry(List<MeasurementResult> all, int columnCount) {
    final expanderSamples = <int, List<double>>{};
    double? rowHeight;
    double? rowPaddingVertical;
    double? cellPaddingHorizontal;
    double? borderWidth;
    double? arrowWidth;

    for (final width in geometryWidths) {
      final result = _caseNamed(all, 'geometry_width${width}_cols$columnCount');
      if (result == null) return null;
      final rows = result.discoveredComponents['row'];
      if (rows is! List || rows.isEmpty) return null;
      rowHeight ??= (rows.first['height'] as num).toDouble();
      rowPaddingVertical ??= (rows.first['paddingVertical'] as num?)
          ?.toDouble();
      cellPaddingHorizontal ??= (rows.first['paddingHorizontal'] as num?)
          ?.toDouble();
      // Only a widget that draws an expander reports one; a Table simply has none.
      final expanders = result.discoveredComponents['expander'];
      if (expanders is List && expanders.length >= 2) {
        expanderSamples[width] = expanders
            .map((e) => (e['left'] as num).toDouble())
            .toList();
        arrowWidth ??= (expanders.first['width'] as num).toDouble();
      }
    }

    if (rowHeight == null) return null;

    final borderCase = _caseNamed(all, 'border_frame_cols$columnCount');
    final borderFrame = borderCase?.discoveredComponents['frame'];
    if (borderFrame is Map) {
      borderWidth = (borderFrame['borderWidth'] as num?)?.toDouble();
    }

    double? gapFraction;
    double? paddingLeft;
    double? indent;
    final widths = expanderSamples.keys.toList()..sort();
    if (widths.length >= 2) {
      final narrow = widths.first;
      final wide = widths.last;
      final leftNarrow = expanderSamples[narrow]![0];
      final leftWide = expanderSamples[wide]![0];

      // The left edge gap is a fraction of the widget width; the row padding is fixed. Two
      // widths separate them: the slope is the fraction, the intercept is the padding.
      gapFraction = (leftWide - leftNarrow) / (wide - narrow);
      paddingLeft = leftNarrow - narrow * gapFraction;
      indent = expanderSamples[narrow]![1] - expanderSamples[narrow]![0];
    } else {
      arrowWidth = null;
    }

    return _RowGeometry(
      rowHeight: rowHeight,
      rowPaddingVertical: rowPaddingVertical ?? 0,
      cellPaddingHorizontal: cellPaddingHorizontal,
      borderWidth: borderWidth,
      arrowWidth: arrowWidth,
      gapFraction: gapFraction,
      paddingLeft: paddingLeft,
      indent: indent,
    );
  }

  bool _hasRowGeometry(List<WidgetAnalysis> analyses) => analyses.any(
    (a) => a.measurements.any((m) => m.discoveredComponents['row'] is List),
  );

  bool _hasClientAreaGeometry(List<WidgetAnalysis> analyses) => analyses.any(
    (a) => a.measurements.any((m) => m.discoveredComponents['page'] is Map),
  );

  bool _hasHeaderGeometry(List<WidgetAnalysis> analyses) => analyses.any(
    (a) => a.measurements.any((m) => m.discoveredComponents['header'] is List),
  );

  /// Emits how a bar of item headers sizes itself: SWT's sum of headers and open bodies, with each
  /// header as wide as its label plus what the render side draws around it.
  ///
  /// The sum and the band rule are SWT's own and written here as SWT's. What is measured is what a
  /// header adds to its label: every style has to agree on it, and the image case has to differ
  /// from the plain one by the image and a gap, or this refuses to write rather than pick a number.
  void _generateJavaHeaderBarSizes(String fqn, List<WidgetAnalysis> analyses) {
    final widgetType = widgetName(fqn);
    final surround = <String, double>{};
    final chevron = <String, double>{};
    double? withImage;
    double? imageWidth;
    for (final m in analyses.expand((a) => a.measurements)) {
      final headers = m.discoveredComponents['header'];
      final text = m.discoveredComponents['text'];
      if (headers is! List || headers.isEmpty || text is! Map) continue;
      // The label fills what the header leaves it, so the rest of the header is what surrounds it.
      final around =
          ((headers.first as Map)['width'] as num).toDouble() -
          (text['width'] as num).toDouble();
      final icon = m.discoveredComponents['chevron'];
      if (icon is Map) {
        chevron['${m.style} width'] = (icon['width'] as num).toDouble();
        chevron['${m.style} height'] = (icon['height'] as num).toDouble();
      }
      final image = m.discoveredComponents['image'];
      if (!m.style.startsWith('header:')) {
        surround[m.style] = around;
      } else if (image is Map) {
        withImage = around;
        imageWidth = (image['width'] as num).toDouble();
      }
    }

    final agreed = _agreedMeasurement(
      surround,
      widgetType,
      'what a header draws around its label',
    );
    final chevronSize = _agreedMeasurement(
      chevron,
      widgetType,
      'the chevron, on either axis',
    );
    if (agreed == null || chevronSize == null) return;
    if (withImage == null || imageWidth == null) {
      print(
        'SKIPPED ${widgetType}Sizes.java: no header with an image measured one.',
      );
      return;
    }
    final imageGap = withImage - agreed - imageWidth;
    if (imageGap < 0) {
      print(
        'SKIPPED ${widgetType}Sizes.java: the header with an image is only '
        '${withImage - agreed}px wider than the plain one, for an image $imageWidth wide.',
      );
      return;
    }

    final labelStyle = _labelStyle(widgetType, analyses);
    if (labelStyle == null) return;

    final javaSource =
        '''
package dev.equo.swt.size;

import dev.equo.swt.Config;
import dev.equo.swt.FontMetricsUtil;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Font;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.GCHelper;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.graphics.Rectangle;
import org.eclipse.swt.widgets.DartExpandItem;
import org.eclipse.swt.widgets.$widgetType;
import org.eclipse.swt.widgets.ExpandItem;

/**
 * How an $widgetType sizes itself: SWT's sum of its items' headers and open bodies, each header as
 * wide as its label plus what the render side draws around it.
 *
 * DO NOT EDIT MANUALLY - regenerate from measure_${widgetType.toLowerCase()}.dart
 */
public class ${widgetType}Sizes {

    /** SWT's size on an axis with nothing to measure. */
    public static final int DEFAULT_SIZE = 64;

    /** What a header draws around its label: the insets on both sides and the chevron. */
    public static final int HEADER_LABEL_SURROUND = ${agreed.round()};

    /** The gap between a header's image and its label. */
    public static final int HEADER_IMAGE_GAP = ${imageGap.round()};

    /** The chevron's size, which is also the least a header's band is tall. */
    public static final int CHEVRON_SIZE = ${chevronSize.round()};

    /** The style a header's label is drawn in, which is the font to measure it in. */
    public static TextStyle headerLabelStyle() {
        return $labelStyle;
    }

    /** SWT's band: the chevron, or a line of the bar's font when that is taller. */
    public static int bandHeight($widgetType bar) {
        GC gc = new GC(bar);
        try {
            return Math.max(CHEVRON_SIZE, gc.getFontMetrics().getHeight());
        } finally {
            gc.dispose();
        }
    }

    /**
     * SWT's computeSize: the headers, the spacing and the open bodies add up, the hints replace the
     * sums, and the trim comes last.
     */
    public static Point computeSize($widgetType bar, int wHint, int hHint) {
        int width = 0;
        int height = 0;
        if (wHint == SWT.DEFAULT || hHint == SWT.DEFAULT) {
            ExpandItem[] items = bar.getItems();
            if (items.length > 0) {
                int spacing = bar.getSpacing();
                height += spacing;
                for (ExpandItem item : items) {
                    height += item.getHeaderHeight();
                    if (item.getExpanded()) {
                        height += item.getHeight();
                    }
                    height += spacing;
                    width = Math.max(width, headerWidth(bar, item));
                }
            }
        }
        if (width == 0) {
            width = DEFAULT_SIZE;
        }
        if (height == 0) {
            height = DEFAULT_SIZE;
        }
        if (wHint != SWT.DEFAULT) {
            width = wHint;
        }
        if (hHint != SWT.DEFAULT) {
            height = hHint;
        }
        Rectangle trim = bar.computeTrim(0, 0, width, height);
        return new Point(trim.width, trim.height);
    }

    /**
     * A header's width: its label and what surrounds it, plus the image and its gap. The image is
     * as wide as it was when it was set, as in SWT, so disposing it later changes nothing.
     */
    public static int headerWidth($widgetType bar, ExpandItem item) {
        int width = HEADER_LABEL_SURROUND;
        if (item.getImage() != null) {
            width += ((DartExpandItem) item.getImpl())._imageWidth() + HEADER_IMAGE_GAP;
        }
        String text = item.getText();
        if (text.length() > 0) {
            width += labelWidth(bar, text);
        }
        return width;
    }

    private static int labelWidth($widgetType bar, String text) {
        Font font = bar.getFont();
        if (Config.getConfigFlags().use_swt_fonts) {
            return GCHelper.textExtent(text, 0, font).x;
        }
        PointD size = FontMetricsUtil.getFontSize(text, headerLabelStyle().withStyleFrom(font));
        return (int) Math.ceil(size.x());
    }
}
''';
    _writeSizesFile(widgetType, StringBuffer(javaSource));
  }

  /// Emits the chrome a container reserves around its page: the strip on one edge and the frame on
  /// the other three, as `Sizes.getClientArea` has to subtract them.
  ///
  /// Every style the widget declares is measured, and they all have to agree — Java keeps one
  /// number for the strip and tells apart exactly one case, `SWT.BORDER`. A style that moves the
  /// chrome beyond that is a layout bug, so this refuses to write rather than pick a side.
  void _generateJavaClientAreaSizes(String fqn, List<WidgetAnalysis> analyses) {
    final widgetType = widgetName(fqn);
    final results = analyses
        .expand((a) => a.measurements)
        .where((m) => m.discoveredComponents['page'] is Map)
        .toList();

    // No tab strip: a bar whose page is the row its items sit in, framed on all four edges.
    if (!results.any((m) => m.expectedComponents.containsKey('tabsOf'))) {
      _generateJavaItemBarSizes(widgetType, results);
      return;
    }

    // Measured per theme instead, into {Widget}Theme: the theme sets the label's font, and with it
    // the tab and the strip.
    if (themeCaseFqnByWidget.containsKey(widgetType)) return;

    final strip = <String, double>{};
    final frame = <String, double>{};
    final frameStyled = <String, double>{};
    for (final m in results) {
      final page = m.discoveredComponents['page'] as Map;
      final left = (page['left'] as num).toDouble();
      final top = (page['top'] as num).toDouble();
      final right =
          m.finalSize.width - left - (page['width'] as num).toDouble();
      final bottom =
          m.finalSize.height - top - (page['height'] as num).toDouble();

      // Which edge the strip is on is the style's to say; the other three carry the frame.
      final onBottom = m.style.contains('BOTTOM');
      strip[m.style] = onBottom ? bottom : top;
      final into = m.style.contains('BORDER') ? frameStyled : frame;
      into['${m.style} left'] = left;
      into['${m.style} right'] = right;
      into['${m.style} ${onBottom ? 'top' : 'bottom'}'] = onBottom
          ? top
          : bottom;
    }

    final stripHeight = _agreedMeasurement(
      strip,
      widgetType,
      'the tab strip height',
    );
    final border = _agreedMeasurement(frame, widgetType, 'the body frame');
    final borderStyled = _agreedMeasurement(
      frameStyled,
      widgetType,
      'the SWT.BORDER body frame',
    );
    if (stripHeight == null || border == null || borderStyled == null) return;

    // Every tab is laid out in the style the active tab is drawn in.
    final labelStyle = _labelStyle(widgetType, analyses, active: true);
    if (labelStyle == null) return;

    final tab = _tabGeometry(widgetType, analyses);
    if (tab == null) return;
    final chevronWidth = _agreedMeasurement(
      {
        for (final m in analyses.expand((a) => a.measurements))
          if (_tabProbe(m.discoveredComponents)['chevronWidth']
              case final width?)
            m.style: width,
      },
      widgetType,
      'the chevron width',
    );
    if (chevronWidth == null) return;
    if (tab.closeExtra == null) {
      print(
        'SKIPPED ${widgetType}Sizes.java: no tab with a close button measured.',
      );
      return;
    }

    final buffer = StringBuffer()
      ..writeln('package dev.equo.swt.size;')
      ..writeln()
      ..writeln('/**')
      ..writeln(
        ' * What a $widgetType lays out around the page it shows. Java hands the page exactly the',
      )
      ..writeln(
        ' * area these leave, so the numbers are the render side\'s rather than a second copy.',
      )
      ..writeln(' *')
      ..writeln(
        ' * DO NOT EDIT MANUALLY - regenerate from measure_${widgetType.toLowerCase()}.dart',
      )
      ..writeln(' */')
      ..writeln('public class ${widgetType}Sizes {')
      ..writeln()
      ..writeln(
        '    /** Height of the tab strip, on whichever edge the tabs sit. */',
      )
      ..writeln(
        '    public static final int TAB_STRIP_HEIGHT = ${stripHeight.round()};',
      )
      ..writeln()
      ..writeln(
        '    /** The frame drawn on the three edges the strip does not take. */',
      )
      ..writeln('    public static final int BODY_BORDER = ${border.round()};')
      ..writeln()
      ..writeln('    /** The same frame, as SWT.BORDER widens it. */')
      ..writeln(
        '    public static final int BODY_BORDER_STYLED = ${borderStyled.round()};',
      )
      ..writeln()
      ..writeln(
        '    /** What a tab draws around its label, both sides together. */',
      )
      ..writeln(
        '    public static final int TAB_LABEL_SURROUND = ${tab.surround.round()};',
      )
      ..writeln()
      ..writeln(
        '    /** What a close button adds to a tab\'s width, including its gap to the label. */',
      )
      ..writeln(
        '    public static final int TAB_CLOSE_EXTRA = ${tab.closeExtra!.round()};',
      )
      ..writeln()
      ..writeln(
        '    /** What an image adds to a tab\'s width, including its gap to the label. */',
      )
      ..writeln(
        '    public static final int TAB_IMAGE_EXTRA = ${tab.imageExtra.round()};',
      )
      ..writeln()
      ..writeln(
        '    /** How tall an image on a tab is drawn, which is what sets the tab\'s height. */',
      )
      ..writeln(
        '    public static final int TAB_IMAGE_HEIGHT = ${tab.imageHeight.round()};',
      )
      ..writeln()
      ..writeln(
        '    /** How wide the chevron is drawn, which is what its ToolBar is laid out as. */',
      )
      ..writeln(
        '    public static final int CHEVRON_WIDTH = ${chevronWidth.round()};',
      )
      ..writeln()
      ..writeln(
        '    /** The style every tab\'s label is laid out in, the active tab\'s, which is the font to measure it in. */',
      )
      ..writeln('    public static TextStyle tabLabelStyle() {')
      ..writeln('        return $labelStyle;')
      ..writeln('    }')
      ..writeln('}');
    _writeSizesFile(widgetType, buffer);
  }

  /// The frame between a widget's own edges and the page it lays out inside them, per edge.
  Map<String, double> _frameAround(Map page, Size size) {
    final left = (page['left'] as num).toDouble();
    final top = (page['top'] as num).toDouble();
    return {
      'left': left,
      'top': top,
      'right': size.width - left - (page['width'] as num).toDouble(),
      'bottom': size.height - top - (page['height'] as num).toDouble(),
    };
  }

  /// The one frame every style of [widgetType] draws, or null after saying which edge disagreed.
  /// Java reserves one frame whatever the style, so a style that moves it is a layout bug to fix
  /// rather than a number to pick.
  Map<String, double>? _agreedFrame(
    String widgetType,
    Map<String, Map<String, double>> framesByStyle,
    String where,
  ) {
    final agreed = <String, double>{};
    for (final edge in const ['left', 'top', 'right', 'bottom']) {
      final value = _agreedMeasurement(
        {for (final e in framesByStyle.entries) e.key: e.value[edge]!},
        widgetType,
        'the $edge edge of the frame $where',
      );
      if (value == null) return null;
      agreed[edge] = value;
    }
    return agreed;
  }

  /// Emits how a bar of items sizes itself: SWT's row layout around the items' preferred sizes,
  /// inside the frame the render side draws, which [_generateJavaChromeTheme] writes per theme.
  ///
  /// The row layout is SWT's own - the item trim and the row spacing are the numbers it places the
  /// items with - so they are written here as SWT's, not measured. What this run checks is that
  /// every style draws the same frame, which is the one thing Java cannot tell apart per style.
  void _generateJavaItemBarSizes(
    String widgetType,
    List<MeasurementResult> results,
  ) {
    final frame = _agreedFrame(widgetType, {
      for (final m in results)
        m.style: _frameAround(
          m.discoveredComponents['page'] as Map,
          m.finalSize,
        ),
    }, 'around the item row');
    if (frame == null) return;

    const javaSource = r'''
package dev.equo.swt.size;

import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.graphics.Rectangle;
import org.eclipse.swt.widgets.CoolBar;
import org.eclipse.swt.widgets.CoolItem;

/**
 * How a CoolBar sizes itself: SWT's rows of items, inside the frame the render side draws around
 * them. The frame is measured, per theme, into {@link CoolBarTheme}; the row layout is SWT's own.
 *
 * DO NOT EDIT MANUALLY - regenerate from measure_coolbar.dart
 */
public class CoolBarSizes {

    /** What a CoolItem adds to its control on the layout axis: SWT's gripper plus its margins. */
    public static final int ITEM_TRIM = 10;

    /** The gap SWT's row layout leaves between two rows of a bar that is not SWT.FLAT. */
    public static final int ROW_SPACING = 2;

    /**
     * SWT's emulated CoolBar.computeSize: rows break at the explicit wrap indices and wherever the
     * next item's minimum width would overflow the hint; a row is as long as its items' preferred
     * widths and as thick as its thickest item. The rows the bar is currently wrapped into for its
     * present size are deliberately ignored: a bar squeezed onto several rows must still report its
     * natural size, or its parent keeps it squeezed.
     */
    public static Point computeSize(CoolBar bar, int wHint, int hHint) {
        boolean vertical = (bar.getStyle() & SWT.VERTICAL) != 0;
        int rowSpacing = (bar.getStyle() & SWT.FLAT) != 0 ? 0 : ROW_SPACING;
        int maxLength = vertical ? hHint : wHint;
        int[] order = bar.getItemOrder();
        java.util.Set<Integer> wraps = new java.util.HashSet<>();
        for (int index : bar.getWrapIndices()) wraps.add(index);

        int length = 0, thickness = 0, rows = 0;
        int rowLength = 0, rowMinLength = 0, rowThickness = 0;
        for (int i = 0; i < order.length; i++) {
            CoolItem item = bar.getItem(order[i]);
            Point preferred = item.getPreferredSize();
            Point minimum = item.getMinimumSize();
            int itemLength = vertical ? preferred.y : preferred.x;
            int itemThickness = vertical ? preferred.x : preferred.y;
            int itemMinLength = (vertical ? minimum.y : minimum.x) + ITEM_TRIM;
            boolean overflows = maxLength != SWT.DEFAULT && rowMinLength + itemMinLength > maxLength;
            if (i > 0 && (wraps.contains(i) || overflows)) {
                length = Math.max(length, rowLength);
                thickness += rowThickness + (rows > 0 ? rowSpacing : 0);
                rows++;
                rowLength = rowMinLength = rowThickness = 0;
            }
            rowLength += itemLength;
            rowMinLength += itemMinLength;
            rowThickness = Math.max(rowThickness, itemThickness);
        }
        if (order.length > 0) {
            length = Math.max(length, rowLength);
            thickness += rowThickness + (rows > 0 ? rowSpacing : 0);
        }

        int width = vertical ? thickness : length;
        int height = vertical ? length : thickness;
        if (wHint != SWT.DEFAULT) width = wHint;
        if (hHint != SWT.DEFAULT) height = hHint;
        Rectangle trim = computeTrim(0, 0, width, height);
        return new Point(trim.width, trim.height);
    }

    /** The bar's bounds around a client area, with the frame the render side draws added back. */
    public static Rectangle computeTrim(int x, int y, int width, int height) {
        CoolBarTheme frame = CoolBarTheme.get();
        return new Rectangle(x - frame.frameLeft(), y - frame.frameTop(),
                width + frame.frameLeft() + frame.frameRight(),
                height + frame.frameTop() + frame.frameBottom());
    }

    /** What the frame the render side draws leaves of the bar's bounds for its items. */
    public static Rectangle getClientArea(Rectangle bounds) {
        CoolBarTheme frame = CoolBarTheme.get();
        return new Rectangle(frame.frameLeft(), frame.frameTop(),
                Math.max(0, bounds.width - frame.frameLeft() - frame.frameRight()),
                Math.max(0, bounds.height - frame.frameTop() - frame.frameBottom()));
    }
}
''';
    _writeSizesFile(widgetType, StringBuffer(javaSource));
  }

  /// Emits `{Widget}Theme` for a widget measured for its chrome: the frame it draws, per theme.
  /// Every style has to draw one frame within a theme; themes are free to differ.
  void _generateJavaChromeTheme(String widgetType) {
    final hasTabs = extractedChrome.values.any(
      (byStyle) => byStyle.entries.any(
        (e) =>
            e.key.startsWith('$widgetType:') && e.value.containsKey('tabWidth'),
      ),
    );
    if (hasTabs) {
      _generateJavaTabbedTheme(widgetType);
      return;
    }
    final byTheme = <String, Map<String, double>>{};
    for (final themeName in themeOrder) {
      final byStyle = extractedChrome[themeName];
      if (byStyle == null) continue;
      final framesByStyle = <String, Map<String, double>>{
        for (final e in byStyle.entries)
          if (e.key.startsWith('$widgetType:')) e.key.split(':').last: e.value,
      };
      final frame = _agreedFrame(
        widgetType,
        framesByStyle,
        'in the $themeName theme',
      );
      if (frame == null) {
        print('SKIPPED ${widgetType}Theme.java: see above.');
        return;
      }
      byTheme[themeName] = frame;
    }

    final buffer = StringBuffer()
      ..writeln('package dev.equo.swt.size;')
      ..writeln()
      ..writeln('/**')
      ..writeln(
        ' * The frame a $widgetType draws between its bounds and its content, per theme.',
      )
      ..writeln(' *')
      ..writeln(
        ' * DO NOT EDIT MANUALLY - regenerate from measure_${widgetType.toLowerCase()}.dart',
      )
      ..writeln(' */')
      ..write(
        javaValueClass('${widgetType}Theme', const [
          ('int', 'frameLeft'),
          ('int', 'frameTop'),
          ('int', 'frameRight'),
          ('int', 'frameBottom'),
        ]),
      )
      ..writeln('    public static ${widgetType}Theme get() {')
      ..writeln('        return Themes.getTheme().${widgetField(widgetType)};')
      ..writeln('    }')
      ..writeln();
    for (final entry in byTheme.entries) {
      final f = entry.value;
      buffer
        ..writeln(
          '    public static ${widgetType}Theme get${entry.key}Theme() {',
        )
        ..writeln(
          '        return new ${widgetType}Theme(${f['left']!.round()}, ${f['top']!.round()}, '
          '${f['right']!.round()}, ${f['bottom']!.round()});',
        )
        ..writeln('    }')
        ..writeln();
    }
    buffer.writeln('}');

    final themeFile = File('$outputDir/${widgetType}Theme.java');
    themeFile.writeAsStringSync(buffer.toString());
    print('Generated: ${themeFile.path}');
  }

  /// What a tab costs beyond its label, as differences between the tab shapes.
  ///
  /// Java sizes a tab by measuring its label and adding to it, so these are the numbers it needs -
  /// not the decomposition the theme is written in, whose several constants only ever reach a tab's
  /// width as a sum.
  ///
  _TabGeometry? _tabGeometry(
    String widgetType,
    List<WidgetAnalysis> analyses,
  ) => _tabGeometryOf(widgetType, '${widgetType}Sizes.java', {
    for (final m in analyses.expand((a) => a.measurements))
      m.style: _tabProbe(m.discoveredComponents),
  });

  /// [_tabGeometry] over the [_tabProbe] of each case, by style. A tab without a close shape
  /// measured has no close extra.
  _TabGeometry? _tabGeometryOf(
    String widgetType,
    String file,
    Map<String, Map<String, double>> probesByStyle,
  ) {
    final surround = <String, double>{};
    final widths = <String, double>{};
    double? imageHeight;
    for (final entry in probesByStyle.entries) {
      final width = entry.value['tabWidth'];
      if (width == null) continue;
      widths[entry.key] = width;
      // A CLOSE style draws a close button on every tab, which tab:close measures on its own.
      if (!entry.key.startsWith('tab:') && !entry.key.contains('CLOSE')) {
        surround[entry.key] = width - entry.value['labelWidth']!;
      }
      imageHeight = entry.value['imageHeight'] ?? imageHeight;
    }

    final agreed = _agreedMeasurement(
      surround,
      widgetType,
      'what a tab draws around its label',
      file: file,
    );
    final plain = widths['tab:plain'];
    final withClose = widths['tab:close'];
    final withImage = widths['tab:image'];
    if (agreed == null) return null;
    if (plain == null || withImage == null || imageHeight == null) {
      print(
        'SKIPPED $file: the tab shapes did not all measure — '
        'plain=$plain image=$withImage imageHeight=$imageHeight',
      );
      return null;
    }

    // An icon is square, so it has to widen the tab by at least its own height. Anything less means
    // it was never drawn - the render side builds one from the image's bytes and falls back to
    // nothing - and the difference would then describe this tool rather than the tab.
    final imageExtra = withImage - plain;
    if (imageExtra < imageHeight) {
      print(
        'SKIPPED $file: the tab with an image is only ${imageExtra}px wider than '
        'the one without, for an icon $imageHeight tall — it was not drawn.',
      );
      return null;
    }

    return _TabGeometry(
      surround: agreed,
      closeExtra: withClose == null ? null : withClose - plain,
      imageExtra: imageExtra,
      imageHeight: imageHeight,
    );
  }

  /// The first tab a case drew, the label inside it and the image beside that: what Java adds up to
  /// size a tab. Empty for a case without tabs.
  Map<String, double> _tabProbe(Map<String, dynamic> discovered) {
    final tabs = discovered['tab'];
    final text = discovered['text'];
    if (tabs is! List || tabs.isEmpty || text is! Map) return const {};
    final tab = tabs.first as Map;
    final image = discovered['image'];
    return {
      'tabWidth': (tab['width'] as num).toDouble(),
      'tabHeight': (tab['height'] as num).toDouble(),
      'labelWidth': (text['width'] as num).toDouble(),
      if (image is Map) 'imageHeight': (image['height'] as num).toDouble(),
      if (discovered['tabChevron'] case final Map chevron)
        'chevronWidth': (chevron['width'] as num).toDouble(),
    };
  }

  /// Emits `{Widget}Theme` for a widget with tabs: the strip, the frame and the tab, per theme,
  /// with the style the theme draws the tab's label in. Within a theme every style has to agree.
  void _generateJavaTabbedTheme(String widgetType) {
    final file = '${widgetType}Theme.java';
    final byTheme = <String, String>{};
    for (final themeName in themeOrder) {
      final probesByStyle = <String, Map<String, double>>{
        for (final e in (extractedChrome[themeName] ?? const {}).entries)
          if (e.key.startsWith('$widgetType:'))
            e.key.substring(widgetType.length + 1): e.value,
      };
      if (probesByStyle.isEmpty) continue;

      final strip = <String, double>{};
      final frame = <String, double>{};
      final tabHeight = <String, double>{};
      for (final e in probesByStyle.entries) {
        final probe = e.value;
        final height = probe['tabHeight'];
        // The image is drawn at the theme's icon size, which can make its tab the taller one.
        if (height != null && e.key != 'tab:image') tabHeight[e.key] = height;
        if (!probe.containsKey('left')) continue;
        // Which edge the strip is on is the style's to say; the other three carry the frame.
        final onBottom = e.key.contains('BOTTOM');
        strip[e.key] = onBottom ? probe['bottom']! : probe['top']!;
        frame['${e.key} left'] = probe['left']!;
        frame['${e.key} right'] = probe['right']!;
        frame['${e.key} ${onBottom ? 'top' : 'bottom'}'] = onBottom
            ? probe['top']!
            : probe['bottom']!;
      }

      final where = 'in the $themeName theme';
      final stripHeight = _agreedMeasurement(
        strip,
        widgetType,
        'the tab strip height $where',
        file: file,
      );
      final border = _agreedMeasurement(
        frame,
        widgetType,
        'the body frame $where',
        file: file,
      );
      final height = _agreedMeasurement(
        tabHeight,
        widgetType,
        'the tab height $where',
        file: file,
      );
      final tab = _tabGeometryOf(widgetType, file, probesByStyle);
      final heightWithImage = probesByStyle['tab:image']?['tabHeight'];
      final labelStyles = {
        for (final e in (extractedThemes[themeName] ?? const {}).entries)
          if (e.key.startsWith('$widgetType:'))
            _javaThemeTextStyle(e.value, themeName),
      };
      if (labelStyles.length != 1) {
        print(
          'SKIPPED $file: the label is not drawn in one style $where: $labelStyles',
        );
        return;
      }
      if (stripHeight == null ||
          border == null ||
          height == null ||
          tab == null ||
          heightWithImage == null) {
        print('SKIPPED $file: see above.');
        return;
      }
      byTheme[themeName] =
          '${stripHeight.round()}, ${height.round()}, ${border.round()}, '
          '${tab.surround.round()}, ${tab.imageExtra.round()}, ${heightWithImage.round()}, '
          '${labelStyles.single}';
    }

    final buffer = StringBuffer()
      ..writeln('package dev.equo.swt.size;')
      ..writeln()
      ..writeln('/**')
      ..writeln(
        ' * What a $widgetType draws around the page it shows and around each tab\'s label, per theme.',
      )
      ..writeln(
        ' * Java hands the page the area these leave and sizes a tab from its label, so the numbers',
      )
      ..writeln(' * are the render side\'s rather than a second copy.')
      ..writeln(' *')
      ..writeln(
        ' * DO NOT EDIT MANUALLY - regenerate from measure_${widgetType.toLowerCase()}.dart',
      )
      ..writeln(' */')
      ..write(
        javaValueClass('${widgetType}Theme', const [
          ('int', 'tabStripHeight'),
          ('int', 'tabHeight'),
          ('int', 'bodyBorder'),
          ('int', 'tabLabelSurround'),
          ('int', 'tabImageExtra'),
          ('int', 'tabHeightWithImage'),
          ('TextStyle', 'tabLabelStyle'),
        ]),
      )
      ..writeln('    public static ${widgetType}Theme get() {')
      ..writeln('        return Themes.getTheme().${widgetField(widgetType)};')
      ..writeln('    }')
      ..writeln();
    for (final entry in byTheme.entries) {
      buffer
        ..writeln(
          '    public static ${widgetType}Theme get${entry.key}Theme() {',
        )
        ..writeln('        return new ${widgetType}Theme(${entry.value});')
        ..writeln('    }')
        ..writeln();
    }
    buffer.writeln('}');

    final themeFile = File('$outputDir/$file');
    themeFile.writeAsStringSync(buffer.toString());
    print('Generated: ${themeFile.path}');
  }

  /// A text style sampled under [themeName], as the `new TextStyle(...)` that theme's Java holds.
  String _javaThemeTextStyle(Map textStyle, String themeName) {
    final fontFamily = ((textStyle['fontFamily'] ?? 'System') as String)
        .replaceAll(".AppleSystemUIFont", "System")
        .replaceAll("Roboto", "System")
        .replaceAll("Segoe UI", "System");
    final fontSize = textStyle['fontSize'] ?? 12;
    final fontWeight = textStyle['fontWeight'] ?? 400;
    final fontItalic = textStyle['fontItalic'] ?? false;
    final height = textStyle['height'] ?? 0.0;
    return 'new TextStyle("$fontFamily", $fontSize, $fontItalic, $fontWeight'
        '${themeName != 'Default' && height != 0.0 ? ', $height' : ''})';
  }

  /// The style the label on this container's own chrome is drawn in, as the `new TextStyle(...)`
  /// Java measures with. Read off the laid-out text rather than derived from the theme it came from,
  /// so the side that measures a label and the side that draws it cannot drift apart. With [active],
  /// the style of the active tab shape's label, which the other cases leave out.
  String? _labelStyle(
    String widgetType,
    List<WidgetAnalysis> analyses, {
    bool active = false,
  }) {
    final byStyle = <String, String>{};
    for (final m in analyses.expand((a) => a.measurements)) {
      if ((m.style == 'tab:active') != active) continue;
      final text = m.discoveredComponents['text'];
      if (text is! Map) continue;
      final style = text['textStyle'];
      if (style is Map) byStyle[m.style] = _javaTextStyle(style);
    }
    final distinct = byStyle.values.toSet();
    if (distinct.length == 1) return distinct.single;
    print(
      distinct.isEmpty
          ? 'SKIPPED ${widgetType}Sizes.java: no case measured a label.'
          : 'SKIPPED ${widgetType}Sizes.java: the label is not drawn in one style: $byStyle',
    );
    return null;
  }

  /// A measured text style as the `new TextStyle(...)` Java measures with.
  String _javaTextStyle(Map style) {
    final family = javaFontFamily(style['fontFamily'] as String?);
    final size = (style['fontSize'] as num?)?.toInt() ?? 12;
    final weight = snapToSupportedWeight(
      style['fontWeight'] != null
          ? ((style['fontWeight'] as int).clamp(0, 8) + 1) * 100
          : 400,
    );
    final italic =
        style['fontStyle'] != null &&
        (style['fontStyle'] as int) == FontStyle.italic.index;
    return 'new TextStyle("$family", $size, $italic, $weight)';
  }

  /// The one value every entry in [edges] agrees on, or null after saying which disagreed. Refusing
  /// to write beats emitting a number picked out of a disagreement that a layout bug caused.
  double? _agreedMeasurement(
    Map<String, double> edges,
    String widgetType,
    String what, {
    String? file,
  }) {
    file ??= '${widgetType}Sizes.java';
    if (edges.isEmpty) {
      print(
        'SKIPPED $file: nothing measured $what — no style case produced it.',
      );
      return null;
    }
    final distinct = edges.values.toSet();
    if (distinct.length != 1) {
      print('SKIPPED $file: $what is not one number: $edges');
      return null;
    }
    return distinct.single;
  }

  /// Emits `computeSize`, so a row widget reports its preferred size the same way every other
  /// generated widget does instead of keeping the arithmetic by hand in Sizes.java.
  ///
  /// The height is the measured composition — header, plus one row per row on screen, plus the
  /// widget's border. Which rows count is the one part that is not arithmetic: a widget whose
  /// items nest shows only the expanded ones, a flat one shows them all.
  void _writeComputeSize(
    StringBuffer buffer, {
    required String widgetType,
    required bool nested,
    required bool hasBorder,
    required bool measuresContent,
    required String themeClass,
  }) {
    final param = widgetType.toLowerCase();
    final itemType = '${widgetType}Item';
    buffer.writeln(
      '    public static Point computeSize(Dart$widgetType $param, int wHint, int hHint, boolean changed) {',
    );
    buffer.writeln('        int columnCount = $param.getColumnCount();');
    buffer.writeln('        int style = $param.getStyle();');
    // `!= SWT.DEFAULT` alone, as every other generated Sizes class does: a hint of 0 is a real
    // hint, not an absent one. Table already read it that way; Tree used to also require > 0.
    // A hinted axis is taken verbatim; an unhinted one carries the native scroll-bar trim, which
    // getPreferredHeight deliberately does not (that one is what Flutter draws).
    buffer.writeln('        int width;');
    buffer.writeln('        if (wHint != SWT.DEFAULT) {');
    buffer.writeln('            width = wHint;');
    buffer.writeln('        } else {');
    if (measuresContent) {
      buffer.writeln(
        '            width = columnCount > 0 ? getColumnsWidth($param)',
      );
      buffer.writeln(
        '                    : Math.max(WIDTH_NO_COLUMNS, getContentWidth($param));',
      );
    } else {
      buffer.writeln(
        '            width = columnCount > 0 ? getColumnsWidth($param) : WIDTH_NO_COLUMNS;',
      );
    }
    // A caller that reads the vertical scrollbar's width back off the widget (e.g. to shrink
    // column 0 by that amount so the scrollbar doesn't overlap it) needs the real, currently
    // rendered scrollbar width already budgeted here, not a fixed guess - or the column, and its
    // content, end up narrower than what was packed.
    buffer.writeln('            if ((style & SWT.V_SCROLL) != 0) {');
    buffer.writeln('                ScrollBar vBar = $param.getVerticalBar();');
    buffer.writeln(
      '                width += vBar != null ? vBar.getSize().x : NATIVE_SCROLLER_AND_BEZEL_TRIM;',
    );
    buffer.writeln('            }');
    buffer.writeln('        }');
    buffer.writeln('        int height;');
    buffer.writeln('        if (hHint != SWT.DEFAULT) {');
    buffer.writeln('            height = hHint;');
    buffer.writeln('        } else {');
    buffer.writeln('            height = getPreferredHeight($param);');
    final borderTrim = hasBorder ? ' - getFrameBorder($param)' : '';
    buffer.writeln(
      '            if ((style & SWT.H_SCROLL) != 0) height += NATIVE_SCROLLER_AND_BEZEL_TRIM$borderTrim;',
    );
    buffer.writeln('        }');
    buffer.writeln('        return new Point(width, height);');
    buffer.writeln('    }');
    buffer.writeln();
    // A caller that reads a column's width back off the widget (e.g. to shrink it by the vertical
    // scrollbar's width so the scrollbar doesn't overlap the last column) needs the column's own
    // packed width, summed across every real ${widgetType}Column - not a fixed per-column guess -
    // or the columns (and their content) end up narrower than what was packed.
    buffer.writeln(
      '    private static int getColumnsWidth(Dart$widgetType $param) {',
    );
    buffer.writeln('        int width = 0;');
    buffer.writeln(
      '        for (${widgetType}Column column : $param.getColumns()) {',
    );
    buffer.writeln('            width += column.getWidth();');
    buffer.writeln('        }');
    if (measuresContent) {
      buffer.writeln(
        '        if (($param.getStyle() & SWT.CHECK) != 0) width += CHECKBOX_WIDTH + CELL_PADDING_LEFT;',
      );
    }
    buffer.writeln('        return width;');
    buffer.writeln('    }');
    buffer.writeln();
    if (measuresContent) {
      // The widest item drives the width, the way the native computeSize does for a widget with
      // no columns. VIRTUAL is skipped: reading the items to size the widget would materialise
      // the whole model.
      buffer.writeln(
        '    private static int getContentWidth(Dart$widgetType $param) {',
      );
      buffer.writeln(
        '        if (($param.getStyle() & SWT.VIRTUAL) != 0) return 0;',
      );
      buffer.writeln('        int widest = 0;');
      buffer.writeln('        for ($itemType item : $param.getItems()) {');
      buffer.writeln('            if (item == null) continue;');
      buffer.writeln(
        '            widest = Math.max(widest, getCellContentWidth(item));',
      );
      buffer.writeln('        }');
      buffer.writeln('        if (widest == 0) return 0;');
      buffer.writeln(
        '        if (($param.getStyle() & SWT.CHECK) != 0) widest += CHECKBOX_WIDTH + CELL_PADDING_LEFT;',
      );
      buffer.writeln(
        '        return widest + CELL_PADDING_HORIZONTAL + CELL_MARGIN;',
      );
      buffer.writeln('    }');
      buffer.writeln();
      // One cell's content, and where it starts. computeSize needs the first for the widest item;
      // {Widget}Item.getBounds() needs both, so they are public rather than inlined above.
      buffer.writeln(
        '    /** The width the first cell\'s image and text take, without the cell\'s padding. */',
      );
      buffer.writeln(
        '    public static int getCellContentWidth($itemType item) {',
      );
      buffer.writeln('        int cellWidth = getTextWidth(item);');
      // A Table keeps the first column's icon slot on rows without an image once any row had one.
      buffer.writeln(
        widgetType == 'Table'
            ? '        if (item.getImage() != null || org.eclipse.swt.widgets.TableHelper.keepsFirstColumnImageSlot(item.getParent())) {'
            : '        if (item.getImage() != null) {',
      );
      buffer.writeln('            cellWidth += getIconSpace(item);');
      buffer.writeln('        }');
      buffer.writeln('        return cellWidth;');
      buffer.writeln('    }');
      buffer.writeln();
      buffer.writeln('    /** The width the first cell\'s text takes. */');
      buffer.writeln('    public static int getTextWidth($itemType item) {');
      buffer.writeln('        String text = item.getText();');
      buffer.writeln('        if (text.isEmpty()) return 0;');
      buffer.writeln(
        '        return (int) Math.ceil(FontMetricsUtil.getFontSize(text, cellTextStyle(item)).x());',
      );
      buffer.writeln('    }');
      buffer.writeln();
      // The icon is drawn in a square of the cell's font size whatever the image's own size, and
      // {Widget}Item.getImageBounds()/getTextBounds() have to agree with computeSize on it.
      buffer.writeln(
        '    /** The square an item\'s image is rendered in: the cell\'s font size, whatever the image\'s own size. */',
      );
      buffer.writeln('    public static int getIconSize($itemType item) {');
      buffer.writeln('        return cellTextStyle(item).size();');
      buffer.writeln('    }');
      buffer.writeln();
      buffer.writeln(
        '    /** The width an image takes before the text, its spacing included. */',
      );
      buffer.writeln('    public static int getIconSpace($itemType item) {');
      buffer.writeln('        return getIconSize(item) + CELL_PADDING_LEFT;');
      buffer.writeln('    }');
      buffer.writeln();
      buffer.writeln(
        '    /** Where a cell\'s content starts, from its column\'s left edge. */',
      );
      buffer.writeln('    public static int getCellInset() {');
      buffer.writeln('        return CELL_PADDING_LEFT;');
      buffer.writeln('    }');
      buffer.writeln();
      buffer.writeln(
        '    private static TextStyle cellTextStyle($itemType item) {',
      );
      buffer.writeln(
        '        if (!$_tableUsesApplicationFont((Dart$itemType) item.getImpl())) {',
      );
      buffer.writeln(
        '            return $themeClass.get().textStyle().withStyleFrom(item.getFont());',
      );
      buffer.writeln('        }');
      buffer.writeln('        return TextStyle.from(item.getFont());');
      buffer.writeln('    }');
      buffer.writeln();
      buffer.writeln(
        '    /** Where the first cell\'s content starts: after the checkbox, if any, and the cell\'s padding. */',
      );
      buffer.writeln(
        '    public static int getLeadingInset(Dart$widgetType $param) {',
      );
      buffer.writeln('        int inset = CELL_PADDING_LEFT;');
      buffer.writeln(
        '        if (($param.getStyle() & SWT.CHECK) != 0) inset += CHECKBOX_WIDTH + CELL_PADDING_LEFT;',
      );
      buffer.writeln('        return inset;');
      buffer.writeln('    }');
      buffer.writeln();
    }
    buffer.writeln(
      '    public static int getPreferredHeight(Dart$widgetType $param) {',
    );
    final rows = nested
        ? 'countVisibleRows($param.getApi().getItems())'
        : '$param.getItemCount()';
    final border = hasBorder ? ' + getFrameBorder($param)' : '';
    buffer.writeln(
      '        return getHeaderHeight($param) + $rows * getItemHeight($param)$border;',
    );
    buffer.writeln('    }');
    if (hasBorder) {
      buffer.writeln();
      // SWT reserves no trim on a borderless widget, so an application that sizes one as
      // rows * getItemHeight() must get exactly that many rows back.
      buffer.writeln(
        '    public static int getFrameBorder(Dart$widgetType $param) {',
      );
      buffer.writeln(
        '        return ($param.getStyle() & SWT.BORDER) != 0 ? (int) Math.ceil(2 * BORDER_WIDTH) : 0;',
      );
      buffer.writeln('    }');
    }
    if (nested) {
      buffer.writeln();
      buffer.writeln(
        '    private static int countVisibleRows($itemType[] items) {',
      );
      buffer.writeln('        int count = 0;');
      buffer.writeln('        for ($itemType item : items) {');
      buffer.writeln('            count++;');
      buffer.writeln(
        '            if (item.getExpanded()) count += countVisibleRows(item.getItems());',
      );
      buffer.writeln('        }');
      buffer.writeln('        return count;');
      buffer.writeln('    }');
    }
  }

  /// Emits one height accessor. A dimension that tracks the font is computed in Java from font
  /// metrics plus the measured padding; one that does not is emitted as the measured constant.
  void _writeRowDimension(
    StringBuffer buffer, {
    required String widgetType,
    required String method,
    required String themeClass,
    required String constant,
    required String padding,
    required bool fontSensitive,
    required bool headerGuard,
    String? compactPadding,
  }) {
    final param = widgetType.toLowerCase();
    buffer.writeln('    public static int $method(Dart$widgetType $param) {');
    if (headerGuard) {
      buffer.writeln('        if (!$param.getHeaderVisible()) return 0;');
    }
    buffer.writeln(
      '        double minHeight = $param.getColumnCount() > 1 ? ${constant}_WITH_COLS : $constant;',
    );
    if (fontSensitive || compactPadding != null) {
      buffer.writeln('        TextStyle ts;');
      buffer.writeln(
        '        if (!Config.getConfigFlags().use_swt_fonts || $param.getExplicitFont() == null) {',
      );
      buffer.writeln(
        '            ts = $themeClass.get().textStyle().withStyleFrom($param.getFont());',
      );
      buffer.writeln('        } else {');
      buffer.writeln('            ts = TextStyle.from($param.getFont());');
      buffer.writeln('        }');
    }
    if (compactPadding != null) {
      // A compact row is one text line and its padding, with no theme floor.
      buffer.writeln(
        '        if (DisplayHelper.compactRows($param.getApi().getDisplay())) return (int) Math.ceil(FontMetricsUtil.getFontSize("Ag", ts).y() + $compactPadding);',
      );
    }
    if (fontSensitive) {
      // Flutter lays these rows out with a minimum height, so text only grows them past the
      // theme's floor — a plain text+padding sum would shrink a Tree row from 34px to 18px.
      buffer.writeln(
        '        double textHeight = FontMetricsUtil.getFontSize("Ag", ts).y() + $padding;',
      );
      buffer.writeln(
        '        return (int) Math.ceil(Math.max(textHeight, minHeight));',
      );
    } else {
      buffer.writeln('        return (int) Math.ceil(minHeight);');
    }
    buffer.writeln('    }');
  }

  /// A dimension that grows with the widget's font has to be computed in Java from font metrics,
  /// not baked in as a constant. Measuring the same case at two font sizes is what tells them
  /// apart — a Table's rows track the font, a Tree's are a fixed theme height.
  bool _isFontSensitive(double? atDefaultFont, double? atLargerFont) =>
      atDefaultFont != null &&
      atLargerFont != null &&
      (atLargerFont - atDefaultFont).abs() > 0.5;

  void _generateJavaRowWidgetSizes(String fqn, List<WidgetAnalysis> analyses) {
    final widgetType = widgetName(fqn);
    final all = analyses.expand((a) => a.measurements).toList();

    Map<String, dynamic>? probe(String caseSuffix, String name) {
      final found = _caseNamed(all, caseSuffix)?.discoveredComponents[name];
      if (found is Map<String, dynamic>) return found;
      if (found is List && found.isNotEmpty) {
        final first = found.first;
        if (first is Map<String, dynamic>) return first;
      }
      return null;
    }

    double? heightOf(String caseSuffix, String name) =>
        (probe(caseSuffix, name)?['height'] as num?)?.toDouble();

    double? headerHeight(int columnCount) =>
        heightOf('header_visibletrue_cols$columnCount', 'header');
    double? headerPadding(int columnCount) =>
        (probe(
                  'header_visibletrue_cols$columnCount',
                  'header',
                )?['paddingVertical']
                as num?)
            ?.toDouble();

    final plain = _readRowGeometry(all, 0) ?? _readRowGeometry(all, 3);
    final withCols = _readRowGeometry(all, 3) ?? plain;
    final headerPlain = headerHeight(0) ?? headerHeight(3);
    final headerWithCols = headerHeight(3) ?? headerPlain;

    if (plain == null ||
        withCols == null ||
        headerPlain == null ||
        headerWithCols == null) {
      // Refuse to write a file that would drop methods the widget's Dart impl calls. Better a
      // loud skip than a silently truncated Sizes class that only fails at compile time.
      print(
        'SKIPPED ${widgetType}Sizes.java: measure_${widgetType.toLowerCase()}.dart did not '
        'produce the header and geometry cases it needs '
        '(header_visibletrue_cols{0,3}, geometry_width{...}_cols{0,3}).',
      );
      return;
    }

    // Does the widget's row/header height track its font? Measured, not assumed.
    final rowFontSensitive = _isFontSensitive(
      plain.rowHeight,
      heightOf('fontprobe_cols0', 'row') ?? heightOf('fontprobe_cols3', 'row'),
    );
    final headerFontSensitive = _isFontSensitive(
      headerPlain,
      heightOf('fontprobe_cols0', 'header') ??
          heightOf('fontprobe_cols3', 'header'),
    );
    final headerPaddingVertical = headerPadding(0) ?? headerPadding(3) ?? 0.0;
    final compactRowPaddingVertical =
        (probe('compact_cols0', 'row')?['paddingVertical'] as num?)?.toDouble();
    final compact = compactRowPaddingVertical != null;
    // A compact row padded like the default row reuses ROW_PADDING_VERTICAL.
    final compactUsesRowPadding = compact &&
        rowFontSensitive &&
        compactRowPaddingVertical == plain.rowPaddingVertical;
    final needsFontMetrics = rowFontSensitive || headerFontSensitive || compact;

    final fallbackWidth = rowWidgetFallbackWidth[widgetType];
    // A measured border wins; the declaration covers a widget whose cases never set SWT.BORDER.
    final frameBorder =
        plain.borderWidth ?? declaredFrameBorder(widgetType, sizingTheme);
    final nested = plain.hasExpander;
    // A flat widget with no columns paints its items in an implicit column 0, so its preferred
    // width has to follow the widest item instead of the fallback constant. A nested one is left
    // alone: its rows carry indent and expanders that this arithmetic does not model.
    final measuresContent =
        !nested &&
        fallbackWidth != null &&
        rowFontSensitive &&
        plain.cellPaddingHorizontal != null;

    final buffer = StringBuffer();
    buffer.writeln('package dev.equo.swt.size;');
    buffer.writeln();
    if (needsFontMetrics) {
      buffer.writeln('import dev.equo.swt.Config;');
      buffer.writeln('import dev.equo.swt.FontMetricsUtil;');
    }
    if (fallbackWidth != null) {
      buffer.writeln('import org.eclipse.swt.SWT;');
    }
    if (plain.hasExpander) {
      buffer.writeln('import org.eclipse.swt.graphics.Rectangle;');
    }
    if (fallbackWidth != null) {
      buffer.writeln('import org.eclipse.swt.graphics.Point;');
    }
    buffer.writeln('import org.eclipse.swt.widgets.Dart$widgetType;');
    if (compact) {
      buffer.writeln('import org.eclipse.swt.widgets.DisplayHelper;');
    }
    if (fallbackWidth != null) {
      buffer.writeln('import org.eclipse.swt.widgets.${widgetType}Column;');
      buffer.writeln('import org.eclipse.swt.widgets.ScrollBar;');
    }
    if (nested || measuresContent) {
      buffer.writeln('import org.eclipse.swt.widgets.${widgetType}Item;');
      buffer.writeln('import org.eclipse.swt.widgets.Dart${widgetType}Item;');
    }
    buffer.writeln();
    buffer.writeln('public class ${widgetType}Sizes {');
    buffer.writeln();
    // Heights at the default font. For a widget whose rows track the font these are the floor
    // Flutter lays out against, not the final height.
    buffer.writeln(
      '    private static final double ROW_HEIGHT = ${_d(plain.rowHeight)};',
    );
    buffer.writeln(
      '    private static final double ROW_HEIGHT_WITH_COLS = ${_d(withCols.rowHeight)};',
    );
    buffer.writeln();
    buffer.writeln(
      '    private static final double HEADER_HEIGHT = ${_d(headerPlain)};',
    );
    buffer.writeln(
      '    private static final double HEADER_HEIGHT_WITH_COLS = ${_d(headerWithCols)};',
    );
    buffer.writeln();
    if (rowFontSensitive) {
      buffer.writeln(
        '    ${compactUsesRowPadding ? 'public' : 'private'} static final double ROW_PADDING_VERTICAL = ${_d(plain.rowPaddingVertical)};',
      );
    }
    if (headerFontSensitive) {
      buffer.writeln(
        '    private static final double HEADER_PADDING_VERTICAL = ${_d(headerPaddingVertical)};',
      );
    }
    if (compact && !compactUsesRowPadding) {
      buffer.writeln(
        '    public static final double COMPACT_ROW_PADDING_VERTICAL = ${_d(compactRowPaddingVertical)};',
      );
    }
    if (frameBorder != null) {
      buffer.writeln(
        '    private static final double BORDER_WIDTH = ${_d(frameBorder)};',
      );
    }
    if (fallbackWidth != null) {
      buffer.writeln(
        '    private static final int WIDTH_NO_COLUMNS = ${fallbackWidth.$2};',
      );
      buffer.writeln(
        '    private static final int NATIVE_SCROLLER_AND_BEZEL_TRIM = $nativeScrollerSize + $nativeBezelSize;',
      );
    }
    if (measuresContent) {
      final cellPaddingHorizontal = plain.cellPaddingHorizontal!.round();
      buffer.writeln(
        '    private static final int CELL_PADDING_LEFT = ${cellPaddingHorizontal ~/ 2};',
      );
      buffer.writeln(
        '    private static final int CELL_PADDING_HORIZONTAL = $cellPaddingHorizontal;',
      );
      // Slack the cell keeps beyond its own padding, and the checkbox column a CHECK widget
      // reserves ahead of column 0 — both mirror what the row impl draws.
      buffer.writeln('    private static final int CELL_MARGIN = 2;');
      buffer.writeln('    private static final int CHECKBOX_WIDTH = 20;');
      buffer.writeln();
      buffer.writeln('    private ${widgetType}Sizes() {');
      buffer.writeln('    }');
    }
    if (plain.hasExpander) {
      // Horizontal row geometry: the left edge gap is a fraction of the widget width, then a
      // fixed row padding, then one indent per nesting level, then the expander arrow itself.
      buffer.writeln();
      buffer.writeln(
        '    private static final double EDGE_GAP_FRACTION = ${_d(plain.gapFraction!)};',
      );
      buffer.writeln(
        '    private static final double ITEM_PADDING_LEFT = ${_d(plain.paddingLeft!)};',
      );
      buffer.writeln(
        '    private static final double ITEM_INDENT = ${_d(plain.indent!)};',
      );
      buffer.writeln(
        '    private static final double ITEM_INDENT_WITH_COLS = ${_d(withCols.indent!)};',
      );
      buffer.writeln(
        '    private static final double EXPAND_ICON_SIZE = ${_d(plain.arrowWidth!)};',
      );
      // What the row reserves beside each part it draws. These are declared on the render side
      // rather than recoverable from a row's overall size, so they are read off the theme the
      // rows were measured under (see [sizingTheme]).
      final row = sizingTheme.extension<TreeThemeExtension>();
      if (row != null) {
        buffer.writeln(
          '    public static final double EXPAND_ICON_SPACING = ${_d(row.expandIconSpacing)};',
        );
        buffer.writeln(
          '    private static final double CHECKBOX_SPACE = ${_d(row.checkboxSize)} + ${_d(row.checkboxSpacing)};',
        );
        buffer.writeln(
          '    private static final int ICON_SIZE = ${row.itemIconSize.round()};',
        );
        buffer.writeln(
          '    private static final int ICON_SPACE = ICON_SIZE + ${row.itemIconSpacing.round()};',
        );
        buffer.writeln(
          '    public static final int TEXT_PADDING = ${row.itemPadding.left.round()};',
        );
        // The alignment inset the row builder applies to left-aligned text.
        const alignmentInset = 4.0;
        buffer.writeln(
          '    /** Horizontal room a multi-column cell or header takes around its text: its insets and the alignment\'s. */',
        );
        buffer.writeln(
          '    public static final int CELL_PADDING = ${(row.cellMultiColumnPadding.horizontal + alignmentInset).round()};',
        );
        buffer.writeln(
          '    /** The gap before the divider that every column but the last draws at its right. */',
        );
        buffer.writeln(
          '    public static final int DIVIDER_GAP = ${row.columnDividerGap.round()};',
        );
        buffer.writeln(
          '    /** The room a header image takes before the text. */',
        );
        buffer.writeln(
          '    public static final int HEADER_IMAGE_GAP = ${TreeColumnImpl.headerImageGap.round()};',
        );
        buffer.writeln(
          '    private static final int CELL_INSET = ${row.cellMultiColumnPadding.left.round()};',
        );
        buffer.writeln(
          '    private static final int ALIGNMENT_INSET = ${alignmentInset.round()};',
        );
      }
    }
    buffer.writeln();
    if (fallbackWidth != null) {
      _writeComputeSize(
        buffer,
        widgetType: widgetType,
        nested: nested,
        measuresContent: measuresContent,
        themeClass: '${widgetType}ItemTheme',
        hasBorder: frameBorder != null,
      );
      buffer.writeln();
    }
    _writeRowDimension(
      buffer,
      widgetType: widgetType,
      method: 'getItemHeight',
      themeClass: '${widgetType}ItemTheme',
      constant: 'ROW_HEIGHT',
      padding: 'ROW_PADDING_VERTICAL',
      fontSensitive: rowFontSensitive,
      headerGuard: false,
      compactPadding: !compact
          ? null
          : compactUsesRowPadding
              ? 'ROW_PADDING_VERTICAL'
              : 'COMPACT_ROW_PADDING_VERTICAL',
    );
    buffer.writeln();
    _writeRowDimension(
      buffer,
      widgetType: widgetType,
      method: 'getHeaderHeight',
      themeClass: '${widgetType}HeaderTheme',
      constant: 'HEADER_HEIGHT',
      padding: 'HEADER_PADDING_VERTICAL',
      fontSensitive: headerFontSensitive,
      headerGuard: true,
    );
    if (!plain.hasExpander) {
      buffer.writeln('}');
      _writeSizesFile(widgetType, buffer);
      return;
    }

    final param = widgetType.toLowerCase();
    final itemType = '${widgetType}Item';
    buffer.writeln();
    buffer.writeln(
      '    /** Where a row\'s box starts: after the edge gap, or at 0 with columns, which start at 0. An owner-drawn row\'s overlay starts here. */',
    );
    buffer.writeln(
      '    public static double getRowLeft(Dart$widgetType $param) {',
    );
    buffer.writeln(
      '        return $param.getColumnCount() > 0 ? 0 : getEdgeGap($param);',
    );
    buffer.writeln('    }');
    buffer.writeln();
    buffer.writeln(
      '    /** The gap at the left edge of a $param without columns: a share of its width, rounded up to a whole unit as the client rounds it, so each row is drawn on whole pixels. */',
    );
    buffer.writeln(
      '    private static double getEdgeGap(Dart$widgetType $param) {',
    );
    buffer.writeln('        Rectangle bounds = $param.getBounds();');
    buffer.writeln(
      '        return Math.ceil((bounds != null ? bounds.width : 0) * EDGE_GAP_FRACTION);',
    );
    buffer.writeln('    }');
    // x of the left edge of a level's expand/collapse arrow, relative to the widget's top-left.
    // It sits inside the first column shown, which is not at 0 once the columns are reordered.
    buffer.writeln();
    buffer.writeln(
      '    /** Where an item\'s expander starts: inside the $param column, wherever the column order shows it. */',
    );
    buffer.writeln(
      '    public static double getExpanderLeft(Dart$widgetType $param, int level) {',
    );
    buffer.writeln(
      '        if ($param.getColumnCount() == 0) return getEdgeGap($param) + ITEM_PADDING_LEFT + ITEM_INDENT * level;',
    );
    buffer.writeln(
      '        double indent = $param.getColumnCount() > 1 ? ITEM_INDENT_WITH_COLS : ITEM_INDENT;',
    );
    buffer.writeln(
      '        return $_treeColumnLeft($param, 0) + indent * level;',
    );
    buffer.writeln('    }');
    // Where an item's own content begins, and what its parts are reported to take. These answer
    // {Widget}Item.getBounds()/getTextBounds() rather than computeSize, so they live beside the
    // geometry they are derived from instead of being hand-written into the file afterwards.
    final row = sizingTheme.extension<TreeThemeExtension>();
    if (row != null) {
      buffer.writeln();
      buffer.writeln(
        '    /** Where an item\'s first cell content starts: after its indent, the expander and any checkbox. */',
      );
      buffer.writeln(
        '    public static int getContentLeft(Dart$widgetType $param, $itemType item) {',
      );
      buffer.writeln(
        '        double left = getExpanderLeft($param, levelOf(item)) + EXPAND_ICON_SIZE + EXPAND_ICON_SPACING;',
      );
      buffer.writeln(
        '        if (($param.getStyle() & SWT.CHECK) != 0) left += CHECKBOX_SPACE;',
      );
      buffer.writeln('        return (int) Math.ceil(left);');
      buffer.writeln('    }');
      buffer.writeln();
      buffer.writeln('    /** The size an item\'s image is drawn at. */');
      buffer.writeln('    public static int getIconSize() {');
      buffer.writeln('        return ICON_SIZE;');
      buffer.writeln('    }');
      buffer.writeln();
      buffer.writeln(
        '    /** The width an image takes before the text, its spacing included. */',
      );
      buffer.writeln('    public static int getIconSpace() {');
      buffer.writeln('        return ICON_SPACE;');
      buffer.writeln('    }');
      buffer.writeln();
      buffer.writeln(
        '    /** Where a multi-column cell\'s content starts, from its column\'s left edge. */',
      );
      buffer.writeln('    public static int getCellInset(int alignment) {');
      buffer.writeln(
        '        return (alignment & (SWT.CENTER | SWT.RIGHT)) == 0 ? CELL_INSET + ALIGNMENT_INSET : CELL_INSET;',
      );
      buffer.writeln('    }');
      buffer.writeln();
      buffer.writeln(
        '    /** The width a cell\'s text is shown in: the text and its padding. */',
      );
      buffer.writeln(
        '    public static int getTextWidth($itemType item, int index) {',
      );
      buffer.writeln('        String text = item.getText(index);');
      buffer.writeln(
        '        TextStyle ts = ${widgetType}ItemTheme.get().textStyle().withStyleFrom(item.getFont(index));',
      );
      buffer.writeln(
        '        int width = text == null || text.isEmpty() ? 0 : (int) Math.ceil(FontMetricsUtil.getFontSize(text, ts).x());',
      );
      buffer.writeln('        return width + TEXT_PADDING;');
      buffer.writeln('    }');
      buffer.writeln();
      buffer.writeln('    static int levelOf($itemType item) {');
      buffer.writeln('        int level = 0;');
      buffer.writeln(
        '        for ($itemType parent = item.getParentItem(); parent != null; parent = parent.getParentItem()) {',
      );
      buffer.writeln('            level++;');
      buffer.writeln('        }');
      buffer.writeln('        return level;');
      buffer.writeln('    }');
    }
    buffer.writeln();
    buffer.writeln('    public static double getExpanderWidth() {');
    buffer.writeln('        return EXPAND_ICON_SIZE;');
    buffer.writeln('    }');
    // Whether x falls on an item's arrow. Leaves have none, matching the Flutter row, which only
    // claims the toggle band when the item has children. Native SWT resolves no item over the
    // twistie (TVHT_ONITEMBUTTON on Win32, the outline cell on macOS, left of the cell area on
    // GTK) — that null is what lets an application clear its selection on an arrow click, and
    // what Dart{Widget}.getItem(Point) reproduces.
    buffer.writeln();
    buffer.writeln(
      '    public static boolean isOverExpander(Dart$widgetType $param, $itemType item, int x) {',
    );
    buffer.writeln(
      '        if (item == null || item.getItemCount() == 0) return false;',
    );
    if (row == null) {
      buffer.writeln('        int level = 0;');
      buffer.writeln(
        '        for ($itemType parent = item.getParentItem(); parent != null; parent = parent.getParentItem()) {',
      );
      buffer.writeln('            level++;');
      buffer.writeln('        }');
      buffer.writeln('        double left = getExpanderLeft($param, level);');
    } else {
      buffer.writeln(
        '        double left = getExpanderLeft($param, levelOf(item));',
      );
    }
    buffer.writeln('        return x >= left && x < left + EXPAND_ICON_SIZE;');
    buffer.writeln('    }');
    buffer.writeln('}');
    _writeSizesFile(widgetType, buffer);
  }

  void _writeSizesFile(String widgetType, StringBuffer buffer) {
    final javaFile = File('$outputDir/${widgetType}Sizes.java');
    javaFile.writeAsStringSync(buffer.toString());
    print('Generated: ${javaFile.path}');
  }

  void _generateJavaWidgetThemeFromExtracted(
    String fqn,
    String widgetType,
    Map<String, Map<String, dynamic>>? themesByStyle,
  ) {
    // themesByStyle format: themeName -> styleName -> textStyle
    // If null, widget has no text - use TextStyle.def()
    // We need to generate methods for each theme: getNonDefaultTheme(), getDefaultTheme(), etc.

    final widgetClass = widgetName(fqn);

    // Check if all styles have the same textStyle for ALL themes
    // Also true when themesByStyle is null (no text, use default)
    bool allStylesSameForAllThemes = true;
    if (themesByStyle != null) {
      for (var themeEntry in themesByStyle.entries) {
        final stylesMap = themeEntry.value;
        Map<String, dynamic>? firstTextStyle;
        for (var textStyle in stylesMap.values) {
          if (firstTextStyle == null) {
            firstTextStyle = textStyle;
          } else {
            if (textStyle['fontFamily'] != firstTextStyle['fontFamily'] ||
                textStyle['fontSize'] != firstTextStyle['fontSize'] ||
                textStyle['fontWeight'] != firstTextStyle['fontWeight'] ||
                textStyle['fontItalic'] != firstTextStyle['fontItalic']) {
              allStylesSameForAllThemes = false;
              break;
            }
          }
        }
        if (!allStylesSameForAllThemes) break;
      }
    }

    final buffer = StringBuffer();
    buffer.writeln('package dev.equo.swt.size;');
    buffer.writeln();

    if (allStylesSameForAllThemes) {
      // Simple case: single textStyle across all styles (or no text at all)
      buffer.write(
        javaValueClass('${widgetClass}Theme', const [
          ('TextStyle', 'textStyle'),
        ]),
      );
      buffer.writeln('    public static ${widgetClass}Theme get() {');
      buffer.writeln(
        '        return Themes.getTheme().${widgetField(widgetClass)};',
      );
      buffer.writeln('    }');
      buffer.writeln();

      if (themesByStyle != null) {
        // Generate one method per theme with extracted text styles
        for (var themeEntry in themesByStyle.entries) {
          final themeName = themeEntry.key;
          final stylesMap = themeEntry.value;
          final textStyle = stylesMap.values.first; // All styles are the same

          final fontFamily = javaFontFamily(textStyle['fontFamily'] as String?);
          final fontSize = textStyle['fontSize'] ?? 12;
          final fontWeight = textStyle['fontWeight'] ?? 400;
          final fontItalic = textStyle['fontItalic'] ?? false;

          buffer.writeln(
            '    public static ${widgetClass}Theme get${themeName}Theme() {',
          );
          buffer.writeln(
            '        return new ${widgetClass}Theme(new TextStyle("$fontFamily", $fontSize, $fontItalic, $fontWeight${themeName != 'Default' && (textStyle['height'] ?? 0.0) != 0.0 ? ', ${textStyle['height']}' : ''}));',
          );
          buffer.writeln('    }');
          buffer.writeln();
        }
      } else {
        // No text component - generate default themes using TextStyle.def()
        for (var themeConfig in themesToMeasure) {
          final themeName = themeConfig.name;
          buffer.writeln(
            '    public static ${widgetClass}Theme get${themeName}Theme() {',
          );
          buffer.writeln(
            '        return new ${widgetClass}Theme(TextStyle.def());',
          );
          buffer.writeln('    }');
          buffer.writeln();
        }
      }
      buffer.writeln('}');
    } else {
      // Complex case: different textStyles per style
      buffer.writeln('import java.util.Map;');
      buffer.writeln();
      buffer.write(
        javaValueClass('${widgetClass}Theme', const [
          ('Map<String, TextStyle>', 'textStyles'),
        ]),
      );
      buffer.writeln('    public static ${widgetClass}Theme get() {');
      buffer.writeln(
        '        return Themes.getTheme().${widgetField(widgetClass)};',
      );
      buffer.writeln('    }');
      buffer.writeln();
      buffer.writeln('    public TextStyle getTextStyle(int style) {');

      // Use styles from first theme to generate the getTextStyle method
      // themesByStyle is guaranteed non-null here (else branch only reached when styles differ)
      final firstTheme = themesByStyle!.values.first;
      int count = 0;
      for (var styleName in firstTheme.keys) {
        final prefix = count == 0 ? '        if' : '        } else if';

        if (styleName.contains('|')) {
          final flags = styleName.split('|').map((s) => 'SWT.$s').join(' | ');
          buffer.writeln('$prefix ((style & ($flags)) != 0) {');
        } else {
          buffer.writeln('$prefix ((style & SWT.$styleName) != 0) {');
        }
        buffer.writeln('            return textStyles.get("$styleName");');
        count++;
      }

      final firstStyle = firstTheme.keys.first;
      buffer.writeln('        } else {');
      buffer.writeln('            return textStyles.get("$firstStyle");');
      buffer.writeln('        }');
      buffer.writeln('    }');
      buffer.writeln();

      // Generate one method per theme
      for (var themeEntry in themesByStyle!.entries) {
        final themeName = themeEntry.key;
        final stylesMap = themeEntry.value;

        buffer.writeln(
          '    public static ${widgetClass}Theme get${themeName}Theme() {',
        );
        buffer.writeln(
          '        Map<String, TextStyle> styles = new java.util.HashMap<>();',
        );

        final entries = <String>[];
        for (var styleEntry in stylesMap.entries) {
          final styleName = styleEntry.key;
          final textStyle = styleEntry.value;
          final fontFamily = javaFontFamily(textStyle['fontFamily'] as String?);
          final fontSize = textStyle['fontSize'] ?? 12;
          final fontWeight = textStyle['fontWeight'] ?? 400;
          final fontItalic = textStyle['fontItalic'] ?? false;
          entries.add(
            '        styles.put("$styleName", new TextStyle("$fontFamily", $fontSize, $fontItalic, $fontWeight${themeName != 'Default' && (textStyle['height'] ?? 0.0) != 0.0 ? ', ${textStyle['height']}' : ''}));',
          );
        }

        buffer.writeln(entries.join('\n'));
        buffer.writeln(
          '        return new ${widgetClass}Theme(java.util.Collections.unmodifiableMap(styles));',
        );
        buffer.writeln('    }');
        buffer.writeln();
      }
      buffer.writeln('}');
    }

    final themeFile = File('$outputDir/${widgetClass}Theme.java');
    themeFile.writeAsStringSync(buffer.toString());
    print('Generated: ${themeFile.path}');
  }

  String widgetField(String widgetType) =>
      widgetType[0].toLowerCase() + widgetType.substring(1);
}

// Test app that runs measurements.
//
// Keep its window visible for the whole run: macOS stops producing frames for an occluded window,
// and a run measures one case per frame, so it silently stalls until the window comes back.
class MeasurementApp extends StatefulWidget {
  final WidgetMeasurer measurer;

  const MeasurementApp({required this.measurer, super.key});

  @override
  State<MeasurementApp> createState() => _MeasurementAppState();
}

class _MeasurementAppState extends State<MeasurementApp> {
  GlobalKey _key = GlobalKey();
  bool _isRunning = false;

  /// Starts the next case on an empty registry, under a key nothing has been built with.
  ///
  /// Every case builds its own value for the same widget and none of them carry an id, so they all
  /// address one registry channel. The registry answers with the value it already holds for a
  /// channel, so without this each case would be measured rendering the first case's state.
  void _startNextCase() {
    VRegistry.instance.clear();
    _key = GlobalKey();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!widget.measurer.isPaused) {
        _startMeasuring();
      }
    });
  }

  void _startMeasuring() {
    if (_isRunning) return;
    _isRunning = true;
    _measureCurrentCase();
  }

  Future<void> _measureCurrentCase() async {
    if (widget.measurer.isPaused) {
      _isRunning = false;
      return;
    }

    // Always call measureCurrentCase to allow it to detect completion and trigger phase transitions
    final previousPhase = widget.measurer.currentPhase;
    await widget.measurer.measureCurrentCase(_key);

    // Continue if we transitioned phases OR if there are more cases in current phase
    final phaseChanged = widget.measurer.currentPhase != previousPhase;
    if ((phaseChanged || widget.measurer.hasMoreCases()) &&
        !widget.measurer.isPaused) {
      setState(() {
        _startNextCase();
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        _measureCurrentCase();
      });
    } else {
      _isRunning = false;
      setState(() {}); // Update UI to reflect completion
    }
  }

  Future<void> _measureSingleCase() async {
    // Save full state before measuring (measureCurrentCase may advance/transition)
    final savedPhase = widget.measurer.currentPhase;
    final savedThemeIndex = widget.measurer.currentThemeIndex;
    final savedIndex = widget.measurer.currentCaseIndex;
    final wasFinished = widget.measurer.isFinished;

    await widget.measurer.measureCurrentCase(_key);

    // Always restore state for manual single-case measurement
    widget.measurer.currentPhase = savedPhase;
    widget.measurer.currentThemeIndex = savedThemeIndex;
    widget.measurer.currentCaseIndex = savedIndex;
    widget.measurer.isFinished = wasFinished;

    setState(() {
      _startNextCase();
    });
  }

  void _onPlayPause() {
    setState(() {
      widget.measurer.togglePause();
    });
    if (!widget.measurer.isPaused) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _startMeasuring();
      });
    }
  }

  void _onPrevious() {
    setState(() {
      widget.measurer.goToPrevious();
      _startNextCase();
    });
    // Measure the case after navigating
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureSingleCase();
    });
  }

  void _onNext() {
    setState(() {
      widget.measurer.goToNext();
      _startNextCase();
    });
    // Measure the case after navigating
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureSingleCase();
    });
  }

  void _onCaseSelected(int? index) {
    if (index != null) {
      setState(() {
        widget.measurer.goToGlobalIndex(index);
        _startNextCase();
      });
      // Measure the selected case
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _measureSingleCase();
      });
    }
  }

  void _onRunCurrent() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureSingleCase();
    });
  }

  @override
  Widget build(BuildContext context) {
    final measurer = widget.measurer;
    final globalIdx = measurer.globalIndex;
    final totalCases = measurer.totalAllCases;
    final allCases = measurer.allCases;
    final currentPhase = measurer.currentPhase;

    // Display different info based on phase
    String phaseText;
    if (measurer.isFinished) {
      phaseText = 'Complete';
    } else if (currentPhase == 1) {
      phaseText = 'P1: Sizing';
    } else {
      final themeName = measurer.getCurrentThemeName();
      phaseText = 'P2: $themeName';
    }

    // Use a unique key for MaterialApp that changes when theme changes
    // This forces a complete rebuild when switching themes
    final appKey = ValueKey('theme_${measurer.currentThemeIndex}');

    return MaterialApp(
      key: appKey,
      title: "Widget Measurement",
      theme: measurer.getCurrentTheme(),
      darkTheme: measurer.getCurrentTheme(),
      themeMode: ThemeMode.light,
      home: Scaffold(
        appBar: AppBar(
          title: Stack(
            children: [
              // Phase info (left-aligned, vertically centered)
              // Positioned.fill(
              //   child: Align(
              //     alignment: Alignment.centerLeft,
              //     child: Text(measurer.isFinished ? phaseText : '$phaseText ${currentIndex + 1}/$totalCases', style: const TextStyle(fontSize: 14)),
              //   ),
              // ),
              // Buttons (truly centered)
              Positioned.fill(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.skip_previous),
                      onPressed: globalIdx > 0 ? _onPrevious : null,
                      tooltip: 'Previous',
                      iconSize: 20,
                    ),
                    IconButton(
                      icon: Icon(
                        measurer.isPaused ? Icons.play_arrow : Icons.pause,
                      ),
                      onPressed: _onPlayPause,
                      tooltip: measurer.isPaused ? 'Play' : 'Pause',
                      iconSize: 20,
                    ),
                    IconButton(
                      icon: const Icon(Icons.skip_next),
                      onPressed: globalIdx < totalCases - 1 ? _onNext : null,
                      tooltip: 'Next',
                      iconSize: 20,
                    ),
                    IconButton(
                      icon: const Icon(Icons.refresh),
                      onPressed: _onRunCurrent,
                      tooltip: 'Run current',
                      iconSize: 20,
                    ),
                    SizedBox(width: 8),
                    Text(
                      measurer.isFinished
                          ? phaseText
                          : '$phaseText ${globalIdx + 1}/$totalCases',
                      style: const TextStyle(fontSize: 14),
                    ),
                  ],
                ),
              ),
              // Dropdown (right-aligned)
              Align(
                alignment: Alignment.centerRight,
                child: SizedBox(
                  width: 360,
                  child: DropdownButton<int>(
                    value: globalIdx < totalCases ? globalIdx : null,
                    isExpanded: true,
                    underline: Container(),
                    items: List.generate(totalCases, (i) {
                      final entry = allCases[i];
                      final phase = entry.$1;
                      final themeIdx = entry.$2;
                      final caseItem = entry.$3;
                      final isSelected = i == globalIdx;
                      // Build label with phase info
                      String prefix;
                      if (phase == 1) {
                        prefix = 'P1';
                      } else {
                        final themeName =
                            measurer.themesToMeasure[themeIdx].name;
                        prefix = 'P2:$themeName';
                      }
                      return DropdownMenuItem<int>(
                        value: i,
                        child: Text(
                          '${i + 1}. [$prefix] ${caseItem.name}',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: isSelected ? Colors.indigo : null,
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                      );
                    }),
                    onChanged: _onCaseSelected,
                  ),
                ),
              ),
            ],
          ),
        ),
        body: measurer.buildCurrentCase(_key),
      ),
    );
  }
}
