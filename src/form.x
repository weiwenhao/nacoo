// form.x: a page of the settings as the system lays out its forms: titled cards of rows with a line between, and what stands in them
//
// What the model puts in a row comes with its sizes and gaps from the model's source. The form around it, its margins, heights, lines
// and titles, the switches, boxes, menus and buttons are SwiftUI's: those numbers were measured in pictures of the model.
import allocator as ac
import cpui.src.core
import cpui.src.render
import nacoo.src.dialog
import nacoo.src.drop
import nacoo.src.ink
import nacoo.src.mac
import nacoo.src.motion
import nacoo.src.pal
import nacoo.src.store
import nacoo.src.str
import nacoo.src.words

pub const LEFT = 260.0
// Where the rows' content begins.
pub const IN = 270.0
// The title bar, under which the page passes.
pub const BAR = 52.0

// The window's size, and where the rows' content ends.
pub f32 wide = 900.0
pub f32 high = 700.0
pub f32 end = 870.0

pub pal.list_t list = pal.list_t{}

// --- a page is gone through twice a frame: first to know where its cards end, then to draw what shows -----------------------

type card_t = struct {
    f32 y
    f32 h
}

vec<card_t> cards = []
// Where a line parts two rows.
vec<f32> lines = []
bool measuring = false
// How far down the page it has come, and whether a card is open there, has a row, or had a footer.
f32 at = 0.0
bool open = false
bool filled = false
bool footed = false
// The row in hand: its place in the window, and its number for the pointer.
pub f32 y = 0.0
pub f32 h = 0.0
int id = 0
// What is drawn now is switched off with its feature.
pub bool off = false

// What is to be done later, or when a field is left; in lists, as a function cannot be a global by itself.
type done_t = fn():void

pub fn start() {
    cards = vec<card_t>.alloc(&ac.heap, card_t{}, 0)
    lines = vec<f32>.alloc(&ac.heap, 0.0, 0)
    later = vec<done_t>.alloc(&ac.heap, nothing, 0)
    leave = vec<done_t>.alloc(&ac.heap, nothing, 1)
    draft = pal.field(pal.IN_FORM)
    filter = pal.field(pal.IN_FORM)
}

fn begin(bool measure) {
    measuring = measure
    at = BAR + 10.0
    open = false
    footed = false
    id = 1000
}

fn close() {
    if !open { return }
    open = false
    if measuring { cards[cards.len() - 1].h = at - cards[cards.len() - 1].y }
}

// Draws the page `rows` puts together.
pub fn page(ptr<core.ui_core_t> ui, fn(ptr<core.ui_core_t>):void rows) {
    str.clear<card_t>(&cards)
    str.clear<f32>(&lines)
    begin(true)
    rows(ui)
    close()
    list.view = high - BAR
    list.content = at + 20.0 - BAR
    list.limit()
    var i = 0
    for i < cards.len() {
        var c = cards[i]
        i += 1
        if c.y - list.at < high && c.y + c.h > list.at { ink.round(ui, LEFT, c.y - list.at, wide - 20.0 - LEFT, c.h, 12.0, ink.card()) }
    }
    i = 0
    for i < lines.len() {
        var l = lines[i] - list.at
        i += 1
        if l > -1.0 && l < high { ink.round(ui, IN, l, end - IN, 1.0, 0.0, ink.shade(0.049)) } // drawn by the system: a form's line
    }
    begin(false)
    rows(ui)
    close()
}

// The card of the rows to come.
pub fn card() {
    close()
    if footed { at += 30.0 } else { at += 10.0 }
    footed = false
    open = true
    filled = false
    if measuring { cards.push(card_t{y: at}) }
}

// The same with a title over it.
pub fn section(ptr<core.ui_core_t> ui, string key) {
    close()
    // The first is as near to the bar as a card without one.
    if at > BAR + 10.0 { at += 30.0 } else { at += 10.0 }
    var top = at - list.at
    if measuring { mark(key, true, at + 9.0) } else if shows(top, 26.0) {
        var title = words.t(key)
        pill(ui, key, true, title, IN, top)
        ink.text(ui, IN, top, title, 13.0, 600, ink.label())
    }
    at += 16.0
    footed = false
    card()
}

// This pass is the one that draws.
pub fn drawing():bool { return !measuring }

fn shows(f32 top, f32 tall):bool { return top < high && top + tall > 0.0 }

// The next row, `tall` high: whether it is to be drawn, and is there for the pointer.
pub fn row(f32 tall):bool {
    if filled {
        if measuring { lines.push(at) }
        at += 1.0
    }
    filled = true
    y = at - list.at
    h = tall
    at += tall
    id += 16
    return !measuring && shows(y, tall)
}

