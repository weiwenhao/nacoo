// entries.x: the settings' lists of what the launcher finds, each with its alias, its shortcut and whether it shows
import allocator as ac
import cpui.src.core
import cpui.src.render
import nacoo.src.form
import nacoo.src.glass
import nacoo.src.ink
import nacoo.src.items
import nacoo.src.mac
import nacoo.src.motion
import nacoo.src.pal
import nacoo.src.rank
import nacoo.src.store
import nacoo.src.str
import nacoo.src.words

// The list on the page, narrowed to what the filter says; worked out again when one of the two has changed.
vec<int> shown = []
int shown_kind = -1
int shown_at = 0
int shown_store = 0
string shown_for = ''

pub fn start() {
    shown = vec<int>.alloc(&ac.heap, 0, 0)
    bubble = ac.new(glass.part_t{slot: 1, draw: draw_bubble})
}

// The rows of one kind; the commands of a feature are on that feature's page.
pub fn of_kind(ptr<core.ui_core_t> ui, int kind, string empty) {
    if kind != shown_kind || items.version != shown_at || store.version != shown_store || form.filter.text != shown_for {
        shown_kind = kind
        shown_at = items.version
        shown_store = store.version
        str.assign(&shown_for, form.filter.text)
        rank.filter(shown_for, kind, &shown)
    }
    var some = false
    var i = 0
    for i < shown.len() {
        if kind != items.COMMAND || items.owner(items.all[shown[i]].id).len() == 0 {
            row(ui, &items.all[shown[i]])
            some = true
        }
        i += 1
    }
    if some { return }
    if shown_for.len() == 0 { form.note(ui, words.t(empty)) } else { form.note(ui, words.tf('No matches for “%@”.', shown_for)) }
}

pub fn of_feature(ptr<core.ui_core_t> ui, string feature) {
    form.section(ui, 'Commands')
    var i = 0
    for i < items.all.len() {
        var e = &items.all[i]
        if e.kind == items.COMMAND && items.owner(e.id) == feature { row(ui, e) }
        i += 1
    }
}

// What to say of a command that has a shortcut but does not show.
fn status(ptr<items.entry_t> e):string {
    if e.kind != items.COMMAND || store.get(str.cat('hotkey.', e.key)).len() == 0 { return '' }
    var of = items.owner(e.id)
    if (of.len() == 0 && !store.on('show.commands', true)) || (of.len() > 0 && !store.on(of, of != 'files')) { return words.t('Shortcut saved while this feature is off.') }
    if store.has('hidden', e.key) { return words.t('Hidden from search · Shortcut still works') }
    return ''
}

fn row(ptr<core.ui_core_t> ui, ptr<items.entry_t> e) {
    var more = status(e)
    f32 tall = 45.0
    if more.len() > 0 { tall = 51.0 }
    if !form.row(tall) { return }
    ink.put(ui, items.icon(e, 25.0), form.IN, ink.half(form.y + (tall - 25.0) / 2.0))
    var hidden = store.has('hidden', e.key)
    var x = form.end - 16.0
    if form.check(ui, 1, x, !hidden) { store.list_set('hidden', e.key, !hidden) }
    var top = ink.half(form.y + (tall - 24.0) / 2.0)
    if e.id != 'command:quit' {
        x -= 10.0 + mac.FIELD
        recorder(ui, 2, str.cat('hotkey.', e.key), x, top)
    }
    x -= 10.0 + mac.FIELD
    if hidden {
        ui.stack().absolute().left(0.0).top(0.0).w_px(form.wide).h_px(form.high).opacity(0.45).children(fn(ptr<core.ui_core_t> ui) { box(ui, x, top, words.t('Add Alias')) })
    } else { alias(ui, e.key, x, top) }
    f32 left = form.IN + 35.0
    if more.len() == 0 {
        form.title(ui, left, e.name, x - left - 10.0)
        return
    }
    ink.cut(ui, left, form.y + 10.5, x - left - 10.0, e.name, 13.0, 400, ink.label())
    ink.cut(ui, left, form.y + 28.0, x - left - 10.0, more, 10.0, 400, ink.label2())
}

// --- aliases ----------------------------------------------------------------------------------------------------------------

fn box(ptr<core.ui_core_t> ui, f32 x, f32 top, string prompt) {
    ink.round(ui, x, top, mac.FIELD, 24.0, 6.0, ink.box())
    pal.outline(ui, x, top, mac.FIELD, 24.0, 6.0, ink.stroke())
    ink.text(ui, x + 7.0, top + 5.5, prompt, 10.0, 400, ink.secondary())
}

