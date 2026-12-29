// rank.x: how well an entry answers a query, and in which order the answers come
import allocator as ac
import cpui.src.core
import libc
import nacoo.src.fuzzy
import nacoo.src.items
import nacoo.src.mac
import nacoo.src.store
import nacoo.src.str
import nacoo.src.words

const NO = -1000000000
const EXACT = 1000000000

// --- what was opened before -------------------------------------------------------------------------------------------------

const DECAY = 0.0000008022536812036 // ln 2 in ten days

type visit_t = struct {
    string key
    f64 anchor // when its score is down to 1
    f64 opened
    string terms // folded, 0x1f between, the last one last
}

vec<visit_t> visits = []
core.id_index_t visit_at = core.id_index_t{}
pub int version = 1

pub fn now():f64 {
    libc.timespec ts = libc.timespec{}
    libc.clock_gettime(0, &ts)
    return (ts.tv_sec as f64) + (ts.tv_nsec as f64) / 1000000000.0
}

pub fn start() {
    visits = vec<visit_t>.alloc(&ac.heap, visit_t{}, 0)
    visit_at = core.id_index_new()
    found = vec<int>.alloc(&ac.heap, 0, 0)
    facts = vec<fact_t>.alloc(&ac.heap, fact_t{}, 0)
    row_a = vec<int>.alloc(&ac.heap, 0, 0)
    row_b = vec<int>.alloc(&ac.heap, 0, 0)
    read()
}

pub fn read() {
    var i = 0
    for i < visits.len() {
        str.drop(&visits[i].key)
        str.drop(&visits[i].terms)
        i += 1
    }
    str.clear<visit_t>(&visits)
    visit_at.clear()
    version += 1
    var got = str.read_file(store.path('usage'))
    var b = got[1]
    var lines = str.split(str.at(b.ref(), b.len()), 10)
    i = 0
    for i < lines.len() {
        var p = str.split(lines[i], 9)
        if p.len() >= 4 {
            var v = visit_t{key: str.keep(p[0]), anchor: str.number(p[1]) as f64, opened: str.number(p[2]) as f64, terms: str.keep(p[3])}
            visit_at.insert(str.hash(v.key), visits.len())
            visits.push(v)
        }
        p.deinit()
        i += 1
    }
    lines.deinit()
    b.b.deinit()
}

fn write() {
    var o = str.buf()
    var i = 0
    var t = now()
    for i < visits.len() {
        var v = visits[i]
        if v.anchor > t {
            o.add(v.key)
            o.byte(9)
            o.num(v.anchor as int)
            o.byte(9)
            o.num(v.opened as int)
            o.byte(9)
            o.add(v.terms)
            o.byte(10)
        }
        i += 1
    }
    str.write_file(store.path('usage'), o.ref(), o.len())
    o.b.deinit()
    version += 1
}

fn often(f64 anchor, f64 at):f64 {
    var e = DECAY * (anchor - at)
    if e <= 0.0 { return 1.0 }
    if e > 700.0 { e = 700.0 }
    return libc.exp(e)
}

pub fn frecency(string key):f64 {
    var i = visit_at.find(str.hash(key))
    if i < 0 { return 1.0 }
    return often(visits[i].anchor, now())
}

fn terms(string key):string {
    var i = visit_at.find(str.hash(key))
    if i < 0 { return '' }
    var t = now()
    if t - visits[i].opened > 408.0 * 3600.0 || visits[i].anchor <= t { return '' }
    return visits[i].terms
}

// `query` is empty when the text was no search for the entry.
pub fn visit(string key, string query) {
    var t = now()
    var i = visit_at.find(str.hash(key))
    if i < 0 {
        i = visits.len()
        visit_at.insert(str.hash(key), i)
        visits.push(visit_t{key: str.keep(key), anchor: 0.0, opened: 0.0, terms: ''})
    }
    var score = often(visits[i].anchor, t)
    visits[i].anchor = t + libc.log(score + 100.0) / DECAY
    visits[i].opened = t
    var term = spoken(query)
    if term.len() > 0 && term.len() <= 64 {
        var all = str.split(visits[i].terms, 31)
        var kept = vec<string>.alloc(&ac.heap, '', 0)
        var k = 0
        for k < all.len() {
            if all[k].len() > 0 && all[k] != term { kept.push(all[k]) }
            k += 1
        }
        if kept.len() > 2 { str.remove<string>(&kept, 0) }
        kept.push(term)
        str.assign(&visits[i].terms, store.joined(kept))
        all.deinit()
        kept.deinit()
    }
    write()
}

