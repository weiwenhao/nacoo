// ink.x: pictures of texts, symbols and icons, kept while they are shown, and what puts them and shapes at a place
import allocator as ac
import allocator.types.{allocatable}
import cpui.src.core
import cpui.src.render
import libc
import nacoo.src.mac
import nacoo.src.str
import reflect.{vec_t}

pub type pic_t = struct {
    bool ok
    core.bitmap_t bitmap
    // Where the picture goes from the place asked for, and its size.
    f32 x
    f32 y
    f32 w
    f32 h
    // What is drawn in it.
    f32 width
    f32 height
    // Text the engine draws, in place of a picture, and its color.
    ptr<mac.laid_t> said
    u32 color
}

type slot_t = struct {
    u64 key
    int used
    pic_t pic
}

vec<slot_t> slots = []
core.id_index_t index = core.id_index_t{}
int frame = 0
int bytes = 0
// So many bytes of pictures stay; with more, those of the last frames up to half of that.
const KEPT = mac.PICTURES
// Only the preview of a file has larger ones.
const LARGE = 262144

pub fn start() {
    slots = vec<slot_t>.alloc(&ac.heap, slot_t{}, 0)
    index = core.id_index_new()
    asked = vec<asked_t>.alloc(&ac.heap, asked_t{}, 0)
    bare = vec<u64>.alloc(&ac.heap, 0, 0)
}

pub bool dark = false

// --- colors ----------------------------------------------------------------------------------------------------------------
//
// All are of the model's source: its own by the value it gives them, those it leaves to the system by the system's. The few that
// neither has a name for were measured in pictures of the model; their lines say "drawn by the system".

// Those the user can choose in the system's settings.
u32 tint = 0
u32 chosen_line = 0
u32 resting_line = 0
u32 ring = 0
u32 marked = 0

// Asks the system for its look and its colors, at the start and when they change.
pub fn look() {
    dark = mac.dark()
    tint = mac.color('controlAccentColor')
    chosen_line = mac.color('selectedContentBackgroundColor')
    resting_line = mac.color('unemphasizedSelectedContentBackgroundColor')
    ring = mac.color('keyboardFocusIndicatorColor')
    marked = mac.color('selectedTextBackgroundColor')
    forget()
}

// `a` of black in light, `d` of white in dark, 0xAARRGGBB.
fn ink(f32 d, f32 a):u32 {
    if dark { return (((d * 255.0 + 0.5) as int) as u32) << 24 | 0xffffff }
    return (((a * 255.0 + 0.5) as int) as u32) << 24
}

pub fn primary():u32 { return ink(1.0, 1.0) }
pub fn secondary():u32 { return ink(0.60, 0.60) }
pub fn tertiary():u32 { return ink(0.40, 0.42) }
pub fn label():u32 { return ink(0.85, 0.85) }
pub fn label2():u32 { return ink(0.55, 0.50) }
pub fn selection():u32 { return ink(0.10, 0.09) }
pub fn row_hover():u32 { return ink(0.05, 0.045) }
pub fn separator():u32 { return ink(0.10, 0.12) }
pub fn surface():u32 { return ink(0.10, 0.08) }
pub fn control_hover():u32 { return ink(0.16, 0.14) }
pub fn border():u32 { return ink(0.20, 0.18) }
pub fn menu_symbol():u32 { return ink(0.70, 0.70) }
pub fn menu_hover():u32 { return ink(0.10, 0.09) }
pub fn danger():u32 { return either(0xffff4245, 0xffff383c) }
pub fn blue():u32 { return either(0xff0091ff, 0xff0088ff) }
pub fn green():u32 { return either(0xff30d158, 0xff34c759) }
pub fn orange():u32 { return either(0xffff9230, 0xffff8d28) }
// The grid of emoji: a cell, the line around it, and the thin one inside that.
pub fn cell():u32 { return ink(0.045, 0.04) }
pub fn cell_hover():u32 { return ink(0.42, 0.34) }
pub fn cell_chosen():u32 { return ink(0.92, 0.72) }
pub fn cell_inside():u32 { return either(0xb8000000, 0xb8ffffff) }
// Behind a file's text.
pub fn paper():u32 { return either(0xff1e1e1e, 0xffffffff) }
pub fn stroke():u32 { return ink(0.10, 0.10) }
// The settings: a card of rows and a field on it, the system's accent and what it says less loudly.
pub fn card():u32 { return ink(0.028, 0.031) } // drawn by the system: a section of a grouped form
pub fn box():u32 { return ink(0.05, 0.04) }
pub fn accent():u32 { return tint }
pub fn label3():u32 { return ink(0.25, 0.26) }
pub fn pressed():u32 { return ink(0.24, 0.20) }
// A switch and what moves in it, drawn by the system.
pub fn track(bool on):u32 {
    if on { return accent() }
    return ink(0.10, 0.10)
}
pub fn knob(bool on):u32 {
    if !dark { return 0xffffffff }
    if on { return 0xffd9ebff }
    return 0xffe3e3e3
}
// Around the field that has the keyboard, and the chosen line of the sidebar.
pub fn focus():u32 { return ring }
// Behind the chosen line of a list: of one that has the keyboard, and of another.
pub fn chosen():u32 { return chosen_line }
pub fn resting():u32 { return resting_line }
// The settings' glass, for what is drawn beside it.
pub fn bubble():u32 { return either(0xff2a2a2c, 0xffffffff) } // drawn by the system: what its glass looks like there
// Behind the settings and their sidebar where there is no glass.
pub fn page():u32 { return mac.ground(either(0xff242427, 0xfffafafb)) }
pub fn aside():u32 { return mac.layer(either(0xff2c2c30, 0xfff0f0f2)) }
// The line around content such as pictures, between rows of facts.
pub fn divider():u32 { return ink(0.098, 0.098) }

