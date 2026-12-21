package dev.equo.swt;

import org.eclipse.swt.SWT;
import org.eclipse.swt.accessibility.Accessible;
import org.eclipse.swt.accessibility.DartAccessible;
import org.eclipse.swt.custom.*;
import org.eclipse.swt.graphics.Cursor;
import org.eclipse.swt.graphics.Drawable;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.RGB;
import org.eclipse.swt.program.Program;
import org.eclipse.swt.widgets.*;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.Map;
import java.util.ServiceLoader;
import java.util.Set;
import java.util.TreeMap;
import java.util.function.Function;
import java.util.regex.Pattern;


public class Config {

    public enum Impl {eclipse, equo, force_equo}

    static Impl defaultImpl = Impl.valueOf(System.getProperty("dev.equo.swt.default", Impl.equo.name()));
    static Impl mainToolbarImpl = Impl.valueOf(System.getProperty("dev.equo.swt.maintoolbar", defaultImpl.name()));
    static Impl sideBarImpl = Impl.valueOf(System.getProperty("dev.equo.swt.sidebar", defaultImpl.name()));
    static Impl statusBarImpl = Impl.valueOf(System.getProperty("dev.equo.swt.statusbar", defaultImpl.name()));
    static Impl mainCompositeImpl = Impl.valueOf(System.getProperty("dev.equo.swt.maincomposite", defaultImpl.name()));

    private static final String os = System.getProperty("os.name").toLowerCase(java.util.Locale.ROOT);
    static final Map<Class<?>, Impl> equoEnabled;
    static final boolean debug = Boolean.getBoolean("dev.equo.swt.debug");
    static boolean idTracker = Boolean.getBoolean("dev.equo.swt.tracker");
    static IdWidgetTracker widgetTracker;

    static {
        try {
            java.util.Map<Class<?>, Impl> enabled = new java.util.LinkedHashMap<>();
            enabled.put(Button.class, Impl.equo);
            enabled.put(Label.class, Impl.equo);
            enabled.put(CTabFolder.class, Impl.equo);
            enabled.put(CTabItem.class, Impl.equo);
            enabled.put(CTabFolderRenderer.class, Impl.equo);
            enabled.put(Class.forName("org.eclipse.swt.custom.CTabFolderLayout"), Impl.equo);
            enabled.put(StyledText.class, Impl.equo);
            enabled.put(Class.forName("org.eclipse.swt.custom.StyledTextRenderer"), Impl.equo);
            enabled.put(Table.class, Impl.equo);
            enabled.put(TableItem.class, Impl.equo);
            enabled.put(TableColumn.class, Impl.equo);
            enabled.put(Text.class, Impl.equo);
            enabled.put(Link.class, Impl.equo);
                    //entry(Group.class, Impl.equo),
                    //entry(ExpandBar.class, Impl.equo),
                    //entry(ExpandItem.class, Impl.equo),
                    //entry(Sash.class, Impl.equo),
            enabled.put(List.class, Impl.equo);
            enabled.put(Combo.class, Impl.equo);
            enabled.put(CCombo.class, Impl.equo);
            enabled.put(CLabel.class, Impl.equo);
            enabled.put(ToolBar.class, Impl.equo);
            enabled.put(Tree.class, Impl.equo);
            enabled.put(TreeItem.class, Impl.equo);
            enabled.put(TreeColumn.class, Impl.equo);
            enabled.put(Canvas.class, Impl.equo);
                    //entry(Cursor.class, Impl.equo),
                    //entry(ScrolledComposite.class, Impl.equo)
                    //entry(Menu.class, Impl.equo)
                    //entry(MenuItem.class, Impl.equo),
                    //entry(TabFolder.class, Impl.equo),
                    //entry(TabItem.class, Impl.equo),
                    //entry(CoolBar.class, Impl.equo),
                    //entry(ProgressBar.class, Impl.equo),
                    //entry(Scale.class, Impl.equo),
                    //entry(Slider.class, Impl.equo),
                    //entry(Spinner.class, Impl.equo),
                    //entry(ToolTip.class, Impl.equo),
                    //entry(Shell.class, Impl.equo),
                    //entry(Composite.class, Impl.equo)
                    //entry(DateTime.class, Impl.equo),
                    //entry(Tray.class, Impl.equo),
                    //entry(TrayItem.class, Impl.equo)
            equoEnabled = java.util.Collections.unmodifiableMap(enabled);
        } catch (Exception e) {
            throw new RuntimeException(e);
        }
    }

    static final String PROPERTY_PREFIX = "dev.equo.swt.";
    static final String DART = "Dart";

    static final Pattern IDREGEX = Pattern.compile("\\([^)]*\\)");

    /**
     * Widget dependency groups. All widgets in the same group should be activated together.
     * When any widget in a group is activated via system property, all other widgets in the
     * same group are also activated (unless explicitly disabled).
     */
    static final java.util.List<Set<String>> WIDGET_DEPENDENCY_GROUPS = Java8.list(
            // TabFolder group
            Java8.set("TabFolder", "TabItem"),
            // CTabFolder group
            Java8.set("CTabFolder", "CTabItem", "CTabFolderLayout", "CTabFolderRenderer"),
            // Table group
            Java8.set("Table", "TableColumn", "TableItem"),
            // Tree group
            Java8.set("Tree", "TreeColumn", "TreeItem"),
            // ToolBar group
            Java8.set("ToolBar", "ToolItem"),
            // CoolBar group
            Java8.set("CoolBar", "CoolItem"),
            // Menu group
            Java8.set("Menu", "MenuItem"),
            // ExpandBar group
            Java8.set("ExpandBar", "ExpandItem"),
            // StyledText group
            Java8.set("StyledText", "StyledTextRenderer"),
            // TaskBar group
            Java8.set("TaskBar", "TaskItem")
    );

    /** Cache mapping widget simple names to their dependency group */
    private static final Map<String, Set<String>> widgetToGroupCache = new HashMap<>();

    static {
        // Build the cache for fast lookup
        for (Set<String> group : WIDGET_DEPENDENCY_GROUPS) {
            for (String widget : group) {
                widgetToGroupCache.put(widget, group);
            }
        }
    }

    /**
     * Gets the dependency group for a widget, or null if it has no dependencies.
     */
    static Set<String> getDependencyGroup(String widgetSimpleName) {
        return widgetToGroupCache.get(widgetSimpleName);
    }

    /**
     * Gets the dependency group for a widget class.
     */
    static Set<String> getDependencyGroup(Class<?> clazz) {
        return getDependencyGroup(clazz.getSimpleName());
    }

    public static void defaultToEquo() {
        defaultImpl = Impl.equo;
    }

    public static void forceEquo() {
        defaultImpl = Impl.force_equo;
    }

    public static void defaultToEclipse() {
        defaultImpl = Impl.eclipse;
    }

    /** Runs {@code action} with the eclipse default, then restores the previous default. */
    static void runWithEclipseDefault(Runnable action) {
        Impl previous = defaultImpl;
        defaultImpl = Impl.eclipse;
        try {
            action.run();
        } finally {
            defaultImpl = previous;
        }
    }

    public static void useEquo(Class<?> clazz) {
        System.setProperty(getKey(clazz), Impl.equo.name());
    }

    public static void useEclipse(Class<?> clazz) {
        System.setProperty(getKey(clazz), Impl.eclipse.name());
    }

    public static void clear(Class<?> clazz) {
        System.clearProperty(getKey(clazz));
    }

    public static void reset() {
        System.getProperties().forEach((k, v) -> {
            if (k.toString().startsWith(PROPERTY_PREFIX))
                System.clearProperty((String) k);
        });
    }

    public static boolean isEquo(Class<?> clazz) {
        // Per-widget override
        Impl forced = isForced(clazz);
        if (forced != null)
            return Impl.equo == forced;

        if (defaultImpl == Impl.force_equo)
            return true;

        if ((defaultImpl == Impl.equo && equoEnabled.containsKey(clazz)))
            return true;

        if (isWebHybridClass(clazz))
            return false;

        if (isCreatedInsideDart())
            return true;

        if (defaultImpl == Impl.eclipse) {
            return false;
        }

        return false;
    }

    /**
     * Which file and directory choosers a whole-tree app opens: {@code equo} (default) for the Flutter
     * chooser over the app's file system, {@code eclipse} for the OS ones. Ignored without the native
     * library ({@code dev.equo.swt.loadLibrary=false}, pure web), where there is no OS chooser to open.
     */
    public static final String FILE_DIALOGS = PROPERTY_PREFIX + "filedialogs";

    /** The classes a whole-tree app keeps native. */
    private static boolean isWebHybridClass(Class<?> clazz) {
        boolean isDesk = "true".equals(System.getProperty("dev.equo.swt.desktop", "true"));
        if (isDesk)
            return false;
        if (clazz == Program.class)
            return true;
        if (clazz != DirectoryDialog.class && clazz != FileDialog.class)
            return false;
        boolean pureWeb = "false".equals(System.getProperty("dev.equo.swt.loadLibrary"));
        return !pureWeb && Impl.eclipse.name().equals(System.getProperty(FILE_DIALOGS));
    }

    private static boolean isCreatedInsideDart() {
        for (int skip : new int[]{3, 4}) {
            StackTraceElement frame = Jdk9.STACK_FRAMES.at(skip);
            if (frame != null && frame.getFileName() != null && frame.getFileName().startsWith(DART)) {
                return true;
            }
            if (frame != null && frame.getFileName().startsWith("SwtFont"))
                break;
        }
        return false;
    }

