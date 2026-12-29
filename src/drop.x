// drop.x: a menu that drops from a control of the settings: the system's own, or where it has none one drawn over the page
import allocator as ac
import cpui.src.core
import cpui.src.render
import nacoo.src.glass
import nacoo.src.ink
import nacoo.src.mac
import nacoo.src.pal
import nacoo.src.str

const ROW = 26.0
const RULE = 11.0
const PAD = 5.0
const TEXT = 27.0

type picked_t = fn(int):void

fn nothing(int i) {}

pub bool open = false
// '-' is a rule; after a tab comes an icon.
vec<string> items = []
int own = -1
int over = -1
f32 x = 0.0
f32 y = 0.0
f32 w = 0.0
f32 h = 0.0
f32 at = 0.0
f32 full = 0.0
// The button that opened it is still down: let go over another line, it chooses that.
bool held = false
vec<picked_t> picked = []

// `lines`: what it offers, one on a line; `own_line` is checked and lies over the control at `left` and `top` of a window `wide_most` by
// `high_most`. `then` gets the line that was chosen, and is not called when none was.
pub fn ask(string lines, int own_line, f32 left, f32 top, f32 wide_most, f32 high_most, fn(int):void then) {
    if mac.POPUP {
        var i = mac.popup(lines, own_line, left, top)
        if i >= 0 { then(i) }
        return
    }
    if picked.len() == 0 {
        items = vec<string>.alloc(&ac.heap, '', 0)
        picked = vec<picked_t>.alloc(&ac.heap, nothing, 1)
    }
    clear()
    var all = str.split(lines, 10)
    w = 120.0
    f32 tall = 0.0
    f32 before = 0.0
    var i = 0
    for i < all.len() {
        if all[i].len() > 0 {
            if i == own_line { before = tall }
            var wide = ink.width(name_of(all[i]), 13.0, 400) + TEXT + 18.0
            if icon_of(all[i]).len() > 0 { wide += 24.0 }
            if wide > w { w = wide }
            items.push(str.keep(all[i]))
            tall += height(items.len() - 1)
        }
        i += 1
    }
    all.deinit()
    if w > 360.0 { w = 360.0 }
    own = own_line
    over = own_line
    picked[0] = then
    full = tall
    h = tall + 2.0 * PAD
    // The checked line over what the control says, as far as the window goes.
    x = left
    y = top - PAD - 3.0 - before
    if own_line < 0 { y = top }
    if h > high_most - 16.0 { h = high_most - 16.0 }
    if y + h > high_most - 8.0 { y = high_most - 8.0 - h }
    if y < 8.0 { y = 8.0 }
    if x + w > wide_most - 8.0 { x = wide_most - 8.0 - w }
    x = ink.half(x)
    y = ink.half(y)
    at = 0.0
    held = pal.down
    pal.rest()
    open = true
    pal.again = true
}

fn clear() {
    var i = 0
    for i < items.len() {
        str.drop(&items[i])
        i += 1
    }
    str.clear<string>(&items)
}

pub fn close() {
    if !open { return }
    open = false
    pal.again = true
}

fn name_of(string s):string {
    var tab = str.find(s, '\t', 0)
    if tab < 0 { return s }
    return str.sub(s, 0, tab)
}

fn icon_of(string s):string {
    var tab = str.find(s, '\t', 0)
    if tab < 0 { return '' }
    return str.sub(s, tab + 1, s.len())
}

fn height(int i):f32 {
    if items[i] == '-' { return RULE }
    return ROW
}

fn choose(int i) {
    if i < 0 || i >= items.len() || items[i] == '-' { return }
    var then = picked[0]
    close()
    then(i)
}

fn limit() {
    var most = full + 2.0 * PAD - h
    if at > most { at = most }
    if at < 0.0 { at = 0.0 }
}

// Before the page takes the pointer and the wheel.
pub fn point(f32 wheel) {
    if !open { return }
    if wheel != 0.0 {
        at += wheel
        limit()
        pal.again = true
    }
    var inside = pal.px >= x && pal.px < x + w && pal.py >= y && pal.py < y + h
    if pal.pressed && !inside {
        close()
        return
    }
    if pal.pressed { held = false }
    if !pal.moved && !pal.pressed && !pal.released { return }
    var line = -1
    var top = y + PAD - at
    var i = 0
    for i < items.len() && inside {
        if pal.py >= top && pal.py < top + height(i) && items[i] != '-' { line = i }
        top += height(i)
        i += 1
    }
    if pal.moved && line != over {
        over = line
        pal.again = true
    }
    if pal.released {
        if !held || pal.moved { choose(line) }
        held = false
    }
}

// Gives whether the key was its.
pub fn key(core.shortcut_t s):bool {
    if !open { return false }
    if s.key.kind == 0 { return true }
    var k = s.key.named
    if k == core.KEY_ESCAPE { close() } else if k == core.KEY_ENTER || k == core.KEY_SPACE { choose(over) } else if k == core.KEY_DOWN { step(1) } else if k == core.KEY_UP { step(-1) }
    return true
}

fn step(int by) {
    var i = over + by
    for i >= 0 && i < items.len() && items[i] == '-' {
        i += by
    }
    if i < 0 || i >= items.len() { return }
    over = i
    pal.rest()
    f32 top = 0.0
    var k = 0
    for k < i {
        top += height(k)
        k += 1
    }
    if top < at { at = top }
    if top + ROW > at + h - 2.0 * PAD { at = top + ROW - h + 2.0 * PAD }
    limit()
    pal.again = true
}

// Over all that is drawn.
pub fn show(ptr<core.ui_core_t> ui) {
    if !open { return }
    ui.stack().absolute().left(x).top(y).w_px(w).h_px(h).rounded(10.0).shadow(24.0, 8.0, render.color_hex(0x000000).alpha(0.28)).show()
    glass.sheet(ui, x, y, w, h, 10.0, mac.raised())
    ui.stack().absolute().left(x).top(y).w_px(w).h_px(h).rounded(10.0).overflow_hidden().children(fn(ptr<core.ui_core_t> ui) {
        var top = PAD - at
        var i = 0
        for i < items.len() {
            var tall = height(i)
            if top + tall > 0.0 && top < h { line(ui, i, top) }
            top += tall
            i += 1
        }
    })
}

fn line(ptr<core.ui_core_t> ui, int i, f32 top) {
    if items[i] == '-' {
        ink.round(ui, 12.0, top + 5.0, w - 24.0, 1.0, 0.0, ink.separator())
        return
    }
    var c = ink.label()
    if i == over {
        ink.round(ui, PAD, top, w - 2.0 * PAD, ROW, 6.0, ink.chosen())
        c = 0xffffffff
    }
    if i == own { ink.symbol(ui, 8.0, top + 5.0, 16.0, 16.0, 'checkmark', 10.5, 600, c) }
    f32 from = TEXT
    var icon = icon_of(items[i])
    if icon.len() > 0 {
        ink.put(ui, ink.icon_pic(icon, 18.0), from, top + 4.0)
        from += 24.0
    }
    ink.cut(ui, from, top + 5.0, w - from - 12.0, name_of(items[i]), 13.0, 400, c)
}
