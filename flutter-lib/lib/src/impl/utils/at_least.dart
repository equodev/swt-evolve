import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// [child] laid out at least as wide and as tall as [size] says, read when it is laid out and again
/// whenever it changes: a `ConstrainedBox(minWidth:, minHeight:)` that a new size lays out again
/// rather than builds again, for a size a layout builder learns at every step of a resize.
class AtLeast extends SingleChildRenderObjectWidget {
  const AtLeast({super.key, required this.size, super.child});

  final ValueListenable<Size> size;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderAtLeast(size);

  @override
  void updateRenderObject(BuildContext context, _RenderAtLeast renderObject) => renderObject.size_ = size;
}

class _RenderAtLeast extends RenderProxyBox {
  _RenderAtLeast(this._size);

  ValueListenable<Size> _size;

  set size_(ValueListenable<Size> value) {
    if (identical(value, _size)) return;
    if (attached) _size.removeListener(markNeedsLayout);
    _size = value;
    if (attached) _size.addListener(markNeedsLayout);
    markNeedsLayout();
  }

  BoxConstraints _atLeast(BoxConstraints constraints) =>
      BoxConstraints(minWidth: _size.value.width, minHeight: _size.value.height).enforce(constraints);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _size.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _size.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = _atLeast(constraints).constrain(Size.zero);
      return;
    }
    child.layout(_atLeast(constraints), parentUsesSize: true);
    size = child.size;
  }

  double _atLeastWidth(double own) => own > _size.value.width ? own : _size.value.width;
  double _atLeastHeight(double own) => own > _size.value.height ? own : _size.value.height;

  @override
  double computeMinIntrinsicWidth(double height) => _atLeastWidth(super.computeMinIntrinsicWidth(height));

  @override
  double computeMaxIntrinsicWidth(double height) => _atLeastWidth(super.computeMaxIntrinsicWidth(height));

  @override
  double computeMinIntrinsicHeight(double width) => _atLeastHeight(super.computeMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) => _atLeastHeight(super.computeMaxIntrinsicHeight(width));

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      child?.getDryLayout(_atLeast(constraints)) ?? _atLeast(constraints).constrain(Size.zero);
}
