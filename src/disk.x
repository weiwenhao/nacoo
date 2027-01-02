// disk.x: the search in the index of the files on disk, which mac_index keeps (its form is in ../native/mac.h)
import allocator as ac
import libc
import nacoo.src.fuzzy
import nacoo.src.link
import nacoo.src.mac
import nacoo.src.str

pub type hit_t = struct {
    string path // kept
    bool folder
}

pub fn hit(string path, bool folder):hit_t { return hit_t{path: str.keep(path), folder: folder} }

pub fn clear(ptr<vec<hit_t>> v) {
    var i = 0
    for i < v.len() {
        str.drop(&(*v)[i].path)
        i += 1
    }
    str.clear<hit_t>(v)
}

// --- the two parts ----------------------------------------------------------------------------------------------------------

// The file and what came since it was made have the same form. These are where the parts begin of the one that `look` was called for last.
int entries = 0
int names = 0
int name_at = 0
int fold_at = 0
int mask = 0
int name = 0
int parent = 0
int mtime = 0
int flags = 0
int text = 0
int folded = 0
// Its first entry among those of both.
int first = 0
int of_file = 0

// There was an index at the last search.
pub bool there = false

const HEAD = 32
const PARTS = 2

fn byte(int at):int { return *(at as anyptr as ptr<u8>) as int }
fn word(int at, int i):int { return *((at + i * 4) as anyptr as ptr<u32>) as int }

fn look(int part):bool {
    var p = mac.index_part(part)
    if p == null { return false }
    var at = p as int
    names = word(at, 1)
    entries = word(at, 2)
    name_at = at + HEAD
    fold_at = name_at + 4 * (names + 1)
    mask = fold_at + 4 * (names + 1)
    name = mask + 8 * names
    parent = name + 4 * entries
    mtime = parent + 4 * entries
    flags = mtime + 4 * entries
    text = flags + (entries + 3) / 4 * 4
    folded = text + word(at, 3)
    first = 0
    if part == 0 { of_file = entries } else { first = of_file }
    return true
}

fn bits(int i):u64 { return *((mask + i * 8) as anyptr as ptr<u64>) }

fn is_folder(int i):bool { return (byte(flags + i) & 1) != 0 }
fn likely(int i):int { return (byte(flags + i) >> 1) & 3 }

fn named(int i):string {
    var n = word(name, i)
    return str.at((text + word(name_at, n)) as anyptr, word(name_at, n + 1) - word(name_at, n))
}

fn path_of(int entry):string {
    var i = entry
    var path = ''
    for word(parent, i) != i {
        if path.len() == 0 { path = named(i) } else { path = str.cat3(named(i), mac.SLASH, path) }
        i = word(parent, i)
    }
    var root = named(i)
    if path.len() == 0 { return root }
    // A root has its slash.
    if str.ends(root, mac.SLASH) { return str.cat(root, path) }
    return str.cat3(root, mac.SLASH, path)
}

// --- what is asked ----------------------------------------------------------------------------------------------------------

type query_t = struct {
    vec<string> terms // folded
    vec<u64> masks
    string whole
    u64 mask
}

// The characters of `s`, a bit each, as the index has them for its names.
fn mask_of(string s):u64 {
    u64 m = 0
    var i = 0
    for i < s.len() {
        var c = s[i] as int
        var bit = 48 + c % 16
        if c >= 97 && c <= 122 { bit = c - 97 } else if c >= 48 && c <= 57 { bit = 26 + c - 48 } else if c < 128 { bit = 36 + c % 12 }
        m = m | (1 as u64) << (bit as u64)
        i += 1
    }
    return m
}

// The words of a query. No name holds a slash: what is between two is looked for in the folders above.
pub fn terms(string query):vec<string> {
    var q = query
    if q == '~' { q = '' } else if at_home(q) { q = str.sub(q, 2, q.len()) }
    var o = str.buf()
    var i = 0
    for i < q.len() {
        if q[i] == 47 || q[i] == mac.SLASH[0] { o.byte(32) } else { o.byte(q[i] as int) }
        i += 1
    }
    return str.words(mac.fold_name(o.done()))
}

