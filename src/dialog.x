// dialog.x: a question in a window of its own: what it is about, and two buttons at most
import allocator as ac
import cpui.core as core
import libc
import nacoo.src.glass
import nacoo.src.hud
import nacoo.src.ink
import nacoo.src.mac
import nacoo.src.motion
import nacoo.src.pal
import nacoo.src.str
import nacoo.src.words

type done_t = fn():void

pub fn nothing() {}

// What stands between the text and the buttons.
pub const NO_MORE = 0
pub const VOLUME = 1
pub const TEXT = 2

// A question; one before something is lost; what did not work.
pub const PLAIN = 0
pub const GRAVE = 1
pub const FAILED = 2
// Somebody else asks for it: ↵ alone is not to say yes, and nothing invites to it.
pub const WARY = 3

// The volume's knob is this wide.
const KNOB = 20.0

ptr<glass.part_t> part = null
pub bool open = false
int more = NO_MORE
string symbol = ''
string title = ''
string message = ''
string yes = ''
string no = ''
int style = PLAIN
// What runs when the answer is yes: one, in a list, as a function cannot be a global by itself.
vec<done_t> done = []
// What the volume was moved to and the text that was edited; set before it is asked.
pub f32 level = 0.0
pub string text = ''
// The button the pointer is over (0 the left, 1 the right), and the one it went down on.
int over = -1
int armed = -1
// How high the title and the message are, and how much lower than their place all above the buttons stands.
f32 text_h = 0.0
f32 low = 0.0
bool stacked = false
// How far the light on each button has come.
[motion.value_t; 2] light = [motion.value_t{}, motion.value_t{}]

pub fn start() {
    part = ac.new(glass.part_t{slot: mac.DIALOG, window: true, draw: draw})
    done = vec<done_t>.alloc(&ac.heap, nothing, 1)
}

// `ok` runs when it is answered with yes. Without `refuse` there is only one button.
pub fn ask(int with, string about, string head, string body, string confirm, string refuse, int how, done_t ok) {
    more = with
    str.assign(&symbol, about)
    str.assign(&title, head)
    str.assign(&message, body)
    str.assign(&yes, confirm)
    str.assign(&no, refuse)
    style = how
    done[0] = ok
    over = -1
    armed = -1
    light[0].put(0.0)
    light[1].put(0.0)
    open = true
    pal.again = true
    refresh()
    if with == TEXT { mac.field(text, 22.0, field_top(), width() - 44.0, 180.0, 13.0) }
}

pub fn close() {
    if !open { return }
    open = false
    if more == TEXT { mac.no_field() }
    part.hide()
    pal.again = true
}

fn width():f32 {
    if more == TEXT { return 420.0 }
    return 290.0
}

fn head_top():f32 {
    if symbol.len() > 0 { return 94.0 }
    return 22.0
}

fn leading():f32 {
    if words.chinese { return 16.5 }
    return 16.0
}

fn message_pic():ink.pic_t { return ink.para_pic(message, 13.0, 400, 0, width() - 44.0, 0, leading(), ink.secondary()) }

fn field_top():f32 { return head_top() + text_h + 20.0 }

fn button_top():f32 {
    var y = field_top()
    if more == VOLUME { y += 36.0 } else if more == TEXT { y += 200.0 }
    return y
}

fn half_width():f32 { return (width() - 44.0) / 2.0 }

fn fits(string s):bool { return ink.width(s, 12.0, 400) + 24.0 <= half_width() }

fn refresh() {
    // Chinese lines end on half a point and the window has whole ones: what is above the buttons hangs in the middle of what is left.
    text_h = 16.0
    low = 0.0
    if message.len() > 0 {
        f32 title_h = 16.0
        if words.chinese { title_h = 15.5 }
        var tall = title_h + 6.0 + leading() * (((message_pic().height + 0.5) / leading()) as int) as f32
        text_h = libc.ceilf(tall)
        low = (text_h - tall) / 2.0
    }
    stacked = no.len() > 0 && (!fits(yes) || !fits(no))
    var h = button_top() + 52.0
    if stacked { h += 42.0 }
    var key = str.hash(title) ^ (str.hash(message) * (3 as u64)) ^ str.hash(yes) ^ (((level * 400.0) as int) as u64 << 8) ^ ((armed + 1) as u64 << 2)
    key = key ^ (((light[0].light(over == 0) * 255.0) as int) as u64 << 40) ^ (((light[1].light(over == 1) * 255.0) as int) as u64 << 48)
    if ink.dark { key += 1 }
    part.show(key, 0.0, 0.0, width(), h, 26.0)
}

// Goes on with what moves in it; gives when to look again, 0 for never.
pub fn tick():f64 {
    if !open || !light[0].moving && !light[1].moving { return 0.0 }
    refresh()
    return pal.now + motion.FRAME
}

// The box of a button: 0 no, 1 yes.
fn box(int i):(f32, f32, f32) {
    var y = button_top()
    if no.len() == 0 { return (18.0, y, width() - 36.0) }
    if stacked { return (18.0, y + 42.0 * i as f32, width() - 36.0) }
    return (18.0 + (half_width() + 8.0) * i as f32, y, half_width())
}

