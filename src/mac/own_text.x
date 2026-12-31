#!target darwin
mod mac

// own_text.x: text drawn by the engine, with the system's fonts as the system sets them: San Francisco with the weights and the
// tracking that its sizes have, PingFang behind it for Chinese. No picture is kept of it; glyphs are the engine's to keep.
// What has emoji in it, and what is asked for with NATIVE, is left to the system (mac_text).
import allocator as ac
import cpui.src.core
import cpui.src.font as fonts
import cpui.src.render
import libc
import nacoo.src.str

// Whether text comes as `laid_t`.
pub const OWN = true
// So many bytes of pictures are kept (ink.x): only icons, symbols and emoji are.
pub const PICTURES = 2097152

const SF = '/System/Library/Fonts/SFNS.ttf'
// Has ↵, which San Francisco has not.
const LUCIDA = '/System/Library/Fonts/LucidaGrande.ttc'
const MENLO = '/System/Library/Fonts/Menlo.ttc'

// The stacks of `font_set`: AppKit's medium and semibold are 510 and 590 on the font's axis.
const MEDIUM = 0
const SEMIBOLD = 1
const PLAIN = 2

fn stack(string first, u16 weight):fonts.font_stack_t {
    var s = fonts.font_stack_proportional()
    if first == MENLO { s = fonts.font_stack_monospaced() }
    s.add(fonts.font_spec_path(first))
    if first == SF { s.add(fonts.font_spec_path(LUCIDA)) }
    return s.with_weight(weight)
}

// The fonts a window is to have.
pub fn font_set():fonts.font_set_t {
    var o = fonts.font_set_default()
    o.native = true
    o.ui.push(fonts.font_spec_path(SF))
    o.ui.push(fonts.font_spec_path(LUCIDA))
    o.add(stack(SF, 510))
    o.add(stack(SF, 590))
    o.add(stack(MENLO, 400))
    return o
}

// The glyphs of the first frame, as the start before wrote them down: they are made on another thread while the system makes the
// window, as its own pictures are, and stand in the same file (native/early.m). What does not fit any more is made when it is
// asked for.
type ask_t = struct {
    i32 kind
    i32 weight
    i32 flags
    f32 size
    f32 more
    u32 color
    u32 other
}
// None of early.m's; the Rust version writes its glyphs under another one.
const GLYPHS = 5

#linkid mac_early
fn c_early(ptr<ask_t> a, anyptr s, i32 n, ptr<img_t> out):i32

bool noting = false

// The start of the glyphs in what the start before wrote down, and how many there are: each entry is an ask, a length, so many
// bytes and a 0, after 4 bytes for the form of it all.
fn glyphs_in(anyptr b, int len):(int, int) {
    var one = @sizeof(render.glyph_ask_t)
    var head = @sizeof(ask_t)
    var i = 4
    for i + head + 4 <= len {
        var a = ask_t{}
        var n = 0 as i32
        libc.memcpy(&a as anyptr, (b as int + i) as anyptr, head as u64)
        libc.memcpy(&n as anyptr, (b as int + i + head) as anyptr, 4)
        i += head + 4
        if n < 0 || i + n as int >= len { break }
        if a.kind == GLYPHS && a.other == one as u32 && n as int % one == 0 { return (i, n as int / one) }
        i += n as int + 1
    }
    return (0, 0)
}

pub fn fonts_early(string file):ptr<core.fonts_early_t> {
    noting = true
    render.glyphs_note()
    var got = str.read_file(file)
    var b = got[1]
    var (from, n) = glyphs_in(b.ref(), b.len())
    var asks = vec<render.glyph_ask_t>.alloc(&ac.heap, render.glyph_ask_t{}, n)
    if n > 0 { libc.memcpy(&asks[0] as anyptr, (b.ref() as int + from) as anyptr, (n * @sizeof(render.glyph_ask_t)) as u64) }
    b.b.deinit()
    return core.fonts_load_early(font_set(), asks)
}

// The first frame is drawn, and the panel is about to come.
pub fn fonts_early_end() {
    if !noting { return }
    noting = false
    var asks = render.glyphs_noted()
    var one = @sizeof(render.glyph_ask_t)
    var a = ask_t{kind: GLYPHS, other: one as u32}
    var none = img_t{}
    if asks.len() > 0 { c_early(&a, &asks[0] as anyptr, (asks.len() * one) as i32, &none) }
    asks.deinit()
}

// Those of the window, which all other pictures share.
pub ptr<fonts.font_system_t> engine = null

