#!target linux
mod mac

// linux_icons.x: icons and pictures from files: the desktop's icon theme (freedesktop's icon theme specification, with GTK's caches), PNG, SVG,
// JPEG and WebP
import allocator as ac
import cpui.src.core
import libc
import nacoo.src.str

// A folder of icons of one size in a theme.
type sized_t = struct {
    string name
    int size
    int scale
    int least
    int most
}

// Where a theme lies; one may lie in several folders. `cache` is GTK's table of what is in it, null without one that is newer.
type place_t = struct {
    string path
    anyptr cache
    int length
    // Without a cache: which of the theme's folders are there.
    vec<bool> has
}

type theme_t = struct {
    string name
    vec<sized_t> folders
    vec<place_t> places
}

// The theme of the desktop, those it builds on, and hicolor.
vec<theme_t> themes = []
bool themes_read = false

fn forget_icons() {
    var i = 0
    for i < themes.len() {
        var t = &themes[i]
        str.drop(&t.name)
        var k = 0
        for k < t.folders.len() {
            str.drop(&t.folders[k].name)
            k += 1
        }
        t.folders.deinit()
        k = 0
        for k < t.places.len() {
            var p = &t.places[k]
            str.drop(&p.path)
            if p.cache != null { unmap(p.cache, p.length) }
            p.has.deinit()
            k += 1
        }
        t.places.deinit()
        i += 1
    }
    str.clear<theme_t>(&themes)
    themes_read = false
}

// The folders for data, the user's first, each with `more` after it.
fn data_folders(string more):vec<string> {
    var out = vec<string>.alloc(&ac.heap, '', 0)
    out.push(str.cat(env_or('XDG_DATA_HOME', str.cat(home(), '/.local/share')), more))
    var dirs = str.split(env_or('XDG_DATA_DIRS', '/usr/local/share:/usr/share'), 58)
    var i = 0
    for i < dirs.len() {
        var d = dirs[i]
        if str.ends(d, '/') { d = str.sub(d, 0, d.len() - 1) }
        if d.len() > 0 { out.push(str.cat(d, more)) }
        i += 1
    }
    dirs.deinit()
    return out
}

fn read_themes() {
    if themes_read { return }
    themes_read = true
    if themes.cap() == 0 { themes = vec<theme_t>.alloc(&ac.heap, theme_t{name: ''}, 0) }
    ask_settings()
    session.wait(100)
    var roots = data_folders('/icons')
    roots.push(str.cat(home(), '/.icons'))
    if icon_theme.len() > 0 { add_theme(icon_theme, roots) }
    add_theme('Adwaita', roots)
    add_theme('hicolor', roots)
    roots.deinit()
}

fn add_theme(string name, vec<string> roots) {
    var i = 0
    for i < themes.len() {
        if themes[i].name == name { return }
        i += 1
    }
    var t = theme_t{name: str.keep(name), folders: vec<sized_t>.alloc(&ac.heap, sized_t{name: ''}, 0), places: vec<place_t>.alloc(&ac.heap, place_t{path: ''}, 0)}
    var parents = ''
    i = 0
    for i < roots.len() {
        var path = str.cat3(roots[i], '/', name)
        i += 1
        if !exists(path) { continue }
        if t.folders.len() == 0 { parents = read_index(str.cat(path, '/index.theme'), &t.folders) }
        t.places.push(place_of(path))
    }
    i = 0
    for i < t.places.len() {
        var p = &t.places[i]
        p.has = vec<bool>.alloc(&ac.heap, false, 0)
        var k = 0
        for p.cache == null && k < t.folders.len() {
            p.has.push(exists(str.cat3(p.path, '/', t.folders[k].name)))
            k += 1
        }
        i += 1
    }
    themes.push(t)
    var all = str.split(parents, 44)
    i = 0
    for i < all.len() {
        // hicolor comes after all others.
        if all[i].len() > 0 && all[i] != 'hicolor' { add_theme(str.trim(all[i]), roots) }
        i += 1
    }
    all.deinit()
}

