// welcome.x: the guide a first launch opens with, a process of its own: the welcome, the permission to paste, the launcher's shortcut
import allocator as ac
import cpui.src.core
import cpui.src.render
import nacoo.src.entries
import nacoo.src.glass
import nacoo.src.ink
import nacoo.src.items
import nacoo.src.mac
import nacoo.src.motion
import nacoo.src.pal
import nacoo.src.panes
import nacoo.src.store
import nacoo.src.str
import nacoo.src.words

// The file that says the guide was there. It is made when its window closes: who ends the program before sees it again.
pub const SEEN = 'onboarded'

// Above the line over the buttons.
const PAGE = 398.0
const MID = pal.W / 2.0

// The pages. That for the permission is only where there is one.
const WELCOME = 0
int access_at = 1
int ready_at = 2
int steps = 3

int step = WELCOME
// From page to page: where it is on its way to that one.
motion.value_t turning = motion.value_t{}

bool over = false
// The window has the keyboard.
bool front = false

fn turn_to(int to) {
    step = to
    pal.again = true
}

// How much of a page is there.
fn shown_of(int page, f32 at):f32 {
    var far = at - page as f32
    if far < 0.0 { far = -far }
    if far > 1.0 { return 0.0 }
    return 1.0 - far
}

// --- the welcome ------------------------------------------------------------------------------------------------------------

const ROW = 576.0
const BADGE = 37.0
const EACH = 45.0
const FADES = 0.22
const SPEED = 13.0
const MARK = 84.0
const MARK_TOP = 51.0

// What nacoo has, in two rows.
vec<string> shown = []
// When the rows begin to move, which is when the window is there.
f64 began = 0.0

fn badges(ptr<core.ui_core_t> ui, int from, int to, f32 y, f32 speed, bool back) {
    var n = to - from
    var all = EACH * n as f32
    f32 gone = 0.0
    if motion.on && pal.now > began {
        var far = (pal.now - began) * (speed as f64) / (all as f64)
        gone = (far - ((far as int) as f64)) as f32 * all
    }
    var x = -gone
    if back { x = gone - all - EACH / 2.0 }
    // Without motion there is no second round to the left.
    if back && !motion.on { x = -EACH / 2.0 }
    var i = 0
    for i < n * 2 + 1 && x < ROW {
        if x > -BADGE {
            ink.put(ui, ink.file_pic(':badge', BADGE, BADGE), x, y)
            var p = ink.symbol_pic(shown[from + i % n], 14.0, 500, 0, 0.0, ink.brand())
            ink.put(ui, p, x + (BADGE - p.width) / 2.0, y + (BADGE - p.height) / 2.0)
        }
        x += EACH
        i += 1
    }
}

// The rows come out of nothing at one end and go there at the other.
fn fade_ends(ptr<core.painter_t> p) {
    f32 wide = ROW * FADES
    f32 x = 0.0
    for x < wide {
        var t = (x + 1.0) / wide
        var much = t * t * (3.0 - 2.0 * t)
        p.dissolve(render.rect_new(x, 0.0, 2.0, 80.0), much, much, render.color_hex(0).alpha(0.0))
        p.dissolve(render.rect_new(ROW - x - 2.0, 0.0, 2.0, 80.0), much, much, render.color_hex(0).alpha(0.0))
        x += 2.0
    }
}

// The same where there is no glass behind the engine's picture: what is behind the page comes over them.
fn cover_ends(ptr<core.ui_core_t> ui, f32 left, f32 top) {
    f32 wide = ROW * FADES
    f32 x = 0.0
    for x < wide {
        var t = (x + 1.0) / wide
        var much = 1.0 - t * t * (3.0 - 2.0 * t)
        for side in 0..2 {
            var at = side == 0 ? x : ROW - x - 2.0
            ink.within(ui, at, 0.0, 2.0, 80.0, fn(ptr<core.ui_core_t> ui) {
                ui.stack().absolute().left(0.0 - left - at).top(0.0 - top).opacity(much).children(fn(ptr<core.ui_core_t> ui) { behind(ui) })
            })
        }
        x += 2.0
    }
}

fn behind(ptr<core.ui_core_t> ui) { ink.put(ui, ink.file_pic(':atmosphere', pal.W, pal.H), 0.0, 0.0) }

// How far the page that is drawn is from its place.
f32 aside = 0.0

