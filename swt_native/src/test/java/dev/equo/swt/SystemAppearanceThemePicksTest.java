package dev.equo.swt;

import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

/** A session's theme picks, laid over the application's flags by {@link SystemAppearance}. */
class SystemAppearanceThemePicksTest {

    private final SystemAppearance session = new SystemAppearance();

    private static ConfigFlags flags(String forceTheme, String themeName, String themeColor) {
        ConfigFlags flags = new ConfigFlags();
        flags.force_theme = forceTheme;
        flags.theme_name = themeName;
        flags.theme_color = themeColor;
        return flags;
    }

    @Test
    void a_pick_prevails_over_the_application_value_and_an_unpicked_flag_follows_it() {
        ConfigFlags launch = flags("light", "equo", "#112233");

        session.applyPicks(launch, flags("dark", null, null));

        assertThat(session.themeFlag(SystemAppearance.FORCE_THEME, "light")).isEqualTo("dark");
        assertThat(session.themeFlag(SystemAppearance.THEME_NAME, "equo")).isEqualTo("equo");
        assertThat(session.themeFlag(SystemAppearance.THEME_NAME, "tomato"))
                .as("an application change reaches a flag the session did not pick").isEqualTo("tomato");
    }

    @Test
    void an_empty_pick_clears_the_flag_for_the_session() {
        ConfigFlags launch = flags(null, null, "#112233");

        session.applyPicks(launch, flags(null, null, " "));

        assertThat(session.themeFlag(SystemAppearance.THEME_COLOR, "#112233")).isNull();
        assertThat(session.withPicks(launch).theme_color).isNull();
    }

    @Test
    void the_flags_are_copied_only_once_something_was_picked() {
        ConfigFlags launch = flags("light", "equo", null);

        assertThat(session.withPicks(launch)).isSameAs(launch);

        session.applyPicks(launch, flags(null, "greyandblack", null));
        ConfigFlags forSession = session.withPicks(launch);

        assertThat(forSession).isNotSameAs(launch);
        assertThat(forSession.theme_name).isEqualTo("greyandblack");
        assertThat(forSession.force_theme).isEqualTo("light");
        assertThat(launch.theme_name).as("the application's flags").isEqualTo("equo");
    }

    @Test
    void applying_picks_reports_the_flags_whose_value_in_force_changed() {
        ConfigFlags launch = flags("light", "equo", null);

        assertThat(session.applyPicks(launch, flags("dark", " equo ", null)))
                .containsExactly(SystemAppearance.FORCE_THEME);
        assertThat(session.applyPicks(launch, flags("dark", "equo", null))).isEmpty();
        assertThat(session.applyPicks(launch, flags("light", "tomato", "#00AA00")))
                .containsExactly(SystemAppearance.FORCE_THEME, SystemAppearance.THEME_NAME, SystemAppearance.THEME_COLOR);
    }

    @Test
    void picking_the_application_value_follows_the_application_again() {
        ConfigFlags launch = flags("light", "equo", null);
        session.applyPicks(launch, flags("dark", "greyandblack", null));

        assertThat(session.applyPicks(launch, flags("light", "equo", null)))
                .containsExactly(SystemAppearance.FORCE_THEME, SystemAppearance.THEME_NAME);

        assertThat(session.withPicks(launch)).isSameAs(launch);
        assertThat(session.themeFlag(SystemAppearance.FORCE_THEME, "dark"))
                .as("an application change reaches it again").isEqualTo("dark");
    }

    @Test
    void two_sessions_keep_their_own_picks() {
        ConfigFlags launch = flags("light", "equo", null);
        SystemAppearance other = new SystemAppearance();

        other.applyPicks(launch, flags("dark", "greyandblack", null));

        assertThat(session.withPicks(launch)).isSameAs(launch);
        assertThat(other.withPicks(launch).theme_name).isEqualTo("greyandblack");
    }
}