// The entry whose alias is being typed.
string named = ''

fn keep_alias() {
    store.put(str.cat('alias.', named), str.trim(form.draft.text))
    str.assign(&named, '')
}

fn alias(ptr<core.ui_core_t> ui, string key, f32 x, f32 top) {
    var who = str.cat('alias.', key)
    var on = form.typing == who
    var s = store.get(who)
    if on { s = form.draft.text }
    if !on && pal.pressed && form.over(x, top, mac.FIELD - 20.0, 24.0) {
        form.left()
        form.draft.write(s)
        str.assign(&named, key)
        form.enter(who, &form.draft, keep_alias)
        on = true
    }
    if s.len() == 0 { box(ui, x, top, words.t('Add Alias')) } else { box(ui, x, top, '') }
    f32 w = mac.FIELD - 14.0
    if s.len() > 0 { w -= 15.0 }
    if on { form.text(ui, 4, who, &form.draft, x + 7.0, top + 5.0, w, 11.0, keep_alias) } else { ink.cut(ui, x + 7.0, top + 5.0, w, s, 11.0, 400, ink.label()) }
    if s.len() > 0 && form.mini(ui, 5, x + mac.FIELD - 24.5, top, 'xmark.circle.fill', 11.0, 400, ink.label3()) {
        if on {
            form.draft.write('')
            form.left()
        }
        store.put(who, '')
    }
}

// Esc: what was typed is not kept.
pub fn forget_alias():bool {
    if named.len() == 0 { return false }
    form.draft.write(store.get(str.cat('alias.', named)))
    form.left()
    return true
}

// --- shortcuts --------------------------------------------------------------------------------------------------------------

// The setting whose shortcut is being recorded, '' for none, and where its field is.
pub string recording = ''
f32 field_x = 0.0
f32 field_y = 0.0
bool field_seen = false
// The modifiers that are down, and the shortcut that somebody else has, until when it is told.
int held = 0
int taken = -1
string taken_by = ''
f64 taken_end = 0.0

pub fn shortcut(string key):string {
    var s = store.get(key)
    if s.len() == 0 && key == 'hotkey.launcher' { return mac.USUAL }
    if s == '-' { return '' }
    return s
}

fn record(string key) {
    form.left()
    stop()
    str.assign(&recording, key)
    mac.record(1)
    pal.again = true
}

pub fn stop() {
    if recording.len() == 0 { return }
    str.assign(&recording, '')
    held = 0
    taken = -1
    mac.record(0)
    pal.again = true
}

// The launcher's has a usual one, so that none is a value of its own.
fn forget(string key) {
    if key == 'hotkey.launcher' { store.put(key, '-') } else { store.put(key, '') }
}

// Who but the setting `of` has the shortcut `s` already.
pub fn owner(string s, string of):string {
    if of != 'hotkey.launcher' && shortcut('hotkey.launcher') == s { return words.t('Show Launcher') }
    var name = ''
    var keys = store.keys('hotkey.')
    var i = 0
    for i < keys.len() && name.len() == 0 {
        if keys[i] != of && store.get(keys[i]) == s {
            var at = items.by_key(str.sub(keys[i], 7, keys[i].len()))
            if at >= 0 { name = items.all[at].name }
        }
        i += 1
    }
    keys.deinit()
    return name
}

// A letter alone, or with ⇧, is for typing.
pub fn binds(int code, int mods):bool {
    // F too: F1 is the shortest name of a function key
    var name = mac.key_name(code)
    return (mods & (mac.CMD | mac.OPT | mac.CTRL)) != 0 || (name.len() > 1 && str.starts(name, 'F'))
}

// A key while a shortcut is recorded: its code, and the modifiers over 16 bits.
pub fn pressed(int value) {
    if recording.len() == 0 { return }
    var code = value & 0xffff
    var mods = value >> 16
    pal.again = true
    if code == 0xffff {
        held = mods
        return
    }
    if mods == 0 && code == 53 {
        stop()
        return
    }
    if mods == 0 && (code == 51 || code == 117) {
        forget(recording)
        stop()
        return
    }
    if !binds(code, mods) { return }
    var s = str.cat3(str.of(code), '|', str.of(mods))
    var by = owner(s, recording)
    if by.len() > 0 {
        taken = value
        str.assign(&taken_by, by)
        taken_end = pal.now + 1.5
        return
    }
    store.put(recording, s)
    stop()
}

