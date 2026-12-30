#!/usr/bin/env python3
"""words.py <Localizable.xcstrings>: data/words.tsv, the interface's words in Simplified Chinese.

The catalog is Tinycast's. Taken are the keys that stand as a literal in the sources here; the key is the English text."""
import json, pathlib, re, sys

root = pathlib.Path(__file__).resolve().parent.parent
literal = re.compile(r"'((?:[^'\\\n]|\\.)*)'|\"((?:[^\"\\\n]|\\.)*)\"")
used = set()
for p in [*root.glob("src/*.x"), *root.glob("benchmark/cpui/src/**/*.rs"), *root.glob("native/*.m")]:
    for m in literal.finditer(p.read_text()):
        s = m.group(1) if m.group(1) is not None else m.group(2)
        used.add(s.replace("\\n", "\n").replace("\\'", "'").replace('\\"', '"').replace("\\t", "\t"))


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


strings = json.load(open(sys.argv[1]))["strings"]
out = []
for key, entry in sorted(strings.items()):
    ours = key.replace("Tinycast", "Nacoo")
    if ours not in used:
        continue
    zh = value(entry, "zh-Hans") or key
    en = value(entry, "en") or key
    out.append("\t".join([line(key), line(zh)] + ([line(en)] if en != key else [])))
(root / "data/words.tsv").write_text("\n".join(out) + "\n")
print(len(out), "words")
