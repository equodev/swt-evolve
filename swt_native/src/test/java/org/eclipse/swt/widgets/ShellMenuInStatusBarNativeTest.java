package org.eclipse.swt.widgets;

import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import dev.equo.swt.size.MenuSizes;
import org.eclipse.e4.ui.workbench.renderers.swt.TrimBarLayout;
import org.eclipse.e4.ui.workbench.renderers.swt.TrimmedPartLayout;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Rectangle;
import org.eclipse.swt.layout.FillLayout;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assumptions.assumeTrue;
import static org.mockito.Mockito.clearInvocations;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * On the web, a Shell with a menu bar, no visible main toolbar and a status bar with something on
 * it opens its menus from a button on that status bar, so it draws no strip of its own and its
 * client area keeps the whole height. A Shell with no such status bar, the desktop mode, and an
 * application that turns the flag off keep the strip.
 */
@Tag("native-unit")
class ShellMenuInStatusBarNativeTest {

    private static final Rectangle SHELL_BOUNDS = new Rectangle(0, 0, 800, 600);
    private static final Rectangle WHOLE = new Rectangle(0, 0, 800, 600);
    private static final int STRIP = MenuSizes.MENU_BAR_HEIGHT;
    private static final int OWN_MENU_STRIP = VDecorations.OWN_MENU_STRIP;
    /** Looked up as {@code Sizes} does: the Decorations of older SWT versions have no such property. */
    private static final int MENU_BUTTON_ON_BAR =
            java.util.Arrays.asList(dev.equo.swt.WireTable.PROPERTIES).indexOf("Decorations.menuInStatusBar");
    private static final String MENU_IN_STATUS_BAR = "swt.evolve.menu_in_status_bar";
    private static final String SYSTEM_MENU_BAR = "dev.equo.swt.systemMenuBar";

    private Shell shell;
    private DartShell dartShell;
    private VShell shellValue;
    private TrimmedPartLayout trim;
    private ConfigFlags savedFlags;
    private String savedMode;

    @BeforeEach
    void setUp() {
        assumeTrue(MENU_BUTTON_ON_BAR >= 0, "this SWT version's Decorations has no menuInStatusBar");
        savedFlags = Config.getConfigFlags();
        savedMode = ConfigFlags.mode();
        System.clearProperty(ConfigFlags.MODE_PROPERTY);
        FlutterBridge.set(new dev.equo.swt.harness.RecordingBridge());
        shell = DartMocks.dartShell();
        dartShell = (DartShell) shell.getImpl();
        shellValue = mock(VShell.class);
        when(shellValue.wireKeys()).thenReturn(new int[] { OWN_MENU_STRIP, MENU_BUTTON_ON_BAR });
        when(shellValue.wireName(OWN_MENU_STRIP)).thenReturn("ownMenuStrip");
        when(shellValue.wireName(MENU_BUTTON_ON_BAR)).thenReturn("menuInStatusBar");
        when(dartShell.getValue()).thenReturn(shellValue);
        when(dartShell.getApi()).thenReturn(shell);
        when(dartShell.getBounds()).thenReturn(SHELL_BOUNDS);
        when(shell.getChildren()).thenReturn(new Control[0]);
        Menu menuBar = mock(Menu.class);
        when(menuBar.getItemCount()).thenReturn(2);
        when(shell.getMenuBar()).thenReturn(menuBar);
        trim = new TrimmedPartLayout();
        when(shell.getLayout()).thenReturn(trim);
    }

    @AfterEach
    void tearDown() {
        FlutterBridge.set(null);
        System.clearProperty(MENU_IN_STATUS_BAR);
        System.clearProperty(SYSTEM_MENU_BAR);
        if (savedMode == null) System.clearProperty(ConfigFlags.MODE_PROPERTY);
        else ConfigFlags.setMode(savedMode);
        Config.setConfigFlags(savedFlags);
    }

    private Composite top;

