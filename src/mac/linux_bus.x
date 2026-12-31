#!target linux
mod mac

// linux_bus.x: the two buses: calls whose answer comes later, and the desktop's settings
import allocator as ac
import cpui.src.core
import nacoo.src.str

// What waits for the answer to a call. `ok` is false when there was an error, or no bus.
type call_t = struct {
    int serial
    fn(bool, ptr<core.dbus_message_t>):void answered
}

fn unheard(bool ok, ptr<core.dbus_message_t> m) {}

type wire_t = struct {
    core.dbus_t bus = core.dbus_t{fd: -1}
    bool asked
    vec<call_t> calls
    // The last call's: Hello was 1.
    int serials = 1
}

// The session's, and the system's, which only its actions need.
wire_t session = wire_t{}
wire_t system = wire_t{}

fn session_read() { session.read() }
fn system_read() { system.read() }

fn wire_t.there(*self):bool {
    if self.asked { return self.bus.fd >= 0 }
    self.asked = true
    self.calls = vec<call_t>.alloc(&ac.heap, call_t{answered: unheard}, 0)
    var systems = self as anyptr == &system as anyptr
    var ok = false
    if systems { ok = self.bus.connect_system() } else { ok = self.bus.connect() }
    if !ok || !self.bus.send() {
        self.bus.deinit()
        return false
    }
    if systems { wait_for(self.bus.fd, system_read) } else { wait_for(self.bus.fd, session_read) }
    return true
}

fn words_of(string a, string b):vec<u8> {
    var body = vec<u8>.alloc(&ac.heap, 0, 0)
    core.dbus_put_text(&body, a)
    if b.len() > 0 { core.dbus_put_text(&body, b) }
    return body
}

// `body` is freed.
fn wire_t.call(*self, string to, string path, string from, string member, string signature, vec<u8> body, fn(bool, ptr<core.dbus_message_t>):void answered):bool {
    var held = body
    if self.there() {
        self.serials += 1
        self.calls.push(call_t{serial: self.serials, answered: answered})
        if signature.len() == 0 { self.bus.call(self.serials, to, path, from, member, '', null) } else { self.bus.call(self.serials, to, path, from, member, signature, &held) }
        held.deinit()
        return self.bus.send()
    }
    held.deinit()
    return false
}

fn wire_t.read(*self) {
    if !self.bus.read() || self.bus.bad {
        no_more_of(self.bus.fd)
        self.bus.deinit()
        return
    }
    var m = core.dbus_message_t{}
    for self.bus.next(&m) {
        if m.kind == 4 { signaled(&m) } else {
            var i = 0
            for i < self.calls.len() && self.calls[i].serial != m.reply_to {
                i += 1
            }
            if i < self.calls.len() {
                var answered = self.calls[i].answered
                str.remove<call_t>(&self.calls, i)
                answered(m.kind == 2, &m)
            }
        }
        m.deinit()
    }
}

// Waits for the answers to all calls, `ms` at most.
fn wire_t.wait(*self, int ms) {
    var until = milliseconds() + ms
    for self.bus.fd >= 0 && self.calls.len() > 0 {
        var left = until - milliseconds()
        if left <= 0 || !readable(self.bus.fd, left) { return }
        self.read()
    }
}

#linkid poll
fn poll(anyptr files, u64 n, i32 ms):i32

fn readable(i32 fd, int ms):bool {
    // struct pollfd: the file, what for (POLLIN), and what there is.
    [i32; 2] file = [fd, 1]
    return poll(&file[0] as anyptr, 1, ms as i32) > 0
}

#linkid clock_gettime
fn clock(i32 which, anyptr out):i32

fn milliseconds():int {
    [i64; 2] t = [0, 0]
    clock(1, &t[0] as anyptr)
    return (t[0] * 1000 + t[1] / 1000000) as int
}

// --- the desktop's settings, from its portal --------------------------------------------------------------------------------

string icon_theme = ''
// 1 when the desktop is dark.
int system_dark = 0
// 0xRRGGBB, -1 when the desktop has none.
int system_accent = -1
bool settings_asked = false
// Counts changes of these.
int looks = 0

