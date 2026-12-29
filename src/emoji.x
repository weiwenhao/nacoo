// emoji.x: emoji and symbols: a grid in sections, what was used last and pinned, and the search over names and keywords
import allocator as ac
import cpui.src.core
import libc
import nacoo.src.fuzzy
import nacoo.src.ink
import nacoo.src.mac
import nacoo.src.menu
import nacoo.src.motion
import nacoo.src.pal
import nacoo.src.store
import nacoo.src.str
import nacoo.src.words

// An emoji: where its parts stand in the table, and the folded ones in the copy that is searched.
type glyph_t = struct {
    u32 at
    u32 name
    u32 fold
    u32 more // its keywords, with commas or a tab between
    u16 n
    u16 name_n
    u16 fold_n
    u16 more_n
    u8 kind
    bool tone
    u8 bonus // for being used often, while a query is answered
}

vec<glyph_t> glyphs = []
int table = 0
string folded = ''

// What was used, the newest first, and what was pinned.
type used_t = struct {
    string glyph
    int at // among the glyphs, -1 when it is not there
    int uses
    f64 last
    int pin
}

vec<used_t> used = []
// Counts changes.
int version = 1

pub fn start() {
    glyphs = vec<glyph_t>.alloc(&ac.heap, glyph_t{}, 0)
    used = vec<used_t>.alloc(&ac.heap, used_t{}, 0)
    parts = vec<part_t>.alloc(&ac.heap, part_t{}, 0)
    cells = vec<int>.alloc(&ac.heap, 0, 0)
}

// --- the table --------------------------------------------------------------------------------------------------------------

const KINDS = 'sp an fd ac tp ob sy fl xa xc xm xs xj xk '

fn byte(int at):int { return *(at as anyptr as ptr<u8>) as int }

// Where the field that begins at `from` ends.
fn stop(int base, int from):int {
    var i = from
    for byte(base + i) != 9 && byte(base + i) != 10 {
        i += 1
    }
    return i
}

fn load() {
    if glyphs.len() > 0 { return }
    var t = mac.data(1)
    table = t[0] as int
    folded = str.keep(mac.fold(str.at(t[0], t[1])))
    var other = folded.ref() as int
    var chinese = str.has(str.cat('\n', mac.languages()), '\nzh')
    var a = 0
    var b = 0
    for a < t[1] {
        var g = glyph_t{at: a as u32}
        var end = stop(table, a)
        g.n = (end - a) as u16
        var kind = str.find(KINDS, str.at((table + end + 1) as anyptr, 2), 0) / 3
        g.kind = kind as u8
        end = stop(table, end + 1)
        g.tone = byte(table + end + 1) == 49
        end = stop(table, end + 1)
        g.name = (end + 1) as u32
        end = stop(table, end + 1)
        g.name_n = (end - (g.name as int)) as u16
        a = stop(table, stop(table, end + 1) + 1) + 1
        // The copy has the same fields, though not at the same places.
        end = stop(other, stop(other, stop(other, b) + 1) + 1)
        g.fold = (end + 1) as u32
        end = stop(other, end + 1)
        g.fold_n = (end - (g.fold as int)) as u16
        g.more = (end + 1) as u32
        end = stop(other, end + 1)
        b = stop(other, end + 1) + 1
        if chinese { end = b - 1 }
        g.more_n = (end - (g.more as int)) as u16
        glyphs.push(g)
    }
    read()
}

fn shape(int at):string { return str.at((table + (glyphs[at].at as int)) as anyptr, glyphs[at].n as int) }

fn find(string glyph):int {
    var i = 0
    for i < glyphs.len() {
        if (glyphs[i].n as int) == glyph.len() && libc.memcmp((table + (glyphs[i].at as int)) as anyptr, glyph.ref(), glyph.len() as u64) == 0 { return i }
        i += 1
    }
    return -1
}

