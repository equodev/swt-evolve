package org.eclipse.swt.widgets;

import dev.equo.swt.FlutterBridge;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Color;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.GraphicsUtils;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.graphics.Rectangle;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.WeakHashMap;

public class ControlHelper {

    public static int inPaintDepth;

    // The control each native Shell last announced as activated, so the next announcement can end it.
    // Only an embedded Dart control in a native Shell lands here: a Dart Shell tracks its own active
    // control (FlutterBridge.setActiveControl). The control is held weakly: it is inside the Shell, so
    // a strong value would keep its own key alive.
    private static final Map<Shell, java.lang.ref.WeakReference<Control>> lastActivated =
            Collections.synchronizedMap(new WeakHashMap<>());

    // Area the Paint being dispatched is scoped to, null when it covers the whole client area. A GC
    // opened during that dispatch carries it to Flutter, which composites within it.
    private static Rectangle paintDamage;

    /** JFace's vertical ruler of a text editor: each of its columns is a Canvas inside it. */
    static final String RULER_CANVAS = "org.eclipse.jface.text.source.CompositeRuler$CompositeRulerCanvas";

    /**
     * What {@code control} answers for getBackground(): {@code background}, except for a column of an
     * editor's vertical ruler while Evolve paints dark, which answers the ruler's. The annotation and
     * folding columns fill themselves with their own background, which an e4 CSS theme sets by widget
     * class name; e4 does not see their anonymous Canvas subclass as a Canvas, so a dark theme's
     * editor rule misses them and they keep a colour the rest of the editor does not have.
     */
    public static org.eclipse.swt.graphics.Color background(DartControl control, org.eclipse.swt.graphics.Color background) {
        Composite parent = control.parent;
        if (parent == null || !RULER_CANVAS.equals(parent.getClass().getName())) return background;
        if (!(control.display.getImpl() instanceof DartDisplay) || !((DartDisplay) control.display.getImpl()).darkTheme())
            return background;
        return parent.getBackground();
    }

    /** The outline Evolve draws inside the bounds of a control created with BORDER. */
    static final int BORDER_WIDTH = 1;

    /** The border Evolve draws on each side of a control created with BORDER, 0 without one. */
    static int borderWidth(DartControl control) {
        return (control.getApi().style & SWT.BORDER) != 0 ? BORDER_WIDTH : 0;
    }

    /**
     * The id of the live DragSource or DropTarget a control holds under {@code key} ({@code DND.DRAG_SOURCE_KEY}
     * or {@code DND.DROP_TARGET_KEY}), or null, for the client to address it by.
     */
    public static Long dndId(Widget control, String key) {
        Object held = control.isDisposed() ? null : control.getData(key);
        if (!(held instanceof org.eclipse.swt.dnd.DragSource || held instanceof org.eclipse.swt.dnd.DropTarget)
                || ((Widget) held).isDisposed())
            return null;
        return FlutterBridge.id(((Widget) held).getImpl());
    }

    /** The damage the in-flight Paint is scoped to, or null outside one / for a full-area Paint. */
    public static Rectangle currentPaintDamage() {
        return paintDamage;
    }

    /**
     * Takes the keys the client sends while a widget runs an event loop of its own that owns the keyboard,
     * as a Tracker does: they go to it instead of the focus control.
     */
    public interface KeyCapture {
        /** Handles a KeyDown or KeyUp; false when the capture is over and the key goes where it would have. */
        boolean key(int type, Event event);
    }

    private static final String KEY_CAPTURE = "dev.equo.swt.keyCapture";

    /** Makes {@code capture} take the keys of {@code display}, or stops capturing them with null; answers the one it replaces. */
    public static KeyCapture captureKeys(Display display, KeyCapture capture) {
        if (display.isDisposed())
            return null;
        KeyCapture before = (KeyCapture) display.getData(KEY_CAPTURE);
        display.setData(KEY_CAPTURE, capture);
        return before;
    }

    /** Hands a key from the client to the capture of {@code display}; false when there is none to take it. */
    public static boolean capturedKey(Display display, int type, Event event) {
        if (display == null || display.isDisposed())
            return false;
        Object data = display.getData(KEY_CAPTURE);
        if (!(data instanceof KeyCapture))
            return false;
        KeyCapture capture = (KeyCapture) data;
        if (capture.key(type, event))
            return true;
        if (!display.isDisposed() && display.getData(KEY_CAPTURE) == capture)
            display.setData(KEY_CAPTURE, null);
        return false;
    }

    private static final String RELEASE_OWNER = "dev.equo.swt.releaseOwner";

    /**
     * Makes {@code owner} say whether an event loop a widget runs of its own takes the pointer's release, as a
     * Tracker's does until its loop ends, or stops with null; answers the one it replaces.
     */
    public static java.util.function.BooleanSupplier ownRelease(Display display, java.util.function.BooleanSupplier owner) {
        if (display.isDisposed())
            return null;
        java.util.function.BooleanSupplier before = (java.util.function.BooleanSupplier) display.getData(RELEASE_OWNER);
        display.setData(RELEASE_OWNER, owner);
        return before;
    }

    /** Whether the release the client reports belongs to such a loop rather than to the control it was pressed on. */
    static boolean releaseOwned(Display display) {
        Object owner = display.getData(RELEASE_OWNER);
        return owner instanceof java.util.function.BooleanSupplier && ((java.util.function.BooleanSupplier) owner).getAsBoolean();
    }

    public static void sendFlutterKeyDown(DartWidget widget, Event event) {
        if (capturedKey(widget.display, SWT.KeyDown, event))
            return;
        if (widget instanceof DartControl && AcceleratorHelper.translate(((DartControl) widget).getApi(), event))
            return;
        widget.sendEvent(SWT.KeyDown, event);
        translateTraversal(widget, event);
    }

    /**
     * Dart controls have no OS window proc to turn a KeyDown into {@link SWT#Traverse}, so a widget's
     * own Escape runs the same traversal as a Display-routed one, up to the Shell.
     */
    private static void translateTraversal(DartWidget widget, Event keyEvent) {
        if (keyEvent.keyCode != SWT.ESC || !(widget instanceof DartControl) || widget.isDisposed())
            return;
        wholeTraversal((DartControl) widget, keyEvent, SWT.TRAVERSE_ESCAPE);
    }

    /**
     * Native SWT starts a traversal at {@code display.getFocusControl()}, not necessarily the widget
     * that observed the key. When the key was forwarded by an actual control that control is already
     * the right start. But a shell-level Escape (the shell's Flutter focus scope caught the key
     * because no child holds Flutter focus) must start at the control the app's Traverse listener
     * sits on — the focused control — or the walk fires only on the shell and misses the listener.
     * {@code getFocusControl()} is Java-side tracked (see {@code DisplayBridge}), so it is set even
     * though no Flutter FocusIn reached Java.
     */
    private static Control resolveTraverseStart(DartControl origin) {
        Control self = origin.getApi();
        if (!(self instanceof Shell))
            return self;
        Shell shell = (Shell) self;
        Control fc = shell.getDisplay().getFocusControl();
        if (fc != null && !fc.isDisposed() && fc.getShell() == shell && fc.getImpl() instanceof DartControl)
            return fc;
        return self;
    }

    /**
     * The character GTK and Win32 report for a Ctrl chord: a letter or {@code @}..{@code _} becomes
     * its ASCII control character (Ctrl+C is 3). Cocoa reports the key's own character. The browser
     * reports the latter everywhere, so this follows the platform the application runs on.
     */
    public static void applyControlCharacter(Event key) {
        if ((key.stateMask & SWT.CTRL) == 0 || key.character > 0x7F || "cocoa".equals(dev.equo.swt.ServerPlatform.get()))
            return;
        int c = key.character;
        if ('a' <= c && c <= 'z')
            c -= 'a' - 'A';
        if ('@' <= c && c <= '_')
            key.character = (char) (c - '@');
    }

    /**
     * Presents a Cmd chord from a Mac client as the {@link SWT#MOD1} chord this platform binds: the
     * web platform's MOD1 is Ctrl, so Cmd+S must arrive as Ctrl+S for the shortcut to run. Where
     * MOD1 is Cmd already (Cocoa) the chord is left as it is.
     */
    public static void applyClientModifier(Event key) {
        if ((key.stateMask & SWT.COMMAND) == 0)
            return;
        key.stateMask = (key.stateMask & ~SWT.COMMAND) | SWT.MOD1;
    }

    /** What {@link #routeKeyDown} did with a key. */
    public static final class RoutedKey {
        /** Whether the KeyDown was delivered, and its doit after the listeners ran. */
        public final boolean delivered, keyDoit;
        /** The Traverse's doit after the listeners ran, or false when the key traverses nothing. */
        public final boolean traverseDoit;

        RoutedKey(boolean delivered, boolean keyDoit, boolean traverseDoit) {
            this.delivered = delivered;
            this.keyDoit = keyDoit;
            this.traverseDoit = traverseDoit;
        }
    }

