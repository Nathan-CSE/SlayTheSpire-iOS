package com.megacrit.cardcrawl.cards;

import java.util.ArrayList;

public class CardGroup {
    public ArrayList<AbstractCard> group = new ArrayList<>();
    public AbstractCard getHoveredCard() {
        for (AbstractCard c : group) {
            if (c.isHoveredInHand(0.7f)) return c;
        }
        return null;
    }
    public void refreshHandLayout() {}
}