fn welcome(ptr<core.ui_core_t> ui) {
    ink.put(ui, ink.file_pic(':mark', MARK, MARK), MID - MARK / 2.0, MARK_TOP)
    ink.center(ui, MID, 162.5, words.t('Welcome to Nacoo'), 42.0, 700, ink.label())
    ink.center(ui, MID, 220.0, words.t('Everything on your Mac, one keystroke away.'), 15.0, 400, ink.label2())
    ink.within(ui, MID - ROW / 2.0, 267.0, ROW, 80.0, fn(ptr<core.ui_core_t> ui) {
        var half = shown.len() / 2
        badges(ui, 0, half, 0.0, SPEED, false)
        badges(ui, half, shown.len(), BADGE + 6.0, SPEED * 0.85, true)
        if mac.GLASS { ink.paint(ui, 0.0, 0.0, ROW, 80.0, fade_ends) } else { cover_ends(ui, MID - ROW / 2.0 + aside, 267.0) }
    })
    if motion.on { if pal.now < began { pal.due(began - pal.now) } else { pal.moving = true } }
}

// --- the permission ---------------------------------------------------------------------------------------------------------

const TEXT = 460.0

bool granted = false

fn access(ptr<core.ui_core_t> ui) {
    var more = ink.para_pic(words.t('Allow Nacoo to paste clipboard items and emoji in other apps.'), 15.0, 400, mac.CENTER, TEXT, 0, 20.0, ink.label2())
    f32 tall = 60.0 + 20.0 + 41.0 + 12.0 + more.height - 2.0 + 20.0 + 27.0
    var y = ink.half((PAGE - tall) / 2.0)
    ink.round(ui, MID - 30.0, y, 60.0, 60.0, 30.0, ink.fade(ink.brand(), 0.14))
    ink.symbol(ui, MID - 30.0, y, 60.0, 60.0, 'accessibility', 30.0, 600, ink.emblem())
    y += 80.0
    ink.center(ui, MID, y, words.t('Paste in Active App'), 34.0, 700, ink.label())
    y += 53.0
    ink.put(ui, more, MID - TEXT / 2.0, y - 1.0)
    y += more.height - 2.0 + 20.0

    var what = ink.text_pic(words.t('Accessibility'), 12.0, 500, 0, 0.0, ink.label())
    var dot = ink.text_pic('·', 12.0, 400, 0, 0.0, ink.label())
    var c = ink.label2()
    var symbol = 'circle.dashed'
    var says = 'Not granted'
    if granted {
        c = ink.green()
        symbol = 'checkmark.circle.fill'
        says = 'Granted'
    }
    var sign = ink.symbol_pic(symbol, 12.0, 400, 0, 0.0, c)
    var state = ink.text_pic(words.t(says), 12.0, 400, 0, 0.0, c)
    var wide = 12.0 + what.width + 8.0 + dot.width + 8.0 + sign.width + 8.0 + state.width + 12.0
    var x = ink.half(MID - wide / 2.0)
    ink.round(ui, x, y, wide, 27.0, 13.5, ink.box())
    x += 12.0
    ink.put(ui, what, x, y + 6.0)
    x += what.width + 8.0
    ink.put(ui, dot, x, y + 6.0)
    x += dot.width + 8.0
    ink.put(ui, sign, x, ink.half(y + (27.0 - sign.height) / 2.0))
    ink.put(ui, state, x + sign.width + 8.0, y + 6.0)
}

// --- the shortcut -----------------------------------------------------------------------------------------------------------

const KEY = 'hotkey.launcher'
const LETTERS = 15.0
const CARD = 480.0

const FREE = 0
const TAKEN = 1
const SPOTLIGHT = 2

int held = 0
// Who has the shown shortcut, when it is not free.
int state = FREE
// A shortcut that was typed but belongs to somebody, until when that is told.
string refused = ''
string refused_by = ''
f64 refused_end = 0.0
// The launcher's shortcut before it got Spotlight's.
bool replaced = false
string replaced_from = ''
// Somebody has to say that Spotlight's could not be changed.
f64 failed_end = 0.0
// When the launcher's own shortcut was pressed.
f64 confirmed = 0.0
bool login = false
[motion.value_t; 8] presses = []

fn binding():string {
    var s = entries.shortcut(KEY)
    if s.len() == 0 { return mac.SUGGESTED }
    return s
}

fn is_set():bool { return entries.shortcut(KEY).len() > 0 }

fn code_of(string s):int { return str.number(s) }
fn mods_of(string s):int { return str.number(str.sub(s, str.find(s, '|', 0) + 1, s.len())) }

// The launcher's own shortcuts do not answer meanwhile, so what is taken is taken by somebody else.
fn refresh() {
    if confirmed > 0.0 || !listening { return }
    var s = binding()
    state = mac.key_taken(code_of(s), mods_of(s))
    if entries.owner(s, KEY).len() > 0 { state = TAKEN }
    pal.again = true
}

fn assign(string s) {
    if s.len() == 0 { store.put(KEY, '-') } else { store.put(KEY, s) }
    refresh()
}

bool listening = false