    /**
     * Offers a key to the menu accelerators, then a traversal key as {@link SWT#Traverse}, before
     * the KeyDown, in the order every platform's key dispatch does. Escape and Enter run the whole
     * traversal here, up to the shell; the client performs a Tab traversal itself. The client sends
     * an Escape with {@code doit=false} when it closes the control's open drop-down popup.
     */
    public static RoutedKey routeKeyDown(DartControl control, Event key) {
        boolean closesPopup = key.keyCode == SWT.ESC && !key.doit;
        key.doit = true;
        if (control.getBridge() != null)
            control.getBridge().forgetKeyboardTraversal();
        MenuHelper.noteKeyDown(control.getApi(), key);
        if (AcceleratorHelper.translate(control.getApi(), key))
            return new RoutedKey(false, false, false);
        int detail = traverseDetail(key.keyCode, key.stateMask, mirroredParent(control));
        boolean mnemonic = detail == SWT.TRAVERSE_NONE && isMnemonicTrigger(key);
        if (mnemonic)
            detail = SWT.TRAVERSE_MNEMONIC;
        boolean traversed = false;
        boolean traverseDoit = false;
        if (closesPopup) {
            traversed = offerPopupEscape(control, key);
        } else if (key.keyCode == SWT.ESC) {
            traversed = wholeTraversal(control, key, SWT.TRAVERSE_ESCAPE);
        } else if (detail == SWT.TRAVERSE_RETURN) {
            traversed = wholeTraversal(control, key, SWT.TRAVERSE_RETURN);
            if (control instanceof DartText)
                TextHelper.returnRouted((DartText) control, key, traversed);
        } else if (detail != SWT.TRAVERSE_NONE) {
            Event e = new Event();
            e.character = key.character;
            e.keyCode = key.keyCode;
            e.stateMask = key.stateMask;
            e.detail = detail;
            e.doit = detail == SWT.TRAVERSE_MNEMONIC ? MnemonicHelper.matchesOwn(control.getApi(), (char) key.keyCode)
                    : traversesByDefault(control, detail);
            control.sendEvent(SWT.Traverse, e);
            if (control.isDisposed())
                return new RoutedKey(false, false, false);
            traverseDoit = e.doit;
            // Control.translateMnemonic: a mnemonic the focus control does not take is offered to the rest of its shell.
            if (!e.doit && e.detail == SWT.TRAVERSE_MNEMONIC)
                traversed = MnemonicHelper.offer(control.getApi(), key);
            if (e.doit) {
                switch (e.detail) {
                    // A listener that consumed the key clears the detail; Control.traverse counts it as done.
                    case SWT.TRAVERSE_NONE:
                        traversed = true;
                        break;
                    // A Tab with nowhere to go is not a traversal: natively the key is delivered.
                    case SWT.TRAVERSE_TAB_NEXT:
                    case SWT.TRAVERSE_TAB_PREVIOUS:
                        traversed = hasTabStop(control.getApi().getShell());
                        // The client moves the focus itself once it has the verdict, and reports it as a FocusIn;
                        // with no other tab stop it moves none, and reports none.
                        if (traversed && control.getBridge() != null
                                && hasTabStop(control.getApi().getShell(), control.getApi()))
                            control.getBridge().noteKeyboardTraversal();
                        break;
                    case SWT.TRAVERSE_MNEMONIC:
                        // One the focus control let through but does not hold still goes to the rest of the shell.
                        traversed = MnemonicHelper.activate(control.getApi(), (char) key.keyCode, key.stateMask)
                                || MnemonicHelper.offer(control.getApi(), key);
                        break;
                    case SWT.TRAVERSE_PAGE_NEXT:
                    case SWT.TRAVERSE_PAGE_PREVIOUS:
                        traversed = TabFolderHelper.traversePage(control, e.detail == SWT.TRAVERSE_PAGE_NEXT, key.stateMask);
                        break;
                    // A lone radio has no sibling to move to and keeps the key, as natively.
                    case SWT.TRAVERSE_ARROW_NEXT:
                    case SWT.TRAVERSE_ARROW_PREVIOUS:
                        traversed = control.traverseItem(e.detail == SWT.TRAVERSE_ARROW_NEXT);
                        break;
                    default:
                        break;
                }
            }
        }
        if (traversed || control.isDisposed())
            return new RoutedKey(false, false, traverseDoit);
        control.sendEvent(SWT.KeyDown, key);
        rememberTypingKey(control, key);
        if (key.doit && !control.isDisposed()) {
            applyPlatformKey(control, key);
            // The key's own action (a Spinner step's Verify, say) may have disposed the control.
            if (!control.isDisposed())
                MenuHelper.keyDownDelivered(control.getApi(), key);
        }
        return new RoutedKey(true, key.doit, traverseDoit);
    }

    /** Delivers a KeyUp to the focused control; the release of a lone Alt then activates the menu bar. */
    public static void routeKeyUp(DartControl control, Event key) {
        key.doit = true;
        control.sendEvent(SWT.KeyUp, key);
        if (!control.isDisposed())
            MenuHelper.keyUpDelivered(control.getApi(), key);
    }

    /**
     * What the platform does with a key no listener vetoed: an item view moves its selection, a
     * spinner or scale steps its value.
     */
    private static void applyPlatformKey(DartControl control, Event key) {
        if (isMenuKey(key))
            showMenuFromKeyboard(control);
        else if (control instanceof DartTable)
            TableHelper.moveSelectionByKey((DartTable) control, key);
        else if (control instanceof DartList)
            ListHelper.moveSelectionByKey((DartList) control, key);
        else if (control instanceof DartSpinner)
            SpinnerHelper.stepByKey((DartSpinner) control, key);
        else if (control instanceof DartScale)
            ScaleHelper.stepByKey((DartScale) control, key);
        else if (control instanceof DartTabFolder)
            TabFolderHelper.moveSelectionByKey((DartTabFolder) control, key);
        else if (control instanceof DartSash)
            SashHelper.moveByKey((DartSash) control, key);
        else if (control instanceof DartLink)
            LinkHelper.actOnKey((DartLink) control, key);
    }

    /** Shift+F10, which Win32 and GTK turn into a context-menu request (Cocoa has no such key). */
    private static boolean isMenuKey(Event key) {
        return key.keyCode == SWT.F10 && (key.stateMask & SWT.MODIFIER_MASK) == SWT.SHIFT;
    }

    /**
     * A context-menu request from the keyboard (Shift+F10 or the Menu key), as Win32's showMenu
     * handles it: MenuDetect with {@link SWT#MENU_KEYBOARD}, located under the selected item of an
     * item view, then the control's menu unless a listener vetoed it. With no item to anchor to the
     * menu opens at the pointer, where Menu.setVisible puts a menu without a location.
     */
    public static void showMenuFromKeyboard(DartControl control) {
        Control api = control.getApi();
        Point anchor = keyboardMenuAnchor(api);
        Event event = new Event();
        Point start = anchor != null ? anchor : api.getDisplay().getCursorLocation();
        event.x = start.x;
        event.y = start.y;
        event.detail = SWT.MENU_KEYBOARD;
        control.sendEvent(SWT.MenuDetect, event);
        if (control.isDisposed() || !event.doit)
            return;
        Menu menu = api.getMenu();
        if (menu == null || menu.isDisposed())
            return;
        Point requested = new Point(event.x, event.y);
        if (anchor != null || !requested.equals(start))
            menu.setLocation(requested);
        menu.setVisible(true);
    }

    /** Below the middle of the selected item, kept inside the client area, in display coordinates. */
    private static Point keyboardMenuAnchor(Control api) {
        Rectangle bounds = null;
        if (api instanceof Tree) {
            TreeItem[] selection = ((Tree) api).getSelection();
            if (selection.length > 0)
                bounds = selection[0].getBounds();
        } else if (api instanceof Table) {
            TableItem[] selection = ((Table) api).getSelection();
            if (selection.length > 0)
                bounds = selection[0].getBounds();
        }
        if (bounds == null)
            return null;
        Rectangle client = ((Scrollable) api).getClientArea();
        int x = Math.min(Math.max(client.x, bounds.x + bounds.width / 2), client.x + client.width);
        int y = Math.min(Math.max(client.y, bounds.y + bounds.height), client.y + client.height);
        return api.toDisplay(x, y);
    }

    /** Keeps the last KeyDown a control let through, for the edit it types; see {@link #takeTypingKey}. */
    private static void rememberTypingKey(DartControl control, Event key) {
        if (!key.doit || control.isDisposed()) {
            control.typingKey = null;
            return;
        }
        Event copy = new Event();
        copy.character = key.character;
        copy.keyCode = key.keyCode;
        copy.stateMask = key.stateMask;
        control.typingKey = copy;
    }

    /**
     * The KeyDown that typed the edit {@code control} is applying, or null when the edit came from
     * elsewhere (a paste, an input method). Natively a typed edit's Verify carries its key: the
     * typed character for an insertion, Backspace or Delete for a removal. Consumed once read.
     */
    static Event takeTypingKey(DartControl control, String inserted) {
        Event key = control.typingKey;
        control.typingKey = null;
        if (key == null)
            return null;
        boolean types = inserted.length() == 1 && key.character == inserted.charAt(0);
        boolean removes = inserted.isEmpty() && (key.character == SWT.BS || key.character == SWT.DEL);
        return types || removes ? key : null;
    }

    /**
     * Mirrors the natives' {@code traversalCode}: arrows stay in the control except in a radio
     * button, a key-listening canvas Composite keeps every key, and an editable multi-line Text
     * keeps Enter, unless a Traverse listener lets it go.
     */
    private static boolean traversesByDefault(DartControl control, int detail) {
        if (detail == SWT.TRAVERSE_ARROW_NEXT || detail == SWT.TRAVERSE_ARROW_PREVIOUS)
            return control.getApi() instanceof Button && (control.getApi().getStyle() & SWT.RADIO) != 0;
        if (detail == SWT.TRAVERSE_RETURN && control.getApi() instanceof Text) {
            int style = control.getApi().getStyle();
            if ((style & SWT.MULTI) != 0 && (style & SWT.READ_ONLY) == 0)
                return false;
        }
        if (control instanceof DartLink)
            return LinkHelper.tabLeaves((DartLink) control, detail);
        // Composite.traversalCode on GTK and Cocoa: a canvas that is NO_FOCUS or hooks a key keeps it.
        if (isCanvasComposite(control.getApi()) && ((control.getApi().getStyle() & SWT.NO_FOCUS) != 0
                || control.hooks(SWT.KeyDown) || control.hooks(SWT.KeyUp)))
            return false;
        return true;
    }

    /**
     * Whether the natives create {@code control} as a plain canvas (their CANVAS state): every
     * Composite but the subclasses that wrap a native control of their own.
     */
    private static boolean isCanvasComposite(Control control) {
        return control instanceof Composite && !(control instanceof Combo || control instanceof CoolBar
                || control instanceof DateTime || control instanceof ExpandBar || control instanceof Group
                || control instanceof Spinner || control instanceof TabFolder || control instanceof Table
                || control instanceof ToolBar || control instanceof Tree);
    }

    /** Whether {@code control} or a control inside it takes the focus from Tab, as natively. */
    static boolean hasTabStop(Control control) {
        return hasTabStop(control, null);
    }

