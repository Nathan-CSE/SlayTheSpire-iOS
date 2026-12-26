package io.sts1ios.compat;

import com.evacipated.cardcrawl.modthespire.lib.SpirePatch2;
import com.megacrit.cardcrawl.cards.AbstractCard;
import com.megacrit.cardcrawl.core.CardCrawlGame;
import com.megacrit.cardcrawl.core.Settings;
import com.megacrit.cardcrawl.helpers.Hitbox;
import com.megacrit.cardcrawl.helpers.input.InputHelper;
import com.megacrit.cardcrawl.relics.AbstractRelic;
import com.megacrit.cardcrawl.screens.CardRewardScreen;
import com.megacrit.cardcrawl.screens.SingleCardViewPopup;
import com.megacrit.cardcrawl.screens.SingleRelicViewPopup;
import com.megacrit.cardcrawl.shop.ShopScreen;
import com.megacrit.cardcrawl.shop.StoreRelic;

import java.util.List;
import java.util.function.LongSupplier;

/**
 * A double tap (or, if chosen in quick settings, touch and hold) on a reward or shop card or a shop relic opens the
 * game's inspect view, which is where the upgrade preview is. On a computer that is a right-click.
 * A single tap still only selects.
 */
public final class InspectPatches {
    static final long DOUBLE_TAP_MS = 400L;
    static final long HOLD_MS = 450L;
    /** How far a holding finger may drift, in the game's 1080p units. */
    private static final float HOLD_SLOP = 30f;

    static LongSupplier clock = System::currentTimeMillis;

    private static Object lastTapped;
    private static long lastTapMs;
    private static Object held;
    private static long heldSinceMs;
    private static int heldX, heldY;
    /** The finger that opened a relic by holding is still down. */
    private static boolean openedByHold;
    /** An inspect view is open, or the tap that closed it hasn't been lifted yet. */
    private static boolean inspecting;

    private InspectPatches() {}

    private static boolean popupOpen() {
        return CardCrawlGame.cardPopup.isOpen || CardCrawlGame.relicPopup.isOpen;
    }

    private static boolean touchMode() {
        return Settings.isTouchScreen && !Settings.isControllerMode;
    }

    private static boolean holdMode() {
        return "hold".equals(System.getProperty("sts1.touch.inspect_gesture"));
    }

    /**
     * Keeps taps made in the inspect view away from the screen behind it. The view closes on the press, so without
     * this the lift counts as a tap on empty space, which deselects the card and hides its confirm button.
     */
    static void shieldScreenBehind() {
        if (!touchMode()) return;
        if (popupOpen()) {
            inspecting = true;
            InputHelper.justReleasedClickLeft = false;
        } else if (inspecting && !InputHelper.isMouseDown) {
            inspecting = false;
            InputHelper.justReleasedClickLeft = false;
        }
    }

    /** Runs after the game's update, when hitboxes know where the finger is. True once, when the hold is long enough. */
    static boolean isHeld(Object item, Hitbox hb) {
        if (!touchMode() || !holdMode() || popupOpen()) return false;
        if (InputHelper.justClickedLeft) {
            if (hb.hovered) {
                held = item;
                heldSinceMs = clock.getAsLong();
                heldX = InputHelper.mX;
                heldY = InputHelper.mY;
            } else if (held == item) {
                held = null;
            }
        }
        if (held != item) return false;
        boolean moved = Math.hypot(InputHelper.mX - heldX, InputHelper.mY - heldY) > HOLD_SLOP * Settings.scale;
        if (!InputHelper.isMouseDown || !hb.hovered || moved) {
            held = null;
            return false;
        }
        if (clock.getAsLong() - heldSinceMs < HOLD_MS) return false;
        held = null;
        hb.clickStarted = false; // lifting the finger shouldn't also select
        return true;
    }

    static void openIfHeld(List<AbstractCard> cards) {
        if (cards == null) return;
        for (AbstractCard card : cards) {
            if (isHeld(card, card.hb)) {
                CardCrawlGame.cardPopup.open(card);
                return;
            }
        }
    }

    /** Reads the tap before the game's update uses it up. */
    static boolean isTapped(Hitbox hb) {
        return touchMode() && !popupOpen()
                && InputHelper.justReleasedClickLeft && hb.clickStarted && hb.hovered;
    }

