package io.sts1ios.compat;

import com.badlogic.gdx.Gdx;
import com.badlogic.gdx.graphics.g2d.SpriteBatch;
import com.evacipated.cardcrawl.modthespire.lib.SpirePatch2;
import com.evacipated.cardcrawl.modthespire.lib.SpireReturn;
import com.megacrit.cardcrawl.cards.AbstractCard;
import com.megacrit.cardcrawl.characters.AbstractPlayer;
import com.megacrit.cardcrawl.core.Settings;
import com.megacrit.cardcrawl.dungeons.AbstractDungeon;
import com.megacrit.cardcrawl.helpers.input.InputHelper;
import com.megacrit.cardcrawl.monsters.AbstractMonster;

import java.lang.reflect.Field;
import java.lang.reflect.Method;

/**
 * Enhances StS1 touch card play on iPhone/iPad:
 * - Syncs Settings.isTouchScreen / TOUCHSCREEN_ENABLED with SwiftUI "点按抬牌" toggle.
 * - Supports configurable lift height (0..100%) and re-tap behavior (release / play / none).
 * - Optionally hides monster intent tooltip overlays while dragging/targeting a card.
 */
public final class TouchCardPlayPatches {
    public enum RetapAction {
        RELEASE,
        PLAY,
        NONE;

        public static RetapAction fromProperty() {
            String raw = System.getProperty("sts1.touch.card_retap_action", "release");
            if (raw == null) return RELEASE;
            String norm = raw.trim().toLowerCase();
            if ("play".equals(norm)) return PLAY;
            if ("none".equals(norm)) return NONE;
            return RELEASE;
        }
    }

    private static volatile Field inspectCountField;
    private static volatile Field arrowXField;
    private static volatile Field arrowYField;
    private static volatile Field clickDragControlField;
    private static volatile Field hoverStartLineField;
    private static volatile Method playCardMethod;
    private static boolean reflectionFailed = false;

    // The card a tap has lifted, until it is put down, played or dragged.
    private static AbstractCard liftedCard = null;
    // The current touch, if it started on a hand card.
    private static AbstractCard pressedCard = null;
    private static boolean pressMoved = false;
    private static float pressX, pressY, pressCardX;

    private TouchCardPlayPatches() {}

    /** Centre height of a lifted card: 0% is where the game puts a hovered card, 100% is 180 units higher. */
    public static float liftedCardY(int liftPct, float scale) {
        int clamped = Math.max(0, Math.min(100, liftPct));
        return (210.0f + 1.8f * clamped) * scale;
    }

    public static boolean shouldHideEnemyIntent(AbstractPlayer player) {
        if (!StS1CompatMod.readBoolProp("sts1.touch.hide_enemy_intent", true)) {
            return false;
        }
        return player != null && (player.isDraggingCard || player.inSingleTargetMode);
    }

    private static void ensureReflection() {
        if (inspectCountField != null || reflectionFailed) {
            return;
        }
        try {
            Field fCount = AbstractPlayer.class.getDeclaredField("touchscreenInspectCount");
            fCount.setAccessible(true);
            Field fAX = AbstractPlayer.class.getDeclaredField("arrowX");
            fAX.setAccessible(true);
            Field fAY = AbstractPlayer.class.getDeclaredField("arrowY");
            fAY.setAccessible(true);
            Field fClickDrag = AbstractPlayer.class.getDeclaredField("isUsingClickDragControl");
            fClickDrag.setAccessible(true);
            Field fStart = AbstractPlayer.class.getDeclaredField("hoverStartLine");
            fStart.setAccessible(true);
            Method mPlay = AbstractPlayer.class.getDeclaredMethod("playCard");
            mPlay.setAccessible(true);

            inspectCountField = fCount;
            clickDragControlField = fClickDrag;
            hoverStartLineField = fStart;
            arrowXField = fAX;
            arrowYField = fAY;
            playCardMethod = mPlay;
        } catch (Throwable ignored) {
            reflectionFailed = true;
        }
    }

