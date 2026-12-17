import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../theme/theme_settings/menu_theme_settings.dart';
import 'package:flutter/services.dart';
import '../comm/comm.dart';
import '../gen/menu.dart';
import '../gen/menuitem.dart';
import '../gen/swt.dart';
import '../gen/widget.dart';
import '../impl/item_evolve.dart';
import '../styles.dart';
import '../theme/theme_extensions/menu_theme_extension.dart';
import '../theme/theme_extensions/menuitem_theme_extension.dart';
import '../theme/theme_settings/menuitem_theme_settings.dart';
import 'menu_evolve.dart';
import 'utils/image_utils.dart';
import 'utils/menu_mnemonics.dart';
import 'utils/pointer.dart';
import 'utils/mnemonic_text.dart';
import 'utils/text_utils.dart';
import 'utils/quiet_animations.dart';
import 'widget_config.dart';
import 'menu_key_trace.dart';
import 'utils/test_anchors.dart';

class MenuItemImpl<T extends MenuItemSwt, V extends VMenuItem>
    extends ItemImpl<T, V> {
  bool? _localSelection;
  bool _isRadio = false;

  @override
  void initState() {
    super.initState();
    _localSelection = state.selection;
    _isRadio = StyleBits(state.style).has(SWT.RADIO);
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    _localSelection = state.selection;
  }

  void _setLocalSelection(bool selected) {
    if (mounted) {
      setState(() {
        _localSelection = selected;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final widgetTheme = Theme.of(context).extension<MenuItemThemeExtension>()!;
    final menuTheme = Theme.of(context).extension<MenuThemeExtension>()!;
    final style = StyleBits(state.style);
    final isEnabled = state.enabled ?? false;

    if (_isRadio) {
      _registerRadioCallback(context);
    }

    if (style.has(SWT.SEPARATOR)) {
      return _buildSeparator(widgetTheme);
    }

    if (style.has(SWT.CASCADE) && state.menu != null) {
      final split = splitMenuItemText(state.text);
      return tagSemantics(state, _CascadeMenuItemRow(
        widgetTheme: widgetTheme,
        menuTheme: menuTheme,
        isEnabled: isEnabled,
        text: split.label,
        leading: _buildLeading(context, widgetTheme, isEnabled),
        trailing: _buildAcceleratorText(widgetTheme, isEnabled, split.shortcut),
        subMenu: state.menu!,
        onArm: _sendArm,
        onHelp: _helpOnF1,
      ));
    }

    if (style.has(SWT.CHECK)) {
      return tagSemantics(state, _buildCheckMenuItem(context, widgetTheme, isEnabled));
    }

    if (style.has(SWT.RADIO)) {
      return tagSemantics(state, _buildRadioMenuItem(context, widgetTheme, isEnabled));
    }

    return tagSemantics(state, _buildPushMenuItem(context, widgetTheme, isEnabled));
  }

  Widget _buildSeparator(MenuItemThemeExtension widgetTheme) {
    return Container(
      height: widgetTheme.separatorHeight,
      margin: EdgeInsets.symmetric(
        vertical: widgetTheme.separatorMargin,
        horizontal: widgetTheme.itemPadding.horizontal / 2,
      ),
      color: widgetTheme.separatorColor,
    );
  }

  Widget _buildCheckMenuItem(
      BuildContext context,
      MenuItemThemeExtension widgetTheme,
      bool isEnabled,
      ) {
    final textStyle = getMenuItemTextStyle(widgetTheme, isEnabled: isEnabled);
    final isChecked = _localSelection ?? false;
    final notifier = MenuChangeNotifier.of(context);
    final split = splitMenuItemText(state.text);

    return _MenuItemRow(
      widgetTheme: widgetTheme,
      isEnabled: isEnabled,
      onArm: _sendArm,
      onHelp: _helpOnF1,
      onTap: isEnabled ? _onCheckPressed : null,
      leading: _buildLeading(
        context,
        widgetTheme,
        isEnabled,
        indicator: _MenuCheckbox(
          widgetTheme: widgetTheme,
          isEnabled: isEnabled,
          isSelected: isChecked,
        ),
      ),
      trailing: _buildAcceleratorText(widgetTheme, isEnabled, split.shortcut),
      label: split.label,
      child: MnemonicText(split.label, style: textStyle),
    );
  }

  Widget? _buildAcceleratorText(
    MenuItemThemeExtension widgetTheme,
    bool isEnabled,
    String? shortcut,
  ) {
    final text = shortcut ??
        (state.accelerator != null ? formatAccelerator(state.accelerator!) : null);
    if (text == null) return null;
    return Text(
      text,
      style: getMenuItemAcceleratorTextStyle(widgetTheme, isEnabled: isEnabled),
    );
  }

  Widget _buildRadioMenuItem(
      BuildContext context,
      MenuItemThemeExtension widgetTheme,
      bool isEnabled,
      ) {
    final textStyle = getMenuItemTextStyle(widgetTheme, isEnabled: isEnabled);
    final isSelected = _localSelection ?? false;
    final notifier = MenuChangeNotifier.of(context);
    final split = splitMenuItemText(state.text);

    return _MenuItemRow(
      widgetTheme: widgetTheme,
      isEnabled: isEnabled,
      onArm: _sendArm,
      onHelp: _helpOnF1,
      onTap: isEnabled ? _onRadioPressed : null,
      leading: _buildLeading(
        context,
        widgetTheme,
        isEnabled,
        indicator: _MenuRadioButton(
          widgetTheme: widgetTheme,
          isEnabled: isEnabled,
          isSelected: isSelected,
        ),
      ),
      trailing: _buildAcceleratorText(widgetTheme, isEnabled, split.shortcut),
      label: split.label,
      child: MnemonicText(split.label, style: textStyle),
    );
  }

  Widget _buildPushMenuItem(
      BuildContext context,
      MenuItemThemeExtension widgetTheme,
      bool isEnabled,
      ) {
    final textStyle = getMenuItemTextStyle(widgetTheme, isEnabled: isEnabled);

    final notifier = MenuChangeNotifier.of(context);
    final capturedState = state;
    final capturedWidget = widget;

    final split = splitMenuItemText(capturedState.text);

    return _MenuItemRow(
      widgetTheme: widgetTheme,
      isEnabled: isEnabled,
      onArm: _sendArm,
      onHelp: _helpOnF1,
      onTap: isEnabled ? () {
        if (notifier == null) {
          capturedWidget.sendSelectionSelection(capturedState, null);
          return;
        }
        notifier.registerPendingChange(
            () => capturedWidget.sendSelectionSelection(capturedState, null));
        notifier.closeMenu();
      } : null,
      leading: _buildLeading(context, widgetTheme, isEnabled),
      trailing: _buildAcceleratorText(widgetTheme, isEnabled, split.shortcut),
      label: split.label,
      child: MnemonicText(split.label, style: textStyle),
    );
  }

  Widget? _buildMenuIcon(MenuItemThemeExtension widgetTheme, bool isEnabled) {
    if (state.image == null) return null;
    return ImageUtils.buildVImage(
      state.image,
      size: widgetTheme.iconSize,
      color: isEnabled ? widgetTheme.iconColor : widgetTheme.disabledIconColor,
      enabled: isEnabled,
      useBinaryImage: true,
      renderAsIcon: true,
    );
  }

  /// The item's toggle [indicator] and image, each in its column of the menu
  /// ([MenuLeadingColumns]); a column the menu reserves stays empty in an item without that part.
  Widget? _buildLeading(
    BuildContext context,
    MenuItemThemeExtension widgetTheme,
    bool isEnabled, {
    Widget? indicator,
  }) {
    final columns = MenuLeadingColumns.of(context);
    final icon = _buildMenuIcon(widgetTheme, isEnabled);
    final toggle = indicator != null || (columns?.toggle ?? false);
    final image = icon != null || (columns?.image ?? false);
    if (!toggle && !image) return null;
    final toggleWidth = math.max(widgetTheme.checkboxSize, widgetTheme.radioButtonSize);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (toggle) _leadingSlot(toggleWidth, indicator),
        if (toggle && image) SizedBox(width: widgetTheme.iconTextSpacing),
        if (image) _leadingSlot(widgetTheme.iconSize, icon),
      ],
    );
  }

  static Widget _leadingSlot(double width, Widget? content) => SizedBox(
        width: width,
        child: content == null
            ? null
            : Align(alignment: Alignment.centerLeft, heightFactor: 1, child: content),
      );

  void _registerRadioCallback(BuildContext context) {
    final notifier = MenuChangeNotifier.of(context);
    if (notifier != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        notifier.menuState.registerRadioCallback(state, _setLocalSelection);
      });
    }
  }

  void _onCheckPressed() {
    setState(() {
      _localSelection = !(_localSelection ?? false);
    });
    _sendSelectionEvent();
    MenuChangeNotifier.of(context)?.closeMenu();
  }

  void _onRadioPressed() {
    final notifier = MenuChangeNotifier.of(context);
    if (notifier != null) {
      notifier.menuState.notifyRadioSelected(state);
    }
    setState(() {
      _localSelection = true;
    });
    _sendSelectionEvent();
    notifier?.closeMenu();
  }

  void _sendArm() => widget.sendArmArm(state, null);

  /// Win32's menu loop answers F1 on the armed item: the menu closes, then the item hears its Help.
  VoidCallback? get _helpOnF1 => defaultTargetPlatform == TargetPlatform.windows ? _sendHelp : null;

  void _sendHelp() {
    _sendOnceClosed(() => widget.sendHelpHelp(state, null), pick: false);
    MenuChangeNotifier.of(context)?.closeMenu();
  }

  void _sendSelectionEvent() => _sendOnceClosed(() => widget.sendSelectionSelection(state, null));

  /// Sends once the item's menus are hidden, as natively; at once outside a menu.
  void _sendOnceClosed(VoidCallback send, {bool pick = true}) {
    final notifier = MenuChangeNotifier.of(context);
    if (notifier != null) {
      notifier.registerPendingChange(send, pick: pick);
    } else {
      send();
    }
  }
}

