package org.eclipse.swt.custom;

import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import dev.equo.swt.FlutterBridge;
import org.eclipse.swt.widgets.DartDisplay;
import org.eclipse.swt.widgets.DartMocks;
import org.eclipse.swt.widgets.DartWidget;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.doReturn;

/**
 * The view rails are a feature flag, {@code swt.evolve.view_rails}, on by default only in the Eclipse
 * IDE (its {@code eclipse.product}); the property overrides that either way. Off, a
 * changed view stack starts no rails work for its session: no record reaches the client, and the
 * workbench keeps its tab strips.
 */
@Tag("native-unit")
class ViewRailsFlagNativeTest {

    private static final String PROPERTY = "swt.evolve.view_rails";
    private static final String PRODUCT = "eclipse.product";
    private static final String SIZE_PROPERTY = "swt.evolve.view_rails_size";
    private static final String SESSION_KEY = ViewRails.class.getName();
    private static final String ENABLED_KEY = "swt.evolve.viewRails";

    private ConfigFlags savedFlags;
    private String savedProperty;
    private String savedProduct;
    private Display display;
    private DartWidget changed;

    @BeforeEach
    void setUp() {
        savedFlags = Config.setConfigFlags(null);
        savedProperty = System.getProperty(PROPERTY);
        savedProduct = System.getProperty(PRODUCT);
        System.clearProperty(PRODUCT);
        FlutterBridge.set(new dev.equo.swt.harness.RecordingBridge());
        Shell shell = DartMocks.dartShell();
        display = shell.getDisplay();
        DartDisplay displayImpl = (DartDisplay) display.getImpl();
        doReturn(Thread.currentThread()).when(displayImpl).getThread();
        changed = (DartWidget) shell.getImpl();
        doReturn(shell).when(changed).getApi();
        display.setData(SESSION_KEY, null);
    }

    @AfterEach
    void tearDown() {
        if (savedProperty == null) System.clearProperty(PROPERTY);
        else System.setProperty(PROPERTY, savedProperty);
        if (savedProduct == null) System.clearProperty(PRODUCT);
        else System.setProperty(PRODUCT, savedProduct);
        System.clearProperty(SIZE_PROPERTY);
        Config.setConfigFlags(savedFlags);
        display.setData(SESSION_KEY, null);
        display.setData(ENABLED_KEY, null);
        FlutterBridge.set(null);
    }

    @Test
    void the_rails_are_off_by_default_outside_the_eclipse_ide() {
        System.clearProperty(PROPERTY);
        System.setProperty(PRODUCT, "org.example.rcp.product");

        assertThat(Config.getConfigFlags().view_rails).isFalse();
    }

    @Test
    void the_rails_are_on_by_default_in_the_eclipse_ide() {
        System.clearProperty(PROPERTY);
        System.setProperty(PRODUCT, "org.eclipse.epp.package.java.product");

        assertThat(Config.getConfigFlags().view_rails).isTrue();
    }

    @Test
    void setting_the_property_to_true_turns_them_on_in_any_product() {
        System.setProperty(PROPERTY, "true");

        assertThat(Config.getConfigFlags().view_rails).isTrue();
    }

    @Test
    void every_eclipse_ide_product_counts_and_nothing_else() {
        assertThat(Config.isEclipseIde("org.eclipse.epp.package.rcp.product")).isTrue();
        assertThat(Config.isEclipseIde("org.eclipse.sdk.ide")).isTrue();
        assertThat(Config.isEclipseIde("org.eclipse.platform.ide")).isTrue();
        assertThat(Config.isEclipseIde("org.eclipse.e4.ide.application")).isFalse();
        assertThat(Config.isEclipseIde(null)).isFalse();
    }

    @Test
    void setting_the_property_to_false_turns_them_off_in_the_eclipse_ide() {
        System.setProperty(PRODUCT, "org.eclipse.epp.package.java.product");
        System.setProperty(PROPERTY, "false");

        assertThat(Config.getConfigFlags().view_rails).isFalse();
    }