    public static boolean isEquoGC(Class<?> clazz, Drawable parent) {
        // Per-widget override
        Impl forced = isForced(clazz);
        if (forced != null)
            return Impl.equo == forced;

        if (parent instanceof Canvas && clazz == GC.class && ((Canvas) parent).getImpl() instanceof DartCanvas)
            return true;

        if (parent instanceof Widget && clazz == GC.class && ((Control) parent).getImpl() instanceof DartWidget)
            return true;

        if (parent instanceof Image && clazz == GC.class)
            return true;

        if (defaultImpl == Impl.eclipse)
            return false;

        if (defaultImpl == Impl.force_equo)
            return true;

        return false;
    }

    static Impl isForced(Class<?> clazz) {
        // First check if this specific widget is explicitly set
        String forcedImpl = System.getProperty(getKey(clazz));
        if (forcedImpl != null) {
            if (Impl.eclipse.name().equals(forcedImpl))
                return Impl.eclipse;
            if (Impl.equo.name().equals(forcedImpl))
                return Impl.equo;
        }

        // Check if any widget in the same dependency group is forced to equo/eclipse
        // (only if this widget is not explicitly disabled)
        Set<String> dependencyGroup = getDependencyGroup(clazz);
        if (dependencyGroup != null) {
            for (String dependentWidget : dependencyGroup) {
                String dependentImpl = System.getProperty(PROPERTY_PREFIX + dependentWidget);
                if (dependentImpl != null) {
                    if (Impl.eclipse.name().equals(dependentImpl))
                        return Impl.eclipse;
                    if (Impl.equo.name().equals(dependentImpl))
                        return Impl.equo;
                }
            }
        }

        return null;
    }

    public static boolean isEquo(Class<?> clazz, Widget parent) {
        if (idTracker && widgetTracker == null) {
            widgetTracker = new IdWidgetTracker();
            widgetTracker.startTracking();
        }

        // Per-id override
        if (parent instanceof Composite) { Composite c = (Composite) parent;
            String id = getId(clazz, c);
            String forcedImpl = System.getProperty(PROPERTY_PREFIX+id);
            if (forcedImpl != null) {
                return Impl.equo.name().equals(forcedImpl);
            }
        }
        // Per-widget override
        Impl forced = isForced(clazz);
        if (forced != null)
            return Impl.equo == forced;

        // Check parent data for per-widget override
        Object data = parent != null ? parent.getData(getKey(clazz)) : null;
        if (data != null) {
            if (Impl.equo.equals(data)) return true;
            else if (Impl.eclipse.equals(data)) return false;
            else if (data instanceof String) return Impl.equo.name().equals(data);
        }

        if (defaultImpl == Impl.force_equo)
            return true;

        /// This is used because Eclipse creates "hidden" toolbars as children of the shell
        if (clazz == ToolBar.class && parent instanceof Shell && isEquo(CTabFolder.class))
            return true;

        if (clazz == Menu.class && parent instanceof ToolBar)
            return false;

        if (isCustomAncestor(parent))
            return true;

        if (isAncestorOf(parent, DartCTabFolder.class) && isToolBar())
            return true;
        // Special handling for Canvas: use Equo implementation when created from FigureCanvas
        if (clazz == Canvas.class) {
            StackTraceElement caller = Jdk9.STACK_FRAMES.at(2);
            if (caller != null && caller.getClassName().contains("FigureCanvas"))
                return true;
        }
        if (parent != null && clazz == Caret.class && parent.getImpl().getClass().getSimpleName().startsWith(DART))
            return true;
        if (isWebHybridClass(clazz))
            return false;
        if (parent != null && parent.getImpl().getClass().getSimpleName().startsWith(DART) && !isSwtCTabFolderBody(clazz, parent))
            return true;
        if (clazz == ToolItem.class && parent != null && !(parent.getImpl() instanceof DartToolBar))
            return false;
        if (isSwtCTabFolderBody(clazz, parent))
            return false; // Hybrid
        if (isSplash(parent))
            return false;
        return isEquo(clazz);
    }

    private static boolean isSplash(Widget parentWidget) {
        if (parentWidget instanceof Scrollable) { Scrollable parent = (Scrollable) parentWidget;
            while (parent != null) {
                if (parent.getClass().getName().equals("org.eclipse.ui.splash.BasicSplashHandler$AbsolutePositionProgressMonitorPart"))
                    return true;
                parent = parent.getParent();
            }
        }
        return false;
    }

    public static boolean isEquo(Class<Accessible> accessibleClass, Accessible parent) {
        return parent != null && parent.getImpl() instanceof DartAccessible;
    }

    /** The e4 main window's layout: it marks the main Shell. */
    private static final String E4_TRIMMED_PART_LAYOUT = "org.eclipse.e4.ui.workbench.renderers.swt.TrimmedPartLayout";
    private static final String E4_TOOLBAR_METHOD = "getTrimComposite";

    /** Lazily reflected+cached [top, bottom, left, right] fields of TrimmedPartLayout. */
    private static volatile java.lang.reflect.Field[] TRIM_FIELDS;
    private static final String[] TRIM_FIELD_NAMES = {"top", "bottom", "left", "right"};
    private static final int[] TRIM_SIDES = {SWT.TOP, SWT.BOTTOM, SWT.LEFT, SWT.RIGHT};

    /** Returns the e4 TrimmedPartLayout instance if {@code parent} is the main Shell, else null. */
    private static Object trimLayout(Composite parent) {
        if (!(parent instanceof Shell)) return null;
        Layout layout = ((Shell) parent).getLayout();
        return isMainShellLayout(layout) ? layout : null;
    }

    private static java.lang.reflect.Field[] trimFields(Object layout) {
        java.lang.reflect.Field[] f = TRIM_FIELDS;
        if (f != null) return f;
        try {
            Class<?> c = layout.getClass();
            java.lang.reflect.Field[] arr = new java.lang.reflect.Field[4];
            for (int i = 0; i < 4; i++) {
                arr[i] = c.getField(TRIM_FIELD_NAMES[i]); // public fields on TrimmedPartLayout
                arr[i].setAccessible(true);
            }
            TRIM_FIELDS = arr;
            return arr;
        } catch (Throwable t) {
            return null;
        }
    }

    /**
     * Side (SWT.TOP/BOTTOM/LEFT/RIGHT) that {@code trim} occupies in the e4 TrimmedPartLayout of
     * {@code parent}, or -1 if it is not a resolved trim composite. Returns -1 while the trim is still
     * under construction (its field is assigned only after the constructor returns), so callers that
     * need the side must read it at use-time (computeSize/layout/ancestor checks), not during
     * Composite construction.
     */
    public static int trimSide(Composite parent, Control trim) {
        Object layout = trimLayout(parent);
        if (layout == null) return -1;
        java.lang.reflect.Field[] f = trimFields(layout);
        if (f == null) return -1;
        try {
            for (int i = 0; i < 4; i++) {
                if (f[i].get(layout) == trim) return TRIM_SIDES[i];
            }
        } catch (Throwable ignored) {}
        return -1;
    }

    /** The trim composite on {@code side} (SWT.TOP/BOTTOM/LEFT/RIGHT) of the e4 main window {@code shell}, or null. */
    public static Control trimAt(Composite shell, int side) {
        Object layout = trimLayout(shell);
        if (layout == null) return null;
        java.lang.reflect.Field[] f = trimFields(layout);
        if (f == null) return null;
        try {
            Object trim = f[indexOfTrimSide(side)].get(layout);
            return trim instanceof Control ? (Control) trim : null;
        } catch (Throwable t) {
            return null;
        }
    }

    /**
     * Classifies the trim composite currently being constructed under {@code parent}. Returns
     * SWT.TOP/BOTTOM/LEFT/RIGHT, or -1 when it is not an e4 trim composite.
     *
     * <p>The side is read from the e4 model when the Shell carries it (see {@link #modelTrimSide}),
     * because the layout fields cannot tell a trim that is not built yet from one that is never
     * built: a window whose model does not render its bottom trim would classify both rails as the
     * bottom one. Without the model the side falls back to elimination over the fields already
     * assigned, where the first horizontal is ambiguous and reported TOP — {@link DartMainToolbar}
     * is side-aware and corrects its own sizing at layout time.
     */
    static int classifyTrimSide(Composite parent) {
        // Every Composite in the application is classified here, so the cheap discriminator runs
        // first -- an instanceof, a layout read and a class-name compare -- and the stack walk only
        // for what survives it.
        Object layout = trimLayout(parent);
        if (layout == null) return -1;
        java.lang.reflect.Field[] f = trimFields(layout);
        if (f == null) return -1;
        if (!isInStackTrace(E4_TRIMMED_PART_LAYOUT, E4_TOOLBAR_METHOD)) return -1;
        try {
            int fromModel = modelTrimSide(parent);
            // A side whose field is already assigned cannot be the one under construction.
            if (fromModel != -1 && f[indexOfTrimSide(fromModel)].get(layout) == null) return fromModel;

            boolean top    = f[0].get(layout) != null;
            boolean bottom = f[1].get(layout) != null;
            boolean left   = f[2].get(layout) != null;

            if (!top && bottom) return SWT.TOP;     // bottom already exists -> self is top
            if (top && !bottom) return SWT.BOTTOM;  // top already exists    -> self is bottom
            if (top && bottom)                      // both horizontals done -> self is a side bar
                return !left ? SWT.LEFT : SWT.RIGHT;
            return SWT.TOP;                          // first horizontal: provisional (see javadoc)
        } catch (Throwable t) {
            return -1;
        }
    }

    /** Widget data key under which e4 binds a rendered widget to its model element. */
    private static final String E4_MODEL_ELEMENT_KEY = "modelElement";