// As it is pasted, in the skin tone of the settings.
fn toned(int at):string {
    var s = shape(at)
    var tone = store.num('emoji.tone', 0)
    if !glyphs[at].tone || tone < 1 || tone > 5 { return s }
    var o = str.buf()
    var i = 0
    for i < s.len() {
        // The mark that asks for a colored picture goes: the tone does so itself.
        if s[i] == 0xef && i + 2 < s.len() && s[i + 1] == 0xb8 && s[i + 2] == 0x8f {
            i += 3
            continue
        }
        o.byte(s[i] as int)
        i += 1
    }
    o.byte(0xf0)
    o.byte(0x9f)
    o.byte(0x8f)
    o.byte(0xba + tone)
    return o.done()
}

// --- what was used and pinned -----------------------------------------------------------------------------------------------

const MOST = 300

fn read() {
    var i = 0
    for i < used.len() {
        str.drop(&used[i].glyph)
        i += 1
    }
    str.clear<used_t>(&used)
    var got = str.read_file(store.path('emoji'))
    var b = got[1]
    var lines = str.split(str.at(b.ref(), b.len()), 10)
    b.b.deinit()
    i = 0
    for i < lines.len() {
        var p = str.split(lines[i], 9)
        if p.len() == 4 { used.push(used_t{glyph: str.keep(p[0]), at: find(p[0]), uses: str.number(p[1]), last: str.number(p[2]) as f64, pin: str.number(p[3])}) }
        p.deinit()
        i += 1
    }
    lines.deinit()
    version += 1
}

fn write() {
    var o = str.buf()
    var i = 0
    for i < used.len() {
        if used[i].uses == 0 && used[i].pin == 0 {
            i += 1
            continue
        }
        o.add(used[i].glyph)
        o.byte(9)
        o.num(used[i].uses)
        o.byte(9)
        o.num(used[i].last as int)
        o.byte(9)
        o.num(used[i].pin)
        o.byte(10)
        i += 1
    }
    str.write_file(store.path('emoji'), o.ref(), o.len())
    o.b.deinit()
    version += 1
}

fn record_of(int glyph):int {
    var i = 0
    for i < used.len() && used[i].at != glyph {
        i += 1
    }
    return i
}

fn count_use(int glyph) {
    var i = record_of(glyph)
    var u = used_t{glyph: '', at: glyph}
    if i < used.len() {
        u = used[i]
        str.remove<used_t>(&used, i)
    } else { u.glyph = str.keep(shape(glyph)) }
    u.uses += 1
    u.last = pal.clock()
    str.insert<used_t>(&used, 0, u)
    if used.len() > MOST {
        // The oldest that is not pinned goes.
        i = used.len() - 1
        for i > 0 && used[i].pin > 0 {
            i -= 1
        }
        str.drop(&used[i].glyph)
        str.remove<used_t>(&used, i)
    }
    write()
}

// The pinned one after the place `pin`, -1 when there is none.
fn pinned_after(int pin):int {
    var best = -1
    var i = 0
    for i < used.len() {
        if used[i].at >= 0 && used[i].pin > pin && (best < 0 || used[i].pin < used[best].pin) { best = i }
        i += 1
    }
    return best
}

// Its place among the pinned, -1 when it is not there, and how many there are.
fn pinned(int glyph):(int, int) {
    var at = -1
    var n = 0
    var k = pinned_after(0)
    for k >= 0 {
        if used[k].at == glyph { at = n }
        n += 1
        k = pinned_after(used[k].pin)
    }
    return (at, n)
}

// --- the grid ---------------------------------------------------------------------------------------------------------------

type part_t = struct {
    int title
    int start
    int n
    f32 y
}

vec<part_t> parts = []
vec<int> cells = []
string asked = ''
int asked_filter = 0
int asked_columns = 0
int seen = 0
// ⌘+ and ⌘− change the columns only for this visit.
int zoomed = 0

const PINNED = -3
const OFTEN = -2
const RESULTS = -1
const INSET = 16.0
const GAP = 8.0

fn usual():int { return store.num('emoji.columns', 8) }

fn columns():int {
    if zoomed > 0 { return zoomed }
    return usual()
}

fn side():f32 {
    var n = columns() as f32
    return (pal.W - 2.0 * INSET - GAP * (n - 1.0)) / n
}

pub fn leave() { zoomed = 0 }