const PORTAL = 'org.freedesktop.portal.Desktop'
const PORTAL_PATH = '/org/freedesktop/portal/desktop'
const PORTAL_SETTINGS = 'org.freedesktop.portal.Settings'

fn ask_settings() {
    if settings_asked { return }
    settings_asked = true
    // Who asks: the portal wants to know before anything else, and calls the program so when it shows the shortcuts.
    if can('hotkeys') {
        var app = words_of('com.nacoo.app', '')
        core.dbus_array_end(&app, core.dbus_array_begin(&app, 8), 8)
        session.call(PORTAL, PORTAL_PATH, 'org.freedesktop.host.portal.Registry', 'Register', 'sa{sv}', app, unheard)
    }
    session.call('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'AddMatch', 's', words_of("type='signal',interface='org.freedesktop.portal.Settings',member='SettingChanged'", ''), unheard)
    session.call(PORTAL, PORTAL_PATH, PORTAL_SETTINGS, 'Read', 'ss', words_of('org.freedesktop.appearance', 'color-scheme'), got_dark)
    session.call(PORTAL, PORTAL_PATH, PORTAL_SETTINGS, 'Read', 'ss', words_of('org.freedesktop.appearance', 'accent-color'), got_accent)
    session.call(PORTAL, PORTAL_PATH, PORTAL_SETTINGS, 'Read', 'ss', words_of('org.gnome.desktop.interface', 'icon-theme'), got_icons)
    session.call(PORTAL, PORTAL_PATH, PORTAL_SETTINGS, 'Read', 'ss', words_of('org.kde.kdeglobals.Icons', 'Theme'), got_kde_icons)
}

// The type of the value in as many variants as there are around it.
fn unpacked(ptr<core.dbus_reader_t> r):string {
    for true {
        var kind = r.signature()
        var s = str.at(kind.ref(), kind.len())
        kind.deinit()
        if s != 'v' { return s }
    }
    return ''
}

fn changed(ptr<int> what, int to) {
    if *what == to { return }
    *what = to
    looks += 1
    post(LOOK, 0, '')
}

fn got_dark(bool ok, ptr<core.dbus_message_t> m) { if ok && unpacked(&m.body) == 'u' { changed(&system_dark, m.body.word()) } }
fn got_accent(bool ok, ptr<core.dbus_message_t> m) { if ok && unpacked(&m.body) == '(ddd)' { changed(&system_accent, accent_of(&m.body)) } }

// Three numbers from 0 to 1; others mean that there is none.
fn accent_of(ptr<core.dbus_reader_t> r):int {
    r.align(8)
    var out = 0
    var i = 0
    for i < 3 {
        var v = r.real()
        if v < 0.0 || v > 1.0 { return -1 }
        out = out << 8 | ((v * 255.0 + 0.5) as int)
        i += 1
    }
    return out
}

fn got_icons(bool ok, ptr<core.dbus_message_t> m) { if ok && unpacked(&m.body) == 's' { take_text(&m.body, &icon_theme) } }
fn got_kde_icons(bool ok, ptr<core.dbus_message_t> m) { if ok && desktop_is('KDE') && unpacked(&m.body) == 's' { take_text(&m.body, &icon_theme) } }

fn take_text(ptr<core.dbus_reader_t> r, ptr<string> to) {
    var s = r.text()
    str.assign(to, s)
    s.deinit()
}

fn text_of(ptr<core.dbus_reader_t> r):string {
    var s = r.text()
    var out = str.at(s.ref(), s.len())
    s.deinit()
    return out
}

fn signaled(ptr<core.dbus_message_t> m) {
    if m.member == 'SettingChanged' {
        var space = text_of(&m.body)
        var key = text_of(&m.body)
        if space == 'org.freedesktop.appearance' && key == 'color-scheme' { got_dark(true, m) } else if space == 'org.freedesktop.appearance' && key == 'accent-color' { got_accent(true, m) } else if space == 'org.gnome.desktop.interface' && key == 'icon-theme' {
            got_icons(true, m)
            forget_icons()
            post(LOOK, 0, '')
        }
    } else if m.member == 'Response' { request_ended(m) } else if m.member == 'Activated' { activated(m) }
}
