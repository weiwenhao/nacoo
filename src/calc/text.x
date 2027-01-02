// text.x: the text of a query: its characters, its words, the numbers in it and those of the answer
mod calc

import allocator as ac
import allocator.arena
import libc
import nacoo.src.mac
import nacoo.src.str

// What an evaluation makes besides strings; gone when it is over.
ptr<arena.arena_t> ar = null

// --- characters -------------------------------------------------------------------------------------------------------------

#target darwin, linux
#linkid newlocale
fn new_locale(i32 mask, anyptr name, anyptr base):anyptr

#target darwin, linux
#linkid iswalpha_l
fn is_alpha(i32 c, anyptr locale):i32

#target darwin, linux
#linkid towlower_l
fn to_lower(i32 c, anyptr locale):i32

#target darwin, linux
#linkid towupper_l
fn to_upper(i32 c, anyptr locale):i32

#target windows
#linkid _create_locale
fn create_locale(i32 what, anyptr name):anyptr

// What a character is for these is one of UTF-16.
#target windows
#linkid _iswalpha_l
fn is_alpha(i32 c, anyptr locale):i32

#target windows
#linkid _towlower_l
fn lower_of(i32 c, anyptr locale):i32

#target windows
#linkid _towupper_l
fn upper_of(i32 c, anyptr locale):i32

#target windows
fn to_lower(i32 c, anyptr locale):i32 { return c > 0xFFFF ? c : lower_of(c, locale) }

#target windows
fn to_upper(i32 c, anyptr locale):i32 { return c > 0xFFFF ? c : upper_of(c, locale) }

anyptr letters = null

// For what characters are, not for how anything is written; the program itself has none.
#target darwin, linux
fn alphabet():anyptr {
    // 3: the characters alone on Linux, on macOS and the order of them there.
    if letters == null { letters = new_locale(3, 'en_US.UTF-8'.to_cstr() as anyptr, null) }
    if letters == null { letters = new_locale(3, 'C.UTF-8'.to_cstr() as anyptr, null) }
    return letters
}

#target windows
fn alphabet():anyptr {
    // LC_CTYPE
    if letters == null { letters = create_locale(2, 'en-US.UTF-8'.to_cstr() as anyptr) }
    return letters
}

// From, to: what stands on or after another character.
[i32;44] marks = [0x300, 0x36f, 0x483, 0x489, 0x591, 0x5bd, 0x5bf, 0x5c7, 0x610, 0x61a, 0x64b, 0x65f, 0x6d6, 0x6dc, 0x900, 0x903, 0x93a, 0x93c,
    0x93e, 0x94f, 0x981, 0x983, 0x9bc, 0x9cd, 0xe31, 0xe31, 0xe34, 0xe3a, 0xe47, 0xe4e, 0x1ab0, 0x1aff, 0x1dc0, 0x1dff, 0x20d0, 0x20ff, 0x302a, 0x302f,
    0x3099, 0x309a, 0xfe00, 0xfe0f, 0xfe20, 0xfe2f]

fn mark(int c):bool {
    if c < 0x300 { return false }
    var i = 0
    for i < 44 {
        if c >= (marks[i] as int) && c <= (marks[i + 1] as int) { return true }
        i += 2
    }
    return false
}

fn digit(int c):bool { return c >= 48 && c <= 57 }

#inline never
fn letter(int c):bool {
    if c < 128 { return (c | 32) >= 97 && (c | 32) <= 122 }
    return is_alpha(c as i32, alphabet()) != 0 || mark(c)
}

