import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

/// The variant the main toolbar's light/dark button switched this client to, over the one Java
/// opened it in, when no [onThemeModePicked] is set; null until then. The application is not told: it
/// goes on in its own variant, and the next launch opens in that one again.
final ValueNotifier<ThemeMode?> themeModeOverride = ValueNotifier(null);

/// Asks the application to paint [ThemeMode.light] or [ThemeMode.dark], as a palette pick of that
/// variant does, so the application's own colours and theme follow the light/dark button; null when
/// the build has no channel for it, and the button then sets [themeModeOverride].
void Function(ThemeMode mode)? onThemeModePicked;

/// What the light/dark button does to switch to [mode].
void switchThemeMode(ThemeMode mode) {
  final pick = onThemeModePicked;
  if (pick != null) {
    pick(mode);
  } else {
    themeModeOverride.value = mode;
  }
}

/// The lightness of a theme's ground and of its text.
typedef ThemeAnchors = ({double ground, double text});

/// The theme the application chose its colours for and the painted one.
typedef ThemeRemap = ({ThemeAnchors from, ThemeAnchors to});

ThemeAnchors? _from;
ThemeAnchors? _to;

/// The last pair of themes the remap ran between, kept once it stops: pixels recorded under it are
/// brought back to the application's colours with it ([convertAppPixels]).
ThemeAnchors? _lastFrom;
ThemeAnchors? _lastTo;

/// Whether the variant painted is not the one the application chose its colours for.
bool get appColorsInverted => _from != null;

/// The lightness of the ground and the text of the theme the application chose its colours for
/// ([from]) and of the painted one ([to]) while [appColorsInverted]; null otherwise.
ThemeRemap? get appColorRemapAnchors {
  final from = _from, to = _to;
  return from == null || to == null ? null : (from: from, to: to);
}

/// Remaps application colours from [chosenFor], the theme the application chose them for, to
/// [painted]; null for either when they are the same variant.
void setAppColorRemap(ThemeData? chosenFor, ThemeData? painted) {
  _from = chosenFor == null || painted == null ? null : _anchors(chosenFor);
  _to = _from == null ? null : _anchors(painted!);
  if (_from != null) {
    _lastFrom = _from;
    _lastTo = _to;
  }
}

ThemeAnchors? _groundFrom;
ThemeAnchors? _groundTo;

/// How far from a theme's ground toward its text a colour still counts as one of its grounds, and the
/// chroma it may have: a white or tinted row does, a selection, an accent or a navy band does not.
const double _groundShare = 1 / 3;
const double _groundChroma = 0.2;

/// The text of the painted variant: the theme's, and the one the Display answers as its system
/// foreground. A colour equal to one followed the pick, whatever it fills.
Set<int> _textPainted = const {};
const Color _lightSystemText = Color(0xFF000000);
const Color _darkSystemText = Color(0xFFE6E8EB);

/// Moves the grounds an application chose for [launch], the variant it started in, to [painted]
/// once the user picked the other variant for the session; null for either when none was picked.
/// The application goes on handing out those colours, next to the ones that did follow the pick.
void setAppGroundRemap(ThemeData? launch, ThemeData? painted) {
  _groundFrom = launch == null || painted == null ? null : _anchors(launch);
  _groundTo = _groundFrom == null ? null : _anchors(painted!);
  _textPainted = _groundFrom == null
      ? const {}
      : {
          painted!.colorScheme.onSurface.toARGB32(),
          (painted.brightness == Brightness.dark ? _darkSystemText : _lightSystemText).toARGB32(),
        };
}

/// Whether [appGround] can answer another colour than [remapAppColor].
bool get appGroundsMoved => _groundFrom != null;

/// What application colours are painted by now, equal for as long as they are painted the same: a
/// scene drawn under another one has to be drawn again.
Object get appColorState => (appColorsInverted, _groundFrom, _groundTo);

/// [appColorState] while application colours are painted as given.
const Object appColorsAsGiven = (false, null, null);

/// [color], an application colour that has not been remapped, as a ground is painted: one chosen for
/// the variant the application started in moves from there to the painted variant, any other as
/// [remapAppColor] moves it. A colour that followed the pick is the painted variant's and stays.
Color appGround(Color color) {
  final from = _groundFrom, to = _groundTo;
  if (from == null ||
      to == null ||
      _textPainted.contains(color.withAlpha(255).toARGB32()) ||
      !_isGround(HSLColor.fromColor(color).lightness, _chroma(color), from)) {
    return remapAppColor(color);
  }
  return _moved(color, from, to);
}