class _MenuItemRow extends StatefulWidget {
  final MenuItemThemeExtension widgetTheme;
  final bool isEnabled;
  final VoidCallback? onTap;
  final Widget? leading;
  final Widget child;
  final Widget? trailing;
  /// The item's text, `&` marker included, for [MenuMnemonics].
  final String label;
  final VoidCallback? onArm;
  /// F1 on the item: its Help, as Win32's menu loop sends it.
  final VoidCallback? onHelp;

  const _MenuItemRow({
    required this.widgetTheme,
    required this.isEnabled,
    this.onArm,
    this.onHelp,
    this.onTap,
    this.leading,
    required this.child,
    this.trailing,
    required this.label,
  });

  @override
  State<_MenuItemRow> createState() => _MenuItemRowState();
}

class _MenuItemRowState extends State<_MenuItemRow> with MenuMnemonicItem {
  final FocusNode _focusNode = FocusNode(debugLabel: 'MenuItem');
  bool _isFocused = false;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  // Focus is the menu's single current item, so hover moves it here and the arrow keys continue from it.
  void _handleHover(PointerHoverEvent event) {
    if (!widget.isEnabled || _focusNode.hasFocus) return;
    _focusNode.requestFocus();
    FocusTraversalGroup.of(context).invalidateScopeData(FocusScope.of(context));
  }