    /**
     * Side of the e4 trim bar whose composite is being constructed under {@code parent}, read from
     * the {@code MTrimmedWindow} bound to that Shell, or -1 when it cannot be told apart.
     *
     * <p>e4 assigns an element's renderer right before asking it for a widget, binds the widget only
     * once it is created, and clears both when the element is unrendered. The bar under construction
     * is therefore the only one with a renderer and no widget. List order is not enough: a bar added
     * while the window renders is rendered before the bars still pending ahead of it.
     */
    private static int modelTrimSide(Composite parent) {
        Object window = parent.getData(E4_MODEL_ELEMENT_KEY);
        if (window == null) return -1;
        Accessors windowGetters = windowAccessors(window);
        if (windowGetters == null) return -1;
        try {
            Object bars = windowGetters.get(WINDOW_TRIM_BARS, window);
            if (!(bars instanceof java.util.List)) return -1;
            Object building = null;
            Accessors buildingGetters = null;
            for (Object bar : (java.util.List<?>) bars) {
                Accessors barGetters = barAccessors(bar);
                if (barGetters == null) return -1;
                if (barGetters.get(BAR_RENDERER, bar) == null) continue;
                if (barGetters.get(BAR_WIDGET, bar) != null) continue;
                if (building != null) return -1;
                building = bar;
                buildingGetters = barGetters;
            }
            if (building == null) return -1;
            Object side = buildingGetters.get(BAR_SIDE, building);
            return side instanceof Enum ? trimSideNamed(((Enum<?>) side).name()) : -1;
        } catch (ReflectiveOperationException | RuntimeException ignored) {
        }
        return -1;
    }

    /**
     * The no-arg e4 model getters {@link #modelTrimSide} reads, resolved once per owning class.
     *
     * <p>{@code getMethod} scans a class's public methods and hands back a fresh copy on every call,
     * which is the part of the reflection worth keeping out of the per-bar loop; the {@code invoke}
     * folds into roughly a virtual call once JIT'd. Resolved lazily instead of at class-init like
     * {@link Jdk9}'s lookups, because these classes are not on this fragment's classpath and the
     * only handle on them is an instance handed over at runtime.
     *
     * <p>{@link #owner} is what makes a cached holder safe to reuse: a host whose model is
     * implemented by another class re-resolves, instead of invoking a foreign {@code Method} and
     * losing the model read to the failure that follows.
     */
    private static final class Accessors {

        final Class<?> owner;
        private final java.lang.reflect.Method[] getters;

        private Accessors(Class<?> owner, java.lang.reflect.Method[] getters) {
            this.owner = owner;
            this.getters = getters;
        }

        static Accessors of(Class<?> owner, String[] names) {
            java.lang.reflect.Method[] getters = new java.lang.reflect.Method[names.length];
            try {
                for (int i = 0; i < names.length; i++) getters[i] = owner.getMethod(names[i]);
            } catch (ReflectiveOperationException | RuntimeException e) {
                return null;
            }
            return new Accessors(owner, getters);
        }

        Object get(int getter, Object target) throws ReflectiveOperationException {
            return getters[getter].invoke(target);
        }
    }

    private static final String[] WINDOW_GETTERS = {"getTrimBars"};
    private static final int WINDOW_TRIM_BARS = 0;

    private static final String[] BAR_GETTERS = {"getRenderer", "getWidget", "getSide"};
    private static final int BAR_RENDERER = 0, BAR_WIDGET = 1, BAR_SIDE = 2;

    private static volatile Accessors WINDOW_ACCESSORS;
    private static volatile Accessors BAR_ACCESSORS;

    private static Accessors windowAccessors(Object window) {
        Accessors cached = WINDOW_ACCESSORS;
        if (cached != null && cached.owner == window.getClass()) return cached;
        Accessors resolved = Accessors.of(window.getClass(), WINDOW_GETTERS);
        if (resolved != null) WINDOW_ACCESSORS = resolved;
        return resolved;
    }

    private static Accessors barAccessors(Object bar) {
        Accessors cached = BAR_ACCESSORS;
        if (cached != null && cached.owner == bar.getClass()) return cached;
        Accessors resolved = Accessors.of(bar.getClass(), BAR_GETTERS);
        if (resolved != null) BAR_ACCESSORS = resolved;
        return resolved;
    }

    private static int trimSideNamed(String name) {
        for (int i = 0; i < TRIM_FIELD_NAMES.length; i++) {
            if (TRIM_FIELD_NAMES[i].equalsIgnoreCase(name)) return TRIM_SIDES[i];
        }
        return -1;
    }

    private static int indexOfTrimSide(int side) {
        for (int i = 0; i < TRIM_SIDES.length; i++) {
            if (TRIM_SIDES[i] == side) return i;
        }
        throw new IllegalArgumentException("not a trim side: " + side);
    }

    /** True when running as the Eclipse IDE workbench (vs. other e4/RCP hosts that nest one level less). */
    private static final boolean isEclipseIde =
            "org.eclipse.ui.ide.workbench".equals(System.getProperty("eclipse.application"));

    static boolean isMainComposite(Class<?> clazz, Composite parent) {
        String id = getId(clazz, parent);
        // The Eclipse IDE wraps the main composite one Composite level deeper than other RCP hosts.
        return id.equals(isEclipseIde
                ? "/Shell/0/Composite/1/Composite/1/Composite/1/Composite/1/Composite/1"
                : "/Shell/0/Composite/1/Composite/1/Composite/1/Composite/1");
    }

    /**
     * The main workbench area resolved by structure rather than the fixed path
     * {@link #isMainComposite} matches: the OUTERMOST composite whose layout is the e4
     * {@code SashLayout} (the top part-sash container). A perspective that nests the sash
     * container at a different depth (e.g. Debug) never matches that single hardcoded path,
     * so it fell through to a plain Composite and lost the main-composite panel treatment
     * (the {@code panelChildGap}, border and shadow that {@code MainComposite} gives its
     * children) -- the web-mode "part separators vanish after a perspective switch" defect
     * The SashLayout is only assigned after the composite is constructed, so
     * this is consulted whenever the widget is named ({@link #presentedName}), not in
     * {@link #getCompositeImpl}.
     */
    static boolean isMainSashComposite(Composite c) {
        // The panel treatment (MainComposite) wraps this composite's DIRECT children, so the
        // main composite must be the sash container that directly holds the part-stacks
        // (CTabFolders) -- not an outer structural sash whose only child is another wrapper
        // (which would wrap the whole area as one panel and leave the real parts blended, the
        // symptom after a perspective switch). A perspective nests these at varying depths, so
        // key off "SashLayout that directly arranges part-stacks" rather than a fixed path.
        if (c == null || c.isDisposed()) return false;
        if (c.getImpl() instanceof DartComposite) return isMainSashComposite((DartComposite) c.getImpl());
        return isSashLayout(c.getLayout()) && hasChildOfType(c.getChildren(), CTabFolder.class);
    }

    /**
     * The same rule read off the impl's own fields rather than the checked getters, so it also
     * answers off the UI thread: {@link #presentedName} runs wherever a message is addressed.
     */
    private static boolean isMainSashComposite(DartComposite impl) {
        return isSashLayout(impl._layout()) && hasChildOfType(impl._getChildren(), CTabFolder.class);
    }

    /**
     * The name a Dart widget is described and addressed under. A plain Composite that is the main
     * sash area is described as a MainComposite, and has to be addressed the same way: the client
     * subscribes to a widget under the name its description carries, so a message sent under the
     * class name instead reaches nothing.
     */
    public static String presentedName(DartWidget impl, String name) {
        // Only a composite is ever presented under another name, or filed by describedAs.
        if (!(impl instanceof DartComposite)) return name;
        String filed = presented.get(impl);
        if (filed != null) return filed;
        return "Composite".equals(name) && impl instanceof DartComposite && !impl.isDisposed()
                && isMainSashComposite((DartComposite) impl)
                ? "MainComposite"
                : name;
    }

    /**
     * Records the name a widget has been described under, which is the one it is addressed by from
     * then on.
     *
     * <p>{@link #isMainSashComposite} is structural, so it answers differently once the first
     * part-stack arrives, and a perspective builds its sash containers empty and fills them. The
     * client subscribes to the name its description carried, so renaming one mid-life leaves it
     * listening on a channel nothing is addressed to.
     */
    static void describedAs(DartWidget impl, String name) {
        if (impl instanceof DartComposite) presented.put(impl, name);
    }

    private static final Map<DartWidget, String> presented =
            java.util.Collections.synchronizedMap(new java.util.WeakHashMap<>());

    private static final String E4_SASH_LAYOUT = "org.eclipse.e4.ui.workbench.renderers.swt.SashLayout";

    /**
     * Matched by class name, as e4 is not a dependency. Never through {@code toString()}: a layout's
     * may compute sizes (GroupLayout's does), and sizing names widgets, which lands back here.
     */
    private static boolean hasLayoutClass(Layout layout, String className) {
        return layout != null && className.equals(layout.getClass().getName());
    }

    private static boolean isSashLayout(Layout layout) {
        return hasLayoutClass(layout, E4_SASH_LAYOUT);
    }

    /** Whether {@code layout} is the e4 main window's, which marks the main Shell. */
    public static boolean isMainShellLayout(Layout layout) {
        return hasLayoutClass(layout, E4_TRIMMED_PART_LAYOUT);
    }

    private static boolean hasChildOfType(Control[] children, Class<?> type) {
        if (children == null) return false;
        for (Control child : children) if (type.isInstance(child)) return true;
        return false;
    }

    public static boolean isSwtCTabFolderBody(Class<?> clazz, Widget parent) {
        return Composite.class.isAssignableFrom(clazz) && parent instanceof CTabFolder && !(((CTabFolder) parent).getParent().getImpl() instanceof DartWidget);
    }

