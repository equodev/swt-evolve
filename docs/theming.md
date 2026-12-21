# Theming flags

Evolve paints every SWT control with its own theme, in a light or a dark variant. An application
keeps what it draws through `GC` (charts, owner-drawn rows, custom widgets), and can ask for more
of its own look with the flags below. They are JVM system properties: pass them as `-D` options to
the JVM that runs the application (`-Dswt.use_swt_colors=true`), or set them in `System` before the
first `Display` is created.

## Light or dark

| Flag | Values | What it does |
| --- | --- | --- |
| `swt.evolve.force_theme` | `dark`, `light` | The variant the application defines. Unset, Evolve takes the variant of the Eclipse workspace theme when the application has one, else the system's: the OS appearance on the desktop, the browser's on the web. `system` leaves it to the system as well. |
| `swt.evolve.theme_name` | a theme name | The named theme to draw. `standard` is the one shipped; a build on top of Evolve may register others. An unknown name draws the default theme. |
| `swt.evolve.system_colors` | `light` | Keeps the theme-dependent system colours (`COLOR_WIDGET_BACKGROUND`, `COLOR_LIST_BACKGROUND`, their foregrounds, ...) in the light scheme under a dark theme. For an application that mixes them with fixed colours such as `COLOR_WHITE`. Without it, a dark theme hands out the dark scheme, as a dark desktop does natively. It has no effect under `swt.evolve.disable_swt_canvas_colors`, which hands out the dark scheme whatever this says. |

The light/dark button in the window chrome switches one session's variant over these; the flags
stay as set, and the next launch opens in the application's variant again.

## The application's own colours

| Flag | Values | What it does |
| --- | --- | --- |
| `swt.use_swt_colors` | `true` | Paints the backgrounds the application sets with `setBackground` instead of the theme's grounds. Off by default: a theme replaces them, so an application styled for another look does not fight it. With the flag on, the system colours are always the light scheme, and the variant follows the application's own ground (below). |
| `swt.use_swt_font_colors` | `true`, `false` | Uses the text colours the application sets with `setForeground`. Unset, it follows `swt.use_swt_fonts`. When backgrounds are not painted as set, such a colour is kept legible on the theme's ground it lands on. |
| `swt.evolve.use_swt_font_colors_<widget>` | `true`, `false` | The same for one widget class, keyed by its lower-case SWT name (`swt.evolve.use_swt_font_colors_tree=true`); wins over the global value. An item follows the control that draws it. |
| `swt.use_swt_fonts` | `true` | Uses the font family and size the application sets with `setFont`. Off by default: the theme keeps its own family and size, and the application's font adds only weight and slant. |

### The variant follows the application's ground

With `swt.use_swt_colors` on, the first background the application sets on a shell, or on a
composite placed directly in a shell, decides the variant for that session: a light ground selects
the light variant, a dark one the dark variant, whatever the system or `swt.evolve.force_theme`
names. The controls the application left uncoloured (a `Label`, `Button`, `Text` or `Combo` with no
`setBackground`) then take the defaults of that variant and read on the application's ground.
A colour is light from mid-lightness up (`#808080` and lighter, by its brightest and darkest
channel) and dark below it; a mid grey gets the light variant's defaults. A saturated colour, such
as a navy band, is not a ground and does not count. Nor does a theme-dependent system colour
(`COLOR_WIDGET_BACKGROUND`, `COLOR_LIST_BACKGROUND`, ...): it is the theme's value, not one the
application chose, so a JFace dialog's banner leaves the variant alone. A later ground does not
change the variant; the user's light/dark pick still can.

Without the flag nothing of this happens: the theme's variant stands, and the application's colours
are replaced as before.

## What the application draws itself

| Flag | Values | What it does |
| --- | --- | --- |
| `swt.evolve.disable_swt_canvas_colors` | `true` | Draws what the application paints through `GC` in the theme's colours instead of its own: a light-palette drawing becomes a dark one under a dark theme. Off by default: GC drawing keeps the application's colours. `swt.use_swt_colors` wins over it. |
| `swt.evolve.disable_swt_canvas_colors_<fully.qualified.Class>` | `true`, `false` | The same for one application class (a `Canvas` subclass, or a container whose children follow it), keyed by the class name as written. |
| `swt.evolve.canvas_keep_data_colors` | `true`, `false` | On a themed canvas, keeps the hue of the application's saturated fills, so chart data stays in its colours while greys follow the theme. On by default. Only matters where `disable_swt_canvas_colors` applies. |
| `swt.evolve.canvas_keep_data_colors_<fully.qualified.Class>` | `true`, `false` | The same for one application class. |
| `swt.evolve.disable_control_gc_overlay` | `true` | Drops what the application paints over a control through its `GC`, keeping only what the control draws for itself. `Canvas` and `StyledText` keep painting their GC content. |

## Icons

| Flag | Values | What it does |
| --- | --- | --- |
| `swt.evolve.preserve_icon_colors` | `true` | An icon Evolve resolved from its own icon set keeps the colours it was authored in. Off by default: such an icon is tinted with the theme's colour. Images the application loads itself keep their pixels either way. |
| `swt.evolve.disable_evolve_icons` | `true` | Evolve does not substitute application icons with its own set. |
| `swt.evolve.gc_icons_replacement` | `false` | Keeps the application's own bitmaps where it blits them with `GC.drawImage`. |

## When a custom-widget library wants `swt.use_swt_colors`

A library of owner-drawn widgets fills its own grounds through `GC` and sets backgrounds on the
composites that hold them, with standard SWT controls in between. Out of the box the two halves
differ: the GC-painted areas keep the library's palette while the composites take the theme's
grounds, and under a dark theme a light palette comes out half light, half dark.

Turn on `swt.use_swt_colors` for such an application. Its backgrounds are then painted as set, the
variant follows the ground it gives its shell or top composite, and the plain `Label`, `Button`,
`Text` and `Combo` it left uncoloured take the defaults of that variant, so they read on its
palette. Add `swt.use_swt_font_colors=true` when the text colours it sets with `setForeground`
matter, and `swt.use_swt_fonts=true` when its font sizes do. A library that ships a light and a
dark palette sets the shell's or top composite's background for the palette in use, or names the
variant with `swt.evolve.force_theme`.

`examples/src/main/java/dev/equo/internal/AppLightPaletteSnippet.java` is this case in one shell: a
light palette with GC-painted widgets next to a plain `Label`, `Button`, `Text` and `Combo`. Run it
with and without the flag; it prints, per control, the ground and ink on screen and their contrast.