// The shortcut is listened for as long as its page is in front.
fn listen() {
    var on = step == ready_at && front && confirmed == 0.0 && !over
    if on == listening { return }
    listening = on
    held = 0
    refused_end = 0.0
    if on { mac.record(1) } else { mac.record(0) }
    pal.again = true
}

fn typed(int value) {
    var code = value & 0xffff
    var mods = value >> 16
    pal.again = true
    if code == 0xffff {
        held = mods
        return
    }
    // The keys of a window still do what they do there.
    if mods == 0 && (code == 36 || code == 76) { primary() }
    if !entries.binds(code, mods) { return }
    var s = str.cat3(str.of(code), '|', str.of(mods))
    if is_set() && s == binding() {
        if state == FREE { confirmed = pal.now }
        return
    }
    var by = entries.owner(s, KEY)
    if by.len() == 0 && mac.key_taken(code, mods) != FREE { by = words.t('macOS or another app') }
    if by.len() > 0 {
        str.assign(&refused, s)
        str.assign(&refused_by, by)
        refused_end = pal.now + 1.5
        return
    }
    assign(s)
}

fn replace_spotlight() {
    var s = binding()
    var it = code_of(s) | mods_of(s) << 16
    if mac.spotlight(-1) != it {
        refresh()
        return
    }
    if mac.spotlight(0) >= 0 {
        failed_end = pal.now + 3.0
        return
    }
    if mac.key_taken(code_of(s), mods_of(s)) != FREE {
        mac.spotlight(1)
        state = TAKEN
        return
    }
    str.assign(&replaced_from, entries.shortcut(KEY))
    replaced = true
    assign(s)
}

fn undo() {
    if mac.spotlight(1) < 0 {
        failed_end = pal.now + 3.0
        return
    }
    replaced = false
    assign(replaced_from)
}

// The keys of a shortcut with a blank between them.
fn spelled(string s):string {
    var keys = entries.keys_of(s)
    var o = str.buf()
    var i = 0
    for i < keys.len() {
        var n = pal.piece(keys, i)
        if i > 0 { o.add(' ') }
        o.add(words.t(mac.cap(str.sub(keys, i, i + n))))
        i += n
    }
    return o.done()
}

// What is on a key besides its sign, or alone where it has none.
fn legend(string cap):string {
    if mac.cap(cap) != cap { return mac.cap(cap) }
    if cap == '⌘' { return 'command' }
    if cap == '⌥' { return 'option' }
    if cap == '⌃' { return 'control' }
    if cap == '⇧' { return 'shift' }
    return ''
}

fn letters(string cap):int {
    var n = 0
    var i = 0
    for i < cap.len() {
        i += str.rune(cap, i)[1]
        n += 1
    }
    return n
}

// How large a key's own sign is, and how wide the key, for keys `unit` high.
fn sign_size(string cap, f32 unit):f32 {
    if letters(cap) > 2 { return unit * 0.2 }
    return unit * 0.26
}

fn key_width(string cap, f32 unit):f32 {
    if cap == 'Space' { return unit * 3.0 }
    if legend(cap).len() > 0 { return unit * 1.22 }
    var w = ink.width(words.t(cap), sign_size(cap, unit), 400) + unit * 0.3
    if w < unit { return unit }
    return w
}

// How wide all of `keys` are in a row, those of a shortcut with a plus before the last.
fn keys_width(string keys, bool plus, f32 unit):f32 {
    var all = -unit * 0.15
    var i = 0
    for i < keys.len() {
        var n = pal.piece(keys, i)
        all += key_width(str.sub(keys, i, i + n), unit) + unit * 0.15
        i += n
    }
    if plus { all += ink.symbol_pic('plus', unit * 0.16, 500, 0, 0.0, ink.tertiary()).width + unit * 0.15 }
    return all
}

fn cap_key(ptr<core.ui_core_t> ui, string cap, f32 x, f32 y, f32 w, f32 unit, f32 much) {
    var top = y + much
    if much < 1.0 { ink.faint(ui, ink.file_pic(':key', w, unit), x, top, 1.0 - much) }
    if much > 0.0 { ink.faint(ui, ink.file_pic(':pressed', w, unit), x, top, much) }
    var c = ink.key(much > 0.5)
    var says = legend(cap)
    if says.len() > 0 {
        if mac.cap(cap) == cap { ink.text(ui, x + unit * 0.15, top + unit * 0.14, cap, unit * 0.21, 400, c) }
        var p = ink.text_pic(says, unit * 0.17, 400, 0, 0.0, c)
        ink.put(ui, p, x + unit * 0.15, ink.half(top + unit * 0.86 - p.height))
        return
    }
    var p = ink.text_pic(words.t(cap), sign_size(cap, unit), 400, 0, 0.0, c)
    ink.put(ui, p, ink.half(x + (w - p.width) / 2.0), ink.half(top + (unit - p.height) / 2.0))
}