    public static int getInspectCount(AbstractPlayer player) {
        if (player == null) return 0;
        ensureReflection();
        if (inspectCountField == null) return 0;
        try {
            return inspectCountField.getInt(player);
        } catch (Throwable ignored) {
            return 0;
        }
    }

    public static void setInspectCount(AbstractPlayer player, int count) {
        if (player == null) return;
        ensureReflection();
        if (inspectCountField == null) return;
        try {
            inspectCountField.setInt(player, count);
        } catch (Throwable ignored) {
        }
    }

    @SpirePatch2(
            clz = Settings.class,
            method = "initializeGamePref",
            optional = true
    )
    public static class SyncTouchSettingPatch {
        public static void Postfix() {
            StS1CompatMod.applyInitialRuntimeSettings();
        }
    }

    @SpirePatch2(
            clz = AbstractMonster.class,
            method = "renderTip"
    )
    public static class HideIntentDuringCardAimPatch {
        public static SpireReturn<Void> Prefix(AbstractMonster __instance, SpriteBatch sb) {
            if (shouldHideEnemyIntent(AbstractDungeon.player)) {
                return SpireReturn.Return();
            }
            return SpireReturn.Continue();
        }
    }

    private static void forgetCard() {
        liftedCard = null;
        pressedCard = null;
        pressMoved = false;
    }

    private static void putDown(AbstractPlayer player) {
        player.releaseCard();
        InputHelper.moveCursorToNeutralPosition();
        forgetCard();
    }

    private static boolean near(float x, float y) {
        float limit = 40.0f * Settings.scale;
        return Math.abs(InputHelper.mX - x) <= limit && Math.abs(InputHelper.mY - y) <= limit;
    }

    /**
     * Runs before the game's clickAndDragCards and handles taps on hand cards; real drags are left to the game.
     *
     * In touchscreen mode the game keeps a tapped card flagged as "dragging" after the finger lifts. It also keeps
     * the height it last had above the finger, so on a phone it rises out from under the touch point and is dropped.
     *
     * @return true if the touch was handled here and the game's own code must be skipped this frame
     */
    public static boolean beforeClickAndDrag(AbstractPlayer player) {
        if (!Settings.isTouchScreen || Settings.isControllerMode) {
            if (liftedCard != null && liftedCard == player.hoveredCard) {
                player.releaseCard();
            }
            forgetCard();
            return false;
        }
        AbstractCard card = player.hoveredCard;
        if (card == null || player.inSingleTargetMode) {
            forgetCard();
            if (card == null) {
                setInspectCount(player, 0);
            }
            return false;
        }
        if (liftedCard != card) liftedCard = null;
        if (pressedCard != card) pressedCard = null;

        if (InputHelper.justClickedLeft) {
            if (!card.isHoveredInHand(1.0f)) {
                // Touched something else: put this card down and let the touch reach what is under the finger.
                player.releaseCard();
                forgetCard();
                InputHelper.isMouseDown = true;
                if (player.hand.getHoveredCard() != null) {
                    InputHelper.touchDown = true; // the game sees a fresh press on that card next frame
                } else {
                    InputHelper.justClickedLeft = true;
                }
                return false;
            }
            pressedCard = card;
            pressMoved = false;
            pressX = InputHelper.mX;
            pressY = InputHelper.mY;
            pressCardX = card.target_x;
            if (liftedCard == null) {
                setInspectCount(player, 0);
                return false; // the game picks the card up
            }
            InputHelper.justClickedLeft = false;
            player.isDraggingCard = true;
            return true;
        }

        if (pressedCard == null) {
            return false;
        }
        if (!player.isDraggingCard) {
            pressedCard = null;
            return false;
        }
        // The game moves the cursor to the card's centre on the first press, so that spot also counts as "not moved".
        if (!pressMoved && !near(pressX, pressY) && !near(card.current_x, AbstractCard.IMG_HEIGHT / 2.0f)) {
            pressMoved = true;
            liftedCard = null;
        }
        if (!InputHelper.justReleasedClickLeft) {
            return !pressMoved;
        }
        pressedCard = null;
        if (pressMoved) {
            if (player.isHoveringDropZone) {
                return false; // the game plays it
            }
            putDown(player);
            return true;
        }
        if (liftedCard == null) {
            liftedCard = card;
            setInspectCount(player, 1);
            return true;
        }
        retapLiftedCard(player, card);
        return true;
    }

