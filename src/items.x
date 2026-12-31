// items.x: what the launcher finds: apps, panes of System Settings, system actions and nacoo's own commands
import allocator as ac
import libc
import nacoo.src.ink
import nacoo.src.mac
import nacoo.src.store
import nacoo.src.str
import nacoo.src.words

// Kinds, in the order their sections come.
pub const APP = 0
pub const PANE = 1
pub const ACTION = 2
pub const COMMAND = 3

// A text to look in: folded, in UTF-16, with the places a word starts that no separator marks.
pub type text_t = struct {
    ptr<u16> units
    int n
    u64 humps
}

pub type entry_t = struct {
    int kind
    string id
    string name
    // What favorites, aliases and the ranking know it by.
    string key
    // A symbol on a tile, or a file when tint is negative.
    string icon
    int tint
    string subtitle
    string first
    f64 put_at
    // In `texts`: the title, the other names from `also` to `words`, the words from there to `end`. The subtitle is `sub`.
    int title
    int sub
    int also
    int words
    int end
    // From the settings, and its place among all by name: see settle in rank.
    bool hidden
    bool has_hotkey
    string alias
    int place
}

pub vec<entry_t> all = []
pub vec<text_t> texts = []
// Counts changes.
pub int version = 1

type action_t = struct {
    string id
    string name
    string symbol
    int tint
}

pub vec<action_t> actions = []

// nacoo's own.
type command_t = struct {
    string id
    string name
    string symbol
    int tint
    // The key of the switch of the feature it belongs to, '' for none.
    string owner
}

vec<command_t> commands = []

fn command(string id, string name, string symbol, int tint, string owner) {
    commands.push(command_t{id: id, name: name, symbol: symbol, tint: tint, owner: owner})
}

fn act(string id, string name, string symbol, int tint) {
    if !mac.can(id) { return }
    actions.push(action_t{id: id, name: name, symbol: symbol, tint: tint})
}

pub fn start() {
    all = vec<entry_t>.alloc(&ac.heap, entry_t{}, 0)
    texts = vec<text_t>.alloc(&ac.heap, text_t{}, 0)
    actions = vec<action_t>.alloc(&ac.heap, action_t{}, 0)
    act('lock-screen', 'Lock Screen', 'lock.fill', ink.GRAPHITE)
    act('sleep', 'Sleep', 'moon.zzz.fill', ink.INDIGO)
    act('sleep-displays', 'Sleep Displays', 'display', ink.INDIGO)
    act('restart', 'Restart', 'arrow.clockwise', ink.ORANGE)
    act('shut-down', 'Shut Down', 'power', ink.RED)
    act('log-out', 'Log Out', 'rectangle.portrait.and.arrow.right.fill', ink.GRAY)
    act('show-screen-saver', 'Show Screen Saver', 'rectangle.inset.filled', ink.CYAN)
    act('play-pause', 'Play / Pause', 'playpause.fill', ink.PINK)
    act('next-track', 'Next Track', 'forward.end.fill', ink.PINK)
    act('previous-track', 'Previous Track', 'backward.end.fill', ink.PINK)
    act('toggle-mute', 'Toggle Mute', 'speaker.slash.fill', ink.RED)
    act('toggle-microphone-mute', 'Toggle Microphone Mute', 'mic.slash.fill', ink.RED)
    act('volume-up', 'Turn Volume Up', 'speaker.plus.fill', ink.RED)
    act('volume-down', 'Turn Volume Down', 'speaker.minus.fill', ink.RED)
    act('set-volume', 'Set Volume…', 'speaker.wave.2.fill', ink.RED)
    act('volume-0', 'Set Volume to 0%', 'speaker.fill', ink.RED)
    act('volume-25', 'Set Volume to 25%', 'speaker.wave.1.fill', ink.RED)
    act('volume-50', 'Set Volume to 50%', 'speaker.wave.2.fill', ink.RED)
    act('volume-75', 'Set Volume to 75%', 'speaker.wave.3.fill', ink.RED)
    act('volume-100', 'Set Volume to 100%', 'speaker.wave.3.fill', ink.RED)
    act('show-desktop', 'Show Desktop', 'macwindow.on.rectangle', ink.BLUE)
    act('toggle-system-appearance', 'Toggle System Appearance', 'circle.lefthalf.filled', ink.GRAPHITE)
    act('toggle-stage-manager', 'Toggle Stage Manager', 'squares.leading.rectangle.fill', ink.BLUE)
    act('open-trash', 'Open Trash', 'trash.fill', ink.GRAY)
    act('empty-trash', 'Empty Trash', 'trash.slash.fill', ink.RED)
    act('eject-all-disks', 'Eject All Disks', 'eject.fill', ink.GRAY)
    act('toggle-hidden-files', 'Toggle Hidden Files', 'eye.slash.fill', ink.BLUE)
    act('hide-all-apps-except-frontmost', 'Hide All Apps Except Frontmost', 'eye.slash.circle.fill', ink.BLUE)
    act('unhide-all-hidden-apps', 'Unhide All Hidden Apps', 'eye.circle.fill', ink.BLUE)
    act('quit-all-apps', 'Quit All Applications', 'xmark.circle.fill', ink.RED)
    act('dismiss-notifications', 'Dismiss Notifications', 'bell.slash.fill', ink.RED)
    act('toggle-bluetooth', 'Toggle Bluetooth', 'bluetooth', ink.BLUE)
    commands = vec<command_t>.alloc(&ac.heap, command_t{}, 0)
    command('command:calculator-history', 'Calculator History', 'plus.forwardslash.minus', ink.GREEN, '')
    command('command:clipboard-history', 'Clipboard History', 'list.clipboard.fill', ink.INDIGO, 'clipboard')
    if mac.can('paste') { command('command:paste-sequentially', 'Paste Sequentially', 'arrow.right.doc.on.clipboard', ink.INDIGO, 'clipboard') }
    command('command:search-emoji', 'Search Emoji & Symbols', 'face.smiling.inverse', ink.ORANGE, 'emoji')
    command('command:search-files', 'Search Files', 'doc.text.magnifyingglass', ink.BLUE, 'files')
    command('command:settings', 'Nacoo Settings', 'gearshape.fill', ink.GRAY, '')
    command('command:about', 'About Nacoo', 'info.circle.fill', ink.GRAY, '')
    command('command:quit', 'Quit Nacoo', 'power', ink.RED, '')
}