    @Test
    void with_the_rails_on_a_changed_view_stack_starts_its_sessions_rails() {
        System.setProperty(PROPERTY, "true");

        ViewRails.touched(changed);

        assertThat(display.getData(SESSION_KEY)).isInstanceOf(ViewRails.class);
    }

    @Test
    void with_the_rails_off_a_changed_view_stack_starts_nothing() {
        System.setProperty(PROPERTY, "false");

        ViewRails.touched(changed);

        assertThat(display.getData(SESSION_KEY)).isNull();
    }

    @Test
    void turned_on_while_running_the_rails_start_for_that_session_only() {
        System.setProperty(PROPERTY, "false");

        ViewRails.setEnabled(display, true);
        ViewRails.touched(changed);

        assertThat(ViewRails.enabled(display)).isTrue();
        assertThat(Config.getConfigFlags().view_rails).as("the JVM's flag, shared by every session").isFalse();
        assertThat(display.getData(SESSION_KEY)).isInstanceOf(ViewRails.class);
    }

    @Test
    void turned_off_while_running_a_rail_takes_its_trim_bar_room_back() {
        System.setProperty(PROPERTY, "true");
        ViewRails.touched(changed);
        ViewRails rails = (ViewRails) display.getData(SESSION_KEY);
        org.eclipse.swt.widgets.Composite right = trim();
        rails.current = new ViewRails.Record(java.util.List.of(org.mockito.Mockito.mock(CTabFolder.class)),
                java.util.List.of((long) ViewRails.RIGHT_TOP), java.util.List.of(right),
                java.util.List.of((long) org.eclipse.swt.SWT.RIGHT), java.util.List.of(), ViewRails.SMALL);
        assertThat(ViewRails.railWidth(sideBar(right))).isPositive();

        ViewRails.setEnabled(display, false);

        assertThat(ViewRails.enabled(display)).isFalse();
        assertThat(ViewRails.railWidth(sideBar(right))).isEqualTo(-1);
    }

    @Test
    void a_view_dropped_on_a_header_is_docked_where_the_workbench_docks_it() {
        CTabFolder folder = org.mockito.Mockito.mock(CTabFolder.class);
        doReturn(new org.eclipse.swt.graphics.Rectangle(0, 0, 300, 200)).when(folder).getBounds();
        CTabItem first = tab(folder, 0, 0, true), second = tab(folder, 1, 100, true);
        doReturn(new CTabItem[] {first, second}).when(folder).getItems();
        doReturn(2).when(folder).getItemCount();

        assertThat(ViewRails.insertionItem(folder, new org.eclipse.swt.graphics.Point(30, 5))).isEqualTo(0);
        assertThat(ViewRails.insertionItem(folder, new org.eclipse.swt.graphics.Point(70, 5))).isEqualTo(1);
        assertThat(ViewRails.insertionItem(folder, new org.eclipse.swt.graphics.Point(120, 5))).isEqualTo(1);
        assertThat(ViewRails.insertionItem(folder, new org.eclipse.swt.graphics.Point(290, 5))).isEqualTo(2);
        assertThat(ViewRails.insertionItem(folder, new org.eclipse.swt.graphics.Point(170, 40)))
                .as("below the tabs").isEqualTo(-1);
    }

    @Test
    void a_view_dropped_on_a_header_with_no_tabs_shown_goes_last() {
        CTabFolder folder = org.mockito.Mockito.mock(CTabFolder.class);
        doReturn(new CTabItem[] {tab(folder, 0, 0, false), tab(folder, 1, 100, false)}).when(folder).getItems();
        doReturn(2).when(folder).getItemCount();

        assertThat(ViewRails.insertionItem(folder, new org.eclipse.swt.graphics.Point(30, 5))).isEqualTo(2);
    }