// Of the guide: that of the first part of its mark, and the same on its way to the color of text, as SwiftUI mixes them.
pub fn brand():u32 { return 0xffff4a24 } // nacoo's own
pub fn emblem():u32 { return either(0xf0ff957c, 0xf08b240f) } // nacoo's own
pub fn dot():u32 { return ink(0.18, 0.18) }
// What is on a key that rests, or is pressed.
pub fn key(bool pressed):u32 {
    if pressed { return either(0xffffffff, 0xff1a1a1a) }
    return either(0xffe0e0e0, 0xff424242)
}
pub fn note():u32 { return ink(0.05, 0.04) }
pub fn note_edge():u32 { return ink(0.06, 0.06) }
// Its button: 0, 1 under the pointer, 2 pressed.
pub fn note_button(int how):u32 {
    if how == 0 { return ink(0.12, 0.07) }
    if how == 1 { return ink(0.16, 0.10) }
    return ink(0.20, 0.13)
}

fn either(u32 d, u32 a):u32 {
    if dark { return d }
    return a
}

pub fn color(u32 c):render.color_t {
    return render.color_hex(c & 0xffffff).alpha(((c >> 24) as f32) / 255.0)
}

// --- pictures --------------------------------------------------------------------------------------------------------------

// Call before a frame.
pub fn next_frame() {
    if bytes > KEPT {
        var back = 0
        for seen(frame - back * 2 - 1) < KEPT / 2 { back = back * 2 + 1 }
        keep(frame - back, 0)
    }
    frame += 1
}

// How many bytes the pictures used since frame `since` have.
fn seen(int since):int {
    var sum = 0
    var i = 0
    for i < slots.len() {
        if slots[i].used >= since && slots[i].pic.said != null { sum += room_of(slots[i].pic.said) } else if slots[i].used >= since && slots[i].pic.ok { sum += slots[i].pic.bitmap.rgba.len() }
        i += 1
    }
    return sum
}

pub fn drop_large() { keep(0, LARGE) }

// Every picture again, as the look changed.
fn forget() { keep(frame + 1, 0) }

// Lets go of the pictures that were not used since frame `since`, and of those of `most` bytes or more unless that is 0.
fn keep(int since, int most) {
    var n = 0
    var i = 0
    bytes = 0
    index.clear()
    for i < slots.len() {
        var size = 0
        if slots[i].pic.said != null { size = room_of(slots[i].pic.said) } else if slots[i].pic.ok { size = slots[i].pic.bitmap.rgba.len() }
        if slots[i].used >= since && (most == 0 || size < most) {
            slots[n] = slots[i]
            index.insert(slots[n].key, n)
            bytes += size
            n += 1
        } else if slots[i].pic.said != null { slots[i].pic.said.free() } else if slots[i].pic.ok { slots[i].pic.bitmap.rgba.deinit() }
        i += 1
    }
    str.cut<slot_t>(&slots, n)
}

fn mix(u64 h, u64 v):u64 {
    var x = (h ^ v) * (0x9e3779b97f4a7c15 as u64)
    return x ^ (x >> 31)
}

fn found(u64 key):int {
    var i = index.find(key)
    if i >= 0 { slots[i].used = frame }
    return i
}

fn add(u64 key, mac.img_t m):pic_t {
    var p = pic_of(m)
    index.insert(key, slots.len())
    slots.push(slot_t{key: key, used: frame, pic: p})
    return p
}

// The room for pixels of the system layer.
type given_t:allocatable = int

given_t given = 0

fn given_t.alloc(*self, int size):anyptr { return mac.room(size as u64) }
fn given_t.alloc_zeroed(*self, int size):anyptr { return mac.room(size as u64) }
fn given_t.dealloc(*self, anyptr p) { mac.room_free(p) }

// A bitmap of pixels the system layer gave, which are the bitmap's from here on.
fn bitmap_over(u32 w, u32 h, anyptr rgba):core.bitmap_t {
    var made = core.bitmap_from_rgba(0, 0, null, 0).bitmap
    var pixels = vec<u8>.alloc(&given, 0, 0)
    var v = &pixels as anyptr as ptr<vec_t>
    v.data = rgba
    v.length = (w as i64) * (h as i64) * 4
    v.capacity = v.length
    made.width = w
    made.height = h
    made.rgba = pixels
    return made
}

fn pic_of(mac.img_t m):pic_t {
    var p = pic_t{x: m.x, y: m.y, width: m.width, height: m.height}
    if m.rgba != null {
        p.ok = true
        p.bitmap = bitmap_over(m.w as u32, m.h as u32, m.rgba)
        p.w = (m.w as f32) / mac.scale
        p.h = (m.h as f32) / mac.scale
        bytes += (m.w as int) * (m.h as int) * 4
    }
    return p
}

