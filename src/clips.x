// clips.x: the clipboard history: what was copied, what a copy looks like, and what can be done with it
import allocator as ac
import cpui.src.core
import cpui.src.render
import libc
import nacoo.src.color
import nacoo.src.dialog
import nacoo.src.hud
import nacoo.src.ink
import nacoo.src.mac
import nacoo.src.menu
import nacoo.src.pal
import nacoo.src.paths
import nacoo.src.reader
import nacoo.src.store
import nacoo.src.str
import nacoo.src.words

const TEXT = 84 // T
const FILES = 70 // F
const IMAGE = 73 // I

type clip_t = struct {
    int id
    f64 at
    int kind
    string from // the bundle id of the app it was copied in
    int pin // its place among those that stay, 0 for none
    string text // or where the file or picture is
    int form // what the text is, 0 while nobody asked
}

// The newest last, as in the file.
vec<clip_t> all = []
bool loaded = false
int last_id = 0
// Counts changes.
int version = 1

pub fn start() {
    all = vec<clip_t>.alloc(&ac.heap, clip_t{}, 0)
    lines = vec<line_t>.alloc(&ac.heap, line_t{}, 0)
    picks = vec<int>.alloc(&ac.heap, 0, 0)
    page = reader.reader()
}

// --- the file ---------------------------------------------------------------------------------------------------------------

fn escaped(ptr<str.buf_t> o, string s) {
    var from = 0
    var i = 0
    for i < s.len() {
        var c = s[i] as int
        if c == 92 || c == 10 || c == 9 {
            o.bytes((s.ref() as int + from) as anyptr, i - from)
            o.byte(92)
            if c == 10 { o.byte(110) } else if c == 9 { o.byte(116) } else { o.byte(92) }
            from = i + 1
        }
        i += 1
    }
    o.bytes((s.ref() as int + from) as anyptr, s.len() - from)
}

fn record(ptr<str.buf_t> o, ptr<clip_t> c) {
    o.num(c.id)
    o.byte(9)
    o.num(c.at as int)
    o.byte(9)
    o.byte(c.kind)
    o.byte(9)
    o.add(c.from)
    o.byte(9)
    o.num(c.pin)
    o.byte(9)
    escaped(o, c.text)
    o.byte(10)
}

fn write() {
    var o = str.buf()
    var i = 0
    for i < all.len() {
        record(&o, &all[i])
        i += 1
    }
    str.write_file(store.path('clips'), o.ref(), o.len())
    o.b.deinit()
}

fn on():bool { return store.on('clipboard', true) }

// Reads the history when it is first needed.
fn load() {
    if loaded { return }
    loaded = true
    var got = str.read_file(store.path('clips'))
    var b = got[1]
    var text = str.at(b.ref(), b.len())
    b.b.deinit()
    var rows = str.split(text, 10)
    var i = 0
    for i < rows.len() {
        var p = str.split(rows[i], 9)
        if p.len() == 6 && p[2].len() == 1 {
            var c = clip_t{id: str.number(p[0]), at: str.number(p[1]) as f64, kind: p[2][0] as int, from: str.keep(p[3]), pin: str.number(p[4]), text: words.plain(p[5])}
            if c.id > last_id { last_id = c.id }
            all.push(c)
        }
        p.deinit()
        i += 1
    }
    rows.deinit()
    if prune() { write() }
}

// Forgets what is older than the settings want; those that were pinned stay.
fn prune():bool {
    var days = store.num('clipboard.days', 90)
    if days < 0 { return false }
    var oldest = pal.clock() - days as f64 * 86400.0
    var gone = false
    var n = 0
    var i = 0
    for i < all.len() {
        var c = all[i]
        if c.pin == 0 && c.at < oldest {
            release(&c)
            gone = true
        } else {
            all[n] = c
            n += 1
        }
        i += 1
    }
    str.cut<clip_t>(&all, n)
    if gone { version += 1 }
    return gone
}

// With its picture, when that is ours.
fn release(ptr<clip_t> c) {
    if c.kind == IMAGE && str.starts(c.text, store.folder) { libc.remove(c.text.to_cstr()) }
    str.drop(&c.text)
    str.drop(&c.from)
}

fn add(int kind, string from, string text) {
    load()
    var n = all.len()
    if n > 0 && all[n - 1].kind == kind && all[n - 1].text == text && kind != IMAGE { return }
    last_id += 1
    var c = clip_t{id: last_id, at: pal.clock(), kind: kind, from: str.keep(from), text: str.keep(text)}
    all.push(c)
    version += 1
    if prune() {
        write()
        return
    }
    var o = str.buf()
    record(&o, &c)
    str.append_file(store.path('clips'), o.ref(), o.len())
    o.b.deinit()
}

