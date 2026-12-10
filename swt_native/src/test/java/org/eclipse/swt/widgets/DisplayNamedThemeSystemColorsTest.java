package org.eclipse.swt.widgets;

import dev.equo.swt.TestThemeSystemColors;
import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.RGB;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

/** {@code getSystemColor} answers what a named theme's provider sets, and Evolve's own value otherwise. */
class DisplayNamedThemeSystemColorsTest extends SystemColorsDisplayTest {

    private static final RGB EVOLVE_SELECTION = new RGB(51, 153, 255);

    @Test
    void the_theme_sets_its_light_selection() {
        configure(TestThemeSystemColors.THEME_NAME, "light");
        assertThat(rgb(SWT.COLOR_LIST_SELECTION)).isEqualTo(TestThemeSystemColors.LIGHT_SELECTION);
    }

    @Test
    void what_the_theme_does_not_set_keeps_evolves_colour() {
        configure(TestThemeSystemColors.THEME_NAME, "dark");
        assertThat(rgb(SWT.COLOR_LIST_SELECTION)).isEqualTo(EVOLVE_SELECTION);
        configure(TestThemeSystemColors.THEME_NAME, "light");
        assertThat(rgb(SWT.COLOR_LIST_SELECTION_TEXT)).isEqualTo(new RGB(255, 255, 255));
    }

    @Test
    void another_theme_keeps_evolves_colour() {
        configure("another-theme", "light");
        assertThat(rgb(SWT.COLOR_LIST_SELECTION)).isEqualTo(EVOLVE_SELECTION);
        configure(null, "light");
        assertThat(rgb(SWT.COLOR_LIST_SELECTION)).isEqualTo(EVOLVE_SELECTION);
    }
}