// A note under the card.
pub fn footer(ptr<core.ui_core_t> ui, string s) {
    close()
    var p = ink.para_pic(s, 10.0, 400, 0, end - IN, 0, 13.0, ink.label2())
    var top = at - list.at + 10.0
    if !measuring && shows(top, p.height) { ink.put(ui, p, IN, top) }
    at += 10.0 + p.height
    footed = true
}

// The rows of a feature: pale and without life while it is off.
pub fn when(ptr<core.ui_core_t> ui, bool on, fn(ptr<core.ui_core_t>):void rows) {
    if on || measuring {
        rows(ui)
        return
    }
    off = true
    ui.stack().absolute().left(0.0).top(0.0).w_px(wide).h_px(high).opacity(0.45).children(rows)
    off = false
}

// --- where the search over the settings leads ------------------------------------------------------------------------------

// The row or, by its title, the section that was asked for by its English name, until the page has been scrolled to it; and the one
// that is lit.
string sought = ''
string lit = ''
bool of_section = false
f64 lit_at = 0.0
// The page's way there.
f32 from = 0.0
f32 to = 0.0

pub fn seek(string key, bool section) {
    str.assign(&sought, key)
    str.assign(&lit, '')
    of_section = section
    pal.again = true
}

// `middle` is that of the row or section `key`, down the page.
fn mark(string key, bool section, f32 middle) {
    if sought.len() == 0 || section != of_section || sought != key { return }
    str.assign(&sought, '')
    str.assign(&lit, key)
    lit_at = pal.now
    from = list.at
    to = middle - high / 2.0
    pal.again = true
}

// Before a frame: moves to what was sought. The light goes after two seconds.
pub fn glide() {
    if lit.len() == 0 { return }
    var t = (pal.now - lit_at) as f32
    if motion.on && t < 0.28 {
        list.at = from + (to - from) * motion.ease_out(t / 0.28)
        pal.moving = true
    } else if to != from {
        list.at = to
        from = to
        pal.again = true
    }
    if t >= 2.6 || !motion.on && t >= 2.0 { str.assign(&lit, '') } else if t >= 2.0 { pal.moving = true } else { pal.due(2.0 - t as f64) }
}

fn pill(ptr<core.ui_core_t> ui, string key, bool section, string name, f32 x, f32 top) {
    if lit.len() == 0 || section != of_section || lit != key { return }
    var t = (pal.now - lit_at) as f32
    f32 a = 0.35
    if t > 2.0 { a = 0.35 * (1.0 - motion.ease_out((t - 2.0) / 0.6)) }
    ink.round(ui, x - 6.0, top - 2.0, ink.width(name, 13.0, 400) + 12.0, 20.0, 10.0, ink.fade(ink.accent(), a))
}

// --- the pointer, and what waits for the frame to end -----------------------------------------------------------------------

pub fn over(f32 x, f32 top, f32 w, f32 tall):bool { return !off && pal.py >= BAR && pal.over(x, top, w, tall) }

// Whether part `part` of the row, of 16, was clicked in this box.
pub fn tapped(int part, f32 x, f32 top, f32 w, f32 tall):bool { return !off && (pal.py >= BAR || pal.released) && pal.tapped(id + part, x, top, w, tall) }

pub fn holds(int part):bool { return pal.holds(id + part) }

// How far the light on part `part` has come.
pub fn hover(int part, bool on):f32 { return motion.hover(id + part, on) }

fn nothing() {}

vec<done_t> later = []

// `what` opens a menu or a window of the system, which has a loop of its own: not within a frame.
pub fn after(fn():void what) {
    later.push(what)
    pal.again = true
}

// Does what the last frame left; true when there was something.
pub fn settle():bool {
    if later.len() == 0 { return false }
    var i = 0
    for i < later.len() {
        later[i]()
        i += 1
    }
    str.clear<done_t>(&later)
    pal.again = true
    return true
}

// --- what stands in a row ---------------------------------------------------------------------------------------------------

// The name of the row and what is said below it, in 11 points.
pub fn name(ptr<core.ui_core_t> ui, f32 x, string key, string more) { named(ui, x, key, 400, more, 11.0) }

// A name the search over the settings can lead to.
pub fn titled(ptr<core.ui_core_t> ui, f32 x, string key, int weight, f32 top) {
    var s = words.t(key)
    pill(ui, key, false, s, x, top)
    ink.text(ui, x, top, s, 13.0, weight, ink.label())
}

pub fn named(ptr<core.ui_core_t> ui, f32 x, string key, int weight, string more, f32 small) {
    var top = y + 10.0
    if more.len() == 0 && h > 40.0 { top = ink.half(y + h / 2.0 - 8.0) }
    titled(ui, x, key, weight, top)
    if more.len() == 0 { return }
    ink.cut(ui, x, top + 18.0, end - x - 60.0, more, small, 400, ink.label2())
}

