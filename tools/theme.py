#!/usr/bin/env python3
"""theme.py <tinycast> [-v]: holds the colors and icons of both versions against Tinycast's source.

What is not in its source is the system's: system.tsv has those of macOS 26, as `tools/colors.sh` prints them.
Says which color comes from nowhere and which icon, tint or gradient differs; -v where each color comes from."""
import re, sys, os

T, HERE = sys.argv[1], os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
def read(p): return open(p, encoding='utf-8').read()
def model(p): return read(os.path.join(T, 'Tinycast', p))
theme = model('DesignSystem/Theme.swift')
bad = 0
def say(*a):
    global bad; bad += 1; print(*a)

# --- colors: name -> (dark, light) as 0xAARRGGBB
def ink(w, a): v = round(w * 255); return int(a * 255 + .5) << 24 | v << 16 | v << 8 | v
known = {}
for m in re.finditer(r'(\w+)\s*(?::\s*\w+)?\s*=\s*(?:Colors\.)?ramp\(dark:\s*([\d.]+),\s*light:\s*([\d.]+)\)', theme):
    known[m[1]] = (ink(1, float(m[2])), ink(0, float(m[3])))
num = r'\.srgbInk\(([\d.]+),\s*alpha:\s*([\d.]+)\)'
for m in re.finditer(r'(\w+)\s*=\s*(?:Colors\.)?adaptive\(\s*dark:\s*' + num + r',\s*light:\s*' + num, theme):
    known[m[1]] = (ink(float(m[2]), float(m[3])), ink(float(m[4]), float(m[5])))
for m in re.finditer(r'(\w+)\s*=\s*Color\(nsColor: ' + num + r'\)', theme): known[m[1]] = (ink(float(m[2]), float(m[3])),) * 2
# Those written where they are used, in what is taken over of it.
for d, _, xs in os.walk(os.path.join(T, 'Tinycast')):
    if re.search(r'/Features/(?!Launcher|Settings|HotKeys|Clipboard|FileSearch|Emoji|SystemActions|Onboarding)', d + '/'): continue
    for x in xs:
        if not x.endswith('.swift'): continue
        for i, l in enumerate(read(os.path.join(d, x)).splitlines(), 1):
            for m in re.finditer(r'(\.primary|\.white|\.black)\.opacity\(((?:[^()]|\([^()]*\))*)\)', l):
              for k in map(float, re.findall(r'\b[01](?:\.\d+)?\b', m[2])): known[f'{x}:{i} {k}'] = {'.primary': (ink(1, k), ink(0, k)), '.white': (ink(1, k),) * 2, '.black': (ink(0, k),) * 2}[m[1]]
for l in read(f'{HERE}/tools/system.tsv').splitlines():
    n, d, a = l.split('\t'); known['system ' + n] = (int(d, 16), int(a, 16))
def near(a, b): return all(abs((a >> s & 255) - (b >> s & 255)) <= 1 for s in (0, 8, 16, 24))
def origin(d, a): return [n for n, (x, y) in known.items() if near(d, x) and near(a, y)]

ours = {'nax': [], 'rs': []}
s = read(f'{HERE}/src/ink.x')
for m in re.finditer(r'pub fn (\w+)\(\):u32 \{ return ink\(([\d.]+), ([\d.]+)\)', s): ours['nax'].append((m[1], ink(1, float(m[2])), ink(0, float(m[3]))))
for m in re.finditer(r'pub fn (\w+)\(\):u32 \{ return either\((0x\w+), (0x\w+)\)', s): ours['nax'].append((m[1], int(m[2], 16), int(m[3], 16)))
for f in sorted(x for x in os.listdir(f'{HERE}/src') if x.endswith('.x')):
    for i, l in enumerate(read(f'{HERE}/src/{f}').splitlines(), 1):
        for m in re.finditer(r'ink\.shade\(([\d.]+)\)', l): ours['nax'].append((f'{f}:{i}', ink(1, float(m[1])), ink(0, float(m[1]))))
        if f not in ('ink.x', 'disk.x'):
            for m in re.finditer(r'\b0x([0-9a-f]{8})\b', l): ours['nax'].append((f'{f}:{i}', int(m[1], 16), int(m[1], 16)))
n = lambda t: int(t.replace('_', ''), 16)
src = f'{HERE}/benchmark/cpui/src'
for f in sorted(os.path.relpath(os.path.join(d, x), src) for d, _, xs in os.walk(src) for x in xs if x.endswith('.rs')):
    s = read(f'{src}/{f}')
    for i, l in enumerate(s.splitlines(), 1):
        w = re.search(r'const (\w+): Tone', l); w = w[1] if w else f'{f}:{i}'
        for m in re.finditer(r'Tone::ink\(([\d.]+), ([\d.]+)\)', l): ours['rs'].append((w, ink(1, float(m[1])), ink(0, float(m[2]))))
        for m in re.finditer(r'Tone::shade\(([\d.]+)\)', l): ours['rs'].append((w, ink(1, float(m[1])), ink(0, float(m[1]))))
        for m in re.finditer(r'Tone::pair\((0x\w+), (0x\w+)\)', l): ours['rs'].append((w, n(m[1]), n(m[2])))
        for m in re.finditer(r'Tone::one\((0x\w+)\)', l): ours['rs'].append((w, n(m[1]), n(m[1])))