    /**
     * As {@link #hasTabStop(Control)}, not counting {@code except} itself as a stop: where a Tab from it
     * can land. Its children still count, so a Tab from a shell that holds the focus lands on them.
     */
    static boolean hasTabStop(Control control, Control except) {
        if (control == null || control.isDisposed() || !control.getVisible() || !control.getEnabled())
            return false;
        boolean self = control != except;
        // A ToolBar with no enabled item has nowhere for Tab to stop, on every native.
        if (control instanceof ToolBar)
            return self && hasEnabledItem((ToolBar) control);
        // An ExpandBar with no item has no header for Tab to stop on: GTK and Cocoa pass it, as Evolve does.
        if (control instanceof ExpandBar)
            return self && ((ExpandBar) control).getItemCount() > 0;
        if (self && isTabStop(control))
            return true;
        if (control instanceof Composite) {
            for (Control child : ((Composite) control).getChildren()) {
                if (hasTabStop(child, except))
                    return true;
            }
        }
        return false;
    }

    /**
     * The controls Tab focuses on every native; a Label, Group, Sash, bar or gauge never is one. The one
     * rule: the client reads it as {@code VControl.tabStop}.
     */
    static boolean isTabStop(Control control) {
        if (org.eclipse.swt.custom.CComboHelper.ownsFieldFocus(control))
            return true;
        if ((control.getStyle() & SWT.NO_FOCUS) != 0)
            return false;
        if (control instanceof Button || control instanceof Combo || control instanceof DateTime
                || control instanceof org.eclipse.swt.widgets.List || control instanceof Scale || control instanceof Spinner
                || control instanceof TabFolder || control instanceof Table || control instanceof Tree
                || control instanceof Text || control instanceof org.eclipse.swt.custom.StyledText)
            return true;
        if (control instanceof Link)
            return holdsLink(((Link) control).getText());
        // A ToolBar is one stop, entered on its first enabled item, which the client picks: GTK's bar is
        // one tab group and Cocoa focuses its first item. Win32 alone makes one that is not FLAT NO_FOCUS.
        if (control instanceof ToolBar)
            return true;
        // An ExpandBar is one stop, on the header holding its focus, which its keys open, close and move;
        // the client stops on it only while it has an item.
        if (control instanceof ExpandBar)
            return true;
        // Composite.setTabGroupFocus: a Canvas or plain Composite takes Tab when it hooks a key event,
        // children or not.
        if (isCanvasComposite(control) && !(control instanceof Decorations) && control.getImpl() instanceof DartWidget) {
            DartWidget impl = (DartWidget) control.getImpl();
            return impl.hooks(SWT.KeyDown) || impl.hooks(SWT.KeyUp);
        }
        return false;
    }

    private static boolean hasEnabledItem(ToolBar bar) {
        for (ToolItem item : bar.getItems()) {
            if ((item.getStyle() & SWT.SEPARATOR) == 0 && item.getEnabled())
                return true;
        }
        return false;
    }

    /**
     * A key listener added or removed can change whether the control is a Tab stop; an Expand listener,
     * whether a Tree's client may open an item before Java has notified it.
     */
    static void hooksChanged(DartWidget widget, int eventType) {
        if ((eventType == SWT.KeyDown || eventType == SWT.KeyUp) && widget instanceof DartControl)
            ((DartControl) widget).getValue().markDirty(VControl.TAB_STOP);
        else if (eventType == SWT.Expand && widget instanceof DartTree)
            ((DartTree) widget).getValue().markDirty(VTree.EXPAND_LISTENED);
    }

    /** Whether a Link's text holds a link: {@code <a} followed by {@code >} or whitespace, as Link.parse reads one. */
    static boolean holdsLink(String text) {
        String lower = text.toLowerCase(java.util.Locale.ROOT);
        for (int i = lower.indexOf("<a"); i >= 0; i = lower.indexOf("<a", i + 1)) {
            if (i + 2 < lower.length() && (lower.charAt(i + 2) == '>' || Character.isWhitespace(lower.charAt(i + 2))))
                return true;
        }
        return false;
    }

    /**
     * The direction {@link SWT#AUTO_TEXT_DIRECTION} gives {@code text}: that of its first strong Bidi
     * character, or {@link SWT#NONE} when it has none.
     */
    public static int resolveTextDirection(String text) {
        for (int i = 0; i < text.length(); ) {
            int codePoint = text.codePointAt(i);
            switch (Character.getDirectionality(codePoint)) {
                case Character.DIRECTIONALITY_LEFT_TO_RIGHT:
                    return SWT.LEFT_TO_RIGHT;
                case Character.DIRECTIONALITY_RIGHT_TO_LEFT:
                case Character.DIRECTIONALITY_RIGHT_TO_LEFT_ARABIC:
                    return SWT.RIGHT_TO_LEFT;
                default:
                    i += Character.charCount(codePoint);
            }
        }
        return SWT.NONE;
    }

    public static boolean isModifierKey(int keyCode) {
        return keyCode == SWT.SHIFT || keyCode == SWT.CTRL || keyCode == SWT.ALT || keyCode == SWT.COMMAND;
    }

    /**
     * Escape and Enter run the whole traversal (a dialog closes or presses its default button), offered
     * with the doit the start control's native gives, so a control that keeps the key holds it.
     */
    private static boolean wholeTraversal(DartControl origin, Event keyEvent, int detail) {
        Control start = resolveTraverseStart(origin);
        if (start == null || start.isDisposed() || !(start.getImpl() instanceof DartControl))
            return false;
        DartControl impl = (DartControl) start.getImpl();
        Event event = traverseEventOf(keyEvent);
        event.doit = traversesByDefault(impl, detail);
        return impl.traverse(detail, event);
    }

    /**
     * Win32 offers the Escape that closes a drop-down's popup to the control and each parent up to
     * its Shell as a Traverse with {@code doit=false}: it closes no dialog unless a listener asks to.
     * Unlike {@code Control.traverse}, the walk goes on past a control that listens for Traverse:
     * Win32 reports the Shell's Traverse too.
     */
    private static boolean offerPopupEscape(DartControl origin, Event keyEvent) {
        Control start = resolveTraverseStart(origin);
        if (start == null || start.isDisposed())
            return false;
        Shell shell = start.getShell();
        for (Control control = start; control != null && control.getImpl() instanceof DartControl; control = control.getParent()) {
            Event event = traverseEventOf(keyEvent);
            event.detail = SWT.TRAVERSE_ESCAPE;
            event.doit = false;
            if (((DartControl) control.getImpl()).traverse(event))
                return true;
            if (control == shell || control.isDisposed())
                return false;
        }
        return false;
    }

    private static Event traverseEventOf(Event keyEvent) {
        Event event = new Event();
        event.character = keyEvent.character;
        event.keyCode = keyEvent.keyCode;
        event.keyLocation = keyEvent.keyLocation;
        event.stateMask = keyEvent.stateMask;
        return event;
    }

    /**
     * The controls the client scrolls itself, reporting the scroll: an item view's rows, a
     * ScrolledComposite's content. Moving their bar here as well would scroll them twice.
     */
    static boolean scrollsInClient(Widget api) {
        return api instanceof Table || api instanceof Tree || api instanceof org.eclipse.swt.widgets.List
                || api instanceof org.eclipse.swt.custom.ScrolledComposite;
    }

    /**
     * {@code count} is lines, positive up, or left when {@code type} is SWT.MouseHorizontalWheel; a
     * pixel scroll arrives in {@code detail}, positive down, and moves the bar by those pixels.
     * Listeners always see {@code detail} as SCROLL_LINE.
     */
    public static void handleMouseWheel(DartControl control, Event e) {
        int pixels = e.detail;
        boolean horizontal = e.type == SWT.MouseHorizontalWheel;
        e.detail = SWT.SCROLL_LINE;
        e.doit = true;
        if (!horizontal && org.eclipse.swt.custom.CComboHelper.deliverWheel(control.getApi(), e))
            return;
        control.sendEvent(horizontal ? SWT.MouseHorizontalWheel : SWT.MouseWheel, e);
        if (!e.doit || control.isDisposed() || !(control.getApi() instanceof Scrollable))
            return;
        if (scrollsInClient(control.getApi()))
            return;
        Scrollable scrollable = (Scrollable) control.getApi();
        ScrollBar bar = horizontal ? scrollable.getHorizontalBar() : scrollable.getVerticalBar();
        if (bar == null || !bar.getEnabled())
            return;
        int max = bar.getMaximum() - bar.getThumb();
        int step = pixels != 0 ? pixels : -e.count * bar.getIncrement();
        int selection = Math.max(bar.getMinimum(), Math.min(max, bar.getSelection() + step));
        if (selection == bar.getSelection())
            return;
        bar.setSelection(selection);
        Event scrolled = new Event();
        scrolled.detail = step < 0 ? SWT.ARROW_UP : SWT.ARROW_DOWN;
        bar.notifyListeners(SWT.Selection, scrolled);
    }

    /**
     * A right-click from the client. A control a modal shell covers gets no MenuDetect, but the client
     * still holds its menu for the verdict, so it is answered with a veto.
     */
    public static void menuDetect(DartControl control, Event e) {
        if (!control.isActive()) {
            e.doit = false;
            sendMenuDetectVerdict(control, e);
            return;
        }
        org.eclipse.swt.graphics.Point displayPt = control.toDisplay(e.x, e.y);
        e.x = displayPt.x;
        e.y = displayPt.y;
        control.sendEvent(SWT.MenuDetect, e);
        sendMenuDetectVerdict(control, e);
    }

    /** Answers the client's held context menu after the MenuDetect listeners have run. */
    public static void sendMenuDetectVerdict(DartWidget widget, Event e) {
        dev.equo.swt.FlutterBridge.send(widget, dev.equo.swt.WireTable.CHANNEL_MENU_VERDICT, dev.equo.swt.Java8.map("doit", e.doit));
    }

    /**
     * Whether the client withholds its own traversal for this key. Only Tab: it is the only key
     * Flutter traverses on by itself. Java must publish a verdict for exactly these keys — the
     * client matches by order, so an unpaired verdict would resolve the wrong proposal.
     */
    public static boolean isGatedTraversal(Event keyEvent) {
        return keyEvent.keyCode == SWT.TAB;
    }

    /**
     * Whether Java's Tab verdict for the focused {@code control} can be false, so the client waits
     * for it: a Traverse listener may veto the Tab, or the control keeps Tab by default.
     */
    static boolean mayKeepTab(DartControl control) {
        return control.hooks(SWT.Traverse) || !traversesByDefault(control, SWT.TRAVERSE_TAB_NEXT);
    }