pub fn forget(string key) {
    var i = visit_at.find(str.hash(key))
    if i < 0 { return }
    visits[i].anchor = 0.0
    write()
    read()
}

pub fn forget_all() {
    var i = 0
    for i < visits.len() {
        visits[i].anchor = 0.0
        i += 1
    }
    write()
    read()
}

pub fn known(string key):bool { return visit_at.find(str.hash(key)) >= 0 }
pub fn used():bool { return visits.len() > 0 }

// As a query is compared: read in latin letters, folded.
pub fn spoken(string query):string {
    var q = str.trim(query)
    var l = mac.latin(q)
    if l.len() > 0 { return l }
    return mac.fold(q)
}

// --- a query over a text ----------------------------------------------------------------------------------------------------

vec<int> row_a = []
vec<int> row_b = []

fn separator(int c):bool {
    return c == 32 || c == 9 || c == 10 || c == 40 || c == 41 || c == 45 || c == 46 || c == 47 || c == 91 || c == 93
}

fn unit(ptr<items.text_t> t, int i):int {
    var p = (t.units as anyptr as int + i * 2) as anyptr as ptr<u16>
    u16 v = *p
    return v as int
}

fn points(ptr<items.text_t> t, int i):int {
    if separator(unit(t, i - 1)) && !separator(unit(t, i)) { return 3 }
    if i < 64 && ((t.humps >> (i as u64)) & (1 as u64)) != 0 { return 3 }
    return 2
}

fn same(ptr<items.text_t> a, ptr<items.text_t> b):bool {
    return a.n == b.n && a.n > 0 && libc.memcmp(a.units as anyptr, b.units as anyptr, (a.n * 2) as u64) == 0
}

fn begins(ptr<items.text_t> t, ptr<items.text_t> with):bool {
    return with.n > 0 && t.n >= with.n && libc.memcmp(t.units as anyptr, with.units as anyptr, (with.n * 2) as u64) == 0
}

fn more(int a, int b):int {
    if a > b { return a }
    return b
}

// The best alignment of `q` over `t`, where the start of a word is worth more than another letter: its score, or NO, and how
// many separators of `q` had nothing to land on.
fn align(ptr<items.text_t> q, ptr<items.text_t> t):(int, int) {
    if q.n == 0 || t.n == 0 { return (NO, 0) }
    if same(q, t) { return (EXACT, 0) }
    var letters = 0
    var i = 0
    for i < q.n {
        if !separator(unit(q, i)) { letters += 1 }
        i += 1
    }
    if letters > t.n { return (NO, 0) }
    if letters > 2 {
        // Rules out a letter the text lacks.
        var at = 0
        i = 0
        for i < q.n {
            var c = unit(q, i)
            i += 1
            if separator(c) {
                if at < t.n && separator(unit(t, at)) { at += 1 }
                continue
            }
            for at < t.n && unit(t, at) != c {
                at += 1
            }
            if at >= t.n { return (NO, 0) }
            at += 1
        }
    }
    for row_a.len() < t.n {
        row_a.push(NO)
        row_b.push(NO)
    }
    var before = &row_a
    var now_ = &row_b
    var anchor = -1
    var from = 0
    var to = 0
    var matched = 0
    var skipped = 0
    i = 0
    for i < q.n {
        var c = unit(q, i)
        i += 1
        var sep = separator(c)
        var low = anchor + 1
        var high = t.n - (letters - 1 - matched)
        if high > t.n { high = t.n }
        var first = -1
        var gap = NO
        var k = low
        for k < high {
            if anchor >= 0 && k - 2 >= anchor { gap = more(gap, (*before)[k - 2]) }
            var d = unit(t, k)
            var both = d != c && sep && separator(d)
            if d != c && !both {
                (*now_)[k] = NO
                k += 1
                continue
            }
            var p = 1
            if !both {
                p = 4
                if anchor >= 0 || k > 0 { p = points(t, k) }
            }
            if anchor < 0 {
                (*now_)[k] = p
            } else {
                var best = NO
                if (*before)[k - 1] != NO { best = (*before)[k - 1] + p }
                if gap != NO { best = more(best, gap + p - 1) }
                (*now_)[k] = best
            }
            if first < 0 { first = k }
            k += 1
        }
        if first >= 0 {
            anchor = first
            matched += 1
            from = low
            to = high
            var x = before
            before = now_
            now_ = x
        } else if sep {
            skipped += 1
        } else {
            return (NO, 0)
        }
    }
    if anchor < 0 { return (NO, 0) }
    var best = NO
    i = from
    for i < to {
        best = more(best, (*before)[i])
        i += 1
    }
    return (best, skipped)
}

