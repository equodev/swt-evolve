import 'package:flutter/widgets.dart';

/// Lays [child] out at [size] from the top-left corner, clipped to the space its parent gives it.
/// With no [size], the child takes its parent's constraints.
class ClippedAtSize extends StatelessWidget {
  const ClippedAtSize({super.key, required this.size, required this.child});

  final Size? size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: size?.width,
        maxWidth: size?.width,
        minHeight: size?.height,
        maxHeight: size?.height,
        child: child,
      ),
    );
  }
}
