// link.x: links, nacoo://<kind>/<id>, and what they name
import nacoo.src.items
import nacoo.src.str

// What a link names besides an entry, whose kind is one of `items`.
pub const NOTHING = -1
pub const LAUNCHER = 10
pub const SETTINGS = 11

// What the kinds are called in links, in the order of `items`.
fn host(int kind):string {
    if kind == items.APP { return 'app' }
    if kind == items.PANE { return 'pane' }
    if kind == items.ACTION { return 'system-action' }
    return 'command'
}

fn digit(int c):int {
    if c >= 48 && c <= 57 { return c - 48 }
    if c >= 97 && c <= 102 { return c - 87 }
    if c >= 65 && c <= 70 { return c - 55 }
    return -1
}

// `s` with its %20 and the like as the letters they stand for; false when they stand for none.
pub fn decoded(string s):(bool, string) {
    var o = str.buf()
    var well = true
    var i = 0
    for i < s.len() {
        var c = s[i] as int
        if c == 37 {
            if i + 2 >= s.len() || digit(s[i + 1] as int) < 0 || digit(s[i + 2] as int) < 0 {
                well = false
                break
            }
            c = digit(s[i + 1] as int) * 16 + digit(s[i + 2] as int)
            i += 2
        }
        o.byte(c)
        i += 1
    }
    if well { well = str.utf8(o.ref(), o.len()) == o.len() }
    return (well, o.done())
}

fn encoded(string s):string {
    var digits = '0123456789ABCDEF'
    var o = str.buf()
    var i = 0
    for i < s.len() {
        var c = s[i] as int
        i += 1
        if (c >= 97 && c <= 122) || (c >= 65 && c <= 90) || (c >= 38 && c <= 58) || c == 33 || c == 36 || c == 59 || c == 61 || c == 64 || c == 95 || c == 126 {
            o.byte(c)
        } else {
            o.byte(37)
            o.byte(digits[c >> 4] as int)
            o.byte(digits[c & 15] as int)
        }
    }
    return o.done()
}

// What `s` names: the kind of the entry and its key, LAUNCHER, or SETTINGS and the page.
pub fn read(string s):(int, string) {
    if str.lower(str.sub(s, 0, 6)) != 'nacoo:' { return (NOTHING, '') }
    var end = 6
    for end < s.len() && s[end] != 63 && s[end] != 35 {
        end += 1
    }
    var rest = str.sub(s, 6, end)
    var name = ''
    if str.starts(rest, '//') {
        var bar = str.find(rest, '/', 2)
        if bar < 0 { bar = rest.len() }
        name = str.lower(str.sub(rest, 2, bar))
        rest = str.sub(rest, bar, rest.len())
    }
    if rest.len() == 0 || rest == '/' {
        if name.len() == 0 || name == 'search' { return (LAUNCHER, '') }
        return (NOTHING, '')
    }
    var id = decoded(str.sub(rest, 1, rest.len()))
    if !id[0] { return (NOTHING, '') }
    if name == 'settings' { return (SETTINGS, str.lower(id[1])) }
    var kind = 0
    for kind <= items.COMMAND {
        if name == host(kind) {
            if kind == items.APP || kind == items.PANE { return (kind, id[1]) }
            return (kind, str.cat3(name, ':', id[1]))
        }
        kind += 1
    }
    return (NOTHING, '')
}

// The link that does what the entry does.
pub fn to(ptr<items.entry_t> e):string {
    var name = host(e.kind)
    var id = e.key
    if e.kind == items.ACTION || e.kind == items.COMMAND { id = str.sub(id, name.len() + 1, id.len()) }
    return str.cat(str.cat3('nacoo://', name, '/'), encoded(id))
}
