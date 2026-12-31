// token.x: a query as numbers, words and signs, and the patterns that phrases have
mod calc

import nacoo.src.str

// What a token is: a sign has its own code, those of two letters one below 32.
const XOR = 1
const LEFT = 2
const RIGHT = 3
const EQUAL = 4
const UNEQUAL = 5
const AT_MOST = 6
const AT_LEAST = 7
const NOT = 33
const PERCENT = 37
const AND = 38
const OPEN = 40
const CLOSE = 41
const TIMES = 42
const PLUS = 43
const COMMA = 44
const MINUS = 45
const OVER = 47
const LESS = 60
const MORE = 62
const TO_THE = 94
const OR = 124
const FLIP = 126
const ARROW = 256
const NUMBER = 257
// 10k, 1e5, 2 million: alone it is an answer already.
const SHORT = 258
// 0xff, with its base.
const LITERAL = 259
const WORD = 260

type token_t = struct {
    int kind
    f64 value
    u64 bits
    int base
    string name
}

fn tokens():vec<token_t> { return vec<token_t>.alloc(ar, token_t{}, 0) }

fn sign(int kind):token_t { return token_t{kind: kind} }
fn word(string name):token_t { return token_t{kind: WORD, name: name} }
fn figure(f64 v):token_t { return token_t{kind: NUMBER, value: v} }

#inline never
fn put(ptr<vec<token_t>> to, vec<token_t> from) {
    var i = 0
    for i < from.len() {
        to.push(from[i])
        i += 1
    }
}

fn token_t.says(*self, string name):bool { return self.kind == WORD && self.name == name }

// The number that stands there as such.
fn token_t.plain(*self):bool { return self.kind == NUMBER || self.kind == SHORT }

// to, in, as and the arrow.
#inline never
fn token_t.joins(*self):bool { return self.kind == ARROW || (self.kind == WORD && one_of(self.name, 'to|in|as')) }

#inline never
fn mentions(vec<token_t> t, string list):bool {
    var i = 0
    for i < t.len() {
        if t[i].kind == WORD && one_of(t[i].name, list) { return true }
        i += 1
    }
    return false
}

fn token_at(vec<token_t> t, int kind):int {
    var i = 0
    for i < t.len() {
        if t[i].kind == kind { return i }
        i += 1
    }
    return -1
}

// --- patterns ---------------------------------------------------------------------------------------------------------------

// What a pattern leaves open: from, to of each part.
type parts_t = struct {
    bool ok
    [int;10] ends
}

// Whether `t` is what stands at from..to of the pattern `p`: a word or a sign.
fn fits(ptr<token_t> t, string p, int from, int to):bool {
    if to == from + 1 && ((p[from] | 32) < 97 || (p[from] | 32) > 122) { return t.kind == (p[from] as int) }
    return t.kind == WORD && same(p, from, to, t.name)
}

// The whole query against a pattern like '_ % off _', whose _ stand for one token or more.
fn match_all(vec<token_t> t, string p):parts_t {
    var m = parts_t{}
    var at = 0
    var part = 0
    var i = 0
    for i < p.len() {
        var to = i
        for to < p.len() && p[to] != 32 {
            to += 1
        }
        if p[i] != 95 {
            if at >= t.len() || !fits(&t[at], p, i, to) { return m }
            at += 1
            i = to + 1
            continue
        }
        var end = t.len()
        if to < p.len() {
            var next = to + 1
            var stop = next
            for stop < p.len() && p[stop] != 32 {
                stop += 1
            }
            end = at + 1
            for end < t.len() && !fits(&t[end], p, next, stop) {
                end += 1
            }
            if end >= t.len() { return m }
        }
        if end <= at { return m }
        m.ends[part * 2] = at
        m.ends[part * 2 + 1] = end
        part += 1
        at = end
        i = to + 1
    }
    m.ok = at == t.len()
    return m
}

#inline never
fn parts_t.of(*self, vec<token_t> t, int n):vec<token_t> { return t[self.ends[n * 2]..self.ends[n * 2 + 1]] }

