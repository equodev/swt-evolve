package org.eclipse.swt.widgets;

import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.size.MenuSizes;
import org.eclipse.e4.ui.workbench.renderers.swt.TrimmedPartLayout;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Rectangle;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.clearInvocations;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * With the CSD placement that puts the window controls in the main toolbar, the workbench window
 * that hides its toolbar draws them in a strip of its own above its client area, even with its menu
 * in the OS menu bar: otherwise the window is left with no way to close, minimize or drag it.
 */
@Tag("native-unit")
class ShellWindowControlsStripNativeTest {

    private static final Rectangle SHELL_BOUNDS = new Rectangle(0, 0, 800, 600);
    private static final int OWN_MENU_STRIP = VDecorations.OWN_MENU_STRIP;

    private ConfigFlags savedFlags;
    private Shell shell;
    private DartShell dartShell;
    private VShell shellValue;
    private Composite toolbar;

    @BeforeEach
    void setUp() {
        savedFlags = Config.getConfigFlags();
        ConfigFlags flags = savedFlags.copy();
        flags.csd_placement = "toolbar";
        // The menu is in the OS menu bar, so no menu ever asks for the strip.
        flags.system_menu_bar = true;
        Config.setConfigFlags(flags);

        FlutterBridge.set(new dev.equo.swt.harness.RecordingBridge());
        shell = DartMocks.dartShell();
        dartShell = (DartShell) shell.getImpl();
        shellValue = mock(VShell.class);
        when(shellValue.wireKeys()).thenReturn(new int[] { OWN_MENU_STRIP });
        when(shellValue.wireName(OWN_MENU_STRIP)).thenReturn("ownMenuStrip");
        when(dartShell.getValue()).thenReturn(shellValue);
        when(dartShell.getApi()).thenReturn(shell);
        when(dartShell.getBounds()).thenReturn(SHELL_BOUNDS);
        TrimmedPartLayout trim = new TrimmedPartLayout();
        when(shell.getLayout()).thenReturn(trim);
        toolbar = trim.getTrimComposite(shell, SWT.TOP);
        when(shell.getChildren()).thenReturn(new Control[] { toolbar });
        clearInvocations(shellValue, dartShell);
    }

    @AfterEach
    void tearDown() {
        FlutterBridge.set(null);
        Config.setConfigFlags(savedFlags);
    }

    @Test
    void a_shown_main_toolbar_holds_the_controls_so_the_client_area_is_whole() {
        assertThat(Sizes.getClientArea(dartShell)).isEqualTo(new Rectangle(0, 0, 800, 600));
    }

    @Test
    void hiding_the_main_toolbar_gives_the_window_a_strip_for_its_controls() {
        toolbar.setVisible(false);

        assertThat(Sizes.getClientArea(dartShell)).isEqualTo(new Rectangle(0, 0, 800, 600 - MenuSizes.MENU_BAR_HEIGHT));
        verify(shellValue).markDirty(OWN_MENU_STRIP);
        verify(dartShell).sendEvent(SWT.Resize);
    }

    @Test
    void showing_it_again_takes_the_controls_back() {
        toolbar.setVisible(false);
        clearInvocations(shellValue, dartShell);

        toolbar.setVisible(true);

        assertThat(Sizes.getClientArea(dartShell)).isEqualTo(new Rectangle(0, 0, 800, 600));
        verify(dartShell).sendEvent(SWT.Resize);
    }

    @Test
    void the_workbench_moving_its_toolbar_away_and_back_takes_the_strip_back() {
        Shell limbo = DartMocks.dartShell();
        when(limbo.getChildren()).thenReturn(new Control[0]);
        when(shell.getChildren()).thenAnswer(
                call -> toolbar.getParent() == shell ? new Control[] { toolbar } : new Control[0]);

        toolbar.setParent(limbo);
        assertThat(Sizes.getClientArea(dartShell)).isEqualTo(new Rectangle(0, 0, 800, 600 - MenuSizes.MENU_BAR_HEIGHT));
        clearInvocations(shellValue, dartShell);

        toolbar.setParent(shell);

        assertThat(Sizes.getClientArea(dartShell)).isEqualTo(new Rectangle(0, 0, 800, 600));
        verify(shellValue).markDirty(OWN_MENU_STRIP);
        verify(dartShell).sendEvent(SWT.Resize);
    }

    @Test
    void a_window_in_full_screen_shows_no_controls_so_a_hidden_toolbar_leaves_no_strip() {
        when(shell.getFullScreen()).thenReturn(true);

        toolbar.setVisible(false);

        assertThat(Sizes.getClientArea(dartShell)).isEqualTo(new Rectangle(0, 0, 800, 600));
    }

    @Test
    void leaving_full_screen_with_the_toolbar_hidden_brings_the_strip_back() {
        when(shell.getFullScreen()).thenReturn(true);
        toolbar.setVisible(false);
        clearInvocations(shellValue, dartShell);

        when(shell.getFullScreen()).thenReturn(false);
        Sizes.fullScreenChanged(shell);

        assertThat(Sizes.getClientArea(dartShell)).isEqualTo(new Rectangle(0, 0, 800, 600 - MenuSizes.MENU_BAR_HEIGHT));
        verify(shellValue).markDirty(OWN_MENU_STRIP);
        verify(dartShell).sendEvent(SWT.Resize);
    }

