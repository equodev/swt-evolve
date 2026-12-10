// What the draws on a TestRecordingCanvas record: on macOS a platform view (a Browser's web view)
// takes no clicks under the bounds a layer above it records.
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// The area each draw in [calls] records: its bounds within the clips active at that point.
List<Rect> recordedAreas(Iterable<RecordedInvocation> calls) {
  final clips = <Rect>[Rect.largest];
  final saved = <int>[];
  final areas = <Rect>[];
  for (final call in calls) {
    final i = call.invocation;
    final args = i.positionalArguments;
    switch (i.memberName) {
      case #save || #saveLayer:
        saved.add(clips.length);
      case #restore:
        clips.length = saved.removeLast();
      case #clipRect:
        clips.add(clips.last.intersect(args[0] as Rect));
      case #clipRRect:
        clips.add(clips.last.intersect((args[0] as RRect).outerRect));
      case #drawRect || #drawRRect || #drawDRRect || #drawPath:
        final paint = args.last as Paint;
        final bounds = switch (args[0]) {
          final Rect r => r,
          final RRect r => r.outerRect,
          final Path p => p.getBounds(),
          _ => Rect.largest,
        };
        final area = bounds.inflate(paint.strokeWidth / 2).intersect(clips.last);
        if (!area.isEmpty) areas.add(area);
    }
  }
  return areas;
}