    /** True when the key event is an {@code Alt+<letter/digit>} mnemonic trigger (no Ctrl/Command). */
    static boolean isMnemonicTrigger(Event ev) {
        if ((ev.stateMask & SWT.ALT) == 0)
            return false;
        if ((ev.stateMask & (SWT.CTRL | SWT.COMMAND)) != 0)
            return false;
        int key = ev.keyCode;
        return key > 0 && key <= 0xFFFF && (key & SWT.KEYCODE_BIT) == 0
                && Character.isLetterOrDigit((char) key);
    }

    /**
     * Whether the control's parent lays out right to left. Win32 and GTK then swap the traversal of
     * the left and right arrows, reading the parent's MIRRORED, which this backend leaves unset.
     */
    private static boolean mirroredParent(DartControl control) {
        Composite parent = control.getApi().getParent();
        return parent != null && (parent.getStyle() & SWT.RIGHT_TO_LEFT) != 0;
    }

    private static int traverseDetail(int keyCode, int stateMask, boolean mirroredParent) {
        if (mirroredParent && keyCode == SWT.ARROW_LEFT)
            keyCode = SWT.ARROW_RIGHT;
        else if (mirroredParent && keyCode == SWT.ARROW_RIGHT)
            keyCode = SWT.ARROW_LEFT;
        switch (keyCode) {
            // Escape is not here: it runs the whole traversal straight away; see wholeTraversal.
            case SWT.CR:
            case SWT.KEYPAD_CR:
                return SWT.TRAVERSE_RETURN;
            case SWT.ARROW_DOWN:
            case SWT.ARROW_RIGHT:
                return SWT.TRAVERSE_ARROW_NEXT;
            case SWT.ARROW_UP:
            case SWT.ARROW_LEFT:
                return SWT.TRAVERSE_ARROW_PREVIOUS;
            case SWT.TAB:
                return (stateMask & SWT.SHIFT) != 0 ? SWT.TRAVERSE_TAB_PREVIOUS : SWT.TRAVERSE_TAB_NEXT;
            case SWT.PAGE_DOWN:
                return (stateMask & SWT.CTRL) != 0 ? SWT.TRAVERSE_PAGE_NEXT : SWT.TRAVERSE_NONE;
            case SWT.PAGE_UP:
                return (stateMask & SWT.CTRL) != 0 ? SWT.TRAVERSE_PAGE_PREVIOUS : SWT.TRAVERSE_NONE;
            default:
                return SWT.TRAVERSE_NONE;
        }
    }

    // CompositeThemeExtension.panelChildGap: what a main composite leaves around each of its panels.
    private static final int PANEL_CHILD_GAP = 3;

    /**
     * The bounds {@code c} takes when its parent asks for {@code asked}. A main composite leaves a gap
     * around each child and draws a panel in the rest, so the rest is the child's bounds: whatever
     * lays out by them (a CTabFolder, a SashLayout) then fills exactly what is drawn. A place or a
     * size read back and set again is kept, or each round would take the gap off once more.
     */
    static Rectangle boundsInPanel(DartControl c, Rectangle asked, boolean move, boolean resize) {
        boolean empty = asked.width <= 0 || asked.height <= 0;
        if (empty || c.parent == null || !(c.parent.getImpl() instanceof DartComposite) || !laysOutChildrenAsPanels(c.parent)) {
            c.inPanel = false;
            return asked;
        }
        boolean samePlace = !move || (asked.x == c.bounds.x && asked.y == c.bounds.y);
        boolean sameSize = !resize || (asked.width == c.bounds.width && asked.height == c.bounds.height);
        if (c.inPanel && samePlace && sameSize) return asked;
        c.inPanel = true;
        int at = move ? PANEL_CHILD_GAP : 0;
        int off = resize ? 2 * PANEL_CHILD_GAP : 0;
        return new Rectangle(asked.x + at, asked.y + at, Math.max(0, asked.width - off), Math.max(0, asked.height - off));
    }

    /** Adds to {@code offset} where {@code control}'s origin is in the native ancestor it answers, or on the display when there is none. */
    private static Control walkToSwtAncestor(Control control, Point offset) {
        Control current = control;
        while (current != null && (current.getImpl() instanceof DartControl)) {
            Rectangle bounds = current.getBounds();
            int x = bounds.x, y = bounds.y;
            // Plain cast, not a pattern: this source set is also compiled at -source 8 and -source 11
            // for the older SWT versions, where a binding instanceof is a compile error.
            if (current instanceof Shell) {
                Shell shell = (Shell) current;
                DartControl impl = (DartControl) current.getImpl();
                FlutterBridge bridge = impl.getBridge();
                // The bridge knows which shells it shows as a window (no Flutter title bar) and where
                // that window's content sits on screen; the geometry guess is only for a bridge that
                // does not host shells.
                boolean windowRoot = bridge instanceof dev.equo.swt.WindowBridge
                    ? ((dev.equo.swt.WindowBridge) bridge).rootsAWindow(shell)
                    : isMainShell(shell);
                int st = current.getStyle();
                boolean showsTitleBar = (st & SWT.NO_TRIM) == 0
                    && ((st & SWT.TITLE) != 0 || (st & SWT.CLOSE) != 0);
                if (showsTitleBar && !windowRoot) {
                    y += (st & SWT.TOOL) != 0 ? 22 : 30;
                }
                if (bridge != null) {
                    Point origin = bridge.getWindowOrigin(impl);
                    x += origin.x;
                    y += origin.y;
                }
                offset.x += x;
                offset.y += y;
                return null;
            }
            Composite parent = current.getParent();
            // Only a Dart-backed titled Group, and only the title row: getClientArea puts the client
            // origin at (GROUP_BORDER, 0), so the row drawn above the content is in nobody's bounds.
            // A native-backed Group in a mixed display lays its children out inside the client area
            // the platform gives it, so their bounds already carry the row.
            //
            // Every other container lays its children out in its own coordinates, so their bounds
            // already carry whatever the container draws above them: a CTabFolder's page sits at
            // y = the tab strip's height, and computeTrim reports that same height again. Applying
            // this there adds the strip a second time, once per folder in the chain, and everything
            // mapped through it lands that much too low.
            if (parent.getImpl() instanceof DartGroup && !((Group) parent).getText().isEmpty()) {
                y -= parent.computeTrim(0, 0, 0, 0).y;
            }
            // A Decorations' own menu strip sits outside its client area, as a native menu bar does,
            // so no child's bounds carry it.
            if (parent instanceof Decorations) {
                y += Sizes.ownMenuStripHeight((Decorations) parent);
            }
            offset.x += x;
            offset.y += y;
            current = parent;
        }
        return current;
    }

    /**
     * {@code bounds}, in display coordinates, cut to the panel {@code control} sits in.
     */
    static Rectangle insideOwnPanel(Control control, Rectangle bounds) {
        for (Control c = control; !(c instanceof Shell); c = c.getParent()) {
            Composite parent = c.getParent();
            if (laysOutChildrenAsPanels(parent)) {
                Point at = c.toDisplay(0, 0);
                Point size = c.getSize();
                return bounds.intersection(new Rectangle(at.x, at.y, size.x, size.y));
            }
        }
        return bounds;
    }

    /** MainCompositeImpl.laysOutChildrenAsPanels: a main composite that is not inside a panel itself. */
    private static boolean laysOutChildrenAsPanels(Composite composite) {
        return "MainComposite".equals(FlutterBridge.widgetName(composite.getImpl()))
            && !insidePanel(composite);
    }

    /** SashPanelMarker.of() as the client resolves it for this control's build. */
    private static boolean insidePanel(Control control) {
        Composite parent = control.getParent();
        if (parent == null || !(parent.getImpl() instanceof DartControl)) return false;
        String name = FlutterBridge.widgetName(parent.getImpl());
        if ("MainComposite".equals(name)) return laysOutChildrenAsPanels(parent);
        // A plain Composite hands its children a cleared marker.
        if ("Composite".equals(name)) return false;
        return insidePanel(parent);
    }

    private static boolean isMainShell(Shell shell) {
        // The bridge knows which shell fills its window; ask it rather than inferring. The guesses
        // below cannot tell a main shell from a floating one once a window may sit anywhere on
        // screen, and getting it wrong adds a title-bar inset to every coordinate inside the shell.
        if (shell.getImpl() instanceof DartControl) {
            dev.equo.swt.FlutterBridge bridge = ((DartControl) shell.getImpl()).getBridge();
            if (bridge instanceof dev.equo.swt.WindowBridge) {
                return ((dev.equo.swt.WindowBridge) bridge).rendersAsMainWindow(shell);
            }
        }
        Rectangle b = shell.getBounds();
        if (b.x != 0 || b.y != 0)
            return false;
        int modal = SWT.APPLICATION_MODAL | SWT.SYSTEM_MODAL | SWT.PRIMARY_MODAL;
        if ((shell.getStyle() & modal) != 0)
            return false;
        if (b.width == 1024 && b.height == 768)
            return true;
        Rectangle view = screenToMeasureAgainst(shell);
        if (view == null)
            return false;
        return b.width >= Math.round(view.width * 0.8f)
            && b.height >= Math.round(view.height * 0.8f);
    }

    /**
     * The screen area a shell's size is compared against, or null when there is none to compare with.
     * <p>
     * Shell.getMonitor() is the right question but not always an answered one: a shell that has not
     * been placed on a monitor yet has none to name, while the Display already knows of one. Reading
     * it unguarded made toDisplay throw from inside the walk, which surfaced as a
     * NullPointerException on an unrelated caller rather than as a missing monitor.
     */
    private static Rectangle screenToMeasureAgainst(Shell shell) {
        Monitor monitor = shell.getMonitor();
        if (monitor == null) {
            Display display = shell.getDisplay();
            Monitor[] monitors = display == null ? null : display.getMonitors();
            if (monitors != null && monitors.length > 0)
                monitor = monitors[0];
        }
        return monitor == null ? null : monitor.getClientArea();
    }

    static Point toDisplay(DartControl dartControl, int x, int y) {
        Point at = new Point(x, y);
        Control ancestor = walkToSwtAncestor(dartControl.getApi(), at);
        return ancestor != null ? ancestor.toDisplay(at.x, at.y) : at;
    }

