package io.sts1ios.compat;

import com.badlogic.gdx.graphics.g2d.SpriteBatch;
import com.badlogic.gdx.graphics.g2d.TextureAtlas;
import com.evacipated.cardcrawl.modthespire.lib.SpirePatch;
import com.evacipated.cardcrawl.modthespire.lib.SpireReturn;
import com.megacrit.cardcrawl.core.Settings;
import com.megacrit.cardcrawl.scenes.AbstractScene;

/**
 * Stretches scene backgrounds to the full width on screens wider than 16:9.
 *
 * Every act draws its combat, campfire and foreground layers through
 * {@code AbstractScene.renderAtlasRegionIf}. Outside 4:3 and letterbox mode it scales the 1920px art
 * uniformly by {@code Settings.scale}, which {@link DisplayFullscreenPatches} sets from the height on wide
 * screens. The art then ends short of the right edge (about 2144px of a 2440px iPhone screen).
 *
 * This applies the game's own 4:3 approach the other way round: width by {@code xScale}, height by
 * {@code scale}. The floor stays where the characters stand; the art is stretched horizontally by
 * xScale/scale (about 14% on a 19.5:9 iPhone).
 */
public final class SceneBackgroundPatches {
    private SceneBackgroundPatches() {}

    /** Horizontal factor needed to fill the width, or 0 when the game's own drawing already fits. */
    public static float widthStretch(boolean fourByThree, boolean letterbox, float scale, float xScale) {
        if (fourByThree || letterbox || scale <= 0f) {
            return 0f;
        }
        return xScale > scale * 1.001f ? xScale : 0f;
    }

    @SpirePatch(
            clz = AbstractScene.class,
            method = "renderAtlasRegionIf",
            paramtypez = {SpriteBatch.class, TextureAtlas.AtlasRegion.class, boolean.class},
            optional = true
    )
    public static class FullWidthAtlasRegionPatch {
        public static SpireReturn<Void> Prefix(AbstractScene __instance, SpriteBatch sb,
                                               TextureAtlas.AtlasRegion region, boolean condition) {
            float sx = widthStretch(Settings.isFourByThree, Settings.isLetterbox, Settings.scale, Settings.xScale);
            if (sx == 0f) {
                return SpireReturn.Continue();
            }
            if (condition && region != null) {
                float sy = Settings.scale;
                sb.draw(region.getTexture(),
                        region.offsetX * sx, region.offsetY * sy,
                        0f, 0f,
                        region.packedWidth, region.packedHeight,
                        sx, sy,
                        0f,
                        region.getRegionX(), region.getRegionY(),
                        region.getRegionWidth(), region.getRegionHeight(),
                        false, false);
            }
            return SpireReturn.Return();
        }
    }
}
