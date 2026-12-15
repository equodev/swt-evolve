package org.eclipse.swt.widgets;

import org.eclipse.swt.SWT;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * The light shadows are filled as grounds (Eclipse Forms builds its header gradients and section
 * title bars from {@code COLOR_WIDGET_LIGHT_SHADOW}, Mylyn's Task List message area among them), and
 * Evolve shows those flat: in either variant they are the ground of the content they head. Eclipse Forms
 * before 3.10 builds the same colours from {@code COLOR_TITLE_BACKGROUND}, so the title colours are
 * that ground and its text too.
 */
class DisplayShadowSystemColorsTest extends SystemColorsDisplayTest {

    @ParameterizedTest
    @ValueSource(strings = {"light", "dark"})
    void the_light_shadows_are_the_list_background(String theme) {
        configure(null, theme);
        for (int id : new int[] {SWT.COLOR_WIDGET_LIGHT_SHADOW, SWT.COLOR_WIDGET_HIGHLIGHT_SHADOW}) {
            assertThat(rgb(id)).as("system colour %d under a %s theme", id, theme)
                    .isEqualTo(rgb(SWT.COLOR_LIST_BACKGROUND));
        }
    }

    @ParameterizedTest
    @ValueSource(strings = {"light", "dark"})
    void the_title_colours_are_the_list_colours(String theme) {
        configure(null, theme);
        for (int id : new int[] {SWT.COLOR_TITLE_BACKGROUND, SWT.COLOR_TITLE_BACKGROUND_GRADIENT}) {
            assertThat(rgb(id)).as("system colour %d under a %s theme", id, theme)
                    .isEqualTo(rgb(SWT.COLOR_LIST_BACKGROUND));
        }
        assertThat(rgb(SWT.COLOR_TITLE_FOREGROUND)).as("title foreground under a %s theme", theme)
                .isEqualTo(rgb(SWT.COLOR_LIST_FOREGROUND));
    }
}