    /** Runs after clickAndDragCards: holds a tapped card at the chosen height. */
    public static void afterClickAndDrag(AbstractPlayer player) {
        AbstractCard card = player.hoveredCard;
        if (!Settings.isTouchScreen || Settings.isControllerMode || card == null || player.inSingleTargetMode) {
            return;
        }
        boolean held = pressedCard == card && !pressMoved;
        boolean lifted = liftedCard == card && pressedCard == null;
        if (!held && !lifted) {
            return;
        }
        card.target_y = liftedCardY(StS1CompatMod.readIntProp("sts1.touch.card_lift_pct", 50, 0, 100), Settings.scale);
        card.target_x = pressCardX;
        if (lifted) {
            // The game drops a card the cursor isn't on. Keep it on the card, below the play zone (350 units).
            int x = (int) card.current_x;
            int y = (int) Math.min(card.current_y, 240.0f * Settings.scale);
            moveCursor(x, y);
        }
    }

    private static void moveCursor(int x, int y) {
        InputHelper.mX = x;
        InputHelper.mY = y;
        if (Gdx.input != null) {
            Gdx.input.setCursorPosition(x, Settings.HEIGHT - y);
        }
    }

    private static void retapLiftedCard(AbstractPlayer player, AbstractCard card) {
        RetapAction action = RetapAction.fromProperty();
        if (action == RetapAction.NONE) {
            return;
        }
        if (action == RetapAction.PLAY && playCardMethod != null
                && card.hasEnoughEnergy() && card.canUse(player, null)) {
            try {
                if (card.target == AbstractCard.CardTarget.ENEMY
                        || card.target == AbstractCard.CardTarget.SELF_AND_ENEMY) {
                    aimWithTaps(player, card);
                } else {
                    playCardMethod.invoke(player);
                    setInspectCount(player, 0);
                    InputHelper.moveCursorToNeutralPosition();
                }
                forgetCard();
                return;
            } catch (Throwable t) {
                System.err.println("[StS1Compat] Playing a lifted card by tap failed: " + t);
            }
        }
        putDown(player);
    }

    /** Aims the card so the next tap on an enemy plays it; a tap low on the screen, over the hand, cancels. */
    private static void aimWithTaps(AbstractPlayer player, AbstractCard card) throws IllegalAccessException {
        int x = Settings.WIDTH / 2;
        int y = (int) (Settings.HEIGHT * 0.5f);
        clickDragControlField.setBoolean(player, true); // without this the aim is cancelled when no finger is down
        hoverStartLineField.setFloat(player, 650.0f * Settings.scale); // the game cancels 400 units below this line
        arrowXField.setFloat(player, x);
        arrowYField.setFloat(player, y);
        player.inSingleTargetMode = true;
        player.isDraggingCard = false;
        card.untip();
        player.hand.refreshHandLayout();
        card.target_x = x;
        card.target_y = 260.0f * Settings.scale;
        card.targetDrawScale = 1.0f;
        moveCursor(x, y);
    }

    @SpirePatch2(
            clz = AbstractPlayer.class,
            method = "clickAndDragCards"
    )
    public static class TapToLiftPatch {
        public static SpireReturn<Boolean> Prefix(AbstractPlayer __instance) {
            StS1CompatMod.applyInitialRuntimeSettings();
            ensureReflection();
            return beforeClickAndDrag(__instance) ? SpireReturn.Return(true) : SpireReturn.Continue();
        }

        public static void Postfix(AbstractPlayer __instance) {
            afterClickAndDrag(__instance);
        }
    }
}
