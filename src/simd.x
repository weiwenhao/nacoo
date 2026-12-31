// simd.x: the vector instructions that nax's asm has no name for, as far as nacoo needs them, for arm64 and amd64
import arch.arm64

// --- machine code of amd64 -------------------------------------------------------------------------------------------------

const fn cat([u8] a, [u8] b):[u8] {
    for v in b { a.push(v) }
    return a
}

// Prefix, 0f, op, two registers, and a number unless it is -1.
const fn sse(u8 prefix, u8 op, u8 reg, u8 rm, int imm):[u8] {
    [u8] code = []
    if prefix != 0 { code.push(prefix) }
    code.push(0x40 | ((reg >> 3) << 2) | (rm >> 3))
    code.push(0x0f)
    code.push(op)
    code.push(0xc0 | ((reg & 7) << 3) | (rm & 7))
    if imm >= 0 { code.push(imm as u8) }
    return code
}

// The same with a general register.
const fn x86(u8 prefix, u8 rex, u8 op, u8 reg, u8 rm):[u8] {
    [u8] code = []
    if prefix != 0 { code.push(prefix) }
    code.push(rex | ((reg >> 3) << 2) | (rm >> 3))
    code.push(0x0f)
    code.push(op)
    code.push(0xc0 | ((reg & 7) << 3) | (rm & 7))
    return code
}

const fn sse_mov(u8 d, u8 s):[u8] {
    [u8] none = []
    if d == s { return none }
    return sse(0x66, 0x6f, d, s, -1)
}

// d = a op b where the order does not matter.
const fn sse_swap(u8 op, u8 d, u8 a, u8 b):[u8] {
    if d == b { return sse(0x66, op, d, a, -1) }
    return cat(sse_mov(d, a), sse(0x66, op, d, b, -1))
}

// --- instructions ----------------------------------------------------------------------------------------------------------

// A byte in all sixteen lanes.
#target arm64
pub inst SPLAT8(reg a):(vreg d) -> {
    return 0x4e010c00 | (a.id << 5) | d.id
}

#target amd64
pub inst SPLAT8(reg a):(vreg d) -> {
    u8 x = d.id as u8
    [u8] code = x86(0x66, 0x40, 0x6e, x, a.id as u8)
    return cat(code, cat(sse(0x66, 0x60, x, x, -1), cat(sse(0xf2, 0x70, x, x, 0), sse(0x66, 0x6c, x, x, -1))))
}

// 0xff in each lane where a and b are the same, else 0.
#target arm64
pub inst EQ8(vreg a, vreg b):(vreg d) -> {
    return 0x6e208c00 | (b.id << 16) | (a.id << 5) | d.id
}

#target amd64
pub inst EQ8(vreg a, vreg b):(vreg d) -> {
    return sse_swap(0x74, d.id as u8, a.id as u8, b.id as u8)
}

// Not 0 when a lane of what EQ8 gave is set.
#target arm64
pub inst ANY(vreg m):(reg64 d, arm64.V31 _) -> {
    // umaxp v31, m, m; fmov d, d31
    return [0x6e20a400 | (m.id << 16) | (m.id << 5) | 31, 0x9e660000 | (31 << 5) | d.id]
}

#target amd64
pub inst ANY(vreg m):(reg64 d) -> {
    return sse(0x66, 0xd7, d.id as u8, m.id as u8, -1)
}

// The number of the first lane that is, 16 for none.
#target arm64
pub inst FIRST8(vreg m):(reg64 d, arm64.V31 _) -> {
    // shrn v31.8b, m.8h, 4: four bits for a byte; fmov d, d31; rbit d; clz d; lsr d, 2
    u32 dd = (d.id << 5) | d.id
    return [0x0f0c8400 | (m.id << 5) | 31, 0x9e660000 | (31 << 5) | d.id, 0xdac00000 | dd, 0xdac01000 | dd, 0xd342fc00 | dd]
}

#target amd64
pub inst FIRST8(vreg m):(reg64 d) -> {
    // pmovmskb d, m; or d, 0x10000; bsf d, d
    u8 dd = d.id as u8
    u8 low = dd & 7
    [u8] end = [0x40 | (dd >> 3), 0x81, 0xc8 | low, 0, 0, 1, 0, 0x40 | ((dd >> 3) << 2) | (dd >> 3), 0x0f, 0xbc, 0xc0 | (low << 3) | low]
    return cat(sse(0x66, 0xd7, dd, m.id as u8, -1), end)
}
