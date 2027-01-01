// pal.x: what the palette's screens share: which one is up, the query, the selected row, the pointer, the parts drawn alike
import allocator as ac
import cpui.src.core
import cpui.src.render
import libc
import nacoo.src.ink
import nacoo.src.mac
import nacoo.src.motion
import nacoo.src.str
import nacoo.src.words

pub const W = 750.0
pub const H = 475.0
pub const COMPACT = 56.0
// Between the header and the bottom bar.
pub const TOP = 46.0
pub const BOTTOM = 423.0

pub const LAUNCHER = 0
pub const CLIPS = 1
pub const EMOJI = 2
pub const FILES = 3
pub const SUMS = 4

// What a row can be asked to do, from its menu or by keys.
pub const RUN = 1
pub const SECOND = 2
pub const THIRD = 3
pub const KEEP = 4
pub const FAVORITE = 5
pub const UP = 6
pub const DOWN = 7
pub const COPY_ONE = 8
pub const RESET = 9
pub const HIDE = 10
pub const RESTART = 11
pub const QUIT = 12
pub const FORCE = 13
pub const EDIT = 14
pub const PIN = 15
pub const COPY_TEXT = 16
pub const SHOW = 17
pub const LOOK = 18
pub const OPEN = 19
pub const COPY_PATH = 20
pub const DELETE = 21
pub const DELETE_ALL = 22
pub const COPY_NAME = 23
pub const PASTE_FILE = 24
pub const SHARE = 25
pub const BIGGER = 26
pub const SMALLER = 27
pub const ACTUAL = 28
pub const CONFIGURE = 29
pub const COPY_SUM = 30
pub const SLOT = 100 // and which favorite

pub int mode = LAUNCHER
pub int selection = 0
pub int filter = 0
// Opened out of the compact bar.
pub bool expanded = false
// 0 stay, 1 to the top, 2 so far that the selected row shows
pub int follow = 1
// The window should go: 1 back to the app before, 2 to where the action leads.
pub int leave = 0
pub f64 now = 0.0
// Another frame is due.
pub bool again = false

// Seconds since 1970; `now` only counts.
pub fn clock():f64 { return libc.time(null) as f64 }

// --- the pointer ------------------------------------------------------------------------------------------------------------

pub f32 px = -1000.0
pub f32 py = -1000.0
pub bool pressed = false
pub bool released = false
pub bool down = false
pub bool right = false
pub int clicks = 0
// It has moved since the window came or a key was pressed: rows that come under a resting pointer do not light up.
pub bool moved = false
f32 rest_x = -1000.0
f32 rest_y = -1000.0
int armed = 0
// Where the button went down.
f32 from_x = 0.0
f32 from_y = 0.0
// While a menu is open the rest does not feel the pointer.
pub bool blocked = false
// It is over the bottom bar's buttons, which lie over the list.
pub bool covered = false

pub fn over(f32 x, f32 y, f32 w, f32 h):bool {
    return !blocked && px >= x && px < x + w && py >= y && py < y + h
}

// The same for the rows of a list, which pass under the header and the bottom bar.
pub fn over_row(f32 x, f32 y, f32 w, f32 h):bool { return !covered && py >= TOP && over(x, y, w, h) }

// Whether the part `id` in this box was clicked: pressed and released over it.
pub fn tapped(int id, f32 x, f32 y, f32 w, f32 h):bool {
    var on = over(x, y, w, h)
    if pressed && on { armed = id }
    if !released || armed != id { return false }
    armed = 0
    if !on { return false }
    again = true
    return true
}

pub fn tapped_row(int id, f32 x, f32 y, f32 w, f32 h):bool { return !covered && (py >= TOP || released) && tapped(id, x, y, w, h) }

// Whether the part `id` is being dragged away; `on`: the pointer is over it.
pub fn pulled(int id, bool on):bool {
    if pressed && on {
        armed = id
        from_x = px
        from_y = py
    }
    if !down || armed != id || (px - from_x) * (px - from_x) + (py - from_y) * (py - from_y) <= 16.0 { return false }
    armed = 0
    return true
}

