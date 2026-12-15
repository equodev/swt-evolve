package org.eclipse.swt.widgets;

import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.ShellWindow;
import dev.equo.swt.comm.CommService;
import dev.equo.swt.harness.NoopBridge;
import dev.equo.swt.harness.RecordingComm;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.graphics.Rectangle;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * The states the desktop Display's window is asked for when its main shell changes state, and the
 * launcher's splash window hidden or shown with the shell that wraps it, as natively: a workbench
 * hides that shell before it prompts for a workspace.
 */
class DeskWindowStateTest {

    private Display display;
    /** The desktop bridge switches the JVM to desktop mode; the tests that run after this one must not inherit it. */
    private final String savedMode = ConfigFlags.mode();

    @AfterEach
    void tearDown() {
        if (display != null && !display.isDisposed()) display.dispose();
        FlutterBridge.set(null);
        if (savedMode == null) System.clearProperty(ConfigFlags.MODE_PROPERTY);
        else ConfigFlags.setMode(savedMode);
    }

    @Test
    void unMinimizingTheMainShellGivesTheWindowBackTheStateTheShellStillHas() {
        TestDeskBridge desk = install();
        Shell shell = new Shell(display);

        shell.setFullScreen(true);
        shell.setMinimized(true);
        shell.setMinimized(false);
        shell.setFullScreen(false);
        shell.setMaximized(true);
        shell.setMinimized(true);
        shell.setMinimized(false);

        assertThat(desk.fullScreen).containsExactly(true, false);
        assertThat(desk.states).containsExactly(
                ShellWindow.STATE_MINIMIZED, ShellWindow.STATE_FULLSCREEN,
                ShellWindow.STATE_MAXIMIZED, ShellWindow.STATE_MINIMIZED, ShellWindow.STATE_MAXIMIZED);
    }

    @Test
    void aMainShellMaximizedWhileTheWindowWasHiddenIsMaximizedOnceTheWindowShows() {
        TestDeskBridge desk = install();
        Shell shell = openThenHide();

        shell.setMaximized(true);
        shell.setVisible(true);
        drain();

        assertThat(eventsSinceShown(desk)).contains("state " + ShellWindow.STATE_MAXIMIZED);
    }

    @Test
    void aMainShellFullScreenWhileTheWindowWasHiddenIsFullScreenOnceTheWindowShows() {
        TestDeskBridge desk = install();
        Shell shell = openThenHide();

        shell.setFullScreen(true);
        shell.setVisible(true);
        drain();

        assertThat(eventsSinceShown(desk)).contains("state " + ShellWindow.STATE_FULLSCREEN);
    }

    @Test
    void aMainShellInItsNormalStateIsNotGivenAStateWhenTheWindowShows() {
        TestDeskBridge desk = install();
        Shell shell = openThenHide();

        shell.setVisible(true);
        drain();

        assertThat(eventsSinceShown(desk)).noneMatch(e -> e.startsWith("state "));
    }

    @Test
    void aWorkbenchRestoredMaximizedAfterADialogWasLentTheWindowIsMaximizedOnceTheWindowShows() {
        TestDeskBridge desk = install();
        Shell workbench = workbenchAfterALentDialog(desk);

        workbench.setMaximized(true);
        workbench.open();
        drain();

        assertThat(eventsSinceShown(desk)).contains("state " + ShellWindow.STATE_MAXIMIZED);
    }

    @Test
    void aWorkbenchRestoredAtItsOwnSizeAfterADialogWasLentTheWindowTakesTheWorkbenchsSize() {
        TestDeskBridge desk = install();
        Shell workbench = workbenchAfterALentDialog(desk);

        workbench.open();
        drain();

        assertThat(desk.events).containsSubsequence("bounds 1024x768", "shown");
        assertThat(desk.events.subList(desk.events.lastIndexOf("bounds 1024x768") + 1, desk.events.size()))
                .noneMatch(e -> e.startsWith("bounds "));
    }

    @Test
    void hidingTheSplashShellBeforeAWorkspacePromptHidesTheSplashWindowBeforeThePromptShows() {
        TestDeskBridge desk = install();
        Shell splash = splash();

        splash.setVisible(false);
        Shell prompt = new Shell(display, SWT.DIALOG_TRIM | SWT.APPLICATION_MODAL);
        prompt.setBounds(500, 300, 600, 400);
        prompt.open();
        drain();

        assertThat(desk.events).containsSubsequence("splash hidden", "shown");
    }

    @Test
    void showingTheSplashShellAgainShowsTheSplashWindowAgain() {
        TestDeskBridge desk = install();
        Shell splash = splash();
        splash.setVisible(false);
        drain();

        splash.setVisible(true);
        drain();

        assertThat(desk.events).containsSubsequence("splash hidden", "splash shown");
    }

