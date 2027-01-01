#!/usr/bin/env python3
"""words.py <Localizable.xcstrings>...: data/words.tsv, the interface's words in Simplified Chinese.

The catalogs are Tinycast's: that of the app and that of its calculator. Taken are the keys that stand as a literal in the sources
here; the key is the English text. A line that was added by hand, of a text that the catalogs have not, stays as long as the sources
have the text."""
import json, pathlib, re, sys

root = pathlib.Path(__file__).resolve().parent.parent
literal = re.compile(r"'((?:[^'\\\n]|\\.)*)'|\"((?:[^\"\\\n]|\\.)*)\"")
used = set()
for p in [*root.glob("src/**/*.x"), *root.glob("benchmark/cpui/src/**/*.rs"), *root.glob("native/**/*.m")]:
    for m in literal.finditer(p.read_text()):
        s = m.group(1) if m.group(1) is not None else m.group(2)
        # What stands there is mostly what Linux calls things.
        if p.parent.name == "mac" and " " not in s:
            continue
        used.add(s.replace("\\n", "\n").replace("\\'", "'").replace('\\"', '"').replace("\\t", "\t"))


# A unit's symbol, not the height in the catalog.
used.discard("H")
better = {
    # Quantities, which the catalog has as a region, as going faster and as doing something by force.
    "Area": "面积",
    "Acceleration": "加速度",
    "Force": "力",
    # The guide, where the catalog goes word by word and does not tell what is to be done.
    "Paste in Active App": "授予辅助功能权限",
    "Grant Access": "去授权",
    "Grant Access…": "去授权…",
    "Try Your Shortcut": "设置快捷键",
    "Press %@ to open Nacoo, or type a new shortcut.": "按 %@ 打开 Nacoo，按下其他组合键可更改。",
    "Set Up Your Launcher": "设置快捷键",
    "Type the shortcut you want to open Nacoo with.": "按下组合键，设为打开 Nacoo 的快捷键。",
    "It’s free on this Mac, and you can change it anytime.": "此快捷键未被占用，可随时更改。",
    "Disable or change it where it’s assigned to use it in Nacoo.": "如需使用，请先在原 App 或系统设置中停用或更改。",
    "Press a different shortcut.": "请换用其他快捷键。",
    "Turn off Spotlight’s shortcut and use it for Nacoo.": "关闭 Spotlight 的快捷键，改由 Nacoo 使用。",
    "%@ now opens Nacoo": "%@ 已设为 Nacoo 的快捷键",
}


def value(entry, lang):
    unit = entry.get("localizations", {}).get(lang)
    if not unit:
        return None
    if "stringUnit" in unit:
        return unit["stringUnit"]["value"]
    plural = unit.get("variations", {}).get("plural", {})
    return plural["other"]["stringUnit"]["value"] if "other" in plural else None


def line(s):
    return s.replace("Tinycast", "Nacoo").replace("\\", "\\\\").replace("\n", "\\n").replace("\t", "\\t")


strings = {}
for catalog in reversed(sys.argv[1:]):
    strings.update(json.load(open(catalog))["strings"])
table = root / "data/words.tsv"
known = {line(key) for key in strings}
out = []
for key, entry in sorted(strings.items()):
    ours = key.replace("Tinycast", "Nacoo")
    if ours not in used:
        continue
    zh = better.get(ours) or value(entry, "zh-Hans") or key
    en = value(entry, "en") or key
    out.append("\t".join([line(key), line(zh)] + ([line(en)] if en != key else [])))
ours = {line(s) for s in used}
out += [l for l in table.read_text().splitlines() if l.split("\t")[0] in ours and l.split("\t")[0] not in known]
out.sort(key=lambda l: l.split("\t")[0].replace("Nacoo", "Tinycast"))
table.write_text("\n".join(out) + "\n")
print(len(out), "words")
