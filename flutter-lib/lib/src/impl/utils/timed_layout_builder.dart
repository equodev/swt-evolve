import 'package:flutter/widgets.dart';

import 'timed_layout.dart';

/// A [LayoutBuilder] whose own relayouts repaint nothing but itself, and whose layouts are timeline
/// spans when perf marks are on ([timedLayout]).
///
/// A LayoutBuilder lays itself out again whenever any widget below it is marked dirty between two
/// frames -- a hover, a selection, an answer from Java -- and laying out repaints it. Painting
/// starts from the nearest layer above, so without one close by that is the whole control or more,
/// and it reaches down to the nearest layers below, through everything the builder built. A layer on
/// each side keeps it to the builder, while what really changed below still repaints in its own
/// layer: test/redraw's budgets hold each side to that (one side alone fails other cases).
///
/// A builder that only learns a size during a resize keeps what it built and lets a box below read
/// the size instead (see `AtLeast`), so a resize lays it out again rather than builds it again.
class TimedLayoutBuilder extends StatelessWidget {
  const TimedLayoutBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, BoxConstraints constraints) builder;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: timedLayout(
          context,
          'LB',
          LayoutBuilder(builder: (context, constraints) => RepaintBoundary(child: builder(context, constraints))),
        ),
      );
}