pub fn holds(int id):bool { return down && armed == id }

// No part has taken the press of this frame.
pub fn idle():bool { return armed == 0 }

pub fn rest() {
    moved = false
    rest_x = px
    rest_y = py
}

f64 clicked = 0.0
f32 click_x = 0.0
f32 click_y = 0.0

// Takes what the frame's input says of the pointer.
pub fn point(ptr<core.input_frame_t> in_) {
    pressed = in_.pressed
    released = in_.released
    down = in_.down
    right = in_.secondary
    if in_.has_pointer { at(in_.pointer_x, in_.pointer_y) } else { at(-1000.0, -1000.0) }
    if !pressed { return }
    var near = px - click_x < 4.0 && click_x - px < 4.0 && py - click_y < 4.0 && click_y - py < 4.0
    if near && now - clicked < 0.4 { clicks += 1 } else { clicks = 1 }
    clicked = now
    click_x = px
    click_y = py
}

// After a frame: a press that ended is over.
pub fn next_frame() {
    if released { armed = 0 }
}

// Takes where the pointer is now.
pub fn at(f32 x, f32 y) {
    // Where it is first seen is where it rests.
    if px < -900.0 {
        rest_x = x
        rest_y = y
    }
    px = x
    py = y
    if (x - rest_x) * (x - rest_x) + (y - rest_y) * (y - rest_y) > 9.0 { moved = true }
}

// --- a line of text to type in ----------------------------------------------------------------------------------------------

// Fields the model has from different places, with different texts and carets: the palette's own, a menu's, and the system's in a
// form and in a sidebar.
pub const SEARCH = 0
pub const IN_MENU = 1
pub const IN_FORM = 2
pub const IN_SIDEBAR = 3

pub type field_t = struct {
    string text
    int caret
    int anchor
    // While an input method composes: what, and where its own caret is.
    string part
    int part_at
    f64 touched
    f32 scroll
    int kind
    vec<string> undo
    // Where its caret is in the picture it is drawn into, as it was last shown; no width: it has none.
    render.rect_t bar
}

// A window that is not shown yet and has no color of its own, with the fonts of `early` if they are loaded already. Apart from
// its caller, whose frame, there as long as the program runs, would else hold the parts it is made of.
#inline never
pub fn window(core.app_runner_app_t app, f32 w, f32 h, bool framed, ptr<core.fonts_early_t> early):ptr<core.app_runner_native_t> {
    var options = core.options_new('Nacoo')
    // The panel shows no title, and for one AppKit would load all that it has for fonts: mac.panel names it.
    if !framed && mac.GLASS { options.title = '' }
    options.width = w
    options.height = h
    options.decorations = framed
    // A compositor that tiles leaves a window with a fixed size as it is.
    options.resizable = framed && mac.GLASS
    options.transparent = true
    options.visible = false
    var clear = render.color_hex(0xffffff).alpha(0.0)
    options.theme_light.background = clear
    options.theme_light.ring = clear
    options.theme_dark = options.theme_light
    if mac.OWN && early == null { options.fonts = mac.font_set() }
    options.early = early
    var nat = core.app_runner_native_new_options(app, options, false)
    if mac.OWN { mac.engine = &nat.font_system }
    return nat
}

pub field_t query = field_t{}

pub fn field(int kind):field_t { return field_t{kind: kind, text: '', part: '', undo: vec<string>.alloc(&ac.heap, '', 0)} }

pub fn start() {
    query = field(SEARCH)
    menu_query = field(IN_MENU)
}

pub field_t menu_query = field_t{}

pub fn field_t.write(*self, string s) {
    str.assign(&self.text, s)
    self.caret = self.text.len()
    self.anchor = self.caret
    self.scroll = 0.0
    self.touched = now
}

pub fn field_t.select_all(*self) {
    self.anchor = 0
    self.caret = self.text.len()
}