// How loose an answer may be: 0 low, 1 medium, 2 high.
int sensitivity = 1

fn passes((int, int) m, int length):bool {
    if m[0] == NO { return false }
    if m[0] == EXACT { return true }
    var n = length - m[1]
    if sensitivity == 0 { return true }
    if sensitivity == 1 { return 2 * m[0] >= 3 * (n - 2) + 8 }
    return m[0] > 2 * n
}

// --- the order --------------------------------------------------------------------------------------------------------------

int settled_items = 0
int settled_store = 0

// What the settings say of the entries, and their places by name: worked out again when the entries or the settings have changed.
fn settle() {
    if settled_items == items.version && settled_store == store.version { return }
    if settled_items != items.version { place() }
    settled_items = items.version
    settled_store = store.version
    var i = 0
    for i < items.all.len() {
        var e = &items.all[i]
        e.hidden = !allowed(e) || store.has('hidden', e.key)
        e.has_hotkey = store.get(str.cat('hotkey.', e.key)).len() > 0
        e.alias = store.get(str.cat('alias.', e.key))
        i += 1
    }
}

fn place() {
    var order = vec<int>.alloc(&ac.heap, 0, 0)
    var i = 0
    for i < items.all.len() {
        var low = 0
        var high = order.len()
        // Most come in this order already, so it begins with the last.
        var at = high - 1
        for low < high {
            if mac.compare(items.all[order[at]].name, items.all[i].name) <= 0 { low = at + 1 } else { high = at }
            at = (low + high) / 2
        }
        str.insert<int>(&order, low, i)
        i += 1
    }
    i = 0
    for i < order.len() {
        items.all[order[i]].place = i
        i += 1
    }
    order.deinit()
}

type fact_t = struct {
    int entry
    int alias // 0 none, 1 it begins with the query, 2 it is it
    bool aliased
    bool title_exact
    bool title_begins
    bool sub_exact
    int title
    int sub
    int term // 0 none, 1 the query runs past it, 2 it begins with the query, 3 it is it
    int term_n
    f64 often
    int priority
}

vec<fact_t> facts = []
pub vec<int> found = []
int query_n = 0

pub fn priority(int kind):int {
    if kind == items.APP { return 4 }
    if kind == items.PANE { return 1 }
    return 3
}

fn term_hit(string stored, string query, ptr<fact_t> f) {
    var all = str.split(stored, 31)
    var i = all.len() - 1
    for i >= 0 {
        var s = all[i]
        i -= 1
        if s.len() == 0 { continue }
        if s == query {
            f.term = 3
            f.term_n = s.len()
            break
        }
        if s.len() > query.len() {
            if str.starts(s, query) && f.term != 2 {
                f.term = 2
                f.term_n = s.len()
            }
        } else if str.starts(query, s) && query.len() - s.len() <= 3 {
            if f.term == 0 || (f.term == 1 && s.len() > f.term_n) {
                f.term = 1
                f.term_n = s.len()
            }
        }
    }
    all.deinit()
}