// Whether the tokens from `at` on are these words.
fn words_at(vec<token_t> t, int at, string p):bool {
    var i = 0
    var k = at
    for i < p.len() {
        var to = i
        for to < p.len() && p[to] != 32 {
            to += 1
        }
        if k >= t.len() || !fits(&t[k], p, i, to) { return false }
        k += 1
        i = to + 1
    }
    return true
}

fn wrap(ptr<vec<token_t>> to, vec<token_t> t) {
    to.push(sign(OPEN))
    put(to, t)
    to.push(sign(CLOSE))
}

// (a) op (b)
#inline never
fn both(vec<token_t> a, int op, vec<token_t> b):vec<token_t> {
    var out = tokens()
    wrap(&out, a)
    out.push(sign(op))
    wrap(&out, b)
    return out
}

// --- reading ----------------------------------------------------------------------------------------------------------------

fn letters_end(string s, int from):int {
    var i = from
    for i < s.len() {
        var g = glyph(s, i)
        if !letter(g[0]) { return i }
        i += g[1]
    }
    return i
}

fn space_end(string s, int from):int {
    var i = from
    for i < s.len() {
        var g = glyph(s, i)
        if !space(g[0]) { return i }
        i += g[1]
    }
    return i
}

fn digits_end(string s, int from):int {
    var i = from
    for i < s.len() && digit(s[i] as int) {
        i += 1
    }
    return i
}

#inline never
fn code_at(string s, int i):int {
    if i >= s.len() { return 0 }
    var g = glyph(s, i)
    return g[0]
}

// Where the words of `p`, one after the other, end behind `from`; -1 when others stand there.
fn follow(string s, int from, string p):int {
    var at = 0
    var end = from
    for at <= p.len() {
        var w = piece(p, &at, 32)
        var start = space_end(s, end)
        end = letters_end(s, start)
        if lower(s[start..end]) != w { return -1 }
    }
    return end
}

// The unit of km/h or fl oz, whose first word ends at `from`; '' for none. Only one of the table, so that 6/2(1+2) goes on dividing.
fn compound(string s, int from, string first):(string, int) {
    var c = code_at(s, from)
    if c != 47 && !space(c) { return ('', 0) }
    var g = glyph(s, from)
    var start = space_end(s, from + g[1])
    var end = start
    for end < s.len() {
        var h = glyph(s, end)
        if !letter(h[0]) && !numeral(h[0]) { break }
        end += h[1]
    }
    if end == start { return ('', 0) }
    var name = str.cat3(first, c == 47 ? '/' : ' ', s[start..end])
    if !ascii(name) { name = replace(replace(name, '²', '2'), '³', '3') }
    if !is_unit(name) { name = lower(name) }
    if !is_unit(name) { return ('', 0) }
    return (name, end)
}

fn length_mark(int c):string {
    if c == 34 || c == 0x2033 || c == 0x201d { return 'inch' }
    if c == 39 || c == 0x2032 || c == 0x2019 { return 'ft' }
    return ''
}

fn names_unit(string s, int from):bool {
    if from < s.len() {
        var mark = length_mark(code_at(s, from))
        if mark.len() > 0 { return true }
    }
    var start = space_end(s, from)
    var end = start
    for end < s.len() {
        var g = glyph(s, end)
        if !letter(g[0]) && (end == start || !numeral(g[0])) { break }
        end += g[1]
    }
    if end == start { return false }
    var name = s[start..end]
    if is_unit(name) || is_unit(lower(name)) { return true }
    var c = compound(s, end, name)
    return c[1] > 0
}

// Digits up to fifteen that no point follows, and where they end; -1 for none.
fn integer(string s, int from):(f64, int) {
    var end = digits_end(s, from)
    if end == from || end - from > 15 || (end < s.len() && s[end] == 46) { return (0.0, -1) }
    return (str.number(s[from..end]) as f64, end)
}

// 1 1/2 before a unit: 1 / 20ms and 5/2 - 1/2 go on dividing.
fn fraction_at(string s, int from):(f64, int) {
    f64 whole = 0.0
    var over = integer(s, from)
    if over[1] < 0 { return over }
    if space(code_at(s, over[1])) {
        whole = over[0]
        over = integer(s, space_end(s, over[1]))
        if over[1] < 0 { return over }
    }
    if over[1] >= s.len() || s[over[1]] != 47 { return (0.0, -1) }
    var under = integer(s, over[1] + 1)
    if under[1] < 0 || under[0] == 0.0 || !names_unit(s, under[1]) { return (0.0, -1) }
    return (whole + over[0] / under[0], under[1])
}