fn field_t.from(*self):int {
    if self.anchor < self.caret { return self.anchor }
    return self.caret
}

fn field_t.to(*self):int {
    if self.anchor > self.caret { return self.anchor }
    return self.caret
}

fn field_t.keep(*self) {
    if self.undo.len() > 0 && self.undo[self.undo.len() - 1] == self.text { return }
    self.undo.push(str.keep(self.text))
    if self.undo.len() > 50 {
        str.drop(&self.undo[0])
        str.remove<string>(&self.undo, 0)
    }
}

// Puts `s` where the caret is, in place of what is selected.
pub fn field_t.put(*self, string s) {
    self.keep()
    var a = self.from()
    var b = self.to()
    var o = str.buf()
    o.add(str.sub(self.text, 0, a))
    o.add(s)
    o.add(str.sub(self.text, b, self.text.len()))
    str.assign(&self.text, o.done())
    self.caret = a + s.len()
    self.anchor = self.caret
    self.touched = now
}

fn back(string s, int at):int {
    var i = at - 1
    for i > 0 && ((s[i] as int) & 0xc0) == 0x80 {
        i -= 1
    }
    if i < 0 { return 0 }
    // A mark or a joined emoji goes with what is before it.
    var c = str.rune(s, i)[0]
    if i > 0 && ((c >= 0x300 && c < 0x370) || c == 0x200d || c == 0xfe0f || (c >= 0x1f3fb && c <= 0x1f3ff)) { return back(s, i) }
    if i > 2 && str.rune(s, i - 3)[0] == 0x200d { return back(s, i - 3) }
    return i
}

fn ahead(string s, int at):int {
    if at >= s.len() { return s.len() }
    return at + str.rune(s, at)[1]
}

fn wordy(string s, int i):bool {
    var c = s[i] as int
    return c >= 128 || (c >= 48 && c <= 57) || (c >= 97 && c <= 122) || (c >= 65 && c <= 90) || c == 95
}

fn word_back(string s, int at):int {
    var i = at
    for i > 0 && !wordy(s, i - 1) {
        i -= 1
    }
    for i > 0 && wordy(s, i - 1) {
        i -= 1
    }
    return i
}

fn word_ahead(string s, int at):int {
    var i = at
    for i < s.len() && !wordy(s, i) {
        i += 1
    }
    for i < s.len() && wordy(s, i) {
        i += 1
    }
    return i
}

fn field_t.jump(*self, int to, bool holding) {
    self.caret = to
    if !holding { self.anchor = to }
    self.touched = now
}

