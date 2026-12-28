package org.eclipse.swt.widgets;

import org.eclipse.swt.SWT;

/** How a {@link Shell} hands the activation on, kept out of the generated implementation. */
final class ShellActivation {

    private ShellActivation() {
    }

    /**
     * The control whose shell {@link Display#getActiveShell()} reports. While a FocusOut is sent the
     * Display names the control losing the focus as the focus control, but the activation has moved
     * with the focus already: natively the active shell is the key window, which a press into another
     * shell changes before the focus leaves the old one.
     */
    static Control activeShellFocus(DartDisplay display) {
        if (display.focusEvent == org.eclipse.swt.SWT.FocusOut && display.displayBridge != null) {
            Control next = display.displayBridge.getFocused();
            if (next != null)
                return next;
        }
        return display.getFocusControl();
    }

    /**
     * Whether a shell gives the focus back to the control it saved: natively that goes through setFocus,
     * which refuses a hidden, disabled or NO_FOCUS control.
     */
    static boolean canRestoreFocusTo(Control saved) {
        return saved != null && !saved.isDisposed() && saved.isVisible() && saved.isEnabled()
                && (saved.getStyle() & SWT.NO_FOCUS) == 0;
    }

    /** A shell taking the activation deactivates the visible one it takes it from. */
    static void deactivatePrevious(Shell previous, Shell next) {
        if (previous != null && previous != next && !previous.isDisposed() && previous.isVisible())
            deactivate((DartShell) previous.getImpl());
    }

    /**
     * Announces the shell's Deactivate, then its active control's, as Win32 and GTK do; the client
     * reports it afterwards, and that report is not announced again.
     */
    static void deactivate(DartShell shell) {
        DisplayBridge bridge = shell.getBridge() instanceof DisplayBridge ? (DisplayBridge) shell.getBridge() : null;
        Shell outer = bridge != null ? bridge.markDeactivating(shell.getApi()) : null;
        try {
            shell._suppressNextFlutterDeactivate = true;
            shell.sendEvent(SWT.Deactivate);
            if (!shell.isDisposed())
                shell.setActiveControl(null);
        } finally {
            if (bridge != null)
                bridge.markDeactivating(outer);
        }
    }

    /**
     * The active shell, once hidden, is deactivated and hands the activation back to the shell
     * active before it, after its Hide, as GTK does. Every platform and the web do the same.
     */
    static void handBackAfterHide(DartShell shell) {
        Shell api = shell.getApi();
        if (api.isDisposed() || (api.state & DartWidget.HIDDEN) == 0)
            return;
        DisplayBridge bridge = shell.getBridge() instanceof DisplayBridge ? (DisplayBridge) shell.getBridge() : null;
        // Hidden by its own Deactivate listener, as a popup closes itself: the shell taking the
        // activation from it is already being activated.
        if (bridge != null && bridge.deactivating() == api)
            return;
        Control focus = api.getDisplay().getFocusControl();
        boolean holdsFocus = focus != null && !focus.isDisposed() && focus.getShell() == api;
        if (!holdsFocus && (bridge == null || !bridge.isActiveShell(api)))
            return;
        Shell returnTo = bridge != null ? bridge.shellToReturnTo(api) : null;
        Composite parent = api.getParent();
        if (returnTo == null && parent instanceof Shell && parent.isVisible() && (parent.state & DartWidget.DISPOSE_SENT) == 0)
            returnTo = (Shell) parent;
        deactivate(shell);
        if (api.isDisposed() || returnTo == null || returnTo.isDisposed() || !returnTo.isVisible())
            return;
        handBack((DartShell) returnTo.getImpl());
    }

    /**
     * The client reports that {@code shell} became active. As native windowDidBecomeKey / WM_ACTIVATE,
     * Activate is sent before the saved focus is restored. An activation this side already reported
     * (Shell.open() reports its own) is the client's echo of it, which can come as late as the first
     * click on the window: it fires nothing.
     *
     * <p>A shell a modal shell blocks is never activated: natively Cocoa's becomeKeyWindow makes the
     * modal shell key instead, Win32 disables the blocked window and GTK's window group refuses it.
     * The client can report one late, after the click that opened the modal shell, and the modal shell
     * then keeps the activation and its focus. An activation of the shell that holds the focus already
     * moves nothing and goes on as any other.
     */
    static void onClientActivate(DartShell shell, Event e) {
        shell._suppressNextFlutterDeactivate = false;
        Shell modal = blockingModal(shell);
        if (modal != null) {
            DartDisplay display = (DartDisplay) shell.getDisplay().getImpl();
            if (display.awaitedActivation == shell.getApi())
                display.awaitedActivation = null;
            activateInstead((DartShell) modal.getImpl());
            return;
        }
        activate(shell, e);
    }

    private static Shell blockingModal(DartShell shell) {
        Shell modal = shell.getModalShell();
        if (modal == null || modal.isDisposed() || !modal.isVisible())
            return null;
        Control focus = shell.getDisplay().getFocusControl();
        if (focus != null && !focus.isDisposed() && focus.getShell() == shell.getApi())
            return null;
        return modal;
    }

    private static void activate(DartShell shell, Event e) {
        if (shell.getBridge() instanceof DisplayBridge)
            ((DisplayBridge) shell.getBridge()).noteClientActivated(shell);
        DartDisplay display = (DartDisplay) shell.getDisplay().getImpl();
        boolean awaited = display.awaitedActivation == shell.getApi();
        display.awaitedActivation = null;
        if (awaited) {
            shell._takeFocusHolder(false);
            return;
        }
        shell.sendEvent(SWT.Activate, e);
        if (!shell.isDisposed())
            shell._takeFocusHolder(false);
    }

    /**
     * The modal shell takes the activation the client reported for a shell it blocks. Still active on
     * the client, or its own activation still to be reported, it keeps it and only the client's keyboard
     * goes back to its focus control; deactivated, it is activated as if the client had reported it.
     */
    private static void activateInstead(DartShell modal) {
        DisplayBridge bridge = modal.getBridge() instanceof DisplayBridge ? (DisplayBridge) modal.getBridge() : null;
        DartDisplay display = (DartDisplay) modal.getDisplay().getImpl();
        if (display.awaitedActivation == modal.getApi() || (bridge != null && bridge.isClientActivated(modal)))
            modal.getApi().setActive();
        else
            activate(modal, null);
        if (modal.isDisposed() || bridge == null)
            return;
        Control focus = modal.getDisplay().getFocusControl();
        if (focus != null && !focus.isDisposed() && focus.getShell() == modal.getApi() && focus.getImpl() instanceof DartControl)
            bridge.focusClient((DartControl) focus.getImpl());
    }

    /**
     * Gives the activation back to {@code to} once the active shell is gone: its Activate, then its
     * focus, as Win32 and GTK announce them. The client reports the same activation afterwards.
     */
    static void handBack(DartShell to) {
        to._awaitClientActivate();
        to.sendEvent(SWT.Activate);
        if (!to.isDisposed())
            to._takeFocusHolder(true);
    }
}
