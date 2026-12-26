package io.sts1ios.compat;

import com.megacrit.cardcrawl.core.Settings;
import com.megacrit.cardcrawl.helpers.input.InputHelper;
import com.megacrit.cardcrawl.ui.panels.RenamePopup;
import com.megacrit.cardcrawl.ui.panels.SeedPanel;

import java.lang.reflect.Field;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/** In the compat package so it can replace the keyboard. Returns a description of the first failure, or null. */
public final class TextEntryChecks {
    private TextEntryChecks() {}

    public static String run() throws Exception {
        List<String> calls = new ArrayList<>();
        TextEntryPatches.Keyboard real = TextEntryPatches.keyboard;
        float scale = Settings.scale, optionY = Settings.OPTION_Y;
        int w = Settings.WIDTH, h = Settings.HEIGHT;
        TextEntryPatches.keyboard = new TextEntryPatches.Keyboard() {
            @Override void open(String text, float bottom) { calls.add("open:" + text + ":" + Math.round(bottom * 100)); }
            @Override void close() { calls.add("close"); }
        };
        try {
            Settings.scale = 1f; Settings.WIDTH = 1920; Settings.HEIGHT = 1080; Settings.OPTION_Y = 508f;
            InputHelper.justClickedLeft = false;
            RenamePopup name = new RenamePopup();
            Field shown = RenamePopup.class.getDeclaredField("shown");
            Field wait = RenamePopup.class.getDeclaredField("waitTimer");
            shown.setAccessible(true); wait.setAccessible(true);
            RenamePopup.textField = "";
            TextEntryPatches.RenamePopupPatch.Postfix(name);
            if (!calls.isEmpty()) return "a closed box must not open the keyboard";
            shown.setBoolean(name, true);
            TextEntryPatches.RenamePopupPatch.Postfix(name);
            TextEntryPatches.RenamePopupPatch.Postfix(name);
            if (!calls.equals(Arrays.asList("open::68"))) return "the box must open the keyboard once, got " + calls;

            RenamePopup.textField = "abc";
            TextEntryPatches.BackspacePatch.Prefix(null, 67);
            TextEntryPatches.BackspacePatch.Prefix(null, 30);
            TextEntryPatches.RenamePopupPatch.Prefix(name);
            if (!"ab".equals(RenamePopup.textField) || wait.getFloat(name) < 0.3f) return "backspace must delete exactly one letter";

            calls.clear();
            InputHelper.justClickedLeft = true;
            InputHelper.mX = 860; InputHelper.mY = 388; // Yes button
            TextEntryPatches.RenamePopupPatch.Postfix(name);
            if (!calls.isEmpty()) return "tapping a button must not open the keyboard";
            InputHelper.mX = 960; InputHelper.mY = 520;
            TextEntryPatches.RenamePopupPatch.Postfix(name);
            if (!calls.equals(Arrays.asList("open:ab:68"))) return "tapping the box must open the keyboard, got " + calls;
            InputHelper.justClickedLeft = false;

            calls.clear();
            shown.setBoolean(name, false);
            TextEntryPatches.RenamePopupPatch.Postfix(name);
            TextEntryPatches.RenamePopupPatch.Postfix(name);
            if (!calls.equals(Arrays.asList("close"))) return "closing the box must close the keyboard once, got " + calls;

            calls.clear();
            SeedPanel seed = new SeedPanel();
            SeedPanel.textField = "5XYZ";
            seed.shown = true;
            TextEntryPatches.SeedPanelPatch.Postfix(seed);
            TextEntryPatches.BackspacePatch.Prefix(null, 67);
            seed.shown = false;
            TextEntryPatches.SeedPanelPatch.Postfix(seed);
            if (!calls.equals(Arrays.asList("open:5XYZ:68", "close")) || !"5XY".equals(SeedPanel.textField)) {
                return "the seed box must behave the same, got " + calls + " " + SeedPanel.textField;
            }
            return null;
        } finally {
            TextEntryPatches.keyboard = real;
            Settings.scale = scale; Settings.OPTION_Y = optionY; Settings.WIDTH = w; Settings.HEIGHT = h;
        }
    }
}