    /** Whether {@code control} is drawn in the main toolbar's row: it or an ancestor is that bar, on the top trim. */
    public static boolean inMainToolbar(Control control) {
        for (Control c = control; c != null; c = c.getParent()) {
            if (c.getImpl() instanceof DartMainToolbar) return trimSide(c.getParent(), c) != SWT.BOTTOM;
        }
        return false;
    }

    static boolean isCustomAncestor(Widget parentWidget) {
        // Common path stays pure instanceof (no reflection). Only a DartMainToolbar impl can be the top
        // trim, or the ambiguous first-horizontal that may actually be the bottom (status) trim — so we
        // confirm the real side via reflection only in that rare case, not for every ancestor.
        if (parentWidget instanceof Scrollable) { Scrollable parent = (Scrollable) parentWidget;
            while (parent != null) {
                if (parent.getImpl() instanceof DartMainToolbar
                        && trimSide(parent.getParent(), parent) == SWT.TOP)
                    return true; // descendant of the real main toolbar
                parent = parent.getImpl()._parent();
            }
        }
        return false;
    }

    private static boolean isAncestorOf(Widget parentWidget, Class<?> classType) {
        if (parentWidget instanceof Scrollable) { Scrollable parent = (Scrollable) parentWidget;
            while (parent != null) {
                if (classType.isInstance(parent.getImpl()))
                    return true;
                parent = parent.getImpl()._parent();
            }
        }
        return false;
    }

    public static IWidget getCompositeImpl(Composite parent, int style, Composite composite) {
        IWidget island = swingIslandFor(parent, style, composite);
        if (island != null) return island;
        // Route by the public class's simple name so Evolve stays EWT-agnostic:
        // an EWT-provided `EwtWidget` (split package) renders as an "EwtWidget" node.
        if ("EwtWidget".equals(composite.getClass().getSimpleName()))
            return new DartEwtWidget(parent, style, composite);
        int side = classifyTrimSide(parent);
        if (side == SWT.TOP && mainToolbarImpl == Impl.equo)
            return new DartMainToolbar(parent, style, composite);
        if (side == SWT.BOTTOM && statusBarImpl == Impl.equo)
            return new DartStatusBar(parent, style, composite);
        if ((side == SWT.LEFT || side == SWT.RIGHT) && sideBarImpl == Impl.equo)
            return new DartSideBar(parent, style, composite);
        if (mainCompositeImpl == Impl.equo && isMainComposite(Composite.class, parent)){
            return new DartMainComposite(parent, style, composite);
        }
        return new DartComposite(parent, style, composite);
    }

    /** The island {@code SWT_AWT.new_Frame} mounts a Swing mirror in, routed by its type; null otherwise. */
    static IWidget swingIslandFor(Composite parent, int style, Composite composite) {
        return composite instanceof SwingIsland ? new DartSwingIsland(parent, style, composite) : null;
    }

    /**
     * Whether swing-evolve's engine owns this JVM's AWT, detected by its classes being loadable:
     * {@code swt_native} compiles against nothing of it.
     */
    public static boolean hasSwingEngine() {
        return SwingEngine.PRESENT;
    }

    /** A class of swing-evolve's engine, or null when it is not loadable. */
    public static Class<?> swingEngineClass(String name) {
        try {
            return Class.forName(name);
        } catch (ClassNotFoundException | LinkageError e) {
            return null;
        }
    }

    private static final class SwingEngine {
        static final boolean PRESENT = swingEngineClass("dev.equo.swing.engine.Engine") != null
                && swingEngineClass("dev.equo.swing.bridge.comm.CommService") != null;
    }

    private static final String EDITOR_CLASS = "org.eclipse.ui.texteditor.AbstractTextEditor";

    private static boolean isEditor(Class<?> clazz) {
        return (clazz == StyledText.class || clazz.getSimpleName().equals("StyledTextRenderer")) &&
                isInStackTrace(EDITOR_CLASS);
    }

    private static boolean isInStackTrace(String className) {
        return isInStackTrace(className, null);
    }

    /**
     * Hosts a Swing scene on the Flutter surface. SWT_AWT calls this for a Dart-backed composite,
     * which has no native window for its own embedding to reparent a frame into — so when the bridge
     * cannot run here (see {@link Jdk9}) this fails the way SWT_AWT does on a JRE that cannot embed,
     * with the reason as the error's cause.
     */
    public static java.awt.Frame newSwingFrame(org.eclipse.swt.widgets.Composite parent) {
        if (Jdk9.SWING_HOST_NEW_FRAME == null) return swingUnavailable(Jdk9.swingHostFailure(false));
        try {
            return (java.awt.Frame) Jdk9.SWING_HOST_NEW_FRAME.invoke(null, parent);
        } catch (java.lang.reflect.InvocationTargetException e) {
            Throwable cause = e.getCause();
            if (cause instanceof RuntimeException) throw (RuntimeException) cause;
            if (cause instanceof Error) throw (Error) cause;
            throw new RuntimeException(cause);
        } catch (IllegalAccessException e) {
            return swingUnavailable(e);
        }
    }

    /** Throws SWT_AWT's error for a JRE that cannot embed; never returns. */
    private static java.awt.Frame swingUnavailable(Throwable cause) {
        SWT.error(SWT.ERROR_NOT_IMPLEMENTED, cause, " [Swing cannot be embedded here: the SWT Evolve "
                + "Swing bridge is not in this build or cannot run on this Java runtime]");
        return null;
    }

    private static boolean isInStackTrace(String className, String methodName) {
        return Jdk9.STACK_FRAMES.anyMatch(className, methodName);
    }

    private static final String E4_CLASS = "org.eclipse.e4.ui.workbench.renderers.swt.StackRenderer";
    private static final String E4_METHOD = "addTopRight";

    public static boolean isToolBar() {
        return isInStackTrace(E4_CLASS, E4_METHOD);
    }

    static String getId(Class<?> clazz, Composite parent) {
        String id = "";
        Class<?> idClass = clazz;
        Composite idParent = parent;
        Composite child = null;
        while (idClass != null) {
            String simpleName = idClass.getSimpleName();
            if (simpleName.isEmpty()) {
                String[] split = idClass.getName().split("\\.");
                simpleName = split[split.length-1];
            }
            int position;
            if (idParent == null || idParent.getChildren() == null) {
                if (child instanceof Shell) { Shell shell = (Shell) child;
                    if (isMainShellLayout(shell.getLayout())) {
                        position = 0; // Main Shell
                    } else {
                        position = -1;
                    }
                } else {
                    position = -1;
                }
            } else if (child == null) {
                position = idParent.getChildren().length + 1;
            } else {
                if (child instanceof Shell) {
                    position = indexOfChild(((Shell) idParent).getShells(), child);
                } else {
                    position = indexOfChild(idParent.getChildren(), child);
                }
            }
            id = "/" + simpleName + "/" + position + id;
            child = idParent;
            idClass = (idParent != null) ? idParent.getClass() : null;
            idParent = (idParent != null) ? idParent.getParent() : null;
        }
        return id;
    }

    private static int indexOfChild(Control[] children, Composite target) {
        for (int i = 0; i < children.length; i++) {
            if (children[i] == target) return i+1;
        }
        return -1;
    }

    static String getKey(Class<?> clazz) {
        return PROPERTY_PREFIX + clazz.getSimpleName();
    }

    private static ConfigFlags configFlags;

    /** The double-click time when none is configured: Win32's and Cocoa's default. */
    public static final int DOUBLE_CLICK_TIME_MS = 500;

    /** The hover and tooltip delay when none is configured: Cocoa SWT's getToolTipTime(). */
    public static final int HOVER_DELAY_MS = 560;

    /** How long the pointer rests before MouseHover and the tooltip, in milliseconds; Java and the client share it. */
    public static int hoverDelay() {
        int ms = getConfigFlags().hover_delay_ms;
        return ms > 0 ? ms : HOVER_DELAY_MS;
    }

    /** The double-click time both Java and the client use, in milliseconds. */
    public static int doubleClickTime() {
        int ms = getConfigFlags().double_click_timeout_ms;
        return ms > 0 ? ms : DOUBLE_CLICK_TIME_MS;
    }

    /**
     * Replaces the flags; a Display already running sends its client the new ones. They are every
     * session's default: one session's own theme is picked with {@link #pickTheme(Display, String, String)}.
     */
    public static synchronized ConfigFlags setConfigFlags(ConfigFlags flags) {
        configFlags = flags;
        flagsChanges++;
        return configFlags;
    }

    /** The locale numbers and dates are written in on desktop, where the JVM serves a single user. */
    public static java.util.Locale formatLocale() {
        return java.util.Locale.getDefault(java.util.Locale.Category.FORMAT);
    }

    /**
     * The language tag of the locale a POSIX process writes dates in, as GTK's calendar does:
     * {@code LC_ALL}, else {@code LC_TIME}, else {@code LANG}, each without its encoding or modifier
     * ({@code de_DE.UTF-8} is {@code de-DE}). The C locale, or none, is {@code en-US}.
     */
    public static String posixTimeLocaleTag(String lcAll, String lcTime, String lang) {
        String name = firstSet(lcAll, lcTime, lang);
        if (name == null)
            return "en-US";
        name = name.split("[.@]", 2)[0];
        if (name.isEmpty() || name.equals("C") || name.equals("POSIX"))
            return "en-US";
        return name.replace('_', '-');
    }

    private static String firstSet(String... values) {
        for (String value : values) {
            if (value != null && !value.isEmpty())
                return value;
        }
        return null;
    }

