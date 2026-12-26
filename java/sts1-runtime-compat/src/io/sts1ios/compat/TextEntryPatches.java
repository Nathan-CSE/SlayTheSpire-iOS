package io.sts1ios.compat;

import com.evacipated.cardcrawl.modthespire.lib.SpirePatch;
import com.megacrit.cardcrawl.core.Settings;
import com.megacrit.cardcrawl.helpers.TypeHelper;
import com.megacrit.cardcrawl.helpers.input.InputHelper;
import com.megacrit.cardcrawl.ui.panels.RenamePopup;
import com.megacrit.cardcrawl.ui.panels.SeedPanel;
import io.sts1ios.gdx.GdxSdlNatives;

import java.lang.reflect.Field;

/**
 * Opens the iOS keyboard for the game's two text boxes (profile name and seed) when they appear or are tapped,
 * and closes it with them.
 */
public final class TextEntryPatches {
    private static final int KEY_BACKSPACE = 67;

    /** Replaced in tests. */
    static class Keyboard {
        void open(String text, float bottom) { GdxSdlNatives.openTextEntry(text, bottom); }
        void close() { GdxSdlNatives.closeTextEntry(); }
    }
    static Keyboard keyboard = new Keyboard();

    private static Object openPanel = null;
    private static boolean backspaceHandled = false;

    private TextEntryPatches() {}

    private static Field field(Object panel, String name) throws NoSuchFieldException {
        Field f = (panel instanceof SeedPanel ? SeedPanel.class : RenamePopup.class).getDeclaredField(name);
        f.setAccessible(true);
        return f;
    }

    private static String text(Object panel) {
        return panel instanceof SeedPanel ? SeedPanel.textField : RenamePopup.textField;
    }

    static void beforeUpdate(Object panel) {
        if (!backspaceHandled) return;
        backspaceHandled = false;
        try {
            // The game also deletes while backspace is held. Wait first, so one press deletes one character.
            field(panel, "waitTimer").setFloat(panel, 0.4f);
        } catch (ReflectiveOperationException e) {
            System.err.println("[StS1Compat] Text box has no repeat timer: " + e);
        }
    }

    static void afterUpdate(Object panel) {
        boolean shown;
        try {
            shown = field(panel, "shown").getBoolean(panel);
        } catch (ReflectiveOperationException e) {
            return;
        }
        if (!shown) {
            if (openPanel == panel) {
                openPanel = null;
                keyboard.close();
            }
            return;
        }
        if (openPanel != panel || (InputHelper.justClickedLeft && isOnTextBox(InputHelper.mX, InputHelper.mY))) {
            openPanel = panel;
            // The Yes/No buttons end 160 units below OPTION_Y.
            float bottom = 1.0f - (Settings.OPTION_Y - 165.0f * Settings.scale) / Settings.HEIGHT;
            keyboard.open(text(panel), bottom);
        }
    }

    private static boolean isOnTextBox(int x, int y) {
        return Math.abs(x - Settings.WIDTH / 2.0f) < 170.0f * Settings.scale
                && Math.abs(y - (Settings.OPTION_Y + 10.0f * Settings.scale)) < 60.0f * Settings.scale;
    }

    /**
     * The iOS keyboard sends backspace down and up together, and the game only checks whether the key is held, so it
     * missed them. Delete on the key press itself.
     */
    static void keyDown(int keycode) {
        if (keycode != KEY_BACKSPACE || openPanel == null) return;
        String s = text(openPanel);
        if (s != null && !s.isEmpty()) {
            s = s.substring(0, s.length() - 1);
            if (openPanel instanceof SeedPanel) SeedPanel.textField = s;
            else RenamePopup.textField = s;
        }
        backspaceHandled = true;
    }

    @SpirePatch(clz = RenamePopup.class, method = "update")
    public static class RenamePopupPatch {
        public static void Prefix(RenamePopup __instance) { beforeUpdate(__instance); }
        public static void Postfix(RenamePopup __instance) { afterUpdate(__instance); }
    }

    @SpirePatch(clz = SeedPanel.class, method = "update")
    public static class SeedPanelPatch {
        public static void Prefix(SeedPanel __instance) { beforeUpdate(__instance); }
        public static void Postfix(SeedPanel __instance) { afterUpdate(__instance); }
    }

    @SpirePatch(clz = TypeHelper.class, method = "keyDown")
    public static class BackspacePatch {
        public static void Prefix(TypeHelper __instance, int keycode) { TextEntryPatches.keyDown(keycode); }
    }
}
