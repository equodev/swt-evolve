package dev.equo.swt;

import org.eclipse.swt.graphics.RGB;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * An application that paints its own colours sets the variant its session paints with the ground it
 * gives its shell or a top composite: the controls it left uncoloured take that variant's defaults, and
 * read on it. The ground is the application's variant, so a pick of its user still outranks it.
 */
class ConfigAppGroundTest {

    private static final RGB LIGHT = new RGB(0xF5, 0xF6, 0xF8);
    private static final RGB DARK = new RGB(0x2B, 0x2B, 0x2B);
    private static final RGB NAVY = new RGB(0x1F, 0x3A, 0x8A);

    private ConfigFlags savedFlags;

    @BeforeEach
    void captureState() {
        savedFlags = Config.getConfigFlags();
    }

    @AfterEach
    void restoreState() {
        Config.setConfigFlags(savedFlags);
    }

    @Test
    void aLightGroundTurnsASessionOfADarkApplicationLight() {
        appTheme("dark");
        SystemAppearance session = new SystemAppearance();

        assertThat(session.followGround(Config.groundVariant(LIGHT))).isTrue();

        assertThat(Config.darkTheme(session)).isFalse();
        assertThat(Config.windowTheme(session)).isEqualTo("light");
        assertThat(Config.clientProperties(session).force_theme).isEqualTo("light");
        assertThat(Config.getConfigFlags().force_theme).as("the flags every session shares").isEqualTo("dark");
    }

    @Test
    void aDarkGroundTurnsASessionOnALightSystemDark() {
        appTheme(null);
        SystemAppearance session = new SystemAppearance();
        session.report("light");

        session.followGround(Config.groundVariant(DARK));

        assertThat(Config.darkTheme(session)).isTrue();
        assertThat(Config.clientProperties(session).force_theme).isEqualTo("dark");
    }

    @Test
    void theFirstGroundStandsForTheSession() {
        appTheme("dark");
        SystemAppearance session = new SystemAppearance();
        session.followGround("light");

        assertThat(session.followGround("dark")).isFalse();

        assertThat(session.appGround()).isEqualTo("light");
        assertThat(Config.darkTheme(session)).isFalse();
    }

    @Test
    void aSaturatedColourIsNoGround() {
        appTheme("dark");
        SystemAppearance session = new SystemAppearance();

        assertThat(Config.groundVariant(NAVY)).isNull();
        assertThat(session.followGround(null)).isFalse();

        assertThat(session.appGround()).isNull();
        assertThat(Config.darkTheme(session)).isTrue();
    }

    @Test
    void aGroundIsToldByItsLightness() {
        assertThat(Config.groundVariant(new RGB(255, 255, 255))).isEqualTo("light");
        assertThat(Config.groundVariant(new RGB(0, 0, 0))).isEqualTo("dark");
        assertThat(Config.groundVariant(LIGHT)).isEqualTo("light");
        assertThat(Config.groundVariant(DARK)).isEqualTo("dark");
        assertThat(Config.groundVariant(new RGB(0xDD, 0xE6, 0xF2))).as("a tinted ground").isEqualTo("light");
    }

    @Test
    void aPickOutranksTheGroundAndPickingTheGroundsVariantFollowsItAgain() {
        appTheme("dark");
        SystemAppearance session = new SystemAppearance();
        session.followGround("light");
        ConfigFlags dark = new ConfigFlags();
        dark.force_theme = "dark";

        assertThat(session.applyPicks(Config.getConfigFlags(), dark))
                .as("dark is the application's flag, but not what its ground paints").containsExactly(SystemAppearance.FORCE_THEME);
        assertThat(Config.darkTheme(session)).isTrue();

        ConfigFlags light = new ConfigFlags();
        light.force_theme = "light";
        assertThat(session.applyPicks(Config.getConfigFlags(), light)).containsExactly(SystemAppearance.FORCE_THEME);
        assertThat(Config.darkTheme(session)).isFalse();
        ConfigFlags forSession = session.withPicks(Config.getConfigFlags());
        assertThat(forSession.force_theme).as("the ground's variant is the application's own value: no pick, still the session's").isEqualTo("light");
        assertThat(Config.sessionFlags(session).force_theme).isEqualTo("light");
        assertThat(Config.clientProperties(session).force_theme).isEqualTo("light");
        assertThat(Config.getConfigFlags().force_theme).as("the flags every session shares").isEqualTo("dark");
    }

    @Test
    void twoSessionsKeepTheirOwnGround() {
        appTheme("dark");
        SystemAppearance one = new SystemAppearance();
        SystemAppearance other = new SystemAppearance();

        one.followGround("light");

        assertThat(Config.darkTheme(one)).isFalse();
        assertThat(Config.darkTheme(other)).isTrue();
    }

    private static void appTheme(String theme) {
        ConfigFlags flags = new ConfigFlags();
        flags.force_theme = theme;
        flags.use_swt_colors = true;
        Config.setConfigFlags(flags);
    }
}