  void _handleFocusChange(bool focused) {
    setState(() => _isFocused = focused);
    if (focused) widget.onArm?.call();
  }

  // Without this, _MenuItemRow is mouse-only: it has no FocusNode at all, so a freshly-opened
  // menu has nothing for arrow-key navigation to move between and nothing for Enter/Space to
  // activate -- unlike Flutter's stock MenuItemButton, this is a fully custom row widget.
  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.f1 && widget.onHelp != null) {
      widget.onHelp!();
      return KeyEventResult.handled;
    }
    if (widget.onTap != null &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter ||
            key == LogicalKeyboardKey.space)) {
      widget.onTap!();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    registerMnemonic(_focusNode, widget.label, widget.isEnabled ? widget.onTap : null);
    return Opacity(
      opacity: widget.isEnabled ? 1.0 : widget.widgetTheme.disabledOpacity,
      child: Focus(
        focusNode: _focusNode,
        canRequestFocus: widget.isEnabled,
        onKeyEvent: _handleKeyEvent,
        onFocusChange: _handleFocusChange,
        child: MouseRegion(
          onHover: _handleHover,
          child: Listener(
            onPointerUp: (e) {
              if (e.buttons == 0 && widget.onTap != null) {
                widget.onTap!();
              }
            },
            child: GestureDetector(
            child: QuietAnimatedContainer(
              duration: widget.widgetTheme.animationDuration,
              constraints: BoxConstraints(
                minHeight: widget.widgetTheme.itemHeight,
              ),
              padding: widget.widgetTheme.itemPadding,
              decoration: BoxDecoration(
                color: getMenuItemRowBackgroundColor(widget.widgetTheme, widget.isEnabled, _isFocused),
                borderRadius: BorderRadius.circular(
                  widget.widgetTheme.borderRadius,
                ),
              ),
              child: Row(
                children: [
                  if (widget.leading != null) ...[
                    widget.leading!,
                    SizedBox(width: widget.widgetTheme.iconTextSpacing),
                  ],
                  Expanded(child: widget.child),
                  if (widget.trailing != null) ...[
                    SizedBox(width: widget.widgetTheme.textAcceleratorSpacing),
                    widget.trailing!,
                  ],
                ],
              ),
            ),
          ),
          ),
        ),
      ),
    );
  }
}

