package org.eclipse.swt.widgets;

import org.eclipse.swt.SWT;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * The light shadows are filled as grounds (Eclipse Forms builds its header gradients and section
 * title bars from {@code COLOR_WIDGET_LIGHT_SHADOW}, Mylyn's Task List message area among them), and
 * Evolve shows those flat: in either variant they are the ground of the content they head.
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
}