// A percent sign stands right behind its number, so only 12 % 5 is a remainder; 12% 5 and 12 % 5% are none.
fn remainder_at(string s, int at, vec<token_t> t):bool {
    if at == 0 || t.len() == 0 || !space(before(s, at)) { return false }
    var last = t[t.len() - 1].kind
    if last != CLOSE && last != NUMBER && last != SHORT && last != LITERAL { return false }
    var i = space_end(s, at + 1)
    if i >= s.len() || !digit(s[i] as int) { return false }
    for i < s.len() && (digit(s[i] as int) || s[i] == 46) {
        i += 1
    }
    i = space_end(s, i)
    return i == s.len() || s[i] != 37
}

// What a value ends with.
fn token_t.ends(*self):bool {
    var k = self.kind
    if k == WORD { return !one_of(self.name, 'to|in|of|mod|power|and') }
    return k == NUMBER || k == SHORT || k == LITERAL || k == CLOSE || k == NOT || k == PERCENT
}

// x between two values.
fn times_at(string s, int at, vec<token_t> t):bool {
    if at == 0 || t.len() == 0 || letter(before(s, at)) || !t[t.len() - 1].ends() { return false }
    var end = letters_end(s, at + 1)
    if end > at + 1 {
        var name = lower(s[at..end])
        if name == 'xor' || find(MONEY, name) >= 0 { return false }
    }
    var next = space_end(s, at + 1)
    if next >= s.len() { return space(before(s, at)) }
    var c = code_at(s, next)
    return !(c == CLOSE || c == NOT || c == PERCENT || c == TO_THE || c == OVER || c == COMMA || c == 61 || c == TIMES || c == 0xd7 || c == 0xf7 || c == 0x2212 || c == 0x2192)
}

// An operator that is spoken goes to `t`; where it ends, -1 for none.
fn spoken(string w, string s, int from, ptr<vec<token_t>> t):int {
    var c = code_at(s, from)
    if numeral(c) || mark(c) { return -1 }
    var n = nth(w, 'plus|minus|times|exponent|percent|percentage|squared|cubed|per|raised|divided|multiplied|to')
    if n < 0 { return -1 }
    if n < 6 {
        [int;6] signs = [PLUS, MINUS, TIMES, TO_THE, PERCENT, PERCENT]
        t.push(sign(signs[n]))
        return from
    }
    if n < 8 {
        t.push(sign(TO_THE))
        t.push(figure(n == 6 ? 2.0 : 3.0))
        return from
    }
    if n == 8 {
        var end = follow(s, from, 'cent')
        t.push(sign(end < 0 ? OVER : PERCENT))
        return end < 0 ? from : end
    }
    if n == 9 {
        var end = follow(s, from, 'to')
        if end < 0 { return -1 }
        t.push(sign(TO_THE))
        var more = follow(s, end, 'the power of')
        return more < 0 ? end : more
    }
    if n < 12 {
        var end = follow(s, from, 'by')
        if end >= 0 { t.push(sign(n == 10 ? OVER : TIMES)) }
        return end
    }
    var end = follow(s, from, 'the power of')
    if end < 0 {
        // 3 to the 9: a digit has to follow, so that `to the nearest 10` goes on rounding.
        end = follow(s, from, 'the')
        if end < 0 || !space(code_at(s, end)) || !numeral(code_at(s, space_end(s, end))) { return -1 }
    }
    t.push(sign(TO_THE))
    return end
}

// What a number is multiplied by: 13 million, and right behind money $5M and €2bn, where m and b cannot be meters or bytes. 0 for nothing.
fn magnitude(string s, int from, vec<token_t> t):(f64, int) {
    var start = space_end(s, from)
    var end = letters_end(s, start)
    if end == start || numeral(code_at(s, end)) || mark(code_at(s, end)) { return (0.0, 0) }
    [f64;5] scales = [1000.0, 1000000.0, 1000000000.0, 1000000000000.0, 1000000000000000.0]
    var n = nth(lower(s[start..end]), 'thousand|million|billion|trillion|quadrillion')
    if n < 0 && start == from && t.len() > 0 && t[t.len() - 1].kind == WORD && find(MONEY, t[t.len() - 1].name) >= 0 {
        n = nth(s[start..end], 'm|M|b|B|bn|t|T|tn')
        if n >= 0 { n = n < 2 ? 1 : (n < 5 ? 2 : 3) }
    }
    if n < 0 { return (0.0, 0) }
    return (scales[n], end)
}

