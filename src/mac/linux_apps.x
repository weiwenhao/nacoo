#!target linux
mod mac

// linux_apps.x: the apps, which are desktop entries (freedesktop's desktop entry specification): finding, starting and ending them
import allocator as ac
import cpui.src.core
import libc
import libc.dirent
import nacoo.src.str

type app_t = struct {
    string path
    // The desktop file's id, without its ending.
    string id
    string name
    // The name as it is without a language, and what kind of app it is.
    string plain
    string generic
    string keywords
    string run
    string icon
    string folder
    string class
    // It runs in a terminal; it is one.
    bool terminal
    bool emulator
    bool bus
    int since
}

vec<app_t> apps_found = []
// Where they were looked for, with when each folder changed last.
string scanned = ''

#linkid stat
fn c_stat(libc.cstr path, anyptr out):i32

#linkid lstat
fn c_lstat(libc.cstr path, anyptr out):i32

// struct stat of Linux: where the mode and the owner are differs, the rest used here does not.
#target amd64
const STAT_MODE = 24
#target amd64
const STAT_OWNER = 28
#target arm64
const STAT_MODE = 16
#target arm64
const STAT_OWNER = 24
const STAT_SIZE = 48
const STAT_CHANGED = 88
const STAT_CAME = 104

type stat_t = struct {
    [u8; 144] at = []
    bool ok
}

fn stat_of(string path):stat_t {
    var s = stat_t{}
    s.ok = c_stat(path.to_cstr(), &s.at[0] as anyptr) == 0
    return s
}

fn stat_t.number(*self, int at):int {
    if !self.ok { return 0 }
    return *(&self.at[at] as anyptr as ptr<i64>) as int
}

fn stat_t.mode(*self):int { return *(&self.at[STAT_MODE] as anyptr as ptr<u32>) as int }
fn stat_t.is_folder(*self):bool { return self.ok && (self.mode() & 0xf000) == 0x4000 }

fn last_changed(string path):int {
    var s = stat_of(path)
    return s.number(STAT_CHANGED)
}

fn app_folders(string more):vec<string> {
    var out = data_folders('/applications')
    out.push(str.cat(env_or('XDG_DATA_HOME', str.cat(home(), '/.local/share')), '/flatpak/exports/share/applications'))
    out.push('/var/lib/flatpak/exports/share/applications')
    out.push('/var/lib/snapd/desktop/applications')
    var own = str.split(more, 10)
    var i = 0
    for i < own.len() {
        var s = own[i]
        if str.starts(s, '~') { s = str.cat(home(), str.sub(s, 1, s.len())) }
        if s.len() > 0 { out.push(s) }
        i += 1
    }
    own.deinit()
    // A session often names some of them twice.
    i = 0
    for i < out.len() {
        var k = 0
        for k < i && out[k] != out[i] {
            k += 1
        }
        if k < i { str.remove<string>(&out, i) } else { i += 1 }
    }
    return out
}

// The apps are few enough to be read at once; when no folder has changed only the folders are looked at. What it found is always told with
// APPS (false).
pub fn scan(string more):bool {
    var folders = app_folders(more)
    var now = str.buf()
    var i = 0
    for i < folders.len() {
        now.add(folders[i])
        now.byte(9)
        now.num(last_changed(folders[i]))
        now.byte(10)
        i += 1
    }
    var seen = now.done()
    if seen == scanned {
        folders.deinit()
        return false
    }
    str.assign(&scanned, seen)
    forget_apps()
    var hidden = vec<u64>.alloc(&ac.heap, 0, 0)
    var been = vec<int>.alloc(&ac.heap, 0, 0)
    i = 0
    for i < folders.len() {
        str.clear<int>(&been)
        read_folder(folders[i], '', &hidden, &been)
        i += 1
    }
    been.deinit()
    hidden.deinit()
    folders.deinit()
    // By their names.
    i = 1
    for i < apps_found.len() {
        var a = apps_found[i]
        var k = i
        for k > 0 && compare(a.name, apps_found[k - 1].name) < 0 {
            apps_found[k] = apps_found[k - 1]
            k -= 1
        }
        apps_found[k] = a
        i += 1
    }
    post(APPS, 0, '')
    return false
}