    @Test
    void a_listed_stacks_header_controls_take_no_drop_of_their_own_until_it_leaves_the_rails() {
        System.setProperty(PROPERTY, "true");
        ViewRails.touched(changed);
        ViewRails rails = (ViewRails) display.getData(SESSION_KEY);
        CTabFolder folder = org.mockito.Mockito.mock(CTabFolder.class);
        DartCTabFolder impl = org.mockito.Mockito.mock(DartCTabFolder.class);
        doReturn(impl).when(folder).getImpl();
        org.eclipse.swt.widgets.Control toolbar = org.mockito.Mockito.mock(org.eclipse.swt.widgets.Control.class);
        impl.controls = new org.eclipse.swt.widgets.Control[] {toolbar};

        rails.headerControlsTakeNoDrop(java.util.List.of(folder));
        org.mockito.Mockito.verify(toolbar).setData("ignore_as_drop_target", Boolean.TRUE);

        doReturn(Boolean.TRUE).when(toolbar).getData("ignore_as_drop_target");
        rails.headerControlsTakeNoDrop(java.util.List.of());
        org.mockito.Mockito.verify(toolbar).setData("ignore_as_drop_target", null);
    }

    @Test
    void a_view_dropped_past_the_last_shown_tab_goes_after_the_hidden_ones_too() {
        CTabFolder folder = org.mockito.Mockito.mock(CTabFolder.class);
        doReturn(new org.eclipse.swt.graphics.Rectangle(0, 0, 300, 200)).when(folder).getBounds();
        CTabItem outline = tab(folder, 0, 0, true), tasks = tab(folder, 1, 1930, false);
        doReturn(new CTabItem[] {outline, tasks}).when(folder).getItems();
        doReturn(2).when(folder).getItemCount();

        assertThat(ViewRails.insertionItem(folder, new org.eclipse.swt.graphics.Point(30, 5))).isEqualTo(0);
        assertThat(ViewRails.insertionItem(folder, new org.eclipse.swt.graphics.Point(85, 5))).isEqualTo(2);
    }

    /** Tab {@code index} of {@code folder}, 100 pixels wide from {@code x}. */
    private static CTabItem tab(CTabFolder folder, int index, int x, boolean showing) {
        CTabItem item = org.mockito.Mockito.mock(CTabItem.class);
        doReturn(showing).when(item).isShowing();
        doReturn(new org.eclipse.swt.graphics.Rectangle(x, 0, 100, 24)).when(item).getBounds();
        doReturn(index).when(folder).indexOf(item);
        return item;
    }

    @Test
    void a_point_on_a_listed_stacks_header_is_its_selected_view() {
        System.setProperty(PROPERTY, "true");
        ViewRails.touched(changed);
        ViewRails rails = (ViewRails) display.getData(SESSION_KEY);
        CTabFolder listed = org.mockito.Mockito.mock(CTabFolder.class), other = org.mockito.Mockito.mock(CTabFolder.class);
        doReturn(display).when(listed).getDisplay();
        doReturn(display).when(other).getDisplay();
        CTabItem selected = org.mockito.Mockito.mock(CTabItem.class);
        doReturn(selected).when(listed).getSelection();
        rails.current = new ViewRails.Record(java.util.List.of(listed), java.util.List.of((long) ViewRails.LEFT_TOP),
                java.util.List.of(), java.util.List.of(), java.util.List.of(), ViewRails.SMALL);

        assertThat(ViewRails.headerItem(impl(listed))).isSameAs(selected);
        assertThat(ViewRails.headerItem(impl(other))).as("a stack the rails do not list").isNull();
        ViewRails.setEnabled(display, false);
        assertThat(ViewRails.headerItem(impl(listed))).as("with the rails off").isNull();
    }