    /**
     * A relative {@code assets_path} that names a folder beside the launcher's ini, absolute; any
     * other is kept, and a relative one is then read from the working directory. The folder ships
     * with the application, while the working directory is wherever the process started: {@code /}
     * for a macOS application opened from the Finder. {@code home} is the launcher's folder as a
     * URI ({@code eclipse.home.location}), or null outside an Eclipse application.
     */
    static String resolveAssetsPath(String assetsPath, String home) {
        if (assetsPath == null || assetsPath.trim().isEmpty()) return assetsPath;
        java.io.File path = new java.io.File(assetsPath.replace("\"", ""));
        if (path.isAbsolute() || home == null) return assetsPath;
        try {
            java.io.File beside = new java.io.File(new java.io.File(java.net.URI.create(home.replace(" ", "%20"))), path.getPath());
            return beside.isDirectory() ? beside.getPath() : assetsPath;
        } catch (IllegalArgumentException e) {
            return assetsPath;
        }
    }

    /** Whether {@code product} is an Eclipse IDE: an EPP package, the SDK or the Platform. */
    public static boolean isEclipseIde(String product) {
        return product != null && (product.startsWith("org.eclipse.epp.package.")
                || product.equals("org.eclipse.sdk.ide") || product.equals("org.eclipse.platform.ide"));
    }

    public static ConfigFlags getConfigFlags() {
        if (configFlags == null) {
            configFlags = new ConfigFlags();
            configFlags.ctabfolder_visible_controls = Boolean.getBoolean("swt.evolve.ctabfolder_visible_controls");
            configFlags.ctabfolder_topright_auto_hide = Boolean.parseBoolean(System.getProperty("swt.evolve.ctabfolder_topright_auto_hide", "true"));
            configFlags.ctabfolder_tab_scroll = Boolean.parseBoolean(System.getProperty("swt.evolve.ctabfolder_tab_scroll", "true"));
            configFlags.disable_pill_tabs = Boolean.getBoolean("swt.evolve.disable_pill_tabs");
            configFlags.translucent_window = Boolean.getBoolean("swt.evolve.translucent_window");
            configFlags.disable_appearance_toggles = Boolean.getBoolean("swt.evolve.disable_appearance_toggles");
            configFlags.image_disable_icons_replacement = Boolean.getBoolean("swt.evolve.image_disable_icons_replacement");
            configFlags.assets_path = resolveAssetsPath(System.getProperty("swt.evolve.assets_path"), System.getProperty("eclipse.home.location"));
            configFlags.disable_evolve_icons = Boolean.getBoolean("swt.evolve.disable_evolve_icons");
            configFlags.gc_icons_replacement = Boolean.parseBoolean(System.getProperty("swt.evolve.gc_icons_replacement", "true"));
            // Evolve's theme is the source of colors and fonts; an application that wants its own
            // (an e4 CSS stylesheet reaches SWT only through setBackground/setForeground/setFont)
            // opts in with these two switches. Off unless asked for, whatever theme the workspace
            // names.
            configFlags.use_swt_colors = Boolean.getBoolean("swt.use_swt_colors");
            // Drops the colors an application paints with in Canvas/GC drawing, so the theme
            // colors it instead. Off by default; use_swt_colors wins over it.
            configFlags.disable_swt_canvas_colors = Boolean.getBoolean("swt.evolve.disable_swt_canvas_colors");
            configFlags.disable_swt_canvas_colors_by_class = booleansByClassFromProperties(DISABLE_SWT_CANVAS_COLORS_BY_CLASS);
            // A themed canvas keeps the hue of the application's saturated fills unless turned off.
            configFlags.canvas_keep_data_colors = Boolean.parseBoolean(System.getProperty("swt.evolve.canvas_keep_data_colors", "true"));
            configFlags.canvas_keep_data_colors_by_class = booleansByClassFromProperties(CANVAS_KEEP_DATA_COLORS_BY_CLASS);
            configFlags.menu_in_status_bar = Boolean.parseBoolean(System.getProperty("swt.evolve.menu_in_status_bar", "true"));
            configFlags.canvas_hover_fills_by_class = fillsByClassFromProperties(CANVAS_HOVER_FILLS_BY_CLASS);
            configFlags.canvas_selection_fills_by_class = fillsByClassFromProperties(CANVAS_SELECTION_FILLS_BY_CLASS);
            // Drops what an application paints over a control through its GC, keeping only what the
            // control draws for itself: -Dswt.evolve.disable_control_gc_overlay=true
            configFlags.disable_control_gc_overlay = Boolean.getBoolean("swt.evolve.disable_control_gc_overlay");
            configFlags.use_swt_fonts = Boolean.getBoolean("swt.use_swt_fonts");
            configFlags.use_swt_border = Boolean.getBoolean("swt.use_swt_border");
            configFlags.use_swt_font_colors = optionalBoolean(System.getProperty(USE_SWT_FONT_COLORS));
            configFlags.use_swt_font_colors_by_widget = fontColorsByWidgetFromProperties();
            configFlags.preserve_icon_colors = Boolean.parseBoolean(System.getProperty("swt.evolve.preserve_icon_colors", "false"));
            // Toolbar icons and table cells grow under the pointer by default; opt out to render
            // like native SWT:  -Dswt.evolve.disable_hover_zoom=true
            configFlags.disable_hover_zoom = Boolean.getBoolean("swt.evolve.disable_hover_zoom");
            //   -Dswt.evolve.custom_tooltip=true   -Dswt.evolve.notification_popup=true
            configFlags.custom_tooltip = Boolean.getBoolean("swt.evolve.custom_tooltip");
            configFlags.notification_popup = Boolean.getBoolean("swt.evolve.notification_popup");
            configFlags.modern_dialogs = Boolean.parseBoolean(System.getProperty("swt.evolve.modern_dialogs", "true"));
            configFlags.dialog_presentation = System.getProperty("swt.evolve.dialog_presentation");
            String focusIndicators = System.getProperty("swt.evolve.focus_indicators");
            configFlags.focus_indicators = focusIndicators == null || focusIndicators.trim().isEmpty()
                    ? null
                    : Boolean.parseBoolean(focusIndicators.trim());
            configFlags.show_scaling_control = Boolean.getBoolean("swt.evolve.show_scaling_control");
            configFlags.decorations_align = DecorationsAlign.fromString(System.getProperty("swt.evolve.decorations_align", "vleft"));
            configFlags.print_move = Boolean.getBoolean("dev.equo.swt.printMove");
            // The variant the application defines, "dark" or "light": the flag, else the one its
            // workspace theme names. Null leaves it to the system the client runs on (see darkTheme).
            configFlags.force_theme = System.getProperty(FORCE_THEME);
            workspaceTheme = null;
            readWorkspaceTheme(configFlags);
            // Never null in a running app: some widgets draw differently without a theme name.
            configFlags.theme_name = System.getProperty("swt.evolve.theme_name", ConfigFlags.DEFAULT_THEME_NAME);
            // Client-Side Decorations: a single property selects placement and on/off
            //   -Ddev.equo.swt.csd=toolbar|overlay|floating  or =false to disable.
            // Defaults on for the two modes that own a frameless top-level window: "toolbar"
            // under the Chromium standalone, and under the desktop-native window of the Eclipse
            // IDE, whose MainToolbar hosts the controls in the title bar's row. Any other
            // desktop-native app gets "overlay", its own title strip, as it may have no
            // MainToolbar. Off everywhere else (embedded views, plain browser). Drives both the
            // frameless native window (launcher / native runner) and the Flutter controls.
            boolean chromiumMode = ConfigFlags.isChromiumMode();
            boolean desktopMode = ConfigFlags.isDesktopMode();
            String csdDefault = chromiumMode ? "toolbar"
                    : desktopMode ? (isEclipseIde(System.getProperty("eclipse.product")) ? "toolbar" : "overlay")
                    : "false";
            configFlags.csd_placement = System.getProperty(
                    "dev.equo.swt.csd", csdDefault).toLowerCase(java.util.Locale.ROOT);
            // OS picks the native control styling; override to test other platforms:
            //   -Ddev.equo.swt.csd.os=mac|windows|linux
            configFlags.csd_os = normalizeOs(System.getProperty("dev.equo.swt.csd.os", os));
            configFlags.push_button_margin = Integer.getInteger("swt.evolve.push_button_margin", 0);
            configFlags.transparent_menu_check_box = Boolean.getBoolean("swt.evolve.transparent_menu_check_box");
            configFlags.scale_vertical_minimum_at_top = Boolean.getBoolean("swt.evolve.scale_vertical_minimum_at_top");
            configFlags.ctabfolder_chevron_after_tabs = Boolean.getBoolean("swt.evolve.ctabfolder_chevron_after_tabs");
            configFlags.view_rails = Boolean.parseBoolean(System.getProperty("swt.evolve.view_rails",
                    String.valueOf(isEclipseIde(System.getProperty("eclipse.product")))));
            configFlags.view_rails_size = System.getProperty("swt.evolve.view_rails_size", "small");
            configFlags.gc_approximate_batching = !"false".equals(System.getProperty("swt.evolve.gc_approximate_batching"));
            configFlags.trim_drag_handles = Boolean.getBoolean("swt.evolve.trim_drag_handles");
            // Maximize behavior. "direct" (default) calls window.equo.maximize() from Dart —
            // the pure-Flutter demo proved the engine keeps input through it. "bounds" resizes
            // to the screen via setWindowBounds; "native"/"fullscreen" use host ops.
            //   -Ddev.equo.swt.csd.maximize=direct|bounds|native|fullscreen
            configFlags.csd_maximize = System.getProperty("dev.equo.swt.csd.maximize", "direct");
            // Double-click pairing window (ms): Display.getDoubleClickTime() answers it and the
            // client's DoubleTapDetectors pair clicks with it, so both sides agree. A test harness
            // whose synthetic click pairs land further apart than a real user's widens it.
            configFlags.double_click_timeout_ms = Integer.getInteger("swt.evolve.double_click_timeout_ms", DOUBLE_CLICK_TIME_MS);
            // Hover and tooltip delay (ms): MouseHover fires, and the tooltip shows, once the pointer
            // has rested this long. A test harness that waits for hovers shortens it.
            configFlags.hover_delay_ms = Integer.getInteger("swt.evolve.hover_delay_ms", HOVER_DELAY_MS);
            // Paints the CSD title bar a fixed colour, overriding whatever the theme would pick:
            //   -Ddev.equo.swt.csd.titlebar_color=RRGGBB (or AARRGGBB)
            // Unset lets the theme decide (its own title-bar colour, else the scheme surface).
            configFlags.csd_titlebar_color = System.getProperty("dev.equo.swt.csd.titlebar_color");
            for (ConfigFlagsDefaults defaults : ServiceLoader.load(ConfigFlagsDefaults.class, ConfigFlagsDefaults.class.getClassLoader()))
                defaults.apply(configFlags);
        }
        // Derived, not configured: it follows the rendering mode, which the desktop bridge sets
        // after the flags above are first read, so it is refreshed on every read.
        configFlags.system_menu_bar = systemMenuBar();
        // Likewise derived: before a Display exists this falls back to the host's own convention,
        // and reads the Display's DPI once there is one.
        configFlags.font_point_scale = FontMetricsUtil.rawDpiScale();
        // Also derived, and for the same reason: the client reports the monitor's zoom only once it
        // is up, and swt.autoScale is applied to it after these flags were first read.
        configFlags.ui_zoom = publishedUiZoom();
        // Read again only for a new format locale: the symbols are built anew on every look-up, and the
        // flags are read for every row a tree paints. A Locale keeps its language tag once built.
        java.util.Locale format = formatLocale();
        String tag = format.toLanguageTag();
        if (configFlags.decimal_separator == null || !tag.equals(configFlags.locale)) {
            configFlags.decimal_separator =
                    String.valueOf(java.text.DecimalFormatSymbols.getInstance(format).getDecimalSeparator());
            configFlags.locale = tag;
        }
        return configFlags;
    }