/// How long a cascade waits for Java to answer its Show before it offers the items it has.
const _showAnswerWait = Duration(milliseconds: 1500);

final _cascadeActivateKeys = {
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.space,
};

final _cascadeOpenKeys = {
  LogicalKeyboardKey.arrowRight,
  LogicalKeyboardKey.arrowLeft,
  ..._cascadeActivateKeys,
};

/// Natively a cascade opens on hover, a click, Right, Enter or Space, never because Up or Down made it
/// the current item; Flutter opens one whenever it gets the focus. A click only opens it, where
/// Flutter's toggle would close the submenu the pointer's hover has just opened. Enter and Space,
/// which reach the same toggle, never close it either.
class _CascadeMenuController extends MenuController {
  _CascadeMenuController(this._mayOpen, this._keepOpen);

  final bool Function() _mayOpen;
  final bool Function() _keepOpen;

  /// [force] opens it whatever [_mayOpen] says, for an opening the user asked for by key.
  @override
  void open({Offset? position, bool force = false}) {
    if (force || _mayOpen()) super.open(position: position);
  }

  @override
  void close() {
    if (!_keepOpen()) super.close();
  }
}

class _CascadeMenuItemRow extends StatefulWidget {
  final MenuItemThemeExtension widgetTheme;
  final MenuThemeExtension menuTheme;
  final bool isEnabled;
  final String text;
  final Widget? leading;
  final Widget? trailing;
  final VMenu subMenu;
  final VoidCallback onArm;
  /// F1 while the cascade is the armed item; see [_MenuItemRow.onHelp].
  final VoidCallback? onHelp;

  const _CascadeMenuItemRow({
    required this.widgetTheme,
    required this.menuTheme,
    required this.isEnabled,
    required this.text,
    this.leading,
    this.trailing,
    required this.subMenu,
    required this.onArm,
    this.onHelp,
  });

  @override
  State<_CascadeMenuItemRow> createState() => _CascadeMenuItemRowState();
}

class _CascadeMenuItemRowState extends State<_CascadeMenuItemRow> with MenuMnemonicItem {
  late final _CascadeMenuController _menuController = _CascadeMenuController(
      () => _isHovered || _isPressed || _isKeyDownHere(_cascadeOpenKeys),
      () => _isPressed || _isKeyDownHere(_cascadeActivateKeys));
  // The last key pressed while this row was current. An opening key still held from before (the
  // Enter that opened the menu this row is first in) does not open its submenu.
  LogicalKeyboardKey? _keyDownHere;

  bool _isKeyDownHere(Set<LogicalKeyboardKey> keys) =>
      _keyDownHere != null &&
      keys.contains(_keyDownHere) &&
      HardwareKeyboard.instance.isLogicalKeyPressed(_keyDownHere!);

