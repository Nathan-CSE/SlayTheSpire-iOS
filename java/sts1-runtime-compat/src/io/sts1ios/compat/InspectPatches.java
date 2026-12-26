package io.sts1ios.compat;

import com.evacipated.cardcrawl.modthespire.lib.SpirePatch2;
import com.megacrit.cardcrawl.cards.AbstractCard;
import com.megacrit.cardcrawl.core.CardCrawlGame;
import com.megacrit.cardcrawl.core.Settings;
import com.megacrit.cardcrawl.helpers.Hitbox;
import com.megacrit.cardcrawl.helpers.input.InputHelper;
import com.megacrit.cardcrawl.relics.AbstractRelic;
import com.megacrit.cardcrawl.screens.CardRewardScreen;
import com.megacrit.cardcrawl.shop.ShopScreen;
import com.megacrit.cardcrawl.shop.StoreRelic;

import java.util.List;

/**
 * Tapping a card or shop relic a second time opens the game's inspect view, which is where the upgrade preview is.
 * On a computer that is a right-click. In touchscreen mode the first tap only selects, and the game ignores a second.
 */
public final class InspectPatches {
    private static Object lastTapped;

    private InspectPatches() {}

    /** Reads the tap before the game's update uses it up. */
    static boolean isTapped(Hitbox hb) {
        return Settings.isTouchScreen && !Settings.isControllerMode
                && !CardCrawlGame.cardPopup.isOpen && !CardCrawlGame.relicPopup.isOpen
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
        boolean second = tapped == lastTapped;
        lastTapped = tapped;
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
            tapped = tappedCard(__instance.rewardGroup);
        }

        public static void Postfix() {
            finish(tapped);
        }
    }

    @SpirePatch2(clz = ShopScreen.class, method = "update", optional = true)
    public static class ShopCardPatch {
        private static AbstractCard tapped;

        public static void Prefix(ShopScreen __instance) {
            tapped = tappedCard(__instance.coloredCards);
            if (tapped == null) tapped = tappedCard(__instance.colorlessCards);
        }

        public static void Postfix() {
            finish(tapped);
        }
    }

    @SpirePatch2(clz = StoreRelic.class, method = "update", optional = true)
    public static class ShopRelicPatch {
        private static AbstractRelic tapped;

        public static void Prefix(StoreRelic __instance) {
            AbstractRelic relic = __instance.relic;
            tapped = relic != null && !__instance.isPurchased && isTapped(relic.hb) ? relic : null;
        }

        public static void Postfix() {
            if (tapped != null && isSecondTap(tapped)) CardCrawlGame.relicPopup.open(tapped);
        }
    }
}
