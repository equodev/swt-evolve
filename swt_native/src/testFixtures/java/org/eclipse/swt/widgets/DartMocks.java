package org.eclipse.swt.widgets;

import dev.equo.swt.MockFlutterBridge;
import org.eclipse.swt.graphics.Color;
import org.eclipse.swt.graphics.Cursor;
import org.eclipse.swt.graphics.DartFont;
import org.eclipse.swt.graphics.Font;
import org.eclipse.swt.graphics.Point;
import org.eclipse.swt.graphics.Rectangle;

import java.lang.reflect.Field;
import java.util.HashMap;
import java.util.Map;

import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

/**
 * Pure-Flutter counterpart of {@code org.eclipse.swt.widgets.Mocks.swtShell()}/{@code swtDisplay()}
 * for the native/web backend, where there is no {@code Swt*} implementation at all — every widget,
 * including Display and Shell themselves, is Dart-backed. Mocks {@link DartShell}/{@link DartDisplay}
 * the same way the embedded suite mocks {@code SwtShell}/{@code SwtDisplay}, so a size test needs no
 * real renderer just to host a widget under measurement.
 *
 * <p>Unlike {@code org.eclipse.swt.widgets.Mocks} (which compiles per-OS against the embedded
 * backend's {@code Swt*} classes and therefore needs reflection to paper over per-OS method-name
 * differences), {@code DartShell}/{@code DartDisplay} are a single shared implementation
 * ({@code src/native/java}) across every native/web flavor, so the stubs below are plain Mockito.
 */
public class DartMocks {

    private static Display display;

    public static Shell dartShell() {
        return dartShell(dartDisplay());
    }

    public static Shell dartShell(Display display) {
        Shell shell = mock(Shell.class);
        DartShell dartShell = mock(DartShell.class);
        when(shell.getImpl()).thenReturn(dartShell);
        dartShell.display = display;
        when(shell.getDisplay()).thenReturn(display);
        when(shell.getShell()).thenReturn(shell);
        when(shell.isEnabled()).thenReturn(true);
        // Anything walking up a control's parents to accumulate an offset reaches this Shell and
        // reads its bounds: the Shell is Dart-backed here too, so the walk has no Swt ancestor to
        // stop at. The origin keeps it contributing nothing to the offset.
        when(shell.getBounds()).thenReturn(new Rectangle(0, 0, 800, 600));
        Color bg = new Color(display, red(), green(), blue());
        when(shell.getBackground()).thenReturn(bg);
        when(dartShell.getBackgroundColor()).thenReturn(bg);
        when(dartShell._display()).thenCallRealMethod();
        when(dartShell._getChildren()).thenReturn(new Control[0]);
        when(dartShell.menuShell()).thenReturn((Decorations) shell);
        when(dartShell.getShell()).thenReturn(shell);
        return shell;
    }

    /**
     * Gives {@code c} a value for each of the properties a fill through setters cannot reach: the
     * ones set by another object (cursor, menu, drag source, drop target), by the parent's
     * background mode, by the shell's default button, by what makes a control a Tab stop, or by the
     * client (a Combo's list, which only opens on a combo that is shown), or by an item (a Table's or
     * a Tree's first-column icon slot).
     */
    public static void fillUnsettable(Control c) {
        c.setCursor(new Cursor(c.getDisplay(), org.eclipse.swt.SWT.CURSOR_HAND));
        c.setMenu(new Menu(c));
        if (c.getBackgroundImage() == null)
            c.setBackgroundImage(new org.eclipse.swt.graphics.Image(c.getDisplay(), 4, 4));
        new org.eclipse.swt.dnd.DragSource(c, org.eclipse.swt.dnd.DND.DROP_COPY);
        new org.eclipse.swt.dnd.DropTarget(c, org.eclipse.swt.dnd.DND.DROP_COPY);
        Composite parent = c.getParent();
        if (parent != null && org.mockito.Mockito.mockingDetails(parent.getImpl()).isMock()) {
            when(parent.getImpl()._backgroundMode()).thenReturn(org.eclipse.swt.SWT.INHERIT_FORCE);
        } else if (parent != null) {
            parent.setBackgroundMode(org.eclipse.swt.SWT.INHERIT_FORCE);
        }
        ((DartControl) c.getImpl()).updateBackgroundMode();
        if (c instanceof Button b && c.getShell().getImpl() instanceof DartDecorations shell) {
            shell.defaultButton = b;
            shell.saveDefault = b;
        }
        // A key listener makes a canvas Composite a Tab stop, and a link makes a Link one.
        c.addListener(org.eclipse.swt.SWT.KeyDown, e -> { });
        if (c instanceof Link link)
            link.setText("<a>link</a>");
        if (c.getImpl() instanceof DartCombo combo)
            ComboHelper.listShownByFlutter(combo, true);
        if (c instanceof Table table)
            new TableItem(table, org.eclipse.swt.SWT.NONE).setImage(new org.eclipse.swt.graphics.Image(c.getDisplay(), 4, 4));
        if (c instanceof Tree tree)
            new TreeItem(tree, org.eclipse.swt.SWT.NONE).setImage(new org.eclipse.swt.graphics.Image(c.getDisplay(), 4, 4));
    }

