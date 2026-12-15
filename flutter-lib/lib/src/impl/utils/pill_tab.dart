import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../theme/theme_extensions/ctabfolder_theme_extension.dart';
import '../widget_config.dart';

/// Tabs drawn as rounded buttons inside the strip rather than as folder tabs, unless
/// `disable_pill_tabs` is set.
bool get pillTabs => getConfigFlags().disable_pill_tabs != true;

/// How far a tab's button sits inside the tab's own slot.
const EdgeInsets pillTabInset = EdgeInsets.symmetric(horizontal: 1, vertical: 4);

/// [pillTabInset] in a strip [cut] shorter than the tabs are laid out. The gaps above and below the
/// button give way first, down to the ones beside it, so the button keeps its height while it fits.
/// They stay whole pixels, which keep its outline sharp.
EdgeInsets pillTabInsetInCutStrip(double cut) {
  final gap = math.max(pillTabInset.left, (pillTabInset.top - cut / 2).floorToDouble());
  return EdgeInsets.symmetric(horizontal: pillTabInset.left, vertical: gap);
}

const double pillTabRadius = 6;

/// The line that separates a strip of pill tabs from its page.
const double pillStripLineWidth = 1;

/// The button behind a tab: tinted and framed with the accent while it is the selected tab of the
/// focused stack ([strong]), grey and framed in grey while it is selected elsewhere, and lit under
/// the pointer. A selected tab takes [selectionFill] and [selectionImage] instead when the
/// application set them, and keeps its frame, since that fill is often the strip's own ground.
BoxDecoration pillTabDecoration(
  ColorScheme colorScheme, {
  required bool selected,
  required bool strong,
  required bool hovered,
  bool enabled = true,
  Color? selectionFill,
  DecorationImage? selectionImage,
}) {
  // What a fill or an accent edge fades out to: its own hue with no alpha, so a tab changing state
  // never passes through grey, as it would fading to Colors.transparent (black).
  final noFill = (selectionFill ?? colorScheme.primary).withOpacity(0);
  final noEdge = colorScheme.primary.withOpacity(0);
  final idleEdge = colorScheme.onSurface.withOpacity(0.22);
  final Color fill;
  final Color edge;
  if (!enabled) {
    fill = noFill;
    edge = noEdge;
  } else if (selected && selectionFill != null) {
    fill = hovered ? Color.alphaBlend(colorScheme.onSurface.withOpacity(0.10), selectionFill) : selectionFill;
    edge = strong ? colorScheme.primary.withOpacity(0.45) : idleEdge;
  } else if (selected && strong) {
    fill = colorScheme.primary.withOpacity(hovered ? 0.26 : 0.16);
    edge = colorScheme.primary.withOpacity(0.45);
  } else if (selected) {
    fill = colorScheme.onSurface.withOpacity(hovered ? 0.14 : 0.08);
    edge = idleEdge;
  } else {
    fill = hovered ? colorScheme.onSurface.withOpacity(0.09) : noFill;
    edge = noEdge;
  }
  return BoxDecoration(
    color: fill,
    image: selected && enabled ? selectionImage : null,
    borderRadius: BorderRadius.circular(pillTabRadius),
    border: Border.all(color: edge),
  );
}

/// A soft spot of the accent under the pointer, kept inside the tab's button.
class PillGlow extends StatefulWidget {
  const PillGlow({super.key, required this.pointer});

  /// Where the pointer is, in global coordinates, while it is over this tab; null otherwise.
  final ValueListenable<Offset?> pointer;

  @override
  State<PillGlow> createState() => _PillGlowState();
}

class _PillGlowState extends State<PillGlow> {
  Offset? _at;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    widget.pointer.addListener(_moved);
  }

  @override
  void didUpdateWidget(PillGlow old) {
    super.didUpdateWidget(old);
    if (old.pointer != widget.pointer) {
      old.pointer.removeListener(_moved);
      widget.pointer.addListener(_moved);
      _read();
    }
  }

  @override
  void dispose() {
    widget.pointer.removeListener(_moved);
    super.dispose();
  }

  void _moved() {
    if (mounted) setState(_read);
  }

  void _read() {
    final global = widget.pointer.value;
    final box = context.findRenderObject() as RenderBox?;
    _shown = global != null && box != null && box.attached && box.hasSize;
    // The last spot is kept while the glow fades out.
    if (_shown) _at = box!.globalToLocal(global!);
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: _shown ? 1 : 0,
        duration: const Duration(milliseconds: 160),
        child: CustomPaint(
          size: Size.infinite,
          painter: _at == null ? null : _GlowPainter(_at!, Theme.of(context).colorScheme.primary),
        ),
      ),
    );
  }
}

