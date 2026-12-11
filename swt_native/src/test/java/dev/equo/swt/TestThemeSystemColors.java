package dev.equo.swt;

import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.RGB;

/**
 * A provider for the tests' own theme names only: {@link #THEME_NAME} sets the light selection colour,
 * {@link #DARK_GROUND_THEME_NAME} the dark list background, and nothing else.
 */
public final class TestThemeSystemColors implements NamedThemeSystemColors {

    public static final String THEME_NAME = "system-colors-test";
    public static final RGB LIGHT_SELECTION = new RGB(0x12, 0x34, 0x56);
    public static final String DARK_GROUND_THEME_NAME = "system-colors-test-dark-ground";
    public static final RGB DARK_LIST_BACKGROUND = new RGB(0x21, 0x22, 0x23);

    @Override
    public RGB systemColor(String themeName, boolean dark, int id) {
        if (THEME_NAME.equals(themeName) && !dark && id == SWT.COLOR_LIST_SELECTION) return LIGHT_SELECTION;
        if (DARK_GROUND_THEME_NAME.equals(themeName) && dark && id == SWT.COLOR_LIST_BACKGROUND) {
            return DARK_LIST_BACKGROUND;
        }
        return null;
    }
}