    /**
     * The monitor's own zoom, as the client reported it or, before that, as the window system told it
     * (Linux desktop only).
     *
     * <p>100 until one of them does, rather than "unknown": the scale has to be right for the
     * <em>first</em> measurement, not just eventually. Upstream {@code DPIUtil} makes the same
     * assumption — its {@code nativeDeviceZoom} starts at 100 and the whole autoscale calculation runs
     * off that — so this reads the zoom the same way SWT itself does before a display exists, and what
     * they tell only corrects it on a monitor that is not at 100 %.
     *
     * <p>Waiting for the report is not a safe default. A control that measures text while the scale
     * still reads 1.0 can cache the result for the rest of the run — {@code FormText} does, in
     * {@code TextSegment.computeTextFragments}, which measures every word once and never again —
     * and then lays those stale widths out inside a box that has since been divided by the zoom, so
     * the text wraps at about two thirds of the width it should.
     *
     * <p>Held as 0 until then, so the field also says whether the zoom is known; read it through
     * {@link #clientDeviceZoom()}.
     */
    private static volatile int clientDeviceZoom;

    /**
     * Listeners for {@link #uiScale()} settling on a new value. The client reports the monitor it is
     * on well after the widget tree is built, so anything that sized itself by the scale has to be
     * told when the real one arrives rather than reading it once at construction.
     */
    private static final java.util.List<Runnable> uiScaleListeners =
            new java.util.concurrent.CopyOnWriteArrayList<>();
    private static volatile double notifiedUiScale = 1.0;

    public static void addUiScaleListener(Runnable listener) {
        if (listener != null) uiScaleListeners.add(listener);
    }

    /** The monitor's zoom in percent; 100 until the client or the window system tells it. */
    public static int clientDeviceZoom() {
        int zoom = clientDeviceZoom;
        return zoom > 0 ? zoom : 100;
    }

    /**
     * The UI zoom the render side is told, in percent: {@link #uiZoom()} once the client or
     * the window system has told the monitor's zoom, 0 ("not known yet", drawn at 1.0) before that.
     *
     * <p>Until then {@link #uiZoom()} rests on the assumed 100 % monitor. Sent as is, it has
     * a HiDPI client draw at half size and measure its monitor at twice its size until the answer to
     * its report arrives, and a shell placed on that monitor meanwhile opens off screen.
     */
    public static int publishedUiZoom() {
        return clientDeviceZoom > 0 ? uiZoom() : 0;
    }

    /** Forgets the client's report, as before its first ClientReady. For tests. */
    public static void resetClientDeviceZoom() {
        clientDeviceZoom = 0;
    }

    /** Call once the client's zoom AND the UI zoom derived from it are both in place. */
    public static void setClientDeviceZoom(int zoom) {
        if (zoom > 0) clientDeviceZoom = zoom;
        double scale = uiScale();
        if (scale == notifiedUiScale) return;
        notifiedUiScale = scale;
        for (Runnable listener : uiScaleListeners) {
            try {
                listener.run();
            } catch (Throwable ignored) {
                // One listener failing must not stop the others from being told.
            }
        }
    }

    /**
     * The factor the render side draws the tree at: the {@linkplain #uiZoom() UI zoom} over the
     * monitor zoom the client draws at. 1.0 while the two agree or either is still unknown.
     *
     * <p>Kept in step with the render side's own {@code swtUiScale()} by construction: both are
     * that same ratio. Read the monitor's zoom from what the client reported rather than from
     * {@code DPIUtil.getNativeDeviceZoom()}, which the older supported SWT versions do not have.
     */
    public static double uiScale() {
        return uiScaleFor(uiZoom(), clientDeviceZoom());
    }

    /**
     * The zoom the UI is drawn at, in percent: the one {@code swt.autoScale} derived from the
     * client's zoom.
     *
     * <p>Except in a browser tab whose application sets no {@code swt.autoScale}, where it is the
     * client's zoom itself. A browser's device pixel ratio includes the user's page zoom, and SWT's
     * default policy rounds it to a multiple of 100, which would undo any zoom between 75 % and 150 %.
     */
    public static int uiZoom() {
        boolean browserTab = !ConfigFlags.isDesktopMode() && !ConfigFlags.isChromiumMode();
        if (browserTab && System.getProperty("swt.autoScale") == null) return clientDeviceZoom();
        return DartWidget.swtDeviceZoom();
    }

    static double uiScaleFor(int uiZoom, int monitorZoom) {
        if (uiZoom <= 0 || monitorZoom <= 0) return 1.0;
        return uiZoom / (double) monitorZoom;
    }

    /**
     * An SWT coordinate in the render side's logical pixels, the units a native window is placed and
     * sized in. Java-side conversions go through this pair, so the scale is read in one place.
     */
    public static int swtToLogical(int swt) {
        return (int) Math.round(swt * uiScale());
    }

    /** A coordinate in the render side's logical pixels, in SWT units: the inverse of {@link #swtToLogical}. */
    public static int logicalToSwt(int logical) {
        return (int) Math.round(logical / uiScale());
    }

    /**
     * Device pixels per SWT coordinate — how many pixels an off-screen buffer needs per unit the
     * application draws in.
     *
     * <p>Not {@link #uiScale()}: that is only the part of the magnification the render side applies
     * on top of the monitor. A coordinate travels through both — the tree is scaled by the UI zoom
     * over the monitor zoom, and the result is then rasterized at the monitor zoom — so the two
     * cancel down to the UI zoom alone. The distinction is invisible on a monitor at 100 %, where
     * the two are equal, and is the difference between a crisp and a soft double buffer on any
     * other one.
     */
    public static double rasterScale() {
        return rasterScaleFor(uiZoom());
    }

    static double rasterScaleFor(int uiZoom) {
        return uiZoom > 0 ? uiZoom / 100.0 : 1.0;
    }

    /**
     * Whether the Shell's menu bar goes to the OS menu bar instead of being drawn in the window.
     * macOS is the only platform with one, and it is ours only where this process owns the window
     * it belongs to: the native window and the Chromium standalone one. In a plain browser tab that
     * bar is the browser's. Override with {@code -Ddev.equo.swt.systemMenuBar=true|false}.
     */
    private static boolean systemMenuBar() {
        String override = System.getProperty("dev.equo.swt.systemMenuBar");
        if (override != null)
            return Boolean.parseBoolean(override);
        return (ConfigFlags.isDesktopMode() || ConfigFlags.isChromiumMode())
                && "mac".equals(normalizeOs(System.getProperty("os.name")));
    }

    /** Maps a raw {@code os.name} to the CSD styling key the Flutter side understands. */
    private static String normalizeOs(String osName) {
        String n = osName == null ? "" : osName.toLowerCase(java.util.Locale.ROOT);
        if (n.startsWith("mac") || n.contains("darwin")) return "mac";
        if (n.startsWith("win")) return "windows";
        return "linux";
    }

    static final String USE_SWT_FONT_COLORS = "swt.use_swt_font_colors";
    static final String USE_SWT_FONT_COLORS_BY_WIDGET = "swt.evolve.use_swt_font_colors_";

    static final String DISABLE_SWT_CANVAS_COLORS_BY_CLASS = "swt.evolve.disable_swt_canvas_colors_";
    static final String CANVAS_KEEP_DATA_COLORS_BY_CLASS = "swt.evolve.canvas_keep_data_colors_";

    /**
     * {@code -D<prefix><fully.qualified.Class>=true|false}, keyed by the class name as written:
     * unlike the per-widget flags, the key is the application's own class.
     */
    static Map<String, Boolean> booleansByClassFromProperties(String prefix) {
        return byPrefix(prefix, Function.identity(), Config::optionalBoolean);
    }

