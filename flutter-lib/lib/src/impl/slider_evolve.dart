import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../gen/event.dart';
import '../gen/slider.dart';
import '../gen/swt.dart';
import '../gen/widget.dart';
import '../impl/control_evolve.dart';
import '../theme/theme_extensions/scrolledcomposite_theme_extension.dart';
import '../theme/theme_extensions/slider_theme_extension.dart';
import 'utils/scroll_bar_painter.dart';
import 'utils/timed_layout_builder.dart';
import 'utils/widget_utils.dart';

class SliderImpl<T extends SliderSwt, V extends VSlider>
    extends ControlImpl<T, V> {
  @override
  Widget build(BuildContext context) {
    final widgetTheme = Theme.of(context).extension<SliderThemeExtension>()!;
    final scrollTheme =
        Theme.of(context).extension<ScrolledCompositeThemeExtension>()!;

    final minimum = state.minimum ?? widgetTheme.minimum;
    final maximum = state.maximum ?? widgetTheme.maximum;
    final selection = state.selection ?? widgetTheme.selection;
    final pageIncrement = state.pageIncrement ?? widgetTheme.pageIncrement;
    final thumb = state.thumb ?? widgetTheme.thumb;

    final travelMaximum = maximum - thumb < minimum ? minimum : maximum - thumb;
    final currentValue = selection!.clamp(minimum, travelMaximum).toDouble();
    final range = maximum - minimum;
    final visible = range <= 0 ? 1.0 : (thumb / range).clamp(0.0, 1.0);

    final enabled = state.enabled ?? true;
    final isVertical = hasStyle(state.style, SWT.VERTICAL);

    final hasValidBounds = hasBounds(state.bounds);
    final double width;
    final double height;

    if (hasValidBounds) {
      width = state.bounds!.width.toDouble();
      height = state.bounds!.height.toDouble();
    } else {
      if (isVertical) {
        width = widgetTheme.minVerticalWidth;
        height = widgetTheme.minVerticalHeight;
      } else {
        width = widgetTheme.minWidth;
        height = widgetTheme.minHeight;
      }
    }

    // The application's background is the track, its foreground the thumb.
    final appBackground = getBackgroundColor(
        context: context, background: state.background, defaultColor: null);
    Color thumbColor(Color themed) => getForegroundColor(
          context: context,
          foreground: state.foreground,
          defaultColor: themed,
          minContrast: widgetTheme.minTextContrast,
          background: appBackground,
        );

    return wrap(
      _StyledSlider(
        value: currentValue,
        min: minimum.toDouble(),
        max: travelMaximum.toDouble(),
        visible: visible,
        pageIncrement: pageIncrement.toDouble(),
        enabled: enabled,
        width: width,
        height: height,
        isVertical: isVertical,
        thumbColor: thumbColor(
            scrollBarThumbColor(scrollTheme, active: false, enabled: enabled)),
        activeThumbColor: thumbColor(
            scrollBarThumbColor(scrollTheme, active: true, enabled: enabled)),
        trackColor: appBackground ?? Colors.transparent,
        thickness: scrollTheme.scrollbarThickness,
        radius: scrollTheme.scrollbarRadius,
        onChanged: (value, detail) {
          state.selection = value.round();
          var e = VEvent()
            ..index = state.selection
            ..detail = detail;
          widget.sendSelectionSelection(state, e);
        },
        onChangeEnd: (value) {
          // GTK ignores the second press of a double click on a range: one that moved nothing
          // reports nothing.
          if (isRepeatPress && value.round() == state.selection) return;
          state.selection = value.round();
          var e = VEvent()..index = state.selection;
          widget.sendSelectionDefaultSelection(state, e);
        },
      ),
    );
  }
}

class _StyledSlider extends StatefulWidget {
  final double value;
  final double min;
  final double max;
  final double visible;
  final double pageIncrement;
  final bool enabled;
  final SliderScrollBarChanged onChanged;
  final ValueChanged<double> onChangeEnd;
  final double width;
  final double height;
  final bool isVertical;
  final Color thumbColor;
  final Color activeThumbColor;
  final Color trackColor;
  final double thickness;
  final double radius;