fn close_part(int title, int start) {
    if cells.len() > start { parts.push(part_t{title: title, start: start, n: cells.len() - start}) }
}

fn add_pinned() {
    var start = cells.len()
    var k = pinned_after(0)
    for k >= 0 {
        cells.push(used[k].at)
        k = pinned_after(used[k].pin)
    }
    close_part(PINNED, start)
}

// Two rows of the latest.
fn add_often() {
    var start = cells.len()
    var i = 0
    for i < used.len() && cells.len() - start < 2 * columns() {
        if used[i].at >= 0 && used[i].uses > 0 { cells.push(used[i].at) }
        i += 1
    }
    close_part(OFTEN, start)
}

fn add_kind(int kind) {
    var start = cells.len()
    var i = 0
    for i < glyphs.len() {
        if (glyphs[i].kind as int) == kind { cells.push(i) }
        i += 1
    }
    close_part(kind, start)
}

// How high the list is, with its margins.
pub f32 tall = 0.0

pub fn update() {
    load()
    if asked == pal.query.text && asked_filter == pal.filter && asked_columns == columns() && seen == version { return }
    str.assign(&asked, pal.query.text)
    asked_filter = pal.filter
    asked_columns = columns()
    seen = version
    str.clear<part_t>(&parts)
    str.clear<int>(&cells)
    if str.trim(asked).len() > 0 { search() } else {
        if pal.filter < 2 { add_pinned() }
        if pal.filter == 0 || pal.filter == 2 { add_often() }
        var k = 0
        for k < 14 {
            if pal.filter == 0 || pal.filter == k + 3 { add_kind(k) }
            k += 1
        }
    }
    f32 y = 4.0
    var i = 0
    for i < parts.len() {
        parts[i].y = y
        y += head(i) + rows(i) as f32 * (side() + GAP) - GAP
        i += 1
    }
    tall = y + 8.0
}

fn head(int part):f32 {
    if part == 0 { return 26.0 }
    return 36.0
}

fn rows(int part):int { return (parts[part].n + columns() - 1) / columns() }

pub fn count():int { return cells.len() }

fn part_of(int cell):int {
    var i = parts.len() - 1
    for i > 0 && cell < parts[i].start {
        i -= 1
    }
    return i
}

// A row up or down, in the same column where there is one.
pub fn step(int by) {
    var p = part_of(pal.selection)
    var c = columns()
    var at = pal.selection - parts[p].start
    if by > 0 {
        if at + c < parts[p].n { pal.selection += c } else if at / c < (parts[p].n - 1) / c { pal.selection = parts[p].start + parts[p].n - 1 } else if p + 1 < parts.len() {
            pal.selection = parts[p + 1].start + least(at % c, parts[p + 1].n - 1)
        }
    } else if at >= c { pal.selection -= c } else if p > 0 {
        var n = parts[p - 1].n
        pal.selection = parts[p - 1].start + least((n - 1) / c * c + at % c, n - 1)
    }
}

fn least(int a, int b):int {
    if a < b { return a }
    return b
}

pub fn reveal() {
    if cells.len() == 0 { return }
    var p = part_of(pal.selection)
    var row = (pal.selection - parts[p].start) / columns()
    if p == 0 && row == 0 {
        pal.list.at = 0.0
        return
    }
    var y = parts[p].y + head(p) + row as f32 * (side() + GAP)
    var end = y + side()
    if row < rows(p) - 1 { end += GAP }
    pal.list.reveal(y, end)
}

// --- the search -------------------------------------------------------------------------------------------------------------

// `term` stands in the text where a word begins.
fn begins(string term, int at, int n):bool {
    var i = fuzzy.find(term, at, n, 0)
    for i >= 0 {
        if i == 0 || !fuzzy.letter(byte(at + i - 1)) { return true }
        i = fuzzy.find(term, at, n, i + 1)
    }
    return false
}

// A keyword that fits only loosely gives less than nothing, and is still an answer.
const NO_ANSWER = -100000