// What the system layer tells of a copy: a letter for what, the app, a line end, and it.
pub fn copied(string what) {
    var at = str.find(what, '\n', 0)
    if at < 1 { return }
    var from = str.sub(what, 1, at)
    var rest = str.sub(what, at + 1, what.len())
    if what[0] != FILES {
        add(what[0] as int, from, rest)
        return
    }
    var paths = str.split(rest, 10)
    var i = 0
    for i < paths.len() {
        add(FILES, from, paths[i])
        i += 1
    }
    paths.deinit()
}

// Whether copies are recorded, as the settings say now.
pub fn watch() {
    if on() { mac.clip_watch(true, store.path('pictures'), store.lines(store.list('clipboard.except', mac.EXCEPT))) } else { mac.clip_watch(false, '', '') }
    if loaded && prune() { write() }
}

// --- what a text is ---------------------------------------------------------------------------------------------------------

const PLAIN = 1
const COLOR = 2
const LINK = 3
const EMAIL = 4

const ENDS = ' com org net edu gov io co ai app dev me info biz xyz tv ly gg to uk us eu de fr es it nl se no fi dk ch at be ie cz ru ua tr cn jp kr hk sg au nz ca mx br ar za '

fn letter(int c):bool { return (c | 32) >= 97 && (c | 32) <= 122 }
fn digit(int c):bool { return c >= 48 && c <= 57 }

// The last part of a host's name, '' when it is none.
fn top_level(string host):string {
    var from = 0
    var dots = 0
    var i = 0
    for i <= host.len() {
        if i == host.len() || host[i] == 46 {
            if i == from { return '' }
            if i < host.len() {
                dots += 1
                from = i + 1
            }
        } else if !letter(host[i] as int) && !digit(host[i] as int) && host[i] != 45 { return '' }
        i += 1
    }
    if dots == 0 || host.len() - from < 2 { return '' }
    i = from
    for i < host.len() {
        if !letter(host[i] as int) { return '' }
        i += 1
    }
    return str.sub(host, from, host.len())
}

fn form_of(string text):int {
    if text.len() > 2048 { return PLAIN }
    var s = str.trim(text)
    if s.len() == 0 { return PLAIN }
    if color.parse(s).ok { return COLOR }
    var i = 0
    var ats = 0
    var at = 0
    var host = s.len()
    for i < s.len() {
        var c = s[i] as int
        if str.blank(c) { return PLAIN }
        if c == 64 {
            ats += 1
            at = i
        }
        if host == s.len() && (c == 47 || c == 63 || c == 35 || c == 58) { host = i }
        i += 1
    }
    if str.starts(str.lower(str.sub(s, 0, 7)), 'mailto:') { return EMAIL }
    var scheme = str.find(s, '://', 0)
    if scheme > 0 {
        i = 0
        for i < scheme && (letter(s[i] as int) || s[i] == 43 || s[i] == 45 || s[i] == 46) {
            i += 1
        }
        if i == scheme { return LINK }
    }
    if ats == 1 && at > 0 && top_level(str.sub(s, at + 1, s.len())).len() > 0 { return EMAIL }
    var name = str.sub(s, 0, host)
    if str.starts(str.lower(str.sub(name, 0, 4)), 'www.') { return LINK }
    // Hosts are written small, which keeps Safari.app out.
    var end = top_level(name)
    if end.len() > 0 && str.lower(name) == name && str.has(ENDS, str.cat3(' ', end, ' ')) { return LINK }
    return PLAIN
}

fn clip_t.what(*self):int {
    if self.form == 0 { self.form = form_of(self.text) }
    return self.form
}

fn clip_t.color(*self):color.color_t {
    if self.kind != TEXT || self.what() != COLOR { return color.color_t{} }
    return color.parse(self.text)
}

const FILTERS = 7

pub fn filter_name(int f):string {
    if f == 1 { return words.t('Text Only') }
    if f == 2 { return words.t('Images Only') }
    if f == 3 { return words.t('Files Only') }
    if f == 4 { return words.t('Colors Only') }
    if f == 5 { return words.t('Links Only') }
    if f == 6 { return words.t('Emails Only') }
    return words.t('All Types')
}

pub fn filter_symbol(int f):string {
    if f == 1 { return 'textformat' }
    if f == 2 { return 'photo' }
    if f == 3 { return 'doc' }
    if f == 4 { return 'eyedropper' }
    if f == 5 { return 'link' }
    if f == 6 { return 'at' }
    return 'list.bullet'
}