// What a text the engine draws takes here, about.
fn room_of(ptr<mac.laid_t> d):int { return 256 + d.lines.len() }

fn add_said(u64 key, ptr<mac.laid_t> d, u32 color):pic_t {
    var p = pic_t{said: d, width: d.width, height: d.height}
    bytes += room_of(d)
    index.insert(key, slots.len())
    slots.push(slot_t{key: key, used: frame, pic: p})
    p.color = color
    return p
}

pub fn text_pic(string s, f32 size, int weight, int flags, f32 max, u32 color):pic_t {
    if s.len() == 0 { return pic_t{} }
    if mac.OWN && mac.ours(s, flags) {
        var own = mix(mix(mix(str.hash(s), (size * 16.0) as u64), ((weight << 10) | flags) as u64), (max * 2.0) as u64) ^ 12
        var at = found(own)
        if at < 0 { return add_said(own, mac.said(s, size, weight, flags, max), color) }
        var p = slots[at].pic
        p.color = color
        return p
    }
    var key = mix(mix(mix(str.hash(s), (size * 16.0) as u64), ((weight << 8) | flags) as u64), ((max * 2.0) as u64) << 32 | (color as u64))
    var i = found(key)
    if i >= 0 { return slots[i].pic }
    return add(key, mac.text(s, size, weight, flags, max, color))
}

// How wide text_pic is without `max`; measured once, as the system shapes the text for it each time.
pub fn width(string s, f32 size, int weight):f32 {
    if s.len() == 0 { return 0.0 }
    // The engine keeps what it measured.
    if mac.OWN && mac.ours(s, 0) { return mac.text_width(s, size, weight, 0) }
    var key = mix(mix(str.hash(s), (size * 16.0) as u64), weight as u64) ^ 9
    var i = found(key)
    if i >= 0 { return slots[i].pic.width }
    return add(key, mac.img_t{width: mac.text_width(s, size, weight, 0)}).width
}

// How wide `up` is in `up` + `name`, a line of 13 points that is cut in its middle past `max`. The ellipsis goes with what is before it.
pub fn first_width(string up, string name, f32 max):f32 {
    var whole = str.cat(up, name)
    if width(whole, 13.0, 400) <= max { return width(up, 13.0, 400) }
    var key = mix(mix(str.hash(whole), up.len() as u64), (max * 2.0) as u64) ^ 14
    var i = found(key)
    if i >= 0 { return slots[i].pic.width }
    var shown = mac.shortened_text(whole, 13.0, 400, mac.MIDDLE, max)
    var end = 0
    for end < up.len() && shown[end] == up[end] {
        end += 1
    }
    // The ellipsis may begin with a byte of what it stands for.
    for end > 0 && ((shown[end] as int) & 0xc0) == 0x80 {
        end -= 1
    }
    if end < up.len() {
        end += mac.dots_after(str.sub(shown, 0, end)).len()
        // What follows may begin before the name does.
        if shown.len() - name.len() > end { end = shown.len() - name.len() }
    }
    return add(key, mac.img_t{width: mac.text_width(str.sub(shown, 0, end), 13.0, 400, 0)}).width
}

pub fn para_pic(string s, f32 size, int weight, int flags, f32 width, int lines, f32 leading, u32 color):pic_t {
    if s.len() == 0 { return pic_t{} }
    if mac.OWN && mac.ours(s, flags) {
        var own = mix(mix(mix(str.hash(s), (size * 16.0 + leading * 65536.0) as u64), ((weight << 10) | flags) as u64), ((width * 2.0) as u64) << 16 | (lines as u64)) ^ 13
        var at = found(own)
        if at < 0 { return add_said(own, mac.said_lines(s, size, weight, flags, width, lines, leading), color) }
        var p = slots[at].pic
        p.color = color
        return p
    }
    var key = mix(mix(mix(str.hash(s), (size * 16.0 + leading * 65536.0) as u64), ((weight << 8) | flags) as u64), ((width * 2.0) as u64) << 40 | (lines as u64) << 32 | (color as u64)) ^ 1
    var i = found(key)
    if i >= 0 { return slots[i].pic }
    return add(key, mac.paragraph(s, size, weight, flags, width, lines, leading, color))
}

pub fn symbol_pic(string name, f32 size, int weight, int flags, f32 fit, u32 color):pic_t {
    var key = mix(mix(mix(str.hash(name), (size * 16.0) as u64), ((weight << 8) | flags) as u64 << 32 | ((fit * 4.0) as u64)), color as u64) ^ 2
    var i = found(key)
    if i >= 0 { return slots[i].pic }
    return add(key, mac.symbol(name, size, weight, flags, fit, color))
}

