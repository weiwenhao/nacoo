#!target linux
mod mac

// linux_hotkeys.x: shortcuts that work everywhere, from the desktop's portal (org.freedesktop.portal.GlobalShortcuts), and a shortcut
// that is recorded. The desktop asks the user, may give other keys than those wished for, and keeps them under the ids given here
import allocator as ac
import cpui.src.core
import nacoo.src.str

// The desktop shows a shortcut with its name.
pub const HOTKEY_NAMES = true

const SHORTCUTS = 'org.freedesktop.portal.GlobalShortcuts'

// The named keys: the engine's, the code that stands for it in the settings (the Mac's), what is on its cap, and its name in XKB. Other keys
// have their character, from CHARACTERS on.
const NAMED = '18 49 Space space|16 36 ↵ Return|17 48 ⇥ Tab|19 53 Esc Escape|0 51 ⌫ BackSpace|1 117 ⌦ Delete|2 114 Ins Insert|14 115 Home Home|15 119 End End|20 116 PgUp Page_Up|21 121 PgDn Page_Down|3 123 ← Left|4 124 → Right|6 125 ↓ Down|5 126 ↑ Up|22 122 F1 F1|23 120 F2 F2|24 99 F3 F3|25 118 F4 F4|26 96 F5 F5|27 97 F6 F6|28 98 F7 F7|29 100 F8 F8|30 101 F9 F9|31 109 F10 F10|32 103 F11 F11|33 111 F12 F12'
const CHARACTERS = 0x400
// The characters whose name in XKB is not the character.
const SIGNS = '- minus|= equal|[ bracketleft|] bracketright|\\ backslash|; semicolon|\' apostrophe|, comma|. period|/ slash|` grave'

// The word `give` of the line of `table` whose word `by` is `what`, '' when there is none.
fn looked_up(string table, int by, string what, int give):string {
    var lines = str.split(table, 124)
    var out = ''
    var i = 0
    for i < lines.len() && out.len() == 0 {
        var parts = str.split(lines[i], 32)
        if parts[by] == what { out = parts[give] }
        parts.deinit()
        i += 1
    }
    lines.deinit()
    return out
}

fn character(int code):string {
    var o = str.buf()
    core.text_edit_push_cp(&o.b, code - CHARACTERS)
    return o.done()
}

pub fn key_name(int code):string {
    if code < 0 { return '' }
    if code < CHARACTERS { return looked_up(NAMED, 1, str.of(code), 2) }
    return str.capital(character(code))
}

// A shortcut as the portal's shortcuts specification writes it, such as LOGO+space.
fn trigger(int code, int mods):string {
    var o = str.buf()
    if (mods & CTRL) != 0 { o.add('CTRL+') }
    if (mods & OPT) != 0 { o.add('ALT+') }
    if (mods & SHIFT) != 0 { o.add('SHIFT+') }
    if (mods & CMD) != 0 { o.add('LOGO+') }
    if code < CHARACTERS { o.add(looked_up(NAMED, 1, str.of(code), 3)) } else {
        var c = character(code)
        var name = looked_up(SIGNS, 0, c, 1)
        if name.len() > 0 { o.add(name) } else { o.add(c) }
    }
    return o.done()
}

// --- a shortcut that is recorded --------------------------------------------------------------------------------------------

bool recording = false

pub fn record(i32 on) { recording = on != 0 }

// Whether the event was for the shortcut. What a key types is not typed.
fn recorded(core.platform_native_event_t e):bool {
    if !recording { return false }
    if e.kind == core.PLATFORM_NATIVE_EVENT_CHAR { return true }
    if e.kind != core.PLATFORM_NATIVE_EVENT_SHORTCUT { return false }
    var code = CHARACTERS + e.a as int
    if e.b == 1 { code = str.number(looked_up(NAMED, 0, str.of(e.a as int), 1)) }
    var held = e.wparam as int
    var mods = 0
    if (held & core.PLATFORM_MOD_CMD) != 0 { mods = mods | CMD }
    if (held & core.PLATFORM_MOD_SHIFT) != 0 { mods = mods | SHIFT }
    if (held & core.PLATFORM_MOD_ALT) != 0 { mods = mods | OPT }
    if (held & core.PLATFORM_MOD_CTRL) != 0 { mods = mods | CTRL }
    post(KEY, code | mods << 16, '')
    return true
}

// --- the shortcuts in force -------------------------------------------------------------------------------------------------

type hotkey_t = struct {
    int id
    string key
    string trigger
    string name
}

vec<hotkey_t> hotkeys = []
bool to_bind = false
// What was bound last, and how often.
u64 bound = 0
int binds = 0
// The portal's session, the request it was asked with, and the portal's own name on the bus: another program can send signals too.
string shortcuts_session = ''
string shortcuts_request = ''
string shortcuts_portal = ''