fn forget_apps() {
    if apps_found.cap() == 0 { apps_found = vec<app_t>.alloc(&ac.heap, app_t{}, 0) }
    var i = 0
    for i < apps_found.len() {
        var a = &apps_found[i]
        str.drop(&a.path)
        str.drop(&a.id)
        str.drop(&a.name)
        str.drop(&a.plain)
        str.drop(&a.generic)
        str.drop(&a.keywords)
        str.drop(&a.run)
        str.drop(&a.icon)
        str.drop(&a.folder)
        str.drop(&a.class)
        i += 1
    }
    str.clear<app_t>(&apps_found)
}

// `before` is what the ids of those in it begin with. The first entry with an id is the one that counts, also when it says that there is none.
// `been` has the volume and the number of each folder that was read: links may lead back to one.
fn read_folder(string path, string before, ptr<vec<u64>> seen, ptr<vec<int>> been) {
    var s = stat_of(path)
    if !s.is_folder() { return }
    var k = 0
    for k < been.len() {
        if (*been)[k] == s.number(0) && (*been)[k + 1] == s.number(8) { return }
        k += 2
    }
    been.push(s.number(0))
    been.push(s.number(8))
    var d = dirent.opendir(path.to_cstr() as anyptr)
    if d as anyptr == null { return }
    for true {
        var e = dirent.readdir(d)
        if e as anyptr == null { break }
        var at = &e.name[0] as anyptr
        var name = str.at(at, libc.strlen(at as libc.cstr) as int)
        if name[0] == 46 { continue }
        if !str.ends(name, '.desktop') {
            if !str.has(name, '.') { read_folder(str.cat3(path, '/', name), str.cat3(before, name, '-'), seen, been) }
            continue
        }
        var id = str.cat(before, str.sub(name, 0, name.len() - 8))
        var h = str.hash(id)
        var i = 0
        for i < seen.len() && (*seen)[i] != h {
            i += 1
        }
        if i < seen.len() { continue }
        seen.push(h)
        read_app(str.cat3(path, '/', name), id)
    }
    dirent.closedir(d)
}

// --- a desktop entry ---------------------------------------------------------------------------------------------------------

// The languages whose names are looked for, the first that is there taken: zh_CN, zh.
vec<string> tongues = []

fn read_tongues() {
    if tongues.len() > 0 { return }
    tongues = vec<string>.alloc(&ac.heap, '', 0)
    var list = env('LANGUAGE')
    var one = locale()
    if one == 'C' || one == 'POSIX' { list = '' } else { list = str.cat3(list, ':', one) }
    var all = str.split(list, 58)
    var i = 0
    for i < all.len() {
        var s = all[i]
        i += 1
        var end = str.find(s, '.', 0)
        if end >= 0 { s = str.sub(s, 0, end) }
        end = str.find(s, '@', 0)
        if end >= 0 { s = str.sub(s, 0, end) }
        if s.len() == 0 { continue }
        tongues.push(str.keep(s))
        end = str.find(s, '_', 0)
        if end >= 0 { tongues.push(str.keep(str.sub(s, 0, end))) }
    }
    all.deinit()
    // So that this is done once also without any.
    if tongues.len() == 0 { tongues.push(str.keep('en')) }
}

// The language of the interface's messages, as the C library chooses it.
fn locale():string { return env_or('LC_ALL', env_or('LC_MESSAGES', env_or('LANG', 'C'))) }

// How good a language is, 0 for the best; -1 when it is none of them.
fn tongue(string s):int {
    var i = 0
    for i < tongues.len() {
        if tongues[i] == s { return i }
        i += 1
    }
    return -1
}