// The same turned around its middle, by `angle` clockwise. It is made anew for each angle on the way.
pub fn turned_pic(string name, f32 size, int weight, u32 color, f32 angle):pic_t {
    if angle == 0.0 { return symbol_pic(name, size, weight, 0, 0.0, color) }
    var key = mix(mix(mix(str.hash(name), (size * 16.0) as u64), weight as u64), ((angle * 4096.0) as u64) << 32 | (color as u64)) ^ 11
    var i = found(key)
    if i >= 0 { return slots[i].pic }
    var m = mac.symbol(name, size, weight, 0, 0.0, color)
    if m.rgba == null { return add(key, m) }
    var w = m.w as int
    var h = m.h as int
    // Room for it at any angle.
    var n = w
    if h > n { n = h }
    n = n * 3 / 2 * 2
    // The middle of what the symbol takes up, in pixels, at a whole or a half one: there half a turn leaves every pixel sharp.
    var x = ((m.width - 2.0 * m.x) * mac.scale + 1000.5) as int as f32 / 2.0 - 500.0
    var y = ((m.height - 2.0 * m.y) * mac.scale + 1000.5) as int as f32 / 2.0 - 500.0 + 0.5 // drawn by the system: half a pixel below the middle
    var left = libc.floorf(x) - (n / 2) as f32
    var top = libc.floorf(y) - (n / 2) as f32
    var a = cos(angle as f64) as f32
    var b = sin(angle as f64) as f32
    var out = mac.room((n * n * 4) as u64)
    i = 0
    for i < n * n {
        var u = left + (i % n) as f32 + 0.5 - x
        var v = top + (i / n) as f32 + 0.5 - y
        var p = out as int + i * 4
        *(p as anyptr as ptr<u32>) = (color >> 16) & 0xff | color & 0xff00 | (color & 0xff) << 16
        *((p + 3) as anyptr as ptr<u8>) = cover(m, x + u * a + v * b - 0.5, y + v * a - u * b - 0.5)
        i += 1
    }
    mac.room_free(m.rgba)
    return add(key, mac.img_t{rgba: out, w: n as i32, h: n as i32, x: m.x + left / mac.scale, y: m.y + top / mac.scale, width: m.width, height: m.height})
}

// How much is covered between the pixels of `m`.
fn cover(mac.img_t m, f32 x, f32 y):u8 {
    f32 sum = 0.0
    var i = 0
    for i < 4 {
        var px = libc.floorf(x) + (i % 2) as f32
        var py = libc.floorf(y) + (i / 2) as f32
        if px >= 0.0 && py >= 0.0 && px < m.w as f32 && py < m.h as f32 {
            sum += (1.0 - libc.fabsf(x - px)) * (1.0 - libc.fabsf(y - py)) * (byte(m.rgba as int + (py as int * m.w as int + px as int) * 4 + 3) as f32)
        }
        i += 1
    }
    return (sum + 0.5) as u8
}

pub fn tile_pic(string name, int tint, f32 side, f32 extent):pic_t {
    var key = mix(mix(str.hash(name), tint as u64), ((side * 4.0) as u64) << 32 | ((extent * 1024.0) as u64)) ^ 3
    var i = found(key)
    if i >= 0 { return slots[i].pic }
    return add(key, mac.tile(name, tint_top(tint), tint_bottom(tint), side, extent))
}

pub fn icon_pic(string path, f32 side):pic_t {
    var key = mix(str.hash(path), (side * 4.0) as u64) ^ 4
    var i = found(key)
    if i >= 0 { return slots[i].pic }
    return add(key, mac.icon(path, side))
}

// A file's icon at the size at which what is painted of it is as large as an app's.
pub fn fitted_pic(string path, f32 side):pic_t {
    var key = mix(str.hash(path), (side * 4.0) as u64) ^ 8
    var i = found(key)
    if i >= 0 { return slots[i].pic }
    return add(key, mac.file_icon(path, side))
}

// The picture in a file, fitted in w × h.
pub fn file_pic(string path, f32 w, f32 h):pic_t {
    var key = mix(str.hash(path), ((w * 2.0) as u64) << 32 | ((h * 2.0) as u64)) ^ 5
    var i = found(key)
    if i >= 0 { return slots[i].pic }
    return add(key, mac.picture(path, w, h))
}

// The same without its colors.
pub fn gray_pic(string path, f32 w, f32 h):pic_t {
    var key = mix(str.hash(path), ((w * 2.0) as u64) << 32 | ((h * 2.0) as u64)) ^ 10
    var i = found(key)
    if i >= 0 { return slots[i].pic }
    var m = mac.picture(path, w, h)
    i = 0
    for i < (m.w as int) * (m.h as int) && m.rgba != null {
        var p = m.rgba as int + i * 4
        var v = (0.213 * (byte(p) as f32) + 0.715 * (byte(p + 1) as f32) + 0.072 * (byte(p + 2) as f32)) as u8
        *(p as anyptr as ptr<u8>) = v
        *((p + 1) as anyptr as ptr<u8>) = v
        *((p + 2) as anyptr as ptr<u8>) = v
        i += 1
    }
    return add(key, m)
}

fn byte(int at):u8 { return *(at as anyptr as ptr<u8>) }

// A picture of a file that is made away from the frame: of which file, and which picture it is to be.
type asked_t = struct {
    u64 path
    u64 key
    f32 w
    f32 h
    bool own
}

vec<asked_t> asked = []

// The first picture asked for of that file, -1 when there is none.
fn awaited(u64 path):int {
    var i = 0
    for i < asked.len() {
        if asked[i].path == path { return i }
        i += 1
    }
    return -1
}