// The shortcut as keys: those that are held are down. Others that are held take its place.
fn keys(ptr<core.ui_core_t> ui, f32 y):f32 {
    var s = binding()
    var mods = mods_of(s)
    var live = (held & ~mods) != 0
    var words_ = entries.keys_of(s)
    if live { words_ = pal.key_words(-1, held) }
    var plus = !live && mods != 0
    f32 unit = 92.0
    if keys_width(words_, plus, unit) > pal.W - 72.0 { unit = 92.0 * 0.72 }
    if keys_width(words_, plus, unit) > pal.W - 72.0 { unit = 92.0 * 0.52 }
    f32 much = 1.0
    if !is_set() && held == 0 { much = 0.55 }
    var x = ink.half(MID - keys_width(words_, plus, unit) / 2.0)
    ui.stack().absolute().left(0.0).top(0.0).w_px(pal.W).h_px(PAGE).opacity(much).children(fn(ptr<core.ui_core_t> ui) {
        var at = x
        var i = 0
        var k = 0
        for i < words_.len() {
            var n = pal.piece(words_, i)
            var cap = str.sub(words_, i, i + n)
            var last = i + n >= words_.len()
            if plus && last {
                var p = ink.symbol_pic('plus', unit * 0.16, 500, 0, 0.0, ink.tertiary())
                ink.put(ui, p, at, ink.half(y + (unit - p.height) / 2.0))
                at += p.width + unit * 0.15
            }
            var down = confirmed > 0.0 || live || (!last && str.find(pal.key_words(-1, held), cap, 0) >= 0)
            var w = key_width(cap, unit)
            f32 far = 0.0
            if k < 8 {
                if down { far = presses[k].ease(1.0, 0.06) } else { far = presses[k].spring(0.0, 0.2, 0.8) }
            }
            cap_key(ui, cap, at, y, w, unit, far)
            at += w + unit * 0.15
            i += n
            k += 1
        }
    })
    return unit
}

// A line with the keys of a shortcut in it, which stand out.
fn line_with_keys(ptr<core.ui_core_t> ui, f32 y, string text, string keys) {
    var at = str.find(text, '%@', 0)
    var a = ink.text_pic(str.sub(text, 0, at), LETTERS, 400, 0, 0.0, ink.label2())
    var b = ink.text_pic(keys, LETTERS, 600, 0, 0.0, ink.label())
    var c = ink.text_pic(str.sub(text, at + 2, text.len()), LETTERS, 400, 0, 0.0, ink.label2())
    var x = ink.half(MID - (a.width + b.width + c.width) / 2.0)
    ink.put(ui, a, x, y)
    ink.put(ui, b, x + a.width, y)
    ink.put(ui, c, x + a.width + b.width, y)
}

const NO_NOTE = 0
const REFUSED = 1
const USED = 2
const BY_SPOTLIGHT = 3
const SUGGESTION = 4
const SPOTLIGHT_OFF = 5
const FAILED = 6

fn note():int {
    if failed_end > pal.now { return FAILED }
    if refused_end > pal.now { return REFUSED }
    if state == TAKEN { return USED }
    if state == SPOTLIGHT { return BY_SPOTLIGHT }
    if !is_set() { return SUGGESTION }
    if replaced { return SPOTLIGHT_OFF }
    return NO_NOTE
}