// A whole word at the name's start is nearly as good as the whole name; words here and there are less than any phrase.
fn answer(string q, vec<string> terms, ptr<glyph_t> g):int {
    var name = folded.ref() as int + (g.fold as int)
    var more = folded.ref() as int + (g.more as int)
    var name_n = g.fold_n as int
    var more_n = g.more_n as int
    var named = true
    var i = 0
    for terms.len() > 1 && i < terms.len() {
        if !begins(terms[i], name, name_n) {
            if str.has(terms[i], ',') || !begins(terms[i], more, more_n) { return NO_ANSWER }
            named = false
        }
        i += 1
    }
    var best = fuzzy.score(q, name, name_n)
    if best == fuzzy.EXACT { return best }
    var loose = 0
    if best < 60000 { loose = best }
    if best == 0 { best = NO_ANSWER }
    if best > 80000 && !fuzzy.letter(byte(name + q.len())) { best = 95000 - fuzzy.count(name, name_n) }
    if terms.len() > 1 {
        var s = 50000 + loose
        if named { s += 10000 }
        if s > best { best = s }
    }
    if more_n == 0 || fuzzy.score(q, more, more_n) == 0 { return best }
    var from = 0
    i = 0
    for i <= more_n {
        if i == more_n || byte(more + i) == 44 || byte(more + i) == 9 {
            var s = fuzzy.score(q, more + from, i - from)
            var exact = s == fuzzy.EXACT
            if exact { s = 95000 }
            if s > 0 && s - 500 > best { best = s - 500 }
            if exact { return best }
            from = i + 1
        }
        i += 1
    }
    return best
}

fn search() {
    var q = str.trim(mac.fold(asked))
    if q.len() > 2 && q[0] == 58 && q[q.len() - 1] == 58 { q = str.sub(q, 1, q.len() - 1) }
    var terms = str.words(q)
    var o = str.buf()
    var i = 0
    for i < terms.len() {
        if i > 0 { o.byte(32) }
        o.add(terms[i])
        i += 1
    }
    q = o.done()
    reward()
    var got = vec<int>.alloc(&ac.heap, 0, 0)
    i = 0
    for i < glyphs.len() && q.len() > 0 {
        var s = answer(q, terms, &glyphs[i])
        // Equal ones stay as they stand in the table.
        if s > NO_ANSWER { got.push((s + (glyphs[i].bonus as int)) << 16 | (0xffff - i)) }
        i += 1
    }
    fuzzy.sort(got)
    i = 0
    for i < got.len() && i < 320 {
        var at = 0xffff - (got[i] & 0xffff)
        if passes(at) { cells.push(at) }
        i += 1
    }
    close_part(RESULTS, 0)
    got.deinit()
    terms.deinit()
}

// The hundred that are used most come first among equals.
fn reward() {
    var order = vec<int>.alloc(&ac.heap, 0, 0)
    var i = 0
    for i < glyphs.len() {
        glyphs[i].bonus = 0
        i += 1
    }
    i = 0
    for i < used.len() {
        if used[i].at >= 0 && used[i].uses > 0 { order.push(used[i].uses << 40 | ((used[i].last as int) & 0xffffffff)) }
        i += 1
    }
    fuzzy.sort(order)
    i = 0
    for i < used.len() {
        var k = 0
        var key = used[i].uses << 40 | ((used[i].last as int) & 0xffffffff)
        for k < order.len() && order[k] != key {
            k += 1
        }
        if k < order.len() && k < 100 { glyphs[used[i].at].bonus = (100 - k) as u8 }
        i += 1
    }
    order.deinit()
}

fn passes(int at):bool {
    if pal.filter == 0 { return true }
    if pal.filter == 1 { return pinned(at)[0] >= 0 }
    if pal.filter > 2 { return (glyphs[at].kind as int) == pal.filter - 3 }
    var n = 0
    var i = 0
    for i < used.len() && n < 2 * columns() {
        if used[i].at == at && used[i].uses > 0 { return true }
        if used[i].at >= 0 && used[i].uses > 0 { n += 1 }
        i += 1
    }
    return false
}

// --- drawing ----------------------------------------------------------------------------------------------------------------

