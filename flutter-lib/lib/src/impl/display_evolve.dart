import 'utils/composed_text_input.dart';
import 'utils/tooltip_showings.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../gen/display.dart';
import '../gen/event.dart';
import '../gen/menu.dart';
import '../gen/widget.dart';
import '../gen/shell.dart';
import '../gen/swt.dart';
import '../gen/tooltip.dart';
import '../gen/widgets.dart' as gen;
import '../comm/comm.dart';
import '../comm/channel_header.dart';
import '../comm/tagged_values.dart';
import 'utils/window_origin.dart';
import '../custom/csd/csd_state.dart';
import '../theme/theme_extensions/display_theme_extension.dart';
import 'dialog_evolve.dart';
import 'key_forwarding.dart';
import 'menu_evolve.dart';
import 'menu_key_trace.dart';
import 'key_mapping.dart';
import 'dialog_frame.dart';
import 'notification_card.dart';
import 'shell_evolve.dart';
import 'utils/key_edit_order.dart';
import 'utils/pending_move.dart';
import 'focus_requests.dart';
import 'utils/traversal_veto_scope.dart';
import 'utils/traversal_order.dart';
import 'utils/veto_gate.dart';
import 'widget_config.dart';
import '../comm/v_registry.dart';
import '../comm/widget_key.dart';
import '../comm/widget_wire.dart' show WidgetWireWriter;
import 'utils/timed_layout_builder.dart';
import '../testing/boot_trace.dart';

class DisplaySwt extends StatefulWidget {
  final VDisplay value;

  const DisplaySwt({Key? key, required this.value}) : super(key: key);

  @override
  State<DisplaySwt> createState() => _DisplaySwtState();
}

/// Registers what every Display answers (see `registerWidgetOps`).
void registerDisplayOps() {
  final type = gen.WireType.display;
  EquoCommService.onWidgetOp(type, gen.WireChannel.clipboardWrite, _DisplaySwtState._clipboardWriteOp);
  EquoCommService.onWidgetOp(type, gen.WireChannel.clipboardRead, _DisplaySwtState._clipboardReadOp);
}

class _DisplaySwtState extends State<DisplaySwt> {
  late VDisplay _display;

  // The client owns traversal, so the Traverse gate is Display-scoped, not per-control.
  final VetoGate _traverseGate = VetoGate.traverse();

  @override
  void initState() {
    super.initState();
    pageRecordsChanged.addListener(_onPageRecordsChanged);
    _display = widget.value;
    FocusRequests.instance.holderFromDisplay(_display.focusHolderId);
    _publishHoldings();
    applySystemMenu(_heldSystemMenu());
    _stopRecords = VRegistry.instance.onHolder<VDisplay>('Display', VDisplay.new, _onRecord);
    _stopPopupRecords = VRegistry.instance.onHolder<VShellPopups>('DisplayPopups', VShellPopups.new, _onPopups);
    VRegistry.instance.watchAt(_holderKey, _onHeldChanged);
    // Single top-level keyboard capture for the whole-tree model: every physical key is forwarded
    // once, here, and Java routes it to the focused control (running Display.filterEvent, which is
    // how Eclipse command shortcuts dispatch). This replaces the per-control forwarders while a
    // Display is mounted — see [displayLevelKeyForwardingActive].
    startDisplayKeyForwarding();
    _traverseGate.attach(gen.WireType.display, widget.value.id ?? 0);
    HardwareKeyboard.instance.addHandler(_forwardKeyToSwt);
    OpenMenus.forwardHeld = _forwardUnheldKey;
    _listenToClipboardRequests();
  }

  /// The mounted displays by id, where the clipboard handlers find the display a frame addresses.
  static final Map<int, _DisplaySwtState> _live = {};

  int? _liveId;

  /// The browser's clipboard is the user's: Java writes it on a copy and reads it on a paste.
  void _listenToClipboardRequests() {
    final id = widget.value.id ?? 0;
    _liveId = id;
    _live[id] = this;
    EquoCommService.replayWidgetOps(id);
  }

  static FutureOr<bool> _clipboardWriteOp(int id, Uint8List frame, int start, int end) {
    if (!_live.containsKey(id)) return false;
    final text = _decode(TaggedValues.decodeAt(frame, start))?['text'];
    if (text is String) Clipboard.setData(ClipboardData(text: text));
    return true;
  }