// What is to be known of the shortcut, in a card with what can be done about it. Gives how high it is.
fn card(ptr<core.ui_core_t> ui, f32 y):f32 {
    var what = note()
    var s = spelled(binding())
    var title = ''
    var more = ''
    var does = ''
    if what == REFUSED {
        title = words.fill2(words.t('%@ is used by %@'), spelled(refused), refused_by)
        more = words.t('Press a different shortcut.')
    } else if what == USED {
        title = words.tf('%@ is already in use', s)
        more = words.t('Disable or change it where it’s assigned to use it in Nacoo.')
    } else if what == BY_SPOTLIGHT {
        title = words.tf('Spotlight also uses %@', s)
        more = words.t('Turn off Spotlight’s shortcut and use it for Nacoo.')
        does = words.t('Replace Spotlight')
    } else if what == SUGGESTION {
        title = words.tf('Open Nacoo with %@?', s)
        more = words.t('It’s free on this Mac, and you can change it anytime.')
        does = words.tf('Use %@', s)
    } else if what == SPOTLIGHT_OFF {
        title = words.tf('%@ now opens Nacoo', s)
        more = words.t('Spotlight’s shortcut is turned off.')
        does = words.t('Undo')
    } else {
        title = words.t('Couldn\'t change Spotlight\'s shortcut.')
        more = words.t('Press a different shortcut.')
    }
    f32 room = CARD - 32.0
    f32 wide = 0.0
    if does.len() > 0 {
        wide = ink.width(does, 13.0, 500) + 28.0
        room -= wide + 20.0
    }
    var detail = ink.para_pic(more, 12.0, 400, 0, room, 0, 15.0, ink.label2())
    f32 tall = 14.0 + 16.0 + 2.0 + detail.height + 14.0
    f32 all = 72.0
    if tall > all { all = tall }
    f32 x = MID - CARD / 2.0
    var top = ink.half(y + (all - tall) / 2.0)
    ink.round(ui, x, top, CARD, tall, 12.0, ink.note())
    pal.border(ui, x, top, CARD, tall, 12.0, 0.5, ink.note_edge())
    var left = x + 16.0
    if what == REFUSED || what == USED || what == FAILED {
        var p = ink.symbol_pic('exclamationmark.triangle.fill', 13.0, 600, 0, 0.0, ink.orange())
        ink.put(ui, p, left, ink.half(top + 14.0 + (16.0 - p.height) / 2.0))
        left += p.width + 6.0
    }
    ink.cut(ui, left, top + 14.0, x + 16.0 + room - left, title, 13.0, 600, ink.label())
    ink.put(ui, detail, x + 16.0, top + 32.0)
    if does.len() > 0 {
        var bx = x + CARD - 16.0 - wide
        var by = ink.half(top + (tall - 28.0) / 2.0)
        var light = motion.hover(20, pal.over(bx, by, wide, 28.0))
        var c = ink.between(ink.note_button(0), ink.note_button(1), light)
        if pal.holds(20) { c = ink.note_button(2) }
        ink.round(ui, bx, by, wide, 28.0, 14.0, c)
        ink.text(ui, bx + 14.0, by + 6.0, does, 13.0, 500, ink.label())
        if pal.tapped(20, bx, by, wide, 28.0) && confirmed == 0.0 {
            if what == BY_SPOTLIGHT { replace_spotlight() } else if what == SUGGESTION { assign(binding()) } else { undo() }
        }
    }
    if refused_end > pal.now { pal.due(refused_end - pal.now) }
    if failed_end > pal.now { pal.due(failed_end - pal.now) }
    return all
}

fn login_switch(ptr<core.ui_core_t> ui, f32 y) {
    var label = ink.text_pic(words.t('Launch at login'), 13.0, 400, 0, 0.0, ink.label())
    var x = ink.half(MID - (label.width + 8.0 + 44.0) / 2.0)
    ink.put(ui, label, x, y + 2.0)
    x += label.width + 8.0
    var c = ink.track(false)
    if login { c = ink.brand() }
    ink.round(ui, x, y, 44.0, 20.0, 10.0, c)
    var knob = x + 2.0
    if login { knob = x + 16.0 }
    var shadow = core.box_shadow_new(8.0, ink.color(0x14000000)).with_offset(0.0, 2.0) // drawn by the system: the knob's
    ui.stack().absolute().left(knob).top(y + 2.0).w_px(26.0).h_px(16.0).rounded(8.0).bg(ink.color(ink.knob(false))).box_shadow(shadow).show()
    if pal.tapped(21, x, y, 44.0, 20.0) && confirmed == 0.0 {
        if login { login = mac.login_item(0) } else { login = mac.login_item(1) }
    }
}

fn ready(ptr<core.ui_core_t> ui) {
    var has = note() != NO_NOTE
    f32 unit = 92.0
    // As high as the keys are, which are smaller when there are many.
    var s = entries.keys_of(binding())
    if keys_width(s, true, unit) > pal.W - 72.0 { unit = 92.0 * 0.72 }
    f32 tall = 71.0 + 28.0 + unit + 28.0 + 20.0
    if has { tall += 72.0 + 28.0 }
    var y = ink.half((PAGE - tall) / 2.0)
    if is_set() && state == FREE {
        ink.center(ui, MID, y, words.t('Try Your Shortcut'), 34.0, 700, ink.label())
        line_with_keys(ui, y + 51.5, words.t('Press %@ to open Nacoo, or type a new shortcut.'), spelled(binding()))
    } else {
        ink.center(ui, MID, y, words.t('Set Up Your Launcher'), 34.0, 700, ink.label())
        ink.center(ui, MID, y + 51.5, words.t('Type the shortcut you want to open Nacoo with.'), LETTERS, 400, ink.label2())
    }
    y += 99.0
    y += keys(ui, y) + 28.0
    if has { y += card(ui, y) + 28.0 }
    login_switch(ui, y)
}

// --- the line of buttons ----------------------------------------------------------------------------------------------------

const BUTTONS = 419.0
const RETURN = 18.0