    @Test
    void a_press_on_a_listed_stacks_header_lands_on_its_selected_view() {
        System.setProperty(PROPERTY, "true");
        ViewRails.touched(changed);
        ViewRails rails = (ViewRails) display.getData(SESSION_KEY);
        CTabFolder listed = org.mockito.Mockito.mock(CTabFolder.class);
        doReturn(display).when(listed).getDisplay();
        doReturn(25).when(listed).getTabHeight();
        CTabItem selected = org.mockito.Mockito.mock(CTabItem.class);
        doReturn(new org.eclipse.swt.graphics.Rectangle(275, 1, 213, 25)).when(selected).getBounds();
        doReturn(selected).when(listed).getSelection();
        rails.current = new ViewRails.Record(java.util.List.of(listed), java.util.List.of((long) ViewRails.LEFT_BOTTOM),
                java.util.List.of(), java.util.List.of(), java.util.List.of(), ViewRails.SMALL);
        DartCTabFolder folder = impl(listed);

        org.eclipse.swt.widgets.Event press = new org.eclipse.swt.widgets.Event();
        press.type = org.eclipse.swt.SWT.MouseDown;
        press.x = 103;
        press.y = 15;
        CTabFolderHelper.beforeMouse(folder, press);
        assertThat(press.x).as("on the title, where another view's tab is laid out").isEqualTo(381);

        org.eclipse.swt.widgets.Event below = new org.eclipse.swt.widgets.Event();
        below.x = 103;
        below.y = 40;
        CTabFolderHelper.beforeMouse(folder, below);
        assertThat(below.x).as("below the header").isEqualTo(103);
    }

    private static DartCTabFolder impl(CTabFolder api) {
        DartCTabFolder folder = org.mockito.Mockito.mock(DartCTabFolder.class);
        doReturn(api).when(folder).getApi();
        return folder;
    }

    @Test
    void the_rails_start_small_unless_a_size_is_set() {
        System.clearProperty(SIZE_PROPERTY);
        assertThat(Config.getConfigFlags().view_rails_size).isEqualTo("small");

        System.setProperty(SIZE_PROPERTY, "large");
        Config.setConfigFlags(null);
        assertThat(Config.getConfigFlags().view_rails_size).isEqualTo("large");
    }

    @Test
    void a_rail_is_as_wide_as_its_size_with_icons_to_draw_and_takes_no_room_without() {
        System.setProperty(PROPERTY, "true");
        ViewRails.touched(changed);
        ViewRails rails = (ViewRails) display.getData(SESSION_KEY);
        org.eclipse.swt.widgets.Composite left = trim(), right = trim(), other = trim();
        rails.current = new ViewRails.Record(java.util.List.of(org.mockito.Mockito.mock(CTabFolder.class)),
                java.util.List.of((long) (ViewRails.RIGHT_TOP | ViewRails.MINIMIZED)), java.util.List.of(left, right),
                java.util.List.of((long) org.eclipse.swt.SWT.LEFT, (long) org.eclipse.swt.SWT.RIGHT), java.util.List.of(),
                ViewRails.LARGE);

        assertThat(ViewRails.railWidth(sideBar(right))).isEqualTo(dev.equo.swt.size.ViewRailsSizes.width(ViewRails.LARGE));
        assertThat(ViewRails.railWidth(sideBar(left))).isZero();
        assertThat(ViewRails.railWidth(sideBar(other))).as("a side bar that draws no rail").isEqualTo(-1);

        System.setProperty(PROPERTY, "false");
        Config.setConfigFlags(null);
        assertThat(ViewRails.railWidth(sideBar(right))).as("with the rails off").isEqualTo(-1);
    }

    @Test
    void a_press_on_the_view_being_worked_in_minimizes_its_stack_and_on_any_other_does_not() {
        System.setProperty(PROPERTY, "true");
        ViewRails.touched(changed);
        ViewRails rails = (ViewRails) display.getData(SESSION_KEY);
        java.util.List<String> minimized = new java.util.ArrayList<>();
        DartCTabFolder folder = folder(minimized, 1, true);

        rails.press(folder, 1);
        assertThat(minimized).containsExactly("minimize");

        minimized.clear();
        rails.press(folder(minimized, 1, false), 1);
        rails.press(folder(minimized, 0, true), 1);
        assertThat(minimized).as("a view on screen but not active, and a view not on screen").isEmpty();
    }

    /** A folder with view {@code selected} on screen, holding the active part or not. */
    private static DartCTabFolder folder(java.util.List<String> calls, int selected, boolean active) {
        CTabFolder api = org.mockito.Mockito.mock(CTabFolder.class);
        api.folderListeners = new CTabFolder2Listener[] {new CTabFolder2Adapter() {
            @Override
            public void minimize(CTabFolderEvent event) {
                calls.add("minimize");
            }
        }};
        doReturn(selected).when(api).getSelectionIndex();
        DartCTabFolder folder = org.mockito.Mockito.mock(DartCTabFolder.class);
        doReturn(api).when(folder).getApi();
        doReturn(active).when(folder)._highlight();
        doReturn(2).when(folder).getItemCount();
        return folder;
    }