fn button(ptr<core.ui_core_t> ui, int i, string s) {
    var b = box(i)
    var c = ink.secondary()
    var back = ink.between(ink.surface(), ink.control_hover(), light[i].now)
    if armed == i { back = ink.pressed() }
    if i == 1 && no.len() > 0 {
        if style == WARY { c = ink.primary() } else {
            c = ink.blue()
            if style == GRAVE { c = ink.danger() }
            f32 a = 0.20 + 0.08 * light[1].now
            if armed == 1 { a = 0.36 }
            back = ink.fade(c, a)
        }
    }
    ink.round(ui, b[0], b[1], b[2], 34.0, 17.0, back)
    ink.center(ui, b[0] + b[2] / 2.0, b[1] + 9.5, s, 12.0, 400, c)
}

fn draw(ptr<core.ui_core_t> ui) {
    if symbol.len() > 0 {
        var c = ink.secondary()
        var back = ink.fade(ink.label2(), 0.12)
        if style == GRAVE || style == FAILED {
            c = ink.danger()
            back = ink.fade(c, 0.18)
        }
        ink.round(ui, 22.0, 22.0 + low, 52.0, 52.0, 16.0, back)
        ink.symbol(ui, 22.0, 22.0, 52.0, 52.0, symbol, 28.0, 400, c)
    }
    var y = head_top() + low
    ink.cut(ui, 22.0, y, width() - 44.0, title, 13.0, 700, ink.label())
    if message.len() > 0 { ink.put(ui, message_pic(), 22.0, y + 22.0) }
    y = field_top()
    if more == TEXT { ink.round(ui, 22.0, y, width() - 44.0, 180.0, 10.0, ink.surface()) }
    if more == VOLUME {
        ink.layers(ui, 22.0, y - 2.0, 20.0, 20.0, hud.symbol_of(level, false), 13.0, 400, ink.secondary())
        var rail = width() - 122.0
        var knob = 52.0 + (rail - KNOB) * level
        ink.round(ui, 52.0, y + 5.0, rail, 6.0, 3.0, ink.surface())
        ink.round(ui, 52.0, y + 5.0, knob - 52.0 + KNOB / 2.0, 6.0, 3.0, ink.primary())
        var wide = core.box_shadow_new(22.0, ink.color(0x14000000)).with_offset(0.0, 3.0) // drawn by the system: the knob's
        var near = core.box_shadow_new(4.0, ink.color(0x17000000)).with_offset(0.0, 1.0) // drawn by the system: the knob's
        ui.stack().absolute().left(knob).top(y).w_px(KNOB).h_px(16.0).rounded(8.0).bg(ink.color(0xffffffff)).box_shadow(wide).show()
        ui.stack().absolute().left(knob).top(y).w_px(KNOB).h_px(16.0).rounded(8.0).bg(ink.color(0xffffffff)).box_shadow(near).show()
        var t = ink.text_pic(hud.percent(level), 12.0, 400, mac.DIGITS, 0.0, ink.secondary())
        ink.put(ui, t, width() - 22.0 - t.width, y + 0.5)
    }
    if no.len() > 0 { button(ui, 0, no) }
    button(ui, 1, yes)
}

fn answer(bool ok) {
    var run = done[0]
    if ok && more == TEXT { str.assign(&text, mac.field_text()) }
    // It may ask the next question itself.
    close()
    if ok { run() }
}

fn move(f32 to) {
    level = to
    if level < 0.0 { level = 0.0 }
    if level > 1.0 { level = 1.0 }
    refresh()
}

// To the next line of twenty, from the nearest: a device may store a level slightly off the one it was given.
fn step(int by) { move(((level * 20.0 + 0.5) as int + by) as f32 / 20.0) }

// A key: 0 Esc, 1 Return, 4 less, 5 more.
pub fn press(int key) {
    if !open { return }
    if key == 0 { answer(false) } else if key == 1 { answer(style != WARY) } else if more == VOLUME && key == 4 { step(-1) } else if more == VOLUME && key == 5 { step(1) }
}

// The pointer: 0 moved, 1 pressed, 2 dragged, 3 released, 4 gone.
pub fn point(int what, f32 x, f32 y) {
    if !open { return }
    var at = -1
    var i = 0
    for i < 2 {
        var b = box(i)
        if (i == 1 || no.len() > 0) && what != 4 && x >= b[0] && x < b[0] + b[2] && y >= b[1] && y < b[1] + 34.0 { at = i }
        i += 1
    }
    var top = field_top()
    if more == VOLUME && (what == 1 || what == 2) && (armed == 9 || (y >= top - 4.0 && y < top + 20.0)) {
        armed = 9
        move((x - 52.0 - KNOB / 2.0) / (width() - 122.0 - KNOB))
        return
    }
    over = at
    if what == 1 { armed = at } else if what == 3 {
        var was = armed
        armed = -1
        if was >= 0 && was == at {
            answer(at == 1)
            return
        }
    }
    refresh()
}