// Whether it stands for a number, as ² and ½ do.
fn numeral(int c):bool {
    if c < 128 { return digit(c) }
    return c == 0xb2 || c == 0xb3 || c == 0xb9 || (c >= 0xbc && c <= 0xbe) || (c >= 0x660 && c <= 0x669) || (c >= 0x966 && c <= 0x96f) ||
        (c >= 0x2070 && c <= 0x2089 && c != 0x2071 && c != 0x207a) || (c >= 0x2150 && c <= 0x2189) || (c >= 0x2460 && c <= 0x249b) ||
        (c >= 0xff10 && c <= 0xff19) || c == 0x3007 || c == 0x4e00 || c == 0x4e8c || c == 0x4e09 || c == 0x56db || c == 0x4e94 || c == 0x516d ||
        c == 0x4e03 || c == 0x516b || c == 0x4e5d || c == 0x5341 || c == 0x767e || c == 0x5343 || c == 0x4e07
}

#inline never
fn space(int c):bool {
    if c < 128 { return c == 32 || (c >= 9 && c <= 13) }
    return c == 0x85 || c == 0xa0 || c == 0x1680 || (c >= 0x2000 && c <= 0x200a) || c == 0x2028 || c == 0x2029 || c == 0x202f || c == 0x205f || c == 0x3000
}

// The code of what stands at `i`, and its bytes.
#inline never
fn glyph(string s, int i):(int, int) {
    var c = s[i] as int
    if c < 128 { return (c, 1) }
    return str.rune(s, i)
}

// The code of what stands before `i`; 0 for nothing.
fn before(string s, int i):int {
    var at = i - 1
    for at > 0 && ((s[at] as int) & 0xc0) == 0x80 {
        at -= 1
    }
    if at < 0 { return 0 }
    var g = glyph(s, at)
    return g[0]
}

// Where the character at `i` ends, with all that is drawn as one with it.
fn after(string s, int i):int {
    var g = glyph(s, i)
    var at = i + g[1]
    var flag = g[0] >= 0x1f1e6 && g[0] <= 0x1f1ff
    for at < s.len() && s[at] >= 128 {
        var next = glyph(s, at)
        var c = next[0]
        if c == 0x200d {
            at += next[1]
            if at < s.len() {
                var joined = glyph(s, at)
                if joined[0] > 0x2000 { at += joined[1] }
            }
        } else if mark(c) || (c >= 0x1f3fb && c <= 0x1f3ff) || (c >= 0xe0020 && c <= 0xe007f) {
            at += next[1]
        } else if flag && c >= 0x1f1e6 && c <= 0x1f1ff {
            at += next[1]
            flag = false
        } else {
            return at
        }
    }
    return at
}

fn count(string s):int {
    var n = 0
    var i = 0
    for i < s.len() {
        i = after(s, i)
        n += 1
    }
    return n
}

fn ascii(string s):bool {
    var i = 0
    for i < s.len() && s[i] < 128 {
        i += 1
    }
    return i == s.len()
}

fn put_rune(ptr<str.buf_t> o, int c) {
    if c < 0x80 {
        o.byte(c)
        return
    }
    if c < 0x800 {
        o.byte(0xc0 | (c >> 6))
    } else {
        if c < 0x10000 {
            o.byte(0xe0 | (c >> 12))
        } else {
            o.byte(0xf0 | (c >> 18))
            o.byte(0x80 | ((c >> 12) & 63))
        }
        o.byte(0x80 | ((c >> 6) & 63))
    }
    o.byte(0x80 | (c & 63))
}

// Letters whose mark stands behind them (o and U+0301) as the one that the tables have.
fn composed(string s):string {
    [i32;24] pairs = [101, 0x301, 0xe9, 105, 0x301, 0xed, 111, 0x301, 0xf3, 101, 0x308, 0xeb, 111, 0x308, 0xf6, 97, 0x303, 0xe3, 97, 0x30a, 0xe5, 65, 0x30a, 0xc5]
    var o = str.buf()
    var i = 0
    for i < s.len() {
        var g = glyph(s, i)
        var c = g[0] == 0x2126 ? 0x3a9 : (g[0] == 0x212b ? 0xc5 : g[0])
        i += g[1]
        var next = i < s.len() ? glyph(s, i) : (0, 0)
        var k = 0
        for k < 24 && ((pairs[k] as int) != c || (pairs[k + 1] as int) != next[0]) {
            k += 3
        }
        if k < 24 {
            c = pairs[k + 2] as int
            i += next[1]
        }
        put_rune(&o, c)
    }
    return o.done()
}