fn none(int f):string {
    if f == 1 { return words.t('No text in clipboard history') }
    if f == 2 { return words.t('No images in clipboard history') }
    if f == 3 { return words.t('No files in clipboard history') }
    if f == 4 { return words.t('No colors in clipboard history') }
    if f == 5 { return words.t('No links in clipboard history') }
    if f == 6 { return words.t('No email addresses in clipboard history') }
    return words.t('Clipboard history is empty')
}

fn passes(ptr<clip_t> c, int f):bool {
    if f == 0 { return true }
    if f == 2 { return c.kind == IMAGE }
    if f == 3 { return c.kind == FILES }
    if c.kind != TEXT { return false }
    if f == 1 { return c.what() == PLAIN }
    return c.what() == f - 2
}

pub fn filters() {
    menu.begin('')
    var f = 0
    for f < FILTERS {
        menu.add(f + 1, filter_name(f), filter_symbol(f), '')
        if f == 1 { menu.part() }
        f += 1
    }
    menu.show(menu.FILTER, pal.filter, 200.0)
}

// --- the list ---------------------------------------------------------------------------------------------------------------

type line_t = struct {
    int at // which copy, or -1 and the title of a section
    int title
    int slot // among the pinned
    f32 y
}

vec<line_t> lines = []
// Those that can be selected, as places in `lines`.
vec<int> picks = []
string asked = ''
int asked_filter = 0
int seen = 0
int seen_day = 0

const TITLES = 6

fn title_of(int t):string {
    if t == 0 { return words.t('Pinned') }
    if t == 1 { return words.t('Today') }
    if t == 2 { return words.t('Yesterday') }
    if t == 3 { return words.t('This Week') }
    if t == 4 { return words.t('This Month') }
    return words.t('Earlier')
}

type day_t = struct {
    int day // since 1970, here
    int weekday
    int month
}

fn day_of(f64 at):day_t {
    var t = at as i64 as libc.time_t
    var m = libc.localtime(&t)
    return day_t{day: (at as int + (m.__tm_gmtoff as int)) / 86400, weekday: m.tm_wday as int, month: (m.tm_year as int) * 12 + (m.tm_mon as int)}
}

fn bucket(f64 at, day_t now):int {
    var d = day_of(at)
    if d.day == now.day { return 1 }
    if d.day == now.day - 1 { return 2 }
    var from = now.weekday
    if words.chinese { from = (now.weekday + 6) % 7 }
    if d.day >= now.day - from && d.day < now.day { return 3 }
    if d.month == now.month { return 4 }
    return 5
}

// How high the list is, with its margins.
pub f32 tall = 0.0

pub fn update() {
    load()
    var now = day_of(pal.clock())
    if asked == pal.query.text && asked_filter == pal.filter && seen == version && seen_day == now.day { return }
    str.assign(&asked, pal.query.text)
    asked_filter = pal.filter
    seen = version
    seen_day = now.day
    str.clear<line_t>(&lines)
    str.clear<int>(&picks)
    var q = str.lower(str.trim(asked))
    // Those that stay come first, in the order they were pinned.
    var y = 4.0 as f32
    var pin = 0
    for true {
        var best = -1
        var i = 0
        for i < all.len() {
            if all[i].pin > pin && (best < 0 || all[i].pin < all[best].pin) { best = i }
            i += 1
        }
        if best < 0 { break }
        pin = all[best].pin
        if passes(&all[best], pal.filter) && answers(&all[best], q) { y = line(best, 0, y) }
    }
    var most = 1000
    if q.len() >= 3 { most = 200 }
    var n = 0
    var i = all.len() - 1
    for i >= 0 && n < most {
        if all[i].pin == 0 && passes(&all[i], pal.filter) && answers(&all[i], q) {
            y = line(i, bucket(all[i].at, now), y)
            n += 1
        }
        i -= 1
    }
    tall = y + 8.0
}

fn answers(ptr<clip_t> c, string q):bool { return q.len() == 0 || (c.kind != IMAGE && str.holds(c.text, q)) }

int title_now = -1

fn line(int at, int title, f32 from):f32 {
    var y = from
    if lines.len() == 0 { title_now = -1 }
    if title != title_now {
        lines.push(line_t{at: -1, title: title, y: y})
        y += pal.section_height(lines.len() == 1)
        title_now = title
    }
    var slot = -1
    if title == 0 { slot = picks.len() }
    picks.push(lines.len())
    lines.push(line_t{at: at, y: y, slot: slot})
    return y + 38.0
}

pub fn count():int { return picks.len() }

// Where a list that is new begins: past the pinned ones.
pub fn landing():int {
    if str.trim(asked).len() > 0 { return 0 }
    var i = 0
    for i < picks.len() {
        if lines[picks[i]].slot < 0 { return i }
        i += 1
    }
    return 0
}

fn chosen():ptr<clip_t> { return &all[lines[picks[pal.selection]].at] }