    /**
     * {@code disable_swt_canvas_colors} for what a GC draws on: as set for the control's class or a
     * superclass of it or, failing that, for the nearest control containing it that is listed; null
     * when none is, which leaves the global flag to decide. Containers are matched so that a bare
     * Composite inside a listed control follows it. An Image gets null; a GC on one opened in a
     * Paint asks for the painting control instead ({@code GCHelper.initPaintContext}).
     */
    public static Boolean canvasColorsOverride(Drawable drawable) {
        return nearestListed(getConfigFlags().disable_swt_canvas_colors_by_class, drawable);
    }

    /** {@code canvas_keep_data_colors} for what a GC draws on, resolved like {@link #canvasColorsOverride}. */
    public static Boolean keepDataColorsOverride(Drawable drawable) {
        return nearestListed(getConfigFlags().canvas_keep_data_colors_by_class, drawable);
    }

    static final String CANVAS_HOVER_FILLS_BY_CLASS = "swt.evolve.canvas_hover_fills_";
    static final String CANVAS_SELECTION_FILLS_BY_CLASS = "swt.evolve.canvas_selection_fills_";

    /**
     * {@code -D<prefix><fully.qualified.Class>=RRGGBB,...}, keyed by the application's class name as
     * written: the colors that class fills a hover or a selection with, so a themed GC paints them
     * with the theme's color for that role.
     */
    static Map<String, RGB[]> fillsByClassFromProperties(String prefix) {
        return byPrefix(prefix, Function.identity(), Config::fillColors);
    }

    /** The hover fills for what a GC draws on, resolved like {@link #canvasColorsOverride}. */
    public static RGB[] canvasHoverFills(Drawable drawable) {
        return nearestListed(getConfigFlags().canvas_hover_fills_by_class, drawable);
    }

    /** The selection fills for what a GC draws on, resolved like {@link #canvasColorsOverride}. */
    public static RGB[] canvasSelectionFills(Drawable drawable) {
        return nearestListed(getConfigFlags().canvas_selection_fills_by_class, drawable);
    }

    /** The six-digit colors (an optional {@code #} before each) of a comma-separated list; null when none is. */
    static RGB[] fillColors(String value) {
        if (value == null) return null;
        ArrayList<RGB> colors = new ArrayList<>();
        for (String entry : value.split(",")) {
            String hex = entry.trim();
            if (hex.startsWith("#")) hex = hex.substring(1);
            if (!hex.matches("[0-9a-fA-F]{6}")) continue;
            int rgb = Integer.parseInt(hex, 16);
            colors.add(new RGB(rgb >> 16 & 0xFF, rgb >> 8 & 0xFF, rgb & 0xFF));
        }
        return colors.isEmpty() ? null : colors.toArray(new RGB[0]);
    }

    private static <T> T nearestListed(Map<String, T> byClass, Drawable drawable) {
        if (byClass == null || byClass.isEmpty() || !(drawable instanceof Control)) return null;
        for (Control c = (Control) drawable; c != null && !c.isDisposed(); c = c.getParent()) {
            for (Class<?> type = c.getClass(); type != null; type = type.getSuperclass()) {
                T value = byClass.get(type.getName());
                if (value != null) return value;
            }
        }
        return null;
    }

    /** Null when unset or blank, so the flag can tell "not configured" from "false". */
    static Boolean optionalBoolean(String value) {
        return value == null || value.trim().isEmpty() ? null : Boolean.parseBoolean(value.trim());
    }

    /**
     * {@code -Dswt.evolve.use_swt_font_colors_<widget>=true|false}, keyed by the lower-case widget
     * name.
     */
    static Map<String, Boolean> fontColorsByWidgetFromProperties() {
        return byPrefix(USE_SWT_FONT_COLORS_BY_WIDGET, k -> k.toLowerCase(java.util.Locale.ROOT), Config::optionalBoolean);
    }

    /**
     * The system properties named {@code prefix<key>}, keyed by {@code keyOf} of the trimmed suffix;
     * a blank key or a value {@code parse} maps to null is left out. Null when nothing is left.
     */
    private static <T> Map<String, T> byPrefix(String prefix, Function<String, String> keyOf, Function<String, T> parse) {
        TreeMap<String, T> byKey = new TreeMap<>();
        for (String property : System.getProperties().stringPropertyNames()) {
            if (!property.startsWith(prefix)) continue;
            String key = keyOf.apply(property.substring(prefix.length()).trim());
            T value = parse.apply(System.getProperty(property));
            if (!key.isEmpty() && value != null) byKey.put(key, value);
        }
        return byKey.isEmpty() ? null : byKey;
    }

    static String getSwtBaseClassName(Class<?> clazz) {
        Class<?> target = clazz;

        if (clazz.isAnonymousClass())
            target = clazz.getSuperclass();
        while (target.getSuperclass() != null) {
            String pkg = Java8.packageName(target);
            if (pkg.startsWith("org.eclipse.swt.widgets") ||
                    pkg.startsWith("org.eclipse.swt.custom")) {
                break;
            }
            target = target.getSuperclass();
        }
        return target.getSimpleName();
    }

    static {
        try { CrashReporter.init(); } catch (Throwable t) {
            System.err.println("[CrashReporter] Failed to initialize: " + t);
        }
    }

    public static String asString() {
        StringBuilder buffer = new StringBuilder("=== CONFIG ===");
        buffer.append("defaultImpl=").append(defaultImpl).append("\n");
        buffer.append("mainToolbarImpl=").append(mainToolbarImpl).append("\n");
        buffer.append("sideBarImpl=").append(sideBarImpl).append("\n");
        buffer.append("statusBarImpl=").append(statusBarImpl).append("\n");
        buffer.append("mainCompositeImpl=").append(mainCompositeImpl).append("\n");
        System.getProperties().forEach((k, v) -> {
            if (k.toString().startsWith(PROPERTY_PREFIX))
                buffer.append(k).append("=").append(v).append("\n");
        });
        return buffer.toString();
    }

    public static boolean isDebug() {
        return debug;
    }

    private static volatile java.lang.reflect.Method systemDarkThemeMethod;
    private static volatile boolean systemDarkThemeLookedUp;

    static final String FORCE_THEME = "swt.evolve.force_theme";

    /** The workspace the theme was last read from, and the variant read there: the JVM's, like the flags. */
    private static String workspaceThemeArea;
    private static String workspaceTheme;
    /** How many times the flags changed while the application ran; each Display counts the ones it has followed. */
    private static int flagsChanges;

    /**
     * How many times the flags have changed while the application ran: a workspace that changed the
     * theme, or {@link #setConfigFlags}. An Eclipse IDE started without {@code -data} chooses its
     * workspace after its Display starts, past the first read of the flags. A Display that sees this
     * count move sends its client the flags again and follows their theme.
     */
    public static synchronized int flagsChanges() {
        followWorkspace();
        return flagsChanges;
    }

    /** Takes the variant of a workspace that appeared since the last read. */
    private static synchronized void followWorkspace() {
        ConfigFlags flags = getConfigFlags();
        String area = EclipseWorkspaceTheme.instanceArea();
        if (area == null || area.equals(workspaceThemeArea)) return;
        String before = flags.force_theme;
        readWorkspaceTheme(flags);
        if (!java.util.Objects.equals(before, flags.force_theme)) flagsChanges++;
    }

    /** The flag outranks the workspace, and so does a theme a {@link ConfigFlagsDefaults} chose. */
    private static void readWorkspaceTheme(ConfigFlags flags) {
        workspaceThemeArea = EclipseWorkspaceTheme.instanceArea();
        if (System.getProperty(FORCE_THEME) != null || !java.util.Objects.equals(flags.force_theme, workspaceTheme)) return;
        workspaceTheme = EclipseWorkspaceTheme.detect();
        flags.force_theme = workspaceTheme;
    }

    /** "dark" or "light" for a value naming one, in any case; null for anything else. */
    static String themeVariant(String value) {
        if (value == null) return null;
        String variant = value.trim().toLowerCase(java.util.Locale.ROOT);
        return "dark".equals(variant) || "light".equals(variant) ? variant : null;
    }

    /** The theme the application defines, "dark" or "light"; null when it defines none. */
    public static String appTheme() {
        // Colours an application reads as soon as its workspace is chosen take that workspace's theme.
        followWorkspace();
        return themeVariant(getConfigFlags().force_theme);
    }

    /**
     * The theme {@code system}'s session paints in, "dark" or "light": the one its user picked, else
     * the application's, which is its ground's where it paints its own colours
     * ({@link #followAppGround}); null when neither names one. A pick belongs to its session alone.
     */
    public static String sessionTheme(SystemAppearance system) {
        String app = appTheme();
        return system != null ? themeVariant(system.themeFlag(SystemAppearance.FORCE_THEME, app)) : app;
    }

    /**
     * "light" or "dark" for a colour an application fills a ground with: light from an HSL lightness of
     * one half up ({@code #808080} is light, {@code #7F7F7F} dark). Null for a saturated one, which is
     * a band or an accent, not a ground; the chroma threshold is the client's.
     */
    static String groundVariant(RGB rgb) {
        int max = Math.max(rgb.red, Math.max(rgb.green, rgb.blue));
        int min = Math.min(rgb.red, Math.min(rgb.green, rgb.blue));
        if (max - min > 0.2 * 255) return null;
        return max + min >= 255 ? "light" : "dark";
    }