fn prepare(string query):query_t {
    var q = query_t{terms: terms(query), masks: vec<u64>.alloc(&ac.heap, 0, 0), whole: ''}
    var i = 0
    for i < q.terms.len() {
        var m = mask_of(q.terms[i])
        q.masks.push(m)
        q.mask = q.mask | m
        if i > 0 { q.whole = str.cat(q.whole, ' ') }
        q.whole = str.cat(q.whole, q.terms[i])
        i += 1
    }
    return q
}

fn query_t.done(*self) {
    self.terms.deinit()
    self.masks.deinit()
}

fn at_home(string path):bool { return str.starts(path, '~/') || str.starts(path, str.cat('~', mac.SLASH)) }

// The path a query is, '' if it is none: it says where something is, not what it is called.
pub fn place(string query):string {
    if mac.rooted(query) { return query }
    if query == '~' || at_home(query) { return str.cat(mac.folder(1), str.sub(query, 1, query.len())) }
    if str.lower(str.sub(query, 0, 5)) != 'file:' { return '' }
    var path = str.sub(query, 5, query.len())
    if str.starts(path, '//') {
        path = str.sub(path, 2, path.len())
        var end = str.find(path, '/', 0)
        if end < 0 || (end > 0 && str.lower(str.sub(path, 0, end)) != 'localhost') { return '' }
        path = str.sub(path, end, path.len())
    }
    if !str.starts(path, '/') || str.starts(path, '//') || str.has(path, '?') || str.has(path, '#') || str.has(str.lower(path), '%2f') { return '' }
    var (well, plain) = link.decoded(path)
    if !well { return '' }
    // file:///C:/folder
    if mac.DRIVE > 0 { return str.sub(plain, 1, plain.len()) }
    return plain
}

// --- how well a name answers ------------------------------------------------------------------------------------------------

// A name as it is folded, and as it is written if both are as long: only then are its humps where they seem.
type name_t = struct {
    int at
    int n
    int raw
    u64 mask
}

fn name_of(int i):name_t {
    var from = word(fold_at, i)
    var out = name_t{at: folded + from, n: word(fold_at, i + 1) - from, mask: bits(i)}
    if out.mask >> 48 == 0 && word(name_at, i + 1) - word(name_at, i) == out.n { out.raw = text + word(name_at, i) }
    return out
}

// Whether a word begins at `i`: after what is no letter, or with a hump.
fn name_t.begins(self, int i):bool {
    if i == 0 || !fuzzy.letter(byte(self.at + i - 1)) { return true }
    if self.raw == 0 { return false }
    var before = byte(self.raw + i - 1)
    var here = byte(self.raw + i)
    return before >= 97 && before <= 122 && here >= 65 && here <= 90
}

fn name_t.lead(self, string term, int at):int {
    var s = 0
    if at == 0 { s = 2000 } else if self.begins(at) { s = 1000 }
    // `report` is to find report.pdf before reporting.pdf.
    var end = at + term.len()
    if end == self.n || !fuzzy.letter(byte(self.at + end)) { s += 500 }
    return s - 4 * self.n
}

const NO = -1000000

// With all its terms in the name; NO when one is not.
fn name_t.score(self, ptr<query_t> q):int {
    var first = 0
    var i = 0
    for i < q.terms.len() {
        var at = fuzzy.find(q.terms[i], self.at, self.n, 0)
        if at < 0 { return NO }
        if i == 0 { first = at }
        i += 1
    }
    var s = self.lead(q.terms[0], first)
    var whole = first
    if q.terms.len() > 1 { whole = fuzzy.find(q.whole, self.at, self.n, 0) }
    if whole == 0 && self.n == q.whole.len() { return s + 4000 }
    if q.terms.len() > 1 && whole >= 0 { return s + 1500 }
    return s
}