    /**
     * The Shell's bottom trim, as e4 builds it, holding one contribution unless {@code empty}. e4
     * builds the top trim first, which an application with no main toolbar leaves hidden.
     */
    private Composite statusBar(boolean empty) {
        top = trim.getTrimComposite(shell, SWT.TOP);
        assertThat(top.getImpl()).isInstanceOf(DartMainToolbar.class);
        Composite bottom = trim.getTrimComposite(shell, SWT.BOTTOM);
        assertThat(bottom.getImpl()).isInstanceOf(DartStatusBar.class);
        if (!empty) new Composite(bottom, SWT.NONE);
        when(shell.getChildren()).thenReturn(new Control[] {top, bottom});
        top.setVisible(false);
        clearInvocations(shellValue, dartShell);
        return bottom;
    }

    private Composite statusBar() {
        return statusBar(false);
    }

    private static void reloadFlags() {
        Config.setConfigFlags(null);
    }

    @Test
    void a_status_bar_takes_the_menu_so_the_client_area_is_whole() {
        statusBar();

        assertThat(Sizes.ownMenuStripHeight(shell)).isZero();
        assertThat(Sizes.getClientArea(dartShell)).isEqualTo(WHOLE);
        assertThat(Sizes.computeTrim(dartShell, 0, 0, 800, 600)).isEqualTo(WHOLE);
    }

    @Test
    void an_empty_status_bar_leaves_the_strip_to_the_shell() {
        statusBar(true);

        assertThat(Sizes.getClientArea(dartShell).height).isEqualTo(600 - STRIP);
    }

    @Test
    void a_hidden_status_bar_leaves_the_strip_to_the_shell() {
        statusBar().setVisible(false);

        assertThat(Sizes.getClientArea(dartShell).height).isEqualTo(600 - STRIP);
    }

    @Test
    void the_flag_turned_off_keeps_the_strip() {
        System.setProperty(MENU_IN_STATUS_BAR, "false");
        reloadFlags();
        statusBar();

        assertThat(Sizes.getClientArea(dartShell).height).isEqualTo(600 - STRIP);
    }

    @Test
    void the_web_mode_set_by_name_takes_the_menu_too() {
        // How an application shipping the desktop/web hybrid jar picks the web surface.
        ConfigFlags.setMode("web");
        statusBar();

        assertThat(Sizes.getClientArea(dartShell)).isEqualTo(WHOLE);
    }

    @Test
    void the_desktop_mode_keeps_the_strip() {
        ConfigFlags.setMode(ConfigFlags.MODE_DESKTOP);
        // The strip drawn in the window: on a macOS host the desktop mode puts the menu bar in the OS
        // menu bar instead.
        System.setProperty(SYSTEM_MENU_BAR, "false");
        statusBar();

        assertThat(Sizes.getClientArea(dartShell).height).isEqualTo(600 - STRIP);
    }

    @Test
    void a_visible_main_toolbar_still_hosts_the_menu() {
        statusBar();
        top.setVisible(true);

        assertThat(Sizes.getClientArea(dartShell)).isEqualTo(WHOLE);
    }

    @Test
    void hiding_the_status_bar_gives_the_shell_its_strip_back() {
        Composite bar = statusBar();

        bar.setVisible(false);

        verify(shellValue).markDirty(OWN_MENU_STRIP);
        verify(shellValue).markDirty(MENU_BUTTON_ON_BAR);
        verify(dartShell).sendEvent(SWT.Resize);
        assertThat(Sizes.getClientArea(dartShell).height).isEqualTo(600 - STRIP);
    }

    @Test
    void showing_the_status_bar_again_takes_the_strip_away() {
        Composite bar = statusBar();
        bar.setVisible(false);
        clearInvocations(shellValue, dartShell);

        bar.setVisible(true);

        verify(shellValue).markDirty(OWN_MENU_STRIP);
        verify(shellValue).markDirty(MENU_BUTTON_ON_BAR);
        verify(dartShell).sendEvent(SWT.Resize);
        assertThat(Sizes.getClientArea(dartShell)).isEqualTo(WHOLE);
    }