fn lower(int c):bool { return c >= 97 && c <= 122 }
fn upper(int c):bool { return c >= 65 && c <= 90 }
fn digit(int c):bool { return c >= 48 && c <= 57 }

fn humps(string s):u64 {
    u64 out = 0
    var a = 0
    var b = 0
    var i = 0
    for i < s.len() {
        var c = s[i] as int
        if c >= 128 { return 0 }
        if i < 64 {
            if (lower(b) && upper(c)) || (digit(b) && (lower(c) || upper(c))) { out = out | ((1 as u64) << (i as u64)) }
            if upper(a) && upper(b) && lower(c) { out = out | ((1 as u64) << ((i - 1) as u64)) }
        }
        a = b
        b = c
        i += 1
    }
    return out
}

// `folded` in UTF-16.
pub fn units(string folded, u64 at):text_t {
    var t = text_t{humps: at}
    if folded.len() == 0 { return t }
    t.units = libc.malloc((folded.len() * 2) as u64) as ptr<u16>
    var i = 0
    for i < folded.len() {
        var r = str.rune(folded, i)
        i += r[1]
        var c = r[0]
        if c >= 0x10000 {
            unit(&t, 0xd800 + ((c - 0x10000) >> 10))
            c = 0xdc00 + (c & 0x3ff)
        }
        unit(&t, c)
    }
    return t
}

fn unit(ptr<text_t> t, int c) {
    *((t.units as anyptr as int + t.n * 2) as anyptr as ptr<u16>) = c as u16
    t.n += 1
}

// `latin`: read as it is typed, 微信 as wei xin.
pub fn text(string s, bool latin):text_t {
    if latin {
        var l = mac.latin(s)
        if l.len() > 0 { return units(l, 0) }
    }
    return units(mac.fold(s), humps(s))
}

fn joined(text_t a, text_t b):text_t {
    var t = text_t{}
    t.units = libc.malloc(((a.n + b.n + 1) * 2) as u64) as ptr<u16>
    libc.memcpy(t.units as anyptr, a.units as anyptr, (a.n * 2) as u64)
    t.n = a.n
    unit(&t, 32)
    libc.memcpy((t.units as anyptr as int + t.n * 2) as anyptr, b.units as anyptr, (b.n * 2) as u64)
    t.n += b.n
    t.humps = a.humps
    if a.n + 1 < 64 { t.humps = t.humps | (b.humps << ((a.n + 1) as u64)) }
    return t
}

// A lone word in capitals with underscores stands for a name that was never given.
fn placeholder(string s):bool {
    if !str.has(s, '_') { return false }
    var i = 0
    for i < s.len() {
        if lower(s[i] as int) || str.blank(s[i] as int) { return false }
        i += 1
    }
    return true
}

fn bare(string s):string {
    if str.ends(s, '.app') { return mac.fold(str.sub(s, 0, s.len() - 4)) }
    return mac.fold(s)
}

// The names of `list` that are none of `seen` yet, as texts.
fn names(vec<string> list, ptr<vec<u64>> seen, bool latin) {
    var i = 0
    for i < list.len() {
        var s = str.trim(list[i])
        i += 1
        if s.len() == 0 || placeholder(s) { continue }
        var h = str.hash(bare(s))
        var k = 0
        for k < seen.len() && (*seen)[k] != h {
            k += 1
        }
        if k < seen.len() { continue }
        seen.push(h)
        texts.push(text(s, latin))
    }
}