    /**
     * Gives {@code w} what its setters take and no generator can build: a child of its host for a
     * Control setter, a new item of its host for an Item setter, and the first column's value for
     * an item's indexed setters. Also lifts a minimum off 0, which a random maximum would reject.
     */
    public static void fillReferences(Object w) throws ReflectiveOperationException {
        Composite host = hostOf(w);
        for (java.lang.reflect.Method m : w.getClass().getMethods()) {
            Class<?>[] p = m.getParameterTypes();
            if (!m.getName().startsWith("set") || m.getName().equals("setParent"))
                continue;
            if (p.length == 1 && host != null && Control.class.isAssignableFrom(p[0])
                    && p[0].isAssignableFrom(Composite.class)) {
                m.invoke(w, new Composite(host, org.eclipse.swt.SWT.NONE));
            } else if (p.length == 1 && host != null && Item.class.isAssignableFrom(p[0])
                    && !java.lang.reflect.Modifier.isAbstract(p[0].getModifiers())) {
                newItem(p[0], host);
                m.invoke(w, newItem(p[0], host)); // the second, so an index held for it is not 0
            } else if (p.length == 2 && p[0] == int.class && w instanceof Item) {
                Object v = sample(p[1]);
                if (v != null)
                    m.invoke(w, 0, v);
            }
        }
        liftMinimum(w);
    }

    private static Composite hostOf(Object w) throws ReflectiveOperationException {
        if (w instanceof Composite c)
            return c;
        if (w instanceof org.eclipse.swt.custom.ControlEditor e)
            return ((org.eclipse.swt.custom.DartControlEditor) e.getImpl())._parent();
        if (w instanceof Item && w.getClass().getMethod("getParent").invoke(w) instanceof Composite c)
            return c;
        return null;
    }

    private static Object newItem(Class<?> type, Composite host) throws ReflectiveOperationException {
        for (java.lang.reflect.Constructor<?> c : type.getConstructors()) {
            Class<?>[] p = c.getParameterTypes();
            if (p.length == 2 && p[0].isInstance(host) && p[1] == int.class)
                return c.newInstance(host, org.eclipse.swt.SWT.NONE);
        }
        throw new IllegalArgumentException("no " + type.getSimpleName() + "(" + host.getClass().getSimpleName() + ", int)");
    }

    private static Object sample(Class<?> type) {
        if (type == String.class)
            return "cell";
        if (type == Color.class)
            return new Color(Mocks.device(), 10, 20, 30);
        if (type == Font.class)
            return new Font(Mocks.device(), Mocks.fontData());
        if (type == org.eclipse.swt.graphics.Image.class)
            return new org.eclipse.swt.graphics.Image(Mocks.device(), 4, 4);
        return null;
    }

    private static void liftMinimum(Object w) throws ReflectiveOperationException {
        java.lang.reflect.Method getMinimum, getMaximum;
        try {
            getMinimum = w.getClass().getMethod("getMinimum");
            getMaximum = w.getClass().getMethod("getMaximum");
        } catch (NoSuchMethodException e) {
            return;
        }
        if ((int) getMinimum.invoke(w) != 0)
            return;
        if ((int) getMaximum.invoke(w) < 2)
            w.getClass().getMethod("setMaximum", int.class).invoke(w, 2);
        w.getClass().getMethod("setMinimum", int.class).invoke(w, 1);
    }