// A key for editing; false when it is none.
pub fn field_t.key(*self, core.shortcut_t s):bool {
    var m = s.mods
    if s.key.kind == 0 {
        if m.ctrl && !m.cmd && !m.alt {
            // The keys of old terminals, which macOS fields know.
            if s.key.ch == 97 { self.jump(0, m.shift) } else if s.key.ch == 101 { self.jump(self.text.len(), m.shift) } else if s.key.ch == 107 {
                self.anchor = self.text.len()
                self.put('')
            } else { return false }
            return true
        }
        if !m.cmd || m.ctrl || m.alt { return false }
        if s.key.ch == 97 && !m.shift {
            self.select_all()
            return true
        }
        if s.key.ch == 99 && !m.shift && self.anchor != self.caret {
            mac.clip_text(str.sub(self.text, self.from(), self.to()))
            return true
        }
        if s.key.ch == 120 && !m.shift && self.anchor != self.caret {
            mac.clip_text(str.sub(self.text, self.from(), self.to()))
            self.put('')
            return true
        }
        if s.key.ch == 122 && !m.shift {
            var n = self.undo.len()
            if n > 0 {
                var was = self.undo[n - 1]
                str.cut<string>(&self.undo, n - 1)
                self.write(was)
                str.drop(&was)
            }
            return true
        }
        return false
    }
    var k = s.key.named
    var picked = self.anchor != self.caret
    if k == core.KEY_LEFT {
        if m.cmd { self.jump(0, m.shift) } else if m.alt { self.jump(word_back(self.text, self.caret), m.shift) } else if picked && !m.shift { self.jump(self.from(), false) } else { self.jump(back(self.text, self.caret), m.shift) }
        return true
    }
    if k == core.KEY_RIGHT {
        if m.cmd { self.jump(self.text.len(), m.shift) } else if m.alt { self.jump(word_ahead(self.text, self.caret), m.shift) } else if picked && !m.shift { self.jump(self.to(), false) } else { self.jump(ahead(self.text, self.caret), m.shift) }
        return true
    }
    if k == core.KEY_HOME {
        self.jump(0, m.shift)
        return true
    }
    if k == core.KEY_END {
        self.jump(self.text.len(), m.shift)
        return true
    }
    if k == core.KEY_BACKSPACE {
        if !picked {
            if self.caret == 0 { return true }
            if m.cmd { self.anchor = 0 } else if m.alt { self.anchor = word_back(self.text, self.caret) } else { self.anchor = back(self.text, self.caret) }
        }
        self.put('')
        return true
    }
    if k == core.KEY_DELETE {
        if !picked {
            if self.caret == self.text.len() { return true }
            if m.alt { self.anchor = word_ahead(self.text, self.caret) } else { self.anchor = ahead(self.text, self.caret) }
        }
        self.put('')
        return true
    }
    return false
}

// A text as one line.
fn line(string s):string {
    var o = str.buf()
    var i = 0
    for i < s.len() {
        if s[i] == 10 || s[i] == 13 { o.byte(32) } else if s[i] >= 32 && s[i] != 127 { o.byte(s[i] as int) }
        i += 1
    }
    return o.done()
}

// Gives the frame's keys to `key` and its text to `typed`, in the order they came. What an input method composes goes to `f`.
pub fn keys(ptr<core.input_frame_t> in_, ptr<field_t> f, fn(core.shortcut_t):void key, fn(string):void typed) {
    if f.part != in_.preedit {
        str.assign(&f.part, in_.preedit)
        f.touched = now
    }
    f.part_at = in_.preedit.len()
    if in_.has_preedit_cursor { f.part_at = in_.preedit_end }
    if f.part.len() > 0 { return }
    var text = line(in_.text)
    var n = in_.shortcuts.len()
    // The engine holds back what is typed after an editing key, so this text came before those keys. Only ⌘ with a letter may be older.
    var after = n > 0 && in_.shortcuts[0].key.kind == 0 && (in_.shortcuts[0].mods.cmd || in_.shortcuts[0].mods.ctrl)
    if !after && text.len() > 0 { typed(text) }
    var i = 0
    for i < n {
        var s = mac.shortcut(in_.shortcuts[i], f.caret != f.anchor)
        if s.key.kind != 0 || s.mods.cmd || s.mods.ctrl { key(s) }
        i += 1
    }
    if after && text.len() > 0 { typed(text) }
}

// Where the caret stands before each byte of `caret_text` at `caret_size`: the text that was asked for last.
vec<f32> carets = []
string caret_text = ''
f32 caret_size = 0.0

fn caret_at(string s, int at, f32 size):f32 {
    if s.len() == 0 { return 0.0 }
    if carets.cap() == 0 { carets = vec<f32>.alloc(&ac.heap, 0.0, 0) }
    if s != caret_text || size != caret_size {
        mac.text_carets(s, size, 400, 0, &carets)
        str.assign(&caret_text, s)
        caret_size = size
    }
    return carets[at]
}

// The caret nearest `x` from the text's start.
fn field_t.near(*self, f32 x, f32 size):int {
    if self.text.len() == 0 { return 0 }
    caret_at(self.text, 0, size)
    var best = 0
    f32 far = 100000.0
    var i = 0
    for i < carets.len() {
        var d = carets[i] - x
        if d < 0.0 { d = -d }
        if d < far && (i == self.text.len() || ((self.text[i] as int) & 0xc0) != 0x80) {
            far = d
            best = i
        }
        i += 1
    }
    return best
}