  const _StyledSlider({
    required this.value,
    required this.min,
    required this.max,
    required this.visible,
    required this.pageIncrement,
    required this.enabled,
    required this.onChanged,
    required this.onChangeEnd,
    required this.width,
    required this.height,
    required this.isVertical,
    required this.thumbColor,
    required this.activeThumbColor,
    required this.trackColor,
    required this.thickness,
    required this.radius,
  });

  @override
  _StyledSliderState createState() => _StyledSliderState();
}

class _StyledSliderState extends State<_StyledSlider> {
  double? _localValue;
  bool _dragging = false;
  Timer? _replay;
  int? _sentSelection;
  /// Pages end without a Selection; a thumb moved to the pointer ends with one (NONE).
  int _lastDetail = SWT.NONE;

  static const Duration _replayQuiet = Duration(milliseconds: 250);

  @override
  void dispose() {
    _replay?.cancel();
    super.dispose();
  }

  void _awaitReplay() {
    _replay?.cancel();
    _replay = Timer(_replayQuiet, () {
      if (!mounted) return;
      setState(() {
        _replay = null;
        _localValue = null;
      });
    });
  }

  @override
  void didUpdateWidget(_StyledSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_dragging) return;

    if (widget.min != oldWidget.min || widget.max != oldWidget.max) {
      _replay?.cancel();
      _replay = null;
      _localValue = null;
      return;
    }
    if (widget.value == oldWidget.value) return;

    if (_replay != null) {
      _awaitReplay();
      return;
    }

    _localValue = null;
  }

  @override
  Widget build(BuildContext context) {
    final displayValue = _localValue ?? widget.value;

    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: SliderScrollBar(
        value: displayValue.clamp(widget.min, widget.max),
        min: widget.min,
        max: widget.max,
        visible: widget.visible,
        pageIncrement: widget.pageIncrement,
        vertical: widget.isVertical,
        thumbColor: widget.thumbColor,
        activeThumbColor: widget.activeThumbColor,
        trackColor: widget.trackColor,
        thickness: widget.thickness,
        radius: widget.radius,
        onChangeStart: widget.enabled
            ? (_) {
                _replay?.cancel();
                _replay = null;
                _dragging = true;
                _sentSelection = null;
                _lastDetail = SWT.NONE;
              }
            : null,
        onChanged: widget.enabled
            ? (value, detail) {
                setState(() {
                  _localValue = value;
                });
                final selection = value.round();
                if (selection == _sentSelection) return;
                _sentSelection = selection;
                _lastDetail = detail;
                widget.onChanged(value, detail);
              }
            : null,
        onChangeEnd: widget.enabled
            ? (value) {
                final committed =
                    value.roundToDouble().clamp(widget.min, widget.max);
                setState(() {
                  _dragging = false;
                  _localValue = committed;
                });
                _sentSelection = committed.round();
                _awaitReplay();
                if (_lastDetail == SWT.DRAG) widget.onChangeEnd(value);
              }
            : null,
      ),
    );
  }
}

/// The scroll bar a SWT Slider is on every native: a thumb as long as [visible] is of the
/// track, at [value] between [min] and [max] (the selections the thumb can reach), with no
/// filled part. Minimum at the left, or at the top when [vertical].
///
/// A press on the track pages by [pageIncrement] towards the pointer, and keeps paging while held
/// until the thumb reaches it, as Win32's and Cocoa's scroll bars do. With Shift it centres the
/// thumb under the pointer, and a drag that follows carries on from there. It takes no keyboard
/// focus, as no native Slider does from a click.
class SliderScrollBar extends StatefulWidget {
  final double value;
  final double min;
  final double max;
  final double visible;
  final double pageIncrement;
  final bool vertical;
  final Color thumbColor;
  /// The thumb while the pointer is over the bar or drags it.
  final Color activeThumbColor;
  final Color trackColor;
  final double thickness;
  final double radius;
  final ValueChanged<double>? onChangeStart;
  final SliderScrollBarChanged? onChanged;
  final ValueChanged<double>? onChangeEnd;

