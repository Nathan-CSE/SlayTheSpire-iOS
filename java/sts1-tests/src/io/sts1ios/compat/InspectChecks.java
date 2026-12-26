package io.sts1ios.compat;

import com.megacrit.cardcrawl.cards.AbstractCard;
import com.megacrit.cardcrawl.core.CardCrawlGame;
import com.megacrit.cardcrawl.core.Settings;
import com.megacrit.cardcrawl.helpers.Hitbox;
import com.megacrit.cardcrawl.helpers.input.InputHelper;
import com.megacrit.cardcrawl.relics.AbstractRelic;
import com.megacrit.cardcrawl.screens.CardRewardScreen;
import com.megacrit.cardcrawl.screens.SingleCardViewPopup;
import com.megacrit.cardcrawl.shop.StoreRelic;

/** Same package as InspectPatches to drive its patches directly. Returns the first failure, or null. */
public final class InspectChecks {
    private InspectChecks() {}

    /** One finger lift over a hitbox. Returns whether an inspect view opened. */
    private static boolean tap(CardRewardScreen screen, StoreRelic relic, Hitbox hb) {
        CardCrawlGame.cardPopup.isOpen = false;
        CardCrawlGame.relicPopup.isOpen = false;
        return lift(screen, relic, hb);
    }

    private static boolean lift(CardRewardScreen screen, StoreRelic relic, Hitbox hb) {
        boolean cardOpen = CardCrawlGame.cardPopup.isOpen;
        hb.hovered = hb.clickStarted = InputHelper.justReleasedClickLeft = true;
        InspectPatches.RewardPatch.Prefix(screen);
        InspectPatches.ShopRelicPatch.Prefix(relic);
        InspectPatches.RewardPatch.Postfix();
        InspectPatches.ShopRelicPatch.Postfix();
        hb.hovered = hb.clickStarted = InputHelper.justReleasedClickLeft = false;
        return (CardCrawlGame.cardPopup.isOpen && !cardOpen) || CardCrawlGame.relicPopup.isOpen;
    }

    /** A tap on the card in the inspect view: a press, then a lift. Returns whether the upgrade is showing. */
    private static boolean tapInspected(SingleCardViewPopup popup, AbstractCard card, Hitbox hb) {
        InputHelper.justClickedLeft = hb.hovered = true;
        InspectPatches.CardPopupPatch.Postfix(popup, card, hb);
        InputHelper.justClickedLeft = false;
        hb.clicked = hb.clickStarted; // what Hitbox.update does on release
        hb.clickStarted = false;
        InspectPatches.CardPopupPatch.Postfix(popup, card, hb);
        hb.clicked = hb.hovered = false;
        return SingleCardViewPopup.isViewingUpgrade;
    }

    public static String run() {
        boolean touch = Settings.isTouchScreen, controller = Settings.isControllerMode;
        try {
            Settings.isTouchScreen = true;
            Settings.isControllerMode = false;
            CardRewardScreen screen = new CardRewardScreen();
            AbstractCard a = new AbstractCard(), b = new AbstractCard();
            screen.rewardGroup.add(a);
            screen.rewardGroup.add(b);
            StoreRelic relic = new StoreRelic();
            relic.relic = new AbstractRelic();

            if (tap(screen, relic, a.hb)) return "the first tap should only select";
            if (tap(screen, relic, b.hb)) return "tapping another card should only select it";
            if (!tap(screen, relic, b.hb)) return "the second tap should open the inspect view";
            if (lift(screen, relic, b.hb)) return "taps on an open inspect view shouldn't reach the card behind it";
            if (!tap(screen, relic, b.hb)) return "it should open again after closing";
            if (tap(screen, relic, relic.relic.hb)) return "the first tap on a relic should only select";
            if (!tap(screen, relic, relic.relic.hb)) return "the second tap on a relic should open it";
            relic.isPurchased = true;
            if (tap(screen, relic, relic.relic.hb)) return "a bought relic shouldn't open";
            tap(screen, relic, a.hb);
            Settings.isTouchScreen = false;
            if (tap(screen, relic, a.hb)) return "mouse mode should be left to the game";

            Settings.isTouchScreen = true;
            SingleCardViewPopup popup = new SingleCardViewPopup();
            popup.isOpen = true;
            Hitbox cardHb = new Hitbox();
            if (!tapInspected(popup, a, cardHb)) return "tapping the inspected card should show its upgrade";
            if (tapInspected(popup, a, cardHb)) return "tapping it again should show the normal card";
            a.upgraded = true;
            if (tapInspected(popup, a, cardHb)) return "a card that can't be upgraded shouldn't toggle";
            Settings.isTouchScreen = false;
            if (tapInspected(popup, b, cardHb)) return "mouse mode shouldn't toggle on a card click";
            return null;
        } finally {
            Settings.isTouchScreen = touch;
            Settings.isControllerMode = controller;
            SingleCardViewPopup.isViewingUpgrade = false;
            CardCrawlGame.cardPopup.isOpen = CardCrawlGame.relicPopup.isOpen = false;
        }
    }
}
