package org.eclipse.swt.widgets;

import dev.equo.swt.Config;
import dev.equo.swt.SystemAppearance;
import dev.equo.swt.ThemeSystemColors;
import dev.equo.swt.size.CanvasTheme;
import org.eclipse.swt.SWT;
import org.eclipse.swt.custom.DartCTabFolder;
import org.eclipse.swt.custom.VCTabFolder;
import org.eclipse.swt.graphics.Color;
import org.eclipse.swt.graphics.DartDevice;
import org.eclipse.swt.graphics.GraphicsUtils;
import org.eclipse.swt.graphics.RGB;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * The system colours that follow the theme's light/dark variant ({@link Config#systemColorsAreDark}).
 * A Display hands out one instance per id, tagged with that id, so the copy a control stores of it
 * is still known to be that system colour. When the variant changes at runtime, {@link #followVariant}
 * re-tints the instances, which applications keep and hand out later (Eclipse Forms' FormColors), and
 * every control's tagged copy, the way a native settings change moves them. An application foreground
 * that does not read on a control's system background is shown as the paired system foreground until
 * a pick makes it read again.
 */
public final class ThemedSystemColors {

    /** {@code SWT.COLOR_TEXT_DISABLED_BACKGROUND}, which SWT before 3.112 does not declare. */
    static final int COLOR_TEXT_DISABLED_BACKGROUND = 38;

    /** The light-variant value of a theme-dependent system colour id this class hands out, else null. */
    private static RGB lightRgb(int id) {
        switch (id) {
            case SWT.COLOR_WIDGET_FOREGROUND:
            case SWT.COLOR_LIST_FOREGROUND:
                return new RGB(0, 0, 0);
            case SWT.COLOR_WIDGET_BACKGROUND:
            case COLOR_TEXT_DISABLED_BACKGROUND:
                return new RGB(240, 240, 240);
            case SWT.COLOR_LIST_BACKGROUND: return new RGB(255, 255, 255);
            case SWT.COLOR_INFO_BACKGROUND:
            case SWT.COLOR_INFO_FOREGROUND:
                return infoRgb(id, false);
            case SWT.COLOR_TITLE_INACTIVE_BACKGROUND: return new RGB(192, 192, 192);
            case SWT.COLOR_TITLE_INACTIVE_BACKGROUND_GRADIENT: return new RGB(213, 213, 213);
            default: return null;
        }
    }

    private final Map<Integer, Color> colors = new HashMap<>();

    private ThemedSystemColors() {
    }

    /** Whether {@code id} is one of the theme-dependent system colours this class hands out. */
    static boolean follows(int id) {
        return lightRgb(id) != null || isLightShadow(id) || isTitle(id);
    }

    private static boolean isLightShadow(int id) {
        return id == SWT.COLOR_WIDGET_LIGHT_SHADOW || id == SWT.COLOR_WIDGET_HIGHLIGHT_SHADOW;
    }

    private static boolean isTitle(int id) {
        return id == SWT.COLOR_TITLE_BACKGROUND || id == SWT.COLOR_TITLE_BACKGROUND_GRADIENT
                || id == SWT.COLOR_TITLE_FOREGROUND;
    }

    /** {@code display}'s instance of a theme-dependent system colour id. */
    static Color get(DartDisplay display, int id) {
        if (display.themedSystemColors == null) display.themedSystemColors = new ThemedSystemColors();
        Map<Integer, Color> colors = display.themedSystemColors.colors;
        Color color = colors.get(id);
        if (color == null || color.isDisposed()) {
            color = GraphicsUtils.tagSystemColor(new Color(display.getApi(), rgb(display, id)), id);
            colors.put(id, color);
        }
        return color;
    }

    /** What a theme-dependent system colour id is in the variant {@code display} paints now. */
    static RGB rgb(DartDisplay display, int id) {
        // A foreground is only legible against the background it is paired with, so both come from
        // the same scheme: an application that sets neither inherits both from here.
        boolean dark = Config.systemColorsAreDark(display.darkTheme());
        RGB named = ThemeSystemColors.rgb(id, dark);
        if (named != null) return named;
        // The light shadows are filled as grounds (Eclipse Forms' header gradients and section title
        // bars), which Evolve shows flat on the content they head.
        if (isLightShadow(id)) return rgb(display, SWT.COLOR_LIST_BACKGROUND);
        // Eclipse Forms before 3.10 builds those grounds from the title colours, and its text
        // is drawn on them.
        if (isTitle(id)) {
            return rgb(display, id == SWT.COLOR_TITLE_FOREGROUND ? SWT.COLOR_LIST_FOREGROUND : SWT.COLOR_LIST_BACKGROUND);
        }
        return dark ? darkRgb(id) : lightRgb(id);
    }

    private static RGB darkRgb(int id) {
        CanvasTheme surface = CanvasTheme.getDarkSurface();
        CanvasTheme text = CanvasTheme.getDarkOnSurface();
        switch (id) {
            case SWT.COLOR_WIDGET_FOREGROUND:
            case SWT.COLOR_LIST_FOREGROUND:
                return new RGB(text.red(), text.green(), text.blue());
            case SWT.COLOR_INFO_BACKGROUND:
            case SWT.COLOR_INFO_FOREGROUND:
                return infoRgb(id, true);
            // As far from the surface toward the text as the light greys are from white toward black.
            case SWT.COLOR_TITLE_INACTIVE_BACKGROUND: return mix(surface, text, 0.25);
            case SWT.COLOR_TITLE_INACTIVE_BACKGROUND_GRADIENT: return mix(surface, text, 0.165);
            default: return new RGB(surface.red(), surface.green(), surface.blue());
        }
    }

    /** The default theme's tooltip card: its fill for the info background, its text for the foreground. */
    private static RGB infoRgb(int id, boolean dark) {
        CanvasTheme c = id == SWT.COLOR_INFO_BACKGROUND
                ? CanvasTheme.getInfoBackground(dark) : CanvasTheme.getInfoForeground(dark);
        return new RGB(c.red(), c.green(), c.blue());
    }

    private static RGB mix(CanvasTheme from, CanvasTheme to, double t) {
        return new RGB((int) Math.round(from.red() + (to.red() - from.red()) * t),
                (int) Math.round(from.green() + (to.green() - from.green()) * t),
                (int) Math.round(from.blue() + (to.blue() - from.blue()) * t));
    }

    /** The appearance {@code display}'s session keeps; null when there is none to ask. */
    public static SystemAppearance appearanceOf(Display display) {
        return DartDisplay.systemAppearanceOf(display);
    }

    /** The appearance of every live Display: what a pick changes, it changes for all of them. */
    public static List<SystemAppearance> liveAppearances() {
        List<SystemAppearance> appearances = new ArrayList<>();
        synchronized (DartDevice.class) {
            for (Display display : DartDisplay.Displays) {
                SystemAppearance appearance = appearanceOf(display);
                if (appearance != null) appearances.add(appearance);
            }
        }
        return appearances;
    }

    /**
     * Moves {@code display}'s theme-dependent system colours to the variant it paints now, with the
     * controls coloured from them, then sends {@code SWT.Settings} and redraws every shell so content
     * painted from them follows. UI thread only.
     */
    public static void followVariant(Display display) {
        if (display == null || display.isDisposed() || !(display.getImpl() instanceof DartDisplay)) return;
        DartDisplay impl = (DartDisplay) display.getImpl();
        Set<Integer> moved = new HashSet<>();
        if (impl.themedSystemColors != null) {
            for (Map.Entry<Integer, Color> entry : impl.themedSystemColors.colors.entrySet()) {
                Color color = entry.getValue();
                if (color.isDisposed()) continue;
                RGB rgb = rgb(impl, entry.getKey());
                if (rgb.equals(color.getRGB())) continue;
                GraphicsUtils.setRGB(color, rgb);
                moved.add(entry.getKey());
            }
        }
        for (Shell shell : display.getShells()) retint(impl, shell, moved);
        impl.runSettings = true;
        impl.runSettings();
    }

    /** {@code moved}: the ids whose display instance {@link #followVariant} has just moved. */
    private static void retint(DartDisplay display, Control control, Set<Integer> moved) {
        if (control.isDisposed()) return;
        if (control.getImpl() instanceof DartControl) {
            DartControl c = (DartControl) control.getImpl();
            boolean groundMoved = retinted(display, c._background);
            // A control with no colour of its own is sent its default, which is the variant's.
            if (groundMoved || c._background == null) {
                c.getValue().markDirty(VControl.BACKGROUND);
                ControlHelper.markDamaged(c);
            }
            Color foreground = c._foreground;
            if (GraphicsUtils.standsInFor(foreground) != null) {
                // Decides again for the moved background: the application's colour may read now.
                c.setForeground(foreground);
            } else if (foreground == null || retinted(display, foreground)) {
                c.getValue().markDirty(VControl.FOREGROUND);
                ControlHelper.markDamaged(c);
            } else if (groundMoved && !foreground.isDisposed()) {
                c.setForeground(foreground);
            }
        }
        if (control.getImpl() instanceof DartCTabFolder) {
            // A folder's selection colours default to the display's instances, which the loop in
            // followVariant has already moved: the value holds the new colour but was never marked.
            DartCTabFolder folder = (DartCTabFolder) control.getImpl();
            followSystemColor(display, folder, VCTabFolder.SELECTION_BACKGROUND, folder._selectionBackground(), moved);
            followSystemColor(display, folder, VCTabFolder.SELECTION_FOREGROUND, folder._selectionForeground(), moved);
        }
        if (control instanceof Composite) {
            for (Control child : ((Composite) control).getChildren()) retint(display, child, moved);
        }
    }

    /**
     * Moves a control's field holding a theme-dependent system colour, and sends it again when it
     * changed: either the field is a copy that moves here, or it is the display's instance, already moved.
     */
    private static void followSystemColor(DartDisplay display, DartControl control, int field, Color color,
            Set<Integer> moved) {
        if (color == null || color.isDisposed()) return;
        int id = GraphicsUtils.systemColorId(color);
        if (!follows(id)) return;
        if (!retinted(display, color) && !moved.contains(id)) return;
        control.getValue().markDirty(field);
        ControlHelper.markDamaged(control);
    }

    private static boolean retinted(DartDisplay display, Color color) {
        int id = GraphicsUtils.systemColorId(color);
        if (id == 0 || color.isDisposed()) return false;
        RGB rgb = rgb(display, id);
        if (rgb.equals(color.getRGB())) return false;
        GraphicsUtils.setRGB(color, rgb);
        return true;
    }

    /** WCAG's minimum contrast for large text and user-interface components. */
    private static final double MIN_CONTRAST = 3.0;

    /**
     * The foreground {@code control} takes when the application sets {@code color}. An application's
     * own colour can be picked for a variant other than the one its system background paints now
     * (Eclipse Forms blends its title colour once, and sets it again on every paint); one below
     * {@link #MIN_CONTRAST} on such a background is shown as a copy of the system foreground paired
     * with it. The copy remembers the application's colour, which is shown again once a pick makes it
     * read, and which a copy set back on a control stands for. {@code getForeground()} answers what is
     * shown, so content the application paints from it reads too. Called by the generated
     * {@code Control.setForeground}.
     */
    static Color legibleForeground(DartControl control, Color color) {
        Color own = GraphicsUtils.standsInFor(color);
        if (own != null) color = own;
        Color ground = control._background;
        if (color == null || color.isDisposed() || GraphicsUtils.systemColorId(color) != 0
                || ground == null || ground.isDisposed()) return color;
        int paired = pairedForeground(GraphicsUtils.systemColorId(ground));
        if (paired == 0 || contrast(color.getRGB(), ground.getRGB()) >= MIN_CONTRAST) return color;
        Color shown = GraphicsUtils.copyColor(get((DartDisplay) control.getDisplay().getImpl(), paired));
        return GraphicsUtils.standIn(shown, color);
    }

    private static int pairedForeground(int backgroundId) {
        switch (backgroundId) {
            case SWT.COLOR_LIST_BACKGROUND: return SWT.COLOR_LIST_FOREGROUND;
            case SWT.COLOR_WIDGET_BACKGROUND: return SWT.COLOR_WIDGET_FOREGROUND;
            case SWT.COLOR_INFO_BACKGROUND: return SWT.COLOR_INFO_FOREGROUND;
            default: return 0;
        }
    }

    /** WCAG 2 contrast ratio of two colours, from 1 to 21. */
    public static double contrast(RGB a, RGB b) {
        double la = relativeLuminance(a), lb = relativeLuminance(b);
        return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
    }

    private static double relativeLuminance(RGB rgb) {
        return 0.2126 * linear(rgb.red) + 0.7152 * linear(rgb.green) + 0.0722 * linear(rgb.blue);
    }

    private static double linear(int channel) {
        double c = channel / 255.0;
        return c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
    }
}