    /**
     * The font a control draws in when the application set none. A Tree's or Table's rows are drawn
     * in the theme's item font, so that is the font their owner-draw listeners and label providers
     * are handed too, or an owner-drawn row's text draws smaller than the rows around it. Not when
     * the application's fonts are honoured (use_swt_fonts), nor in compact rows, which are laid out
     * for the system font.
     */
    static org.eclipse.swt.graphics.Font defaultFont(DartControl control) {
        dev.equo.swt.size.TextStyle rows = themeRowStyle(control);
        return rows != null
                ? org.eclipse.swt.graphics.GCHelper.themeFont(control.display, rows)
                : control.display.getSystemFont();
    }

    /**
     * The font {@code control} answers with {@code font} set on it. A Tree or Table set to the system
     * font, as views commonly hand a control their parent's, draws in the theme's item font as with
     * none set (see {@link #defaultFont}), but in that font's style.
     */
    static org.eclipse.swt.graphics.Font font(DartControl control, org.eclipse.swt.graphics.Font font) {
        if (font == null) return defaultFont(control);
        dev.equo.swt.size.TextStyle rows = themeRowStyle(control);
        if (rows == null || !isSystemFace(control.display, font)) return font;
        int style = font.getFontData()[0].getStyle() & (SWT.BOLD | SWT.ITALIC);
        return org.eclipse.swt.graphics.GCHelper.themeFont(control.display, rows, style);
    }

    /** The theme style {@code control}'s rows draw in, or null when its rows draw in its own font. */
    private static dev.equo.swt.size.TextStyle themeRowStyle(DartControl control) {
        if (dev.equo.swt.Config.getConfigFlags().use_swt_fonts || DisplayHelper.compactRows(control.display)) return null;
        if (control instanceof DartTree) return dev.equo.swt.size.TreeItemTheme.get().textStyle();
        if (control instanceof DartTable) return dev.equo.swt.size.TableItemTheme.get().textStyle();
        return null;
    }

    private static boolean isSystemFace(Display display, org.eclipse.swt.graphics.Font font) {
        if (font.isDisposed()) return false;
        org.eclipse.swt.graphics.FontData a = font.getFontData()[0];
        org.eclipse.swt.graphics.FontData b = display.getSystemFont().getFontData()[0];
        return a.getName().equalsIgnoreCase(b.getName()) && a.getHeight() == b.getHeight();
    }

    static Point toControl(DartControl dartControl, int x, int y) {
        Point origin = new Point(0, 0);
        Control ancestor = walkToSwtAncestor(dartControl.getApi(), origin);
        Point at = ancestor != null ? ancestor.toControl(x, y) : new Point(x, y);
        return new Point(at.x - origin.x, at.y - origin.y);
    }

    static PaintState paintState(DartControl c) {
        if (c.paintState == null) c.paintState = new PaintState();
        return c.paintState;
    }

    private static boolean paints(DartControl c) {
        return c.hooks(SWT.Paint) || paintState(c).showsPaintedFrame;
    }

    static void paint(DartControl c, Event e) {
        // The client asks for this paint from every Control it mounts, having no way to know which
        // ones paint themselves. Answering one that listens for nothing still builds a GC and
        // disposes it -- a whole VGC push per control, for no drawing.
        if (!paints(c)) return;
        // The client only asks when its view is stale, so the bridge's record of it is out of date.
        dev.equo.swt.FlutterBridge.forgetWhatIsShown(c.getApi());
        if (c.drawCount > 0 || paintState(c).queued) return;
        paintState(c).damageAll();
        firePaint(c);
    }

    /**
     * Declares that what the control paints is out of date. Reachable from the custom-widget
     * package, unlike Widget.hooks(int).
     */
    /**
     * A control's background image changed. The client draws that image itself, under what the
     * control paints, so the change shows without a Paint; one is still wanted for a paint listener
     * that draws with {@code getBackgroundImage()}. A listener that sets its own control's image
     * while painting it has drawn this Paint with that image already, so it asks for no second one.
     */
    public static void backgroundImageChanged(DartControl c) {
        if (c.paintState != null && c.paintState.painting) return;
        markDamaged(c);
    }

    /**
     * Whether moving {@code c} above (or below) {@code sibling} — the top (or bottom) when null — would
     * leave its parent's drawing order as it is. Such a move does nothing, and skipping it skips the
     * walk it starts: every later sibling's whole subtree has its visible region reset. CTabFolder
     * moves its toolbar to the top, where it already is, on every resize.
     */
    public static boolean zOrderUnchanged(DartControl c, Control sibling, boolean above) {
        Control self = c.getApi();
        if (sibling == self) return true;
        Composite parent = self.getParent();
        if (parent == null) return false;
        Control[] children = parent.getImpl()._getChildren();
        int index = indexOf(children, self);
        if (index < 0) return false;
        if (sibling == null) return above ? index == 0 : index == children.length - 1;
        int at = indexOf(children, sibling);
        if (at < 0) return false;
        return above ? index == at - 1 : index == at + 1;
    }

    private static int indexOf(Control[] children, Control control) {
        for (int i = 0; i < children.length; i++) {
            if (children[i] == control) return i;
        }
        return -1;
    }

    public static void markDamaged(DartControl c) {
        if (paints(c)) {
            paint(c);
        }
        markOwnerDrawnCellsDamaged(c, false);
    }

    /**
     * As {@link #markDamaged(DartControl)}, for a control whose size changed. A StyledText's
     * listener-provided styles are named again only when the lines they are asked for may be other
     * lines: a LineGetStyle or LineGetBackground listener answers for a line's offset and text, which
     * a resize changes only through the lines shown ({@link #stylesBand}). The Console resized at
     * every step of a sash drag otherwise ran its listener for every line it shows, to send nothing.
     */
    public static void markResized(DartControl c) {
        if (paints(c)) {
            paint(c);
        }
        markOwnerDrawnCellsDamaged(c, true);
    }

    /** Whether {@code widget} is a row of a Table or Tree whose cells the application's {@code SWT.PaintItem} listener paints. */
    public static boolean paintedByItsControl(DartWidget widget) {
        Widget control = widget instanceof DartTreeItem ? ((DartTreeItem) widget).parent
                : widget instanceof DartTableItem ? ((DartTableItem) widget).parent : null;
        return control != null && ((DartWidget) control.getImpl()).hooks(SWT.PaintItem);
    }

    /** As {@link #markDamaged(DartControl)}, for an invalidation that named the area it dirtied. */
    public static void markDamaged(DartControl c, int x, int y, int width, int height) {
        if (c.hooks(SWT.Paint)) {
            paint(c, x, y, width, height);
        } else if (paintState(c).showsPaintedFrame) {
            // Only a full-area cycle drops every layer the listener left.
            paint(c);
        }
        markOwnerDrawnCellsDamaged(c, false);
    }

    /**
     * A control that draws its own cells derives their content by running the application's
     * {@code SWT.PaintItem} listener, so a repaint is the only announcement that the derived content
     * changed — nothing else names those properties, and an update carries only what it names.
     *
     * <p>Area-scoped invalidations name their rows too: the cost is one dirty flag per existing row,
     * and narrowing it to the rows the rectangle covers would mean mapping pixels back to rows here.
     */
    private static void markOwnerDrawnCellsDamaged(DartControl c, boolean resized) {
        markListenerProvidedStyles(c, resized);
        if (!c.hooks(SWT.PaintItem) || !(c instanceof DartTable || c instanceof DartTree)) {
            return;
        }
        long[] inputs = ownerDrawInputs(c);
        PaintState state = paintState(c);
        // A resize repaints what it exposes, as native SWT does on Windows: rows painted from the same
        // inputs paint the same, and running the application's listeners again for each of them would
        // only find that out.
        if (resized && java.util.Arrays.equals(inputs, state.ownerDrawInputs))
            return;
        if (resized && c instanceof DartTree && onlyCellsStartMoved(inputs, state.ownerDrawInputs)) {
            // The tree's edge gap, a fraction of its width, moved its cells by a unit: what the rows
            // draw at their cells moves with them, so the painting stays right, and the rows are named
            // once the resizing stops rather than at every step of a sash drag that crosses a unit.
            state.ownerDrawInputs = inputs;
            nameOwnerDrawnCellsOnceSettled(c, state);
            return;
        }
        state.ownerDrawInputs = inputs;
        if (state.cellsSettle != null) c.display.timerExec(-1, state.cellsSettle);
        if (c instanceof DartTable) {
            TableHelper.nameOwnerDrawnCells((DartTable) c);
        } else {
            TreeHelper.nameOwnerDrawnCells((DartTree) c);
        }
    }

    /** Whether {@code now} and {@code before}, a tree's {@link TreeHelper#ownerDrawInputs}, differ only in where its cells start. */
    private static boolean onlyCellsStartMoved(long[] now, long[] before) {
        return before != null && now[0] != before[0] && java.util.Arrays.equals(
                java.util.Arrays.copyOfRange(now, 1, now.length), java.util.Arrays.copyOfRange(before, 1, before.length));
    }

    /** Names {@code c}'s owner-drawn rows once it has not been resized for {@link OwnerDrawRowsLeft#SETTLE_MS}. */
    private static void nameOwnerDrawnCellsOnceSettled(DartControl c, PaintState state) {
        if (state.cellsSettle == null) {
            state.cellsSettle = () -> {
                if (!c.getApi().isDisposed()) markOwnerDrawnCellsDamaged(c, false);
            };
        }
        c.display.timerExec(OwnerDrawRowsLeft.settleMs(c.display), state.cellsSettle);
    }

    /** {@link TableHelper#ownerDrawInputs} of a table, {@link TreeHelper#ownerDrawInputs} of a tree. */
    private static long[] ownerDrawInputs(DartControl c) {
        if (c instanceof DartTable) return TableHelper.ownerDrawInputs((DartTable) c);
        return TreeHelper.ownerDrawInputs((DartTree) c);
    }