fn add(entry_t given, string also, string more) {
    var e = given
    e.id = str.keep(e.id)
    e.name = str.keep(e.name)
    e.key = str.keep(e.key)
    e.icon = str.keep(e.icon)
    e.subtitle = str.keep(e.subtitle)
    e.first = str.keep(e.first)
    var seen = vec<u64>.alloc(&ac.heap, 0, 0)
    seen.push(str.hash(bare(e.name)))
    e.title = texts.len()
    texts.push(text(e.name, true))
    e.also = texts.len()
    var a = str.split(also, 31)
    names(a, &seen, false)
    e.words = texts.len()
    var w = str.split(more, 31)
    names(w, &seen, true)
    e.sub = -1
    if e.subtitle.len() > 0 {
        var s = text(e.subtitle, true)
        texts.push(joined(texts[e.title], s))
        texts.push(joined(s, texts[e.title]))
        e.end = texts.len()
        e.sub = texts.len()
        texts.push(s)
    } else {
        e.end = texts.len()
    }
    a.deinit()
    w.deinit()
    seen.deinit()
    all.push(e)
}

fn sort_tail(int from) {
    var i = from + 1
    for i < all.len() {
        var e = all[i]
        var k = i
        for k > from && mac.compare_plain(e.name, all[k - 1].name) < 0 {
            all[k] = all[k - 1]
            k -= 1
        }
        all[k] = e
        i += 1
    }
}

fn own(string id):int {
    var i = 0
    for i < commands.len() {
        if commands[i].id == id { return i }
        i += 1
    }
    return -1
}

// The feature a command belongs to, by the key of its switch; '' for nacoo's own.
pub fn owner(string id):string {
    var i = own(id)
    if i < 0 { return '' }
    return commands[i].owner
}

// What a command is called, also while its feature is switched off and it is no entry.
pub fn command_name(string id):string {
    var i = own(id)
    if i < 0 { return '' }
    return words.t(commands[i].name)
}

// The settings list the commands of what is switched off too.
pub bool everything = false

// Everything again, from what the system layer has found and what is switched on.
pub fn build() {
    var i = 0
    for i < all.len() {
        str.drop(&all[i].id)
        str.drop(&all[i].name)
        str.drop(&all[i].key)
        str.drop(&all[i].icon)
        str.drop(&all[i].subtitle)
        str.drop(&all[i].first)
        i += 1
    }
    i = 0
    for i < texts.len() {
        if texts[i].n > 0 { libc.free(texts[i].units as anyptr) }
        i += 1
    }
    str.clear<entry_t>(&all)
    str.clear<text_t>(&texts)
    version += 1
    var lines = str.split(mac.apps(), 10)
    str.room<entry_t>(&all, lines.len() + actions.len() + commands.len())
    i = 0
    for i < lines.len() {
        var p = str.split(lines[i], 9)
        if p.len() >= 9 {
            var e = entry_t{kind: APP, id: p[1], name: p[2], key: p[3], icon: p[1], tint: -1, subtitle: p[4], put_at: str.number(p[7]) as f64, first: p[8]}
            if p[0] == 'p' { e.kind = PANE }
            if e.key.len() == 0 { e.key = e.id }
            add(e, p[5], p[6])
        }
        p.deinit()
        i += 1
    }
    lines.deinit()
    var from = all.len()
    i = 0
    for i < actions.len() {
        var a = actions[i]
        var id = str.cat('system-action:', a.id)
        add(entry_t{kind: ACTION, id: id, name: words.t(a.name), key: id, icon: a.symbol, tint: a.tint}, a.name, '')
        i += 1
    }
    sort_tail(from)
    from = all.len()
    i = 0
    for i < commands.len() {
        var c = commands[i]
        i += 1
        // The search for files is the one feature that is off at first.
        if !everything && c.owner.len() > 0 && !store.on(c.owner, c.owner != 'files') { continue }
        add(entry_t{kind: COMMAND, id: c.id, name: words.t(c.name), key: c.id, icon: c.symbol, tint: c.tint}, c.name, '')
    }
    sort_tail(from)
}

pub fn find(string id):int {
    var i = 0
    for i < all.len() {
        if all[i].id == id { return i }
        i += 1
    }
    return -1
}

pub fn by_key(string key):int {
    var i = 0
    for i < all.len() {
        if all[i].key == key && (all[i].first.len() == 0 || all[i].first == all[i].id) { return i }
        i += 1
    }
    return -1
}

// The kind's name in English; with an s it is that of all of them.
pub fn name(int kind):string {
    if kind == APP { return 'Application' }
    if kind == PANE { return 'System Setting' }
    if kind == ACTION { return 'System Action' }
    return 'Command'
}

pub fn label(int kind):string { return words.t(name(kind)) }
pub fn section(int kind):string { return words.t(str.cat(name(kind), 's')) }

pub fn verb(int kind):string {
    if kind == APP { return words.t('Open Application') }
    if kind == PANE { return words.t('Open System Setting') }
    if kind == ACTION { return words.t('Run System Action') }
    return words.t('Run Command')
}

pub fn icon(ptr<entry_t> e, f32 side):ink.pic_t {
    if e.tint < 0 { return ink.icon_pic(e.icon, side) }
    return ink.tile_pic(e.icon, e.tint, side, 0.8046875)
}