// The field in a line of height `h` at (x, y), `w` wide. Gives where the caret is, which lead() shows.
pub fn field_t.show(*self, ptr<core.ui_core_t> ui, int id, f32 x, f32 y, f32 w, f32 h, f32 size, string prompt, bool active):f32 {
    if pressed && over(x - 4.0, y, w + 4.0, h) {
        armed = id
        var at = self.near(px - x + self.scroll, size)
        if clicks == 2 {
            self.anchor = word_back(self.text, ahead(self.text, at))
            self.caret = word_ahead(self.text, self.anchor)
        } else if clicks >= 3 { self.select_all() } else { self.jump(at, false) }
        self.touched = now
    } else if down && armed == id && clicks < 2 {
        self.caret = self.near(px - x + self.scroll, size)
    }
    var s = self.text
    var at = self.caret
    if self.part.len() > 0 {
        s = str.cat3(str.sub(self.text, 0, self.from()), self.part, str.sub(self.text, self.to(), self.text.len()))
        at = self.from() + self.part_at
    }
    var cx = caret_at(s, at, size)
    var wide = ink.width(s, size, 400)
    if wide <= w - 2.0 { self.scroll = 0.0 } else {
        if cx - self.scroll > w - 2.0 { self.scroll = cx - w + 2.0 }
        if cx < self.scroll { self.scroll = cx }
        if self.scroll > wide - w + 2.0 { self.scroll = wide - w + 2.0 }
    }
    var off = ink.half(self.scroll)
    var self_ = self
    ui.stack().absolute().left(x - 2.0).top(y).w_px(w + 4.0).h_px(h).overflow_hidden().children(fn(ptr<core.ui_core_t> ui) {
        if s.len() == 0 {
            ink.text(ui, 2.0, 0.0, prompt, size, 400, ink.tertiary())
        } else {
            if active && self_.anchor != self_.caret && self_.part.len() == 0 {
                var a = caret_at(s, self_.from(), size)
                var b = caret_at(s, self_.to(), size)
                ink.round(ui, 2.0 + a - off, 0.0, b - a, h, 0.0, ink.picked())
            }
            var c = ink.label()
            if self_.kind == IN_MENU { c = ink.primary() }
            if self_.kind == IN_SIDEBAR { c = ink.shade(0.69) } // drawn by the system: text on the sidebar's glass
            ink.text(ui, 2.0 - off, 0.0, s, size, 400, c)
            if self_.part.len() > 0 {
                var a = caret_at(s, self_.from(), size)
                var b = caret_at(s, self_.from() + self_.part.len(), size)
                ink.round(ui, 2.0 + a - off, h - 2.0, b - a, 1.0, 0.0, ink.primary())
            }
        }
    })
    self.bar = render.rect_t{}
    if active && self.anchor == self.caret {
        var left = x + cx - off - 1.0
        f32 wide = 2.0
        // The menu's field cuts off what is left of it.
        if self.kind == IN_MENU && left < x {
            wide -= x - left
            left = x
        }
        self.bar = render.rect_new(left, ink.half(y), wide, h)
    }
    return x + cx - off
}

// Shows the caret of the field that has the keyboard, and of no other; null: there is none. The window server blinks it, so no frame is due
// for it. `under`: it dissolves above that; `dark`: how much black lies over it all.
pub fn lead(ptr<field_t> f, int slot, f32 under, f32 dark) {
    blinking = f
    if f == null || f.bar.w == 0.0 {
        mac.caret(0, 0.0, 0.0, 0.0, 0.0, 0, 0.0, 0.0)
        return
    }
    var c = ink.primary()
    if f.kind >= IN_FORM { c = ink.accent() }
    mac.caret(slot as i32, f.bar.x, f.bar.y, f.bar.w, f.bar.h, ink.darker(c, dark), f.touched, under)
}