pub fn reveal() {
    if picks.len() == 0 { return }
    var y = lines[picks[pal.selection]].y
    if pal.selection == 0 { pal.list.at = 0.0 } else { pal.list.reveal(y, y + 38.0) }
}

// Selects the copy `id` where it is now.
fn follow(int id) {
    update()
    var i = 0
    pal.selection = 0
    for i < picks.len() {
        if all[lines[picks[i]].at].id == id { pal.selection = i }
        i += 1
    }
    pal.follow = 2
}

fn find(int id):int {
    var i = all.len() - 1
    for i >= 0 && all[i].id != id {
        i -= 1
    }
    return i
}

// The first line of what was copied.
fn first_line(ptr<clip_t> c):string {
    if c.kind == IMAGE { return words.t('Image') }
    if c.kind == FILES { return paths.name(c.text) }
    var s = str.trim(str.runes(c.text, 200))
    var end = str.find(s, '\n', 0)
    if end < 0 { return s }
    return str.cat(str.sub(s, 0, end), '…')
}

fn swatch(ptr<core.ui_core_t> ui, color.color_t c, f32 x, f32 y, f32 w, f32 h, f32 radius) {
    ink.round(ui, x, y, w, h, radius, ink.surface())
    if c.a * 255.0 < 254.5 {
        // Squares behind it show how clear it is.
        ui.stack().absolute().left(x).top(y).w_px(w).h_px(h).rounded(radius).overflow_hidden().children(fn(ptr<core.ui_core_t> ui) {
            ui.canvas(core.sizing_fixed(w), core.sizing_fixed(h)).paint(fn(ptr<core.painter_t> p) {
                p.rect(render.rect_new(0.0, 0.0, w, h), ink.color(0x38ffffff))
                var row = 0
                for row as f32 * 5.0 < h {
                    var at = row % 2
                    for at as f32 * 5.0 < w {
                        p.rect(render.rect_new(at as f32 * 5.0, row as f32 * 5.0, 5.0, 5.0), ink.color(0x38000000))
                        at += 2
                    }
                    row += 1
                }
            })
        })
    }
    ink.round(ui, x, y, w, h, radius, c.argb())
    pal.outline(ui, x, y, w, h, radius, ink.stroke())
}

fn row(ptr<core.ui_core_t> ui, ptr<clip_t> c, int slot, f32 y) {
    var tint = c.color()
    if tint.ok { swatch(ui, tint, 18.0, y + 8.0, 22.0, 22.0, 6.0) } else {
        var p = ink.pic_t{}
        if c.kind != TEXT { p = ink.thumb_pic(c.text, 32.0, 32.0, c.kind == IMAGE) }
        if p.ok { ink.fill(ui, p, 18.0, y + 8.0, 22.0, 22.0, 6.0) } else {
            var symbol = 'doc.text'
            if c.kind == IMAGE { symbol = 'photo' } else if c.kind == FILES { symbol = paths.symbol(c.text) }
            ink.plate(ui, 16.0, y + 6.0, symbol)
        }
    }
    // The chord's place is there also while it is not shown.
    f32 end = 254.0
    if slot >= 0 && slot < 10 && pal.held {
        end -= pal.chord(ui, 274.0, y + 10.0, slot)
    }
    var t = first_line(c)
    // A line that was cut sits half a point lower in the model.
    f32 low = 11.0
    if str.ends(t, '…') || ink.width(t, 13.0, 400) > end - 52.0 { low = 11.5 }
    ink.cut(ui, 52.0, y + low, end - 52.0, t, 13.0, 400, ink.label())
}

pub fn draw(ptr<core.ui_core_t> ui) {
    if picks.len() == 0 {
        pal.nothing(ui, 0.0, pal.W, pal.TOP, pal.BOTTOM, 'magnifyingglass', none(pal.filter), '')
        return
    }
    var i = 0
    for i < lines.len() {
        var l = lines[i]
        var y = pal.TOP + l.y - pal.list.at
        if y > pal.H { break }
        if y > -40.0 && l.at < 0 { pal.section(ui, 16.0, y, title_of(l.title), i == 0) } else if y > -40.0 {
            var n = pick_of(i)
            var c = &all[l.at]
            pal.row_back(ui, 8.0, y, 274.0, 38.0, n == pal.selection)
            row(ui, c, l.slot, y)
            if pal.over_row(8.0, y, 274.0, 38.0) {
                if pal.pressed || pal.right { pal.selection = n }
                if pal.right { pal.wish = pal.TO_ACTIONS }
                if pal.pressed && pal.clicks == 2 { perform(pal.RUN) }
            }
            if c.kind != TEXT && pal.pulled(1000 + n, pal.over_row(8.0, y, 274.0, 38.0)) { mac.drag_out(c.text) }
        }
        i += 1
    }
}

