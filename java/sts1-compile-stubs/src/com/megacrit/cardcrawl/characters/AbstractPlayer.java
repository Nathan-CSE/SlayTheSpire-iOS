package com.megacrit.cardcrawl.characters;

import com.megacrit.cardcrawl.cards.AbstractCard;
import com.megacrit.cardcrawl.cards.CardGroup;
import com.megacrit.cardcrawl.helpers.input.InputHelper;
import com.megacrit.cardcrawl.monsters.AbstractMonster;
import com.megacrit.cardcrawl.screens.stats.CharStat;

public class AbstractPlayer {
    public enum PlayerClass {
        IRONCLAD, THE_SILENT, DEFECT, WATCHER
    }

    public PlayerClass chosenClass = PlayerClass.IRONCLAD;
    public CardGroup hand = new CardGroup();
    public AbstractCard hoveredCard;
    public AbstractCard toHover;
    public boolean isDraggingCard;
    public boolean isHoveringDropZone;
    public boolean inSingleTargetMode;
    private AbstractMonster hoveredMonster;
    private int touchscreenInspectCount;
    private boolean isUsingClickDragControl;
    private float hoverStartLine;
    private float arrowX;
    private float arrowY;

    public CharStat getCharStat() { return new CharStat(); }
    public void releaseCard() {
        InputHelper.justClickedLeft = false;
        InputHelper.justReleasedClickLeft = false;
        InputHelper.isMouseDown = false;
        inSingleTargetMode = false;
        isUsingClickDragControl = false;
        isHoveringDropZone = false;
        isDraggingCard = false;
        hoveredCard = null;
        touchscreenInspectCount = 0;
    }
    private boolean clickAndDragCards() { return false; }
    private void playCard() {
        hoveredCard = null;
        isDraggingCard = false;
    }
    public void updateInput() {}
    private void updateSingleTargetInput() {}
}