double _chroma(Color c) => math.max(c.r, math.max(c.g, c.b)) - math.min(c.r, math.min(c.g, c.b));

bool _isGround(double lightness, double chroma, ThemeAnchors theme) =>
    theme.text != theme.ground &&
    chroma <= _groundChroma &&
    (lightness - theme.ground) / (theme.text - theme.ground) <= _groundShare;

/// The pick in force, for an image drawn now: the application keeps the image, so it can be shown
/// after another pick with the grounds of this one in it. Null while there is none.
Object? get appGroundPick {
  final from = _groundFrom, to = _groundTo;
  return from == null || to == null || appColorsInverted ? null : (launch: from, picked: to);
}

/// [pick], an [appGroundPick], as the numbers that carry it to another page; none for null.
List<double> groundPickNumbers(Object? pick) {
  if (pick == null) return const [];
  final (:launch, :picked) = pick as ({ThemeAnchors launch, ThemeAnchors picked});
  return [launch.ground, launch.text, picked.ground, picked.text];
}

/// The [appGroundPick] [groundPickNumbers] wrote as [numbers].
Object? groundPickOf(List<double> numbers) => numbers.length != 4
    ? null
    : (
        launch: (ground: numbers[0], text: numbers[1]),
        picked: (ground: numbers[2], text: numbers[3])
      );

/// Moves premultiplied RGBA [pixels], rows of [width] in the application's colours, to the painted
/// variant when they are a ground: one colour, or a band between two, whose ends are grounds. A
/// drawing is none. [drawnUnder] is the [appGroundPick] they were drawn under: one drawn for the
/// painted variant moves only when it is a band that mixes in a ground of the other. In place;
/// returns false, with nothing moved, when they are no ground to move.
bool moveGroundPixels(Uint8List pixels, int width, [Object? drawnUnder]) {
  final drawn = drawnUnder as ({ThemeAnchors launch, ThemeAnchors picked})?;
  final painted = _groundTo ?? _to ?? drawn?.launch;
  final sources = [?(_groundFrom ?? drawn?.launch), ?drawn?.picked];
  if (painted == null || sources.isEmpty) return false;
  final ends = _bandEnds(pixels, width);
  if (ends == null) return false;

  // The theme an end is a ground of, [painted] before the others; null when of none.
  ThemeAnchors? themeOf(_End end) {
    for (final theme in [painted, ...sources]) {
      if (_isGround(end.lightness, end.chroma, theme)) return theme;
    }
    return null;
  }

  final (low, high) = ends;
  final lowTheme = themeOf(low), highTheme = themeOf(high);
  if (lowTheme == null || highTheme == null) return false;
  if (lowTheme != highTheme) {
    _movePixels(pixels, (
      ground: low.lightness,
      text: high.lightness
    ), (
      ground: _movedLightness(low.lightness, lowTheme, painted),
      text: _movedLightness(high.lightness, highTheme, painted)
    ));
    return true;
  }
  if (lowTheme == painted || (drawn != null && _sameVariant(drawn.picked, painted))) return false;
  _movePixels(pixels, lowTheme, painted);
  return true;
}

bool _sameVariant(ThemeAnchors a, ThemeAnchors b) => (a.text > a.ground) == (b.text > b.ground);

typedef _End = ({double lightness, double chroma});

/// The darkest and the lightest colour of [pixels] when every row, or every column, is of one colour,
/// told from at most [_samples] rows and columns of them; null for a drawing.
(_End, _End)? _bandEnds(Uint8List pixels, int width) {
  final height = pixels.length ~/ (width * 4);
  if (height == 0) return null;
  final xs = _sampled(width), ys = _sampled(height);
  // The renderer dithers a gradient, which sets neighbours up to three steps apart on Metal.
  bool same(int i, int j) {
    for (var c = 0; c < 4; c++) {
      if ((pixels[i + c] - pixels[j + c]).abs() > 3) return false;
    }
    return true;
  }

  int at(int x, int y) => (y * width + x) * 4;
  if (!ys.every((y) => xs.every((x) => same(at(x, y), at(0, y)))) &&
      !xs.every((x) => ys.every((y) => same(at(x, y), at(x, 0))))) {
    return null;
  }
  _End? low, high;
  for (final y in ys) {
    for (final x in xs) {
      final i = at(x, y), a = pixels[i + 3];
      if (a == 0) continue;
      final r = pixels[i], g = pixels[i + 1], b = pixels[i + 2];
      final maxC = math.max(r, math.max(g, b)), minC = math.min(r, math.min(g, b));
      final end = (lightness: (maxC + minC) / 2 / a, chroma: (maxC - minC) / a);
      if (low == null || end.lightness < low.lightness) low = end;
      if (high == null || end.lightness > high.lightness) high = end;
    }
  }
  return low == null ? null : (low, high!);
}