const LOWER = 0
const UPPER = 1
const TITLE = 2

// With its letters small, large, or large where a word begins.
fn cased(string s, int how):string {
    if how == LOWER && ascii(s) { return str.lower(s) }
    var o = str.buf()
    var i = 0
    var inside = false
    for i < s.len() {
        var g = glyph(s, i)
        var c = g[0]
        if how == UPPER || (how == TITLE && !inside) {
            if c == 0xdf {
                if how == UPPER { o.add('SS') } else { o.add('Ss') }
                c = 0
            } else {
                c = to_upper(c as i32, alphabet()) as int
            }
        } else {
            c = to_lower(c as i32, alphabet()) as int
        }
        if c != 0 { put_rune(&o, c) }
        inside = letter(g[0]) || (inside && (g[0] == 39 || g[0] == 0x2019 || digit(g[0])))
        i += g[1]
    }
    return o.done()
}

#inline never
fn lower(string s):string { return cased(s, LOWER) }

fn trim(string s):string {
    var a = 0
    for a < s.len() {
        var g = glyph(s, a)
        if !space(g[0]) { break }
        a += g[1]
    }
    var b = s.len()
    for b > a {
        var c = before(s, b)
        if !space(c) { break }
        b -= 1
        for b > a && ((s[b] as int) & 0xc0) == 0x80 {
            b -= 1
        }
    }
    return s[a..b]
}

fn has_byte(string s, int c):bool { return next_byte(s.ref() as ptr<u8>, 0, s.len(), c as u8) < s.len() }

// Where `p` last occurs in `s`, or -1.
fn find_last(string s, string p):int {
    var last = -1
    var i = str.find(s, p, 0)
    for i >= 0 {
        last = i
        i = str.find(s, p, i + 1)
    }
    return last
}

// --- words and tables -------------------------------------------------------------------------------------------------------

fn strings():vec<string> { return vec<string>.alloc(ar, '', 0) }

fn words_of(string s):vec<string> {
    var out = strings()
    var from = 0
    var i = 0
    for i < s.len() {
        var g = glyph(s, i)
        if space(g[0]) {
            if i > from { out.push(s[from..i]) }
            from = i + g[1]
        }
        i += g[1]
    }
    if i > from { out.push(s[from..i]) }
    return out
}

// What stands between the `c` in `s`, where there is something.
fn filled(string s, int c):vec<string> {
    var out = strings()
    var at = 0
    for at <= s.len() {
        var p = piece(s, &at, c)
        if p.len() > 0 { out.push(p) }
    }
    return out
}

// `s` from `at` up to the next `c`; `at` goes on behind it, and beyond the end after the last piece.
fn piece(string s, ptr<int> at, int c):string {
    var from = *at
    if from > s.len() { return '' }
    var i = next_byte(s.ref() as ptr<u8>, from, s.len(), c as u8)
    *at = i + 1
    return str.over((s.ref() as int + from) as anyptr, i - from)
}

// The field `n` of a row whose fields stand between |.
#inline never
fn cell(string row, int n):string {
    var at = 0
    var i = 0
    for i < n {
        at = next_byte(row.ref() as ptr<u8>, at, row.len(), 124) + 1
        i += 1
    }
    return piece(row, &at, 124)
}

fn same(string s, int from, int to, string w):bool { return to - from == w.len() && (w.len() == 0 || libc.memcmp((s.ref() as int + from) as anyptr, w.ref(), w.len() as u64) == 0) }