fn title(int t):string {
    if t == PINNED { return words.t('Pinned') }
    if t == OFTEN { return words.t('Frequently Used') }
    if t == RESULTS { return words.t('Results') }
    if t == 0 { return words.t('Smileys & People') }
    if t == 1 { return words.t('Animals & Nature') }
    if t == 2 { return words.t('Food & Drink') }
    if t == 3 { return words.t('Activity') }
    if t == 4 { return words.t('Travel & Places') }
    if t == 5 { return words.t('Objects') }
    if t == 6 { return words.t('Symbols') }
    if t == 7 { return words.t('Flags') }
    if t == 8 { return words.t('Arrows') }
    if t == 9 { return words.t('Currency') }
    if t == 10 { return words.t('Math') }
    if t == 11 { return words.t('Shapes & Punctuation') }
    if t == 12 { return words.t('CJK Symbols') }
    return words.t('Keys & Technical')
}

const FILTERS = 17

pub fn filter_name(int f):string {
    if f == 0 { return words.t('All Categories') }
    if f < 3 { return title(f + PINNED - 1) }
    return title(f - 3)
}

pub fn filter_symbol(int f):string {
    var names = str.split('square.grid.3x3.square pin clock face.smiling pawprint pizza.slice gamecontroller paperplane lightbulb number.sign flag arrow.up.right dollarsign squareroot triangle globe command', 32)
    var s = names[f]
    names.deinit()
    return s
}

pub fn filters() {
    menu.begin('')
    var f = 0
    for f < FILTERS {
        menu.add(f + 1, filter_name(f), filter_symbol(f), '')
        if f == 1 { menu.part() }
        f += 1
    }
    menu.show(menu.FILTER, pal.filter, 220.0)
}

pub fn draw(ptr<core.ui_core_t> ui) {
    if cells.len() == 0 {
        pal.nothing(ui, 0.0, pal.W, pal.TOP, pal.BOTTOM, 'magnifyingglass', words.t('No emoji found'), '')
        return
    }
    var c = columns()
    var pitch = side() + GAP
    var p = 0
    for p < parts.len() {
        var top = pal.TOP + parts[p].y - pal.list.at
        var y = top + head(p)
        var n = rows(p)
        if top > pal.H { break }
        if top > -40.0 {
            var w = ink.text(ui, INSET, y - 22.0, title(parts[p].title), 11.0, 500, ink.secondary())
            ink.put(ui, ink.text_pic(pal.grouped(parts[p].n), 11.0, 500, mac.DIGITS, 0.0, ink.tertiary()), INSET + w + 6.0, y - 22.0)
        }
        var row = 0
        if y < 0.0 { row = ((0.0 - y) / pitch) as int }
        for row < n {
            var ry = y + row as f32 * pitch
            if ry > pal.H { break }
            var i = row * c
            for i < (row + 1) * c && i < parts[p].n {
                cell(ui, parts[p].start + i, INSET + (i % c) as f32 * pitch, ry)
                i += 1
            }
            row += 1
        }
        p += 1
    }
}

fn glyph_size():f32 {
    var size = side() * 0.48
    if size < 30.0 { return 30.0 }
    if size > 52.0 { return 52.0 }
    return size
}