    @Test
    void header_controls_that_do_not_fit_a_listed_view_run_past_its_inner_edge() {
        System.setProperty(PROPERTY, "true");
        ViewRails.touched(changed);
        ViewRails rails = (ViewRails) display.getData(SESSION_KEY);
        CTabFolder right = org.mockito.Mockito.mock(CTabFolder.class), left = org.mockito.Mockito.mock(CTabFolder.class);
        rails.current = new ViewRails.Record(java.util.List.of(right, left),
                java.util.List.of((long) ViewRails.RIGHT_TOP, (long) ViewRails.LEFT_TOP), java.util.List.of(),
                java.util.List.of(), java.util.List.of(), ViewRails.MEDIUM);

        org.eclipse.swt.graphics.Rectangle[] wide = ViewRails.headerControlBounds(header(right, 100, 150, 40), headerRects(), new boolean[2]);
        assertThat(wide[0]).as("the toolbar, from the left of a view on the right rail")
                .isEqualTo(new org.eclipse.swt.graphics.Rectangle(-90, 2, 150, 20));
        assertThat(wide[1].x).as("minimize and maximize, after it").isEqualTo(60);

        wide = ViewRails.headerControlBounds(header(left, 100, 150, 40), headerRects(), new boolean[2]);
        assertThat(wide[0].x).as("from the left edge of a view on the left rail").isZero();
        assertThat(wide[1].x).isEqualTo(150);

        assertThat(ViewRails.headerControlBounds(header(right, 300, 150, 40), headerRects(), new boolean[2]))
                .as("controls that fit stay where the folder put them").isNull();
    }

    /** The toolbar squeezed to 50 and minimize-maximize at 40, as a 100-wide folder packs them. */
    private static org.eclipse.swt.graphics.Rectangle[] headerRects() {
        return new org.eclipse.swt.graphics.Rectangle[] {
            new org.eclipse.swt.graphics.Rectangle(10, 2, 50, 20), new org.eclipse.swt.graphics.Rectangle(60, 2, 40, 20)};
    }

    private DartCTabFolder header(CTabFolder api, int width, int toolbar, int buttons) {
        doReturn(display).when(api).getDisplay();
        doReturn(new org.eclipse.swt.graphics.Point(width, 200)).when(api).getSize();
        DartCTabFolder folder = org.mockito.Mockito.mock(DartCTabFolder.class);
        doReturn(api).when(folder).getApi();
        folder.controls = new org.eclipse.swt.widgets.Control[] {control(toolbar), control(buttons)};
        return folder;
    }

    private static org.eclipse.swt.widgets.Control control(int preferredWidth) {
        org.eclipse.swt.widgets.Control control = org.mockito.Mockito.mock(org.eclipse.swt.widgets.Control.class);
        doReturn(true).when(control).getVisible();
        doReturn(new org.eclipse.swt.graphics.Point(preferredWidth, 20)).when(control)
                .computeSize(org.eclipse.swt.SWT.DEFAULT, org.eclipse.swt.SWT.DEFAULT);
        return control;
    }

    private org.eclipse.swt.widgets.Composite trim() {
        org.eclipse.swt.widgets.Composite trim = org.mockito.Mockito.mock(org.eclipse.swt.widgets.Composite.class);
        doReturn(display).when(trim).getDisplay();
        return trim;
    }

    private static org.eclipse.swt.widgets.DartSideBar sideBar(org.eclipse.swt.widgets.Composite api) {
        org.eclipse.swt.widgets.DartSideBar sideBar = org.mockito.Mockito.mock(org.eclipse.swt.widgets.DartSideBar.class);
        doReturn(api).when(sideBar).getApi();
        return sideBar;
    }
}