fn fact(int at, ptr<items.text_t> latin, ptr<items.text_t> typed, string term):(bool, fact_t) {
    var e = &items.all[at]
    var f = fact_t{entry: at, title: NO, sub: NO}
    var ok = false
    var alias = e.alias
    if alias.len() > 0 {
        f.aliased = true
        var a = items.text(alias, false)
        if same(&a, typed) { f.alias = 2 } else if begins(&a, typed) { f.alias = 1 }
        if f.alias > 0 {
            ok = true
        } else {
            var m = align(typed, &a)
            f.title = m[0]
            if m[0] == EXACT { f.title_exact = true }
            if passes(m, typed.n) { ok = true }
        }
        libc.free(a.units as anyptr)
    }
    var m = align(latin, &items.texts[e.title])
    if passes(m, latin.n) { ok = true }
    if m[0] == EXACT { f.title_exact = true }
    f.title = more(f.title, m[0])
    f.title_begins = begins(&items.texts[e.title], latin)
    var i = e.also
    for i < e.end {
        var by = typed
        if i >= e.words { by = latin }
        m = align(by, &items.texts[i])
        if passes(m, by.n) { ok = true }
        if i < e.words {
            if m[0] == EXACT { f.title_exact = true }
            f.title = more(f.title, m[0])
            if begins(&items.texts[i], typed) { f.title_begins = true }
        }
        i += 1
    }
    if e.sub >= 0 {
        m = align(latin, &items.texts[e.sub])
        if passes(m, latin.n) { ok = true }
        f.sub = m[0]
        f.sub_exact = m[0] == EXACT
    }
    if !ok { return (false, f) }
    term_hit(terms(e.key), term, &f)
    f.often = frecency(e.key)
    f.priority = priority(e.kind)
    return (true, f)
}

fn down(int a, int b):int {
    if a == b { return 0 }
    if a > b { return -1 }
    return 1
}

fn yes(bool a, bool b):int {
    if a == b { return 0 }
    if a { return -1 }
    return 1
}

fn oftener(ptr<fact_t> a, ptr<fact_t> b):int {
    if a.often == b.often { return 0 }
    if a.often > b.often { return -1 }
    return 1
}

fn collate(ptr<fact_t> a, ptr<fact_t> b):int { return down(items.all[b.entry].place, items.all[a.entry].place) }

fn tie(ptr<fact_t> a, ptr<fact_t> b):int {
    var o = oftener(a, b)
    if o == 0 { o = yes(a.aliased, b.aliased) }
    if o == 0 { o = down(a.priority, b.priority) }
    if o == 0 { o = collate(a, b) }
    return o
}

// Below 0 puts `a` first; the first rule that tells the two apart decides.
fn order(ptr<fact_t> a, ptr<fact_t> b):int {
    if query_n == 0 { return tie(a, b) }
    if a.alias != b.alias && (a.alias == 2 || b.alias == 2) { return down(a.alias, b.alias) }
    var o = 0
    if query_n > 3 && (a.title_exact || b.title_exact) {
        o = yes(a.title_exact, b.title_exact)
        if o == 0 { o = down(a.term, b.term) }
        if o == 0 && a.term == 1 { o = down(a.term_n, b.term_n) }
        if o == 0 { o = tie(a, b) }
        return o
    }
    if a.term == 3 || b.term == 3 {
        o = yes(a.term == 3, b.term == 3)
        if o == 0 { o = tie(a, b) }
        return o
    }
    if a.sub_exact || b.sub_exact {
        o = yes(a.sub_exact, b.sub_exact)
        if o == 0 { o = oftener(a, b) }
        if o == 0 { o = down(a.title, b.title) }
        if o == 0 { o = tie(a, b) }
        return o
    }
    o = yes(a.alias == 1, b.alias == 1)
    if o != 0 { return o }
    o = yes(a.term == 2, b.term == 2)
    if o != 0 { return o }
    var la = a.term == 1 && a.term_n >= 3
    var lb = b.term == 1 && b.term_n >= 3
    if a.term == 2 && b.term == 2 {
        o = oftener(a, b)
        if o != 0 { return o }
    }
    if a.term == 1 && b.term == 1 && a.term_n != b.term_n && (la || lb) { return down(a.term_n, b.term_n) }
    if la != lb { return yes(la, lb) }
    o = down(more(a.title, a.sub), more(b.title, b.sub))
    if o == 0 { o = oftener(a, b) }
    if o == 0 { o = down(a.title, b.title) }
    if o == 0 { o = yes(a.title_begins, b.title_begins) }
    if o == 0 { o = down(a.priority, b.priority) }
    if o == 0 { o = collate(a, b) }
    return o
}