fn cell(ptr<core.ui_core_t> ui, int n, f32 at_x, f32 at_y) {
    var x = ink.half(at_x)
    var y = ink.half(at_y)
    var w = ink.half(at_x + side()) - x
    var h = ink.half(at_y + side()) - y
    var chosen = n == pal.selection
    var near = pal.moved && pal.over_row(x, y, w, h)
    var back = ink.cell()
    if chosen { back = ink.selection() } else if near { back = ink.row_hover() }
    ink.round(ui, x, y, w, h, 12.0, back)
    if chosen { ink.fill_faint(ui, glow(cells[n]), x, y, w, h, 12.0, 0.76 * 0.25) }
    // What is not a picture has the color of a text.
    var c = ink.primary()
    if glyphs[cells[n]].kind > 7 { c = ink.label() }
    var pic = ink.text_pic(toned(cells[n]), glyph_size(), 400, mac.SYSTEM, 0.0, c)
    ink.put(ui, pic, ink.half(at_x + (side() - pic.width) / 2.0), ink.half(at_y + (side() - pic.height) / 2.0 + 0.5))
    var much = motion.hover(1000 + n, near)
    if chosen {
        pal.border(ui, x, y, w, h, 12.0, 2.0, ink.cell_chosen())
        pal.border(ui, x, y, w, h, 12.0, 2.0, ink.fade(glow_mean, 0.76 * 0.30))
        pal.border(ui, x + 2.0, y + 2.0, w - 4.0, h - 4.0, 10.0, 1.0, ink.cell_inside())
    } else if much > 0.0 {
        pal.border(ui, x, y, w, h, 12.0, 2.0, ink.fade(ink.cell_hover(), much))
        pal.border(ui, x + 2.0, y + 2.0, w - 4.0, h - 4.0, 10.0, 1.0, ink.fade(ink.cell_inside(), much))
    }
    if pal.tapped_row(1000 + n, x, y, w, h) {
        pal.selection = n
        if pal.clicks == 2 { perform(pal.RUN) }
    } else if pal.right && pal.over_row(x, y, w, h) {
        pal.selection = n
        pal.wish = pal.TO_ACTIONS
    }
}

// The selected cell takes the colors of its emoji: the emoji large and blurred, worked out small as it has no edges.
const GLOW = 21
u64 glow_key = 0
ink.pic_t glow_pic = ink.pic_t{}
u32 glow_mean = 0

fn glow(int at):ink.pic_t {
    var s = toned(at)
    var key = str.hash(s) ^ (columns() as u64)
    if key == glow_key && glow_pic.ok { return glow_pic }
    glow_key = key
    if glow_pic.ok { glow_pic.bitmap.rgba.deinit() }
    // The picture the cell shows.
    var pic = ink.text_pic(s, glyph_size(), 400, mac.SYSTEM, 0.0, ink.primary())
    glow_pic = ink.pic_t{}
    if !pic.ok { return glow_pic }
    // The numbers are those that come nearest to SwiftUI's blur of the emoji at 1.6 times the cell, in pixels of the emoji.
    var one = mac.scale * glyph_size() / (1.38 * side())
    var out = ink.blurred(pic, GLOW, side() / GLOW as f32 * one, 0.26 * side() * one, -0.05 * side() * one, -0.025 * side() * one, 2.0)
    glow_pic = out[0]
    glow_mean = out[1]
    return glow_pic
}

// --- what can be done -------------------------------------------------------------------------------------------------------

pub fn verb():string {
    if cells.len() == 0 { return '' }
    if !mac.can('paste') { return words.t('Copy to Clipboard') }
    return pal.paste_name()
}