    /**
     * Listener-provided StyledText styles are derived while painting, so only a repaint announces them;
     * after a resize, only one that shows other lines ({@link #markResized}).
     */
    private static void markListenerProvidedStyles(DartControl c, boolean resized) {
        if (!(c.getApi() instanceof org.eclipse.swt.custom.StyledText))
            return;
        if (!c.hooks(org.eclipse.swt.custom.ST.LineGetStyle)
                && !c.hooks(org.eclipse.swt.custom.ST.LineGetBackground)
                // A band of styles around the viewport changes on scroll even when the styles do not.
                && !stylesAreBanded(c))
            return;
        long[] band = stylesBand((org.eclipse.swt.custom.StyledText) c.getApi());
        PaintState state = paintState(c);
        if (resized && java.util.Arrays.equals(band, state.stylesBand))
            return;
        state.stylesBand = band;
        c.getValue().markDirty(org.eclipse.swt.custom.VStyledText.RENDERER);
        c.getValue().markDirty(org.eclipse.swt.custom.VStyledText.STYLES);
        // The names are names in that palette, so they are never left behind by it.
        c.getValue().markDirty(org.eclipse.swt.custom.VStyledText.STYLE_INDEX);
    }

    /**
     * What decides the lines a StyledText's styles are asked for: how tall its client area is, where
     * it is scrolled to, and, when it wraps, how wide it is, which decides where its lines break.
     */
    static long[] stylesBand(org.eclipse.swt.custom.StyledText text) {
        Rectangle area = text.getClientArea();
        return new long[] { area.height, text.getWordWrap() ? area.width : -1, text.getTopPixel() };
    }

    private static boolean stylesAreBanded(DartControl c) {
        return org.eclipse.swt.custom.StyledTextHelper.stylesAreBanded(
                (org.eclipse.swt.custom.StyledText) c.getApi());
    }

    public static void paint(DartControl c) {
        paintState(c).damageAll();
        schedulePaint(c);
    }

    /**
     * A {@code redraw(x, y, width, height, all)} whose rectangle the following Paint must carry.
     * Repeated invalidations before that Paint runs are unioned, the way SWT merges paint requests.
     */
    public static void paint(DartControl c, int x, int y, int width, int height) {
        if (width <= 0 || height <= 0) return;
        paintState(c).damage(new Rectangle(x, y, width, height));
        schedulePaint(c);
    }

    private static void schedulePaint(DartControl c) {
        if (c.drawCount > 0 || paintState(c).queued)
            return;
        paintState(c).queued = true;
        if (PaintPacing.holds(c))
            return;
        dispatchPaint(c);
    }

    /** A Paint held until the client showed the previous one: sends it, if one is still wanted. */
    static void dispatchHeldPaint(DartControl c) {
        if (paintState(c).queued)
            dispatchPaint(c);
    }

    /** A held Paint, run now on the control's own thread; whether it was still wanted and ran. */
    static boolean paintHeldNow(DartControl c) {
        if (!paintState(c).queued)
            return false;
        paintState(c).queued = false;
        // Drawing may have been turned off in between; setRedraw(true) delivers the Paint then.
        if (c.drawCount > 0)
            return false;
        firePaint(c);
        return true;
    }

    private static void dispatchPaint(DartControl c) {
        PaintPass.add(c);
    }

    /** A Paint {@link PaintPass} runs: sends it, if one is still wanted. */
    static void runDispatchedPaint(DartControl c) {
        if (!paintState(c).queued)
            return;
        paintState(c).queued = false;
        // Drawing may have been turned off in between; setRedraw(true) delivers the Paint then.
        if (c.drawCount > 0)
            return;
        firePaint(c);
    }



    private static void firePaint(DartControl c) {
        if (c.isDisposed()) return;
        Composite parent = c.getParent();
        while (parent != null) {
            if (parent.isDisposed())
                return;
            parent = parent.getParent();
        }
        Rectangle bounds = c.getBounds();
        // Native SWT never delivers a Paint event for an empty area. Some controls
        // (e.g. FormText) allocate a back-buffer Image of the paint size and would
        // throw ERROR_INVALID_ARGUMENT (ImageData with width/height <= 0) when asked
        // to paint a 0-sized region. This happens here because a Paint can be
        // dispatched re-entrantly while bounds are still 0 (e.g. event loop pumped
        // from DartImage.getImageData during serialization).
        if (bounds.width <= 0 || bounds.height <= 0)
            return;
        Rectangle clientArea = new Rectangle(0, 0, bounds.width, bounds.height);
        Rectangle damage = paintState(c).takeDamage(clientArea);
        if (damage == null)
            return;
        boolean scoped = !damage.equals(clientArea);
        // Mark that a paint is in progress. sendEvent(SWT.Paint) runs the paint handler
        // synchronously, and that handler (plus the GC dispose below) can pump the SWT event
        // loop via DartImage.getImageData. While inPaintDepth > 0, DartDisplay.runDeferredEvents
        // leaves queued input events untouched, so a click can't be dispatched re-entrantly
        // against widgets that are mid-teardown. Balanced in a finally; nested paints just
        // increment further and unwind cleanly.
        inPaintDepth++;
        PaintState state = paintState(c);
        boolean outerPainting = state.painting;
        state.painting = true;
        long traced = dev.equo.swt.Trace.started();
        try {
            // A FigureCanvas takes this Paint like any other control. draw2d answers it by painting
            // its whole figure tree straight into the event's GC (DeferredUpdateManager#paint), and
            // that is the only paint path guaranteed to run once the Flutter client is connected:
            // the LightweightSystem's own update loop can complete entirely before that, and its
            // output goes through an off-screen Image blit whose pixels the client is not yet there
            // to render. Skipping the Paint here left such a canvas showing whatever that early
            // blit deposited -- for a fresh buffer, an opaque black rectangle.
            sendPaint(c, damage, scoped);
        } finally {
            state.painting = outerPainting;
            inPaintDepth--;
            dev.equo.swt.Trace.paintEnded(c.getApi().getClass(), traced);
        }
        PaintPacing.painted(c);
    }

    private static void sendPaint(DartControl c, Rectangle damage, boolean scoped) {
        Event event = new Event();
        event.x = damage.x;
        event.y = damage.y;
        event.width = damage.width;
        event.height = damage.height;
        Rectangle outer = paintDamage;
        paintDamage = scoped ? damage : null;
        DartDisplay display = c.display != null ? (DartDisplay) c.display.getImpl() : null;
        Control outerPaintingControl = display != null ? display.paintingControl : null;
        if (display != null) display.paintingControl = c.getApi();
        try {
            event.gc = new GC(c.getApi());
            // SWT confines a paint handler to the damaged area by clipping the GC, and compositions
            // read that clip back to confine their own children to it.
            if (scoped) event.gc.setClipping(damage);
            c.sendEvent(SWT.Paint, event);
            event.gc.dispose();
            if (c.hooks(SWT.Paint)) {
                paintState(c).showsPaintedFrame = true;
            } else if (!scoped) {
                paintState(c).showsPaintedFrame = false;
            }
        } finally {
            paintDamage = outer;
            if (display != null) display.paintingControl = outerPaintingControl;
        }
    }

    /** The control whose Paint {@code device} is dispatching, or null outside one. */
    public static Control paintingControl(org.eclipse.swt.graphics.Device device) {
        return device instanceof Display ? ((DartDisplay) ((Display) device).getImpl()).paintingControl : null;
    }

    public static void setEnabled(DartControl c, boolean enabled) {
        // Compared against the state bit, which is what getEnabled() - and so the wire - reports.
        // The `enabled` field is a different thing and the two can disagree, in which case a gate
        // on the field says "unchanged" while the payload changes. That was harmless while every
        // update carried the whole widget and simply re-sent the right value; once an update
        // carries only what changed, it means the property stops being sent at all.
        boolean wasEnabled = (c.getApi().state & DartWidget.DISABLED) == 0;
        if (wasEnabled != enabled) {
            c.getValue().markDirty(VControl.ENABLED);
        }
        c.checkWidget();
        if (((c.getApi().state & DartWidget.DISABLED) == 0) == enabled)
            return;
        Control control = null;
        boolean fixFocus = false;
        if (!enabled && c.mayFixFocus()) {
            control = c.display.getFocusControl();
            fixFocus = c.isFocusAncestor(control);
        }
        if (enabled) {
            c.getApi().state &= ~DartWidget.DISABLED;
        } else {
            c.getApi().state |= DartWidget.DISABLED;
        }
        c.enabled = enabled;
        c.enableWidget(enabled);
        if (fixFocus)
            c.fixFocus(control);
    }

    /**
     * What a native press does before SWT.MouseDown reaches listeners: Shell.setActiveControl(control,
     * SWT.MouseDown) announces the activation, and a control that takes the focus on a click takes it
     * -- Shell.FocusOut and FocusIn -- so a MouseDown listener already finds the control focused.
     * Win32 and GTK agree on that order for every control; Flutter would otherwise report the focus
     * a microtask after the press, behind the MouseDown it caused.
     */
    public static void pressed(DartControl control, Event event) {
        if (control instanceof DartList)
            ListHelper.pressed((DartList) control, event);
        if (control.isDisposed())
            return;
        MenuHelper.forgetLoneAlt(control.getDisplay());
        DragDetectHelper.forgetAnswer(control.getDisplay());
        FlutterBridge bridge = control.getBridge();
        if (bridge != null) {
            bridge.forgetKeyboardTraversal();
            bridge.activateShellOnPress(control);
        }
        if (control.isDisposed())
            return;
        sendActivateToAncestors(control, SWT.MouseDown);
        if (control.isDisposed() || event == null)
            return;
        if (!takesFocusOnPress(control, event))
            return;
        if (control.isFocusControl()) {
            // Java can hold it already -- clicking into an editor activates its part first -- while the
            // client's keys are elsewhere: the press still puts them on it.
            control.getBridge().focusClient(control);
            return;
        }
        boolean focused = org.eclipse.swt.custom.CComboHelper.ownsFieldFocus(control.getApi())
                ? control.getApi().setFocus() : control.forceFocus();
        if (focused && !control.isDisposed())
            control.getBridge().focusClient(focusAfterPress(control));
    }

    /**
     * The control the press left focused: a FocusIn listener may have moved the focus on (a Table's
     * TableCursor takes it), and the client follows that one, or it focuses the pressed control again.
     * A CCombo holds the focus through its field, which the client draws as part of the CCombo.
     */
    private static DartControl focusAfterPress(DartControl pressed) {
        Control now = pressed.getDisplay().getFocusControl();
        if (now == null || now == pressed.getApi()
                || org.eclipse.swt.custom.CComboHelper.focusedThroughField(now, pressed.getApi()))
            return pressed;
        return (DartControl) now.getImpl();
    }