ptr<glass.part_t> back_part = null
ptr<glass.part_t> skip_part = null
ptr<glass.part_t> main_part = null

// The light under the pointer, for the button that is drawn now.
f32 light = 0.0

// What the last button says on a page.
fn main_title(int page):string {
    if page == access_at && !granted { return words.t('Grant Access') }
    if page == ready_at { return words.t('Get Started') }
    return words.t('Next')
}

fn primary() {
    if confirmed > 0.0 { return }
    if step == access_at && !granted { mac.open(str.cat(mac.PANES, 'com.apple.preference.security?Privacy_Accessibility')) } else if step == ready_at { over = true } else { turn_to(step + 1) }
}

fn under_pointer(ptr<core.ui_core_t> ui, f32 w) { ink.round(ui, 4.0, 4.0, w - 8.0, 28.0, 14.0, ink.fade(ink.row_hover(), light)) }

fn back_width():f32 { return 12.0 + ink.symbol_pic('chevron.left', 12.0, 500, 0, 0.0, ink.label()).width + 6.0 + ink.width(words.t('Back'), 12.0, 500) + 12.0 }

fn draw_back(ptr<core.ui_core_t> ui) {
    under_pointer(ui, back_width())
    var p = ink.symbol_pic('chevron.left', 12.0, 500, 0, 0.0, ink.label())
    ink.put(ui, p, 12.0, ink.half(18.0 - p.height / 2.0))
    ink.text(ui, 18.0 + p.width, 10.5, words.t('Back'), 12.0, 500, ink.label())
}

fn skip_width():f32 { return 24.0 + ink.width(words.t('Skip'), 12.0, 500) }

fn draw_skip(ptr<core.ui_core_t> ui) {
    under_pointer(ui, skip_width())
    ink.text(ui, 12.0, 10.5, words.t('Skip'), 12.0, 500, ink.label())
}

// The last button goes with the turn of the page: what it says on `main_page`, and `main_far` of the way to what it says on the next.
int main_page = 0
f32 main_far = 0.0

fn main_width(int page):f32 { return 24.0 + ink.width(main_title(page), 12.0, 500) + 6.0 + RETURN }

fn main_now():f32 {
    var w = main_width(main_page)
    if main_far == 0.0 { return w }
    return w + (main_width(main_page + 1) - w) * main_far
}

fn says_faint(ptr<core.ui_core_t> ui, string says, f32 much) {
    ui.stack().absolute().left(0.0).top(0.0).opacity(much).children(fn(ptr<core.ui_core_t> ui) { ink.text(ui, 12.0, 10.5, says, 12.0, 500, 0xffffffff) })
}

fn draw_main(ptr<core.ui_core_t> ui) {
    var w = main_now()
    under_pointer(ui, w)
    var says = main_title(main_page)
    if main_far > 0.0 && main_title(main_page + 1) != says {
        says_faint(ui, says, 1.0 - main_far)
        says_faint(ui, main_title(main_page + 1), main_far)
    } else { ink.text(ui, 12.0, 10.5, says, 12.0, 500, 0xffffffff) }
    pal.border(ui, w - 12.0 - RETURN, 9.0, RETURN, RETURN, 6.0, 1.0, 0x73ffffff)
    ink.center(ui, w - 12.0 - RETURN / 2.0, 12.5, '↵', 10.0, 400, 0xffffffff)
}

// A button on glass, which comes and goes with its page. Gives whether it was clicked.
fn button(ptr<core.ui_core_t> ui, ptr<glass.part_t> part, int id, f32 x, f32 w, f32 there, u64 key):bool {
    if there == 0.0 {
        part.hide()
        return false
    }
    light = motion.hover(id, pal.over(x, BUTTONS, w, 36.0))
    if !mac.GLASS {
        // What the glass is there.
        ui.stack().absolute().left(x).top(BUTTONS).w_px(w).h_px(36.0).opacity(there).children(fn(ptr<core.ui_core_t> ui) {
            glass.sheet(ui, 0.0, 0.0, w, 36.0, 18.0, part == main_part ? ink.brand() : ink.surface())
            part.draw(ui)
        })
        return pal.tapped(id, x, BUTTONS, w, 36.0) && confirmed == 0.0
    }
    part.show(key << 8 | ((light * 100.0) as u64) << 1 | (ink.dark ? 1 : 0), x, BUTTONS, w, 36.0, 18.0)
    mac.glass_pop(part.slot as i32, 1.0, there, x, BUTTONS)
    return pal.tapped(id, x, BUTTONS, w, 36.0) && confirmed == 0.0
}