// The right side; it does not scroll with the list.
pub fn draw_side(ptr<core.ui_core_t> ui) {
    if picks.len() == 0 { return }
    ink.round(ui, 290.0, pal.TOP, 1.0, pal.BOTTOM - pal.TOP, 0.0, ink.separator())
    preview(ui, chosen())
}

fn pick_of(int at):int {
    var a = 0
    var b = picks.len()
    for a < b {
        var m = (a + b) / 2
        if picks[m] < at { a = m + 1 } else { b = m }
    }
    return a
}

// --- the preview ------------------------------------------------------------------------------------------------------------

// What is known of the copy that is shown.
int shown = 0
int shown_version = 0
int letters = 0
int word_count = 0
int wide = 0
int high = 0
int bytes = 0
bool there = false
string sort = ''
string source = ''
string source_path = ''

reader.reader_t page = reader.reader_t{}

fn look(ptr<clip_t> c) {
    if shown == c.id && shown_version == version { return }
    shown = c.id
    shown_version = version
    page.begin()
    letters = 0
    word_count = 0
    wide = 0
    bytes = 0
    there = true
    str.assign(&sort, '')
    var app = mac.app_named(c.from)
    var tab = str.find(app, '\t', 0)
    if tab < 0 { tab = app.len() }
    str.assign(&source, str.sub(app, 0, tab))
    str.assign(&source_path, str.sub(app, tab + 1, app.len()))
    if c.kind == TEXT {
        var inside = false
        var i = 0
        for i < c.text.len() {
            var b = c.text[i] as int
            if (b & 0xc0) != 0x80 { letters += 1 }
            if str.blank(b) { inside = false } else if !inside {
                inside = true
                word_count += 1
            }
            i += 1
        }
        return
    }
    var f = str.split(mac.facts(c.text), 9)
    if f.len() >= 5 {
        there = f[0] != '-'
        bytes = str.number(f[1])
        str.assign(&sort, f[4])
    }
    f.deinit()
    if c.kind == IMAGE {
        // The size is at the start of a PNG.
        var m = mac.mapped(c.text)
        if m[0] != null {
            if m[1] > 24 {
                wide = big(m[0] as int + 16)
                high = big(m[0] as int + 20)
            }
            mac.unmap(m[0], m[1])
        }
    }
}

fn big(int at):int {
    var v = 0
    var i = 0
    for i < 4 {
        v = v << 8 | (*((at + i) as anyptr as ptr<u8>) as int)
        i += 1
    }
    return v
}

f32 fact_y = 0.0

// A line of the facts, from the bottom up.
fn fact(ptr<core.ui_core_t> ui, string label, string value, string icon, bool first) {
    f32 h = 27.0
    if icon.len() > 0 { h = 32.0 }
    fact_y -= h
    var y = fact_y + (h - 15.0) / 2.0
    var w = ink.text(ui, 303.0, y, label, 12.0, 400, ink.label2())
    f32 room = 435.0 - 22.0 - w
    if icon.len() > 0 { room -= 26.0 }
    var v = ink.text_pic(value, 12.0, 400, mac.MIDDLE, room, ink.label())
    ink.put(ui, v, 738.0 - v.width, y)
    if icon.len() > 0 { ink.put(ui, ink.icon_pic(icon, 20.0), 738.0 - v.width - 26.0, fact_y + 6.0) }
    if !first {
        fact_y -= 1.0
        ink.round(ui, 303.0, fact_y, 435.0, 1.0, 0.0, ink.divider())
    }
}

fn sort_name(ptr<clip_t> c):string {
    if sort.len() > 0 { return sort }
    var s = paths.sort(c.text)
    if s == 1 { return words.t('Image') }
    if s == 2 { return words.t('Movie') }
    if s == 3 { return words.t('Audio') }
    if s == 4 { return 'PDF' }
    return words.t('File')
}

