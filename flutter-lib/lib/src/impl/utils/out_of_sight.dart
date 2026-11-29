import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../comm/widget_wire.dart' show widgetListsRead;
import '../../gen/browser.dart';
import '../../gen/composite.dart';
import '../../gen/control.dart';

/// Natively a hidden Browser loads its page, whatever its own or its parents' visibility: Eclipse's
/// notification views keep theirs hidden until the page completes, in tabs that are not selected.
/// So a hidden control holding a Browser stays built and laid out, and this says whether it is also
/// painted, out of sight (a hidden Browser itself always is, see BrowserImpl.build): on the web,
/// where Flutter takes the iframe of a platform view it does not paint out of the document, and an
/// iframe out of the document loads nothing. On desktop it is not painted: a webview loads there
/// unpainted, and a native view painted under a clip may show past it.
bool get browserHiddenStaysPainted => _browserHiddenStaysPainted;

@visibleForTesting
set browserHiddenStaysPainted(bool value) => _browserHiddenStaysPainted = value;

bool _browserHiddenStaysPainted = kIsWeb;

/// Whether [control] is a Browser or holds one among its descendants. Worked out once for each
/// control until a list of children is read again ([widgetListsRead]).
bool holdsBrowser(VControl control) {
  if (control is VBrowser) return true;
  if (control is! VComposite) return false;
  final known = _holdsBrowser[control];
  if (known != null && known.$1 == widgetListsRead) return known.$2;
  var holds = false;
  for (final child in control.children ?? const <VControl>[]) {
    if (holdsBrowser(child)) {
      holds = true;
      break;
    }
  }
  _holdsBrowser[control] = (widgetListsRead, holds);
  return holds;
}

final Expando<(int, bool)> _holdsBrowser = Expando();

/// What [build] makes, for a control that is [hidden] or not. Hidden, it is dropped, unless it holds
/// a Browser: then it is kept, out of sight, in the shape it has shown, so that showing it neither
/// remounts it nor reloads a page in it.
Widget keepBrowserOutOfSight(VControl state, bool hidden, Widget Function() build) {
  final kept = holdsBrowser(state);
  if (hidden && !kept) return const SizedBox.shrink();
  final built = build();
  return kept ? OutOfSight(hidden: hidden, child: built) : built;
}

/// A folder's pages, of which the one at [index] is shown: an [IndexedStack], or a [PageStack]
/// while [browserHiddenStaysPainted].
Widget pageStack(
        {required int? index, required List<VControl?> pages, required List<Widget> children}) =>
    browserHiddenStaysPainted
        ? PageStack(index: index, pages: pages, children: children)
        : IndexedStack(index: index, children: children);

/// [child] while [hidden] is laid out but takes no pointer, focus or semantics, and is either
/// painted under a clip that shows none of it ([browserHiddenStaysPainted]) or not painted. The
/// widget shape is the same hidden or shown, so toggling [hidden] neither remounts [child] nor
/// reloads a page in it.
class OutOfSight extends StatelessWidget {
  const OutOfSight({super.key, required this.hidden, required this.child});

  final bool hidden;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: hidden,
        child: ExcludeFocus(
          excluding: hidden,
          child: ExcludeSemantics(
            excluding: hidden,
            child: _Painted(
              painted: !hidden || browserHiddenStaysPainted,
              // No clipper while shown: a clipper also limits hit testing, whatever the clip behavior.
              child: ClipRect(
                clipper: hidden ? const _SpeckClipper() : null,
                clipBehavior: hidden ? Clip.hardEdge : Clip.none,
                child: child,
              ),
            ),
          ),
        ),
      );
}

/// Clips to a speck far below a pixel. Not to nothing: the web engine skips a layer whose clipped
/// bounds are empty, which takes the iframe out of the document as [Offstage] does.
class _SpeckClipper extends CustomClipper<Rect> {
  const _SpeckClipper();

  static const double _speck = 0.001;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, _speck, _speck);

  @override
  bool shouldReclip(_SpeckClipper oldClipper) => false;
}

/// A folder's pages, of which the one at [index] is shown, as [IndexedStack] has them, except that a
/// page holding a Browser that is not shown is still painted, out of sight, where [IndexedStack]
/// would paint none of it.
class PageStack extends StatelessWidget {
  const PageStack({super.key, required this.index, required this.pages, required this.children});

  final int? index;

  /// The control behind each of [children], null for a page with none.
  final List<VControl?> pages;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Stack(children: [
        for (var i = 0; i < children.length; i++)
          _Painted(
            painted: i == index || (pages[i] != null && holdsBrowser(pages[i]!)),
            child: OutOfSight(hidden: i != index, child: children[i]),
          ),
      ]);
}

/// [child], laid out whether it is [painted] or not, so what holds it sizes as if it were.
class _Painted extends SingleChildRenderObjectWidget {
  const _Painted({required this.painted, super.child});

  final bool painted;

  @override
  _RenderPainted createRenderObject(BuildContext context) => _RenderPainted(painted);

  @override
  void updateRenderObject(BuildContext context, _RenderPainted renderObject) =>
      renderObject.painted = painted;
}

class _RenderPainted extends RenderProxyBox {
  _RenderPainted(this._painted);

  bool _painted;

  set painted(bool value) {
    if (value == _painted) return;
    _painted = value;
    markNeedsPaint();
  }

  // The desktop webviews ask their ancestors whether they paint them, to attach or show the native
  // surface.
  @override
  bool paintsChild(RenderBox child) => _painted;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_painted) super.paint(context, offset);
  }
}
