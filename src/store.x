// store.x: the settings, a line `key=value` each, and what the launcher and the settings window tell each other
import allocator as ac
import cpui.core as core
import libc
import nacoo.src.mac
import nacoo.src.str

type pair_t = struct {
    string key
    string value
}

vec<pair_t> pairs = []
core.id_index_t index = core.id_index_t{}
pub string folder = ''
// Counts changes, for what is worked out from the settings.
pub int version = 1

pub fn start() {
    pairs = vec<pair_t>.alloc(&ac.heap, pair_t{}, 0)
    index = core.id_index_new()
    folder = str.keep(mac.folder(0))
    read()
}

pub fn path(string name):string { return str.cat3(folder, '/', name) }

// From the file again, as when the other process changed it.
pub fn read() {
    var i = 0
    for i < pairs.len() {
        str.drop(&pairs[i].key)
        str.drop(&pairs[i].value)
        i += 1
    }
    str.clear<pair_t>(&pairs)
    index.clear()
    version += 1
    var got = str.read_file(path('settings'))
    var text = str.at(got[1].ref(), got[1].len())
    var lines = str.split(text, 10)
    i = 0
    for i < lines.len() {
        var at = str.find(lines[i], '=', 0)
        if at > 0 { hold(str.sub(lines[i], 0, at), str.sub(lines[i], at + 1, lines[i].len())) }
        i += 1
    }
    lines.deinit()
    var b = got[1]
    b.b.deinit()
}

fn hold(string key, string value) {
    var i = index.find(str.hash(key))
    if i >= 0 {
        str.assign(&pairs[i].value, value)
        return
    }
    index.insert(str.hash(key), pairs.len())
    pairs.push(pair_t{key: str.keep(key), value: str.keep(value)})
}

fn write() {
    var o = str.buf()
    var i = 0
    for i < pairs.len() {
        if pairs[i].value.len() > 0 {
            o.add(pairs[i].key)
            o.byte(61)
            o.add(pairs[i].value)
            o.byte(10)
        }
        i += 1
    }
    str.write_file(path('settings'), o.ref(), o.len())
    o.b.deinit()
}

pub fn get(string key):string {
    var i = index.find(str.hash(key))
    if i < 0 { return '' }
    return pairs[i].value
}

// The keys that begin with `p` and have a value.
pub fn keys(string p):vec<string> {
    var out = vec<string>.alloc(&ac.heap, '', 0)
    var i = 0
    for i < pairs.len() {
        if str.starts(pairs[i].key, p) && pairs[i].value.len() > 0 { out.push(pairs[i].key) }
        i += 1
    }
    return out
}

pub fn put(string key, string value) {
    if get(key) == value { return }
    hold(key, value)
    version += 1
    write()
    mac.tell('settings')
}

pub fn on(string key, bool usual):bool {
    var v = get(key)
    if v.len() == 0 { return usual }
    return v == '1'
}

pub fn turn(string key, bool to) {
    if to { put(key, '1') } else { put(key, '0') }
}

pub fn num(string key, int usual):int {
    var v = get(key)
    if v.len() == 0 { return usual }
    return str.number(v)
}

pub fn put_num(string key, int v) { put(key, str.of(v)) }

// --- lists: items with 0x1f between ----------------------------------------------------------------------------------------

pub fn list_at(string all, string item):int {
    var n = 0
    var from = 0
    if all.len() == 0 { return -1 }
    for from <= all.len() {
        var to = str.find(all, '\x1f', from)
        if to < 0 { to = all.len() }
        if to - from == item.len() && str.sub(all, from, to) == item { return n }
        from = to + 1
        n += 1
    }
    return -1
}

pub fn joined(vec<string> items):string {
    var o = str.buf()
    var i = 0
    for i < items.len() {
        if i > 0 { o.byte(31) }
        o.add(items[i])
        i += 1
    }
    return o.done()
}

// The list `key`, or `usual` while it was never changed: one that was emptied is a lone separator.
pub fn list(string key, string usual):string {
    var all = get(key)
    if all.len() == 0 { return usual }
    if all == '\x1f' { return '' }
    return all
}

pub fn put_list(string key, string all) {
    if all.len() == 0 { put(key, '\x1f') } else { put(key, all) }
}

pub fn has(string key, string item):bool { return list_at(get(key), item) >= 0 }

// Puts `item` in the list or takes it out, at the end.
pub fn list_set(string key, string item, bool to) {
    var all = get(key)
    var at = list_at(all, item)
    if (at >= 0) == to { return }
    if to {
        if all.len() == 0 { put(key, item) } else { put(key, str.cat3(all, '\x1f', item)) }
        return
    }
    var items = str.split(all, 31)
    str.remove<string>(&items, at)
    put(key, joined(items))
    items.deinit()
}

// What the lists have before they are changed: the folders apps are looked for in, the compact bar's buttons, the apps whose
// copies are not recorded, and the folders and names that file search takes and leaves.
pub const SCOPES = '/Applications\x1f/Applications/Utilities\x1f/System/Applications\x1f/System/Applications/Utilities\x1f/System/Library/CoreServices/Applications\x1f/System/Volumes/Preboot/Cryptexes/App/System/Applications\x1f/System/Library/CoreServices/Finder.app\x1f~/Applications'
pub const COMPACT = 'command:clipboard-history\x1fcommand:search-emoji\x1fcommand:search-files'
pub const EXCEPT = 'com.apple.keychainaccess\x1fcom.apple.Passwords'
pub const FOLDERS = '~'
pub const IGNORED = 'node_modules\x1f.git\x1f.build\x1fbuild\x1fdist\x1ftarget\x1fDerivedData\x1fPods\x1f.next\x1f.venv\x1f*.photoslibrary\x1f~/.Trash\x1f~/.cache\x1f~/.npm\x1f~/Library/Application Support\x1f~/Library/Caches\x1f~/Library/Containers\x1f~/Library/Developer\x1f~/Library/Group Containers\x1f~/Library/Mail\x1f/Library/Caches\x1f/private/var/folders\x1f**/.claude/worktrees\x1f**/.codex/worktrees\x1f**/.cursor/worktrees\x1f**/.gemini/worktrees\x1f**/.windsurf/worktrees\x1f**/.local/share/opencode/worktree\x1f**/conductor/workspaces'

// A list with a line for each of its items, as the system layer takes them.
pub fn lines(string all):string {
    var o = str.buf()
    var i = 0
    for i < all.len() {
        if all[i] == 31 { o.byte(10) } else { o.byte(all[i] as int) }
        i += 1
    }
    return o.done()
}