fn preview(ptr<core.ui_core_t> ui, ptr<clip_t> c) {
    look(c)
    var tint = c.color()
    var sourced = source.len() > 0
    fact_y = pal.BOTTOM
    fact(ui, words.t('Copied'), mac.date(c.at, 0), '', false)
    if c.kind == TEXT {
        if !tint.ok {
            fact(ui, words.t('Words'), pal.grouped(word_count), '', false)
            fact(ui, words.t('Characters'), pal.grouped(letters), '', false)
            fact(ui, words.t('Type'), words.t('Text'), '', !sourced)
        } else { fact(ui, words.t('Type'), words.t('Color'), '', !sourced) }
    } else if c.kind == IMAGE {
        if there { fact(ui, words.t('Size'), mac.bytes(bytes), '', false) }
        if wide > 0 { fact(ui, words.t('Dimensions'), str.cat3(str.of(wide), '×', str.of(high)), '', false) }
        fact(ui, words.t('Type'), words.t('Image'), '', !sourced)
    } else {
        if there { fact(ui, words.t('Size'), mac.bytes(bytes), '', false) }
        fact(ui, words.t('Path'), paths.home(c.text), '', false)
        fact(ui, words.t('Type'), sort_name(c), '', !sourced)
    }
    if sourced { fact(ui, words.t('Source'), source, source_path, true) }
    ink.text(ui, 303.0, fact_y - 20.0, words.t('Information'), 11.0, 500, ink.label2())
    var end = fact_y - 32.0
    if tint.ok {
        swatch(ui, tint, 410.5, 66.0, 220.0, 130.0, 10.0)
        var t = ink.text_pic(c.text, 11.0, 400, mac.MONO | mac.MIDDLE, 435.0, ink.label())
        ink.put(ui, t, ink.half(520.5 - t.width / 2.0), 206.0)
    } else if c.kind == TEXT { text(ui, c.text, end) } else if c.kind == IMAGE {
        picture(ui, ink.thumb_pic(c.text, 435.0, end - pal.TOP, true), 'photo', end)
    } else if !there {
        var p = ink.symbol_pic('doc.badge.exclamationmark', 26.0, 400, mac.LAYERS, 0.0, ink.tertiary())
        ink.put(ui, p, ink.half(520.5 - p.width / 2.0), pal.TOP)
        ink.center(ui, 520.5, pal.TOP + p.height + 6.0, words.t('File is no longer available'), 12.0, 400, ink.tertiary())
    } else { picture(ui, ink.thumb_pic(c.text, 435.0, end - pal.TOP, false), paths.symbol(c.text), end) }
}

// A picture as large as the place above the facts lets it be.
fn picture(ptr<core.ui_core_t> ui, ink.pic_t p, string symbol, f32 end) {
    if !p.ok {
        var s = ink.symbol_pic(symbol, 26.0, 400, mac.LAYERS, 0.0, ink.tertiary())
        ink.put(ui, s, ink.half(520.5 - s.width / 2.0), pal.TOP)
        return
    }
    var by = 435.0 / p.w
    if (end - pal.TOP) / p.h < by { by = (end - pal.TOP) / p.h }
    var w = p.w * by
    var h = p.h * by
    ink.fill(ui, p, 520.5 - w / 2.0, pal.TOP, w, h, 10.0)
    pal.outline(ui, 520.5 - w / 2.0, pal.TOP, w, h, 10.0, ink.stroke())
}

fn text(ptr<core.ui_core_t> ui, string s, f32 end) {
    var view = end - pal.TOP
    if pal.over(291.0, pal.TOP, 459.0, view) && ui.ctx.input.scroll != 0.0 { page.pane.scroll(ui.ctx.input.scroll) }
    page.show(ui, s, 303.0, pal.TOP, 435.0, view, mac.MONO, 14.0, ink.label())
    page.pane.bar(ui, 71, pal.W, pal.TOP)
}

// --- what can be done -------------------------------------------------------------------------------------------------------

const PASTE = 0
const COPY = 1
const PASTE_PLAIN = 2

fn usual():int {
    var s = store.get('clipboard.action')
    if s == 'copy' { return COPY }
    if s == 'plain' { return PASTE_PLAIN }
    return PASTE
}

// What ↵ (0), ⌘↵ (1) and ⌃⌘↵ (2) do; -1 for nothing. The usual action takes ↵, and Paste its key.
fn action_of(int chord, ptr<clip_t> c):int {
    if !mac.can('paste') {
        if chord == 0 { return COPY }
        return -1
    }
    var first = usual()
    var plain = c.kind != IMAGE
    if first == PASTE_PLAIN && !plain { first = PASTE }
    var out = chord
    if chord == 0 { out = first } else if chord == first { out = PASTE }
    if out == PASTE_PLAIN && !plain { return -1 }
    return out
}

fn action_name(int what):string {
    if what == COPY { return words.t('Copy to Clipboard') }
    if what == PASTE { return pal.paste_name() }
    var to = pal.target_name()
    if to.len() == 0 { return words.t('Paste as Plain Text') }
    return words.tf('Paste as Plain Text to %@', to)
}

pub fn verb():string {
    if picks.len() == 0 { return '' }
    return action_name(action_of(0, chosen()))
}