    /** A press from the client: what the native does before its MouseDown, the MouseDown, and what it completes after. */
    public static void mouseDown(DartControl control, Event e) {
        PointerCrossingHelper.pressed(control.display);
        pressed(control, e);
        if (control.isDisposed())
            return;
        control.sendEvent(SWT.MouseDown, e);
        if (!control.isDisposed())
            pressDelivered(control);
    }

    /**
     * What a native press does after SWT.MouseDown reaches listeners: a Spinner reports the Selection of the step
     * its button made as it went down.
     */
    public static void pressDelivered(DartControl control) {
        if (control instanceof DartSpinner)
            SpinnerHelper.pressDelivered((DartSpinner) control);
    }

    /** What a native release does after SWT.MouseUp reaches listeners: a List reports the click's Selection. */
    public static void released(DartControl control) {
        if (control instanceof DartList)
            ListHelper.released((DartList) control);
    }

    /**
     * Whether a press of {@code button} focuses the control natively; never with NO_FOCUS. The press's
     * position decides it only for a TabFolder, through the overload that takes the press.
     * <p>
     * Button 1 focuses the controls Win32 and GTK agree on, StyledText included, and an empty Canvas
     * or Composite while it hooks key events, and a Link that holds an anchor. Any other Canvas is
     * left to its own press handling. A TabFolder takes it only from a press on one of its tabs, not
     * on its strip, as on GTK: see {@link TabFolderHelper#pressFocuses}.
     * <p>
     * Button 3 focuses the item views, which Win32 and GTK both focus ahead of the press, and the
     * fields, which both focus too, though their natives report it after the MouseDown (Win32) or the
     * MenuDetect (GTK). A DateTime keeps no focus from it on Win32 and Cocoa, so it is left out, and
     * so is a READ_ONLY Combo, which no native focuses on a right press.
     */
    static boolean takesFocusOnPress(DartControl control, Event press) {
        return takesFocusOnPress(control, press.button) || TabFolderHelper.pressFocuses(control, press);
    }

    static boolean takesFocusOnPress(DartControl control, int button) {
        Control api = control.getApi();
        if (org.eclipse.swt.custom.CComboHelper.ownsFieldFocus(api))
            return button == 1 || button == 3;
        if ((api.getStyle() & SWT.NO_FOCUS) != 0)
            return false;
        boolean fieldOrItemView = api instanceof Combo || api instanceof Spinner || api instanceof Table
                || api instanceof Tree || api instanceof Text;
        if (button == 3)
            return fieldOrItemView && !(api instanceof Combo && (api.getStyle() & SWT.READ_ONLY) != 0);
        return button == 1 && (fieldOrItemView || api instanceof Button || api instanceof DateTime
                || api instanceof org.eclipse.swt.widgets.List || api instanceof Scale
                || api instanceof org.eclipse.swt.custom.StyledText
                || control instanceof DartLink && LinkHelper.focusedAnchor((DartLink) control) >= 0
                || isBareSurface(api) && ((DartComposite) control).hooksKeys());
    }

    /**
     * Whether the control is an empty Canvas or plain Composite, natively a bare surface rather than
     * one of the native controls, and not a shell; a TableCursor and a TreeCursor are such a Canvas
     * natively. Decided by the implementation, which an application subclass of the API class does
     * not change. SashForm, ScrolledComposite, ViewForm and CBanner are plain Composites natively
     * too, but stay out: declining the client's focus leaves it on the surface, and for them that
     * strands the keyboard.
     */
    static boolean isBareSurface(Control api) {
        if (!(api instanceof Composite) || api instanceof Decorations)
            return false;
        Class<?> impl = ((Composite) api).getImpl().getClass();
        boolean cursor = api instanceof org.eclipse.swt.custom.TableCursor
                || api instanceof org.eclipse.swt.custom.TreeCursor;
        if (!cursor && impl != DartCanvas.class && impl != DartComposite.class)
            return false;
        return ((Composite) api).getChildren().length == 0 && (api.getStyle() & SWT.EMBEDDED) == 0;
    }

    /**
     * Takes the focus and announces the activation that goes with it, so a control that focuses
     * itself programmatically still reaches an embedding workbench's active-part tracking — there is
     * no OS focus here to generate it. Deliberately does NOT send SWT.FocusIn: a control that
     * re-focuses one of its own children from its own FocusIn handler (CCombo does) would re-enter
     * that handler unbounded, since the bridge's focus holder is what breaks the cycle and the plain
     * FlutterBridge does not track one.
     */
    public static boolean takeFocus(DartControl control) {
        boolean result = control.getBridge().setFocus(control);
        if (control.isDisposed())
            return result;
        sendActivateToAncestors(control);
        return result;
    }

    /**
     * The client moved its focus to {@code control}. A focus a press moves is activated first, as a
     * native press activates the chain (Win32 WM_MOUSEACTIVATE) before the click moves the focus, so the
     * clicked control wins over the default control an activated part focuses from its setFocus(). A
     * focus a Tab moves announces its FocusOut and FocusIn first and the activation after them, as Win32
     * and GTK announce a keyboard focus change (Control.sendFocusEvent, then Shell.setActiveControl).
     */
    public static void clientFocusIn(DartControl control) {
        // Only a whole-tree control's client reports its focus, and its bridge is never null.
        FlutterBridge bridge = control.getBridge();
        // Read for every report: any focus the client reports ends the loan to a menu.
        boolean movedOn = bridge.returnsMenuLoanAfterFocusMoved(control);
        if (bridge.staleFocusReport(control))
            return;
        // A report sent before the client applied what Java did since names a control that cannot hold
        // the focus in SWT: one Java hid (the content of a part whose tab was deselected), one a modal
        // shell blocks, or one a closing menu gives the focus back to after it moved on (the menu's
        // item opened a shell). It activates nothing.
        // The caller dropped the report of a disposed control.
        if (movedOn || !control.getApi().isVisible() || !control.isActive()) {
            bridge.clientFocusedUnfocusable(control);
            return;
        }
        boolean announce = !bridge.hasFocus(control);
        boolean byKeyboard = bridge.takeKeyboardTraversal();
        if (announce && !byKeyboard)
            sendActivateToAncestors(control);
        // An Activate listener may dispose the control it activates, which then takes no focus.
        if (control.isDisposed())
            return;
        bridge.clientFocused(control);
        if (announce && byKeyboard)
            sendActivateToAncestors(org.eclipse.swt.custom.CComboHelper.focusTarget(control));
    }

    /**
     * Announce that the user activated [control], by sending SWT.Activate up its parent chain.
     *
     * There is no OS focus machinery behind this backend, so nothing generates the activation an
     * embedding workbench listens for. Eclipse's part renderer, for one, binds its activation
     * listener to the *client Composite* of a part rather than to the control the user actually
     * clicked, and only reacts when that widget carries the part's own model data — so the event
     * has to travel up from the focused control for the enclosing part to become the active one.
     * Without it a view keeps drawing and reporting selection while the workbench still considers
     * a different part active, and every action bound to it quietly does nothing.
     *
     * Ancestors that are not part containers simply have no listener and ignore the event.
     */
    public static void sendActivateToAncestors(DartControl control) {
        sendActivateToAncestors(control, SWT.None);
    }

    /**
     * Lays out the composites from {@code control}'s parent up to its shell once the current event is
     * over, so the size its new text gives it reaches their layouts. The steps are those of
     * {@code shell.layout(new Control[] { control })}: mark the chain bottom-up, then update it
     * top-down, so a composite already laid out by its parent's resize is not laid out again. One
     * step differs: native setText never calls a layout's {@code flushCache}, so a layout whose
     * {@code flushCache} cannot take a child's layout data (it casts the data to its own type) gets
     * its composite marked as changed instead, as {@code layout(true)} does without asking it to
     * flush that child.
     * <p>
     * Text set while this relayout runs schedules none: a layout that sets its children's text as it
     * lays them out (restoring a label, then shortening it to fit) would otherwise be laid out again
     * for that text, and schedule the next relayout, forever.
     * <p>
     * A control has at most one relayout pending, however often its text changes before it runs. The
     * chain stops at the first control whose preferred size is the one it had at its last relayout:
     * the composites above it would be laid out with the same sizes as before. A status line field
     * updated on every pointer move then lays out its own line, not the whole window.
     */
    public static void relayoutAfterTextChange(Control control) {
        DartDisplay display = (DartDisplay) control.getDisplay().getImpl();
        if (display.inTextRelayout)
            return;
        if (display.pendingTextRelayouts == null)
            display.pendingTextRelayouts = new java.util.HashSet<>();
        if (!display.pendingTextRelayouts.add(control))
            return;
        control.getDisplay().asyncExec(() -> {
            display.pendingTextRelayouts.remove(control);
            if (control.isDisposed() || !preferredSizeChanged(display, control))
                return;
            Shell shell = control.getShell();
            List<Composite> chain = new ArrayList<>();
            control.getImpl().markLayout(false, false);
            Control child = control;
            while (child != shell) {
                Composite composite = child.getParent();
                composite.getImpl().markLayout(layoutChanged(composite.getLayout(), child), false);
                chain.add(composite);
                if (composite != shell && !preferredSizeChanged(display, composite))
                    break;
                child = composite;
            }
            display.inTextRelayout = true;
            try {
                for (int i = chain.size() - 1; i >= 0; i--) {
                    chain.get(i).getImpl().updateLayout(false);
                }
            } finally {
                display.inTextRelayout = false;
            }
        });
    }

    /**
     * Whether {@code control}'s preferred size differs from the one recorded at its last text
     * relayout, recording the new one. Taken unconstrained and at the control's current width, so a
     * wrapping control that keeps its width but changes height counts as changed, and so does a
     * composite whose layout cannot size a child's foreign layout data (SWT 3.103's FillLayout casts
     * it to FillData).
     */
    private static boolean preferredSizeChanged(DartDisplay display, Control control) {
        int[] now;
        try {
            Point free = control.computeSize(SWT.DEFAULT, SWT.DEFAULT, false);
            int width = control.getSize().x;
            Point fitted = width > 0 ? control.computeSize(width, SWT.DEFAULT, false) : free;
            now = new int[] { free.x, free.y, fitted.x, fitted.y };
        } catch (ClassCastException foreignLayoutData) {
            return true;
        }
        if (display.textRelayoutSizes == null)
            display.textRelayoutSizes = new WeakHashMap<>();
        return !Arrays.equals(display.textRelayoutSizes.put(control, now), now);
    }