// Quick Look's picture of a file, or the one that a file of `own` is, made meanwhile: until it is there the picture is not ok.
pub fn thumb_pic(string path, f32 w, f32 h, bool own):pic_t {
    var of = str.hash(path)
    var key = mix(of, ((w * 2.0) as u64) << 32 | ((h * 2.0) as u64)) ^ 6
    var i = found(key)
    if i >= 0 { return slots[i].pic }
    // The system layer knows them by their paths only, so one of each file is made at a time.
    if awaited(of) < 0 { mac.thumb(path, w, h, own) }
    asked.push(asked_t{path: of, key: key, w: w, h: h, own: own})
    return add(key, mac.img_t{})
}

// Takes over the picture of the file, which is there now unless it has none. One nobody waits for any more goes at once.
pub fn ready(string path, bool has) {
    var of = str.hash(path)
    if !has && !is_bare(path) { bare.push(of) }
    var at = awaited(of)
    if at < 0 { return }
    var key = asked[at].key
    str.remove<asked_t>(&asked, at)
    var got = mac.thumb_take(path)
    var i = index.find(key)
    if got[0] {
        if i >= 0 && !slots[i].pic.ok { slots[i].pic = pic_of(got[1]) } else { mac.room_free(got[1].rgba) }
    }
    at = awaited(of)
    if at >= 0 { mac.thumb(path, asked[at].w, asked[at].h, asked[at].own) }
}

// The files Quick Look has no picture of.
vec<u64> bare = []

pub fn is_bare(string path):bool {
    var h = str.hash(path)
    var i = 0
    for i < bare.len() {
        if bare[i] == h { return true }
        i += 1
    }
    return false
}

#linkid erf
fn erf(f64 v):f64

#linkid cos
fn cos(f64 v):f64

#linkid sin
fn sin(f64 v):f64

// How much each of `n` pixels, `step` apart around `mid`, takes of each of the `from` pixels of a line: n rows of `from`. It is
// what lies over that pixel of the bell, not how high the bell is there: so all of them are 1 also where it is narrower than a pixel.
fn weights(int from, int n, f32 step, f32 mid, f32 sigma):vec<f32> {
    var out = vec<f32>.alloc(&ac.heap, 0.0, 0)
    var i = 0
    for i < n {
        var at = mid + (i as f32 + 0.5 - n as f32 / 2.0) * step
        var before = erf((0.0 - at) as f64 / (sigma as f64 * 1.41421))
        var k = 0
        for k < from {
            k += 1
            var after = erf((k as f32 - at) as f64 / (sigma as f64 * 1.41421))
            out.push(((after - before) / 2.0) as f32)
            before = after
        }
        i += 1
    }
    return out
}

// A picture of n × n pixels, each `step` of those of `m`, of what is around (x, y) of its middle: blurred and `rich` times as rich
// in color. And the mean of it.
pub fn blurred(pic_t m, int n, f32 step, f32 sigma, f32 x, f32 y, f32 rich):(pic_t, u32) {
    // What is blurred far is taken in blocks of 2 × 2 to 4 × 4 pixels, which blur it a little themselves: as they are made, and as
    // `weights` goes over them.
    var b = (sigma / 3.5) as int
    if b < 1 { b = 1 } else if b > 4 { b = 4 }
    var one = b as f32
    var wide = m.bitmap.width as int
    var w = (wide + b - 1) / b
    var h = (m.bitmap.height as int + b - 1) / b
    var rest = libc.sqrtf(sigma * sigma - (one * one - 1.0) / 6.0) / one
    var across = weights(w, n, step / one, ((m.width / 2.0 - m.x) * mac.scale + x) / one, rest)
    var down = weights(h, n, step / one, ((m.height / 2.0 - m.y) * mac.scale + y) / one, rest)
    // 4 numbers a block: the colors times how much covers it, and that.
    var blocks = vec<f32>.alloc(&ac.heap, 0.0, h * w * 4)
    var from = (&m.bitmap.rgba as anyptr as ptr<vec_t>).data as int
    var i = 0
    for i < (m.bitmap.height as int) * wide {
        var p = from + i * 4
        var a = (*((p + 3) as anyptr as ptr<u8>) as f32) / (255.0 * one * one)
        if a > 0.0 {
            var to = (i / wide / b * w + i % wide / b) * 4
            blocks[to] += a * (*(p as anyptr as ptr<u8>) as f32)
            blocks[to + 1] += a * (*((p + 1) as anyptr as ptr<u8>) as f32)
            blocks[to + 2] += a * (*((p + 2) as anyptr as ptr<u8>) as f32)
            blocks[to + 3] += a
        }
        i += 1
    }
    // Along the lines first.
    var lines = vec<f32>.alloc(&ac.heap, 0.0, h * n * 4)
    i = 0
    for i < h * w {
        var k = 0
        for blocks[i * 4 + 3] > 0.0 && k < n {
            var by = across[k * w + i % w]
            var to = (i / w * n + k) * 4
            lines[to] += by * blocks[i * 4]
            lines[to + 1] += by * blocks[i * 4 + 1]
            lines[to + 2] += by * blocks[i * 4 + 2]
            lines[to + 3] += by * blocks[i * 4 + 3]
            k += 1
        }
        i += 1
    }
    blocks.deinit()
    var out = vec<u8>.alloc(&ac.heap, 0, n * n * 4)
    [f32; 4] mean = [0.0, 0.0, 0.0, 0.0]
    i = 0
    for i < n * n {
        [f32; 4] c = [0.0, 0.0, 0.0, 0.0]
        var y = 0
        for y < h {
            var by = down[i / n * h + y]
            var k = 0
            for k < 4 {
                c[k] += by * lines[(y * n + i % n) * 4 + k]
                k += 1
            }
            y += 1
        }
        var gray = 0.213 * c[0] + 0.715 * c[1] + 0.072 * c[2]
        var k = 0
        for k < 3 && c[3] > 0.0 {
            c[k] = (rich * c[k] - (rich - 1.0) * gray) / c[3]
            if c[k] < 0.0 { c[k] = 0.0 } else if c[k] > 255.0 { c[k] = 255.0 }
            out[i * 4 + k] = (c[k] + 0.5) as u8
            mean[k] += c[k] * c[3]
            k += 1
        }
        mean[3] += c[3]
        out[i * 4 + 3] = (c[3] * 255.0 + 0.5) as u8
        i += 1
    }
    var made = core.bitmap_from_rgba(n as u32, n as u32, &out[0] as anyptr, n * n * 4)
    var tint = ((mean[3] * 255.0 / (n * n) as f32) as int) << 24 | ((mean[0] / mean[3]) as int) << 16 | ((mean[1] / mean[3]) as int) << 8 | ((mean[2] / mean[3]) as int)
    across.deinit()
    down.deinit()
    lines.deinit()
    out.deinit()
    var side = n as f32 / mac.scale
    return (pic_t{ok: made.ok, bitmap: made.bitmap, w: side, h: side, width: side, height: side}, tint as u32)
}