// Which of the words in `list`, a|b|c, `w` is; -1 for none.
fn nth(string w, string list):int {
    var at = stands(w, list, 124)
    if at < 0 { return -1 }
    var n = 0
    var i = 0
    for i < at {
        if list[i] == 124 { n += 1 }
        i += 1
    }
    return n
}

// Where `w` stands in `list` with `stop` behind it; -1 for nowhere.
#inline never
fn stands(string w, string list, int stop):int {
    return w.len() == 0 ? -1 : word_in(w.ref() as ptr<u8>, w.len(), list.ref() as ptr<u8>, list.len(), stop as u8)
}

fn one_of(string w, string list):bool { return stands(w, list, 124) >= 0 }

// What `table`, a=b|c=d, has for `key`; '' when it has none.
fn look(string table, string key):string {
    var at = stands(key, table, 61)
    if at < 0 { return '' }
    at += key.len() + 1
    return piece(table, &at, 124)
}

fn join(vec<string> words, string between):string {
    var o = str.buf()
    var i = 0
    for i < words.len() {
        if i > 0 { o.add(between) }
        o.add(words[i])
        i += 1
    }
    return o.done()
}

fn index_of(vec<string> words, string w):int {
    var i = 0
    for i < words.len() {
        if words[i] == w { return i }
        i += 1
    }
    return -1
}

// The last one that is in `list`.
fn last_of(vec<string> words, string list):int {
    var i = words.len() - 1
    for i >= 0 && !one_of(words[i], list) {
        i -= 1
    }
    return i
}

// `words` without those in `list`.
fn without(vec<string> words, string list):vec<string> {
    var out = strings()
    var i = 0
    for i < words.len() {
        if !one_of(words[i], list) { out.push(words[i]) }
        i += 1
    }
    return out
}

fn replace(string s, string from, string to):string {
    if !str.has(s, from) { return s }
    var o = str.buf()
    var at = 0
    var i = str.find(s, from, 0)
    for i >= 0 {
        o.add(s[at..i])
        o.add(to)
        at = i + from.len()
        i = str.find(s, from, at)
    }
    o.add(s[at..s.len()])
    return o.done()
}

// --- numbers ----------------------------------------------------------------------------------------------------------------

const EXACT = 9007199254740992.0  // up to here a float has every whole number

// The whole number that `s` is.
#inline never
fn whole(string s):(bool, int) {
    var i = 0
    if s.len() > 0 && (s[0] == 43 || s[0] == 45) { i = 1 }
    if i == s.len() { return (false, 0) }
    var v = 0
    for i < s.len() {
        var c = s[i] as int
        if !digit(c) || v > 922337203685477579 { return (false, 0) }
        v = v * 10 + c - 48
        i += 1
    }
    if s[0] == 45 { v = -v }
    return (true, v)
}

// The number that `s` is.
#inline never
fn real(string s):(bool, f64) {
    var n = s.len()
    if n == 0 || str.blank(s[0] as int) { return (false, 0.0) }
    var p = ar.alloc(n + 1) as int
    libc.memcpy(p as anyptr, s.ref(), n as u64)
    *((p + n) as anyptr as ptr<u8>) = 0
    anyptr end = null
    f64 v = libc.strtod(p as anyptr as libc.cstr, &end as anyptr)
    return ((end as int) == p + n, v)
}

fn finite(f64 v):bool { return v - v == 0.0 }

fn is_whole(f64 v):bool { return libc.round(v) == v }

// The digits of `v` that count, `n` at most, and where the point stands among them.
fn digits_of(f64 v, int n):(string, int) {
    i32 point = 0
    i32 minus = 0
    var p = libc.ecvt(v, n as i32, &point, &minus) as anyptr
    var k = libc.strlen(p as libc.cstr) as int
    for k > 1 && *((p as int + k - 1) as anyptr as ptr<u8>) == 48 {
        k -= 1
    }
    return (str.at(p, k), point as int)
}

