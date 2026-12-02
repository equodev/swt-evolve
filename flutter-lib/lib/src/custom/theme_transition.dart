import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../impl/widget_config.dart';

/// Shows a theme switch as one cross-fade. [begin] covers the window with a picture of it as it is;
/// the next theme echo from Java, which comes once the application has repainted in the new theme,
/// fades that picture out over what is drawn then. Without an echo the picture fades after [maxWait].
class ThemeTransition extends StatefulWidget {
  final Widget child;

  const ThemeTransition({super.key, required this.child});

  static const Duration fadeDuration = Duration(milliseconds: 250);
  static const Duration maxWait = Duration(seconds: 3);

  static _ThemeTransitionState? _shown;

  /// Covers the window with a picture of it, to fade once the switch asked for next is drawn: on the
  /// first theme echo for which [answered] holds (any echo without one), so the late echo of an earlier
  /// switch does not lift it. Completes once the picture is set to cover the window, so the caller asks
  /// for the switch after: its answer takes longer than the frame that shows the picture. At once when
  /// there is no window to cover or a switch is already covered.
  static Future<void> begin({bool Function()? answered}) =>
      _shown?._begin(answered) ?? Future<void>.value();

  @override
  State<ThemeTransition> createState() => _ThemeTransitionState();
}

class _ThemeTransitionState extends State<ThemeTransition> with SingleTickerProviderStateMixin {
  final GlobalKey _window = GlobalKey();
  late final AnimationController _opacity =
      AnimationController(vsync: this, duration: ThemeTransition.fadeDuration, value: 1);
  ui.Image? _picture;
  int _flagsWhenCovered = -1;
  bool Function()? _answered;
  Timer? _giveUp;

  @override
  void initState() {
    super.initState();
    ThemeTransition._shown = this;
    configFlagsVersion.addListener(_flagsChanged);
  }

  @override
  void dispose() {
    if (ThemeTransition._shown == this) ThemeTransition._shown = null;
    configFlagsVersion.removeListener(_flagsChanged);
    _giveUp?.cancel();
    _opacity.dispose();
    _picture?.dispose();
    super.dispose();
  }

  Future<void> _begin(bool Function()? answered) async {
    if (_picture != null) return;
    final boundary = _window.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return;
    final ui.Image picture;
    try {
      picture = await boundary.toImage(pixelRatio: View.of(context).devicePixelRatio);
    } catch (_) {
      return; // the switch shows as it did before
    }
    if (!mounted || _picture != null) {
      picture.dispose();
      return;
    }
    setState(() {
      _picture = picture;
      _opacity.value = 1;
    });
    _flagsWhenCovered = configFlagsVersion.value;
    _answered = answered;
    _giveUp = Timer(ThemeTransition.maxWait, _reveal);
  }

  void _flagsChanged() {
    if (_picture == null || configFlagsVersion.value == _flagsWhenCovered) return;
    final answered = _answered;
    if (answered == null || answered()) _reveal();
  }

  Future<void> _reveal() async {
    _giveUp?.cancel();
    _giveUp = null;
    if (_picture == null || _opacity.isAnimating) return;
    // The frame built from the echo, and the one laying out what it restyled, are drawn first.
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await _opacity.reverse(from: 1);
    if (!mounted) return;
    final picture = _picture;
    setState(() => _picture = null);
    picture?.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final picture = _picture;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        RepaintBoundary(key: _window, child: widget.child),
        if (picture != null)
          Positioned.fill(
            child: IgnorePointer(
              child: FadeTransition(
                opacity: _opacity,
                child: RawImage(image: picture, fit: BoxFit.fill),
              ),
            ),
          ),
      ],
    );
  }
}
