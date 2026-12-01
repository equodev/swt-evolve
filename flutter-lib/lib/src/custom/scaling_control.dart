import 'package:flutter/material.dart';

import '../impl/widget_config.dart';
import '../theme/theme_extensions/scaling_scale_theme_extension.dart';
import 'toolbar_icon_button.dart';

/// Sets the app's scale in whole percents: - and + move to the previous or next multiple of the
/// theme's step, and the field between them takes a typed percentage, applied on submit or focus
/// loss and clamped to the theme's range.
class ScalingScaleControl extends StatefulWidget {
  const ScalingScaleControl({super.key});

  @override
  State<ScalingScaleControl> createState() => _ScalingScaleControlState();
}

class _ScalingScaleControlState extends State<ScalingScaleControl> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  double _scale = 1.0;
  bool _hovered = false;

  /// Whether the user typed in the field since it last showed the scale; only typed text is
  /// committed, so an untouched field keeps following the scale.
  bool _edited = false;

  int get _percent => _toPercent(_scale);

  static int _toPercent(double scale) => (scale * 100).round();

  @override
  void initState() {
    super.initState();
    _scale = appScaleNotifier.value;
    _controller.text = '$_percent';
    appScaleNotifier.addListener(_onExternalScaleChange);
    _focusNode.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    appScaleNotifier.removeListener(_onExternalScaleChange);
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onExternalScaleChange() {
    final v = appScaleNotifier.value;
    if (v == _scale) return;
    setState(() => _scale = v);
    if (!_edited) _controller.text = '$_percent';
  }

  void _onFocusChange() {
    if (!mounted) return;
    setState(() {});
    if (!_focusNode.hasFocus) _commitField();
  }

  ScalingScaleThemeExtension? get _ext =>
      Theme.of(context).extension<ScalingScaleThemeExtension>();

  void _applyPercent(int percent) {
    final ext = _ext;
    if (ext == null) return;
    final clamped = percent.clamp(_toPercent(ext.scaleMin), _toPercent(ext.scaleMax));
    _edited = false;
    _controller.text = '$clamped';
    if (clamped == _percent) return;
    final scale = clamped / 100;
    setState(() => _scale = scale);
    setAppScaleOverride(scale);
  }

  void _commitField() {
    final typed = double.tryParse(_controller.text.replaceAll('%', '').trim());
    if (!_edited || typed == null || !typed.isFinite) {
      _edited = false;
      _controller.text = '$_percent';
      return;
    }
    _applyPercent(typed.round());
  }

  void _step(int direction) {
    final ext = _ext;
    if (ext == null) return;
    final step = _toPercent(ext.scaleStep);
    final current = _percent;
    final onGrid = current % step == 0;
    final floor = current - current % step;
    _applyPercent(direction > 0
        ? floor + step
        : (onGrid ? current - step : floor));
  }

  Widget _stepButton(ScalingScaleThemeExtension ext,
      {required IconData icon, required String tooltip, required VoidCallback? onTap}) {
    return ToolbarIconButton(
      icon: icon,
      tooltip: tooltip,
      onTap: onTap,
      iconSize: ext.stepIconSize,
      padding: ext.stepButtonPadding,
      color: onTap == null ? ext.stepIconDisabledColor : ext.stepIconColor,
      radius: ext.buttonRadius,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ext = _ext;
    if (ext == null) return const SizedBox.shrink();

    final textStyle = TextStyle(fontSize: ext.labelTextSize, color: ext.labelTextColor);

    final control = Material(
      type: MaterialType.transparency,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _stepButton(ext,
              icon: Icons.remove,
              tooltip: ext.decreaseTooltip,
              onTap: _percent > _toPercent(ext.scaleMin) ? () => _step(-1) : null),
          SizedBox(
            width: ext.fieldWidth,
            child: MouseRegion(
              onEnter: (_) => setState(() => _hovered = true),
              onExit: (_) => setState(() => _hovered = false),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _focusNode.requestFocus,
                child: DecoratedBox(
                  // The box shows only while hovered or edited; at rest its border is transparent
                  // rather than absent, so the field keeps its size.
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(ext.fieldBorderRadius),
                    border: Border.all(
                        width: ext.fieldBorderWidth,
                        color: _focusNode.hasFocus
                            ? ext.fieldFocusedBorderColor
                            : _hovered
                                ? ext.fieldHoverBorderColor
                                : ext.fieldRestBorderColor),
                  ),
                  child: Padding(
                    padding: ext.fieldPadding,
                    // The number is only as wide as its text so the % stays next to it, centred
                    // as a pair, while it is edited as well as at rest.
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: IntrinsicWidth(
                            child: TextField(
                              controller: _controller,
                              focusNode: _focusNode,
                              style: textStyle,
                              keyboardType: TextInputType.number,
                              textInputAction: TextInputAction.done,
                              onChanged: (_) => _edited = true,
                              onSubmitted: (_) => _commitField(),
                              decoration: const InputDecoration.collapsed(hintText: null),
                            ),
                          ),
                        ),
                        Text('%', style: textStyle),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          _stepButton(ext,
              icon: Icons.add,
              tooltip: ext.increaseTooltip,
              onTap: _percent < _toPercent(ext.scaleMax) ? () => _step(1) : null),
          SizedBox(width: ext.trailingGap),
        ],
      ),
    );
    // The app's zoom shrinks every Text widget back to its unzoomed size while the field's box and
    // the -/+ icons grow with it; the control's text opts out so the control keeps its proportions
    // at every scale.
    return MediaQuery.withNoTextScaling(child: control);
  }
}
