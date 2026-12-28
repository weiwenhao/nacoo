// words.x: the interface's words in the user's language
import allocator as ac
import cpui.core as core
import nacoo.src.mac
import nacoo.src.str

type word_t = struct {
    string en
    string zh
}

vec<word_t> all = []
core.id_index_t index = core.id_index_t{}
pub bool chinese = false

// `s` as it is meant: with line ends for \\n, tabs for \\t. Kept.
pub fn plain(string s):string {
    if !str.has(s, '\\') { return str.keep(s) }
    var o = str.buf()
    var i = 0
    for i < s.len() {
        if s[i] == 92 && i + 1 < s.len() {
            i += 1
            if s[i] == 110 { o.byte(10) } else if s[i] == 116 { o.byte(9) } else { o.byte(s[i] as int) }
        } else {
            o.byte(s[i] as int)
        }
        i += 1
    }
    return o.kept()
}

pub fn start() {
    all = vec<word_t>.alloc(&ac.heap, word_t{}, 0)
    index = core.id_index_new()
    var table = mac.data(0)
    var lines = str.split(str.at(table[0], table[1]), 10)
    var i = 0
    for i < lines.len() {
        var part = str.split(lines[i], 9)
        if part.len() >= 2 {
            var key = plain(part[0])
            var w = word_t{en: key, zh: plain(part[1])}
            if part.len() > 2 { w.en = plain(part[2]) }
            index.insert(str.hash(key), all.len())
            all.push(w)
        }
        part.deinit()
        i += 1
    }
    lines.deinit()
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
    if chinese { return all[i].zh }
    return all[i].en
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