    public static Display dartDisplay() {
        if (display != null) {
            makeCurrent(display);
            return display;
        }
        // A real Display over a mock impl: every API call delegates to the impl, which takes the
        // stubs. A mock Display would make each getImpl() a mock call, and product code asks for it
        // on every Display.getCurrent() and widget colour.
        DartDisplay dartDisplay = mock(DartDisplay.class);
        dartDisplay.thread = Thread.currentThread();
        // The real setApi is what points the Display at its impl.
        org.mockito.Mockito.doCallRealMethod().when(dartDisplay).setApi(any());
        Display d = new SharedDisplay(dartDisplay);
        makeCurrent(d);
        stubBase(dartDisplay);
        systemColor = new Color(d, red(), green(), blue());
        cursor = mock(Cursor.class);
        monitor = mock(Monitor.class);
        when(monitor.getClientArea()).thenReturn(new Rectangle(0, 0, 1280, 720));
        defaultFont = new DartFont(d, "System", 14, org.eclipse.swt.SWT.NORMAL, null).getApi();
        stubShared(dartDisplay);
        setDeviceField(dartDisplay, "systemFont", defaultFont);
        setDeviceField(dartDisplay, "dpi", mock(Point.class));
        keepsData(d);

        display = d;
        return d;
    }

    /** The shared display: a real Display over a mock impl, not auto-scalable unless a test says so. */
    private static final class SharedDisplay extends Display {
        boolean autoScalable;

        SharedDisplay(DartDisplay impl) {
            super(impl);
        }

        // Not @Override: the oldest SWT releases have no Drawable.isAutoScalable.
        public boolean isAutoScalable() {
            return autoScalable;
        }
    }

    /** Whether the shared display scales images to the zoom, as a real one does; off until a test turns it on. */
    public static void autoScalable(boolean on) {
        ((SharedDisplay) dartDisplay()).autoScalable = on;
    }

    private static Color systemColor;
    private static Cursor cursor;
    private static Monitor monitor;
    private static Font defaultFont;

    /** What the display answers before anything it hands out exists. */
    private static void stubBase(DartDisplay dartDisplay) {
        // Widget.dispose() and every checkWidget() ask the display whether this is its thread; a
        // mock answers false and they raise ERROR_THREAD_INVALID_ACCESS instead of doing the work.
        when(dartDisplay.isValidThread()).thenReturn(true);
        when(dartDisplay.getDPI()).thenReturn(dev.equo.swt.FontMetricsUtil.screenDPI());
        when(dartDisplay.getThread()).thenCallRealMethod();
    }

    /** The colour, cursor, monitor and font the display hands out, built once. */
    private static void stubShared(DartDisplay dartDisplay) {
        when(dartDisplay.getSystemColor(anyInt())).thenReturn(systemColor);
        // A control with no colour of its own resolves one through defaultForeground(), which asks
        // the impl rather than the API. Unstubbed it answers null, and the control hands that to
        // whatever reads its handle.
        when(dartDisplay.getWidgetColor(anyInt())).thenReturn(systemColor);
        when(dartDisplay.getSystemCursor(anyInt())).thenReturn(cursor);
        when(dartDisplay.getMonitors()).thenReturn(new Monitor[] {monitor});
        when(dartDisplay.getSystemFont()).thenReturn(defaultFont);
    }

    /**
     * Puts the mock display back in the registry and back on {@code Default}, every time it is
     * handed out rather than only when it is built.
     *
     * <p>A renderer test that opens a real {@code Display} supersedes this one on purpose —
     * {@code checkDisplay} drops the same-thread entry so the new display can take the thread — and
     * disposes it at the end, leaving the thread with no current display at all. Anything asking
     * {@code Display.getCurrent()} afterwards (a {@code textExtent}, a font lookup) then reads null
     * or a real font instead of the mock's, which is how the suite passed one class at a time and
     * failed when run whole. Deregister first: {@code register} fills the first free slot and would
     * otherwise leave the same display in two of them.
     */
    private static void makeCurrent(Display d) {
        DartDisplay.deregister(d);
        DartDisplay.register(d);
        DartDisplay.Default = d;
    }

    /**
     * Returns the shared display to the state a test should find it in.
     *
     * <p>It outlives every test — the registry needs it to, see {@code Mocks} — so a test that
     * stubs it (a disposed display, say) or verifies a call on it is otherwise handing the next
     * test its leftovers: one {@code isDisposed() -> true} makes every later display disposed, and
     * accumulated invocations make any {@code verify} read another test's calls, and data set on it
     * would reach every later test.
     */
    static void resetDisplayState() {
        if (display == null) return;
        // Reset rather than stub over: Mockito keeps every stubbing and every call a mock receives,
        // and walks the stubbings on each call. Stubbed over before each test, the shared display
        // made every later call slower, and a Table or Tree, which sends an event per cell, minutes
        // slower by the end of a fork.
        DartDisplay impl = (DartDisplay) display.getImpl();
        org.mockito.Mockito.reset(impl);
        ((SharedDisplay) display).autoScalable = false;
        stubBase(impl);
        stubShared(impl);
        // What a display with no shells answers; a test that stubbed it otherwise must not leave a
        // later one disposing a shell against null.
        when(impl.getShells()).thenReturn(new Shell[0]);
        // Data set on it by one test must not reach the next: paint-ahead keeps its rows there.
        keepsData(display);
    }

