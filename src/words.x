// words.x: the interface's words in the user's language
import allocator as ac
import cpui.src.core
import libc
import nacoo.src.mac
import nacoo.src.str

// Where a word begins in `table`, and its bytes; a zero follows.
type part_t = struct {
    i32 at
    i32 count
}

type word_t = struct {
    part_t en
    part_t zh
}

// data/words.tsv, where the words stay.
vec<u8> table = []
vec<word_t> all = []
core.id_index_t index = core.id_index_t{}
pub bool chinese = false

// What stands for the byte after a backslash.
fn meant(u8 c):u8 {
    if c == 110 { return 10 }
    if c == 116 { return 9 }
    return c
}

// `s` as it is meant: with line ends for \\n, tabs for \\t. Kept.
pub fn plain(string s):string {
    if !str.has(s, '\\') { return str.keep(s) }
    var o = str.buf()
    var i = 0
    for i < s.len() {
        if s[i] == 92 && i + 1 < s.len() {
            i += 1
            o.byte(meant(s[i]) as int)
        } else {
            o.byte(s[i] as int)
        }
        i += 1
    }
    return o.kept()
}

// The field at `from`, made plain where it stands; where the next one begins, and whether it is in the same line.
fn field(int from):(part_t, int, bool) {
    var i = from
    var to = from
    for table[i] != 9 && table[i] != 10 {
        var c = table[i]
        if c == 92 {
            i += 1
            c = meant(table[i])
        }
        table[to] = c
        i += 1
        to += 1
    }
    var more = table[i] == 9
    table[to] = 0
    return (part_t{at: from as i32, count: (to - from) as i32}, i + 1, more)
}

fn word(part_t p):string { return str.over(&table[p.at as int] as anyptr, p.count as int) }

pub fn start() {
    var data = mac.data(0)
    table = vec<u8>.alloc(&ac.heap, 0, data[1])
    libc.memcpy(&table[0] as anyptr, data[0], data[1] as u64)
    all = vec<word_t>.alloc(&ac.heap, word_t{}, 0)
    index = core.id_index_new()
    var i = 0
    for i < table.len() {
        var key = field(i)
        i = key[1]
        if !key[2] { continue }
        var zh = field(i)
        i = zh[1]
        var w = word_t{en: key[0], zh: zh[0]}
        if zh[2] {
            var en = field(i)
            i = en[1]
            w.en = en[0]
        }
        index.insert(str.hash(word(key[0])), all.len())
        all.push(w)
    }
}

// The language the user chose, or the system's.
pub fn choose(string language) {
    var first = language
    if first.len() == 0 || first == 'system' { first = mac.languages() }
    chinese = str.starts(first, 'zh')
}

// The word for `key`, which is its English one.
pub fn t(string key):string {
    var i = index.find(str.hash(key))
    if i < 0 { return key }
    if chinese { return word(all[i].zh) }
    return word(all[i].en)
}

// `s` with `a` and `b` where it has %@, %lld or %1$@ and %2$@.
pub fn fill2(string s, string a, string b):string {
    var o = str.buf()
    var i = 0
    var next = 1
    for i < s.len() {
        if s[i] != 37 || i + 1 >= s.len() {
            o.byte(s[i] as int)
            i += 1
            continue
        }
        i += 1
        if s[i] == 37 {
            o.byte(37)
            i += 1
            continue
        }
        var which = next
        if i + 1 < s.len() && s[i + 1] == 36 {
            which = (s[i] as int) - 48
            i += 2
        } else {
            next += 1
        }
        for i < s.len() && s[i] != 64 && s[i] != 100 {
            i += 1
        }
        i += 1
        if which == 1 { o.add(a) } else { o.add(b) }
    }
    return o.done()
}

pub fn fill(string s, string a):string { return fill2(s, a, '') }

// The word for `key` with `a` in it.
pub fn tf(string key, string a):string { return fill2(t(key), a, '') }
