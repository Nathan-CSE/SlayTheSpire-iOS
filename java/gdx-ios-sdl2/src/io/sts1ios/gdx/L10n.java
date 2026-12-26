package io.sts1ios.gdx;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.Collections;
import java.util.HashMap;
import java.util.Map;

/**
 * App UI language for text the Java side shows (loading screen, fatal errors, mod reports).
 * Same scheme as native/sts1_l10n.m: the source text is English and
 * {@code <bundle>/<lang>.lproj/Localizable.strings} maps it to the translation. The native host
 * passes the resolved language as {@code -Dsts1.ios.lang}.
 */
public final class L10n {
    private static volatile Map<String, String> table;

    private L10n() {
    }

    /**
     * Translate English text. With arguments, each {@code %@} (or {@code %1$@}, {@code %2$@})
     * takes an argument, and {@code %%} is a literal percent sign, as in the Swift helper.
     */
    public static String t(String english, Object... args) {
        if (english == null) return "";
        String text = table().get(english);
        if (text == null || text.isEmpty()) text = english;
        return args.length == 0 ? text : format(text, args);
    }

    private static Map<String, String> table() {
        Map<String, String> t = table;
        if (t == null) {
            t = Collections.emptyMap();
            String lang = System.getProperty("sts1.ios.lang", "en");
            String bundle = System.getProperty("sts1.ios.bundle");
            if (bundle != null && !lang.isEmpty() && !"en".equals(lang)) {
                File f = new File(new File(bundle, lang + ".lproj"), "Localizable.strings");
                try {
                    t = parseStrings(new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8));
                } catch (Exception e) {
                    System.err.println("[l10n] could not read " + f + ": " + e);
                }
            }
            table = t;
        }
        return t;
    }

    /** Substitute {@code %@}, {@code %N$@} and {@code %%}. */
    public static String format(String text, Object... args) {
        StringBuilder out = new StringBuilder(text.length() + 16);
        int next = 0;
        for (int i = 0; i < text.length(); i++) {
            char c = text.charAt(i);
            if (c != '%' || i + 1 >= text.length()) {
                out.append(c);
                continue;
            }
            char d = text.charAt(i + 1);
            if (d == '%') {
                out.append('%');
                i++;
            } else if (d == '@') {
                out.append(next < args.length ? String.valueOf(args[next]) : "");
                next++;
                i++;
            } else if (Character.isDigit(d)) {
                int j = i + 1;
                while (j < text.length() && Character.isDigit(text.charAt(j))) j++;
                if (j + 1 < text.length() && text.charAt(j) == '$' && text.charAt(j + 1) == '@') {
                    int n = Integer.parseInt(text.substring(i + 1, j)) - 1;
                    out.append(n >= 0 && n < args.length ? String.valueOf(args[n]) : "");
                    i = j + 1;
                } else {
                    out.append(c);
                }
            } else {
                out.append(c);
            }
        }
        return out.toString();
    }

    /** Parse a .strings file of {@code "key" = "value";} entries with C-style comments. */
    public static Map<String, String> parseStrings(String src) {
        Map<String, String> map = new HashMap<>();
        int[] pos = {0};
        while (true) {
            skipSpace(src, pos);
            if (pos[0] >= src.length()) break;
            String key = readQuoted(src, pos);
            skipSpace(src, pos);
            if (key == null || pos[0] >= src.length() || src.charAt(pos[0]) != '=') break;
            pos[0]++;
            skipSpace(src, pos);
            String value = readQuoted(src, pos);
            skipSpace(src, pos);
            if (value == null || pos[0] >= src.length() || src.charAt(pos[0]) != ';') break;
            pos[0]++;
            map.put(key, value);
        }
        return map;
    }

    private static void skipSpace(String s, int[] pos) {
        int i = pos[0];
        while (i < s.length()) {
            char c = s.charAt(i);
            if (Character.isWhitespace(c) || c == '\uFEFF') {
                i++;
            } else if (s.startsWith("//", i)) {
                int e = s.indexOf('\n', i);
                i = e < 0 ? s.length() : e + 1;
            } else if (s.startsWith("/*", i)) {
                int e = s.indexOf("*/", i + 2);
                i = e < 0 ? s.length() : e + 2;
            } else {
                break;
            }
        }
        pos[0] = i;
    }

    private static String readQuoted(String s, int[] pos) {
        int i = pos[0];
        if (i >= s.length() || s.charAt(i) != '"') return null;
        StringBuilder b = new StringBuilder();
        for (i++; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c == '"') {
                pos[0] = i + 1;
                return b.toString();
            }
            if (c == '\\' && i + 1 < s.length()) {
                char e = s.charAt(++i);
                switch (e) {
                    case 'n': b.append('\n'); break;
                    case 't': b.append('\t'); break;
                    case 'r': b.append('\r'); break;
                    case 'U':
                    case 'u':
                        if (i + 4 < s.length()) {
                            b.append((char) Integer.parseInt(s.substring(i + 1, i + 5), 16));
                            i += 4;
                        }
                        break;
                    default: b.append(e);
                }
            } else {
                b.append(c);
            }
        }
        return null;
    }
}