// The k right behind a number is a thousand, but not in 10kg, nor in 300k to c, which are kelvins.
fn thousand(string s, int at):bool {
    if at >= s.len() || (s[at] | 32) != 107 { return false }
    var rest = lower(trim(s[(at + 1)..s.len()]))
    var i = 0
    for i < 4 {
        var joint = cell('to|in|->|→', i)
        if str.starts(rest, joint) {
            var u = unit(trim(rest[joint.len()..rest.len()]))
            if u != null && u.kind == TEMPERATURE { return false }
        }
        i += 1
    }
    var end = letters_end(s, at + 1)
    return end == at + 1 || find(MONEY, lower(s[(at + 1)..end])) >= 0
}

// The number at `i`; where it ends, -1 when it is too large for one.
fn number_at(string s, int from, bool commas, ptr<vec<token_t>> t):int {
    var i = from
    var point = false
    var split = false
    for i < s.len() {
        var c = s[i] as int
        if c == 44 && commas && i + 1 < s.len() && digit(s[i + 1] as int) {
            split = true
        } else if c == 46 && !point {
            point = true
        } else if !digit(c) {
            break
        }
        i += 1
    }
    var kind = NUMBER
    // Only right behind it: 2 e is 2 × e.
    if i < s.len() && (s[i] | 32) == 101 {
        var first = i + 1
        if first < s.len() && (s[first] == 43 || s[first] == 45) { first += 1 }
        var end = digits_end(s, first)
        if end > first {
            i = end
            kind = SHORT
        }
    }
    var text = s[from..i]
    if split { text = replace(text, ',', '') }
    var v = real(text)
    var value = v[1]
    if !v[0] || !finite(value) { return -1 }
    if thousand(s, i) {
        value = value * 1000.0
        i += 1
        kind = SHORT
    } else {
        var m = magnitude(s, i, *t)
        if m[1] > 0 {
            value = value * m[0]
            i = m[1]
            kind = SHORT
        }
    }
    if !finite(value) { return -1 }
    t.push(token_t{kind: kind, value: value})
    return i
}

// 0xff, 0b1010, 0o777; -1 when there is no digit behind the letter, or too many.
fn literal_at(string s, int from, ptr<vec<token_t>> t):int {
    var c = s[from + 1] | 32
    var base = c == 120 ? 16 : (c == 98 ? 2 : (c == 111 ? 8 : 0))
    if base == 0 { return -1 }
    u64 most = 0xffffffffffffffff
    u64 v = 0
    var i = from + 2
    for i < s.len() {
        var d = s[i] as int
        if digit(d) { d -= 48 } else if (d | 32) >= 97 && (d | 32) <= 102 { d = (d | 32) - 87 } else { break }
        if d >= base || v > most / (base as u64) { return -1 }
        v = v * (base as u64) + (d as u64)
        i += 1
    }
    if i == from + 2 { return -1 }
    t.push(token_t{kind: LITERAL, bits: v, base: base, value: v as f64})
    return i
}

// The word at `i`: a unit, money, an operator that is spoken.
fn word_at(string s, int from, ptr<vec<token_t>> t):int {
    var i = letters_end(s, from)
    if i < s.len() && digit(s[i] as int) {
        var prefix = lower(s[from..i])
        if !is_unit(prefix) && find(MONEY, prefix) >= 0 {
            t.push(word(prefix))
            return i
        }
    }
    var raised = false
    for i < s.len() {
        var g = glyph(s, i)
        var c = g[0]
        if c == 0xb2 || c == 0xb3 { raised = true } else if !letter(c) && c != 0xb0 && !digit(c) { break }
        i += g[1]
    }
    var text = s[from..i]
    if raised { text = replace(replace(text, '²', '2'), '³', '3') }
    var small = lower(text)
    if t.len() > 0 && (*t)[t.len() - 1].ends() {
        var end = spoken(small, s, i, t)
        if end >= 0 { return end }
    }
    if (small == 'squared' || small == 'cubed') && follow(s, i, 'root') >= 0 {
        t.push(word(small == 'squared' ? 'square' : 'cube'))
        return i
    }
    var c = compound(s, i, text)
    if c[1] > 0 {
        t.push(word(c[0]))
        return c[1]
    }
    t.push(word(is_unit(text) ? text : small))
    return i
}

