#!target linux, windows
mod mac

// own_words.x: languages, how names are compared and read, dates and sizes
import allocator as ac
import libc
import nacoo.src.str

// Where the words (0) and the emoji (1) lie, and how many bytes.
pub fn data(int which):(anyptr, int) {
    if which == 0 { return (WORDS.ref(), WORDS.len()) }
    if which == 2 { return (CALCULATOR.ref(), CALCULATOR.len()) }
    return (EMOJI.ref(), EMOJI.len())
}

// The user's, the preferred first, one on a line.
pub fn languages():string {
    read_tongues()
    var o = str.buf()
    var i = 0
    for i < tongues.len() {
        if i > 0 { o.byte(10) }
        o.add(tongues[i])
        i += 1
    }
    return o.done()
}

var spoken = false // the one of the settings is known
var chinese = false

fn in_chinese():bool {
    if !spoken { language('') }
    return chinese
}

// The one the settings ask for, which dates and sizes come in as well.
pub fn language(string name) {
    var first = name
    if first.len() == 0 || first == 'system' { first = languages() }
    chinese = str.starts(first, 'zh')
    spoken = true
}

// --- folding ----------------------------------------------------------------------------------------------------------------

// What is there for the eye only: marks over a letter, which way to read, where a line may break.
fn unseen(int c):bool {
    return (c >= 0x300 && c <= 0x36F) || c == 0xAD || (c >= 0x200B && c <= 0x200F) || (c >= 0x202A && c <= 0x202E) || c == 0x2060 || (c >= 0x2066 && c <= 0x2069) || c == 0xFEFF
}

// A character without case, accent and width; 0 for one that is not seen.
fn folded(int c):int {
    var r = c
    if r >= 0xFF01 && r <= 0xFF5E { r -= 0xFEE0 }
    if r == 0x3000 || r == 0xA0 { return 32 }
    if r < 128 {
        if r >= 65 && r <= 90 { return r + 32 }
        return r
    }
    if unseen(r) { return 0 }
    if r >= FOLDS_FIRST && r <= FOLDS_LAST { return folds[r - FOLDS_FIRST] as int }
    if r >= MORE_FIRST && r <= MORE_LAST { return more_folds[r - MORE_FIRST] as int }
    return r
}

fn put_rune(ptr<str.buf_t> o, int c) {
    if c < 0x80 {
        o.byte(c)
        return
    }
    if c < 0x800 { o.byte(0xC0 | c >> 6) } else {
        if c < 0x10000 { o.byte(0xE0 | c >> 12) } else {
            o.byte(0xF0 | c >> 18)
            o.byte(0x80 | (c >> 12 & 63))
        }
        o.byte(0x80 | (c >> 6 & 63))
    }
    o.byte(0x80 | (c & 63))
}

pub fn fold(string s):string {
    var o = str.buf()
    var i = 0
    for i < s.len() {
        var (c, n) = str.rune(s, i)
        i += n
        c = folded(c)
        if c > 0 { put_rune(&o, c) }
    }
    return o.done()
}

pub fn fold_name(string s):string { return fold(s) }

// --- comparing ----------------------------------------------------------------------------------------------------------------

fn is_digit(int c):bool { return c >= 48 && c <= 57 }
fn is_han(int c):bool { return (c >= 0x3400 && c <= 0x9FFF) || (c >= 0xF900 && c <= 0xFAFF) }

// Signs before digits before letters before characters.
fn rank_of(int c):int {
    if is_digit(c) { return 1 }
    if c < 128 && !(c >= 97 && c <= 122) { return 0 }
    if is_han(c) { return 3 }
    return 2
}

fn sign_of(int v):int {
    if v < 0 { return -1 }
    if v > 0 { return 1 }
    return 0
}

fn compared(string a, string b, bool numbers):int {
    var i = 0
    var k = 0
    for i < a.len() && k < b.len() {
        var (x, n) = str.rune(a, i)
        var (y, m) = str.rune(b, k)
        x = folded(x)
        y = folded(y)
        if x == 0 {
            i += n
            continue
        }
        if y == 0 {
            k += m
            continue
        }
        if numbers && is_digit(x) && is_digit(y) {
            // The longer number is the larger, without the zeros before it.
            for i < a.len() && a[i] == 48 {
                i += 1
            }
            for k < b.len() && b[k] == 48 {
                k += 1
            }
            var from = i
            var at = k
            for i < a.len() && is_digit(a[i] as int) {
                i += 1
            }
            for k < b.len() && is_digit(b[k] as int) {
                k += 1
            }
            if i - from != k - at { return sign_of(i - from - k + at) }
            var d = libc.memcmp((a.ref() as int + from) as anyptr, (b.ref() as int + at) as anyptr, (i - from) as u64) as int
            if d != 0 { return sign_of(d) }
            continue
        }
        i += n
        k += m
        if x == y { continue }
        if rank_of(x) != rank_of(y) { return sign_of(rank_of(x) - rank_of(y)) }
        var p = reading(x)
        var q = reading(y)
        if p.len() > 0 && q.len() > 0 && p != q {
            if str.less(p, q) { return -1 }
            return 1
        }
        return sign_of(x - y)
    }
    if i < a.len() { return 1 }
    if k < b.len() { return -1 }
    // Alike but for case and accents.
    if a == b { return 0 }
    if str.less(b, a) { return -1 }
    return 1
}

