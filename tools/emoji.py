#!/usr/bin/env python3
"""emoji.py <EmojiData.generated.swift> <zh-Hans.txt>: data/emoji.tsv, from Tinycast's tables.

A line: the emoji, its category, 1 when it takes a skin tone, its name, its keywords, its Chinese keywords."""
import pathlib, sys

root = pathlib.Path(__file__).resolve().parent.parent
more = {}
for l in open(sys.argv[2], encoding="utf-8"):
    glyph, bar, words = l.rstrip("\n").partition("|")
    if bar:
        more[glyph] = words
out = []
for l in open(sys.argv[1], encoding="utf-8"):
    part = l.rstrip("\n").split("|")
    if len(part) != 5 or l.startswith("//"):
        continue
    glyph, name, kind, tone, words = part
    out.append("\t".join([glyph, kind, "1" if tone and tone != "0" else "", name, words, more.get(glyph, "")]))
(root / "data/emoji.tsv").write_text("\n".join(out) + "\n", encoding="utf-8")
print(len(out), "emoji")
