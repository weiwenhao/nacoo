// menu.x: the menus that open over the palette, on glass of their own
import allocator as ac
import cpui.src.core
import nacoo.src.fuzzy
import nacoo.src.ink
import nacoo.src.mac
import nacoo.src.pal
import nacoo.src.str
import nacoo.src.words

pub const NONE = 0
pub const ACTIONS = 1
pub const APP = 2
pub const FILTER = 3

pub type item_t = struct {
    string title
    string symbol
    string keys
    int what
    bool section // it starts one
    bool danger
    bool off
}

pub int open = NONE
pub string header = ''
// All there are, and those that answer the query, best first.
pub vec<item_t> all = []
vec<int> shown = []
pub int chosen = 0
f32 width = 320.0
f32 scroll = 0.0
// Where it is in the panel, and how high.
pub f32 x = 0.0
pub f32 y = 0.0
pub f32 w = 0.0
pub f32 h = 0.0
bool reveal = false

pub fn start() {
    all = vec<item_t>.alloc(&ac.heap, item_t{}, 0)
    shown = vec<int>.alloc(&ac.heap, 0, 0)
}

fn drop_items() {
    var i = 0
    for i < all.len() {
        str.drop(&all[i].title)
        str.drop(&all[i].symbol)
        str.drop(&all[i].keys)
        i += 1
    }
    str.clear<item_t>(&all)
}

pub fn begin(string title) {
    drop_items()
    str.assign(&header, title)
}

// `symbol` is a symbol's name or an app's path.
pub fn add(int what, string title, string symbol, string keys) {
    all.push(item_t{title: str.keep(title), symbol: str.keep(symbol), keys: str.keep(keys), what: what})
}

pub fn part() { all[all.len() - 1].section = true }
pub fn danger() { all[all.len() - 1].danger = true }
pub fn off(bool to) { all[all.len() - 1].off = to }

// The entry for the favorites, and those that move one among them.
pub fn favorite(bool is_one, bool up, bool down) {
    if is_one { add(pal.FAVORITE, words.t('Remove from Favorites'), 'star.slash', '⇧⌘F') } else { add(pal.FAVORITE, words.t('Add to Favorites'), 'star', '⇧⌘F') }
    part()
    if up { add(pal.UP, words.t('Move Favorite Up'), 'arrow.up', '⌥⌘↑') }
    if down { add(pal.DOWN, words.t('Move Favorite Down'), 'arrow.down', '⌥⌘↓') }
}

pub fn show(int which, int at, f32 wide) {
    open = which
    width = wide
    pal.menu_query.write('')
    pal.rest()
    refine()
    chosen = at
    for chosen < shown.len() && all[shown[chosen]].off {
        chosen += 1
    }
    scroll = 0.0
    reveal = true
    pal.again = true
}

pub fn close() {
    if open == NONE { return }
    open = NONE
    pal.again = true
}

// The items for the query.
pub fn refine() {
    str.clear<int>(&shown)
    var q = mac.fold(str.trim(pal.menu_query.text))
    var i = 0
    if q.len() == 0 {
        for i < all.len() {
            shown.push(i)
            i += 1
        }
        return
    }
    var best = 0
    chosen = 0
    for i < all.len() {
        var s = fuzzy.of(q, mac.fold(all[i].title))
        if s > 0 {
            if s > best {
                best = s
                chosen = shown.len()
            }
            shown.push(i)
        }
        i += 1
    }
    scroll = 0.0
    reveal = true
}

pub fn step(int by) {
    var i = chosen + by
    for i >= 0 && i < shown.len() {
        if !all[shown[i]].off {
            chosen = i
            reveal = true
            return
        }
        i += by
    }
}

// What the chosen item stands for, 0 for none.
pub fn pick():int {
    if chosen < 0 || chosen >= shown.len() || all[shown[chosen]].off { return 0 }
    return all[shown[chosen]].what
}

fn top_of(int k):f32 {
    f32 at = head()
    var i = 0
    for i < k {
        at += 36.0
        i += 1
        if i < shown.len() && i <= k { at += gap(i) }
    }
    return at
}

fn gap(int i):f32 {
    if all[shown[i]].section { return 16.5 }
    return 1.0
}

fn head():f32 {
    if header.len() == 0 { return 0.0 }
    return 23.0
}

// Content and what shows of it, without the 8 above and below.
fn extent():(f32, f32) {
    var most = 204.0 + head()
    var at = head()
    f32 fold = 0.0
    var i = 0
    for i < shown.len() {
        if i > 0 { at += gap(i) }
        var mid = ((at + 18.0) as int) as f32
        if mid <= most { fold = mid }
        at += 36.0
        i += 1
    }
    if at > most { return (at, fold) }
    return (at, at)
}

// Works out its size and place.
pub fn place() {
    w = width
    if shown.len() == 0 {
        h = head() + 36.0 + 16.0 + 38.5
    } else {
        h = extent()[1] + 16.0 + 38.5
    }
    if open == ACTIONS {
        x = pal.W - 8.0 - w
        y = pal.H - 8.0 - h
    } else if open == APP {
        x = 8.0
        y = pal.H - 8.0 - h
    } else {
        x = pal.W - 16.0 - w
        y = 46.0
    }
}

pub fn wheel(f32 by) {
    var e = extent()
    scroll += by
    if scroll > e[0] - e[1] { scroll = e[0] - e[1] }
    if scroll < 0.0 { scroll = 0.0 }
}

