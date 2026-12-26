package io.sts1ios.compat;

import com.evacipated.cardcrawl.modthespire.lib.SpirePatch2;
import com.megacrit.cardcrawl.core.Settings;
import com.megacrit.cardcrawl.helpers.Prefs;

import java.io.File;
import java.nio.file.Files;

/**
 * Applies phone-friendly defaults to the game's own settings, once per save slot.
 *
 * The game writes every setting to disk on its first launch, so a stored "false" can't be told apart from a
 * choice the player made. A marker file records that the defaults were applied; after that the player's own
 * choices always win. The markers live outside preferences/ so Steam Cloud sync neither uploads nor replaces them.
 */
public final class GameDefaultsPatches {
    private static final String MARKER_DIR = ".sts1_game_defaults";
    private static final String VERSION = "v1_";

    private GameDefaultsPatches() {}

    /** Returns true if the defaults were applied by this call. */
    public static boolean applyOnce(Prefs prefs, File markerDir) {
        if (prefs == null || prefs.data == null || prefs.filepath == null || prefs.filepath.isEmpty()) {
            return false;
        }
        File marker = new File(markerDir, VERSION + new File(prefs.filepath).getName());
        if (marker.exists()) {
            return false;
        }
        try {
            // Record first: if this fails, applying anyway would override the player on every launch.
            Files.createDirectories(markerDir.toPath());
            Files.createFile(marker.toPath());
        } catch (Exception e) {
            System.err.println("[StS1Compat] Default game settings skipped: " + e);
            return false;
        }

        prefs.putBoolean("Bigger Text", Settings.BIG_TEXT_MODE = true);
        prefs.putBoolean("Fast Mode", Settings.FAST_MODE = true);
        prefs.putBoolean("Summed Damage", Settings.SHOW_DMG_SUM = true);
        prefs.putBoolean("Blocked Damage", Settings.SHOW_DMG_BLOCK = true);
        prefs.putBoolean("Screen Shake", Settings.SCREEN_SHAKE = false);
        // Only the checkbox: the live value follows "Tap to lift cards" (StS1CompatMod.applyInitialRuntimeSettings).
        prefs.putBoolean("Touchscreen Enabled", true);
        prefs.flush();
        System.out.println("[StS1Compat] Default game settings applied to " + prefs.filepath);
        return true;
    }

    /** Runs before the fonts are built, so Bigger Text takes effect on the same launch. */
    @SpirePatch2(
            clz = Settings.class,
            method = "initializeGamePref",
            optional = true
    )
    public static class ApplyDefaultsPatch {
        public static void Postfix() {
            String docs = System.getProperty("sts1.ios.documents", System.getProperty("user.dir", "."));
            applyOnce(Settings.gamePref, new File(docs, MARKER_DIR));
        }
    }
}