// A value in the best language seen so far; one without a language is the last.
type said_t = struct {
    string text
    string plain
    int how = 1000
}

fn said_t.take(*self, string lang, string value) {
    if lang.len() == 0 { self.plain = value }
    var how = 999
    if lang.len() > 0 { how = tongue(lang) }
    if how < 0 || how >= self.how { return }
    self.how = how
    self.text = value
}

// A value as it is meant: \s, \n, \t, \r and \\ stand for others.
fn unescaped(string s):string {
    if !str.has(s, '\\') { return s }
    var o = str.buf()
    var i = 0
    for i < s.len() {
        var c = s[i] as int
        i += 1
        if c == 92 && i < s.len() {
            c = s[i] as int
            i += 1
            if c == 115 { c = 32 } else if c == 110 { c = 10 } else if c == 116 { c = 9 } else if c == 114 { c = 13 }
        }
        o.byte(c)
    }
    return o.done()
}

fn listed(string list, string one):bool {
    var i = str.find(list, one, 0)
    for i >= 0 {
        var end = i + one.len()
        if (i == 0 || list[i - 1] == 59) && (end == list.len() || list[end] == 59) { return true }
        i = str.find(list, one, end)
    }
    return false
}

// Whether the entry is for the desktop of now, whose names are in XDG_CURRENT_DESKTOP.
fn for_us(string only, string never):bool {
    var desktops = str.split(env('XDG_CURRENT_DESKTOP'), 58)
    var ok = only.len() == 0
    var i = 0
    for i < desktops.len() {
        if desktops[i].len() > 0 && listed(only, desktops[i]) {
            ok = true
            break
        }
        if desktops[i].len() > 0 && listed(never, desktops[i]) {
            ok = false
            break
        }
        i += 1
    }
    desktops.deinit()
    return ok
}

fn desktop_is(string name):bool { return str.has(str.cat3(':', env('XDG_CURRENT_DESKTOP'), ':'), str.cat3(':', name, ':')) }

// The program of that name in PATH, '' for none.
fn program(string name):string {
    if str.has(name, '/') {
        if libc.access(name.to_cstr(), 1) == 0 { return name }
        return ''
    }
    var dirs = str.split(env_or('PATH', '/usr/local/bin:/usr/bin:/bin'), 58)
    var out = ''
    var i = 0
    for i < dirs.len() && out.len() == 0 {
        var path = str.cat3(dirs[i], '/', name)
        if name.len() > 0 && libc.access(path.to_cstr(), 1) == 0 { out = path }
        i += 1
    }
    dirs.deinit()
    return out
}