fn place_of(string path):place_t {
    var p = place_t{path: str.keep(path)}
    var file = str.cat(path, '/icon-theme.cache')
    // The specification has it count only while it is newer than the folder.
    if changed_at(file) < changed_at(path) { return p }
    var (at, n) = mapped(file)
    if at == null { return p }
    if n < 12 || big16(at as int) != 1 {
        unmap(at, n)
        return p
    }
    p.cache = at
    p.length = n
    return p
}

// The folders that index.theme tells of; gives the names of the themes this one builds on, commas between.
fn read_index(string path, ptr<vec<sized_t>> out):string {
    var got = text_in(path)
    var all = got[1].done()
    var parents = ''
    var lines = str.split(all, 10)
    var now = sized_t{name: ''}
    // Of the folder: how far from its size it is still good.
    var near = 2
    var kind = ''
    var i = 0
    for i <= lines.len() {
        var s = ''
        if i < lines.len() { s = str.trim(lines[i]) }
        i += 1
        if i > lines.len() || (s.len() > 0 && s[0] == 91) {
            if now.name.len() > 0 && now.size > 0 {
                if kind == 'Fixed' {
                    now.least = now.size
                    now.most = now.size
                } else if kind != 'Scalable' {
                    now.least = now.size - near
                    now.most = now.size + near
                } else {
                    if now.least == 0 { now.least = now.size }
                    if now.most == 0 { now.most = now.size }
                }
                now.name = str.keep(now.name)
                out.push(now)
            }
            if s.len() < 2 { continue }
            now = sized_t{name: str.sub(s, 1, s.len() - 1), scale: 1}
            if now.name == 'Icon Theme' { now.name = '' }
            near = 2
            kind = 'Threshold'
            continue
        }
        var eq = str.find(s, '=', 0)
        if eq < 0 { continue }
        var key = str.trim(str.sub(s, 0, eq))
        var value = str.trim(str.sub(s, eq + 1, s.len()))
        if key == 'Inherits' { parents = value } else if key == 'Size' { now.size = str.number(value) } else if key == 'Scale' { now.scale = str.number(value) } else if key == 'MinSize' { now.least = str.number(value) } else if key == 'MaxSize' { now.most = str.number(value) } else if key == 'Threshold' { near = str.number(value) } else if key == 'Type' { kind = value }
    }
    lines.deinit()
    return parents
}

// --- GTK's cache: numbers with the high byte first ---------------------------------------------------------------------------

fn byte_at(int at):int { return *(at as anyptr as ptr<u8>) as int }
fn big16(int at):int { return byte_at(at) << 8 | byte_at(at + 1) }
fn big32(int at):int { return big16(at) << 16 | big16(at + 2) }

// The number at `at`, 0 outside of the cache: a damaged one may name any place.
fn place_t.number(*self, int at):int {
    if at < 0 || at + 4 > self.length { return 0 }
    return big32(self.cache as int + at)
}

// Whether the text at `at` is `s`.
fn place_t.says(*self, int at, string s):bool {
    var from = self.cache as int + at
    return at > 0 && at + s.len() < self.length && libc.memcmp(from as anyptr, s.ref(), s.len() as u64) == 0 && byte_at(from + s.len()) == 0
}

// Where the list of `name`'s pictures is, 0 for none.
fn cached(ptr<place_t> p, string name):int {
    u32 hash = 0
    var i = 0
    for i < name.len() {
        var c = name[i] as int
        if c > 127 { c -= 256 }
        if i == 0 { hash = c as u32 } else { hash = (hash << 5) - hash + c as u32 }
        i += 1
    }
    var table = p.number(4)
    var many = p.number(table)
    if many == 0 { return 0 }
    var at = p.number(table + 4 + (hash as int % many) * 4)
    // A damaged list may go round: it has no more names than there is room for.
    var most = p.length / 12
    for at > 0 && most > 0 {
        if p.says(p.number(at + 4), name) { return p.number(at + 8) }
        at = p.number(at)
        most -= 1
    }
    return 0
}

// The best file found so far for `px` pixels.
type found_t = struct {
    string path
    int off
}