// What lies on lines of `w` pixels, each spread over those around it by `parts`; the lines come out as columns.
fn spread(vec<f32> from, int w, vec<f32> parts):vec<f32> {
    var h = from.len() / w
    var to = vec<f32>.alloc(&ac.heap, 0.0, (w + parts.len() - 1) * h)
    var y = 0
    for y < h {
        var x = 0
        for x < w {
            var cover = from[y * w + x]
            var i = 0
            for cover > 0.0 && i < parts.len() {
                to[(x + i) * h + y] += cover * parts[i]
                i += 1
            }
            x += 1
        }
        y += 1
    }
    return to
}

// A picture all in the color `c` with only what covers it blurred, `sigma` in pixels.
pub fn soft(pic_t m, f32 sigma, u32 c):pic_t {
    var reach = (sigma * 2.5) as int + 1
    var parts = vec<f32>.alloc(&ac.heap, 0.0, 2 * reach + 1)
    f32 whole = 0.0
    var i = 0
    for i < parts.len() {
        var off = (i - reach) as f32 / sigma
        parts[i] = libc.expf(-0.5 * off * off)
        whole += parts[i]
        i += 1
    }
    var w = m.bitmap.width as int
    var covers = vec<f32>.alloc(&ac.heap, 0.0, m.bitmap.rgba.len() / 4)
    i = 0
    for i < covers.len() {
        covers[i] = m.bitmap.rgba[i * 4 + 3] as f32 / (whole * whole)
        i += 1
    }
    var across = spread(covers, w, parts)
    var all = spread(across, covers.len() / w, parts)
    var out = vec<u8>.alloc(&ac.heap, 0, all.len() * 4)
    i = 0
    for i < all.len() {
        out[i * 4] = (c >> 16) as u8
        out[i * 4 + 1] = (c >> 8) as u8
        out[i * 4 + 2] = c as u8
        out[i * 4 + 3] = (all[i] + 0.5) as u8
        i += 1
    }
    w += 2 * reach
    var h = all.len() / w
    var made = core.bitmap_from_rgba(w as u32, h as u32, &out[0] as anyptr, out.len())
    parts.deinit()
    covers.deinit()
    across.deinit()
    all.deinit()
    out.deinit()
    var room = reach as f32 / mac.scale
    return pic_t{ok: made.ok, bitmap: made.bitmap, x: m.x - room, y: m.y - room, w: w as f32 / mac.scale, h: h as f32 / mac.scale, width: m.width, height: m.height}
}

pub const GRAY = 0
pub const GRAPHITE = 1
pub const BLUE = 2
pub const CYAN = 3
pub const MINT = 4
pub const GREEN = 5
pub const YELLOW = 6
pub const ORANGE = 7
pub const RED = 8
pub const PINK = 9
pub const PURPLE = 10
pub const INDIGO = 11
pub const BROWN = 12

fn tint_top(int t):u32 {
    if t == GRAY { return 0xffa9a9af }
    if t == GRAPHITE { return 0xff55555b }
    if t == BLUE { return 0xff4aa3ff }
    if t == CYAN { return 0xff5cc8f7 }
    if t == MINT { return 0xff56d6c4 }
    if t == GREEN { return 0xff5fdd70 }
    if t == YELLOW { return 0xffffd43b }
    if t == ORANGE { return 0xffffad42 }
    if t == RED { return 0xffff6a60 }
    if t == PINK { return 0xffff6b87 }
    if t == PURPLE { return 0xffc96bf7 }
    if t == INDIGO { return 0xff8583ff }
    return 0xffc2a07a
}