// The field whose caret is shown.
ptr<field_t> blinking = null

// Draws that caret where there is no window server to blink it. It stands still after ten seconds without a key, as GTK's does, so that
// nothing is due then. `x` and `y`: where what the field is in lies.
pub fn blink(ptr<core.ui_core_t> ui, f32 x, f32 y) {
    if mac.GLASS || blinking == null || blinking.bar.w == 0.0 { return }
    var bar = blinking.bar
    var c = ink.primary()
    if blinking.kind >= IN_FORM { c = ink.accent() }
    var since = now - blinking.touched
    if since < 10.0 {
        var half = ((since / 0.6) as int) as f64
        if half as int % 2 == 1 { c = c & 0xffffff }
        due((half + 1.0) * 0.6 - since)
    }
    ink.spot(ui, ink.half(x + bar.x), y + bar.y, bar.w, bar.h, 1.0, c)
}

// --- a list that scrolls ----------------------------------------------------------------------------------------------------

pub type list_t = struct {
    f32 at
    // How high the content is, with its margins, and what shows of it.
    f32 content
    f32 view
    f64 scrolled // when it last did
    f64 near // when the pointer was last at the bar
    bool held
    f32 grip
    motion.value_t bar_there
    motion.value_t bar_wide
}

pub fn list_t.limit(*self) {
    var most = self.content - self.view
    if self.at > most { self.at = most }
    if self.at < 0.0 { self.at = 0.0 }
}

pub fn list_t.scroll(*self, f32 by) {
    var was = self.at
    self.at += by
    self.limit()
    if self.at != was || by != 0.0 { self.scrolled = now }
}

// So far that `top` to `bottom` of the content shows.
pub fn list_t.reveal(*self, f32 top, f32 bottom) {
    if top < self.at + 0.5 { self.at = top } else if bottom > self.at + self.view - 0.5 { self.at = bottom - self.view }
    self.limit()
}

// The bar at the right of a list that shows from `top` on, its right edge at `x`: there while the list scrolls, wider and on a rail
// while the pointer is at it.
pub fn list_t.bar(*self, ptr<core.ui_core_t> ui, int id, f32 x, f32 top) {
    if self.content <= self.view + 0.5 { return }
    var rail = self.view - 6.0
    var tall = rail * self.view / self.content
    if tall < 28.0 { tall = 28.0 }
    var most = self.content - self.view
    var y = top + 3.0 + (rail - tall) * self.at / most
    var near = over(x - 16.0, top, 16.0, self.view)
    if pressed && near {
        self.held = true
        armed = id
        self.grip = py - y
        // Beside the thumb, its middle comes to the pointer.
        if self.grip < 0.0 || self.grip > tall { self.grip = tall / 2.0 }
    }
    if self.held {
        if !down { self.held = false }
        self.at = (py - self.grip - top - 3.0) * most / (rail - tall)
        self.limit()
        y = top + 3.0 + (rail - tall) * self.at / most
        self.scrolled = now
    }
    if near || self.held { self.near = now }
    f32 there = 0.0
    if lasts(self.scrolled, 0.8) { there = 1.0 }
    f32 wide = 0.0
    if lasts(self.near, 0.2) {
        wide = 1.0
        there = 1.0
    }
    var much = self.bar_there.ease(there, 0.18)
    var way = self.bar_wide.spring(wide, 0.28, 0.85)
    ink.spot(ui, x - 13.0, top + 3.0, 10.0, rail, 5.0, ink.fade(ink.shade(0.10), way))
    f32 dark = 0.30 + 0.12 * way
    if self.held { dark = 0.50 }
    wide = 6.0 + 4.0 * way
    ink.spot(ui, x - 8.0 - wide / 2.0, y, wide, tall, wide / 2.0, ink.shade(dark * much))
}

// Until `time` seconds after `since`.
fn lasts(f64 since, f64 time):bool {
    if since == 0.0 || now - since >= time { return false }
    due(time - (now - since))
    return true
}