# A line that says "drawn by the system" has a color measured in a picture of the model, for want of any source, and one that says
# "nacoo's own" has none of the model's.
seen, drawn, own = [], {'nax': set(), 'rs': set()}, {'nax': set(), 'rs': set()}
for v, d_ in (('nax', f'{HERE}/src'), ('rs', src)):
    for f in (os.path.relpath(os.path.join(d, x), d_) for d, _, xs in os.walk(d_) for x in xs if x.endswith(('.x', '.rs'))):
        for i, l in enumerate(read(f'{d_}/{f}').splitlines(), 1):
            for says, of in (('drawn by the system', drawn), ("nacoo's own", own)):
                if says in l: w = re.search(r'(?:const|pub fn) (\w+)', l); of[v] |= {f'{f}:{i}'} | ({w[1]} if w else set())
for v, all_ in ours.items():
    for name, d, a in all_:
        if name in own[v]: continue
        o = [] if name in drawn[v] else origin(d, a)
        if '-v' in sys.argv and o: print(v, name, '%08x %08x' % (d, a), '=', ', '.join(o))
        if not o and name in drawn[v]: seen.append((v, name))
        elif not o: say(v, name, '%08x %08x' % (d, a), 'comes from nowhere')
for v, name in dict.fromkeys(seen): print(v, name, 'drawn by the system, measured')

# --- gradients of the tiles
fill = theme[theme.index('static func fill(_ tint'):]
grad = {m[1]: (int(m[2], 16), int(m[3], 16)) for m in re.finditer(r'case \.(\w+): ramp\(0x(\w+), 0x(\w+)\)', fill[:fill.index('darkInk')])}
rs = read(f'{HERE}/benchmark/cpui/src/ink.rs')
for m in re.finditer(r'Tint::(\w+) => \((0x\w+), (0x\w+)\)', rs):
    g = tuple(n(m[k]) & 0xffffff for k in (2, 3))
    if grad.get(m[1].lower()) != g: say('rs gradient', m[1], g, 'is', grad.get(m[1].lower()))
nx = read(f'{HERE}/src/ink.x')
def ends(f):
    b = nx[nx.index(f'fn {f}('):]; b = b[:b.index('\n}')]
    out = {m[1].lower(): int(m[2], 16) & 0xffffff for m in re.finditer(r't == ([A-Z]+) \{ return (0x\w+)', b)}
    out['brown'] = int(re.findall(r'\n    return (0x\w+)', b)[-1], 16) & 0xffffff
    return out
top, low = ends('tint_top'), ends('tint_bottom')
for t, g in grad.items():
    if (top.get(t), low.get(t)) != g: say('nax gradient', t, top.get(t), low.get(t), 'is', g)

# --- icons: id -> (symbol, tint)
def cases(body):
    out = {}
    for m in re.finditer(r'case ((?:\.\w+,?\s*)+):\s*(?:return )?(?:"([^"]+)"|\.(\w+))', body):
        for c in re.findall(r'\.(\w+)', m[1]): out[c] = m[2] or m[3]
    return out
def part(s, a, b): i = s.index(a); return s[i:s.index(b, i)]
act = model('Features/SystemActions/Model/SystemAction.swift')
cmd = model('Features/Launcher/Model/CommandID.swift')
tab = model('Features/Settings/SettingsTab.swift')
want = {}
sy, ti, na = cases(part(act, 'func symbol(for', 'func tint(for')), cases(part(act, 'func tint(for', 'sessionEndingMessage')), cases(part(act, 'func name(for', 'func symbol(for'))
for c in sy: want[na[c]] = (sy[c], ti[c])
sy, ti, na = cases(part(cmd, 'var sfSymbol', 'var tint')), cases(part(cmd, 'var tint', 'init(_ action')), cases(part(cmd, 'var name', 'var sfSymbol') if 'var name' in cmd else cmd)
for c in sy:
    if c in ti and c in na: want[na[c].replace('Tinycast', 'Nacoo')] = (sy[c], ti[c])
tabs = {}
sy, ti = cases(part(tab, 'var systemImage', 'var tint')), cases(part(tab, 'var tint', 'enum SettingsSection'))
for c in sy: tabs[re.sub(r'([A-Z])', lambda m: '-' + m[1].lower(), c)] = (sy[c], ti[c])
got = {'nax': {}, 'rs': {}}
for m in re.finditer(r"(?:act|command)\('[^']+', '([^']+)', '([^']+)', ink\.(\w+)\)", read(f'{HERE}/src/items.x')): got['nax'][m[1]] = (m[2], m[3].lower())
for m in re.finditer(r'"([^"]+)",\s*"([^"]+)",\s*Tint::(\w+)', read(f'{HERE}/benchmark/cpui/src/items.rs')): got['rs'][m[1]] = (m[2], m[3].lower())
for v, g in got.items():
    ok = 0
    for name, x in g.items():
        if name not in want: say(v, 'icon', name, x, 'has no such name in the source')
        elif want[name] != x: say(v, 'icon', name, x, 'is', want[name])
        else: ok += 1
    print(v, 'icons as in the source:', ok)
pages = {'nax': re.findall(r"page\('([^']+)', '[^']+', '([^']+)', ink\.(\w+)", read(f'{HERE}/src/panes.x')),
         'rs': re.findall(r'\("([^"]+)",\s*"[^"]+",\s*"([^"]+)",\s*Tint::(\w+)', read(f'{src}/settings.rs'))}
for v, g in pages.items():
    ok = 0
    for t, sym, tint in g:
        if tabs.get(t) != (sym, tint.lower()): say(v, 'page', t, (sym, tint.lower()), 'is', tabs.get(t))
        else: ok += 1
    print(v, 'pages as in the source:', ok)
sys.exit(bad > 0)