// A merge sort: what is equal stays as it came.
fn sort(int from, int to) {
    var n = to - from
    if n < 2 { return }
    var a = &facts[from]
    var spare = libc.malloc((n * @sizeof(fact_t)) as u64) as ptr<fact_t>
    var b = spare
    var width = 1
    for width < n {
        var i = 0
        for i < n {
            var mid = i + width
            if mid > n { mid = n }
            var end = i + 2 * width
            if end > n { end = n }
            var x = i
            var y = mid
            var k = i
            for k < end {
                if x < mid && (y >= end || order(nth(a, x), nth(a, y)) <= 0) {
                    *nth(b, k) = *nth(a, x)
                    x += 1
                } else {
                    *nth(b, k) = *nth(a, y)
                    y += 1
                }
                k += 1
            }
            i += 2 * width
        }
        var s = a
        a = b
        b = s
        width *= 2
    }
    if a as anyptr == spare as anyptr { libc.memcpy(&facts[from] as anyptr, spare as anyptr, (n * @sizeof(fact_t)) as u64) }
    libc.free(spare as anyptr)
}

fn nth(ptr<fact_t> p, int i):ptr<fact_t> { return (p as anyptr as int + i * @sizeof(fact_t)) as anyptr as ptr<fact_t> }

// --- the launcher's rows ----------------------------------------------------------------------------------------------------

// `found` has the entries, first the favorites, then the suggestions, then what matched, then the rest by kind.
pub int favorites = 0
pub int suggested = 0
pub int matched = 0

// Whether its kind is switched on: what is not does not answer to a shortcut or a link either.
pub fn allowed(ptr<items.entry_t> e):bool {
    if e.kind == items.APP { return store.on('show.apps', true) }
    if e.kind == items.PANE { return store.on('show.panes', true) }
    if e.kind == items.ACTION { return store.on('show.actions', true) }
    return items.owner(e.id) != '' || store.on('show.commands', true)
}

fn main_one(ptr<items.entry_t> e):bool { return e.first.len() == 0 || e.first == e.id }

fn listed(int at):bool {
    var i = 0
    for i < found.len() {
        if found[i] == at { return true }
        i += 1
    }
    return false
}

fn plain(int at):fact_t {
    var e = &items.all[at]
    return fact_t{entry: at, often: frecency(e.key), priority: priority(e.kind), aliased: e.alias.len() > 0}
}

// The entries of `kind` not listed yet, the most used first.
fn rest(int kind) {
    str.clear<fact_t>(&facts)
    var i = 0
    for i < items.all.len() {
        var e = &items.all[i]
        if e.kind == kind && !e.hidden && !listed(i) { facts.push(plain(i)) }
        i += 1
    }
    query_n = 0
    sort(0, facts.len())
    take(facts.len())
}

fn take(int n) {
    var i = 0
    for i < facts.len() && i < n {
        found.push(facts[i].entry)
        i += 1
    }
}

// Whether `query` names the kind: 2 exactly, 1 its beginning.
pub fn names_kind(int kind, string query):int {
    var q = mac.fold(query)
    if q.len() == 0 { return 0 }
    var best = 0
    var n = 0
    for n < 4 {
        var s = items.name(kind)
        if n % 2 == 0 { s = str.cat(s, 's') }
        if n < 2 { s = words.t(s) }
        n += 1
        var f = mac.fold(s)
        if f == q { return 2 }
        var at = str.find(f, q, 0)
        if (at == 0 || (at > 0 && f[at - 1] == 32)) && letters(q) >= 3 { best = 1 }
    }
    return best
}