fn tint_bottom(int t):u32 {
    if t == GRAY { return 0xff77777d }
    if t == GRAPHITE { return 0xff1f1f22 }
    if t == BLUE { return 0xff0b6bf5 }
    if t == CYAN { return 0xff1b9be0 }
    if t == MINT { return 0xff12b2a0 }
    if t == GREEN { return 0xff2dbb49 }
    if t == YELLOW { return 0xfff5ab00 }
    if t == ORANGE { return 0xffff8600 }
    if t == RED { return 0xffee3b31 }
    if t == PINK { return 0xfff52e57 }
    if t == PURPLE { return 0xffa235db }
    if t == INDIGO { return 0xff5451e0 }
    return 0xff96744f
}

// --- putting ---------------------------------------------------------------------------------------------------------------

// Text of the engine's: its first baseline goes `said.base` below y.
fn say(ptr<core.ui_core_t> ui, pic_t p, f32 x, f32 y) {
    var d = p.said
    var m = mac.engine.metrics(d.font)
    // The box of a line is as high as it is wide open: any height does, as the place is worked out from it.
    var tall = d.height
    if d.count > 1 { tall = d.step }
    var top = y + d.base - core.paint_baseline_in(m, tall)
    if d.count == 1 && d.middle == 0.0 {
        var t = ui.text(d.lines)
        t.spec.font = d.font
        t.spec.color = color(p.color)
        t.no_wrap().line_height(tall).absolute().left(x).top(top).show()
        return
    }
    paint(ui, x, y, libc.fmaxf(d.middle, d.width) + 1.0, d.height, fn(ptr<core.painter_t> c) {
        var from = 0
        var i = 0
        // The painter's line is as high as its font.
        var above = d.base - core.paint_baseline_in(m, m.ascent + m.descent)
        for i < d.count {
            var end = str.find(d.lines, '\n', from)
            if end < 0 { end = d.lines.len() }
            var line = str.sub(d.lines, from, end)
            f32 left = 0.0
            if d.middle > 0.0 { left = libc.roundf((d.middle - mac.engine.measure(d.font, line)) / 2.0 * mac.scale) / mac.scale }
            c.text(d.font, left, above + d.step * i as f32, line, color(p.color))
            from = end + 1
            i += 1
        }
    })
}

pub fn put(ptr<core.ui_core_t> ui, pic_t p, f32 x, f32 y) {
    if mac.OWN && p.said != null {
        if mac.scale != 2.0 { say(ui, p, half(x), half(y)) } else { say(ui, p, x, y) }
        return
    }
    if !p.ok { return }
    var left = x + p.x
    var top = y + p.y
    // The places are meant for two pixels to a point. With another number they are moved to whole ones, or all would be blurred.
    if mac.scale != 2.0 {
        left = half(left)
        top = half(top)
    }
    ui.image(p.bitmap).size(core.sizing_fixed(p.w), core.sizing_fixed(p.h)).absolute().left(left).top(top).show()
}

// A text's line starts at x, or ends there for a negative `max`... see right.
pub fn text(ptr<core.ui_core_t> ui, f32 x, f32 y, string s, f32 size, int weight, u32 color):f32 {
    var p = text_pic(s, size, weight, 0, 0.0, color)
    put(ui, p, x, y)
    return p.width
}

pub fn cut(ptr<core.ui_core_t> ui, f32 x, f32 y, f32 max, string s, f32 size, int weight, u32 color):f32 {
    var p = text_pic(s, size, weight, 0, max, color)
    put(ui, p, x, y)
    return p.width
}

// The picture filling a box with round corners, cut where it is longer, or fitted in it.
pub fn fill(ptr<core.ui_core_t> ui, pic_t p, f32 x, f32 y, f32 w, f32 h, f32 radius) { fill_faint(ui, p, x, y, w, h, radius, 1.0) }

pub fn fill_faint(ptr<core.ui_core_t> ui, pic_t p, f32 x, f32 y, f32 w, f32 h, f32 radius, f32 much) {
    if !p.ok { return }
    var by = w / p.w
    if h / p.h > by { by = h / p.h }
    var pw = p.w * by
    var ph = p.h * by
    ui.stack().absolute().left(x).top(y).w_px(w).h_px(h).rounded(radius).overflow_hidden().opacity(much).children(fn(ptr<core.ui_core_t> ui) {
        ui.image(p.bitmap).size(core.sizing_fixed(pw), core.sizing_fixed(ph)).absolute().left((w - pw) / 2.0).top((h - ph) / 2.0).show()
    })
}

// As put does it, with `much` of it there.
pub fn faint(ptr<core.ui_core_t> ui, pic_t p, f32 x, f32 y, f32 much) { fill_faint(ui, p, x + p.x, y + p.y, p.w, p.h, 0.0, much) }

// Ends at x; gives where it starts.
pub fn right(ptr<core.ui_core_t> ui, f32 x, f32 y, string s, f32 size, int weight, u32 color):f32 {
    var p = text_pic(s, size, weight, 0, 0.0, color)
    put(ui, p, x - p.width, y)
    return x - p.width
}

pub fn center(ptr<core.ui_core_t> ui, f32 x, f32 y, string s, f32 size, int weight, u32 color) {
    var p = text_pic(s, size, weight, 0, 0.0, color)
    put(ui, p, half(x - p.width / 2.0), y)
}