// How far a folder is from `px` pixels: what is too small counts more, as it would be blurred.
fn off_by(ptr<sized_t> f, int px):int {
    var least = f.least * f.scale
    var most = f.most * f.scale
    if px < least { return least - px }
    if px > most { return 10000 + px - most }
    return 0
}

fn try_folder(ptr<theme_t> t, ptr<place_t> p, int k, string file, int px, ptr<found_t> best) {
    var off = off_by(&t.folders[k], px)
    if best.path.len() > 0 && off >= best.off { return }
    var path = str.cat3(str.cat3(p.path, '/', t.folders[k].name), '/', file)
    if !exists(path) { return }
    best.path = path
    best.off = off
}

fn in_theme(ptr<theme_t> t, string name, int px):string {
    var best = found_t{path: ''}
    var i = 0
    for i < t.places.len() {
        var p = &t.places[i]
        i += 1
        if p.cache != null {
            var list = cached(p, name)
            if list == 0 { continue }
            var many = p.number(list)
            var folders = p.number(8)
            var k = 0
            for k < many && list + 4 + (k + 1) * 8 <= p.length {
                var one = p.number(list + 4 + k * 8)
                k += 1
                var text = p.number(folders + 4 + (one >> 16) * 4)
                var flags = one & 0xffff
                var ext = '.png'
                if (flags & 4) == 0 { ext = '.svg' }
                if (flags & 6) == 0 { continue }
                var f = 0
                for f < t.folders.len() && !p.says(text, t.folders[f].name) {
                    f += 1
                }
                if f < t.folders.len() { try_folder(t, p, f, str.cat(name, ext), px, &best) }
            }
            continue
        }
        var f = 0
        for f < t.folders.len() {
            if p.has[f] {
                try_folder(t, p, f, str.cat(name, '.png'), px, &best)
                try_folder(t, p, f, str.cat(name, '.svg'), px, &best)
            }
            f += 1
        }
    }
    return best.path
}

// The file for an icon by its name, or what its name says when that is a path; '' for none.
fn icon_file(string name, int px):string {
    if name.len() == 0 { return '' }
    if name[0] == 47 {
        if exists(name) { return name }
        return ''
    }
    read_themes()
    var i = 0
    for i < themes.len() {
        var path = in_theme(&themes[i], name, px)
        if path.len() > 0 { return path }
        i += 1
    }
    var loose = data_folders('/pixmaps/')
    var out = ''
    i = 0
    for i < loose.len() && out.len() == 0 {
        var path = str.cat(loose[i], name)
        if exists(str.cat(path, '.png')) { out = str.cat(path, '.png') } else if exists(str.cat(path, '.svg')) { out = str.cat(path, '.svg') } else if has_picture_name(name) && exists(path) { out = path }
        i += 1
    }
    loose.deinit()
    // Some entries name a file where a name belongs.
    if out.len() == 0 && has_picture_name(name) { return icon_file(str.sub(name, 0, name.len() - 4), px) }
    return out
}

fn has_picture_name(string name):bool { return str.ends(name, '.png') || str.ends(name, '.svg') || str.ends(name, '.xpm') }

// --- pictures ---------------------------------------------------------------------------------------------------------------

// The picture in a file, as large as fits into w × h pixels; one that is smaller stays as it is unless `up`. Usable from any thread.
fn read_picture(libc.cstr path, int w, int h, bool up):img_t {
    var o = img_t{}
    var (at, n) = mapped_file(path)
    if at == null { return o }
    defer unmap(at, n)
    if n < 12 { return o }
    var first = big32(at as int)
    var got = core.bitmap_result_t{error: ''}
    if first == 0x89504E47 { got = core.bitmap_from_png(at, n) } else if first >> 8 == 0xFFD8FF { got = core.bitmap_from_jpeg(at, n) } else if first == 0x52494646 && big32(at as int + 8) == 0x57454250 { got = core.bitmap_from_webp(at, n) } else {
        // Text, or a gzipped one, which is left out.
        if first >> 16 != 0x1F8B { svg_draw(at, n, w, h, 0, &o) }
        return o
    }
    if !got.ok { return o }
    var b = got.bitmap
    var by = libc.fminf(w as f32 / b.width as f32, h as f32 / b.height as f32)
    if by > 1.0 && !up { by = 1.0 }
    var wide = libc.fmaxf(libc.roundf(b.width as f32 * by), 1.0) as u32
    var tall = libc.fmaxf(libc.roundf(b.height as f32 * by), 1.0) as u32
    if wide != b.width || tall != b.height {
        var made = b.scaled(0, 0, b.width, b.height, wide, tall)
        b.rgba.deinit()
        if !made.ok { return o }
        b = made.bitmap
    }
    o.w = b.width as i32
    o.h = b.height as i32
    o.rgba = room((b.rgba.len()) as u64)
    libc.memcpy(o.rgba, &b.rgba[0] as anyptr, b.rgba.len() as u64)
    b.rgba.deinit()
    return o
}

