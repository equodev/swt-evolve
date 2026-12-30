package dev.equo;

import static java.util.Map.entry;

import java.lang.reflect.Method;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Consumer;

import dev.equo.jface.HyperlinkListSnippet;
import dev.equo.nattable.NatTableColumnHeaderSnippet;
import dev.equo.nattable.NatTableHoverThemingSnippet;
import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import org.eclipse.nebula.widgets.nattable.NatTable;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.RGB;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Control;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;
import org.eclipse.swt.widgets.ThemedSystemColors;

/**
 * Shows a snippet in the gallery's shell in place of the gallery's sections, under the config flags
 * and system properties the snippet needs: a screen the gallery does not have, without an
 * application of its own. The gallery's reset {@link #close closes} it and restores the sections,
 * the flags and the properties.
 */
final class GallerySnippetHost {

    /**
     * A snippet's content, or none to keep the gallery's own sections, and the flags and system
     * properties it runs under.
     */
    private record Hosted(Consumer<Composite> build, Consumer<ConfigFlags> flags, Map<String, String> properties) {
        Hosted(Consumer<Composite> build) {
            this(build, flags -> { }, Map.of());
        }

        Hosted(Consumer<Composite> build, Consumer<ConfigFlags> flags) {
            this(build, flags, Map.of());
        }
    }

    private static final Map<String, Hosted> SNIPPETS = Map.ofEntries(
            entry("CanvasWheelZoom", new Hosted(CanvasWheelZoomSnippet::build)),
            entry("ScrolledCompositeWheel", new Hosted(ScrolledCompositeWheelSnippet::build)),
            entry("TabFolderOverflow", new Hosted(TabFolderOverflowSnippet::build)),
            entry("StyledTextLightColorsDarkTheme",
                    new Hosted(StyledTextLightColorsDarkThemeSnippet::build, flags -> flags.force_theme = "dark")),
            entry("HyperlinkList", new Hosted(HyperlinkListSnippet::build)),
            entry("Scale", new Hosted(ScaleSnippet::build)),
            entry("UnsizedDialog", new Hosted(UnsizedDialogSnippet::build)),
            entry("StartupMessageBox", new Hosted(StartupMessageBoxSnippet::build)),
            entry("FileDialog", new Hosted(FileDialogSnippet::build)),
            entry("FilledBox", new Hosted(FilledBoxSnippet::build, flags -> flags.force_theme = "light")),
            entry("CTabFolderTrackerDrag", new Hosted(CTabFolderTrackerDragSnippet::build)),
            entry("CTabFolderShortTabHeight", new Hosted(CTabFolderShortTabHeightSnippet::build)),
            entry("CTabFolderWrappedToolBar", new Hosted(CTabFolderWrappedToolBarSnippet::build)),
            entry("CTabFolderPackedDialog", new Hosted(CTabFolderPackedDialogSnippet::build)),
            entry("TrimFrameGripDrag", new Hosted(TrimFrameGripDragSnippet::build)),
            entry("CTabFolderNarrow", new Hosted(CTabFolderNarrowSnippet::build,
                    flags -> flags.ctabfolder_tab_scroll = false)),
            entry("CTabFolderNarrowMinMax", new Hosted(CTabFolderNarrowMinMaxSnippet::build, flags -> {
                flags.ctabfolder_tab_scroll = false;
                flags.ctabfolder_visible_controls = true;
            })),
            entry("CTabFolderChevronFit", new Hosted(CTabFolderChevronFitSnippet::build, flags -> {
                flags.ctabfolder_tab_scroll = false;
                flags.ctabfolder_visible_controls = true;
            })),
            entry("PopupDialogMenu", new Hosted(PopupDialogMenuSnippet::build, flags -> flags.force_theme = "light")),
            entry("ToolBarSeparator", new Hosted(ToolBarSeparatorSnippet::build, flags -> flags.force_theme = "light")),
            entry("ProviderImageZoom", new Hosted(ProviderImageZoomSnippet::build)),
            entry("QuickAccessPopup", new Hosted(QuickAccessPopupSnippet::build, flags -> { },
                    Map.of("dev.equo.swt.windows", "all", "dev.equo.swt.windows.modal", "inline"))),
            entry("ThemePickAppGrounds", new Hosted(ThemePickAppGroundsSnippet::build,
                    flags -> flags.force_theme = "light")),
            entry("NatTableHoverTheming", new Hosted(NatTableHoverThemingSnippet::build, flags -> {
                flags.theme_name = "blackandred";
                flags.force_theme = "light";
                flags.disable_swt_canvas_colors_by_class = Map.of(
                        NatTable.class.getName(), true,
                        NatTableHoverThemingSnippet.AppColorsNatTable.class.getName(), false);
                String declaredRoles = NatTableHoverThemingSnippet.DeclaredRolesNatTable.class.getName();
                flags.canvas_hover_fills_by_class = Map.of(declaredRoles, new RGB[] {new RGB(0xF6, 0xE6, 0xD6)});
                flags.canvas_selection_fills_by_class = Map.of(declaredRoles, new RGB[] {new RGB(0xDB, 0xC7, 0xB4)});
            })),
            entry("NatTableColumnHeader", new Hosted(NatTableColumnHeaderSnippet::build, flags -> { },
                    Map.of("swt.autoScale", "integer"))),
            entry("LightTheme", new Hosted(null, flags -> flags.force_theme = "light")));