    @Test
    void entering_full_screen_with_the_toolbar_hidden_takes_the_strip_away() {
        toolbar.setVisible(false);
        clearInvocations(shellValue, dartShell);

        when(shell.getFullScreen()).thenReturn(true);
        Sizes.fullScreenChanged(shell);

        assertThat(Sizes.getClientArea(dartShell)).isEqualTo(new Rectangle(0, 0, 800, 600));
        verify(dartShell).sendEvent(SWT.Resize);
    }

    @Test
    void a_workbench_window_drawn_inside_another_ones_window_has_no_controls_to_hold() {
        Shell inner = DartMocks.dartShell(shell.getDisplay());
        DartShell innerImpl = (DartShell) inner.getImpl();
        when(innerImpl.getApi()).thenReturn(inner);
        when(innerImpl.getBounds()).thenReturn(SHELL_BOUNDS);
        VShell innerValue = mock(VShell.class);
        when(innerValue.wireKeys()).thenReturn(new int[] { OWN_MENU_STRIP });
        when(innerImpl.getValue()).thenReturn(innerValue);
        TrimmedPartLayout trim = new TrimmedPartLayout();
        when(inner.getLayout()).thenReturn(trim);
        Composite innerToolbar = trim.getTrimComposite(inner, SWT.TOP);
        when(inner.getChildren()).thenReturn(new Control[] { innerToolbar });
        DisplayBridge bridge = mock(DisplayBridge.class);
        when(bridge.rootsAWindow(shell)).thenReturn(true);
        when(innerImpl.getBridge()).thenReturn(bridge);
        when(((DartDisplay) shell.getDisplay().getImpl()).getShells()).thenReturn(new Shell[] { shell, inner });

        innerToolbar.setVisible(false);

        assertThat(Sizes.getClientArea(innerImpl)).isEqualTo(new Rectangle(0, 0, 800, 600));
        assertThat(Sizes.drawsWindowControls(inner)).isFalse();
    }

    @Test
    void a_shell_in_a_window_of_its_own_has_its_controls() {
        DisplayBridge bridge = mock(DisplayBridge.class);
        when(bridge.rootsAWindow(shell)).thenReturn(true);
        when(dartShell.getBridge()).thenReturn(bridge);
        when(shell.getLayout()).thenReturn(null);

        assertThat(Sizes.drawsWindowControls(shell)).isTrue();
    }

    @Test
    void a_titled_child_shell_in_a_window_of_its_own_holds_its_controls_in_a_strip() {
        Shell detached = childShellInItsOwnWindow(SWT.TITLE | SWT.CLOSE | SWT.MAX | SWT.RESIZE);
        DartShell detachedImpl = (DartShell) detached.getImpl();

        assertThat(Sizes.drawsWindowControls(detached)).isTrue();
        assertThat(Sizes.getClientArea(detachedImpl))
                .isEqualTo(new Rectangle(0, 0, 800, 600 - MenuSizes.MENU_BAR_HEIGHT));
    }

    @Test
    void an_untitled_child_shell_in_a_window_of_its_own_has_no_controls() {
        Shell detached = childShellInItsOwnWindow(SWT.BORDER);

        assertThat(Sizes.drawsWindowControls(detached)).isFalse();
        assertThat(Sizes.getClientArea((DartShell) detached.getImpl())).isEqualTo(new Rectangle(0, 0, 800, 600));
    }

    private Shell childShellInItsOwnWindow(int style) {
        Shell child = DartMocks.dartShell(shell.getDisplay());
        DartShell childImpl = (DartShell) child.getImpl();
        when(childImpl.getApi()).thenReturn(child);
        when(childImpl.getBounds()).thenReturn(SHELL_BOUNDS);
        VShell childValue = mock(VShell.class);
        when(childValue.wireKeys()).thenReturn(new int[] { OWN_MENU_STRIP });
        when(childImpl.getValue()).thenReturn(childValue);
        when(child.getParent()).thenReturn(shell);
        when(child.getStyle()).thenReturn(style);
        when(child.getLayout()).thenReturn(new TrimmedPartLayout());
        when(child.getChildren()).thenReturn(new Control[0]);
        DisplayBridge bridge = mock(DisplayBridge.class);
        when(bridge.rootsAWindow(child)).thenReturn(true);
        when(childImpl.getBridge()).thenReturn(bridge);
        return child;
    }

    @Test
    void the_title_strip_placement_draws_the_controls_itself_so_the_shell_takes_no_strip() {
        Config.getConfigFlags().csd_placement = "overlay";

        toolbar.setVisible(false);

        assertThat(Sizes.getClientArea(dartShell)).isEqualTo(new Rectangle(0, 0, 800, 600));
    }

    @Test
    void a_dialog_has_no_window_controls_to_hold() {
        Shell dialog = DartMocks.dartShell();
        DartShell dialogImpl = (DartShell) dialog.getImpl();
        when(dialogImpl.getApi()).thenReturn(dialog);
        when(dialogImpl.getBounds()).thenReturn(SHELL_BOUNDS);
        when(dialog.getParent()).thenReturn(shell);
        when(dialog.getLayout()).thenReturn(new TrimmedPartLayout());
        when(dialog.getChildren()).thenReturn(new Control[0]);

        assertThat(Sizes.getClientArea(dialogImpl)).isEqualTo(new Rectangle(0, 0, 800, 600));
    }
}
