import 'dart:convert';
import 'dart:ui' show Color;

import '../theme/theme_extensions/scrolledcomposite_theme_extension.dart';

/// The id of the `<style>` element that carries [browserScrollbarCss] in a Browser's document.
const String browserScrollbarStyleId = 'evolve-scrollbar-style';

/// The attribute of a Browser's web iframe that holds [browserScrollbarCss], for the documents the
/// app server serves into it to apply as they start (`BrowserFunctionBootstrap` in swt_native).
const String browserScrollbarStyleAttribute = 'data-evolve-scrollbar-style';

/// The stylesheet that draws a Browser document's scroll bars as the application draws its own
/// (see the scroll bar of `canvas_evolve.dart`): a rounded thumb in the theme's colours over a
/// transparent track, without arrow buttons.
///
/// The `::-webkit-scrollbar` rules cover every engine a Browser runs on (Chromium, WebView2,
/// WebKitGTK, WKWebView). `scrollbar-color` is given only where those rules are not understood
/// (Firefox), because Chromium ignores them for an element that has it. The rules are meant to go
/// ahead of the document's own, so that a page that styles its scroll bars keeps its style.
String browserScrollbarCss(ScrolledCompositeThemeExtension theme) {
  final thickness = _px(theme.scrollbarThickness);
  final radius = _px(theme.scrollbarRadius);
  final minLength = _px(theme.scrollbarMinThumbLength);
  final thumb = _css(theme.scrollbarThumbColor);
  final hover = _css(theme.scrollbarThumbHoverColor);
  final track = _css(theme.scrollbarTrackColor.withValues(alpha: theme.scrollbarTrackColor.a * 0.5));
  return '::-webkit-scrollbar{width:$thickness;height:$thickness;background-color:transparent}'
      '::-webkit-scrollbar-button{display:none}'
      '::-webkit-scrollbar-track,::-webkit-scrollbar-corner{background-color:transparent}'
      '::-webkit-scrollbar-track:hover{background-color:$track}'
      '::-webkit-scrollbar-thumb{background-color:$thumb;border-radius:$radius;'
      'min-width:$minLength;min-height:$minLength}'
      '::-webkit-scrollbar-thumb:hover,::-webkit-scrollbar-thumb:active{background-color:$hover}'
      '@supports not selector(::-webkit-scrollbar){'
      ':where(html){scrollbar-color:$thumb transparent;scrollbar-width:thin}}';
}

/// A script that puts [css] in the document it runs in, as the first style of the document, or
/// replaces the one an earlier run put there. It also works at document start, before the
/// document has an element.
String browserScrollbarStyleScript(String css) => '(function(css){'
    'function put(){var s=document.getElementById("$browserScrollbarStyleId");'
    'if(!s){var r=document.head||document.documentElement;if(!r)return false;'
    's=document.createElement("style");s.id="$browserScrollbarStyleId";r.insertBefore(s,r.firstChild);}'
    'if(s.textContent!==css)s.textContent=css;return true;}'
    'if(!put())new MutationObserver(function(m,o){if(put())o.disconnect();})'
    '.observe(document,{childList:true});'
    '})(${jsonEncode(css)});';

String _px(double value) => '${value.toStringAsFixed(value == value.roundToDouble() ? 0 : 2)}px';

String _css(Color color) {
  int channel(double value) => (value * 255).round().clamp(0, 255);
  final alpha = color.a.toStringAsFixed(3);
  return 'rgba(${channel(color.r)},${channel(color.g)},${channel(color.b)},$alpha)';
}
