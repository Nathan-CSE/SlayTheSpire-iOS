package io.sts1ios.compat;

import com.evacipated.cardcrawl.modthespire.lib.SpirePatch2;
import com.megacrit.cardcrawl.core.GameCursor;
import com.megacrit.cardcrawl.core.Settings;

/** In touchscreen mode the game draws a fading dot at its cursor, wherever you tap. Quick settings can hide it. */
public final class TapDotPatches {
    private TapDotPatches() {}

    @SpirePatch2(clz = GameCursor.class, method = "render", optional = true)
    public static class RenderPatch {
        public static void Prefix(GameCursor __instance) {
            if (Settings.isTouchScreen && "false".equals(System.getProperty("sts1.touch.show_tap_dot"))) {
                __instance.color.a = 0f;
            }
        }
    }
}