class _GlowPainter extends CustomPainter {
  _GlowPainter(this.at, this.color);

  final Offset at;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final radius = size.height * 2.6;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(bounds, const Radius.circular(pillTabRadius)));
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = RadialGradient(
          colors: [color.withOpacity(0.45), color.withOpacity(0.16), color.withOpacity(0)],
          stops: const [0, 0.45, 1],
        ).createShader(Rect.fromCircle(center: at, radius: radius)),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.at != at || old.color != color;
}

/// A tab's close mark, lit under the pointer.
class TabCloseIcon extends StatefulWidget {
  const TabCloseIcon({super.key, required this.size, required this.color, this.child});

  final double size;
  final Color color;

  /// Drawn instead of the cross while the pointer is away (a dirty tab's dot).
  final Widget? child;

  @override
  State<TabCloseIcon> createState() => _TabCloseIconState();
}

class _TabCloseIconState extends State<TabCloseIcon> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _hovered ? onSurface.withOpacity(0.16) : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
        ),
        child: !_hovered && widget.child != null
            ? widget.child!
            : Icon(Icons.close, size: widget.size, color: _hovered ? onSurface : widget.color),
      ),
    );
  }
}

/// A tab drawn like a folder's tab, for a strip that is not a CTabFolder: [icon], [label] and an
/// optional close mark, on the same button and in the folder theme's type.
class PillTab extends StatefulWidget {
  const PillTab({
    super.key,
    required this.height,
    required this.selected,
    required this.label,
    this.icon,
    this.close,
    this.strong = true,
  });

  final double height;
  final bool selected;
  final bool strong;
  final String label;
  final Widget? icon;

  /// The close mark, already wired to its action.
  final Widget? close;

  @override
  State<PillTab> createState() => _PillTabState();
}

class _PillTabState extends State<PillTab> {
  bool _hovered = false;
  final _pointer = ValueNotifier<Offset?>(null);

  @override
  void dispose() {
    _pointer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final folder = theme.extension<CTabFolderThemeExtension>();
    final colorScheme = theme.colorScheme;
    final textColor = widget.selected || _hovered
        ? colorScheme.onSurface
        : (folder?.tabTextColor ?? colorScheme.onSurfaceVariant);
    final base = (widget.selected ? folder?.tabSelectedTextStyle : folder?.tabTextStyle) ??
        theme.textTheme.bodyMedium ??
        const TextStyle();
    final padding = folder?.tabHorizontalPadding ?? 6.0;
    return MouseRegion(
      onEnter: (e) {
        _pointer.value = e.position;
        setState(() => _hovered = true);
      },
      onHover: (e) => _pointer.value = e.position,
      onExit: (_) {
        _pointer.value = null;
        setState(() => _hovered = false);
      },
      child: SizedBox(
        height: widget.height,
        child: Padding(
          padding: pillTabInset,
          child: AnimatedContainer(
            duration: folder?.hoverRevealDuration ?? const Duration(milliseconds: 250),
            curve: Curves.easeOut,
            decoration: pillTabDecoration(
              colorScheme,
              selected: widget.selected,
              strong: widget.strong,
              hovered: _hovered,
            ),
            child: Stack(children: [
              Positioned.fill(child: PillGlow(pointer: _pointer)),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: padding + 2),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (widget.icon != null) ...[
                IconTheme.merge(data: IconThemeData(color: textColor), child: widget.icon!),
                const SizedBox(width: 6),
              ],
              Text(widget.label, style: base.copyWith(color: textColor)),
              if (widget.close != null) ...[
                SizedBox(width: folder?.tabCloseButtonSpacing ?? 4),
                widget.close!,
              ],
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
