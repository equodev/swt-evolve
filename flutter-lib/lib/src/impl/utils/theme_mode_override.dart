import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

/// The variant the main toolbar's light/dark button switched this client to, over the one Java
/// opened it in; null until then. The application is not told: it goes on in its own variant, and
/// the next launch opens in that one again.
final ValueNotifier<ThemeMode?> themeModeOverride = ValueNotifier(null);

typedef _Anchors = ({double ground, double text});

_Anchors? _from;
_Anchors? _to;

/// The last pair of themes the remap ran between, kept once it stops: pixels recorded under it are
/// brought back to the application's colours with it ([convertAppPixels]).
_Anchors? _lastFrom;
_Anchors? _lastTo;

/// Whether the variant painted is not the one the application chose its colours for.
bool get appColorsInverted => _from != null;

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

_Anchors _anchors(ThemeData theme) => (
      ground: HSLColor.fromColor(theme.colorScheme.surface).lightness,
      text: HSLColor.fromColor(theme.colorScheme.onSurface).lightness,
    );

/// [color] for the painted variant: its lightness moved along the line through the two themes'
/// grounds and texts, hue and saturation kept, so the application's ground lands on the painted
/// theme's ground and its text on the painted theme's text.
Color remapAppColor(Color color) {
  final from = _from, to = _to;
  if (from == null || to == null || from.text == from.ground) return color;
  final hsl = HSLColor.fromColor(color);
  final t = (hsl.lightness - from.ground) / (from.text - from.ground);
  final lightness = (to.ground + t * (to.text - to.ground)).clamp(0.0, 1.0);
  return hsl.withLightness(lightness).toColor().withAlpha(color.alpha);
}

/// Moves premultiplied RGBA [pixels], painted while [appColorsInverted] was [recordedInverted], to
/// the colours they take when it is [targetInverted], as [remapAppColor] moves one colour; in
/// place. Returns false when there is nothing to move.
bool convertAppPixels(Uint8List pixels, {required bool recordedInverted, required bool targetInverted}) {
  if (recordedInverted == targetInverted) return false;
  final from = _lastFrom, to = _lastTo;
  if (from == null || to == null || from.text == from.ground || to.text == to.ground) return false;
  // Forward maps the application's lightness onto the painted theme's; backward undoes it.
  final src = recordedInverted ? to : from, dst = recordedInverted ? from : to;
  final scale = (dst.text - dst.ground) / (src.text - src.ground);
  for (var i = 0; i < pixels.length; i += 4) {
    final a = pixels[i + 3];
    if (a == 0) continue;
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
  return true;
}