  const SliderScrollBar({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.visible,
    required this.pageIncrement,
    required this.vertical,
    required this.thumbColor,
    required this.activeThumbColor,
    required this.trackColor,
    required this.thickness,
    required this.radius,
    this.onChangeStart,
    this.onChanged,
    this.onChangeEnd,
  });

  bool get enabled => onChanged != null;

  @override
  State<SliderScrollBar> createState() => _SliderScrollBarState();
}

/// The thumb moved to [value]; [detail] is the SWT scroll detail: DRAG, PAGE_UP or PAGE_DOWN.
typedef SliderScrollBarChanged = void Function(double value, int detail);

class _SliderScrollBarState extends State<SliderScrollBar> {
  /// Win32's scroll bar timings for a held press on the track.
  static const Duration _pageRepeatDelay = Duration(milliseconds: 200);
  static const Duration _pageRepeatInterval = Duration(milliseconds: 50);

  /// Hovered or dragged: the thumb takes its hover colour, repainted without a rebuild.
  final _active = ValueNotifier(false);
  bool _hovered = false;
  /// The value this interaction last reported; the parent may not have rebuilt with it yet.
  double? _current;
  /// The thumb has moved in this interaction, so its end is reported.
  bool _started = false;
  bool _held = false;
  bool _dragging = false;
  double? _dragStartPointer;
  double? _dragStartValue;
  /// While a press on the track pages: where the pointer is along it, and which way it pages.
  double? _pagePointer;
  double _pageDirection = 0;
  double _trackSize = 0;
  Timer? _pageRepeat;

  @override
  void dispose() {
    _pageRepeat?.cancel();
    _active.dispose();
    super.dispose();
  }

  ScrollBarGeometry _geometry(double trackSize) => ScrollBarGeometry(
        trackSize: trackSize,
        visible: widget.visible,
        min: widget.min,
        max: widget.max,
      );

  void _updateActive() => _active.value = _hovered || _dragging;

  double _along(Offset position) => widget.vertical ? position.dy : position.dx;

  void _onPointerDown(PointerDownEvent event, double trackSize) {
    if (event.buttons != kPrimaryButton || !widget.enabled) return;
    final at = _along(event.localPosition);
    final jumping = HardwareKeyboard.instance.isShiftPressed;
    final target = _geometry(trackSize).pressTarget(at, widget.value,
        paging: !jumping, pageIncrement: widget.pageIncrement);
    if (target == null || target == widget.value) return;
    _held = true;
    if (!jumping) {
      _pagePointer = at;
      _pageDirection = target > widget.value ? 1 : -1;
    }
    // After the press's MouseDown, which the control sends once this event has reached it, so
    // the Selection carries the pressed button.
    scheduleMicrotask(() {
      if (!mounted || !_held) return;
      if (jumping) {
        _move(target, SWT.DRAG);
      } else if (_page()) {
        _pageRepeat = Timer(_pageRepeatDelay, _repeatPage);
      }
    });
  }

  /// Pages once towards the held pointer; false once the thumb has reached it.
  bool _page() {
    final current = _current ?? widget.value;
    final target = _geometry(_trackSize).pressTarget(_pagePointer!, current,
        paging: true, pageIncrement: widget.pageIncrement);
    if (target == null || (target - current).sign != _pageDirection) return false;
    _move(target, _pageDirection > 0 ? SWT.PAGE_DOWN : SWT.PAGE_UP);
    return true;
  }