    static AbstractCard tappedCard(List<AbstractCard> cards) {
        if (cards != null) {
            for (AbstractCard card : cards) {
                if (isTapped(card.hb)) return card;
            }
        }
        return null;
    }

    static boolean isSecondTap(Object tapped) {
        long now = clock.getAsLong();
        boolean second = !holdMode() && tapped == lastTapped && now - lastTapMs <= DOUBLE_TAP_MS;
        lastTapped = second ? null : tapped; // a third quick tap starts over
        lastTapMs = now;
        return second;
    }

    /** After the game's update, so the tap still selects the card and shows its confirm button. */
    static void finish(AbstractCard tapped) {
        if (tapped != null && isSecondTap(tapped)) CardCrawlGame.cardPopup.open(tapped);
    }

    @SpirePatch2(clz = CardRewardScreen.class, method = "update", optional = true)
    public static class RewardPatch {
        private static AbstractCard tapped;

        public static void Prefix(CardRewardScreen __instance) {
            shieldScreenBehind();
            tapped = tappedCard(__instance.rewardGroup);
        }

        public static void Postfix(CardRewardScreen __instance) {
            finish(tapped);
            openIfHeld(__instance.rewardGroup);
        }
    }

    @SpirePatch2(clz = ShopScreen.class, method = "update", optional = true)
    public static class ShopCardPatch {
        private static AbstractCard tapped;

        public static void Prefix(ShopScreen __instance) {
            shieldScreenBehind();
            tapped = tappedCard(__instance.coloredCards);
            if (tapped == null) tapped = tappedCard(__instance.colorlessCards);
        }

        public static void Postfix(ShopScreen __instance) {
            finish(tapped);
            openIfHeld(__instance.coloredCards);
            openIfHeld(__instance.colorlessCards);
        }
    }

    @SpirePatch2(clz = StoreRelic.class, method = "update", optional = true)
    public static class ShopRelicPatch {
        private static AbstractRelic tapped;

        public static void Prefix(StoreRelic __instance) {
            AbstractRelic relic = __instance.relic;
            tapped = relic != null && !__instance.isPurchased && isTapped(relic.hb) ? relic : null;
        }

        public static void Postfix(StoreRelic __instance) {
            if (tapped != null && isSecondTap(tapped)) CardCrawlGame.relicPopup.open(tapped);
            AbstractRelic relic = __instance.relic;
            if (relic != null && !__instance.isPurchased && isHeld(relic, relic.hb)) {
                CardCrawlGame.relicPopup.open(relic);
                openedByHold = true;
            }
        }
    }

    /** The relic view closes when a finger lifts outside it, which would be the finger that opened it by holding. */
    @SpirePatch2(clz = SingleRelicViewPopup.class, method = "update", optional = true)
    public static class RelicPopupPatch {
        public static void Prefix() {
            if (!openedByHold || InputHelper.isMouseDown) return;
            openedByHold = false;
            InputHelper.justReleasedClickLeft = false;
        }
    }

    /**
     * Makes the inspect view work by touch. The game decides whether a press is outside the card using last frame's
     * checkbox state. A mouse hovers first, but a finger doesn't, so tapping "View Upgrade" closed the view.
     * Tapping the card itself now also switches the upgrade preview on and off.
     */
    @SpirePatch2(clz = SingleCardViewPopup.class, method = "update", optional = true)
    public static class CardPopupPatch {
        public static void Prefix(Hitbox ___upgradeHb, Hitbox ___betaArtHb) {
            if (!Settings.isTouchScreen || Settings.isControllerMode) return;
            if (___upgradeHb != null) ___upgradeHb.update(___upgradeHb.x, ___upgradeHb.y);
            if (___betaArtHb != null) ___betaArtHb.update(___betaArtHb.x, ___betaArtHb.y);
        }

        public static void Postfix(SingleCardViewPopup __instance, AbstractCard ___card, Hitbox ___cardHb) {
            if (!Settings.isTouchScreen || Settings.isControllerMode || !__instance.isOpen || ___cardHb == null) return;
            if (InputHelper.justClickedLeft && ___cardHb.hovered) ___cardHb.clickStarted = true;
            if (!___cardHb.clicked) return;
            ___cardHb.clicked = false;
            if (SingleCardViewPopup.enableUpgradeToggle && ___card.canUpgrade()) {
                SingleCardViewPopup.isViewingUpgrade = !SingleCardViewPopup.isViewingUpgrade;
            }
        }
    }
}
