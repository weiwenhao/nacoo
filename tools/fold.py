#!/usr/bin/env python3
# fold.py: src/mac/own_fold.x, what the letters of Latin, Greek, Cyrillic, Armenian and Georgian are without case and accents.
#   python3 tools/fold.py > src/mac/own_fold.x
import unicodedata


def plain(c):
    base = [d for d in unicodedata.normalize("NFD", chr(c)) if not unicodedata.combining(d)]
    low = "".join(base).lower()
    return ord(low) if len(low) == 1 and ord(low) < 0x10000 else c


def table(name, first, last):
    print(f"[u16; {last - first + 1}] {name} = [")
    row = [str(plain(c)) for c in range(first, last + 1)]
    for i in range(0, len(row), 24):
        print("    " + ", ".join(row[i:i + 24]) + ",")
    print("]")


print("#!target linux, windows\nmod mac\n")
print("// own_fold.x: letters without case and accents, made by tools/fold.py")
print("const FOLDS_FIRST = 0xC0\nconst FOLDS_LAST = 0x58F\nconst MORE_FIRST = 0x1E00\nconst MORE_LAST = 0x1FFF\n")
table("folds", 0xC0, 0x58F)
print()
table("more_folds", 0x1E00, 0x1FFF)