// Has the search over the settings find the row to come, `tall` high, by `key`.
pub fn known(string key, f32 tall) {
    if measuring { mark(key, false, at + tall / 2.0) }
}

pub fn title(ptr<core.ui_core_t> ui, f32 x, string s, f32 max) { ink.cut(ui, x, ink.half(y + (h - 16.5) / 2.0), max, s, 13.0, 400, ink.label()) }

// The switch at the end of a row, `top` of it from the window's top.
pub fn toggle(ptr<core.ui_core_t> ui, bool on, f32 top):bool {
    var x = end - 36.0
    ink.round(ui, x, top, 36.0, 16.0, 8.0, ink.track(on))
    var knob = x + 1.5
    if on { knob = x + 13.5 }
    var shadow = core.box_shadow_new(8.0, ink.color(0x14000000)).with_offset(0.0, 2.0) // drawn by the system: the knob's
    ui.stack().absolute().left(knob).top(top + 1.5).w_px(21.0).h_px(13.0).rounded(6.5).bg(ink.color(ink.knob(on))).box_shadow(shadow).show()
    return tapped(1, x, top, 36.0, 16.0)
}

// A row with a switch for the setting `key`.
pub fn turn(ptr<core.ui_core_t> ui, string key, bool usual, string label, string more) {
    f32 tall = 36.5
    if more.len() > 0 { tall = 52.0 }
    known(label, tall)
    if !row(tall) { return }
    name(ui, IN, label, words.t(more))
    var on = store.on(key, usual)
    if toggle(ui, on, y + 10.5) { store.turn(key, !on) }
}

// The switch of a whole feature, with its tile.
pub fn feature(ptr<core.ui_core_t> ui, string key, bool usual, string symbol, int tint, string label, string more) {
    known(label, 52.0)
    if !row(52.0) { return }
    ink.put(ui, ink.tile_pic(symbol, tint, 30.0, 1.0), IN, y + 11.0)
    named(ui, IN + 40.0, label, 600, words.t(more), 11.0)
    var on = store.on(key, usual)
    if toggle(ui, on, y + 10.5) { store.turn(key, !on) }
}

// What the menu that is to open sets: one of `values`, called by its line of `items`.
string menu_key = ''
string menu_values = ''
string menu_items = ''
int menu_chosen = 0
f32 menu_x = 0.0
f32 menu_y = 0.0

fn choose() { drop.ask(menu_items, menu_chosen, menu_x, menu_y, wide, high, chose) }

fn chose(int i) {
    var all = str.split(menu_values, 10)
    store.put(menu_key, all[i])
    all.deinit()
}

// A row with a menu for the setting `key`: `values` and what they are called, one on a line.
pub fn pick(ptr<core.ui_core_t> ui, string key, string usual, string values, string names, string label, string more) {
    f32 tall = 37.5
    if more.len() > 0 { tall = 52.0 }
    known(label, tall)
    if !row(tall) { return }
    name(ui, IN, label, words.t(more))
    var now = store.get(key)
    if now.len() == 0 { now = usual }
    var all = str.split(values, 10)
    var called = str.split(names, 10)
    var i = 0
    for i < all.len() && all[i] != now {
        i += 1
    }
    if i == all.len() { i = 0 }
    var top = y + 8.0
    if more.len() == 0 { top = y + 8.5 }
    var w = ink.width(called[i], 13.0, 400)
    var x = end - 35.5 - w
    ink.text(ui, x, top + 2.0, called[i], 13.0, 400, ink.label())
    var button = end - 23.5
    ink.round(ui, button, top, 20.0, 20.0, 10.0, ink.surface())
    ink.symbol(ui, button, top, 20.0, 20.0, 'chevron.up.chevron.down', 10.0, 700, ink.label())
    if !off && pal.py >= BAR && pal.pressed && pal.over(x - 8.0, top, end - x + 8.0, 20.0) {
        str.assign(&menu_key, key)
        str.assign(&menu_values, values)
        str.assign(&menu_items, names)
        menu_chosen = i
        // So that the name of what is chosen stays where it is.
        menu_x = x - 23.0
        menu_y = top - 1.0
        after(choose)
    }
    all.deinit()
    called.deinit()
}

pub fn button_width(string s):f32 { return ink.width(s, 13.0, 400) + 24.0 }

// A button with a text, its left edge at `x`.
pub fn button(ptr<core.ui_core_t> ui, int part, f32 x, f32 top, string s, bool live):bool {
    var w = button_width(s)
    plate(ui, part, x, top, w, 24.0, live)
    var c = ink.label()
    if !live { c = ink.fade(c, 0.3) }
    ink.text(ui, x + 12.0, top + 4.0, s, 13.0, 400, c)
    return live && tapped(part, x, top, w, 24.0)
}