fn letters(string s):int {
    var n = 0
    var i = 0
    for i < s.len() {
        i += str.rune(s, i)[1]
        n += 1
    }
    return n
}

fn suggest() {
    var t = now()
    str.clear<fact_t>(&facts)
    var i = 0
    for i < items.all.len() {
        var e = &items.all[i]
        if e.kind == items.APP && main_one(e) && t - e.put_at < 300.0 && frecency(e.key) <= 1.0 && !e.hidden && !listed(i) { facts.push(plain(i)) }
        i += 1
    }
    query_n = 0
    sort(0, facts.len())
    var from = found.len()
    take(2)
    str.clear<fact_t>(&facts)
    i = 0
    for i < items.all.len() {
        var e = &items.all[i]
        if main_one(e) && !e.hidden && !e.has_hotkey && frecency(e.key) > 1.0 && !listed(i) { facts.push(plain(i)) }
        i += 1
    }
    sort(0, facts.len())
    take(5 - (found.len() - from))
    var offer = 0
    for offer < 3 && found.len() - from < 5 {
        var id = 'command:clipboard-history'
        if offer == 1 { id = 'command:search-files' }
        if offer == 2 { id = 'command:search-emoji' }
        offer += 1
        var at = items.find(id)
        if at < 0 || listed(at) || items.all[at].hidden { continue }
        if items.all[at].alias.len() > 0 || items.all[at].has_hotkey { continue }
        found.push(at)
    }
    suggested = found.len() - from
}

// What answers `q` comes to `facts`, the best first: of all kinds what is not hidden, or everything of one kind.
fn collect(string q, int kind) {
    var term = spoken(q)
    var latin = items.units(term, 0)
    var typed = items.units(mac.fold(q), 0)
    settle()
    sensitivity = store.num('sensitivity', 1)
    str.clear<fact_t>(&facts)
    var i = 0
    for i < items.all.len() {
        var e = &items.all[i]
        if e.kind == kind || (kind < 0 && !e.hidden) {
            var f = fact(i, &latin, &typed, term)
            if f[0] { facts.push(f[1]) }
        }
        i += 1
    }
    query_n = latin.n
    sort(0, facts.len())
    libc.free(latin.units as anyptr)
    libc.free(typed.units as anyptr)
}

// The entries of `kind` that answer `query`, hidden or not, in the order of the items: for the lists in the settings.
pub fn filter(string query, int kind, ptr<vec<int>> out) {
    str.clear<int>(out)
    var q = str.trim(query)
    var i = 0
    if q.len() == 0 {
        for i < items.all.len() {
            if items.all[i].kind == kind { out.push(i) }
            i += 1
        }
        return
    }
    collect(q, kind)
    for i < facts.len() {
        out.push(-facts[i].entry)
        i += 1
    }
    fuzzy.sort(*out)
    i = 0
    for i < out.len() {
        (*out)[i] = -(*out)[i]
        i += 1
    }
}

pub fn answer(string query) {
    str.clear<int>(&found)
    favorites = 0
    suggested = 0
    matched = 0
    settle()
    var q = str.trim(query)
    if q.len() == 0 {
        var keys = str.split(store.get('favorites'), 31)
        var file = 0
        var i = 0
        for i < keys.len() {
            var at = items.by_key(keys[i])
            if at >= 0 && !items.all[at].hidden { found.push(at) }
            // The n-th file among them is -1 - n.
            if str.starts(keys[i], 'file:') && store.on('files', false) {
                found.push(-1 - file)
                file += 1
            }
            i += 1
        }
        keys.deinit()
        favorites = found.len()
        if store.on('suggestions', true) { suggest() }
        var kind = 0
        for kind < 4 {
            rest(kind)
            kind += 1
        }
        return
    }
    var kind = 0
    for kind < 4 {
        if names_kind(kind, q) == 2 {
            rest(kind)
            return
        }
        kind += 1
    }
    collect(q, -1)
    take(200)
    matched = found.len()
    kind = 0
    for kind < 4 {
        if names_kind(kind, q) == 1 { rest(kind) }
        kind += 1
    }
}