fn dots(ptr<core.ui_core_t> ui, f32 at) {
    f32 x = MID - 22.0 + 6.0 * (3 - steps) as f32
    var i = 0
    for i < steps {
        var much = shown_of(i, at)
        f32 w = 6.0 + 14.0 * much
        var shadow = core.box_shadow_new(8.0 + 4.0 * much, ink.color(ink.fade(ink.brand(), 0.22 + 0.5 * much)))
        ui.stack().absolute().left(x).top(435.0).w_px(w).h_px(4.0).rounded(2.0).bg(ink.color(ink.toward(ink.dot(), ink.brand(), much))).box_shadow(shadow).show()
        x += w + 6.0
        i += 1
    }
}

fn buttons(ptr<core.ui_core_t> ui, f32 at) {
    ink.round(ui, 0.0, PAGE, pal.W, 0.5, 0.0, ink.divider())
    dots(ui, at)
    if button(ui, back_part, 1, 20.0, back_width(), 1.0 - shown_of(WELCOME, at), words.chinese ? 1 : 0) {
        turn_to(step - 1)
        return
    }
    // It stays where its own page has it.
    f32 there = 0.0
    if !granted { there = shown_of(access_at, at) }
    var skip_w = skip_width()
    if button(ui, skip_part, 2, pal.W - 20.0 - main_width(access_at) - 12.0 - skip_w, skip_w, there, words.chinese ? 1 : 0) {
        turn_to(step + 1)
        return
    }
    main_page = at as int
    main_far = at - main_page as f32
    var w = main_now()
    if button(ui, main_part, 3, pal.W - 20.0 - w, w, 1.0, str.hash(main_title(main_page)) ^ ((main_far * 1000.0) as u64)) { primary() }
    mac.glass_tint(main_part.slot as i32, ink.brand())
}

// --- the window -------------------------------------------------------------------------------------------------------------

pub type welcome_t:core.app_t = struct {
    bool ready
}

// Where the window has no title bar: what closes it, as in those of the system.
fn cross(ptr<core.ui_core_t> ui) {
    f32 w = 46.0
    var on = pal.over(pal.W - w, 0.0, w, 32.0)
    if on { ui.stack().absolute().left(0.0).top(0.0).w_px(pal.W).h_px(pal.H).rounded(mac.corner(0.0)).overflow_hidden().children(fn(ptr<core.ui_core_t> ui) { ink.round(ui, pal.W - w, 0.0, w, 32.0, 0.0, 0xffc42b1c) }) }
    ink.symbol(ui, pal.W - w, 0.0, w, 32.0, 'xmark', 8.5, 400, on ? 0xffffffff : ink.label())
    if pal.tapped(4, pal.W - w, 0.0, w, 32.0) { over = true }
}

fn page(ptr<core.ui_core_t> ui, int which, f32 x, f32 much) {
    aside = x
    ui.stack().absolute().left(x).top(0.0).w_px(pal.W).h_px(PAGE).opacity(much).children(fn(ptr<core.ui_core_t> ui) {
        if which == WELCOME { welcome(ui) } else if which == access_at { access(ui) } else { ready(ui) }
    })
}

fn key(core.shortcut_t s) {
    var m = s.mods
    if s.key.kind != 0 {
        if s.key.named == core.KEY_ENTER { primary() }
        return
    }
    if !m.cmd || m.ctrl || m.alt || m.shift { return }
    if s.key.ch == 119 { over = true } else if s.key.ch == 113 { mac.tell('end') }
}

fn text(string s) {}

pub fn welcome_t.ui(*self, ptr<core.ui_core_t> ui) {
    str.next_frame()
    ink.next_frame()
    pal.next_due = 0.0
    pal.moving = false
    pal.again = false
    pal.point(&ui.ctx.input)
    pal.keys(&ui.ctx.input, &pal.query, key, text)
    if !mac.GLASS { behind(ui) }
    // The pages stand beside each other. The welcome is drawn first: what dissolves the ends of its rows would do that to others too.
    var at = turning.smooth(step as f32, 0.28)
    for i in 0..steps {
        var much = shown_of(i, at)
        if much > 0.0 { page(ui, i, 48.0 * (i as f32 - at), much) }
    }
    buttons(ui, at)
    if mac.FRAMED { cross(ui) }
    if step == access_at { pal.due(1.0) }
    if confirmed > 0.0 {
        f64 rest = 0.44
        if !motion.on { rest = 0.0 }
        if pal.now >= confirmed + rest { over = true } else { pal.due(confirmed + rest - pal.now) }
    }
    if pal.pressed && pal.idle() { mac.panel_drag() }
    pal.next_frame()
}

// --- the loop ---------------------------------------------------------------------------------------------------------------

int applied = 0

fn look() {
    mac.look(store.num('look', 0) as i32)
    ink.look()
    pal.again = true
}