// --- frames to come ---------------------------------------------------------------------------------------------------------

pub f64 next_due = 0.0
// Another frame is due with the display's next picture.
pub bool moving = false

// The time now, in seconds; `now` is that of the frame.
pub fn seconds():f64 { return core.monotonic_now_ns() as f64 / 1000000000.0 }

// Another frame is due in `t` seconds.
pub fn due(f64 t) {
    var at = now + t
    if next_due == 0.0 || at < next_due { next_due = at }
}

// --- parts ------------------------------------------------------------------------------------------------------------------

// A key's cap; gives its width.
pub fn cap_width(string s):f32 {
    var w = ink.width(mac.cap(s), 10.0, 400) + 8.0
    if w < 18.0 { return 18.0 }
    return w
}

// A number as it is read: 12,345.
pub fn grouped(int v):string {
    if v < 1000 { return str.of(v) }
    var o = str.buf()
    o.add(grouped(v / 1000))
    o.byte(44)
    o.byte(48 + v / 100 % 10)
    o.pad2(v % 100)
    return o.done()
}

pub fn cap(ptr<core.ui_core_t> ui, f32 x, f32 y, string s):f32 {
    var w = cap_width(s)
    outline(ui, x, y, w, 18.0, 6.0, ink.border())
    var p = ink.text_pic(mac.cap(s), 10.0, 400, 0, 0.0, ink.secondary())
    f32 dy = 0.0
    if s == '↵' { dy = 1.1 }
    ink.put(ui, p, ink.half(x + (w - p.width) / 2.0), y + 2.5 + dy)
    return w
}

// Caps from left to right, one for each character of `keys`; gives their width.
pub fn caps(ptr<core.ui_core_t> ui, f32 x, f32 y, string chord):f32 {
    var keys = mac.chord(chord)
    f32 at = 0.0
    var i = 0
    for i < keys.len() {
        var n = piece(keys, i)
        if i > 0 { at += 2.0 }
        at += cap(ui, x + at, y, str.sub(keys, i, i + n))
        i += n
    }
    return at
}

pub fn caps_width(string chord):f32 {
    var keys = mac.chord(chord)
    f32 at = 0.0
    var i = 0
    for i < keys.len() {
        var n = piece(keys, i)
        if i > 0 { at += 2.0 }
        at += cap_width(str.sub(keys, i, i + n))
        i += n
    }
    return at
}

// Words such as "F5" and "Space" are one cap.
pub fn piece(string s, int i):int {
    var c = s[i] as int
    if c >= 128 { return str.rune(s, i)[1] }
    if c < 65 || c > 90 { return 1 }
    var k = i + 1
    for k < s.len() && (s[k] as int) < 128 && s[k] != 32 {
        k += 1
    }
    return k - i
}

// What ends a row at `x` gives way to the chord for the row while ⌘ is held. How far that has come.
pub motion.value_t chords = motion.value_t{}

// The chord of row `slot`, sliding in as wide as it is; gives its width.
pub fn chord(ptr<core.ui_core_t> ui, f32 x, f32 y, int slot):f32 {
    var keys = str.cat('⌘', str.of((slot + 1) % 10))
    var w = caps_width(keys)
    var way = chords.now
    if way >= 1.0 { caps(ui, x - w, y, keys) } else {
        ui.stack().absolute().left(x - w * way).top(y).w_px(w).h_px(18.0).opacity(way).children(fn(ptr<core.ui_core_t> ui) { caps(ui, 0.0, 0.0, keys) })
    }
    return w
}

// The line around a box, inside its edge.
pub fn outline(ptr<core.ui_core_t> ui, f32 x, f32 y, f32 w, f32 h, f32 radius, u32 c) { border(ui, x, y, w, h, radius, 1.0, c) }

pub fn border(ptr<core.ui_core_t> ui, f32 x, f32 y, f32 w, f32 h, f32 radius, f32 wide, u32 c) {
    ui.stack().absolute().left(x).top(y).w_px(w).h_px(h).rounded(radius).border(wide, ink.color(c)).show()
}