// `m` in the middle of a square of `px` pixels, that takes `side` points.
fn in_square(img_t m, int px, f32 side):img_t {
    var o = m
    o.x = libc.floorf((px - m.w as int) as f32 / 2.0) / scale
    o.y = libc.floorf((px - m.h as int) as f32 / 2.0) / scale
    o.width = side
    o.height = side
    return o
}

fn icon_named(string name, string or, f32 side):img_t {
    var px = libc.roundf(side * scale) as int
    var file = icon_file(name, px)
    if file.len() > 0 {
        var m = read_picture(file.to_cstr(), px, px, true)
        if m.rgba != null { return in_square(m, px, side) }
    }
    if or.len() > 0 { return icon_named(or, '', side) }
    return img_t{width: side, height: side}
}

// The icon of the app or file at `path`, or of a kind if `path` starts with ':'.
pub fn icon(string path, f32 side):img_t {
    if str.starts(path, ':') {
        if path == ':public.folder' { return icon_named('folder', '', side) }
        return icon_named(str.sub(path, 1, path.len()), '', side)
    }
    if path == argument(0) { return own_picture(PICTURE_NACOO, side, side) }
    if str.ends(path, '.desktop') {
        var a = app_at(path)
        if a >= 0 { return icon_named(apps_found[a].icon, 'application-x-executable', side) }
    }
    return file_icon(path, side)
}

pub fn file_icon(string path, f32 side):img_t {
    var names = icon_names(path)
    var m = icon_named(names[0], names[1], side)
    if m.rgba == null { return icon_named('text-x-generic', '', side) }
    return m
}

// The picture in a file, scaled down to fit w × h points.
pub fn picture(string path, f32 w, f32 h):img_t {
    if path == ':compact' { return own_picture(PICTURE_COMPACT, w, h) }
    if path == ':expanded' { return own_picture(PICTURE_EXPANDED, w, h) }
    var m = read_picture(path.to_cstr(), libc.roundf(w * scale) as int, libc.roundf(h * scale) as int, false)
    m.width = m.w as f32 / scale
    m.height = m.h as f32 / scale
    return m
}

fn own_picture(string text, f32 w, f32 h):img_t {
    var m = img_t{}
    svg_draw(text.ref(), text.len(), libc.roundf(w * scale) as int, libc.roundf(h * scale) as int, 0xff000000, &m)
    m.width = m.w as f32 / scale
    m.height = m.h as f32 / scale
    return m
}

// The marks of nacoo and GitHub, in a square of `fit` points.
fn mark(string name, f32 fit, u32 color):img_t {
    var text = MARK_LOGO
    if name == 'github' { text = MARK_GITHUB }
    var px = libc.roundf(fit * scale) as int
    var m = img_t{}
    svg_draw(text.ref(), text.len(), px, px, color, &m)
    fade_picture(&m, (color >> 24) as int)
    if m.rgba == null { return m }
    return in_square(m, px, fit)
}

fn fade_picture(ptr<img_t> m, int strength) {
    var i = 0
    for strength < 255 && i < (m.w as int) * (m.h as int) {
        var p = (m.rgba as int + i * 4 + 3) as anyptr as ptr<u8>
        *p = ((*p as int * strength + 127) / 255) as u8
        i += 1
    }
}