// The nearest place of a whole pixel.
pub fn half(f32 v):f32 { return ((v * mac.scale + (500.0 * mac.scale + 0.5)) as int) as f32 / mac.scale - 500.0 }

// With its middle at (x, y).
pub fn scaled(ptr<core.ui_core_t> ui, pic_t p, f32 x, f32 y, f32 by, f32 much) {
    fill_faint(ui, p, x + (p.x - p.width / 2.0) * by, y + (p.y - p.height / 2.0) * by, p.w * by, p.h * by, 0.0, much)
}

pub fn middle(ptr<core.ui_core_t> ui, f32 x, f32 y, f32 w, f32 h, pic_t p) { put(ui, p, half(x + (w - p.width) / 2.0), half(y + (h - p.height) / 2.0)) }

// A symbol centered in a box.
pub fn symbol(ptr<core.ui_core_t> ui, f32 x, f32 y, f32 w, f32 h, string name, f32 size, int weight, u32 color) {
    middle(ui, x, y, w, h, symbol_pic(name, size, weight, 0, 0.0, color))
}

// The same with its parts in several tones, as the system has symbols of one color.
pub fn layers(ptr<core.ui_core_t> ui, f32 x, f32 y, f32 w, f32 h, string name, f32 size, int weight, u32 color) {
    middle(ui, x, y, w, h, symbol_pic(name, size, weight, mac.LAYERS, 0.0, color))
}

// A symbol on a plain tile, as large as an app's icon in a row.
pub fn plate(ptr<core.ui_core_t> ui, f32 x, f32 y, string name) {
    round(ui, x + 2.5, y + 2.5, 21.0, 21.0, 5.4, ink(0.09, 0.09))
    // The model draws it for the larger icon and scales that down.
    var p = symbol_pic(name, 21.0, 500, 0, 0.0, ink(0.85, 0.85))
    if !p.ok { return }
    const BY = 26.0 / 48.0
    ui.image(p.bitmap).size(core.sizing_fixed(p.w * BY), core.sizing_fixed(p.h * BY)).absolute().left(x + 13.0 + (p.x - p.width / 2.0) * BY).top(y + 13.0 + (p.y - p.height / 2.0) * BY).show()
}

pub fn round(ptr<core.ui_core_t> ui, f32 x, f32 y, f32 w, f32 h, f32 radius, u32 c) {
    if (c >> 24) == 0 { return }
    // A line of half a point is never thinner than a pixel.
    if mac.scale < 2.0 && h * mac.scale < 1.0 { spot(ui, x, half(y), w, 1.0 / mac.scale, radius, c) } else { spot(ui, x, y, w, h, radius, c) }
}

// The same for what comes and goes: it is there also while it is clear. The engine draws again where the n-th part of a frame is
// another than the n-th of the frame before, so one that is missing would have all after it drawn again.
pub fn spot(ptr<core.ui_core_t> ui, f32 x, f32 y, f32 w, f32 h, f32 radius, u32 c) {
    ui.stack().absolute().left(x).top(y).w_px(w).h_px(h).rounded(radius).bg(color(c)).show()
}

// Draws in a box, from its top left and cut at its edges.
pub fn within(ptr<core.ui_core_t> ui, f32 x, f32 y, f32 w, f32 h, fn(ptr<core.ui_core_t>):void draw) {
    ui.stack().absolute().left(x).top(y).w_px(w).h_px(h).overflow_hidden().children(draw)
}

// What `draw` paints in a box of its own, which the pointer passes.
pub fn paint(ptr<core.ui_core_t> ui, f32 x, f32 y, f32 w, f32 h, fn(ptr<core.painter_t>):void draw) {
    ui.stack().absolute().left(x).top(y).w_px(w).h_px(h).children(fn(ptr<core.ui_core_t> ui) {
        ui.canvas(core.sizing_fixed(w), core.sizing_fixed(h)).pointer_events_none().paint(draw)
    })
}

// `a` of black in light and of white in dark.
pub fn shade(f32 a):u32 { return ink(a, a) }

pub fn fade(u32 c, f32 by):u32 {
    var a = ((c >> 24) as f32) * by
    return ((a as int) as u32) << 24 | (c & 0xffffff)
}

// Under black that covers `by` of it.
pub fn darker(u32 c, f32 by):u32 {
    var out = c & 0xff000000
    var i = 0 as u32
    for i < 24 {
        var v = ((c >> i & 255) as f32) * (1.0 - by) + 0.5
        out = out | ((v as int) as u32) << i
        i += 8
    }
    return out
}

// Between two that differ only in how much they cover.
pub fn between(u32 a, u32 b, f32 t):u32 {
    var from = (a >> 24) as f32
    return (((from + ((b >> 24) as f32 - from) * t + 0.5) as int) as u32) << 24 | (b & 0xffffff)
}

// Between any two.
pub fn toward(u32 a, u32 b, f32 t):u32 {
    var out = 0 as u32
    var i = 0 as u32
    for i < 32 {
        var from = (a >> i & 255) as f32
        out = out | (((from + ((b >> i & 255) as f32 - from) * t + 0.5) as int) as u32) << i
        i += 8
    }
    return out
}

// Behind selected text.
pub fn picked():u32 { return marked }
