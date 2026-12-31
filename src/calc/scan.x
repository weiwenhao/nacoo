// scan.x: the two loops that every query goes through a hundred times, sixteen bytes at once
mod calc

import nacoo.src.simd

// Where from `from` on the next `c` is among the `n` bytes at `p`; `n` when there is none.
pub asm next_byte(ptr<u8> p, i64 from, i64 n, u8 c):i64 {
    u8x16 want = simd.SPLAT8 c
    i64 i = from
blocks:
    i64 end = ADD i, 16
    BGT end, n, rest
    u8x16 v = VLD [p + i]
    v = simd.EQ8 v, want
    u64 some = simd.ANY v
    BNE some, 0, hit
    i = end
    JMP blocks
hit:
    u64 at = simd.FIRST8 v
    i = ADD i, at
    RET i
rest:
    BGE i, n, over
    u8 x = LD [p + i]
    BEQ x, c, over
    i = ADD i, 1
    JMP rest
over:
    RET i
}

// Where in the `m` bytes at `p`, a|b|c, one of the words is the `n` at `w`, one at least; -1 for nowhere. Behind it stands a | or nothing,
// or with another `stop` that one. A word begins where its first letter is and a | before it, which is told of 16 places at a time.
pub asm word_in(ptr<u8> w, i64 n, ptr<u8> p, i64 m, u8 stop):i64 {
    u8 bar = 124
    u8 first = LD [w]
    BEQ first, bar, none
    u8x16 firsts = simd.SPLAT8 first
    u8x16 bars = simd.SPLAT8 bar
    // The last place where it can stand.
    i64 last = SUB m, n
    i64 i = 0
    BLT last, i, none
    u8 x = LD [p]
    BEQ x, first, begins
next:
    i = ADD i, 1
blocks:
    i64 end = ADD i, 16
    BGT end, m, rest
    u8x16 here = VLD [p + i]
    u8x16 before = VLD [p + i - 1]
    here = simd.EQ8 here, firsts
    before = simd.EQ8 before, bars
    here = VAND here, before
    u64 some = simd.ANY here
    BNE some, 0, hit
    i = end
    JMP blocks
hit:
    u64 at = simd.FIRST8 here
    i = ADD i, at
begins:
    BGT i, last, none
    i64 k = 1
same:
    i64 j = ADD i, k
    BGE k, n, whole
    x = LD [p + j]
    u8 y = LD [w + k]
    BNE x, y, next
    BEQ x, bar, next
    k = ADD k, 1
    JMP same
whole:
    BEQ j, m, ends
    x = LD [p + j]
    BNE x, stop, next
    RET i
ends:
    BNE stop, bar, none
    RET i
rest:
    BGT i, last, none
    x = LD [p + i]
    BNE x, first, next
    x = LD [p + i - 1]
    BNE x, bar, next
    JMP begins
none:
    i = -1
    RET i
}