    @Test
    void aSplashShellLeftShownNeverTouchesTheSplashWindow() {
        TestDeskBridge desk = install();
        splash();

        Shell workbench = new Shell(display, SWT.SHELL_TRIM);
        workbench.setBounds(100, 100, 1024, 768);
        workbench.open();
        drain();

        assertThat(desk.events).noneMatch(e -> e.startsWith("splash "));
    }

    @Test
    void disposingTheSplashShellLeavesTheSplashWindowToTheLauncher() {
        TestDeskBridge desk = install();
        Shell splash = splash();

        splash.dispose();
        Shell workbench = new Shell(display, SWT.SHELL_TRIM);
        workbench.setBounds(100, 100, 1024, 768);
        workbench.open();
        drain();

        assertThat(desk.events).noneMatch(e -> e.startsWith("splash "));
    }

    private void drain() {
        while (display.readAndDispatch()) {
            /* drain */
        }
    }

    /** A shell around the launcher's splash window, which that window draws. */
    private Shell splash() {
        Shell splash = new Shell(display, SWT.NO_TRIM);
        splash.state |= DartWidget.FOREIGN_HANDLE;
        splash.setBounds(500, 300, 600, 400);
        splash.open();
        drain();
        return splash;
    }

    /** A main shell shown in the Display's window and then hidden, which hides the window. */
    private Shell openThenHide() {
        Shell shell = new Shell(display, SWT.SHELL_TRIM);
        shell.setBounds(100, 100, 1024, 768);
        shell.open();
        drain();
        shell.setVisible(false);
        drain();
        return shell;
    }

    /**
     * The startup of a workbench: a launcher splash in a window of its own, and a dialog over the
     * still hidden workbench lent the Display's window and then closed. The splash alone hides it.
     */
    private Shell workbenchAfterALentDialog(TestDeskBridge desk) {
        Shell splash = new Shell(display, SWT.NO_TRIM);
        splash.state |= DartWidget.FOREIGN_HANDLE;
        splash.setBounds(660, 400, 600, 400);
        splash.open();
        Shell workbench = new Shell(display, SWT.SHELL_TRIM);
        workbench.setBounds(100, 100, 1024, 768);
        Shell dialog = new Shell(workbench, SWT.DIALOG_TRIM | SWT.APPLICATION_MODAL);
        dialog.setBounds(530, 552, 600, 200);
        dialog.open();
        drain();
        assertThat(desk.events).as("the dialog is lent the window").contains("bounds 600x200");
        dialog.dispose();
        drain();
        assertThat(desk.events).as("the splash alone hides the window").endsWith("hidden");
        return workbench;
    }

    private static java.util.List<String> eventsSinceShown(TestDeskBridge desk) {
        assertThat(desk.events).as("the window is hidden and shown again").containsSubsequence("hidden", "shown");
        return desk.events.subList(desk.events.lastIndexOf("shown"), desk.events.size());
    }

    private TestDeskBridge install() {
        FlutterBridge.set(new NoopBridge());
        display = new Display();
        FlutterBridge.set(null);
        DartDisplay dd = (DartDisplay) display.getImpl();
        TestDeskBridge bridge = new TestDeskBridge(dd);
        dd.setBridge(bridge);
        bridge.start(dd);
        return bridge;
    }

    /** The desktop bridge with its window stood in by a record of what it was asked. */
    private static final class TestDeskBridge extends DeskDisplayBridge {
        final RecordingComm comm = new RecordingComm();
        final List<Integer> states = new ArrayList<>();
        final List<Boolean> fullScreen = new ArrayList<>();
        /** What the window was asked, in order: its state, its size, and being shown or hidden. */
        final List<String> events = new ArrayList<>();

        TestDeskBridge(DartDisplay display) {
            super(display);
        }

        @Override
        protected CommService comm() {
            return comm;
        }

        @Override
        protected Point shellWindowOrigin(long context) {
            return null;
        }

        @Override
        protected void wakeNativeWindow() {
        }

        @Override
        protected void start(DartDisplay display) {
            registerDisplayClientReady(display);
        }

        @Override
        protected boolean hasWindowSurface() {
            return true;
        }

        @Override
        protected int pumpWindow() {
            return 0;
        }

        @Override
        protected void disposeNativeWindow() {
        }

        @Override
        protected void setShellWindowState(long context, int state) {
            states.add(state);
            events.add("state " + state);
        }

        @Override
        protected void setShellWindowVisible(long context, boolean visible) {
            events.add(visible ? "shown" : "hidden");
        }

        @Override
        protected void showLauncherSplash(boolean shown) {
            events.add(shown ? "splash shown" : "splash hidden");
        }

        @Override
        protected void setShellWindowTitle(long context, String title) {
        }

        @Override
        protected void forwardWindowFullScreen(boolean fullScreen) {
            this.fullScreen.add(fullScreen);
        }

        @Override
        protected void forwardWindowBounds(Rectangle bounds) {
            events.add("bounds " + bounds.width + "x" + bounds.height);
        }

        @Override
        public void setWindowTitle(DartControl control, String title) {
        }
    }
}
