package com.megacrit.cardcrawl.cards;

import com.megacrit.cardcrawl.helpers.Hitbox;
import com.megacrit.cardcrawl.helpers.input.InputHelper;
import java.util.ArrayList;

public class AbstractCard {
    public enum CardTarget { ENEMY, ALL_ENEMY, SELF, NONE, SELF_AND_ENEMY, ALL }
    public static float IMG_HEIGHT = 420f;
    public String cardID = "";
    public CardTarget target = CardTarget.NONE;
    public Hitbox hb = new Hitbox();
    public float current_x;
    public float current_y;
    public float target_x;
    public float target_y;
    public float angle;
    public float targetAngle;
    public float drawScale = 0.75f;
    public float targetDrawScale = 0.75f;
    public boolean isLocked;
    public boolean fadingOut;
    public boolean isHoveredInHand(float scale) {
        return Math.abs(InputHelper.mX - current_x) < 150f * scale
                && Math.abs(InputHelper.mY - current_y) < IMG_HEIGHT * scale / 2f;
    }
    public void hover() {}
    public void unhover() {}
    public void untip() {}
    public void stopGlowing() {}
    public boolean hasEnoughEnergy() { return true; }
    public boolean canUse(com.megacrit.cardcrawl.characters.AbstractPlayer p, com.megacrit.cardcrawl.monsters.AbstractMonster m) { return true; }
    public boolean upgraded;
    public boolean canUpgrade() { return !upgraded; }
    public void applyPowers() {}
    public void calculateCardDamage(com.megacrit.cardcrawl.monsters.AbstractMonster m) {}
    public AbstractCard makeStatEquivalentCopy() { return this; }
}