fn read_app(string path, string id) {
    read_tongues()
    var (ok, got) = text_in(path)
    var all = got.done()
    if !ok { return }
    var name = said_t{}
    var generic = said_t{}
    var keywords = said_t{}
    var a = app_t{path: path, id: id}
    var only = ''
    var never = ''
    var needs = ''
    var type_of = ''
    var hidden = false
    var inside = false
    var i = 0
    for i < all.len() {
        var end = i
        for end < all.len() && all[end] != 10 {
            end += 1
        }
        var from = i
        i = end + 1
        if end == from || all[from] == 35 { continue }
        if all[from] == 91 {
            // The other groups are actions of the app.
            if inside { break }
            inside = str.starts(str.sub(all, from, end), '[Desktop Entry]')
            continue
        }
        if !inside { continue }
        var eq = from
        for eq < end && all[eq] != 61 && all[eq] != 91 {
            eq += 1
        }
        if eq == end { continue }
        var key = str.trim(str.sub(all, from, eq))
        var lang = ''
        if all[eq] == 91 {
            var close = eq
            for close < end && all[close] != 93 {
                close += 1
            }
            lang = str.sub(all, eq + 1, close)
            if key != 'Name' && key != 'GenericName' && key != 'Keywords' { continue }
            if tongue(lang) < 0 { continue }
            eq = close
            for eq < end && all[eq] != 61 {
                eq += 1
            }
            if eq == end { continue }
        }
        var value = str.trim(str.sub(all, eq + 1, end))
        if key == 'Name' { name.take(lang, unescaped(value)) } else if key == 'GenericName' { generic.take(lang, unescaped(value)) } else if key == 'Keywords' { keywords.take(lang, unescaped(value)) } else if key == 'Exec' { a.run = unescaped(value) } else if key == 'TryExec' { needs = unescaped(value) } else if key == 'Icon' { a.icon = unescaped(value) } else if key == 'Path' { a.folder = unescaped(value) } else if key == 'StartupWMClass' { a.class = value } else if key == 'Terminal' { a.terminal = value == 'true' } else if key == 'Categories' { a.emulator = listed(value, 'TerminalEmulator') } else if key == 'DBusActivatable' { a.bus = value == 'true' } else if key == 'NoDisplay' || key == 'Hidden' { hidden = hidden || value == 'true' } else if key == 'OnlyShowIn' { only = value } else if key == 'NotShowIn' { never = value } else if key == 'Type' { type_of = value }
    }
    if hidden || type_of != 'Application' || name.text.len() == 0 || (a.run.len() == 0 && !a.bus) || !for_us(only, never) { return }
    if needs.len() > 0 && program(needs).len() == 0 { return }
    var s = stat_of(path)
    apps_found.push(app_t{path: str.keep(path), id: str.keep(id), name: str.keep(name.text), plain: str.keep(name.plain), generic: str.keep(generic.text), keywords: str.keep(keywords.text), run: str.keep(a.run), icon: str.keep(a.icon), folder: str.keep(a.folder), class: str.keep(a.class), terminal: a.terminal, emulator: a.emulator, bus: a.bus, since: s.number(STAT_CAME)})
}

// --- what nacoo asks ---------------------------------------------------------------------------------------------------------

fn app_at(string path):int {
    var i = 0
    for i < apps_found.len() {
        if apps_found[i].path == path { return i }
        i += 1
    }
    return -1
}

fn one_line(ptr<str.buf_t> o, string s, int instead) {
    var i = 0
    for i < s.len() {
        var c = s[i] as int
        if c == 9 || c == 10 { c = 32 } else if c == instead { c = 31 }
        o.byte(c)
        i += 1
    }
}

pub fn apps():string {
    var o = str.buf()
    var i = 0
    for i < apps_found.len() {
        var a = &apps_found[i]
        o.add('a\t')
        o.add(a.path)
        o.byte(9)
        one_line(&o, a.name, -1)
        o.byte(9)
        o.add(a.id)
        o.add('\t\t')
        one_line(&o, a.plain, -1)
        o.byte(31)
        one_line(&o, a.generic, -1)
        o.byte(9)
        one_line(&o, a.keywords, 59)
        o.byte(9)
        o.num(a.since)
        o.byte(9)
        o.add(a.path)
        o.byte(10)
        i += 1
    }
    return o.done()
}

pub fn app_named(string id):string {
    var i = 0
    for i < apps_found.len() {
        if apps_found[i].id == id { return str.cat3(apps_found[i].name, '\t', apps_found[i].path) }
        i += 1
    }
    return ''
}

// The words of a command as the specification quotes them, with %f and the like filled in. `what`: a file or a link to open, '' for none.
fn command_words(string s, string name, string icon, string path, string what):vec<string> {
    var out = vec<string>.alloc(&ac.heap, '', 0)
    var o = str.buf()
    var quoted = false
    var some = false
    var i = 0
    for i <= s.len() {
        var c = 32
        if i < s.len() { c = s[i] as int } else { quoted = false }
        i += 1
        if !quoted && (c == 32 || c == 9) {
            if some { out.push(str.at(o.ref(), o.len())) }
            o.clear()
            some = false
            continue
        }
        some = true
        if c == 34 {
            quoted = !quoted
            continue
        }
        if c == 92 && quoted && i < s.len() {
            o.byte(s[i] as int)
            i += 1
            continue
        }
        if c != 37 || i >= s.len() {
            o.byte(c)
            continue
        }
        var code = s[i] as int
        i += 1
        if code == 37 { o.byte(37) } else if code == 102 || code == 70 || code == 117 || code == 85 {
            if what.len() > 0 { o.add(what) } else if o.len() == 0 { some = false }
        } else if code == 99 { o.add(name) } else if code == 107 { o.add(path) } else if code == 105 {
            some = false
            if icon.len() > 0 {
                out.push('--icon')
                out.push(icon)
            }
        } else if o.len() == 0 { some = false }
    }
    o.b.deinit()
    return out
}

