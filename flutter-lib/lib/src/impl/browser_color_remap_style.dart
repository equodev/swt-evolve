import 'package:flutter/material.dart' show kThemeAnimationDuration;

import 'utils/theme_mode_override.dart' show ThemeRemap;

/// The stylesheet that moves a Browser document's colours to the painted variant while the light/dark
/// button paints the other one than the application chose its colours for (`appColorRemapAnchors`),
/// as `remapAppColor` moves the application's own: lightness along the line through the two themes'
/// grounds and texts, hue kept. Without a remap it only declares the fade.
///
/// Only a document that declares, with a `color-scheme` meta, the one variant the application chose
/// its colours for is moved: it was built for that variant. A page that declares nothing, or both
/// schemes, is shown as it is. Raster images, videos, canvases and nested frames get the inverse
/// filter, so a picture keeps its colours, as `moveGroundPixels` leaves a drawing alone; the darkest
/// and most saturated tones only approximately, since each filter step clamps to 0..1. SVG images and
/// drawings are icons drawn for the page's ground, so they move with the document, as do CSS
/// background images.
String browserColorRemapCss(ThemeRemap? remap) {
  // Present with and without a remap, so that the filter fades in and out with the theme. `:where`
  // keeps it below the page's own rules, which win over the fade.
  final fade = [
    for (final scheme in const ['light', 'dark'])
      ':where(${_singleScheme(scheme)},${_singleScheme(scheme)} $_media)'
          '{transition:filter ${kThemeAnimationDuration.inMilliseconds}ms}',
  ].join();
  if (remap == null) return fade;
  final from = remap.from, to = remap.to;
  if (from.text == from.ground) return fade;
  // invert() turns lightness L into u = 1 - L; contrast(c) brightness(b) then gives
  // b*((u - 0.5)*c + 0.5), which must equal to.ground + (L - from.ground)*k. Contrast goes first so
  // that no step leaves 0..1 for a lightness between the two themes' text and ground.
  final k = (to.text - to.ground) / (from.text - from.ground);
  final slope = -k;
  final intercept = to.ground + (1 - from.ground) * k;
  final brightness = slope + 2 * intercept;
  if (slope <= 0 || brightness <= 0) return fade;
  final contrast = slope / brightness;
  final scheme = from.ground > from.text ? 'light' : 'dark';
  final document = _singleScheme(scheme);
  final filter = 'invert(1) hue-rotate(180deg) contrast(${_n(contrast)}) brightness(${_n(brightness)})';
  final inverse =
      'brightness(${_n(1 / brightness)}) contrast(${_n(1 / contrast)}) hue-rotate(180deg) invert(1)';
  return '$fade$document{filter:$filter!important}'
      '$document $_media{filter:$inverse!important}';
}

const _media =
    ':is(img:not([src*=".svg" i]):not([src^="data:image/svg" i]),video,canvas,iframe)';

/// A document whose `color-scheme` meta names [scheme] and not the other one, in any order.
String _singleScheme(String scheme) {
  final other = scheme == 'light' ? 'dark' : 'light';
  return 'html:has(> head > meta[name="color-scheme" i][content~="$scheme" i]'
      ':not([content~="$other" i]))';
}

String _n(double value) => value.toStringAsFixed(4);