fn apply() {
    applied = store.version
    motion.on = store.on('motion', true) && !mac.still()
    mac.panel_follow(store.on('cursor.screen', true))
    look()
    words.choose(store.get('language'))
    mac.window_name(words.t('Welcome to Nacoo'))
}

// The window is there, and the program goes on: it did not end before the guide did.
bool opened = false
bool ended = false

fn happened(int what, int value, string text) {
    pal.again = true
    if what == mac.APPS { items.build() } else if what == mac.LOOK { look() } else if what == mac.KEY { typed(value) } else if what == mac.TOLD {
        if text == 'settings' {
            store.read()
            refresh()
        } else if text == 'held' { refresh() } else if text == 'guide' && opened { mac.panel_show() } else if text == 'quit' {
            ended = true
            over = true
        }
    }
}

fn part(int slot, glass.draw_t draw):ptr<glass.part_t> { return ac.new(glass.part_t{slot: slot, draw: draw}) }

#inline never
pub fn run() {
    if !mac.can('permissions') {
        access_at = -1
        ready_at = 1
        steps = 2
    }
    back_part = part(0, draw_back)
    skip_part = part(1, draw_skip)
    main_part = part(3, draw_main)
    entries.start()
    shown = vec<string>.alloc(&ac.heap, '', 0)
    // The symbols of the settings' pages, the commands and some of what the system can be asked to do.
    [string; 26] all = ['list.clipboard.fill', 'face.smiling.inverse', 'doc.text.magnifyingglass', 'plus.forwardslash.minus', 'square.grid.2x2.fill', 'gearshape.fill', 'lock.fill', 'moon.zzz.fill', 'playpause.fill', 'speaker.wave.2.fill', 'mic.slash.fill', 'circle.lefthalf.filled', 'trash.fill', 'terminal.fill', 'bolt.fill', 'arrow.right.doc.on.clipboard', 'macwindow.on.rectangle', 'display', 'squares.leading.rectangle.fill', 'eye.circle.fill', 'eject.fill', 'bell.slash.fill', 'arrow.turn.down.right', 'keyboard', 'lock.shield.fill', 'power']
    for i in 0..26 { shown.push(all[i]) }
    items.everything = true
    words.choose(store.get('language'))
    if mac.scan(store.lines(store.list('scopes', mac.SCOPES))) { items.build() }
    mac.app(2)
    core.platform_native_pump()
    var s = welcome_t{}
    var nat = pal.window(core.app_runner_app_for(&s), pal.W, pal.H, true, null)
    if !nat.has_window || !mac.guide(nat.handle, 'Nacoo', pal.W, pal.H) {
        println(mac.NO_WINDOWS)
        return
    }
    nat.view_unhide()
    nat.window_visible = true
    apply()
    granted = mac.allowed(0, false)
    login = mac.login_item(-1)
    began = pal.seconds() + 3600.0
    nat.runner.start()
    f64 wake = 0.0
    for nat.runner.running && nat.runner.window_open {
        var p = mac.pool()
        pal.now = pal.seconds()
        var due = pal.again || (wake > 0.0 && pal.now >= wake)
        if mac.pump(nat) > 0 { due = true }
        var e = mac.next()
        for e[0] != mac.NONE {
            happened(e[0], e[1], e[2])
            e = mac.next()
        }
        if store.version != applied { apply() }
        if step == access_at {
            var now = mac.allowed(0, false)
            if now != granted {
                granted = now
                pal.again = true
            }
        }
        if front != nat.runner.window_focused {
            front = !front
            pal.again = true
        }
        if due || pal.again {
            mac.together(0)
            nat.runner.ui.ctx.repaint = true
            var out = nat.frame_step(pal.now)
            nat.apply_frame_output(&out)
            mac.flush()
            wake = pal.next_due
            if wake == 0.0 || (out.has_wake && out.wake < wake) { wake = out.wake }
            if out.repaint { pal.again = true }
            if pal.moving { mac.next_picture() }
            if !opened {
                opened = true
                began = pal.now + (mac.guide_open(store.on('motion', true), MID, MARK_TOP + MARK / 2.0, MARK) as f64)
                pal.again = true
            }
        }
        if over { break }
        // Behind the drawing, in which the page turns.
        listen()
        var until = pal.now + 3600.0
        if pal.again || store.version != applied { until = pal.now } else if wake > 0.0 { until = wake }
        var at = nat.poll(pal.now)
        if at[0] && at[1] < until { until = at[1] }
        var ms = (until - pal.seconds()) * 1000.0 + 1.0
        if ms < 0.0 || until <= pal.now { ms = 0.0 }
        nat.wait_native_events(ms as i32)
        mac.drain(p)
    }
    listen()
    if ended { return }
    str.write_file(store.path(SEEN), ''.ref(), 0)
    mac.tell('guided')
}