// What runs a program in a terminal: freedesktop's proposal for it, the user's own, or one that is there.
fn in_terminal(ptr<vec<string>> words) {
    var how = ''
    if program('xdg-terminal-exec').len() > 0 { how = 'xdg-terminal-exec' } else if program(env('TERMINAL')).len() > 0 { how = str.cat(env('TERMINAL'), ' -e') } else {
        var known = str.split('foot|alacritty -e|kitty|ghostty -e|wezterm start|kgx -e|gnome-terminal --|konsole -e|xfce4-terminal -x|xterm -e', 124)
        var i = 0
        for i < known.len() && how.len() == 0 {
            var end = str.find(known[i], ' ', 0)
            if end < 0 { end = known[i].len() }
            if program(str.sub(known[i], 0, end)).len() > 0 { how = known[i] }
            i += 1
        }
        known.deinit()
    }
    var before = str.words(how)
    var i = 0
    for i < before.len() {
        str.insert<string>(words, i, before[i])
        i += 1
    }
    before.deinit()
}

fn start_app(int i, string what):bool {
    var a = &apps_found[i]
    if a.bus && what.len() == 0 && ask_app(a.id, a.path) { return true }
    return start_entry(i, what)
}

fn start_entry(int i, string what):bool {
    var a = &apps_found[i]
    var words = command_words(a.run, a.name, a.icon, a.path, what)
    if words.len() == 0 { return false }
    if a.terminal { in_terminal(&words) }
    var ok = run(words, a.folder, '', forgotten)
    words.deinit()
    return ok
}

// The one that is being started over the bus, in case it does not start.
string asked_app = ''

// org.freedesktop.Application's Activate, which starts it when it does not run.
fn ask_app(string id, string path):bool {
    var o = str.buf()
    o.byte(47)
    var i = 0
    for i < id.len() {
        var c = id[i] as int
        if c == 46 { c = 47 } else if c == 45 { c = 95 }
        o.byte(c)
        i += 1
    }
    str.assign(&asked_app, path)
    // An empty dictionary of what the desktop knows, such as a token for the focus.
    var body = vec<u8>.alloc(&ac.heap, 0, 0)
    core.dbus_array_end(&body, core.dbus_array_begin(&body, 8), 8)
    return session.call(id, o.done(), 'org.freedesktop.Application', 'Activate', 'a{sv}', body, app_answered)
}

fn app_answered(bool ok, ptr<core.dbus_message_t> m) {
    var i = app_at(asked_app)
    if !ok && i >= 0 { start_entry(i, '') }
}

// A file, an app, a folder or a link.
pub fn open(string what):bool {
    var i = app_at(what)
    if i >= 0 { return start_app(i, '') }
    var words = vec<string>.alloc(&ac.heap, '', 0)
    words.push('xdg-open')
    words.push(what)
    var ok = run(words, home(), what, opened)
    words.deinit()
    if !ok { opened(what, 3) }
    return ok
}

// xdg-open's: 2 no such file, 3 a program it needs is missing, 4 the program failed.
fn opened(string what, int status) {
    if status == 0 || status > 4 { return }
    var why = 'There is no application to open it.'
    if status == 2 { why = 'The file does not exist.' }
    post(UNOPENED, 0, str.cat3(what, '\t', why))
}