    /**
     * Gives a display an empty data map of its own, which keeps what is set on it: on the display
     * when it is a mock, on its mock impl when it is the shared one, which hands every call there.
     */
    public static Display keepsData(Display d) {
        Map<String, Object> data = new HashMap<>();
        org.mockito.stubbing.Answer<Object> put = inv -> data.put(inv.getArgument(0), inv.getArgument(1));
        org.mockito.stubbing.Answer<Object> get = inv -> data.get(inv.<String>getArgument(0));
        if (org.mockito.Mockito.mockingDetails(d).isMock()) {
            doAnswer(put).when(d).setData(anyString(), any());
            doAnswer(get).when(d).getData(anyString());
        } else {
            doAnswer(put).when(d.getImpl()).setData(anyString(), any());
            doAnswer(get).when(d.getImpl()).getData(anyString());
        }
        return d;
    }

    /**
     * Gives {@code display}'s Tables and Trees compact rows until closed, as a Display created while
     * {@code useNativeItemHeight=false} does.
     */
    public static Restore compactRows(Display display) {
        DartDisplay impl = (DartDisplay) display.getImpl();
        boolean was = impl.compactRows;
        impl.compactRows = true;
        return () -> impl.compactRows = was;
    }

    /** Puts back what a test changed, in a try-with-resources. */
    public interface Restore extends AutoCloseable {
        @Override
        void close();
    }

    /** {@code Font systemFont}/{@code Point dpi} live on {@code DartDevice} (package
     *  {@code org.eclipse.swt.graphics}), package-private and thus inaccessible from here. */
    private static void setDeviceField(DartDisplay dartDisplay, String name, Object value) {
        try {
            Field field = org.eclipse.swt.graphics.DartDevice.class.getDeclaredField(name);
            field.setAccessible(true);
            field.set(dartDisplay, value);
        } catch (NoSuchFieldException | IllegalAccessException e) {
            throw new RuntimeException(e);
        }
    }

    /** Pure-Flutter counterpart of {@code Mocks.table()}, for {@code TableItemSizeTest} (a
     *  TableItem needs a Table to live in, not just a Shell). */
    public static Table dartTable() {
        Table w = mock(Table.class);
        DartTable impl = mock(DartTable.class);
        when(w.getImpl()).thenReturn(impl);
        when(impl.getBridge()).thenReturn(new MockFlutterBridge());
        // An item's first-column image marks the table's VTable dirty.
        when(impl.getValue()).thenCallRealMethod();
        Display display = dartDisplay();
        impl.display = display; // DartWidget's constructor reads parent.getImpl().display directly
        when(w.getDisplay()).thenReturn(display);
        when(impl._display()).thenReturn(display);
        // getText()/getImage() etc. treat a false checkData() as "disposed" (see DartTableItem);
        // real checkData() lazily fires SWT.SetData for VIRTUAL tables, irrelevant to a plain mock.
        when(impl.checkData(org.mockito.ArgumentMatchers.any())).thenReturn(true);
        return w;
    }

    /** Pure-Flutter counterpart of {@code dartTable()}, for {@code TreeItemSizeTest} (a
     *  TreeItem needs a Tree to live in, not just a Shell). */
    public static Tree dartTree() {
        Tree w = mock(Tree.class);
        DartTree impl = mock(DartTree.class);
        when(w.getImpl()).thenReturn(impl);
        when(impl.getBridge()).thenReturn(new MockFlutterBridge());
        // An item's first-column image marks the tree's VTree dirty.
        when(impl.getValue()).thenCallRealMethod();
        Display display = dartDisplay();
        impl.display = display; // DartWidget's constructor reads parent.getImpl().display directly
        when(w.getDisplay()).thenReturn(display);
        when(impl._display()).thenReturn(display);
        // getText()/getImage() etc. treat a false checkData() as "disposed" (see DartTreeItem);
        // real checkData() lazily fires SWT.SetData for VIRTUAL trees, irrelevant to a plain mock.
        when(impl.checkData(org.mockito.ArgumentMatchers.any())).thenReturn(true);
        return w;
    }

    public static int red() {
        return 10;
    }

    public static int green() {
        return 10;
    }

    public static int blue() {
        return 10;
    }
}