// `digits` with a point behind the first `point` of them and `places` after it; zeros where there are none.
fn pointed(bool minus, string digits, int point, int places):string {
    var o = str.buf()
    if minus { o.byte(45) }
    if point <= 0 { o.byte(48) }
    var i = point
    if i > 0 { i = 0 }
    for i < point + places {
        if i == point { o.byte(46) }
        if i < 0 || i >= digits.len() { o.byte(48) } else { o.byte(digits[i] as int) }
        i += 1
    }
    return o.done()
}

// With a power of ten below 0.0001 and from `most` digits before the point on.
fn written(bool minus, string digits, int point, int most):string {
    var n = digits.len()
    if point >= -3 && point <= most { return pointed(minus, digits, point, n > point ? n - point : 0) }
    var o = str.buf()
    o.add(pointed(minus, digits, 1, n - 1))
    o.byte(101)
    var power = point - 1
    if power < 0 { o.byte(45) } else { o.byte(43) }
    if power < 0 { power = -power }
    if power < 10 { o.byte(48) }
    o.num(power)
    return o.done()
}

// As it is copied: ten digits that count, and no more zeros than needed.
fn plain(f64 v):string {
    if is_whole(v) && libc.fabs(v) <= EXACT { return str.of(v as int) }
    if !finite(v) { return v > 0.0 ? 'inf' : (v < 0.0 ? '-inf' : 'nan') }
    var d = digits_of(v, 10)
    return written(v < 0.0, d[0], d[1], 10)
}

// With as few digits as give the same number again.
fn exact(f64 v):string {
    if is_whole(v) && libc.fabs(v) < 9.2e18 { return str.of(v as int) }
    var n = 1
    for true {
        var d = digits_of(v, n)
        var s = written(v < 0.0, d[0], d[1], 16)
        if n == 17 { return s }
        var back = real(s)
        if back[1] == v { return s }
        n += 1
    }
    return ''
}

// With `places` digits after the point; for a whole number none are right too.
fn fixed(f64 v, int places):string {
    i32 point = 0
    i32 minus = 0
    // Asked for no places, macOS gives no digits at all.
    var p = libc.fcvt(v, (places > 0 ? places : 1) as i32, &point, &minus) as anyptr
    return pointed(minus != 0, str.over(p, libc.strlen(p as libc.cstr) as int), point as int, places)
}

fn without_zeros(string s):string {
    var n = s.len()
    for n > 0 && s[n - 1] == 48 {
        n -= 1
    }
    return s[0..n]
}

// With a comma before every third digit; a number with a power of ten stays as it is.
fn grouped(string s):string {
    var sign = 0
    if s.len() > 0 && s[0] == 45 { sign = 1 }
    var n = 0
    for n < s.len() && s[n] != 46 {
        n += 1
    }
    if n - sign <= 3 || has_byte(s, 101) || has_byte(s, 69) { return s }
    var o = str.buf()
    var i = 0
    for i < s.len() {
        if i > sign && i < n && (n - i) % 3 == 0 { o.byte(44) }
        o.byte(s[i] as int)
        i += 1
    }
    return o.done()
}

#inline never
fn display(f64 v):string { return grouped(plain(v)) }

// `v` to the base `radix`, with large letters.
fn in_base(u64 v, int radix):string {
    [u8;64] room = []
    var i = 64
    var rest = v
    var r = radix as u64
    for true {
        var d = (rest % r) as int
        i -= 1
        if d < 10 { room[i] = (48 + d) as u8 } else { room[i] = (55 + d) as u8 }
        rest = rest / r
        if rest == 0 { break }
    }
    return str.at(&room[i] as anyptr, 64 - i)
}

// Money: two places, more below a cent.
fn cents(f64 v):string {
    var size = libc.fabs(v)
    // Below that the digits are noise.
    if size < 0.000000001 { return '0.00' }
    if size >= 0.01 { return fixed(v, 2) }
    return without_zeros(fixed(v, 3 - (libc.floor(libc.log10(size)) as int)))
}