  late final FocusNode _buttonFocusNode =
      FocusNode(debugLabel: 'Cascade', onKeyEvent: _enterOpenSubmenu);
  final FocusNode _submenuFocusNode = FocusNode(debugLabel: 'Cascade.menu');
  final FocusNode _awaitingFocusNode = FocusNode(debugLabel: 'Cascade.awaitingShown');
  // SizedBox.shrink() placeholder ensures SubmenuButton is always interactive
  List<Widget> _menuChildren = const [SizedBox.shrink()];
  bool _isHovered = false;
  // A touch has no hover, so the press itself has to let the tap open the submenu.
  bool _isPressed = false;
  bool _shown = false;
  // Shows sent that Java has not answered yet. Until it has, the submenu offers no item: a Show
  // listener may replace them (JFace refills a dynamic contribution with new items), and a pick on
  // one it disposed never reaches Java. Natively the Show runs before the submenu appears.
  int _showsUnanswered = 0;
  Timer? _showAnswerTimeout;
  MenuItemsWatch? _itemsWatch;
  // Opened by its mnemonic: the keyboard moves onto the first item as soon as the submenu has one.
  bool _focusFirstItemWhenFilled = false;

  @override
  void initState() {
    super.initState();
    // If items are already provided (non-lazy case), use them immediately
    final existingItems = widget.subMenu.items;
    if (existingItems != null && existingItems.isNotEmpty) {
      _menuChildren = existingItems
          .map((item) => MenuItemSwt(key: ValueKey(item.id), value: item))
          .toList();
    }
    _itemsWatch = MenuItemsWatch(widget.subMenu, _itemsArrived);
  }

  void _itemsArrived(List<VMenuItem> arrived) {
    if (!mounted) return;
    final items = arrived.map((item) => MenuItemSwt(key: ValueKey(item.id), value: item)).toList();
    setState(() {
      _menuChildren = items.isEmpty ? const [SizedBox.shrink()] : items;
    });
    if (_focusFirstItemWhenFilled) _focusFirstItemNextFrame();
  }

  void _onShown() {
    if (!mounted) return;
    setState(() => _showsUnanswered--);
    if (_showsUnanswered == 0) _answered();
  }

  // An answer lost on the way (a dropped frame, a Java side that never answers) must not leave the
  // submenu empty for good: past this wait it offers the items it has.
  void _stopWaitingForShown() {
    if (!mounted || _showsUnanswered == 0) return;
    MenuImpl.stopAwaitingShown(widget.subMenu.id, _onShown);
    setState(() => _showsUnanswered = 0);
    _answered();
  }

  void _answered() {
    _showAnswerTimeout?.cancel();
    _showAnswerTimeout = null;
    // A key pressed while the submenu waited moved the keyboard onto its placeholder.
    if (_awaitingFocusNode.hasFocus) _focusFirstItemWhenFilled = true;
    if (_focusFirstItemWhenFilled) _focusFirstItemNextFrame();
  }