// `code` < 0 takes the shortcut `id` away. `key` tells it from the others for as long as the desktop keeps it.
pub fn hotkey(int id, int code, int mods, string key, string name):bool {
    if !can('hotkeys') { return false }
    if hotkeys.cap() == 0 { hotkeys = vec<hotkey_t>.alloc(&ac.heap, hotkey_t{key: '', trigger: '', name: ''}, 0) }
    var i = 0
    for i < hotkeys.len() {
        if hotkeys[i].id == id {
            str.drop(&hotkeys[i].key)
            str.drop(&hotkeys[i].trigger)
            str.drop(&hotkeys[i].name)
            str.remove<hotkey_t>(&hotkeys, i)
        } else { i += 1 }
    }
    if code >= 0 { hotkeys.push(hotkey_t{id: id, key: str.keep(key), trigger: str.keep(trigger(code, mods)), name: str.keep(name)}) }
    // They come one after the other, and a session binds only once.
    if !to_bind {
        to_bind = true
        after(200, bind_hotkeys)
    }
    return true
}

// The start of an array of the options of a call to the portal, with the token of the request that it makes.
fn portal_options(ptr<vec<u8>> body):int {
    var options = core.dbus_array_begin(body, 8)
    core.dbus_put_entry(body, 'handle_token', 's')
    core.dbus_put_text(body, str.cat('nacoo', str.of(binds)))
    return options
}

fn bind_hotkeys() {
    to_bind = false
    var sum = 0 as u64
    var i = 0
    for i < hotkeys.len() {
        sum = sum * 31 + str.hash(str.cat3(hotkeys[i].key, ' ', str.cat3(hotkeys[i].trigger, ' ', hotkeys[i].name)))
        i += 1
    }
    if sum == bound { return }
    bound = sum
    binds += 1
    if shortcuts_session.len() > 0 {
        session.call(PORTAL, shortcuts_session, 'org.freedesktop.portal.Session', 'Close', '', nothing(), unheard)
        str.assign(&shortcuts_session, '')
    }
    if hotkeys.len() == 0 { return }
    if binds == 1 {
        session.call('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'AddMatch', 's', words_of("type='signal',sender='org.freedesktop.portal.Desktop',interface='org.freedesktop.portal.Request',member='Response'", ''), unheard)
        session.call('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'AddMatch', 's', words_of("type='signal',sender='org.freedesktop.portal.Desktop',interface='org.freedesktop.portal.GlobalShortcuts',member='Activated'", ''), unheard)
    }
    var body = nothing()
    var options = portal_options(&body)
    core.dbus_put_entry(&body, 'session_handle_token', 's')
    core.dbus_put_text(&body, str.cat('nacoo', str.of(binds)))
    core.dbus_array_end(&body, options, 8)
    if !session.call(PORTAL, PORTAL_PATH, SHORTCUTS, 'CreateSession', 'a{sv}', body, session_asked) { not_bound('D-Bus is not running.') }
}

fn not_bound(string why) { post(UNBOUND, 0, why) }
fn binding(bool ok, ptr<core.dbus_message_t> m) { if !ok { not_bound(text_of(&m.body)) } }

// The answer names the request, whose signal brings the session.
fn session_asked(bool ok, ptr<core.dbus_message_t> m) {
    if !ok {
        binding(ok, m)
        return
    }
    str.assign(&shortcuts_portal, m.sender)
    take_text(&m.body, &shortcuts_request)
}

// A request ended, of those that are ours only the session's matters.
fn request_ended(ptr<core.dbus_message_t> m) {
    if m.path != shortcuts_request || m.sender != shortcuts_portal { return }
    str.assign(&shortcuts_request, '')
    var status = m.body.word()
    if status != 0 {
        not_bound(str.cat('The portal gave no session: ', str.of(status)))
        return
    }
    var r = &m.body
    var end = r.array(8)
    for r.at < end && !r.bad {
        r.align(8)
        var key = text_of(r)
        var kind = r.signature()
        if key == 'session_handle' && kind == 's' { take_text(r, &shortcuts_session) } else { r.skip(kind) }
        kind.deinit()
    }
    if shortcuts_session.len() == 0 { return }
    var body = nothing()
    core.dbus_put_text(&body, shortcuts_session)
    var all = core.dbus_array_begin(&body, 8)
    var i = 0
    for i < hotkeys.len() {
        core.dbus_align(&body, 8)
        core.dbus_put_text(&body, hotkeys[i].key)
        var about = core.dbus_array_begin(&body, 8)
        core.dbus_put_entry(&body, 'description', 's')
        core.dbus_put_text(&body, hotkeys[i].name)
        core.dbus_put_entry(&body, 'preferred_trigger', 's')
        core.dbus_put_text(&body, hotkeys[i].trigger)
        core.dbus_array_end(&body, about, 8)
        i += 1
    }
    core.dbus_array_end(&body, all, 8)
    // No window is the dialog's parent.
    core.dbus_put_text(&body, '')
    core.dbus_array_end(&body, portal_options(&body), 8)
    session.call(PORTAL, PORTAL_PATH, SHORTCUTS, 'BindShortcuts', 'oa(sa{sv})sa{sv}', body, binding)
}

fn activated(ptr<core.dbus_message_t> m) {
    if m.sender != shortcuts_portal || text_of(&m.body) != shortcuts_session { return }
    var key = text_of(&m.body)
    var i = 0
    for i < hotkeys.len() {
        if hotkeys[i].key == key {
            post(HOTKEY, hotkeys[i].id, '')
            return
        }
        i += 1
    }
}
