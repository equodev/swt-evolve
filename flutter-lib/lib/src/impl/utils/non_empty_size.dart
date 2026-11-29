import 'package:flutter/widgets.dart';

import 'clipped_at_size.dart';

/// Never lays [child] out at an empty size: it is built once its parent first gives it an area,
/// and while the parent gives it none afterwards it keeps the last size it had, clipped away.
///
/// For a child that refuses an empty surface for good, such as the Windows webview: WebView2
/// rejects a zero width or height, and the plugin then ignores every later size until the user
/// presses its Refresh button. The child is never unmounted once built: on Windows that would
/// detach the webview's native surface and attach it again.
class NonEmptySize extends StatefulWidget {
  const NonEmptySize({super.key, required this.child});

  final Widget child;

  @override
  State<NonEmptySize> createState() => _NonEmptySizeState();
}

class _NonEmptySizeState extends State<NonEmptySize> {
  Size? _last;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final bounded = constraints.hasBoundedWidth && constraints.hasBoundedHeight;
      final size = constraints.biggest;
      if (bounded && size.width > 0 && size.height > 0) _last = size;
      final shown = bounded ? _last : null;
      if (bounded && shown == null) return const SizedBox.shrink();
      // An unbounded parent passes its constraints through, keeping the child where it is in the
      // tree so it is not rebuilt from scratch.
      return ClippedAtSize(size: shown, child: widget.child);
    });
  }
}