// Scrolls so far that the chosen item shows. Before key(), which is what is drawn: not while it is drawn.
pub fn settle() {
    if !reveal || shown.len() == 0 { return }
    reveal = false
    var view = extent()[1]
    var a = top_of(chosen)
    if a - scroll < 0.0 { scroll = a }
    if chosen == 0 { scroll = 0.0 }
    if a + 36.0 - scroll > view { scroll = a + 36.0 - view }
    wheel(0.0)
}

// The pointer over it: chooses, and gives what was clicked, 0 for nothing, -1 when it went down outside.
pub fn point():int {
    var mx = pal.px - x
    var my = pal.py - y
    if mx < 0.0 || my < 0.0 || mx >= w || my >= h {
        if pal.pressed || pal.right { return -1 }
        return 0
    }
    var e = extent()
    f32 top = 8.0
    if open == FILTER { top = 46.5 }
    if my < top - 8.0 || my > top + e[1] + 8.0 { return 0 }
    var i = 0
    for i < shown.len() {
        var ry = top + top_of(i) - scroll
        if mx >= 8.0 && mx < w - 8.0 && my >= ry && my < ry + 36.0 && !all[shown[i]].off {
            if pal.moved && chosen != i { chosen = i }
            if pal.released {
                chosen = i
                return all[shown[i]].what
            }
        }
        i += 1
    }
    return 0
}

fn row(ptr<core.ui_core_t> ui, int i, f32 ry) {
    var it = &all[shown[i]]
    if i == chosen && !it.off { ink.round(ui, 8.0, ry, w - 16.0, 36.0, 10.0, ink.menu_hover()) }
    if !it.off {
        inside(ui, it, ry)
        return
    }
    ui.stack().absolute().left(0.0).top(0.0).w_px(w).h_px(ry + 36.0).opacity(0.225).children(fn(ptr<core.ui_core_t> ui) { inside(ui, it, ry) })
}

fn inside(ptr<core.ui_core_t> ui, ptr<item_t> it, f32 ry) {
    var c = ink.primary()
    var s = ink.menu_symbol()
    if it.danger {
        c = ink.danger()
        s = c
    }
    f32 tx = 16.0
    if it.symbol.len() > 0 {
        if str.has(it.symbol, mac.SLASH) { ink.put(ui, ink.icon_pic(it.symbol, 20.0), 16.0, ry + 8.0) } else { ink.symbol(ui, 16.0, ry + 8.0, 20.0, 20.0, it.symbol, 14.0, 500, s) }
        tx = 44.0
    }
    // Eight between all, and six more that never close before the end.
    f32 room = w - 30.0 - tx
    if it.keys.len() > 0 {
        var k = pal.caps_width(it.keys)
        pal.caps(ui, w - 16.0 - k, ry + 9.0, it.keys)
        room -= k + 8.0
    }
    ink.cut(ui, tx, ry + 10.0, room, it.title, 13.0, 400, c)
}

// Where the line to type in is, in the panel.
pub fn field_y():f32 {
    if open == FILTER { return y + 11.0 }
    return y + h - 28.0
}

// Drawn from its own top left.
pub fn draw(ptr<core.ui_core_t> ui) {
    var e = extent()
    f32 list = 0.0
    f32 field = h - 38.0
    if open == FILTER {
        list = 38.5
        field = 0.0
        ink.round(ui, 0.0, 38.0, w, 0.5, 0.0, ink.separator())
    } else {
        ink.round(ui, 0.0, field - 0.5, w, 0.5, 0.0, ink.separator())
    }
    var tall = e[1] + 16.0
    if shown.len() == 0 { tall = head() + 52.0 }
    ui.stack().absolute().left(0.0).top(list).w_px(w).h_px(tall).overflow_hidden().children(fn(ptr<core.ui_core_t> ui) {
        var y0 = 8.0 - scroll
        if header.len() > 0 { ink.cut(ui, 18.0, y0 + 5.0, w - 36.0, header, 11.0, 500, ink.label2()) }
        if shown.len() == 0 {
            ink.center(ui, w / 2.0, y0 + head() + 10.0, words.t('No Results'), 13.0, 400, ink.tertiary())
            return
        }
        var i = 0
        for i < shown.len() {
            var ry = y0 + top_of(i)
            if ry > -40.0 && ry < tall {
                if i > 0 && all[shown[i]].section { ink.round(ui, 16.0, ry - 8.5, w - 32.0, 0.5, 0.0, ink.separator()) }
                row(ui, i, ry)
            }
            i += 1
        }
    })
    var prompt = words.t('Search for actions…')
    var fy = field + 10.0
    if open == FILTER {
        prompt = words.t('Search…')
        fy = field + 11.0
    }
    pal.menu_query.show(ui, 90, 18.0, fy, w - 36.0, 16.0, 13.0, prompt, true)
}

fn flag(bool b):int {
    if b { return 1 }
    return 0
}

fn mix(u64 k, int v):u64 { return (k ^ (v as u64)) * (0x100000001b3 as u64) }

// Changes with everything that is drawn.
pub fn key():u64 {
    var q = &pal.menu_query
    var k = str.hash(q.text) ^ (str.hash(q.part) * (3 as u64)) ^ str.hash(header)
    var i = 0
    for i < all.len() {
        var it = &all[i]
        k = mix(k ^ str.hash(it.title), 1) ^ (str.hash(it.symbol) * (5 as u64)) ^ (str.hash(it.keys) * (7 as u64))
        k = mix(k, flag(it.section) * 4 + flag(it.danger) * 2 + flag(it.off))
        i += 1
    }
    k = mix(mix(mix(mix(k, open), shown.len()), chosen), (scroll * 4.0) as int)
    k = mix(mix(k, q.caret), q.anchor)
    if ink.dark { k = mix(k, 2) }
    return k
}