  /// Answers without holding the frames behind it: the browser may keep the read pending behind a
  /// permission prompt for as long as the user leaves it open, and Java stops waiting on its own.
  static FutureOr<bool> _clipboardReadOp(int id, Uint8List frame, int start, int end) {
    if (!_live.containsKey(id)) return false;
    final reqId = _decode(TaggedValues.decodeAt(frame, start))?['reqId'];
    unawaited(_answerClipboardRead(id, reqId));
    return true;
  }

  static Future<void> _answerClipboardRead(int id, Object? reqId) async {
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } catch (_) {
      text = null;
    }
    final w = WidgetWireWriter.startTo(gen.WireType.display, id, gen.WireChannel.clipboardContents)
      ..string('$reqId');
    if (text == null) {
      w.u8(0);
    } else {
      w.string(text);
    }
    EquoCommService.sendWritten(w);
  }

  static Map<String, dynamic>? _decode(dynamic args) => args is Map<String, dynamic> ? args : null;

  void Function()? _stopRecords;
  void Function()? _stopPopupRecords;

  /// The registry key the display holds its shells under.
  late final int _holderKey = WidgetKey.of(gen.WireType.display, widget.value.id ?? 0);

  @override
  void dispose() {
    pageRecordsChanged.removeListener(_onPageRecordsChanged);
    _stopRecords?.call();
    _stopPopupRecords?.call();
    VRegistry.instance.unwatchAt(_holderKey, _onHeldChanged);
    HardwareKeyboard.instance.removeHandler(_forwardKeyToSwt);
    if (OpenMenus.forwardHeld == _forwardUnheldKey) OpenMenus.forwardHeld = null;
    OpenMenus.dropKeyboardTrigger();
    _traverseGate.detach();
    final id = _liveId;
    if (id != null && identical(_live[id], this)) _live.remove(id);
    stopDisplayKeyForwarding();
    _leaving.dispose();
    super.dispose();
  }

  /// Notification shells Java has closed, still drawn while they slide out.
  final LeavingShells _leaving = LeavingShells();

  /// Forwards every physical KeyDown/KeyUp to Java as an SWT key event on the Display's channel.
  /// Returns false so the keystroke still reaches Flutter's own widgets (text editing, tree
  /// navigation, etc.) — this only mirrors the key to SWT, it never consumes it.
  bool _forwardKeyToSwt(KeyEvent event) {
    // A focused widget with its own keyboard pipeline (a Swing island) forwards its own keys.
    if (keyboardClaimed) return false;
    // Counted as it comes: a key a menu holds and plays later waits only for the Tabs before it.
    _traversalsBefore[event] = TraversalOrder.begun;
    // Decided as it comes: the popup it closes is gone by the time a held key is sent.
    if (event is KeyDownEvent && openPopupClosesOnKey(event)) _closesPopup[event] = true;
    // Keys typed while a pop-up opens wait for it, behind the ones already waiting: the menu can
    // be open a frame before it has the focus.
    if (OpenMenus.holding) {
      MenuKeyTrace.log(() => '${MenuKeyTrace.key(event)} held for the opening menu');
      OpenMenus.hold(event);
      return false;
    }
    return _forwardUnheldKey(event);
  }

  /// [event] past the keys a pop-up holds: a held key is played here once no menu took it.
  bool _forwardUnheldKey(KeyEvent event) {
    if (keyboardClaimed) return false;
    // A later key message: the menu has read every key waiting here, so they are decided now and not
    // at the frame, which a loaded page can draw after this key has closed the menu.
    if (_keysAfterMenusRead) _forwardKeysAfterMenus();
    // An open menu owns the keyboard, as the platform's menu loop does: the focused control gets nothing.
    if (event is! KeyUpEvent && OpenMenus.any) {
      MenuKeyTrace.log(() => '${MenuKeyTrace.key(event)} left to the open menu');
      return false;
    }
    // Every handler reads each key of one key message before the menu reads any, so a release can
    // find open the menu its own press is about to close. It is the menu's only if the menu is
    // still open once it has read the keys before it; keys read meanwhile wait behind it.
    final menuMayTakeIt = event is KeyUpEvent && OpenMenus.any;
    if (menuMayTakeIt || _keysAfterMenus.isNotEmpty) {
      MenuKeyTrace.log(() => '${MenuKeyTrace.key(event)} waits a frame for the menus');
      _keysAfterMenus.add((event: event, menuMayTakeIt: menuMayTakeIt));
      if (_keysAfterMenus.length == 1) {
        _keysAfterMenusRead = false;
        // Run once the message is dispatched, the menu's handlers included.
        scheduleMicrotask(() => _keysAfterMenusRead = _keysAfterMenus.isNotEmpty);
        WidgetsBinding.instance.addPostFrameCallback((_) => _forwardKeysAfterMenus());
        WidgetsBinding.instance.ensureVisualUpdate();
      }
      return false;
    }
    _forwardBehindTraversals(event);
    return false;
  }

  /// Keys held behind the traversals begun before them ([TraversalOrder]): Java sends a key to its
  /// focus control, which those have not moved yet. Only the traversals before it: Java answers a
  /// Tab only once it has its KeyDown.
  int _keysBehindTraversals = 0;

  final Expando<int> _traversalsBefore = Expando();

  final Expando<bool> _closesPopup = Expando();

  /// Keys typing into a field, from press to release: never held, as the field applies the
  /// character at once and Java must get the key on the field that took its edit.
  final Set<PhysicalKeyboardKey> _typingKeys = {};

  void _forwardBehindTraversals(KeyEvent event) {
    final begun = _traversalsBefore[event] ?? TraversalOrder.begun;
    if (event is KeyDownEvent &&
        KeyEditOrder.instance.editorFocused &&
        KeyEditOrder.typesCharacter(mapNewKeyEventToSwt(event).character ?? 0)) {
      _typingKeys.add(event.physicalKey);
    }
    final typing = _typingKeys.contains(event.physicalKey);
    if (event is KeyUpEvent) _typingKeys.remove(event.physicalKey);
    if (typing || (_keysBehindTraversals == 0 && TraversalOrder.settledUpTo(begun))) {
      _forwardKey(event);
      return;
    }
    _keysBehindTraversals++;
    // Mapped now: the modifiers are the ones held when the key came, not when it is sent.
    final mapped = mapNewKeyEventToSwt(event);
    TraversalOrder.after(begun, () {
      _keysBehindTraversals--;
      if (mounted) _forwardKey(event, mapped: mapped);
    });
  }

  /// Keys waiting for the menus to read the keys before them, in the order they came.
  final List<({KeyEvent event, bool menuMayTakeIt})> _keysAfterMenus = [];

  /// Whether the menus have read the key message [_keysAfterMenus] came in, so a later key may decide them.
  bool _keysAfterMenusRead = false;

  void _forwardKeysAfterMenus() {
    final keys = List.of(_keysAfterMenus);
    _keysAfterMenus.clear();
    _keysAfterMenusRead = false;
    if (!mounted) return;
    for (final key in keys) {
      if (keyboardClaimed || (key.menuMayTakeIt && OpenMenus.any)) {
        MenuKeyTrace.log(() => '${MenuKeyTrace.key(key.event)} dropped: a menu is still open');
        continue;
      }
      MenuKeyTrace.log(() => '${MenuKeyTrace.key(key.event)} sent to Java after the menus');
      _forwardBehindTraversals(key.event);
    }
  }

  void _forwardKey(KeyEvent event, {VEvent? mapped}) {
    final int id = widget.value.id ?? 0;
    if (openListClaimsKey(event)) return;
    // A move held back by the throttle happened before this key, so it goes first.
    PendingMove.flush();
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.contextMenu) {
      EquoCommService.sendTo(gen.WireType.display, id, gen.WireChannel.menuKey, VEvent());
      OpenMenus.holdForKeyboardTrigger();
      return;
    }
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      // A key a composition owns already reached the editor as composed text; forwarding it types it twice.
      if (compositionOwnsKey(event.character ?? '')) return;
      final v = mapped ?? mapNewKeyEventToSwt(event);
      if (_closesPopup[event] == true) v.doit = false;
      if (v.keyCode != 0 || v.character != 0) {
        KeyEditOrder.instance.forward(
          typed: KeyEditOrder.instance.awaitsField(v.character ?? 0),
          send: () => EquoCommService.sendTo(gen.WireType.display, id, gen.WireChannel.keyKeyDown, v),
        );
      }
      if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.f10 &&
          HardwareKeyboard.instance.isShiftPressed) {
        OpenMenus.holdForKeyboardTrigger();
      }
    } else if (event is KeyUpEvent) {
      final v = mapped ?? mapNewKeyEventToSwt(event);
      if (v.keyCode != 0 || v.character != 0) {
        KeyEditOrder.instance.forward(
          typed: false,
          send: () => EquoCommService.sendTo(gen.WireType.display, id, gen.WireChannel.keyKeyUp, v),
        );
      }
    }
  }

  /// The display's record in a binary frame: its shells and the rest, already resolved to held values.
  void _onRecord(int id, VDisplay updated) {
    if (id != widget.value.id) return;
    _apply(updated
      ..id = id
      ..swt = 'Display');
  }

  /// The popups this display draws: a record of their own, sent far more often than the display's.
  List<VMenu>? _popups;

  void _onPopups(int id, VShellPopups record) {
    if (id != widget.value.id) return;
    _popups = record.popups;
    _publishHoldings();
    if (mounted) setState(() {});
  }

  void _apply(VDisplay updated) {
    try {
      applyConfigFlags(updated.config);
      _display = updated;
      FocusRequests.instance.holderFromDisplay(updated.focusHolderId);
      _publishHoldings();
      applySystemMenu(_heldSystemMenu());
      if (mounted) {
        _openHeldDialogs();
        setState(() {});
      }
    } catch (e) {
      print('DisplaySwt update error: $e');
    }
  }

  /// Tells the registry which top-level widgets the display is currently carrying.
  ///
  /// The display is the top of the tree and the only holder of the shells, so nothing else can
  /// report that one has closed: a shell simply stops being listed. Without this, every shell ever
  /// opened - and its whole subtree - would be kept for the life of the session.
  ///
  /// Each is registered as well as held, because holding records a channel while registering is
  /// what puts the widget and everything beneath it in the registry. Rendering used to be what
  /// registered a shell, which left a shell nothing draws - and its whole subtree - unknown here
  /// while Java counted every one of them delivered, and then named them rather than describing
  /// them. The display is not a widget itself, so this is the only place that walk can start.
  void _publishHoldings() {
    final systemMenu = _display.systemMenu;
    final held = <VWidget>[
      ...?_display.shells,
      ...?_popups,
      ...?_display.tooltips,
      // The application menu is described here and named everywhere else, so leaving it out left
      // nothing under it held: a name then resolves to a stub with no style, and the item that is
      // always named - a separator, which never changes - draws as a full-height blank row.
      if (systemMenu != null) systemMenu,
    ];
    for (final value in held) {
      VRegistry.instance.register(value);
    }
    VRegistry.instance.holdsAt(_holderKey, held);
    _tooltipShowings.update(_display.tooltips);
  }

  final _tooltipShowings = TooltipShowings();

  /// The registry's application menu: the object whose items are the widgets themselves rather
  /// than the copy of them this payload happened to carry. Read after [_publishHoldings], which is
  /// what puts it there.
  VMenu? _heldSystemMenu() {
    final menu = _display.systemMenu;
    if (menu == null) return null;
    return VRegistry.instance.valueAt(VRegistry.keyOf(menu)) as VMenu? ?? menu;
  }

  final Map<int, bool> _shellIsMainCache = {};

  /// The page the user brought forward from its tab, if still open; else the newest one is shown.
  int? _selectedPage;

  /// The pages put aside for the editors under them, until a page is brought back or a new one opens.
  bool _pagesAside = false;

  final Set<int> _seenPages = {};

  void _onPageRecordsChanged() {
    if (mounted) setState(() {});
  }

  /// A page that opens is shown, over whatever the user had chosen.
  void _notePages(List<VShell> shells, bool modern) {
    final open = <int>{};
    for (final s in shells) {
      if (!modern || !DialogPresentation.hostedPage(s)) continue;
      open.add(s.id);
      if (_seenPages.add(s.id)) {
        _selectedPage = s.id;
        _pagesAside = false;
      }
    }
    _seenPages.retainAll(open);
  }

  /// A crumb walk ends once nothing is left above its crumb.
  void _settlePopTarget(DialogFrame frame) {
    final pop = dialogFramePopTarget.value;
    if (pop == null || frame.walksTo(pop.target)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (identical(dialogFramePopTarget.value, pop)) dialogFramePopTarget.value = null;
    });
  }

  /// The shells Java is hosting in a window of their own. Ids only — the shell itself still
  /// arrives in [VDisplay.shells], because this client holds it even though it never draws it.
  Set<int> _windowedShellIds() {
    final ids = _display.windowedShellIds;
    if (ids == null || ids.isEmpty) return const <int>{};
    return ids.toSet();
  }

  /// The shell Java named as main, or null when it named none — or named one this update does not
  /// carry, which is a gap in what reached the client rather than an answer about these shells.
  int? _namedMainShell(List<VShell> shells) {
    final id = _display.mainShellId;
    if (id == null || id == 0) return null;
    return shells.any((s) => s.id == id) ? id : null;
  }

  /// [named] is [_namedMainShell] for this build. Java decides it from parentage, modality, trim and
  /// the e4 workbench layout, none of which reach the client, so its verdict replaces the geometry
  /// heuristic below instead of refining it.
  bool _isMainShell(VShell s, BoxConstraints constraints, int? named) {
    if (named != null) return s.id == named;
    // The verdict is cached for the shell's whole life, so it must not be taken against bounds
    // Java has not sent yet — a shell reaching its first build unsized would be pinned as a dialog.
    if (_isUnsized(s)) return false;
    return _shellIsMainCache.putIfAbsent(
        s.id, () => _computeIsMainShell(s, constraints));
  }

  /// Java has not sized this shell yet, so its geometry says nothing about how the app wants it
  /// rendered.
  static bool _isUnsized(VShell s) {
    final b = s.bounds;
    return b == null || b.width <= 0 || b.height <= 0;
  }

  /// Geometry fallback for a Display update that names no main shell. It cannot see parentage or
  /// the workbench layout, so it can only ask whether a shell is shaped like the one that tracks
  /// the viewport.
  bool _computeIsMainShell(VShell s, BoxConstraints constraints) {
    final b = s.bounds;
    if (b == null || b.x != 0 || b.y != 0) return false;
    if (b.width == 1024 && b.height == 768) return true; // eclipse workbench default
    if (_fillsViewport(s, constraints)) return true;
    return !isModalShell(s) && b.width == constraints.maxWidth.toInt() && b.height == constraints.maxHeight.toInt();
  }

  /// The lone shell takes the viewport when it already covers it, or when Java has not sized it
  /// yet — an unsized shell at the origin is the display-tracking main shell. Leaving it windowed
  /// would have the chrome invent a size and push that back as its real bounds. Resize trim is what
  /// tells it apart from a splash, which reaches Dart unsized at the origin too; it is the same cut
  /// DisplayBridge.shouldTrackDisplayBounds makes on the Java side.
  bool _qualifiesAsLoneMain(VShell s, BoxConstraints constraints) {
    if (_fillsViewport(s, constraints)) return true;
    final b = s.bounds;
    return b != null &&
        _isUnsized(s) &&
        !isModalShell(s) &&
        (s.style & SWT.RESIZE) != 0 &&
        b.x == 0 &&
        b.y == 0;
  }

  bool _fillsViewport(VShell s, BoxConstraints constraints) {
    final b = s.bounds;
    if (b == null) return false;
    return !isModalShell(s) &&
        b.width >= (constraints.maxWidth * 0.8).round() &&
        b.height >= (constraints.maxHeight * 0.8).round();
  }

  int _shellArea(VShell shell) {
    final bounds = shell.bounds;
    if (bounds == null || bounds.width <= 0 || bounds.height <= 0) {
      // Ranks below any sized shell, but still above "no candidate at all" so a lone unsized shell
      // can be elected.
      return 0;
    }
    return bounds.width * bounds.height;
  }

  List<VShell> _drawnShells() {
    final windowed = _windowedShellIds();
    return (_display.shells ?? [])
        .where((s) => (s.visible ?? true) && !windowed.contains(s.id))
        .toList();
  }

  /// The shells the last build drew, by id.
  Set<int?> _builtShellIds = const {};

  /// A dialog is drawn by the shell it is on, but Java puts one on a shell that was never opened
  /// when no shown shell can host it, and SWT shows it with no visible owner: the display shows
  /// those. A shell the last build drew still answers for its own.
  void _openHeldDialogs() {
    final windowed = _windowedShellIds();
    for (final s in _display.shells ?? const <VShell>[]) {
      final held = !(s.visible ?? true) && !windowed.contains(s.id) && !_builtShellIds.contains(s.id);
      if (held) openNewDialogs(context, s);
    }
  }

  /// A hidden shell is not built, so nothing listens to it: a change on its own record reaches the
  /// display as a change to what the display holds, and Java need not send the display again after
  /// it. A shell shown that way is drawn only if the display rebuilds for it.
  void _onHeldChanged(VChange change) {
    if (!mounted) return;
    _openHeldDialogs();
    final drawn = {for (final s in _drawnShells()) s.id};
    if (drawn.length != _builtShellIds.length || !drawn.containsAll(_builtShellIds)) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    BootTrace.markOnce('display.firstBuild');
    // Held is not drawn. The display carries every shell Java owns, so that a frame on a shell's
    // own channel can always be placed and the widgets inside it are never named at a client that
    // was not given them; a shell that is not visible simply is not built.
    //
    // A windowed shell is held for the same reason and drawn for none: another client, rooted at
    // that shell in a window of its own, is drawing it. See VDisplay.windowedShellIds.
    final drawnShells = _drawnShells();
    _builtShellIds = {for (final s in drawnShells) s.id};
    final shells = _leaving.withLeaving(context, drawnShells, rebuild: () => mounted ? setState(() {}) : null);
    if (shells.isEmpty) return const SizedBox.shrink();
    BootTrace.markOnce('display.firstShellBuild');
    _shellIsMainCache.removeWhere((id, _) => !shells.any((s) => s.id == id));

    return TraversalVetoScope(
        gate: _traverseGate,
        child: TimedLayoutBuilder(builder: (context, constraints) {
      final mainShells = <VShell>[];
      final dialogShells = <VShell>[];
      final named = _namedMainShell(shells);
      VShell? loneMainCandidate;
      var loneMainArea = -1;
      for (var s in shells) {
        if (_isMainShell(s, constraints, named)) {
          mainShells.add(s);
          continue;
        }
        dialogShells.add(s);
        // Ranked among the shells that could be promoted: unsized shells all tie on area, so
        // ranking every shell would let whichever arrives first take the slot. Skipped once Java
        // has named a main shell — "none of them is it" is then an answer, not a gap to fill.
        if (named == null && _qualifiesAsLoneMain(s, constraints)) {
          final area = _shellArea(s);
          if (area > loneMainArea) {
            loneMainArea = area;
            loneMainCandidate = s;
          }
        }
      }
      if (mainShells.isEmpty && loneMainCandidate != null) {
        dialogShells.remove(loneMainCandidate);
        mainShells.add(loneMainCandidate!);
      }
      for (var s in mainShells) {
        // Size only. The main shell is drawn Positioned.fill, so its x/y never placed it here --
        // they are where its window sits ON SCREEN, learned from the OS, and overwriting them with
        // zero is what made every screen coordinate derived from this shell wrong by that distance.
        s.bounds!.width = constraints.maxWidth.toInt();
        s.bounds!.height = constraints.maxHeight.toInt();
      }
      final mainOrigin = mainShells.isNotEmpty && mainShells.first.bounds != null
          ? Offset(mainShells.first.bounds!.x.toDouble(),
              mainShells.first.bounds!.y.toDouble())
          : Offset.zero;

      // Feed the main shell's title to the CSD overlay strip (it's already in the Display
      // state, so no separate event is needed). Deferred so we don't notify during build.
      final title = mainShells.isNotEmpty ? (mainShells.first.text ?? '') : '';
      if (csdWindowTitle.value != title) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          csdWindowTitle.value = title;
        });
      }
      final mainShellId = mainShells.isNotEmpty ? mainShells.first.id : null;
      if (csdMainShellId.value != mainShellId) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          csdMainShellId.value = mainShellId;
        });
      }

      final modern = modernDialogs;
      _notePages(dialogShells, modern);
      final frame = DialogFrame.of(dialogShells,
          modern: modern, selectedPage: _selectedPage, pagesAside: _pagesAside);
      _settlePopTarget(frame);
      bool cornerCard(VShell s) => modern && DialogPresentation.cornerCard(s.presentation);
      bool hosted(VShell s) => modern && DialogPresentation.hostedPage(s);
      final pages = [for (final s in dialogShells) if (hosted(s)) s];
      final dialogs = [for (final s in dialogShells) if (!hosted(s)) s];
      Rect local(Rect r) => r.shift(-mainOrigin);
      // The topmost modal shell shown in each frame, the window's or a page's, is drawn over a scrim.
      final scrimFor = <int, int>{};
      for (var i = 0; i < dialogs.length; i++) {
        final s = dialogs[i];
        if (isModalShell(s) && !frame.isHidden(s.id) && !cornerCard(s)) scrimFor[frame.owners[s.id] ?? 0] = i;
      }
      final scrimIndexes = {for (final e in scrimFor.entries) e.value: e.key};
      final scrimColor = Theme.of(context).extension<DisplayThemeExtension>()!.modalOverlayColor;
      final shownPage = frame.pages.where((p) => !frame.isHidden(p.shellId)).firstOrNull;
      final stripPage = shownPage ?? frame.pages.lastOrNull;

      Widget floating(VShell s, {Rect? centreIn}) => KeyedSubtree(
            key: ValueKey(s.id),
            child: FloatingShellChromeScope(
              viewportConstraints: constraints,
              activeShellId: _display.activeShellId,
              frameHidden: frame.isHidden(s.id),
              crumbs: frame.crumbsOf(s.id),
              centreIn: centreIn,
              leaving: _leaving.isLeaving(s.id),
              child: gen.mapWidgetFromValue(s),
            ),
          );

      return WindowOriginScope(
        origin: mainOrigin,
        child: Stack(children: [
        // Each window on its own layer, so a repaint inside one shell does not repaint the others.
        for (final s in mainShells)
          KeyedSubtree(
            key: ValueKey(s.id),
            child: Positioned.fill(child: RepaintBoundary(child: gen.mapWidgetFromValue(s))),
          ),
        // Pages are part of the workbench: the menus and popups opened over it are drawn above them.
        if (stripPage != null && !_pagesAside)
          Positioned.fromRect(
            key: const ValueKey('dialogFrame.pageStrip'),
            rect: local(stripPage.host),
            child: PageBackdrop(
              pages: frame.pages,
              shown: shownPage?.shellId,
              stripHeight: stripPage.strip,
              onSelect: (id) => setState(() {
                _selectedPage = id;
                _pagesAside = false;
              }),
              onEditors: () => setState(() => _pagesAside = true),
              onClose: (id) => EquoCommService.sendTo(gen.WireType.shell, id, gen.WireChannel.shellClose, null),
              onMaximize: (id) =>
                  EquoCommService.sendTo(gen.WireType.shell, id, gen.WireChannel.dialogFrameMaximize, null),
            ),
          ),
        for (final s in pages) floating(s),
        if (stripPage != null && _pagesAside)
          PageReturnChip(
            host: local(stripPage.host),
            pages: frame.pages,
            onReturn: () => setState(() => _pagesAside = false),
          ),
        for (final popup in (_popups ?? const <VMenu>[]))
          KeyedSubtree(
            key: ValueKey(popup.id),
            child: Positioned.fill(child: gen.mapWidgetFromValue(popup)),
          ),
        for (var i = 0; i < dialogs.length; i++) ...[
          if (cornerCard(dialogs[i]))
            // The operation holds the window's input, as its modal dialog did, without dimming it.
            Positioned.fill(
              key: const ValueKey('dialogFrame.inputPaused'),
              child: const MouseRegion(
                cursor: SystemMouseCursors.progress,
                child: AbsorbPointer(child: SizedBox.expand()),
              ),
            ),
          if (scrimIndexes.containsKey(i))
            scrimIndexes[i] == 0
                ? Positioned.fill(key: const ValueKey('dialogFrame.scrim'), child: ColoredBox(color: scrimColor))
                : Positioned.fromRect(
                    key: const ValueKey('dialogFrame.scrim'),
                    rect: local(frame.pageOf(scrimIndexes[i]!)!.host),
                    child: ColoredBox(color: scrimColor)),
          floating(dialogs[i],
              centreIn: frame.ownerOf(dialogs[i].id) == null ? null : local(frame.ownerOf(dialogs[i].id)!.host)),
        ],
        // Above the shells: one of them can be the tooltip's own.
        for (final tooltip in (_display.tooltips ?? []))
          KeyedSubtree(
            key: _tooltipShowings.keyOf(tooltip),
            child: Positioned.fill(child: gen.mapWidgetFromValue(tooltip)),
          ),
      ]),
      );
    }));
  }
}