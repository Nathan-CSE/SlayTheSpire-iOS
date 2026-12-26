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
        frameWithoutTouch(screen);
        now += 200;
        return lift(screen, relic, hb);
    }

    private static void frameWithoutTouch(CardRewardScreen screen) {
        InputHelper.isMouseDown = InputHelper.justReleasedClickLeft = false;
        InspectPatches.RewardPatch.Prefix(screen);
        InspectPatches.RewardPatch.Postfix(screen);
    }

    private static boolean lift(CardRewardScreen screen, StoreRelic relic, Hitbox hb) {
        boolean cardOpen = CardCrawlGame.cardPopup.isOpen;
        hb.hovered = hb.clickStarted = InputHelper.justReleasedClickLeft = true;
        InspectPatches.RewardPatch.Prefix(screen);
        InspectPatches.ShopRelicPatch.Prefix(relic);
        InspectPatches.RewardPatch.Postfix(screen);
        InspectPatches.ShopRelicPatch.Postfix(relic);
        hb.hovered = hb.clickStarted = InputHelper.justReleasedClickLeft = false;
        return (CardCrawlGame.cardPopup.isOpen && !cardOpen) || CardCrawlGame.relicPopup.isOpen;
    }

    private static long now = 1_000_000L;

    /** One frame with the finger down (or just lifted) over a hitbox. Returns whether an inspect view is open. */
    private static boolean frame(CardRewardScreen screen, StoreRelic relic, Hitbox hb, boolean press, boolean down) {
        InputHelper.justClickedLeft = press;
        InputHelper.justReleasedClickLeft = !down;
        InputHelper.isMouseDown = down;
        if (CardCrawlGame.relicPopup.isOpen) InspectPatches.RelicPopupPatch.Prefix();
        InspectPatches.RewardPatch.Prefix(screen);
        InspectPatches.ShopRelicPatch.Prefix(relic);
        hb.hovered = true;
        if (press) hb.clickStarted = true;
        InspectPatches.RewardPatch.Postfix(screen);
        InspectPatches.ShopRelicPatch.Postfix(relic);
        InputHelper.justClickedLeft = false;
        return CardCrawlGame.cardPopup.isOpen || CardCrawlGame.relicPopup.isOpen;
    }

    private static String runHold(CardRewardScreen screen, StoreRelic relic, AbstractCard card) {
        System.setProperty("sts1.touch.inspect_gesture", "hold");
        CardCrawlGame.cardPopup.isOpen = CardCrawlGame.relicPopup.isOpen = false;
        frame(screen, relic, card.hb, false, false); // the closing tap has ended
        if (tap(screen, relic, card.hb) || tap(screen, relic, card.hb)) return "a double tap shouldn't open in hold mode";
        if (frame(screen, relic, card.hb, true, true)) return "a press alone shouldn't open";
        now += InspectPatches.HOLD_MS - 1;
        if (frame(screen, relic, card.hb, false, true)) return "a short hold shouldn't open";
        now += 1;
        if (!frame(screen, relic, card.hb, false, true)) return "a long hold should open";
        if (card.hb.clickStarted) return "a hold shouldn't also select the card";
        CardCrawlGame.cardPopup.isOpen = false;
        frame(screen, relic, card.hb, false, false);

        frame(screen, relic, card.hb, true, true);
        InputHelper.mX += 200;
        now += InspectPatches.HOLD_MS * 2;
        if (frame(screen, relic, card.hb, false, true)) return "a drag shouldn't open";
        frame(screen, relic, card.hb, false, false);
        card.hb.hovered = false;

        frame(screen, relic, relic.relic.hb, true, true);
        now += InspectPatches.HOLD_MS;
        if (!frame(screen, relic, relic.relic.hb, false, true)) return "holding a relic should open it";
        InputHelper.justReleasedClickLeft = true;
        InputHelper.isMouseDown = false;
        InspectPatches.RelicPopupPatch.Prefix();
        if (InputHelper.justReleasedClickLeft) return "lifting the holding finger shouldn't close the relic view";
        InputHelper.justReleasedClickLeft = true;
        InspectPatches.RelicPopupPatch.Prefix();
        if (!InputHelper.justReleasedClickLeft) return "a later tap should reach the relic view";
        return null;
    }

    /** The tap that closes the inspect view mustn't deselect the card behind it. */
    private static String runClosingTap(CardRewardScreen screen) {
        CardCrawlGame.relicPopup.isOpen = false;
        CardCrawlGame.cardPopup.isOpen = true;
        InputHelper.isMouseDown = false;
        InputHelper.justReleasedClickLeft = true;
        InspectPatches.RewardPatch.Prefix(screen);
        if (InputHelper.justReleasedClickLeft) return "taps in the inspect view shouldn't reach the reward screen";
        CardCrawlGame.cardPopup.isOpen = false;
        InputHelper.isMouseDown = true; // closed on the press
        InspectPatches.RewardPatch.Prefix(screen);
        InputHelper.isMouseDown = false;
        InputHelper.justReleasedClickLeft = true;
        InspectPatches.RewardPatch.Prefix(screen);
        if (InputHelper.justReleasedClickLeft) return "the tap that closes the view shouldn't reach the reward screen";
        InputHelper.justReleasedClickLeft = true;
        InspectPatches.RewardPatch.Prefix(screen);
        if (!InputHelper.justReleasedClickLeft) return "the next tap should reach the reward screen";
        return null;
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
        String gesture = System.getProperty("sts1.touch.inspect_gesture");
        try {
            InspectPatches.clock = () -> now;
            System.setProperty("sts1.touch.inspect_gesture", "doubleTap");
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
            if (tap(screen, relic, b.hb)) return "one tap after closing should only select";
            if (!tap(screen, relic, b.hb)) return "a double tap should open it again after closing";
            tap(screen, relic, b.hb);
            now += InspectPatches.DOUBLE_TAP_MS;
            if (tap(screen, relic, b.hb)) return "two slow taps shouldn't count as a double tap";
            if (tap(screen, relic, relic.relic.hb)) return "the first tap on a relic should only select";
            if (!tap(screen, relic, relic.relic.hb)) return "the second tap on a relic should open it";
            String failure = runClosingTap(screen);
            if (failure == null) failure = runHold(screen, relic, a);
            if (failure != null) return failure;
            System.setProperty("sts1.touch.inspect_gesture", "doubleTap");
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
            InspectPatches.clock = System::currentTimeMillis;
            if (gesture == null) System.clearProperty("sts1.touch.inspect_gesture");
            else System.setProperty("sts1.touch.inspect_gesture", gesture);
            InputHelper.isMouseDown = InputHelper.justReleasedClickLeft = InputHelper.justClickedLeft = false;
            Settings.isTouchScreen = touch;
            Settings.isControllerMode = controller;
            SingleCardViewPopup.isViewingUpgrade = false;
            CardCrawlGame.cardPopup.isOpen = CardCrawlGame.relicPopup.isOpen = false;
        }
    }
}
