#!/usr/bin/env python3
"""Check the app's UI translations.

Source text in code is English, wrapped in L("...") (Swift), StS1L(@"...") (ObjC),
sts1_l10n("...") (C) or L10n.t("...") (Java). Each native/l10n/<lang>.lproj/Localizable.strings
maps that English text to a translation. This fails when:
  - a wrapped string has no entry in a translation file,
  - a translation's format placeholders differ from the English text's,
  - a string literal in code contains Chinese (it should be English, wrapped).
Unused entries are reported as warnings.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
L10N = ROOT / "native" / "l10n"
SOURCES = [(ROOT / "native", ("*.swift", "*.m", "*.c")), (ROOT / "java", ("*.java",))]
# Language names written in their own script, on purpose, and test fixtures.
HAN_ALLOWED = {"native/workshop/SwiftSteam/Library/SteamAppInfo.swift"}
HAN_ALLOWED_DIRS = ("java/sts1-tests/",)
# The Chinese counting unit, used only when the UI language is Chinese.
HAN_ALLOWED_LINES = {'? (10_000, "万")'}

STR = r'"((?:[^"\\\n]|\\.)*)"'
CALLS = [
    re.compile(r'(?<![\w.])L\(\s*' + STR),
    re.compile(r'StS1L\(\s*@' + STR),
    re.compile(r'sts1_l10n\(\s*' + STR),
    re.compile(r'L10n\.t\(\s*' + STR),
]
HAN = re.compile(r'[\u4e00-\u9fff]')
LITERAL = re.compile(r'@?' + STR)
PLACEHOLDER = re.compile(r'%(?:\d+\$)?(?:@|l?[dus]|lu|ld|%)')


COMMENT_LINE = re.compile(r'^\s*(//|/\*|\*(\s|/|$))')


def strip_comment(line):
    return "" if COMMENT_LINE.match(line) else line


def parse_strings(path):
    text = path.read_text(encoding="utf-8")
    text = re.sub(r'/\*.*?\*/', '', text, flags=re.S)
    return dict(re.findall(STR + r'\s*=\s*' + STR + r'\s*;', text))


def placeholders(s):
    found = PLACEHOLDER.findall(s)
    return sorted(p for p in found if p != "%%")


def main():
    keys = {}  # english -> first location
    problems = []
    for base, globs in SOURCES:
        for g in globs:
            for path in sorted(base.rglob(g)):
                rel = path.relative_to(ROOT).as_posix()
                for no, line in enumerate(path.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
                    code = strip_comment(line)
                    if not code:
                        continue
                    for rx in CALLS:
                        for m in rx.finditer(code):
                            keys.setdefault(m.group(1), f"{rel}:{no}")
                    if rel in HAN_ALLOWED or rel.startswith(HAN_ALLOWED_DIRS) or code.strip() in HAN_ALLOWED_LINES:
                        continue
                    for m in LITERAL.finditer(code):
                        if HAN.search(m.group(1)):
                            problems.append(f"{rel}:{no}: Chinese in a string literal; write English and wrap it: {m.group(0)[:60]}")

    langs = sorted(p for p in L10N.glob("*.lproj") if (p / "Localizable.strings").exists())
    for lproj in langs:
        table = parse_strings(lproj / "Localizable.strings")
        for k, where in sorted(keys.items(), key=lambda kv: kv[1]):
            if k not in table:
                problems.append(f"{where}: no {lproj.stem} translation for \"{k}\"")
            elif placeholders(k) != placeholders(table[k]):
                problems.append(f"{lproj.stem}: placeholders differ for \"{k}\" -> \"{table[k]}\"")
        for k in sorted(set(table) - set(keys)):
            print(f"warning: {lproj.stem} has an unused entry \"{k}\"")

    for p in problems:
        print(p)
    print(f"{len(keys)} strings, {len(langs)} translation(s), {len(problems)} problem(s)")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