  @override
  void didUpdateWidget(_CascadeMenuItemRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_itemsWatch?.watches(widget.subMenu) != true) {
      _itemsWatch?.dispose();
      _itemsWatch = MenuItemsWatch(widget.subMenu, _itemsArrived);
    }
    if (oldWidget.subMenu.id != widget.subMenu.id) {
      MenuImpl.stopAwaitingShown(oldWidget.subMenu.id, _onShown);
      _showsUnanswered = 0;
      _showAnswerTimeout?.cancel();
      _showAnswerTimeout = null;
    }
    final items = widget.subMenu.items;
    if (items != null &&
        items.isNotEmpty &&
        !_sameItems(items, oldWidget.subMenu.items)) {
      _menuChildren = items
          .map((item) => MenuItemSwt(key: ValueKey(item.id), value: item))
          .toList();
    }
  }

  // Compares the item properties that affect rendering. Keep in sync with the
  // render-affecting fields of VMenuItem. Image is compared by presence only
  // (not its bytes) to avoid serializing icon data on every parent rebuild.
  bool _sameItems(List<VMenuItem>? a, List<VMenuItem>? b) {
    if (a == null || b == null) return a == b;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i], y = b[i];
      if (x.id != y.id ||
          x.style != y.style ||
          x.text != y.text ||
          x.enabled != y.enabled ||
          x.selection != y.selection ||
          x.accelerator != y.accelerator ||
          x.toolTipText != y.toolTipText ||
          x.menu?.id != y.menu?.id ||
          (x.image == null) != (y.image == null)) {
        return false;
      }
    }
    return true;
  }

  @override
  void dispose() {
    MenuImpl.stopAwaitingShown(widget.subMenu.id, _onShown);
    _showAnswerTimeout?.cancel();
    _itemsWatch?.dispose();
    _buttonFocusNode.dispose();
    _submenuFocusNode.dispose();
    _awaitingFocusNode.dispose();
    super.dispose();
  }

  // Another item of this menu became current, from hover or the keyboard: the submenu goes, as natively.
  void _handleFocusChange(bool focused) {
    if (focused) widget.onArm();
    _closeSubmenuIfFocusLeft();
  }

  void _closeSubmenuIfFocusLeft() {
    if (_menuController.isOpen && !_buttonFocusNode.hasFocus && !_submenuFocusNode.hasFocus) {
      _menuController.close();
    }
  }

  // Natively a hover-opened submenu takes Up/Down; one the keyboard opened already holds the focus.
  KeyEventResult _enterOpenSubmenu(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (event is KeyDownEvent) _keyDownHere = key;
    if (event is KeyDownEvent && key == LogicalKeyboardKey.f1 && widget.onHelp != null) {
      widget.onHelp!();
      return KeyEventResult.handled;
    }
    // Flutter's own Escape on a submenu button closes every menu up to the root.
    if (event is KeyDownEvent && key == LogicalKeyboardKey.escape) {
      MenuKeyTrace.log(() => 'escape on a cascade item, its submenu ${_menuController.isOpen ? 'open' : 'closed'}');
      if (_menuController.isOpen) {
        _menuController.close();
      } else {
        MenuMnemonics.closeMenuOf(context);
      }
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent && !_menuController.isOpen && widget.isEnabled &&
        (MenuMnemonics.of(context)?.activeBar ?? false) &&
        (key == LogicalKeyboardKey.arrowDown ||
            key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter ||
            key == LogicalKeyboardKey.space)) {
      _openFromMnemonic();
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent || !_menuController.isOpen || !_isHovered) {
      return KeyEventResult.ignored;
    }
    if (key != LogicalKeyboardKey.arrowDown && key != LogicalKeyboardKey.arrowUp) {
      return KeyEventResult.ignored;
    }
    final items = _submenuFocusNode.traversalDescendants.toList();
    if (items.isEmpty) return KeyEventResult.ignored;
    (key == LogicalKeyboardKey.arrowDown ? items.first : items.last).requestFocus();
    return KeyEventResult.handled;
  }

  void _onHover(bool hovering) {
    _isHovered = hovering;
  }

  // Deferred past the focus change that opened the submenu, so Java hears the item's Arm first.
  void _onSubmenuOpen() {
    _shown = true;
    // A key opened it: the keyboard goes onto its first item once there is one, as natively.
    if (_isKeyDownHere(_cascadeOpenKeys)) _focusFirstItemWhenFilled = true;
    scheduleMicrotask(() {
      if (mounted && _shown) _requestItems();
    });
  }

  // Hide goes out when the submenu starts closing: onClose waits for the closing animation, by
  // which time the next cascade has already sent its Show.
  void _onSubmenuAnimation(AnimationStatus status) {
    if (status == AnimationStatus.reverse || status.isDismissed) _sendHide();
  }

  void _openFromMnemonic() {
    _buttonFocusNode.requestFocus();
    _menuController.open(force: true);
    _focusFirstItemWhenFilled = true;
    _focusFirstItemNextFrame();
  }

  void _focusFirstItemNextFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_focusFirstItemWhenFilled || !_menuController.isOpen || _showsUnanswered > 0) return;
      final items = _submenuFocusNode.traversalDescendants;
      if (items.isEmpty) return;
      _focusFirstItemWhenFilled = false;
      items.first.requestFocus();
    });
  }

  void _sendHide() {
    _focusFirstItemWhenFilled = false;
    if (!_shown) return;
    _shown = false;
    final picked = mounted &&
        (context.getInheritedWidgetOfExactType<MenuChangeNotifier>()?.hasPendingChange?.call() ?? false);
    MenuSwt<VMenu>(value: widget.subMenu).sendMenuHide(widget.subMenu, menuHideEvent(picked: picked));
  }

  void _requestItems() {
    setState(() => _showsUnanswered++);
    MenuImpl.awaitShown(widget.subMenu.id, _onShown);
    _showAnswerTimeout?.cancel();
    _showAnswerTimeout = Timer(_showAnswerWait, _stopWaitingForShown);
    MenuSwt<VMenu>(value: widget.subMenu).sendMenuShow(widget.subMenu, null);
  }

  @override
  Widget build(BuildContext context) {
    registerMnemonic(_buttonFocusNode, widget.text, widget.isEnabled ? _openFromMnemonic : null);
    final textStyle = getMenuItemTextStyle(widget.widgetTheme, isEnabled: widget.isEnabled);
    final answered = _showsUnanswered == 0;
    // Something to hold the keyboard a key moved into the submenu, which would close if it went elsewhere.
    final children = answered ? _menuChildren : [Focus(focusNode: _awaitingFocusNode, child: const SizedBox.shrink())];
    return Opacity(
      opacity: widget.isEnabled ? 1.0 : widget.widgetTheme.disabledOpacity,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: double.infinity,
          minHeight: widget.widgetTheme.itemHeight,
        ),
        child: Listener(
          onPointerDown: (_) => _isPressed = true,
          onPointerUp: (_) => scheduleMicrotask(() => _isPressed = false),
          onPointerCancel: (_) => _isPressed = false,
          child: SubmenuButton(
                controller: _menuController,
                focusNode: _buttonFocusNode,
                onHover: _onHover,
                onOpen: _onSubmenuOpen,
                onClose: _sendHide,
                onAnimationStatusChanged: _onSubmenuAnimation,
                onFocusChange: _handleFocusChange,
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith((states) {
                    if (!widget.isEnabled) return widget.widgetTheme.backgroundColor;
                    // SubmenuButton focuses itself on hover, so focus is the single current-item signal.
                    if (states.contains(WidgetState.focused) || _menuController.isOpen) {
                      return widget.widgetTheme.hoverBackgroundColor;
                    }
                    return widget.widgetTheme.backgroundColor;
                  }),
                  overlayColor: WidgetStateProperty.all(Colors.transparent),
                  padding: WidgetStateProperty.all(widget.widgetTheme.itemPadding),
                  minimumSize: WidgetStateProperty.all(
                    Size(widget.widgetTheme.minItemWidth, widget.widgetTheme.itemHeight),
                  ),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: WidgetStateProperty.all(
                    RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(widget.widgetTheme.borderRadius),
                    ),
                  ),
                  animationDuration: widget.widgetTheme.animationDuration,
                ),
                menuStyle: answered
                    ? MenuStyle(
                        backgroundColor: WidgetStateProperty.all(widget.menuTheme.popupBackgroundColor),
                        side: getMenuPopupSide(widget.menuTheme),
                        elevation: WidgetStateProperty.all(widget.menuTheme.popupElevation),
                        padding: WidgetStateProperty.all(widget.menuTheme.popupPadding),
                        shape: WidgetStateProperty.all(
                          RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(widget.menuTheme.borderRadius),
                          ),
                        ),
                      )
                    // Nothing to see or to click while it waits, whatever the ambient MenuTheme says.
                    : const MenuStyle(
                        backgroundColor: WidgetStatePropertyAll(Colors.transparent),
                        shadowColor: WidgetStatePropertyAll(Colors.transparent),
                        surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
                        side: WidgetStatePropertyAll(BorderSide.none),
                        elevation: WidgetStatePropertyAll(0),
                        padding: WidgetStatePropertyAll(EdgeInsets.zero),
                      ),
                menuChildren: [
                  pointerInterceptor(
                    MenuMnemonics(
                      focusNode: _submenuFocusNode,
                      close: _menuController.close,
                      onFocusChange: (_) => _closeSubmenuIfFocusLeft(),
                      child: MenuLeadingColumns.ofChildren(
                        children,
                        child: Column(mainAxisSize: MainAxisSize.min, children: children),
                      ),
                    ),
                  ),
                ],
                child: Row(
                  children: [
                    if (widget.leading != null) ...[
                      widget.leading!,
                      SizedBox(width: widget.widgetTheme.iconTextSpacing),
                    ],
                    Expanded(
                      child: MnemonicText(widget.text, style: textStyle),
                    ),
                    if (widget.trailing != null) ...[
                      SizedBox(width: widget.widgetTheme.textAcceleratorSpacing),
                      widget.trailing!,
                    ],
                  ],
                ),
              ),
        ),
      ),
    );
  }
}