// The sign at `i` and its bytes; 0 for what is none.
fn sign_at(string s, int i):(int, int) {
    var g = glyph(s, i)
    var c = g[0]
    var next = i + 1 < s.len() ? (s[i + 1] as int) : 0
    if c == TIMES && next == TIMES { return (TO_THE, 2) }
    if c == LESS && next == LESS { return (LEFT, 2) }
    if c == MORE && next == MORE { return (RIGHT, 2) }
    if next == 61 {
        if c == 61 { return (EQUAL, 2) }
        if c == NOT { return (UNEQUAL, 2) }
        if c == LESS { return (AT_MOST, 2) }
        if c == MORE { return (AT_LEAST, 2) }
    }
    if c == MINUS && next == MORE { return (ARROW, 2) }
    if c < 128 {
        if has_byte('+-*/()!%^&|~<>,', c) { return (c, 1) }
        return (0, 1)
    }
    if c == 0xd7 { return (TIMES, 2) }
    if c == 0xf7 { return (OVER, 2) }
    if c == 0x2212 { return (MINUS, 3) }
    if c == 0x2192 { return (ARROW, 3) }
    if c == 0x2264 { return (AT_MOST, 3) }
    if c == 0x2265 { return (AT_LEAST, 3) }
    if c == 0x2260 { return (UNEQUAL, 3) }
    if c == 0x22bb { return (XOR, 3) }
    return (0, 1)
}

// Nothing when there is something in `s` that no calculation has.
fn tokenize(string s):vec<token_t> {
    var none = tokens()
    var t = tokens()
    var i = 0
    var depth = 0
    // How deep the function stands whose arguments the commas part; -1 outside of one.
    var inside = -1
    for i < s.len() {
        var g = glyph(s, i)
        var c = g[0]
        if space(c) {
            i += g[1]
            continue
        }
        if c == 48 && i + 2 < s.len() {
            var end = literal_at(s, i, &t)
            if end >= 0 {
                i = end
                continue
            }
        }
        if digit(c) {
            var f = fraction_at(s, i)
            if f[1] >= 0 {
                t.push(figure(f[0]))
                i = f[1]
                continue
            }
        }
        if digit(c) || (c == 46 && i + 1 < s.len() && digit(s[i + 1] as int)) {
            i = number_at(s, i, inside < 0, &t)
            if i < 0 { return none }
            continue
        }
        if (c | 32) == 120 && times_at(s, i, t) {
            t.push(sign(TIMES))
            i += 1
            continue
        }
        if letter(c) || c == 0xb0 {
            i = word_at(s, i, &t)
            continue
        }
        var money = find(SIGNS, s[i..(i + g[1])])
        if money >= 0 {
            t.push(word(field(SIGNS, money, 1)))
            i += g[1]
            continue
        }
        var mark = length_mark(c)
        if mark.len() > 0 && i > 0 && digit(s[i - 1] as int) {
            t.push(word(mark))
            i += g[1]
            continue
        }
        var op = sign_at(s, i)
        if op[0] == 0 {
            // 2+2= is as good as 2+2.
            if c == 61 && i == s.len() - 1 { return t }
            return none
        }
        if op[0] == OPEN {
            if inside < 0 && t.len() > 0 && t[t.len() - 1].kind == WORD && is_function(t[t.len() - 1].name) { inside = depth }
            depth += 1
        } else if op[0] == CLOSE {
            depth -= 1
            if inside == depth { inside = -1 }
        }
        if op[0] == PERCENT && remainder_at(s, i, t) { t.push(word('mod')) } else { t.push(sign(op[0])) }
        i += op[1]
    }
    return t
}