// "Nothing here", in the middle of what the list would take.
pub fn nothing(ptr<core.ui_core_t> ui, f32 x, f32 w, f32 top, f32 bottom, string symbol, string text, string more) {
    var p = ink.symbol_pic(symbol, 26.0, 400, mac.LAYERS, 0.0, ink.label3())
    var a = ink.text_pic(text, 13.0, 400, 0, 0.0, ink.label2())
    var tall = p.height + 8.0 + 16.0
    var b = ink.pic_t{}
    if more.len() > 0 {
        b = ink.para_pic(more, 12.0, 400, mac.CENTER, 360.0, 0, 15.0, ink.label3())
        tall += 8.0 + b.height
    }
    var y = ink.half(top + (bottom - top - tall) / 2.0)
    var mid = x + w / 2.0
    ink.put(ui, p, ink.half(mid - p.width / 2.0), y)
    y += p.height + 8.0
    ink.put(ui, a, ink.half(mid - a.width / 2.0), y)
    if more.len() > 0 { ink.put(ui, b, ink.half(mid - 180.0), y + 24.0) }
}

// The title of a section of rows; gives how high it is. Its text starts at `x`.
pub fn section(ptr<core.ui_core_t> ui, f32 x, f32 y, string title, bool first) {
    var top = y + 12.0
    if first { top = y + 4.0 }
    ink.text(ui, x, top, title, 11.0, 500, ink.label2())
}

pub fn section_height(bool first):f32 {
    if first { return 22.0 }
    return 30.0
}

pub fn row_back(ptr<core.ui_core_t> ui, f32 x, f32 y, f32 w, f32 h, bool chosen) {
    var c = 0 as u32
    if chosen { c = ink.selection() } else if moved && over_row(x, y, w, h) { c = ink.row_hover() }
    ink.spot(ui, x, y, w, h, 10.0, c)
}

// --- what a screen asks of the palette --------------------------------------------------------------------------------------

pub const TO_CLIPS = 1
pub const TO_PASTE_NEXT = 2
pub const TO_EMOJI = 3
pub const TO_FILES = 4
pub const TO_SETTINGS = 5
pub const TO_ABOUT = 6
pub const TO_QUIT = 7
pub const TO_FALLBACKS = 8
pub const TO_ACTIONS = 9 // open the menu of the selected row
pub const TO_FIND = 10 // look for files with the query
pub const TO_SUMS = 11
pub const TO_ASK = 12 // put `query_to_be` in the search field
pub int wish = 0
pub string query_to_be = ''
// The system action to run, by its id.
pub string action = ''

pub list_t list = list_t{}
// The app a paste goes to.
pub string target = ''

pub fn target_name():string {
    var tab = str.find(target, '\t', 0)
    if tab < 0 { return '' }
    return str.sub(target, 0, tab)
}

pub fn paste_name():string {
    var to = target_name()
    if to.len() == 0 { return words.t('Paste') }
    return words.tf('Paste to %@', to)
}

// The icon of the app a paste goes to, or a symbol when there is none.
pub fn paste_symbol(string without):string {
    var tab = str.find(target, '\t', 0)
    if tab < 0 || tab + 1 == target.len() { return without }
    return str.sub(target, tab + 1, target.len())
}

// ⌘ has been down for a while: the favorites show their numbers.
pub bool held = false

// A shortcut as it is written on keys.
pub fn key_words(int code, int mods):string {
    var o = str.buf()
    if (mods & mac.CTRL) != 0 { o.add('⌃') }
    if (mods & mac.OPT) != 0 { o.add('⌥') }
    if (mods & mac.SHIFT) != 0 { o.add('⇧') }
    if (mods & mac.CMD) != 0 { o.add(mac.SUPER) }
    if code >= 0 { o.add(mac.key_name(code)) }
    return o.done()
}