    private static boolean layoutChanged(Layout layout, Control child) {
        if (layout == null)
            return false;
        try {
            return !layout.flushCache(child);
        } catch (ClassCastException foreignLayoutData) {
            return true;
        }
    }

    /**
     * [detail] carries what caused the activation, the way Shell.setActiveControl(control, type)
     * stamps it natively. A listener is allowed to react only to a user click — Eclipse's stack
     * renderer activates a tab's part solely for SWT.MouseDown — so a click reported by the render
     * side has to say so, or it is indistinguishable from a programmatic focus change and ignored.
     */
    public static void sendActivateToAncestors(DartControl control, int detail) {
        if (control == null || control.getApi() == null || control.getApi().isDisposed())
            return;
        // A bridge whose focus changes reach the Shell's own setActiveControl announces the activation
        // there, once, the way SWT does; walking the chain here as well would announce it twice.
        FlutterBridge bridge = control.getBridge();
        if (bridge != null && bridge.activate(control, detail))
            return;
        Control now = control.getApi();
        Shell shell = now.getShell();
        if (shell == null || shell.isDisposed())
            return;
        // A Dart Shell already tracks its active control: Shell.setActiveControl, which focus changes
        // drive too. A second tracker here announced every focus change twice, once from each.
        if (control.getBridge().setActiveControl(control, detail))
            return;
        java.lang.ref.WeakReference<Control> held = lastActivated.put(shell, new java.lang.ref.WeakReference<>(now));
        Control previous = held == null ? null : held.get();
        // An open shell is the active control of itself until something inside it takes over -- what
        // Shell.setActiveControl(this) establishes natively when the shell activates. Treating an
        // untracked shell as inactive instead makes the first focus inside it announce the shell too.
        if (previous == null || previous.isDisposed())
            previous = shell;
        // Activation is a change, not a restatement: re-focusing the control that already holds focus
        // announces nothing, which is also what keeps two focus callbacks for one focus change from
        // announcing it twice.
        if (previous == now)
            return;
        sendDeactivateToFormerChain(previous, now, detail);
        for (Widget widget = now; widget != null; ) {
            if (widget.isDisposed())
                return;
            // Stop at the first ancestor the two chains share: an ancestor that was already active is
            // not activated again. Walking to the Shell regardless announces it on every focus change
            // inside it, which the native never does.
            if (isAncestorOfOrSame(widget, previous))
                return;
            // A Dart control can sit inside a natively-backed ancestor; that one already gets its
            // activation from the OS, so walk past it rather than assuming the whole chain is ours.
            if (widget.getImpl() instanceof DartWidget) { DartWidget impl = (DartWidget) widget.getImpl();
                Event event = new Event();
                event.detail = detail;
                impl.sendEvent(SWT.Activate, event);
            }
            if (widget instanceof Shell)
                return;
            widget = (widget instanceof Control) ? ((Control) widget).getParent() : null;
        }
    }

    /**
     * Send SWT.Deactivate to the chain that was active until now, up to the first ancestor the new
     * control shares with it. Natively that is the Shell's own enter/leave bookkeeping, driven by
     * an OS focus event this backend has no equivalent of, so the walk above only ever announces
     * the arrival -- nothing announces the departure, and every chain the user has focused stays
     * marked active. A CTabFolder is where that shows: it keeps painting itself as the focused
     * stack, so with several stacks open none of them is distinguishable from the active one.
     *
     * The previous control is tracked by the caller rather than read from Shell.lastActive because
     * the Shell may be a native one (the embedded backend has no Dart Shell at all), and because the
     * walk above, not setActiveControl, owns the Activate half.
     */
    private static void sendDeactivateToFormerChain(Control previous, Control now, int detail) {
        for (Widget widget = previous; widget != null; ) {
            if (widget.isDisposed() || isAncestorOfOrSame(widget, now))
                return;
            if (widget.getImpl() instanceof DartWidget) {
                DartWidget impl = (DartWidget) widget.getImpl();
                Event event = new Event();
                event.detail = detail;
                impl.sendEvent(SWT.Deactivate, event);
            }
            if (widget instanceof Shell)
                return;
            widget = (widget instanceof Control) ? ((Control) widget).getParent() : null;
        }
    }

    /**
     * Whether [candidate] is [control] or one of its ancestors.
     *
     * A Deactivate listener runs application code and is free to dispose the controls these walks
     * compare -- a cell editor commits and destroys itself on losing focus, while the chain it was
     * found in is still being walked. A disposed control therefore ends the chain instead of
     * raising: the chain it belonged to is gone, which is what a non-match already means to both
     * callers.
     */
    private static boolean isAncestorOfOrSame(Widget candidate, Control control) {
        for (Control c = control; c != null && !c.isDisposed(); c = c.getParent())
            if (c == candidate)
                return true;
        return false;
    }

    /**
     * Upstream's checkBackground: the first ancestor whose background mode is not INHERIT_NONE decides
     * whether {@code c} shows its parent's background (PARENT_BACKGROUND). Under INHERIT_DEFAULT every
     * control up to that ancestor must {@linkplain #takesThemeBackground take a themed background}.
     *
     * @return whether the bit changed: the background on the wire follows it
     */
    static boolean checkBackground(DartControl c) {
        Control self = c.getApi();
        Shell shell = c.getShell();
        if (self == shell)
            return false;
        int was = self.state & DartWidget.PARENT_BACKGROUND;
        self.state &= ~DartWidget.PARENT_BACKGROUND;
        if (inheritsParentBackground(self, c.parent, shell))
            self.state |= DartWidget.PARENT_BACKGROUND;
        return was != (self.state & DartWidget.PARENT_BACKGROUND);
    }

    /** Upstream's getBackground: the colour of findBackgroundControl(), else {@code c}'s own default. */
    static Color inheritedBackground(DartControl c) {
        Control control = c.findBackgroundControl();
        if (control == null)
            control = c.getApi();
        return ((DartControl) control.getImpl()).getBackgroundColor();
    }

    // The walk ends at the shell: getShell() is the first Shell up this same parent chain.
    private static boolean inheritsParentBackground(Control self, Composite composite, Shell shell) {
        while (true) {
            int mode = composite.getImpl()._backgroundMode();
            if (mode != SWT.INHERIT_NONE) {
                if (mode == SWT.INHERIT_DEFAULT) {
                    for (Control control = self; control != composite; control = control.getImpl()._parent()) {
                        if (!takesThemeBackground(control))
                            return false;
                    }
                }
                return true;
            }
            if (composite == shell)
                return false;
            composite = composite.getImpl()._parent();
        }
    }

    /**
     * Whether {@code control} shows an INHERIT_DEFAULT ancestor's background: Cocoa's THEME_BACKGROUND
     * set. Controls that draw a ground of their own (a push button, an editable or bordered text, a
     * table, a scrolled composite) keep it.
     */
    static boolean takesThemeBackground(Control control) {
        int style = control.style;
        if (control instanceof Button)
            return (style & SWT.PUSH) == 0;
        if (control instanceof Text)
            return (style & SWT.READ_ONLY) != 0 && (style & (SWT.BORDER | SWT.H_SCROLL | SWT.V_SCROLL)) == 0;
        if (control instanceof Label || control instanceof Link || control instanceof Scale || control instanceof Sash
                || control instanceof Group || control instanceof ToolBar)
            return true;
        if (control instanceof Combo || control instanceof DateTime || control instanceof Spinner
                || control instanceof TabFolder || control instanceof Table || control instanceof Tree)
            return false;
        if (control instanceof Composite)
            return (style & (SWT.H_SCROLL | SWT.V_SCROLL)) == 0;
        return false;
    }

    /**
     * The descendants that show {@code c}'s background. A descendant with a background or image of its
     * own, or that does not inherit, ends the walk down its branch: nothing under it shows {@code c}'s.
     */
    public static java.util.List<DartControl> backgroundInheritors(DartControl c) {
        java.util.List<DartControl> inheritors = new java.util.ArrayList<>();
        addBackgroundInheritors(c, inheritors);
        return inheritors;
    }

    private static void addBackgroundInheritors(DartControl c, java.util.List<DartControl> inheritors) {
        if (!(c instanceof DartComposite))
            return;
        for (Control child : ((DartComposite) c)._getChildren()) {
            if ((child.state & DartWidget.PARENT_BACKGROUND) == 0)
                continue;
            DartControl d = (DartControl) child.getImpl();
            if (d._background != null || d.backgroundImage != null)
                continue;
            inheritors.add(d);
            addBackgroundInheritors(d, inheritors);
        }
    }

    /**
     * After the application set {@code c}'s background: a colour of its own set on a shell, or on a
     * composite directly in one, is the application's ground, which a session that paints the
     * application's colours takes its variant from ({@code Config.followAppGround}). A theme-dependent
     * system colour is the theme's value, not the application's (JFace fills its dialog banners with
     * one), and is no ground. Called by the generated {@code Control.setBackground}.
     */
    public static void appGroundSet(DartControl c) {
        Color ground = c._background;
        Control control = c.getApi();
        if (ground == null || GraphicsUtils.systemColorId(ground) != 0 || !(control instanceof Composite)
                || !(control instanceof Shell || control.getParent() instanceof Shell))
            return;
        dev.equo.swt.Config.followAppGround(control.getDisplay(), ground.getRGB());
    }

    /**
     * Sorts {@code items} in descending order, as {@code Control.sort} must for
     * {@code List.remove(int[])} and {@code Table.remove(int[])}: Arrays.sort and an in-place reverse,
     * O(n log n) where upstream's shell sort was O(n^2) (eclipse-platform/eclipse.platform.swt#3640).
     */
    public static void sortDescending(int[] items) {
        Arrays.sort(items);
        for (int i = 0, j = items.length - 1; i < j; i++, j--) {
            int swap = items[i];
            items[i] = items[j];
            items[j] = swap;
        }
    }
}