// --- the best of many -------------------------------------------------------------------------------------------------------

// Each a score above an entry, turned round so that of two alike the first in the index is the larger.
type best_t = struct {
    vec<int> v
    int most
    int floor
}

const LAST = 0xffffffff

fn best(int most):best_t { return best_t{v: vec<int>.alloc(&ac.heap, 0, 0), most: most, floor: -(1 << 62)} }

fn best_t.add(*self, int score, int entry) {
    var x = score * (LAST + 1) + LAST - entry
    if x <= self.floor { return }
    self.v.push(x)
    if self.v.len() >= self.most * 4 { self.cut() }
}

fn best_t.cut(*self) {
    fuzzy.sort(self.v)
    if self.v.len() < self.most { return }
    str.cut<int>(&self.v, self.most)
    self.floor = self.v[self.most - 1]
}

// Puts them at the end of `out`: of those alike the shorter path first.
fn best_t.give(*self, ptr<vec<hit_t>> out) {
    self.cut()
    var from = out.len()
    var last = NO
    var i = 0
    for i < self.v.len() {
        var entry = LAST - (self.v[i] & LAST)
        var score = self.v[i] >> 32
        if score != last { from = out.len() }
        last = score
        if entry < of_file { look(0) } else { look(1) }
        var h = hit(path_of(entry - first), is_folder(entry - first))
        var k = out.len()
        out.push(h)
        for k > from && sooner(h.path, (*out)[k - 1].path) {
            (*out)[k] = (*out)[k - 1]
            k -= 1
        }
        (*out)[k] = h
        i += 1
    }
    self.v.deinit()
}

fn sooner(string a, string b):bool {
    var n = str.count(a) - str.count(b)
    return n < 0 || (n == 0 && str.less(a, b))
}

// --- the search -------------------------------------------------------------------------------------------------------------

const MOST = 200
const NEWEST = 20
const LIKELY = 1500

// 0 all, 1 folders, then by what they are: documents, images, audio, video, archives. What is gone passes none.
fn passes(int entry, int filter):bool {
    return (byte(flags + entry) & 128) == 0 && fits(byte(flags + entry), filter)
}

// To this a package is no folder, but it may be a document. 7 is a document that is an image.
fn fits(int of, int filter):bool {
    if filter == 0 { return true }
    if filter == 1 { return (of & 1) != 0 && of >> 3 == 0 }
    return of >> 3 == filter - 1 || (of >> 3 == 7 && filter <= 3)
}

// What answers `query`, the best first; without one the files of the user that changed last.
pub fn search(string query, int filter, ptr<vec<hit_t>> out) {
    clear(out)
    var q = prepare(query)
    mac.index_hold()
    there = mac.index_part(0) != null
    if q.terms.len() == 0 {
        if query.len() == 0 && there { newest(filter, out) }
    } else if there {
        by_name(&q, filter, out)
        // The rest of the words may stand in the names of the folders above.
        if q.terms.len() >= 2 && q.terms.len() <= 8 && out.len() < MOST { by_folder(&q, filter, out) }
    }
    mac.index_release()
    var path = place(query)
    if path.len() > 0 { put_place(path, filter, out) }
    q.done()
}

fn newest(int filter, ptr<vec<hit_t>> out) {
    var top = best(NEWEST)
    var part = 0
    for part < PARTS && look(part) {
        var i = 0
        for i < entries {
            if (byte(flags + i) & 7) == 4 && passes(i, filter) { top.add(word(mtime, i), first + i) }
            i += 1
        }
        part += 1
    }
    top.give(out)
}

fn by_name(ptr<query_t> q, int filter, ptr<vec<hit_t>> out) {
    var top = best(MOST)
    var part = 0
    for part < PARTS && look(part) {
        named_so(q, filter, &top)
        part += 1
    }
    top.give(out)
}