fn header(ptr<clip_t> c):string {
    if c.kind == IMAGE { return words.t('Image') }
    if c.kind == FILES { return paths.name(c.text) }
    // On one line, each gap one space.
    var o = str.buf()
    var i = 0
    var n = 0
    for i < c.text.len() && n < 41 {
        if str.blank(c.text[i] as int) {
            if o.len() > 0 && i + 1 < c.text.len() && !str.blank(c.text[i + 1] as int) {
                o.byte(32)
                n += 1
            }
            i += 1
            continue
        }
        var size = str.rune(c.text, i)[1]
        o.add(str.sub(c.text, i, i + size))
        n += 1
        i += size
    }
    return str.runes(o.done(), 40)
}

fn looks(ptr<clip_t> c):bool { return c.kind == IMAGE || (c.kind == FILES && paths.previews(c.text)) }

pub fn actions() {
    if picks.len() == 0 { return }
    var c = chosen()
    menu.begin(header(c))
    var chord = 0
    for chord < 3 {
        var what = action_of(chord, c)
        var keys = '↵'
        if chord == 1 { keys = '⌘↵' } else if chord == 2 { keys = '⌃⌘↵' }
        var symbol = 'doc.on.doc'
        if what == PASTE { symbol = pal.paste_symbol('doc.on.clipboard') } else if what == PASTE_PLAIN { symbol = pal.paste_symbol('doc.plaintext') }
        if what >= 0 { menu.add(pal.RUN + chord, action_name(what), symbol, keys) }
        chord += 1
    }
    if mac.can('paste') { menu.add(pal.KEEP, words.t('Paste and Keep Window Open'), pal.paste_symbol('macwindow'), '⌥↵') }
    if c.kind == TEXT {
        if mac.can('edit') { menu.add(pal.EDIT, words.t('Edit Entry'), 'pencil', '⌘E') }
        menu.part()
    }
    if c.pin > 0 { menu.add(pal.PIN, words.t('Unpin Entry'), 'pin.slash', '⌘.') } else { menu.add(pal.PIN, words.t('Pin Entry'), 'pin', '⌘.') }
    if c.kind != TEXT {
        menu.part()
        menu.add(pal.SHOW, words.t('Show in Finder'), 'folder', '⌘F')
    }
    if looks(c) && mac.can('quick-look') { menu.add(pal.LOOK, words.t('Quick Look'), 'eye', '⌘Y') }
    if c.kind == FILES {
        menu.add(pal.OPEN, words.t('Open'), 'arrow.up.forward.app', '')
        menu.add(pal.COPY_PATH, words.t('Copy Path'), 'doc.on.clipboard', '')
    }
    menu.add(pal.DELETE, words.t('Delete Entry'), 'trash', '⌃X')
    menu.part()
    menu.danger()
    menu.add(pal.DELETE_ALL, words.t('Delete All Entries'), 'trash', '⌃⇧X')
    menu.danger()
}

// Puts it on the pasteboard; false when its file is gone.
fn put(ptr<clip_t> c, bool plain):bool {
    if c.kind == TEXT || plain {
        mac.clip_text(c.text)
        return true
    }
    var ok = false
    if c.kind == IMAGE { ok = mac.clip_image(c.text) } else { ok = mac.clip_files(c.text) }
    if !ok { missing(c) }
    return ok
}

fn missing(ptr<clip_t> c) {
    if c.kind == IMAGE { hud.say(words.t('That image is no longer available.'), hud.BAD) } else if c.kind == FILES { hud.say(words.t('That file has moved or been deleted.'), hud.BAD) }
}

// What was used is the newest again, unless it is pinned.
fn promote(int id) {
    var i = find(id)
    if i < 0 || i == all.len() - 1 || all[i].pin > 0 { return }
    newest(i)
}

fn newest(int i) {
    var c = all[i]
    c.at = pal.clock()
    str.remove<clip_t>(&all, i)
    all.push(c)
    version += 1
    write()
}

fn run(int what, ptr<clip_t> c) {
    var id = c.id
    if what == COPY { pal.leave = 2 } else { pal.leave = 1 }
    if !put(c, what == PASTE_PLAIN) { return }
    if what != COPY { mac.paste(80) }
    promote(id)
    follow(id)
}

fn there_now(ptr<clip_t> c):bool {
    if str.starts(mac.facts(c.text), '-') {
        missing(c)
        return false
    }
    return true
}

fn delete(ptr<clip_t> c) {
    var i = find(c.id)
    release(c)
    str.remove<clip_t>(&all, i)
    version += 1
    write()
    mac.no_quick_look()
}

pub fn clear() {
    load()
    var n = 0
    var i = 0
    for i < all.len() {
        if all[i].pin > 0 {
            all[n] = all[i]
            n += 1
        } else { release(&all[i]) }
        i += 1
    }
    str.cut<clip_t>(&all, n)
    version += 1
    write()
    mac.no_quick_look()
}