fn font_of(f32 size, int weight, int flags):fonts.font_t {
    var f = fonts.font_ui(size)
    if (flags & MONO) != 0 { f = fonts.font_mono(size) } else if (flags & FIXED) != 0 { f = fonts.font_custom(PLAIN, size) } else if weight == 500 { f = fonts.font_custom(MEDIUM, size) } else if weight == 600 { f = fonts.font_custom(SEMIBOLD, size) } else { f = f.with_weight(weight as u16) }
    if (flags & DIGITS) != 0 { f = f.with_tabular_nums() }
    return f
}

// How far the baseline is below the top of a line, and how high the line is: as AppKit has them of San Francisco and of Menlo.
fn ascent(f32 size, int flags):f32 {
    if (flags & FIXED) != 0 { return libc.roundf(size * 0.9282) }
    return libc.roundf(size * 0.9668)
}
fn line_height(f32 size, int flags):f32 {
    if (flags & FIXED) != 0 { return ascent(size, flags) + libc.ceilf(size * 0.2358) }
    return ascent(size, flags) + libc.ceilf(size * 0.2109)
}

// Up to a whole pixel.
fn up(f32 v):f32 { return libc.ceilf(v * scale - 0.001) / scale }

// Whether the engine draws it.
pub fn ours(string s, int flags):bool {
    if engine == null || (flags & (NATIVE | ROUNDED | SERIF)) != 0 { return false }
    var i = 0
    for i < s.len() {
        var c = s[i] as int
        if c >= 0xf0 { return false }
        if c == 0xe2 && i + 2 < s.len() {
            var cp = (c & 15) << 12 | (s[i + 1] as int & 63) << 6 | (s[i + 2] as int & 63)
            if cp == 0x200d || (cp >= 0x2600 && cp < 0x27c0) || (cp >= 0x2b00 && cp < 0x2c00) || cp == 0x231a || cp == 0x231b { return false }
        }
        if c == 0xef && i + 2 < s.len() && s[i + 1] as int == 0xb8 && s[i + 2] as int == 0x8f { return false }
        i += 1
    }
    return true
}

// A text as it is drawn: its lines, each up to a line end.
pub type laid_t = struct {
    string lines
    int count
    fonts.font_t font
    // Of the first baseline below the top, and from one to the next.
    f32 base
    f32 step
    // The lines stand in the middle of so many points; 0: they start at the left.
    f32 middle
    f32 width
    f32 height
}

pub fn laid_t.free(*self) {
    str.drop(&self.lines)
    libc.free(self as anyptr)
}

fn own_width(string s, f32 size, int weight, int flags):f32 { return up(engine.measure(font_of(size, weight, flags), s)) }

// As much of `s` as fits into `max` points with an ellipsis, which stands at its end or in its middle. There, as in SwiftUI,
// what is before it takes half of the width at most, what is after it all that is left, and no space is beside it.
fn shortened(string s, fonts.font_t f, f32 max, int flags):string {
    // Where each character starts, to count with: what is left out of a text is not shaped again and again to find that out.
    var at = vec<f32>.alloc(&ac.heap, 0.0, s.len() + 1)
    carets_of(s, f, &at)
    var starts = vec<f32>.alloc(&ac.heap, 0.0, 0)
    var i = 0
    for i <= s.len() {
        if i == s.len() || ((s[i] as int) & 0xc0) != 0x80 { starts.push(at[i]) }
        i += 1
    }
    var n = starts.len() - 1
    var share = 1.0 as f32
    if (flags & MIDDLE) != 0 { share = 0.5 }
    var room = max - engine.measure(f, '…')
    var head = 0
    for head < n - 1 && starts[head + 1] <= room * share { head += 1 }
    // The ellipsis is wider after some characters.
    var before = str.trim_end(str.runes(s, head))
    room = max - engine.measure(f, dots_after(before))
    for head > 0 && starts[head] > room * share {
        head -= 1
        before = str.trim_end(str.runes(s, head))
        room = max - engine.measure(f, dots_after(before))
    }
    head = str.count(before)
    // What is left out goes up to the end, or up to the first character that is shown again.
    var tail = n
    if (flags & MIDDLE) != 0 {
        for tail > head + 1 && starts[n] - starts[tail - 1] <= room - starts[head] { tail -= 1 }
    }
    at.deinit()
    starts.deinit()
    var out = elided(s, head, tail)
    // Side by side with the ellipsis they may be a little wider.
    for (tail < n || head > 0) && up(engine.measure(f, out)) > max {
        if tail < n { tail += 1 } else { head -= 1 }
        out = elided(s, head, tail)
    }
    return out
}

// What `said` shows of a line that is too long.
pub fn shortened_text(string s, f32 size, int weight, int flags, f32 max):string { return shortened(line_of(s), font_of(size, weight, flags), max, flags) }

