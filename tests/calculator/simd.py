#!/usr/bin/env python3
"""simd.py <arm64|amd64>: writes the test of src/simd.x: each instruction with every register in every place, with one register in two
places and with its scratch register, against what it should give for vectors made at random. What it reads must stay as it is."""
import itertools
import sys

CPU = sys.argv[1]
ARM = CPU == "arm64"
V = [f"arm64.V{i}" for i in range(32)] if ARM else [f"amd64.XMM{i}" for i in range(16)]
# Without those of the stack, the frame and the system.
G = [f"arm64.X{i}" for i in range(29) if i != 18] if ARM else [f"amd64.{r}" for r in "RAX RCX RDX RBX RSI RDI R8 R9 R10 R11 R12 R13 R14 R15".split()]
LOST = {"arm64.V31"}  # by ANY and FIRST8

# Where things are at p: two vectors, the answer, what the registers of the two hold after it; lanes that are set or not, and those after.
A, B, ANSWER, A_AFTER, B_AFTER, M, M_AFTER = range(0, 112, 16)

HEAD = """// Written by tests/calculator/simd.py.
import arch.%s
import libc
import nacoo.src.simd

u64 seed = 88172645463325252
[u8; 112] room = []
int bad = 0

fn next():int {
    seed = seed ^ (seed << 13)
    seed = seed ^ (seed >> 7)
    seed = seed ^ (seed << 17)
    return (seed >> 8) as int
}

// Vectors that agree in half of their lanes; and of the lanes none is set, or one, or some.
fn fill(int round) {
    var one = next() %% 16
    for i in 0..16 {
        room[i] = next() as u8
        room[16 + i] = next() %% 2 == 0 ? room[i] : next() as u8
        room[32 + i] = 0x5a
        room[48 + i] = room[i]
        room[64 + i] = room[16 + i]
        var set = round %% 3 == 1 ? i == one : round %% 3 == 2 && next() %% 4 == 0
        room[80 + i] = set ? 255 : 0
        room[96 + i] = room[80 + i]
    }
}

fn kept(int from, int to):bool { return libc.memcmp(&room[from] as anyptr, &room[to] as anyptr, 16) == 0 }

fn answer():u64 { return *(&room[32] as anyptr as ptr<u64>) }

fn check(bool right, string name) {
    if right && kept(0, 48) && kept(16, 64) && kept(80, 96) { return }
    if bad < 10 { println('simd: wrong:', name) }
    bad += 1
}

fn splat(string name) {
    var right = true
    for i in 0..16 { right = right && room[32 + i] == room[0] }
    check(right, name)
}

fn eq(string name) {
    var right = true
    for i in 0..16 {
        u8 want = room[i] == room[16 + i] ? 255 : 0
        right = right && room[32 + i] == want
    }
    check(right, name)
}

fn twice(string name) {
    var right = true
    for i in 0..16 { right = right && room[32 + i] == 255 }
    check(right, name)
}

fn first():u64 {
    for i in 0..16 { if room[80 + i] != 0 { return i as u64 } }
    return 16
}

fn is_any(string name) { check((answer() != 0) == (first() < 16), name) }
fn is_first(string name) { check(answer() == first(), name) }
"""

cases = []


def case(kind, name, registers, *lines):
    cases.append((kind, name + " " + " ".join(r.split(".")[1] for r in registers), lines))


def pairs(xs, ys):
    """Each of both, with a low, a middle and the last of the others."""
    some = lambda l: [l[0], l[len(l) // 2], l[-1]]
    return sorted(set(itertools.product(xs, some(ys))) | set(itertools.product(some(xs), ys)))


for d, a in pairs(V, G):
    case("splat", "SPLAT8", (d, a), f"u64 {a} = LD [p]", f"u8x16 {d} = simd.SPLAT8 {a}", f"[p + {ANSWER}] = VST {d}")
some = [V[0], V[7], V[8], V[-1]]
for d, a, b in sorted(set(itertools.product(some, repeat=3)) | {(V[i], V[i - 1], V[i - 2]) for i in range(len(V))}):
    load = [f"u8x16 {a} = VLD [p]"] + ([f"u8x16 {b} = VLD [p + {B}]"] if a != b else [])
    after = ([f"[p + {A_AFTER}] = VST {a}"] if a != d else []) + ([f"[p + {B_AFTER}] = VST {b}"] if b not in (a, d) else [])
    case("twice" if a == b else "eq", "EQ8", (d, a, b), *load, f"u8x16 {d} = simd.EQ8 {a}, {b}", f"[p + {ANSWER}] = VST {d}", *after)
for op, kind in (("ANY", "is_any"), ("FIRST8", "is_first")):
    for d, m in pairs(G, V):
        after = [f"[p + {M_AFTER}] = VST {m}"] if m not in LOST else []
        case(kind, op, (d, m), f"u8x16 {m} = VLD [p + {M}]", f"u64 {d} = simd.{op} {m}", f"[p + {ANSWER}] = ST {d}", *after)

print(HEAD % CPU)
for i, (kind, name, lines) in enumerate(cases):
    print(f"#target {CPU}\nasm case{i}(ptr<u8> p) {{\n" + "".join(f"    {l}\n" for l in lines) + "    RET\n}")
STEP = 50  # cases in one function
for at in range(0, len(cases), STEP):
    print(f"\nfn cases{at}(ptr<u8> p, int round) {{")
    for i, (kind, name, _) in list(enumerate(cases))[at:at + STEP]:
        print(f"    fill(round)\n    case{i}(p)\n    {kind}('{name}')")
    print("}")
print("\nfn main() {\n    var p = &room[0]\n    for round in 0..60 {")
print("\n".join(f"        cases{at}(p, round)" for at in range(0, len(cases), STEP)))
print(f"    }}\n    if bad > 0 {{\n        println('simd: wrong', bad, 'times')\n        libc.exit(1)\n    }}\n    println('simd: {len(cases)} cases')\n}}")