// Asks first.
pub fn ask_clear() {
    dialog.ask(dialog.NO_MORE, 'doc.on.doc', words.t('Delete All Entries'), words.t('Are you sure you want to delete all clipboard history entries? Pinned entries are kept.'), words.t('Delete All'), words.t('Cancel'), dialog.GRAVE, clear)
}

int edited = 0

fn save() {
    var text = dialog.text
    var i = find(edited)
    if text.len() == 0 { return }
    if str.count(text) > 32000 {
        hud.say(words.tf('Too long to save. Keep it under %@ characters.', pal.grouped(32000)), hud.BAD)
        return
    }
    mac.clip_text(text)
    if i < 0 { return }
    str.assign(&all[i].text, text)
    all[i].form = 0
    version += 1
    if all[i].pin > 0 || i == all.len() - 1 { write() } else { newest(i) }
    if pal.mode != pal.CLIPS { return }
    if !passes(&all[find(edited)], pal.filter) { pal.filter = 0 }
    if !answers(&all[find(edited)], str.lower(str.trim(pal.query.text))) { pal.query.write('') }
    follow(edited)
}

pub fn perform(int what):bool {
    if what == pal.DELETE_ALL {
        ask_clear()
        return true
    }
    if what >= pal.SLOT {
        var n = what - pal.SLOT
        if n >= picks.len() || lines[picks[n]].slot != n { return false }
        run(action_of(0, &all[lines[picks[n]].at]), &all[lines[picks[n]].at])
        return true
    }
    if picks.len() == 0 { return false }
    var c = chosen()
    if what == pal.RUN || what == pal.SECOND || what == pal.THIRD {
        var act = action_of(what - pal.RUN, c)
        if act < 0 { return false }
        run(act, c)
    } else if what == pal.KEEP {
        if !mac.can('paste') { return false }
        if put(c, false) { mac.paste(50) }
    } else if what == pal.PIN {
        var id = c.id
        if c.pin > 0 {
            c.pin = 0
            newest(find(id))
        } else {
            var top = 0
            var i = 0
            for i < all.len() {
                if all[i].pin > top { top = all[i].pin }
                i += 1
            }
            c.pin = top + 1
            version += 1
            write()
        }
        follow(id)
    } else if what == pal.DELETE { delete(c) } else if what == pal.EDIT {
        if c.kind != TEXT || !mac.can('edit') { return false }
        edited = c.id
        str.assign(&dialog.text, c.text)
        dialog.ask(dialog.TEXT, '', words.t('Edit Entry'), words.tf('%@↵ saves.', mac.COMMAND), words.t('Save'), words.t('Cancel'), dialog.PLAIN, save)
    } else if c.kind == TEXT { return false } else if what == pal.SHOW {
        if there_now(c) {
            pal.leave = 2
            mac.reveal(c.text)
        }
    } else if what == pal.LOOK {
        if !looks(c) { return false }
        if mac.quick_looking() { mac.no_quick_look() } else if there_now(c) { mac.quick_look(c.text) }
    } else if what == pal.OPEN {
        if there_now(c) {
            pal.leave = 2
            mac.open(c.text)
        }
    } else if what == pal.COPY_PATH {
        pal.leave = 2
        mac.clip_text(c.text)
        add(TEXT, '', c.text)
        hud.say(words.t('Copied path'), hud.GOOD)
    } else { return false }
    return true
}

// --- one after the other ----------------------------------------------------------------------------------------------------

// Each press of Paste Sequentially gives the next older copy, as the history was when it began.
vec<int> walk = []
int walk_at = 0
f64 walk_time = 0.0
int walk_last = 0

pub fn paste_next() {
    if walk_time > 0.0 && pal.now - walk_time < 0.25 { return }
    if mac.target().len() == 0 { return }
    load()
    // A new copy, or a long pause, begins again with the newest.
    if walk_time == 0.0 || pal.now - walk_time >= 60.0 || last_id != walk_last {
        if walk.cap() == 0 { walk = vec<int>.alloc(&ac.heap, 0, 0) }
        str.clear<int>(&walk)
        var i = all.len() - 1
        for i >= 0 {
            walk.push(all[i].id)
            i -= 1
        }
        walk_at = 0
        walk_last = last_id
    }
    for walk_at < walk.len() {
        var i = find(walk[walk_at])
        walk_at += 1
        if i < 0 || !put(&all[i], false) { continue }
        walk_time = pal.now
        if pal.leave == 0 { pal.leave = 1 }
        if !mac.paste(50) { hud.say(words.t('Couldn’t paste. The item is on the clipboard.'), hud.BAD) }
        return
    }
    hud.say(words.t('Nothing left to paste'), hud.PLAIN)
}
