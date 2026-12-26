package com.megacrit.cardcrawl.helpers;

import java.util.HashMap;
import java.util.Map;

public class Prefs {
    public Map<String, String> data = new HashMap<>();
    public String filepath = "";
    public void putBoolean(String key, boolean value) { data.put(key, Boolean.toString(value)); }
    public void flush() {}
}
