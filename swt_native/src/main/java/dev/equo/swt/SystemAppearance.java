package dev.equo.swt;

import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.function.Supplier;

/**
 * The light/dark appearance of the system a Display's client runs on: the browser's on web, the OS's on
 * desktop. The client reports it with its viewport; until it does, a desktop-mode Display reads the
 * desktop's own, once. With it, the theme the Display's user picked over the application's. Held per
 * Display, because one JVM serves browsers that answer differently and users who pick differently.
 */
public final class SystemAppearance {
    /** Names the thread a Display's desktop read runs on. */
    static final String READ_THREAD = "Evolve desktop appearance";

    /** The desktop's appearance lookup, replaced in tests so no real process is spawned. */
    static Supplier<String> osAppearance = DesktopAppearance::read;

    /** How long after a web Display starts {@link #awaitClient} waits for its client's first report. */
    static final long CLIENT_WAIT_MS = 5_000;

    /** The theme flags a session's user picks ({@link #applyPicks}). */
    public static final String FORCE_THEME = "force_theme";
    public static final String THEME_NAME = "theme_name";
    public static final String THEME_COLOR = "theme_color";

    /** What this session's user picked, by theme flag; a null value clears the flag. */
    private final Map<String, String> picks = new HashMap<>();

    private volatile String reported;
    private volatile String appVariant;
    private volatile String appGround;
    private CompletableFuture<String> desktop;
    private final CountDownLatch clientReported = new CountDownLatch(1);
    private final long clientDeadline;

    public SystemAppearance() {
        this(CLIENT_WAIT_MS);
    }

    private SystemAppearance(long clientWaitMs) {
        clientDeadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(clientWaitMs);
    }

    /**
     * Records what the client reported; a value that names neither variant is ignored. The first
     * report stands for the session: the application took its colours from it.
     */
    public synchronized void report(String appearance) {
        String variant = Config.themeVariant(appearance);
        if (variant != null && reported == null) reported = variant;
        clientReported.countDown();
    }

