package com.megacrit.cardcrawl.screens;

import com.megacrit.cardcrawl.cards.AbstractCard;

public class SingleCardViewPopup {
    public static boolean isViewingUpgrade;
    public static boolean enableUpgradeToggle = true;
    public boolean isOpen;
    public void open(AbstractCard card) { isOpen = true; }
}