    private final Shell shell;
    private final Composite host;
    private final List<Control> kept;
    private final List<Control> hidden = new ArrayList<>();
    private final Map<String, String> propertiesBefore = new HashMap<>();
    private ConfigFlags flagsBefore;

    /** Hosts snippets in {@code shell}, a two-column grid; {@code kept} stay on screen with a snippet. */
    GallerySnippetHost(Shell shell, Control... kept) {
        this.shell = shell;
        this.kept = List.of(kept);
        host = new Composite(shell, SWT.NONE);
        GridData data = new GridData(SWT.FILL, SWT.FILL, true, true);
        data.horizontalSpan = 2;
        host.setLayoutData(data);
        exclude(host, true);
    }

    /** Shows the snippet called {@code name}; false when the gallery hosts none by that name. */
    boolean show(String name) {
        Hosted snippet = SNIPPETS.get(name);
        if (snippet == null) {
            return false;
        }
        close();
        flagsBefore = Config.getConfigFlags();
        ConfigFlags flags = flagsBefore.copy();
        snippet.flags().accept(flags);
        Config.setConfigFlags(flags);
        snippet.properties().forEach((key, value) -> {
            propertiesBefore.put(key, System.getProperty(key));
            System.setProperty(key, value);
        });
        // The Display's system colours follow the flags on its next update; a snippet reads them as it is built.
        ThemedSystemColors.followVariant(shell.getDisplay());
        if (snippet.build() != null) {
            hideAllBut(shell);
            snippet.build().accept(host);
            exclude(host, false);
        }
        shell.layout(true, true);
        return true;
    }

    /** Takes the snippet down, with every shell it opened, and brings the gallery back. */
    void close() {
        if (flagsBefore == null) {
            return;
        }
        for (Shell other : shell.getDisplay().getShells()) {
            if (other != shell) other.dispose();
        }
        for (Control child : host.getChildren()) {
            child.dispose();
        }
        host.setLayout(null);
        exclude(host, true);
        for (Control control : hidden) {
            exclude(control, false);
        }
        hidden.clear();
        propertiesBefore.forEach((key, value) -> {
            if (value == null) System.clearProperty(key);
            else System.setProperty(key, value);
        });
        propertiesBefore.clear();
        Config.setConfigFlags(flagsBefore);
        forgetThemePicks(flagsBefore);
        flagsBefore = null;
        shell.layout(true, true);
    }

    /**
     * A theme the user picked while the snippet was up stays on the Display: picking the application's
     * own values takes the gallery back to them. Looked up by name because this example also compiles
     * against released Evolve builds, which have no {@code Config.pickTheme}; there is nothing to forget.
     */
    private void forgetThemePicks(ConfigFlags application) {
        Method pick;
        try {
            pick = Config.class.getMethod("pickTheme", Display.class, String.class, String.class);
        } catch (NoSuchMethodException released) {
            return;
        }
        try {
            pick.invoke(null, shell.getDisplay(), "force_theme", application.force_theme);
            pick.invoke(null, shell.getDisplay(), "theme_name", application.theme_name);
            pick.invoke(null, shell.getDisplay(), "theme_color", application.theme_color);
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException(e);
        }
    }

    private void hideAllBut(Composite parent) {
        for (Control child : parent.getChildren()) {
            if (child == host || !child.getVisible()) continue;
            if (kept.contains(child)) continue;
            if (child instanceof Composite composite && kept.stream().anyMatch(k -> isAncestor(composite, k))) {
                hideAllBut(composite);
                continue;
            }
            exclude(child, true);
            hidden.add(child);
        }
    }

    private static boolean isAncestor(Composite ancestor, Control control) {
        for (Composite parent = control.getParent(); parent != null; parent = parent.getParent()) {
            if (parent == ancestor) return true;
        }
        return false;
    }

    private static void exclude(Control control, boolean excluded) {
        GridData data = control.getLayoutData() instanceof GridData grid ? grid : new GridData();
        data.exclude = excluded;
        control.setLayoutData(data);
        control.setVisible(!excluded);
    }
}