  void _repeatPage() {
    _pageRepeat = null;
    if (!mounted || !_held || _pagePointer == null) return;
    if (_page()) _pageRepeat = Timer(_pageRepeatInterval, _repeatPage);
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_held && _pagePointer != null) _pagePointer = _along(event.localPosition);
  }

  void _stopPaging() {
    _pageRepeat?.cancel();
    _pageRepeat = null;
    _pagePointer = null;
  }

  void _move(double value, int detail) {
    if (!_started) {
      _started = true;
      widget.onChangeStart?.call(widget.value);
    }
    _current = value;
    widget.onChanged?.call(value, detail);
  }

  void _finish() {
    final value = _current ?? widget.value;
    final started = _started;
    _started = false;
    _current = null;
    if (started) widget.onChangeEnd?.call(value);
  }

  void _onPointerUp(PointerEvent event) {
    if (!_held || _dragging) return;
    _held = false;
    _stopPaging();
    _finish();
  }

  void _onDragStart(DragStartDetails details) {
    // A press that pages keeps paging under a moving pointer; it does not take the thumb.
    if (_pagePointer != null) return;
    _held = false;
    _dragging = true;
    _updateActive();
    _dragStartPointer = _along(details.localPosition);
    _dragStartValue = _current ?? widget.value;
  }

  void _onDragUpdate(DragUpdateDetails details, double trackSize) {
    if (!_dragging) return;
    final delta = _along(details.localPosition) - _dragStartPointer!;
    final value = _geometry(trackSize).dragged(_dragStartValue!, delta);
    if (value == (_current ?? widget.value)) return;
    _move(value, SWT.DRAG);
  }

  void _onDragEnd() {
    if (!_dragging) return;
    _dragging = false;
    _updateActive();
    _dragStartPointer = null;
    _dragStartValue = null;
    _finish();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled;
    return TimedLayoutBuilder(
      builder: (context, constraints) {
        final trackSize =
            widget.vertical ? constraints.maxHeight : constraints.maxWidth;
        _trackSize = trackSize;
        final geometry = _geometry(trackSize);
        final painter = ScrollBarPainter(
          vertical: widget.vertical,
          thumbSize: geometry.thumbSize,
          thumbOffset: geometry.thumbOffset(widget.value),
          trackColor: widget.trackColor,
          thumbColor: widget.thumbColor,
          thickness: widget.thickness,
          radius: widget.radius,
          active: _active,
          activeThumbColor: enabled ? widget.activeThumbColor : widget.thumbColor,
        );
        final dragStart = enabled ? _onDragStart : null;
        final dragUpdate =
            enabled ? (DragUpdateDetails d) => _onDragUpdate(d, trackSize) : null;
        final dragEnd = enabled ? (DragEndDetails _) => _onDragEnd() : null;
        final dragCancel = enabled ? _onDragEnd : null;
        return MouseRegion(
          cursor: SystemMouseCursors.basic,
          onEnter: (_) {
            _hovered = true;
            _updateActive();
          },
          onExit: (_) {
            _hovered = false;
            _updateActive();
          },
          child: Listener(
            onPointerDown: (e) => _onPointerDown(e, trackSize),
            onPointerMove: _onPointerMove,
            onPointerUp: _onPointerUp,
            onPointerCancel: _onPointerUp,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: widget.vertical ? dragStart : null,
              onVerticalDragUpdate: widget.vertical ? dragUpdate : null,
              onVerticalDragEnd: widget.vertical ? dragEnd : null,
              onVerticalDragCancel: widget.vertical ? dragCancel : null,
              onHorizontalDragStart: widget.vertical ? null : dragStart,
              onHorizontalDragUpdate: widget.vertical ? null : dragUpdate,
              onHorizontalDragEnd: widget.vertical ? null : dragEnd,
              onHorizontalDragCancel: widget.vertical ? null : dragCancel,
              // Hover and drag repaint the bar alone, not the controls around it.
              child: Semantics(
                slider: true,
                enabled: enabled,
                value: widget.value.round().toString(),
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: painter,
                    size: Size(constraints.maxWidth, constraints.maxHeight),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
