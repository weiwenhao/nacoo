// sums.x: what was calculated before: what the user took an answer of, 200 at most
import allocator as ac
import nacoo.src.pal
import nacoo.src.store
import nacoo.src.str
import nacoo.src.words

const MOST = 200

// Written as in English, whatever the user's numbers look like.
pub type sum_t = struct {
    f64 at
    string expression
    string shown
    string copied
}

// The newest last, as in the file.
pub vec<sum_t> all = []
bool loaded = false
// Counts changes.
pub int version = 1

fn put(ptr<str.buf_t> o, ptr<sum_t> s) {
    o.num(s.at as int)
    o.byte(9)
    o.escaped(s.expression)
    o.byte(9)
    o.escaped(s.shown)
    o.byte(9)
    o.escaped(s.copied)
    o.byte(10)
}

fn write() {
    var o = str.buf()
    var i = 0
    for i < all.len() {
        put(&o, &all[i])
        i += 1
    }
    str.write_file(store.path('sums'), o.ref(), o.len())
    o.b.deinit()
}

// Reads them when they are first needed.
pub fn load() {
    if loaded { return }
    loaded = true
    all = vec<sum_t>.alloc(&ac.heap, sum_t{}, 0)
    var got = str.read_file(store.path('sums'))
    var b = got[1]
    var rows = str.split(str.at(b.ref(), b.len()), 10)
    b.b.deinit()
    var i = 0
    for i < rows.len() {
        var p = str.split(rows[i], 9)
        if p.len() == 4 { all.push(sum_t{at: str.number(p[0]) as f64, expression: words.plain(p[1]), shown: words.plain(p[2]), copied: words.plain(p[3])}) }
        p.deinit()
        i += 1
    }
    rows.deinit()
}

fn release(ptr<sum_t> s) {
    str.drop(&s.expression)
    str.drop(&s.shown)
    str.drop(&s.copied)
}

// Puts it at the end, unless it is there already.
pub fn record(string expression, string shown, string copied) {
    load()
    var n = all.len()
    if n > 0 && all[n - 1].expression == expression && all[n - 1].shown == shown && all[n - 1].copied == copied { return }
    all.push(sum_t{at: pal.clock(), expression: str.keep(expression), shown: str.keep(shown), copied: str.keep(copied)})
    version += 1
    if n < MOST {
        var o = str.buf()
        put(&o, &all[n])
        str.append_file(store.path('sums'), o.ref(), o.len())
        o.b.deinit()
        return
    }
    for all.len() > MOST {
        release(&all[0])
        str.remove<sum_t>(&all, 0)
    }
    write()
}

pub fn remove(int i) {
    release(&all[i])
    str.remove<sum_t>(&all, i)
    version += 1
    write()
}

pub fn clear() {
    load()
    var i = 0
    for i < all.len() {
        release(&all[i])
        i += 1
    }
    str.clear<sum_t>(&all)
    version += 1
    write()
}