/// Set by `swt.evolve.transparent_menu_check_box`: CHECK and RADIO items draw only their mark, in
/// the item text colour, as native menus do. A theme can get the same by making the box colours
/// transparent.
bool get _transparentMenuCheckBox => getConfigFlags().transparent_menu_check_box ?? false;

class _MenuCheckbox extends StatefulWidget {
  final MenuItemThemeExtension widgetTheme;
  final bool isEnabled;
  final bool isSelected;

  const _MenuCheckbox({
    required this.widgetTheme,
    required this.isEnabled,
    required this.isSelected,
  });

  @override
  State<_MenuCheckbox> createState() => _MenuCheckboxState();
}

class _MenuCheckboxState extends State<_MenuCheckbox> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final size = widget.widgetTheme.checkboxSize;

    Color backgroundColor;
    Color borderColor;

    Color checkmarkColor;

    if (_transparentMenuCheckBox) {
      backgroundColor = Colors.transparent;
      borderColor = Colors.transparent;
      checkmarkColor = getMenuItemTextColor(widget.widgetTheme, isEnabled: widget.isEnabled);
    } else {
      backgroundColor = getMenuCheckboxBackgroundColor(widget.widgetTheme, widget.isSelected, _isHovered, widget.isEnabled);
      borderColor = getMenuCheckboxBorderColor(widget.widgetTheme, widget.isSelected, _isHovered, widget.isEnabled);
      checkmarkColor = widget.widgetTheme.checkboxCheckmarkColor;
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: QuietAnimatedContainer(
        duration: widget.widgetTheme.animationDuration,
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(
            widget.widgetTheme.checkboxBorderRadius,
          ),
          border: Border.all(
            color: borderColor,
            width: widget.widgetTheme.checkboxBorderWidth,
          ),
        ),
        child: widget.isSelected
            ? Icon(
          Icons.check,
          size: widget.widgetTheme.checkboxCheckmarkSize,
          color: checkmarkColor,
        )
            : null,
      ),
    );
  }
}