pub fn plate(ptr<core.ui_core_t> ui, int part, f32 x, f32 top, f32 w, f32 tall, bool live) {
    var c = ink.surface()
    if !live { c = ink.shade(0.04) } // drawn by the system: a button that is off
    if live && over(x, top, w, tall) && holds(part) { c = ink.pressed() }
    ink.round(ui, x, top, w, tall, 6.0, c)
}

// The model makes symbols and marks in a row that is off pale twice.
fn paler(u32 c):u32 {
    if off { return ink.fade(c, 0.5) }
    return c
}

// A small button that is only a symbol, in a box of 24 points; gives whether it was clicked.
pub fn mini(ptr<core.ui_core_t> ui, int part, f32 x, f32 top, string symbol, f32 size, int weight, u32 color):bool {
    ink.symbol(ui, x, top, 24.0, 24.0, symbol, size, weight, paler(color))
    return tapped(part, x, top, 24.0, 24.0)
}

// What takes a line out of a list, at the end of its row.
pub fn cross(ptr<core.ui_core_t> ui, int part):bool { return mini(ui, part, end - 19.5, ink.half(y + h / 2.0 - 11.5), 'xmark.circle.fill', 13.0, 400, ink.label3()) }

// A box with a mark when it is on, `x` its left edge.
pub fn check(ptr<core.ui_core_t> ui, int part, f32 x, bool on):bool {
    var top = ink.half(y + h / 2.0 - 8.0)
    if on {
        ink.round(ui, x, top, 16.0, 16.0, 5.5, paler(ink.accent()))
        ink.symbol(ui, x, top, 16.0, 16.0, 'checkmark', 10.5, 900, paler(0xffffffff))
    } else {
        ink.round(ui, x, top, 16.0, 16.0, 5.5, ink.shade(0.05)) // drawn by the system: an empty box
        pal.outline(ui, x, top, 16.0, 16.0, 5.5, ink.shade(0.12)) // drawn by the system
    }
    return tapped(part, x - 2.0, top - 2.0, 20.0, 20.0)
}

// A sentence in the middle of a row of its own.
pub fn note(ptr<core.ui_core_t> ui, string s) {
    if row(36.0) { ink.center(ui, (IN + end) / 2.0, y + 10.0, s, 13.0, 400, ink.label2()) }
}

// --- text fields ------------------------------------------------------------------------------------------------------------

// The field that has the keyboard, by a name its owner gives it; '' for none. What goes with `leave` runs when it loses it.
pub string typing = ''
// The press in hand is on a field: elsewhere it takes the keyboard from the one that has it.
pub bool held = false
pub ptr<pal.field_t> typed = null
vec<done_t> leave = []
// What is being typed in a row, and what a list is narrowed to.
pub pal.field_t draft = pal.field_t{}
pub pal.field_t filter = pal.field_t{}
// Where its caret is, for the input method.
pub render.rect_t caret = render.rect_t{}

pub fn enter(string who, ptr<pal.field_t> f, fn():void done) {
    held = true
    if typing == who { return }
    left()
    str.assign(&typing, who)
    typed = f
    leave[0] = done
    f.touched = pal.now
    pal.again = true
}

// The field gives the keyboard back.
pub fn left() {
    if typing.len() == 0 { return }
    str.assign(&typing, '')
    typed = null
    leave[0]()
    pal.again = true
}

// The field without what it stands in; `x` is where its text begins. Gives whether it has the keyboard.
pub fn text(ptr<core.ui_core_t> ui, int part, string who, ptr<pal.field_t> f, f32 x, f32 top, f32 w, f32 size, fn():void done):bool {
    var tall = size + 3.0
    if !off && pal.pressed && pal.over(x, top, w, tall) {
        held = true
        enter(who, f, done)
    }
    var on = typing == who
    var c = f.show(ui, id + part, x, top, w, tall, size, '', on && !dialog.open)
    if on { caret = render.rect_new(c, top, 1.0, tall) }
    return on
}

// The line over a long list that narrows it.
pub fn sieve(ptr<core.ui_core_t> ui, string prompt) {
    if !row(36.0) { return }
    ink.symbol(ui, IN + 1.0, y + 10.0, 13.0, 16.0, 'magnifyingglass', 13.0, 400, ink.label2())
    if filter.text.len() == 0 { ink.text(ui, IN + 21.5, y + 9.75, words.t(prompt), 13.0, 400, ink.label2()) }
    if !off && pal.pressed && over(IN, y, end - IN - 24.0, h) { enter('filter', &filter, nothing) }
    text(ui, 1, 'filter', &filter, IN + 21.5, y + 9.75, end - IN - 48.0, 13.0, nothing)
    if filter.text.len() > 0 && cross(ui, 2) {
        filter.write('')
        enter('filter', &filter, nothing)
    }
}