// Each word with a large first letter, as the system does it: 1St Place Medal.
fn capitals(string s):string {
    var o = str.buf()
    var inside = false
    var i = 0
    for i < s.len() {
        var c = s[i] as int
        if c >= 97 && c <= 122 && !inside { c -= 32 }
        inside = c >= 128 || c == 39 || (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
        o.byte(c)
        i += 1
    }
    return o.done()
}

pub fn actions() {
    var at = cells[pal.selection]
    var g = &glyphs[at]
    menu.begin(capitals(str.at((table + (g.name as int)) as anyptr, g.name_n as int)))
    if mac.can('paste') {
        menu.add(pal.RUN, pal.paste_name(), pal.paste_symbol('doc.on.clipboard'), '↵')
        menu.add(pal.SECOND, words.t('Copy to Clipboard'), 'doc.on.doc', '⌘↵')
        menu.add(pal.KEEP, words.t('Paste and Keep Window Open'), pal.paste_symbol('macwindow'), '⌥↵')
    } else { menu.add(pal.RUN, verb(), 'doc.on.doc', '↵') }
    var noun = words.t('Emoji')
    if g.kind == 6 || g.kind > 7 { noun = words.t('Symbol') }
    var pin = pinned(at)
    if pin[0] < 0 { menu.add(pal.PIN, words.tf('Pin %@', noun), 'pin', '⌘.') } else { menu.add(pal.PIN, words.tf('Unpin %@', noun), 'pin.slash', '⌘.') }
    menu.part()
    if pin[0] >= 0 {
        menu.add(pal.UP, words.t('Move Up in Pinned'), 'arrow.up', '⌥⌘↑')
        menu.off(pin[0] == 0)
        menu.add(pal.DOWN, words.t('Move Down in Pinned'), 'arrow.down', '⌥⌘↓')
        menu.off(pin[0] == pin[1] - 1)
    }
    menu.add(pal.ACTUAL, words.t('Actual Size'), 'magnifyingglass', '⌘0')
    menu.part()
    menu.off(columns() == usual())
    menu.add(pal.BIGGER, words.t('Zoom In'), 'plus.magnifyingglass', '⌘+')
    menu.off(columns() == 6)
    menu.add(pal.SMALLER, words.t('Zoom Out'), 'minus.magnifyingglass', '⌘-')
    menu.off(columns() == 10)
}

fn toggle(int glyph) {
    var pin = pinned(glyph)
    var i = record_of(glyph)
    if pin[0] >= 0 { used[i].pin = 0 } else {
        if i == used.len() { used.push(used_t{glyph: str.keep(shape(glyph)), at: glyph}) }
        var last = pinned_after(0)
        var top = 0
        for last >= 0 {
            top = used[last].pin
            last = pinned_after(top)
        }
        used[i].pin = top + 1
    }
    write()
    // The selection stays on what it was on; a pin that went leaves its place to the next.
    if str.trim(asked).len() > 0 { return }
    if pin[0] == pal.selection && pal.filter < 2 { pal.selection = least(pal.selection, most(pin[1] - 2, 0)) } else if pal.filter == 0 {
        if pin[0] < 0 { pal.selection += 1 } else { pal.selection -= 1 }
    }
    pal.follow = 2
}

fn most(int a, int b):int {
    if a > b { return a }
    return b
}

fn shift(int glyph, int by) {
    var pin = pinned(glyph)
    if pin[0] < 0 || pin[0] + by < 0 || pin[0] + by >= pin[1] { return }
    var a = record_of(glyph)
    var b = pinned_after(0)
    var k = 0
    for k < pin[0] + by {
        b = pinned_after(used[b].pin)
        k += 1
    }
    var place = used[a].pin
    used[a].pin = used[b].pin
    used[b].pin = place
    write()
    if str.trim(asked).len() == 0 && pal.filter < 2 && pal.selection == pin[0] { pal.selection += by }
    pal.follow = 2
}

fn zoom(int to):bool {
    if to < 6 || to > 10 || to == columns() { return true }
    zoomed = to
    pal.follow = 2
    return true
}

// What is used moves among those used last: the selection follows what it was on.
fn use_here(int glyph) {
    var part = part_of(pal.selection)
    var title = parts[part].title
    var start = parts[part].start
    var before = cells.len()
    count_use(glyph)
    update()
    if title == RESULTS || title == PINNED { return }
    if title != OFTEN {
        pal.selection += cells.len() - before
        return
    }
    var i = start
    for i < cells.len() - 1 && cells[i] != glyph {
        i += 1
    }
    pal.selection = i
}

pub fn perform(int what):bool {
    if cells.len() == 0 { return false }
    var at = cells[pal.selection]
    if !mac.can('paste') {
        if what == pal.RUN { what = pal.SECOND } else if what == pal.KEEP { return false }
    }
    if what == pal.RUN || what == pal.SECOND {
        if what == pal.RUN { pal.leave = 1 } else { pal.leave = 2 }
        mac.clip_text(toned(at))
        if what == pal.RUN { mac.paste(80) }
        count_use(at)
    } else if what == pal.KEEP {
        mac.clip_text(toned(at))
        mac.paste(50)
        use_here(at)
    } else if what == pal.PIN { toggle(at) } else if what == pal.UP { shift(at, -1) } else if what == pal.DOWN { shift(at, 1) } else if what == pal.ACTUAL { return zoom(usual()) } else if what == pal.BIGGER { return zoom(columns() - 1) } else if what == pal.SMALLER { return zoom(columns() + 1) } else { return false }
    return true
}