class _MenuRadioButton extends StatefulWidget {
  final MenuItemThemeExtension widgetTheme;
  final bool isEnabled;
  final bool isSelected;

  const _MenuRadioButton({
    required this.widgetTheme,
    required this.isEnabled,
    required this.isSelected,
  });

  @override
  State<_MenuRadioButton> createState() => _MenuRadioButtonState();
}

class _MenuRadioButtonState extends State<_MenuRadioButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final size = widget.widgetTheme.radioButtonSize;

    Color backgroundColor;
    Color borderColor;

    Color innerColor;

    if (_transparentMenuCheckBox) {
      backgroundColor = Colors.transparent;
      borderColor = Colors.transparent;
      innerColor = getMenuItemTextColor(widget.widgetTheme, isEnabled: widget.isEnabled);
    } else {
      backgroundColor = getMenuRadioBackgroundColor(widget.widgetTheme, widget.isSelected, _isHovered, widget.isEnabled);
      borderColor = getMenuRadioBorderColor(widget.widgetTheme, widget.isSelected, _isHovered, widget.isEnabled);
      innerColor = widget.widgetTheme.radioButtonInnerColor;
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: QuietAnimatedContainer(
        duration: widget.widgetTheme.animationDuration,
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: backgroundColor,
          shape: BoxShape.circle,
          border: Border.all(
            color: borderColor,
            width: widget.widgetTheme.radioButtonBorderWidth,
          ),
        ),
        child: widget.isSelected
            ? Center(
          child: Container(
            width: widget.widgetTheme.radioButtonInnerSize,
            height: widget.widgetTheme.radioButtonInnerSize,
            decoration: BoxDecoration(
              color: innerColor,
              shape: BoxShape.circle,
            ),
          ),
        )
            : null,
      ),
    );
  }
}