pub fn keys_of(string s):string {
    var bar = str.find(s, '|', 0)
    if bar < 0 { return '' }
    return pal.key_words(str.number(s), str.number(str.sub(s, bar + 1, s.len())))
}

// The field that shows the shortcut of the setting `key` and records another one.
pub fn recorder(ptr<core.ui_core_t> ui, int part, string key, f32 x, f32 top) {
    if !mac.can('hotkeys') {
        binding(ui, part, str.sub(key, 7, key.len()), x, top)
        return
    }
    var on = recording == key
    var s = shortcut(key)
    var hover = form.over(x, top, mac.FIELD, 24.0)
    if s.len() == 0 {
        if on { box(ui, x, top, words.t('Waiting for a shortcut…')) } else { box(ui, x, top, words.t('Record Hotkey')) }
    } else {
        box(ui, x, top, '')
        caps(ui, x + mac.FIELD / 2.0 - mac.CROSS, top + 4.0, keys_of(s))
        var c = ink.fade(ink.label3(), form.hover(part, hover))
        if form.mini(ui, part + 1, x + mac.FIELD - 24.5, top, 'xmark.circle.fill', 11.0, 400, c) && hover {
            forget(key)
            return
        }
    }
    if form.tapped(part, x, top, mac.FIELD, 24.0) {
        if on { stop() } else { record(key) }
    }
    if recording == key {
        field_x = x
        field_y = top
        field_seen = true
    }
}

// Where only the desktop's own settings bind keys: copies the command for them.
fn binding(ptr<core.ui_core_t> ui, int part, string key, f32 x, f32 top) {
    var what = 'Copy Command'
    if copied == key && pal.now < copied_end { what = 'Command Copied' }
    box(ui, x, top, words.t(what))
    if !form.tapped(part, x, top, mac.FIELD, 24.0) { return }
    var command = 'nacoo --toggle'
    if key != 'launcher' { command = str.cat3(command, ' ', key) }
    mac.clip_text(command)
    str.assign(&copied, key)
    copied_end = pal.now + 1.5
}

string copied = ''
f64 copied_end = 0.0

// Caps of 16 points, `mid` their middle.
fn caps(ptr<core.ui_core_t> ui, f32 mid, f32 top, string keys) {
    f32 all = -4.0
    var i = 0
    for i < keys.len() {
        var n = pal.piece(keys, i)
        all += cap_width(mac.cap(str.sub(keys, i, i + n))) + 4.0
        i += n
    }
    var x = ink.half(mid - all / 2.0)
    i = 0
    for i < keys.len() {
        var n = pal.piece(keys, i)
        var s = mac.cap(str.sub(keys, i, i + n))
        var w = cap_width(s)
        ink.round(ui, x, top, w, 16.0, 4.0, ink.shade(0.08))
        ink.center(ui, x + w / 2.0, top + 1.5, s, 10.0, 400, ink.label2())
        x += w + 4.0
        i += n
    }
}

fn cap_width(string s):f32 {
    var w = ink.width(s, 10.0, 400) + 8.0
    if w < 16.0 { return 16.0 }
    return w
}

// --- the bubble at the field that records -----------------------------------------------------------------------------------

const BUBBLE_W = 176.0
const BUBBLE_H = 89.0
const TIP = 7.0

ptr<glass.part_t> bubble = null
// It is over the field, when there is room: where it is, and its pointer. It grows out of that end.
bool above = true
f32 bubble_x = 0.0
f32 bubble_y = 0.0
f32 tip_x = 0.0
motion.value_t grown = motion.value_t{}

// Before a frame.
pub fn look() {
    field_seen = false
    if pal.now < copied_end { pal.due(copied_end - pal.now) }
    if taken >= 0 {
        if pal.now >= taken_end { taken = -1 } else { pal.due(taken_end - pal.now) }
    }
}