pub fn compare(string a, string b):int { return compared(a, b, true) }
pub fn compare_plain(string a, string b):int { return compared(a, b, false) }

// --- how a name is read -----------------------------------------------------------------------------------------------------

fn little16(int at):int { return byte_at(at) | byte_at(at + 1) << 8 }

// Of a Chinese character, without tones, from data/pinyin; '' for one it does not have.
fn reading(int c):string {
    if c < 0x4E00 || c > 0x9FFF { return '' }
    var base = PINYIN.ref() as int
    var many = little16(base)
    var at = little16(base + 2 + many * 6 + (c - 0x4E00) * 2)
    if at == 0 { return '' }
    var p = base + 2 + (at - 1) * 6
    var n = 0
    for n < 6 && byte_at(p + n) != 0 {
        n += 1
    }
    return str.at(p as anyptr, n)
}

const CYRILLIC = 'a b v g d e zh z i y k l m n o p r s t u f kh ts ch sh shch - y - e yu ya '
const GREEK = 'a v g d e z i th i k l m n x o p r s s t y f ch ps o '
const KANA = 'a a i i u u e e o o ka ga ki gi ku gu ke ge ko go sa za shi ji su zu se ze so zo ta da chi ji - tsu zu te de to do na ni nu ne no ha ba pa hi bi pi fu bu pu he be pe ho bo po ma mi mu me mo ya ya yu yu yo yo ra ri ru re ro wa wa wi we wo n vu ka ke '
const HANGUL_FIRST = 'g kk n d tt r m b pp s ss - j jj ch k t p h '
const HANGUL_MIDDLE = 'a ae ya yae eo e yeo ye o wa wae oe yo u wo we wi yu eu ui i '
const HANGUL_LAST = '- k k k n n n t l k m l l l p l m p p t t ng t t k t p t '

// The k-th word of a list with a space after each; a dash is none.
fn word_at(string list, int k):string {
    var from = 0
    var left = k
    var i = 0
    for i < list.len() {
        if list[i] == 32 {
            if left == 0 {
                if list[from] == 45 { return '' }
                return str.sub(list, from, i)
            }
            left -= 1
            from = i + 1
        }
        i += 1
    }
    return ''
}

// How a name reads in latin letters, folded; '' when it is in them already.
pub fn latin(string s):string {
    var o = str.buf()
    var other = false
    // Whether a word of its own ended just now: Chinese characters are one each.
    var apart = false
    var double = false
    var i = 0
    for i < s.len() {
        var (c, n) = str.rune(s, i)
        i += n
        c = folded(c)
        if c == 0 { continue }
        if c < 0x250 {
            if apart && c != 32 && c > 47 { o.byte(32) }
            apart = false
            put_rune(&o, c)
            continue
        }
        other = true
        if is_han(c) {
            var r = reading(c)
            var next = 0
            if i < s.len() { next = str.rune(s, i)[0] }
            // Three characters are read otherwise before some others.
            if c == 0x85CF && (next == 0x6587 || next == 0x8BED) { r = 'zang' } else if c == 0x91CD && next == 0x5E86 { r = 'chong' } else if c == 0x79D8 && next == 0x9C81 { r = 'bi' }
            if o.len() > 0 && o.b[o.len() - 1] != 32 && r.len() > 0 { o.byte(32) }
            o.add(r)
            apart = true
            continue
        }
        if apart { o.byte(32) }
        apart = false
        if c >= 0x430 && c <= 0x44F { o.add(word_at(CYRILLIC, c - 0x430)) } else if c == 0x454 { o.add('ye') } else if c == 0x456 { o.add('i') } else if c >= 0x3B1 && c <= 0x3C9 { o.add(word_at(GREEK, c - 0x3B1)) } else if c >= 0x3041 && c <= 0x30FA {
            var k = c - 0x3041
            if c >= 0x30A1 { k = c - 0x30A1 }
            // A small tsu doubles what comes next.
            if k == 0x22 {
                double = true
                continue
            }
            var r = word_at(KANA, k)
            var small = k < 10 && k % 2 == 0 || k == 0x42 || k == 0x44 || k == 0x46
            // A small ya after ki makes kya of it, a small a after fu makes fa.
            if small && o.len() > 1 && o.b[o.len() - 1] != 97 {
                str.cut<u8>(&o.b, o.len() - 1)
                var before = o.b[o.len() - 1] as int
                if k >= 0x42 && (before == 104 || before == 106) { r = str.sub(r, 1, r.len()) }
            }
            if double && r.len() > 0 { o.byte(r[0] as int) }
            double = false
            o.add(r)
        } else if c >= 0xAC00 && c <= 0xD7A3 {
            var k = c - 0xAC00
            o.add(word_at(HANGUL_FIRST, k / 588))
            o.add(word_at(HANGUL_MIDDLE, k % 588 / 28))
            o.add(word_at(HANGUL_LAST, k % 28))
        } else if c >= 0x3000 && c < 0x3040 || c >= 0x2000 && c < 0x2070 { o.byte(32) }
    }
    var out = o.done()
    if !other { return '' }
    return str.trim(out)
}