// `s` without its characters from the one at `head` up to the one at `tail`.
fn elided(string s, int head, int tail):string {
    var before = str.trim_end(str.runes(s, head))
    var skipped = str.runes(s, tail)
    return str.cat3(before, dots_after(before), str.trim(str.sub(s, skipped.len(), s.len())))
}

// The ellipsis for what is left out after `before`. The system takes it from the font of the character before it. That of
// PingFang is wider than San Francisco's, with the same dots, so after Chinese it is made of dots with hair spaces between them.
pub fn dots_after(string before):string {
    var i = before.len() - 1
    for i > 0 && ((before[i] as int) & 0xc0) == 0x80 { i -= 1 }
    // From U+3000 on.
    if i >= 0 && before[i] as int >= 0xe3 { return '.\xe2\x80\x8a.\xe2\x80\x8a.' }
    return '…'
}

// Text with line ends has them as spaces in a line.
fn line_of(string s):string {
    if !str.has(s, '\n') { return s }
    var o = str.buf()
    var i = 0
    for i < s.len() {
        if s[i] == 10 { o.byte(32) } else { o.byte(s[i] as int) }
        i += 1
    }
    return o.done()
}

pub fn said(string s, f32 size, int weight, int flags, f32 max):ptr<laid_t> {
    var f = font_of(size, weight, flags)
    var shown = line_of(s)
    var wide = up(engine.measure(f, shown))
    if max > 0.0 && wide > max {
        shown = shortened(shown, f, max, flags)
        wide = up(engine.measure(f, shown))
    }
    return ac.new(laid_t{lines: str.keep(shown), count: 1, font: f, base: ascent(size, flags), width: wide, height: line_height(size, flags)})
}

// `out` has s.len() + 1 numbers.
fn carets_of(string s, fonts.font_t f, ptr<vec<f32>> out) {
    var all = engine.clusters(f, s, -1)
    f32 end = 0.0
    var i = 0
    for i < all.len() {
        var c = all[i]
        // The characters that are drawn as one share its width.
        var n = str.count(str.sub(s, c.start, c.end))
        var k = c.start
        var at = -1
        for k < c.end {
            if ((s[k] as int) & 0xc0) != 0x80 { at += 1 }
            var part = c.width * at as f32 / n as f32
            if c.rtl { (*out)[k] = c.x + c.width - part } else { (*out)[k] = c.x + part }
            k += 1
        }
        if c.x + c.width > end { end = c.x + c.width }
        i += 1
    }
    all.deinit()
    (*out)[s.len()] = end
}

type measuring_t = struct { fonts.font_t f }

fn width_in(anyptr p, string s, int from, int to):f32 { return engine.measure_in((p as ptr<measuring_t>).f, s, from, to) }

pub fn said_lines(string s, f32 size, int weight, int flags, f32 width, int lines, f32 leading):ptr<laid_t> {
    var f = font_of(size, weight, flags)
    var m = measuring_t{f: f}
    var ranges = vec<core.text_wrap_range_t>.alloc(&ac.heap, core.text_wrap_range_t{}, 0)
    core.text_wrap_break_lines_into(&ranges, s, width, core.text_wrap_measure_custom(&m as anyptr, width_in))
    var n = ranges.len()
    var last = ''
    if lines > 0 && n > lines {
        n = lines
        // What is left goes on one line, up to its first break, and is cut there.
        last = str.sub(s, ranges[n - 1].start, s.len())
        var end = str.find(last, '\n', 0)
        if end >= 0 { last = str.cat(str.sub(last, 0, end), dots_after(str.sub(last, 0, end))) }
        if engine.measure(f, last) > width { last = shortened(last, f, width, flags) }
    }
    var o = str.buf()
    f32 widest = 0.0
    var i = 0
    for i < n {
        var line = last
        if i < n - 1 || last.len() == 0 {
            var end = ranges[i].end
            for end > ranges[i].start && str.blank(s[end - 1] as int) {
                end -= 1
            }
            line = str.sub(s, ranges[i].start, end)
        }
        widest = libc.fmaxf(widest, engine.measure(f, line))
        if i > 0 { o.byte(10) }
        o.add(line)
        i += 1
    }
    ranges.deinit()
    var step = leading
    if step <= 0.0 { step = line_height(size, flags) }
    f32 middle = 0.0
    if (flags & CENTER) != 0 { middle = width }
    return ac.new(laid_t{lines: str.keep(o.done()), count: n, font: f, base: ascent(size, flags), step: step, middle: middle, width: up(widest), height: step * libc.fmaxf(n as f32, 1.0)})
}