    /**
     * Follows {@code ground}, a colour of the application's own set on a shell or on a composite
     * directly in one, as the variant {@code display}'s session paints while {@code use_swt_colors} has it paint
     * the application's colours: the controls the application left uncoloured then take the defaults of
     * the variant its ground is of, and read on it. The first ground stands for the session
     * ({@link SystemAppearance#followGround}); a pick its user makes still outranks it. Nothing happens
     * without the flag.
     */
    public static void followAppGround(Display display, RGB ground) {
        if (!getConfigFlags().use_swt_colors) return;
        SystemAppearance appearance = ThemedSystemColors.appearanceOf(display);
        String variant = groundVariant(ground);
        if (appearance == null || variant == null) return;
        String painted = paintedVariant(appearance);
        if (!appearance.followGround(variant) || variant.equals(painted)) return;
        // Off the setter's own call, as a pick's follow is: the system colours and every control
        // coloured from them move, and the client is told, once the application's own call is done.
        display.asyncExec(() -> {
            ThemedSystemColors.followVariant(display);
            if (!display.isDisposed()) tellClient(display);
        });
    }

    /** Sends {@code display}'s client the flags its session paints with ({@link #clientProperties}). */
    static void tellClient(Display display) {
        FlutterBridge bridge = ((DartDisplay) display.getImpl()).getDisplayBridge();
        if (bridge != null) bridge.broadcastSwtEvolveProperties();
    }

    /** The named theme {@code system}'s session paints in: the one its user picked, else the application's. */
    public static String themeName(SystemAppearance system) {
        String app = getConfigFlags().theme_name;
        return system != null ? system.themeFlag(SystemAppearance.THEME_NAME, app) : app;
    }

    /** The named theme the current thread's Display paints: its session's pick, else the application's. */
    public static String currentThemeName() {
        return themeName(ThemedSystemColors.appearanceOf(Display.getCurrent()));
    }

    /**
     * Whether Evolve paints dark. The session's theme prevails ({@link #sessionTheme}); without one,
     * the system decides: {@code system}, the appearance a Display's client reports, or null where
     * there is no Display to ask. Light when nothing answers, as native SWT is.
     */
    public static boolean darkTheme(SystemAppearance system) {
        String theme = sessionTheme(system);
        if (theme == null) theme = (system != null ? system : new SystemAppearance()).get();
        return "dark".equals(theme);
    }

    /**
     * The theme a new client window opens in: the application's, else the one this Display's client
     * reported, else {@code "system"}, which the client resolves against its own appearance.
     */
    public static String windowTheme(SystemAppearance system) {
        String theme = sessionTheme(system);
        if (theme == null && system != null) theme = system.reported();
        return theme != null ? theme : "system";
    }

    /**
     * The flags {@code system}'s Display sends its clients: {@link #sessionFlags}, with the theme the
     * session paints or its first client reported, so a client on a system of the other variant paints
     * the theme the application chose its colours for. A copy only when they differ: the global flags
     * serve every session.
     */
    public static ConfigFlags clientProperties(SystemAppearance system) {
        ConfigFlags flags = sessionFlags(system);
        String theme = windowTheme(system);
        if ("system".equals(theme) || theme.equals(flags.force_theme)) return flags;
        ConfigFlags forSession = flags.copy();
        forSession.force_theme = theme;
        return forSession;
    }

    /**
     * The flags of {@code system}'s session: the application's, with the theme its user picked, the
     * variant of the application's own ground ({@link #followAppGround}) and, once a pick left the
     * variant the application chose its colours for, that variant. The Display's own record carries
     * them to the client. A copy only when they differ: the global flags serve every session.
     */
    public static ConfigFlags sessionFlags(SystemAppearance system) {
        ConfigFlags flags = getConfigFlags();
        return withAppVariant(system != null ? system.withPicks(flags) : flags, system);
    }

    /**
     * The theme flags in force on {@code display}, for code that follows the theme: the application's,
     * with what its session's user picked, and {@code force_theme} the variant it paints, "dark" or
     * "light". A pick changes neither {@link #getConfigFlags} nor the {@code swt.evolve.*} properties,
     * which every session shares. A copy; a variant pick sends the Display {@code SWT.Settings}.
     */
    public static ConfigFlags themeFlags(Display display) {
        SystemAppearance system = ThemedSystemColors.appearanceOf(display);
        ConfigFlags flags = sessionFlags(system).copy();
        flags.force_theme = paintedVariant(system);
        return flags;
    }

    /** "dark" or "light": the variant {@code system}'s session paints ({@link #darkTheme}). */
    public static String paintedVariant(SystemAppearance system) {
        return darkTheme(system) ? "dark" : "light";
    }

    /**
     * Picks {@code value} for theme flag {@code flag} ("force_theme", "theme_name" or "theme_color") on
     * {@code display} alone, as its user's pick on the toolbar palette does; an empty or null value
     * clears it. The application's runtime counterpart of that pick: {@link #setConfigFlags} changes
     * every session's default instead. Returns whether the theme in force there changed.
     */
    public static boolean pickTheme(Display display, String flag, String value) {
        ConfigFlags picked = new ConfigFlags();
        String set = value == null ? "" : value;
        switch (flag) {
            case SystemAppearance.FORCE_THEME: picked.force_theme = set; break;
            case SystemAppearance.THEME_NAME: picked.theme_name = set; break;
            case SystemAppearance.THEME_COLOR: picked.theme_color = set; break;
            default: throw new IllegalArgumentException("not a theme flag: " + flag);
        }
        return pickTheme(display, picked, (d, variant, done) -> done.run(), () -> tellClient(display));
    }

    /** Moves what else follows a session's light/dark variant, then runs {@code done}: on the UI thread, once. */
    public interface VariantSync {
        void sync(Display display, String variant, Runnable done);
    }

    /**
     * Picks the theme flags {@code picked} sets (null leaves one as it is, empty clears it) on
     * {@code display} alone. When that changed the theme in force there, the Display's system colours
     * and the controls coloured from them follow, it is sent {@code SWT.Settings}, and {@code echo}
     * tells its client: after {@code sync} and the colours have moved for a variant pick, so the client
     * shows the switch in one step; at once for a name or colour pick. Returns whether anything changed.
     */
    public static boolean pickTheme(Display display, ConfigFlags picked, VariantSync sync, Runnable echo) {
        SystemAppearance appearance = ThemedSystemColors.appearanceOf(display);
        if (appearance == null) throw new IllegalArgumentException("not an Evolve Display: " + display);
        String painted = paintedVariant(appearance);
        java.util.Set<String> changed = appearance.applyPicks(getConfigFlags(), picked);
        if (changed.isEmpty()) return false;
        boolean variantChanged = changed.contains(SystemAppearance.FORCE_THEME);
        if (variantChanged) appearance.leaveVariant(painted);
        String variant = sessionTheme(appearance);
        Runnable follow = variantChanged ? () -> {
            // The echo goes once both the variant's own sync and the system colours have moved,
            // whichever ends last; both run on the UI thread.
            int[] moving = {2};
            Runnable moved = () -> {
                if (--moving[0] > 0) return;
                if (!display.isDisposed()) display.asyncExec(echo);
                else echo.run();
            };
            try {
                sync.sync(display, variant, moved);
                ThemedSystemColors.followVariant(display);
            } finally {
                moved.run();
            }
        } : () -> ThemedSystemColors.followVariant(display);
        if (!variantChanged) echo.run();
        try {
            if (!display.isDisposed()) {
                display.asyncExec(follow);
                return true;
            }
        } catch (org.eclipse.swt.SWTException disposed) {
            // disposed between the check and asyncExec
        }
        if (variantChanged) echo.run();
        return true;
    }

    /** {@code flags} with the variant {@code system}'s application chose its colours for, in a copy; as given when there is none. */
    public static ConfigFlags withAppVariant(ConfigFlags flags, SystemAppearance system) {
        String appVariant = system != null ? system.appVariant() : null;
        if (appVariant == null) return flags;
        ConfigFlags forSession = flags.copy();
        forSession.app_variant = appVariant;
        return forSession;
    }

    /**
     * Whether the system theme is dark. {@code Display.isSystemDarkTheme()} is SWT API from 3.112;
     * an older release has no notion of a system theme, so the theme Evolve paints is the only answer
     * there is. Looked up reflectively because this class compiles against every
     * release, and resolving it eagerly would load {@code Display} during this class' own init.
     */
    public static boolean systemDarkTheme() {
        if (!systemDarkThemeLookedUp) {
            try {
                systemDarkThemeMethod = Display.class.getMethod("isSystemDarkTheme");
            } catch (NoSuchMethodException e) {
                systemDarkThemeMethod = null;
            }
            systemDarkThemeLookedUp = true;
        }
        java.lang.reflect.Method m = systemDarkThemeMethod;
        if (m != null) {
            try {
                return (Boolean) m.invoke(null);
            } catch (ReflectiveOperationException e) {
                // fall through to the painted theme
            }
        }
        return darkTheme(null);
    }

    /**
     * Whether the widget/list system colors use the dark scheme. A dark theme makes them dark, the
     * way a dark desktop does natively: an application that colors its own widgets from this palette
     * — Eclipse Forms takes its container background from {@code COLOR_LIST_BACKGROUND} — has to be
     * handed the scheme the theme actually paints in, or it colors them for the other one.
     * <p>
     * {@code darkTheme} is the theme the Display paints in ({@link #darkTheme}): the system's appearance
     * already counts there when the application defines no theme, and only there, so a theme forced
     * against the desktop keeps its own scheme.
     * <p>
     * An application that mixes them with fixed colors such as {@code COLOR_WHITE}, and so needs one
     * light scheme under a dark theme, keeps them light with {@code -Dswt.evolve.system_colors=light}.
     */
    public static boolean systemColorsAreDark(boolean darkTheme) {
        ConfigFlags flags = getConfigFlags();
        if (!darkTheme || flags.use_swt_colors)
            return false;
        if (flags.disable_swt_canvas_colors)
            return true;
        return !"light".equalsIgnoreCase(System.getProperty("swt.evolve.system_colors"));
    }

}