// Each name is judged once, then the entries that have it.
fn named_so(ptr<query_t> q, int filter, ptr<best_t> top) {
    var scores = libc.malloc((names * 4) as u64)
    var some = false
    var i = 0
    for i < names {
        var s = NO
        if (bits(i) & q.mask) == q.mask {
            s = name_of(i).score(q)
            if s != NO { some = true }
        }
        *((scores as int + i * 4) as anyptr as ptr<i32>) = s as i32
        i += 1
    }
    i = 0
    for some && i < entries {
        var s = *((scores as int + word(name, i) * 4) as anyptr as ptr<i32>) as int
        if s != NO && passes(i, filter) && word(parent, i) != i { top.add(s + LIKELY * likely(i), first + i) }
        i += 1
    }
    libc.free(scores)
}

// Which terms a name has, a bit each, and above them which of these begin a word of it.
fn holds(ptr<query_t> q, int i):int {
    var m = bits(i)
    var out = 0
    var k = 0
    for k < q.terms.len() {
        if (m & q.masks[k]) == q.masks[k] {
            var n = name_of(i)
            var at = fuzzy.find(q.terms[k], n.at, n.n, 0)
            if at >= 0 { out = out | 1 << k }
            for at >= 0 && !n.begins(at) {
                at = fuzzy.find(q.terms[k], n.at, n.n, at + 1)
            }
            if at >= 0 { out = out | 256 << k }
        }
        k += 1
    }
    return out
}

fn by_folder(ptr<query_t> q, int filter, ptr<vec<hit_t>> out) {
    var top = best(MOST - out.len())
    var part = 0
    for part < PARTS && look(part) {
        placed_so(q, filter, &top)
        part += 1
    }
    top.give(out)
}

fn placed_so(ptr<query_t> q, int filter, ptr<best_t> top) {
    var held = libc.malloc((names * 2) as u64)
    var i = 0
    for i < names {
        *((held as int + i * 2) as anyptr as ptr<u16>) = holds(q, i) as u16
        i += 1
    }
    // What the names from the root down to a folder have. Folders come before what is in them.
    var above = libc.calloc(entries as u64, 1 as u64)
    var every = (1 << q.terms.len()) - 1
    i = 0
    for i < entries {
        var up = word(parent, i)
        var id = word(name, i)
        var own = *((held as int + id * 2) as anyptr as ptr<u16>) as int
        if up != i {
            var from = byte(above as int + up)
            if is_folder(i) { *((above as int + i) as anyptr as ptr<u8>) = (from | own >> 8) as u8 }
            var has = own & 255
            if has != 0 && has != every && (has | from) == every && passes(i, filter) {
                var k = 0
                for ((has >> k) & 1) == 0 {
                    k += 1
                }
                var n = name_of(id)
                var at = fuzzy.find(q.terms[k], n.at, n.n, 0)
                var s = n.lead(q.terms[k], at) + LIKELY * likely(i)
                if at == 0 && n.n == q.terms[k].len() { s += 4000 }
                top.add(s, first + i)
            }
        }
        i += 1
    }
    libc.free(held)
    libc.free(above)
}

// What the query names itself, if it is there, before all others.
fn put_place(string named, int filter, ptr<vec<hit_t>> out) {
    var path = mac.real(named)
    if path.len() == 0 { return }
    var facts = str.split(mac.facts(path), 9)
    var there = facts.len() > 5 && fits(str.number(facts[5]), filter)
    var folder = facts[0] == 'd'
    facts.deinit()
    if !there { return }
    var i = 0
    for i < out.len() && (*out)[i].path != path {
        i += 1
    }
    if i < out.len() || out.len() == MOST {
        if i == out.len() { i -= 1 }
        str.drop(&(*out)[i].path)
        str.remove<hit_t>(out, i)
    }
    str.insert<hit_t>(out, 0, hit(path, folder))
}