    /** A bar filled by one contribution, laid out across the Shell's width. */
    private Control laidOutContribution(Composite bar) {
        bar.setLayout(new FillLayout());
        bar.setBounds(0, 576, 800, 24);
        bar.layout();
        return bar.getChildren()[0];
    }

    private static void showScalingControl() {
        ConfigFlags flags = Config.getConfigFlags().copy();
        flags.show_scaling_control = true;
        Config.setConfigFlags(flags);
    }

    @Test
    void the_contributions_leave_room_for_the_menu_button_and_the_controls() {
        showScalingControl();
        Composite bar = statusBar();

        Control contribution = laidOutContribution(bar);
        bar.layout();

        Rectangle b = contribution.getBounds();
        assertThat(b.x).as("past the menu button").isEqualTo(DartStatusBar.MENU_BUTTON_ROOM);
        assertThat(b.x + b.width).as("clear of the controls")
                .isEqualTo(800 - DartMainToolbar.optionalControlsWidth());
    }

    @Test
    void a_bar_without_the_menu_lays_its_contributions_across_its_width() {
        System.setProperty(MENU_IN_STATUS_BAR, "false");
        reloadFlags();
        showScalingControl();

        Control contribution = laidOutContribution(statusBar());

        assertThat(contribution.getBounds()).isEqualTo(new Rectangle(0, 0, 800, 24));
    }

    @Test
    void an_e4_trim_bar_lays_its_contributions_past_the_button() {
        Composite bar = statusBar();
        TrimBarLayout layout = new TrimBarLayout(true);
        bar.setLayout(layout);
        bar.setBounds(0, 576, 800, 24);

        bar.layout();
        bar.layout();

        assertThat(bar.getChildren()[0].getBounds().x).isEqualTo(DartStatusBar.MENU_BUTTON_ROOM);
        assertThat(layout.marginLeft).as("the layout's own margin").isZero();
    }

    @Test
    void hiding_the_main_toolbar_moves_the_menu_onto_the_status_bar() {
        Composite bar = statusBar();
        top.setVisible(true);
        Control contribution = laidOutContribution(bar);
        assertThat(contribution.getBounds().x).isZero();
        clearInvocations(shellValue);

        top.setVisible(false);

        verify(shellValue).markDirty(MENU_BUTTON_ON_BAR);
        assertThat(contribution.getBounds().x).isEqualTo(DartStatusBar.MENU_BUTTON_ROOM);
    }

    @Test
    void showing_the_main_toolbar_takes_the_menu_off_the_status_bar() {
        Control contribution = laidOutContribution(statusBar());
        assertThat(contribution.getBounds().x).isEqualTo(DartStatusBar.MENU_BUTTON_ROOM);
        clearInvocations(shellValue);

        top.setVisible(true);

        verify(shellValue).markDirty(MENU_BUTTON_ON_BAR);
        assertThat(contribution.getBounds()).isEqualTo(new Rectangle(0, 0, 800, 24));
    }

    @Test
    void a_contribution_arriving_on_an_empty_bar_takes_the_strip_away() {
        Composite bar = statusBar(true);
        bar.setLayout(new FillLayout());

        new Composite(bar, SWT.NONE);
        bar.layout();

        verify(shellValue).markDirty(OWN_MENU_STRIP);
        verify(shellValue).markDirty(MENU_BUTTON_ON_BAR);
        verify(dartShell).sendEvent(SWT.Resize);
        assertThat(Sizes.getClientArea(dartShell)).isEqualTo(WHOLE);
    }

    @Test
    void a_control_under_the_shells_top_maps_to_the_display_without_a_strip() {
        statusBar();
        Composite body = new Composite(shell, SWT.NONE);
        body.setBounds(10, 20, 100, 50);

        assertThat(body.toDisplay(0, 0).y).isEqualTo(20);
    }
}