    /**
     * Off the desktop, waits for the client's first report until {@link #CLIENT_WAIT_MS} after this
     * Display started: the page loads in parallel with the application, which picks its theme from
     * the first answer it gets. Returns at once once the client reported or that time is up.
     */
    public void awaitClient() {
        if (reported != null || ConfigFlags.isDesktopMode()) return;
        long left = clientDeadline - System.nanoTime();
        if (left <= 0) return;
        // A plain wait on the Display thread: the client's report arrives on the communication thread,
        // so it cannot deadlock, and it is paid at most once per Display, only when the app sets no theme.
        try (BootTrace.Span span = BootTrace.span("clientAppearance.wait")) {
            clientReported.await(left, TimeUnit.NANOSECONDS);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    /**
     * {@code system}, after {@link #awaitClient} when the application defines no theme of its own: the
     * appearance {@code Display.isSystemDarkTheme()} answers the application from.
     */
    public static SystemAppearance awaitingClient(SystemAppearance system) {
        if (system != null && Config.sessionTheme(system) == null)
            system.awaitClient();
        return system;
    }

    /** What the client reported, "dark" or "light"; null before it reports. */
    public String reported() {
        return reported;
    }

    /**
     * Records that the user picks another variant than {@code painted}, the one painted until now. The
     * first pick stands for the session: the application chose its own colours before it, and goes on
     * using them after.
     */
    public synchronized void leaveVariant(String painted) {
        if (appVariant == null) appVariant = Config.themeVariant(painted);
    }

    /** The variant the application chose its own colours for, once the user picked another; else null. */
    public String appVariant() {
        return appVariant;
    }

    /**
     * Records {@code variant}, "dark" or "light", as the one the application's own ground is of, when the
     * session paints the application's colours ({@link Config#followAppGround}). The first ground stands
     * for the session: the application chose the rest of its colours against it. A ground of the variant
     * painted now is recorded too, and from then on the session's variant is the ground's, not what the
     * system reports. Returns whether it was recorded.
     */
    public synchronized boolean followGround(String variant) {
        if (appGround != null || Config.themeVariant(variant) == null) return false;
        appGround = Config.themeVariant(variant);
        return true;
    }

    /** The variant of the application's own ground, "dark" or "light"; null while it set none. */
    public String appGround() {
        return appGround;
    }

    /**
     * Records what {@code picked} sets of the theme flags as this session's pick over {@code launch}, the
     * application's flags: a null field is left as it is, an empty one clears the flag, and the
     * application's own value drops the pick, so the session follows the application's flag again.
     * Returns the flags whose value in force changed.
     */
    public synchronized Set<String> applyPicks(ConfigFlags launch, ConfigFlags picked) {
        Set<String> changed = new LinkedHashSet<>();
        applyPick(changed, FORCE_THEME, launch.force_theme, picked.force_theme);
        applyPick(changed, THEME_NAME, launch.theme_name, picked.theme_name);
        applyPick(changed, THEME_COLOR, launch.theme_color, picked.theme_color);
        return changed;
    }

    private void applyPick(Set<String> changed, String flag, String launch, String picked) {
        if (picked == null) return;
        launch = appValue(flag, launch);
        String trimmed = picked.trim();
        String value = trimmed.isEmpty() ? null : trimmed;
        boolean changes = !Objects.equals(themeFlag(flag, launch), value);
        if (Objects.equals(launch, value)) picks.remove(flag);
        else picks.put(flag, value);
        if (changes) changed.add(flag);
    }

    /**
     * {@code launch}, the application's value of theme flag {@code flag}, unless this session's user
     * picked another. The application's variant is its ground's where it set one ({@link #followGround}).
     */
    public synchronized String themeFlag(String flag, String launch) {
        return picks.containsKey(flag) ? picks.get(flag) : appValue(flag, launch);
    }

    private String appValue(String flag, String launch) {
        return FORCE_THEME.equals(flag) && appGround != null ? appGround : launch;
    }

    /**
     * {@code flags} with the theme flags in force on this session ({@link #themeFlag}: its user's picks,
     * and the application's ground as its variant), in a copy; as given when they are already its own.
     */
    public synchronized ConfigFlags withPicks(ConfigFlags flags) {
        String forceTheme = themeFlag(FORCE_THEME, flags.force_theme);
        String themeName = themeFlag(THEME_NAME, flags.theme_name);
        String themeColor = themeFlag(THEME_COLOR, flags.theme_color);
        if (Objects.equals(forceTheme, flags.force_theme) && Objects.equals(themeName, flags.theme_name)
                && Objects.equals(themeColor, flags.theme_color)) return flags;
        ConfigFlags session = flags.copy();
        session.force_theme = forceTheme;
        session.theme_name = themeName;
        session.theme_color = themeColor;
        return session;
    }

    /** The client's appearance, else the desktop's in desktop mode; null when neither is known. */
    public String get() {
        String variant = reported;
        if (variant != null || !ConfigFlags.isDesktopMode()) return variant;
        CompletableFuture<String> read = desktopRead();
        // A wait is bounded by the command's own 2 s limit, and only Display.init() comes here before it ends.
        try (BootTrace.Span span = BootTrace.span(read.isDone() ? null : "desktopAppearance.wait")) {
            return read.join();
        }
    }

    /**
     * A Display's appearance, with the desktop's already being read on a thread of its own in desktop
     * mode. The read runs a system command, so a Display starts it first and {@link #get} only waits
     * for what is left.
     */
    public static SystemAppearance readAhead() {
        return readAhead(CLIENT_WAIT_MS);
    }

    static SystemAppearance readAhead(long clientWaitMs) {
        SystemAppearance appearance = new SystemAppearance(clientWaitMs);
        if (ConfigFlags.isDesktopMode())
            appearance.startDesktopRead();
        return appearance;
    }

    private synchronized void startDesktopRead() {
        desktop = CompletableFuture.supplyAsync(() -> osAppearance.get(), task -> {
            Thread thread = new Thread(task, READ_THREAD);
            thread.setDaemon(true);
            thread.start();
        });
    }

    /** The one read of the desktop's appearance: the one started ahead, else one made here. */
    private synchronized CompletableFuture<String> desktopRead() {
        if (desktop == null) desktop = CompletableFuture.completedFuture(osAppearance.get());
        return desktop;
    }
}