// --- dates and sizes ----------------------------------------------------------------------------------------------------------

fn day_of(int seconds):libc.tm {
    var t = seconds as libc.time_t
    var out = libc.tm{}
    local_time(&t, &out)
    return out
}

fn now_seconds():int {
    libc.time_t t = 0
    return libc.time(&t) as int
}

const MONTHS = 'Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec '

// How long ago in words.
fn ago(int seconds):string {
    var chinese = in_chinese()
    var n = seconds
    if n < 60 {
        if chinese { return '刚刚' }
        return 'just now'
    }
    var unit = 'minute'
    var zh = '分钟前'
    n = n / 60
    if n >= 60 {
        n = n / 60
        unit = 'hour'
        zh = '小时前'
        if n >= 24 {
            n = n / 24
            unit = 'day'
            zh = '天前'
        }
    }
    if chinese { return str.cat(str.of(n), zh) }
    if n > 1 { unit = str.cat(unit, 's') }
    return str.cat3(str.of(n), str.cat(' ', unit), ' ago')
}

// 0 today's as a word and the time to a second, 1 the same to a minute, 2 how long ago.
pub fn date(f64 when, int style):string {
    var now = now_seconds()
    if style == 2 { return ago(now - when as int) }
    var chinese = in_chinese()
    var t = day_of(when as int)
    var today = day_of(now)
    var before = day_of(now - 86400)
    var o = str.buf()
    if t.tm_year == today.tm_year && t.tm_yday == today.tm_yday {
        if chinese { o.add('今天 ') } else { o.add('Today at ') }
    } else if t.tm_year == before.tm_year && t.tm_yday == before.tm_yday {
        if chinese { o.add('昨天 ') } else { o.add('Yesterday at ') }
    } else if chinese {
        o.num(t.tm_year as int + 1900)
        o.add('年')
        o.num(t.tm_mon as int + 1)
        o.add('月')
        o.num(t.tm_mday as int)
        o.add('日 ')
    } else {
        o.add(word_at(MONTHS, t.tm_mon as int))
        o.byte(32)
        o.num(t.tm_mday as int)
        o.add(', ')
        o.num(t.tm_year as int + 1900)
        o.add(' at ')
    }
    var half = twelve()
    var hour = t.tm_hour as int
    if half { hour = (hour + 11) % 12 + 1 }
    if half { o.num(hour) } else { o.pad2(hour) }
    o.byte(58)
    o.pad2(t.tm_min as int)
    if style == 0 {
        o.byte(58)
        o.pad2(t.tm_sec as int)
    }
    if half && t.tm_hour >= 12 { o.add(' PM') } else if half { o.add(' AM') }
    return o.done()
}

// How many of a unit make the next: as GLib counts, 1.2 MB, and as Explorer does.
#target linux
const STEP = 1000
#target linux
const UNITS = 'kB MB GB TB PB '
#target windows
const STEP = 1024
#target windows
const UNITS = 'KB MB GB TB PB '

pub fn bytes(int n):string {
    if n < STEP {
        if in_chinese() { return str.cat(str.of(n), ' 字节') }
        if n == 1 { return '1 byte' }
        return str.cat(str.of(n), ' bytes')
    }
    var k = 0
    var tenths = n * 10 / STEP
    for tenths >= STEP * 10 - 5 && k < 4 {
        tenths = tenths / STEP
        k += 1
    }
    var o = str.buf()
    o.num(tenths / 10)
    if tenths < 1000 && tenths % 10 > 0 {
        o.byte(46)
        o.num(tenths % 10)
    }
    o.byte(32)
    o.add(word_at(UNITS, k))
    return o.done()
}