const int _samples = 128;

/// At most [_samples] indexes below [length], evenly spread, with the first and the last.
List<int> _sampled(int length) => length <= _samples
    ? [for (var i = 0; i < length; i++) i]
    : [for (var i = 0; i < _samples; i++) i * (length - 1) ~/ (_samples - 1)];

ThemeAnchors _anchors(ThemeData theme) => (
      ground: HSLColor.fromColor(theme.colorScheme.surface).lightness,
      text: HSLColor.fromColor(theme.colorScheme.onSurface).lightness,
    );

/// [color] for the painted variant: its lightness moved along the line through the two themes'
/// grounds and texts, hue and saturation kept, so the application's ground lands on the painted
/// theme's ground and its text on the painted theme's text.
Color remapAppColor(Color color) {
  final from = _from, to = _to;
  if (from == null || to == null || from.text == from.ground) return color;
  return _moved(color, from, to);
}

Color _moved(Color color, ThemeAnchors from, ThemeAnchors to) {
  final hsl = HSLColor.fromColor(color);
  return hsl
      .withLightness(_movedLightness(hsl.lightness, from, to))
      .toColor()
      .withAlpha(color.alpha);
}

double _movedLightness(double lightness, ThemeAnchors from, ThemeAnchors to) {
  final t = (lightness - from.ground) / (from.text - from.ground);
  return (to.ground + t * (to.text - to.ground)).clamp(0.0, 1.0);
}

/// Moves premultiplied RGBA [pixels], painted while [appColorsInverted] was [recordedInverted], to
/// the colours they take when it is [targetInverted], as [remapAppColor] moves one colour; in
/// place. Returns false when there is nothing to move.
bool convertAppPixels(Uint8List pixels, {required bool recordedInverted, required bool targetInverted}) {
  if (recordedInverted == targetInverted) return false;
  final from = _lastFrom, to = _lastTo;
  if (from == null || to == null || from.text == from.ground || to.text == to.ground) return false;
  // Forward maps the application's lightness onto the painted theme's; backward undoes it.
  _movePixels(pixels, recordedInverted ? to : from, recordedInverted ? from : to);
  return true;
}

void _movePixels(Uint8List pixels, ThemeAnchors src, ThemeAnchors dst) {
  final scale = (dst.text - dst.ground) / (src.text - src.ground);
  // A run of one colour is worked out once.
  var r0 = -1, g0 = -1, b0 = -1, a0 = -1;
  for (var i = 0; i < pixels.length; i += 4) {
    final a = pixels[i + 3];
    if (a == 0) {
      a0 = -1;
      continue;
    }
    if (pixels[i] == r0 && pixels[i + 1] == g0 && pixels[i + 2] == b0 && a == a0) {
      pixels[i] = pixels[i - 4];
      pixels[i + 1] = pixels[i - 3];
      pixels[i + 2] = pixels[i - 2];
      continue;
    }
    r0 = pixels[i];
    g0 = pixels[i + 1];
    b0 = pixels[i + 2];
    a0 = a;
    final r = pixels[i] / a, g = pixels[i + 1] / a, b = pixels[i + 2] / a;
    final maxC = math.max(r, math.max(g, b)), minC = math.min(r, math.min(g, b));
    final l = (maxC + minC) / 2;
    final nl = (dst.ground + (l - src.ground) * scale).clamp(0.0, 1.0);
    final chroma = maxC - minC;
    double nr, ng, nb;
    if (chroma == 0) {
      nr = ng = nb = nl;
    } else {
      // Same hue and HSL saturation, the new lightness.
      final s = chroma / (1 - (2 * l - 1).abs());
      final nChroma = (1 - (2 * nl - 1).abs()) * s;
      final m = nl - nChroma / 2;
      final k = nChroma / chroma;
      nr = m + (r - minC) * k;
      ng = m + (g - minC) * k;
      nb = m + (b - minC) * k;
    }
    pixels[i] = (nr.clamp(0.0, 1.0) * a).round();
    pixels[i + 1] = (ng.clamp(0.0, 1.0) * a).round();
    pixels[i + 2] = (nb.clamp(0.0, 1.0) * a).round();
  }
}