// After the page is drawn: a field that is gone from it, or a press beside it, ends the recording.
pub fn show(ptr<core.ui_core_t> ui) {
    if recording.len() > 0 && (!field_seen || (pal.pressed && !pal.over(field_x, field_y, mac.FIELD, 24.0))) { stop() }
    if recording.len() > 0 {
        above = field_y - form.BAR >= BUBBLE_H + TIP + 6.0
        tip_x = field_x + mac.FIELD / 2.0
        bubble_x = tip_x - BUBBLE_W / 2.0
        var most = form.wide - 4.0 - BUBBLE_W
        if bubble_x > most { bubble_x = most }
        bubble_y = field_y + 24.0 + 6.0 + TIP
        if above { bubble_y = field_y - 6.0 - TIP - BUBBLE_H }
    }
    var much = grown.appear(recording.len() > 0)
    if recording.len() == 0 && !grown.moving {
        bubble.hide()
        return
    }
    var end = bubble_y - TIP
    if above { end = bubble_y + BUBBLE_H + TIP }
    tip(ui, end, much)
    bubble.show(str.hash(taken_by) ^ ((taken as u64) << 8 | (held as u64) << 1), bubble_x, bubble_y, BUBBLE_W, BUBBLE_H, 16.0)
    if !mac.GLASS { ui.stack().absolute().left(0.0).top(0.0).w_px(form.wide).h_px(form.high).opacity(much).children(fn(ptr<core.ui_core_t> ui) { bubble.over(ui) }) }
    mac.glass_pop(bubble.slot as i32, 0.5 + 0.5 * much, much, bubble_x + BUBBLE_W / 2.0, end)
}

// The glass has round corners only, so its pointer is drawn below it, in its color: 15 wide, 7 high, its end round by 2.5.
fn tip(ptr<core.ui_core_t> ui, f32 end, f32 much) {
    var by = 0.5 + 0.5 * much
    var mid = bubble_x + BUBBLE_W / 2.0
    var x = mid + (tip_x - mid) * by
    var top = end
    f32 y0 = (TIP + 0.5) * by
    f32 y1 = 0.0
    if above {
        top = end - y0
        y1 = y0
        y0 = 0.0
    }
    ink.paint(ui, x - 8.0, top, 16.0, TIP + 1.0, fn(ptr<core.painter_t> p) {
        var near = y1 + (y0 - y1) * 0.23
        var path = render.path_new()
        path.move_to(8.0 - 7.5 * by, y0)
        path.line_to(8.0 - 1.7 * by, near)
        path.quad_to(8.0, y1, 8.0 + 1.7 * by, near)
        path.line_to(8.0 + 7.5 * by, y0)
        path.close()
        p.fill_path(path, render.FILL_RULE_NON_ZERO, ink.color(ink.fade(ink.bubble(), much)))
    })
}

fn draw_bubble(ptr<core.ui_core_t> ui) {
    var keys = '⌥A'
    var text = words.t('Type a shortcut')
    var c = ink.secondary()
    f32 much = 1.0
    if taken >= 0 {
        keys = pal.key_words(taken & 0xffff, taken >> 16)
        text = taken_by
        c = ink.orange()
    } else if held > 0 {
        keys = pal.key_words(-1, held)
        text = words.t('Press another key')
    } else { much = 0.5 }
    ui.stack().absolute().left(0.0).top(0.0).w_px(BUBBLE_W).h_px(BUBBLE_H).opacity(much).children(fn(ptr<core.ui_core_t> ui) { heroes(ui, keys) })
    var p = ink.para_pic(text, 10.0, 500, mac.CENTER, BUBBLE_W - 16.0, 2, 13.0, c)
    ink.put(ui, p, 8.0, ink.half(51.5 + (28.0 - p.height) / 2.0))
    ui.stack().absolute().left(0.0).top(0.0).w_px(BUBBLE_W).h_px(BUBBLE_H).opacity(0.7).children(fn(ptr<core.ui_core_t> ui) {
        var w = ink.width(words.t('esc'), 10.0, 500) + 8.0
        ink.round(ui, 8.0, 6.0, w, 15.0, 6.0, ink.surface())
        ink.text(ui, 12.0, 7.0, words.t('esc'), 10.0, 500, ink.secondary())
    })
}

fn heroes(ptr<core.ui_core_t> ui, string keys) {
    f32 all = -6.0
    var i = 0
    for i < keys.len() {
        var n = pal.piece(keys, i)
        all += hero_width(mac.cap(str.sub(keys, i, i + n))) + 6.0
        i += n
    }
    var x = ink.half((BUBBLE_W - all) / 2.0)
    i = 0
    for i < keys.len() {
        var n = pal.piece(keys, i)
        var s = mac.cap(str.sub(keys, i, i + n))
        var w = hero_width(s)
        ink.round(ui, x, 23.5, w, 22.0, 6.0, ink.surface())
        ink.center(ui, x + w / 2.0, 26.5, s, 13.0, 400, ink.secondary())
        x += w + 6.0
        i += n
    }
}

fn hero_width(string s):f32 {
    var w = ink.width(s, 13.0, 400) + 8.0
    if w < 22.0 { return 22.0 }
    return w
}
