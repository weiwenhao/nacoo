#!target linux, windows
mod mac

// text_pictures.x: text with the engine's fonts, as pictures. A line stands where that of macOS's font of the same size would, so that the
// layout is the same with every font.
import allocator as ac
import cpui.src.core
import cpui.src.font as fonts
import cpui.src.render
import libc
import nacoo.src.str

// What draws all pictures here; made when the first is.
ptr<core.offscreen_t> drawing = null

// The fonts for an interface, the first that is there. On Linux GNOME's, which other desktops have too, then those most like it. After them
// come the engine's own choice and, for a character none has, the system's.
#target linux
const FONT_FILES = '/usr/share/fonts/Adwaita/AdwaitaSans-Regular.ttf|/usr/share/fonts/adwaita-sans-fonts/AdwaitaSans-Regular.ttf|/usr/share/fonts/truetype/adwaita/AdwaitaSans-Regular.ttf|/usr/share/fonts/inter/InterVariable.ttf|/usr/share/fonts/cantarell/Cantarell-VF.otf'
#target windows
const FONT_FILES = 'C:\\Windows\\Fonts\\SegUIVar.ttf'
// The system's symbols, as the first font besides those of text.
#target linux
const SYMBOL_FONT = ''
#target windows
const SYMBOL_FONT = 'C:\\Windows\\Fonts\\SegoeIcons.ttf'

fn canvas():ptr<core.offscreen_t> {
    if drawing == null {
        var order = fonts.font_set_default()
        var files = str.split(FONT_FILES, 124)
        var i = 0
        for i < files.len() {
            if exists(files[i]) {
                order.ui.push(fonts.font_spec_path(str.keep(files[i])))
                break
            }
            i += 1
        }
        files.deinit()
        if SYMBOL_FONT.len() > 0 {
            var symbols = fonts.font_stack_proportional()
            symbols.add(fonts.font_spec_path(SYMBOL_FONT))
            order.add(symbols)
        }
        drawing = ac.new(core.offscreen_with_fonts(1.0, 1.0, scale, order).with_threads(1))
    }
    drawing.target.state.scale = scale
    return drawing
}

fn font_of(f32 size, int weight, int flags):fonts.font_t {
    var f = fonts.font_ui(size)
    if (flags & (MONO | FIXED)) != 0 { f = fonts.font_mono(size) }
    f = f.with_weight(weight as u16)
    if (flags & DIGITS) != 0 { f = f.with_tabular_nums() }
    return f
}

// How far the baseline is below the top of a line, and how high the line is, as of SF Pro.
fn ascent(f32 size):f32 { return libc.roundf(size * 0.9526) }
fn line_height(f32 size):f32 { return ascent(size) + libc.ceilf(size * 0.2412) }

// Up to a whole pixel.
fn up(f32 v):f32 { return libc.ceilf(v * scale - 0.001) / scale }

fn color_of(u32 c):render.color_t { return render.color_hex(c & 0xffffff) }

// Points around a picture for what leans out of it.
const PAD = 3.0

// A picture of w × h points with what `paint` draws, PAD further right and down, without its clear edges. `color`'s strength is that of
// all of it.
fn drawn(f32 w, f32 h, u32 color, fn(ptr<render.frame_t>):void paint):img_t {
    var got = canvas().draw_transparent(w + PAD * 2.0, h + PAD * 2.0, paint)
    var out = img_t{x: -PAD, y: -PAD}
    cut(&got.pixels[0] as anyptr as int, got.width as int, got.height as int, (color >> 24) as int, &out)
    got.pixels.deinit()
    return out
}

// What is painted of w × h pixels, 0xAARRGGBB premultiplied, and a clear one around it.
fn cut(int from, int w, int h, int strength, ptr<img_t> out) {
    var left = w
    var right = -1
    var top = h
    var bottom = -1
    var y = 0
    for y < h {
        var row = from + y * w * 4
        var x = 0
        for x < w && *((row + x * 4) as anyptr as ptr<u32>) == 0 {
            x += 1
        }
        if x < w {
            if top == h { top = y }
            bottom = y
            if x < left { left = x }
            x = w - 1
            for x > right && *((row + x * 4) as anyptr as ptr<u32>) == 0 {
                x -= 1
            }
            if x > right { right = x }
        }
        y += 1
    }
    if bottom < 0 { return }
    if left > 0 { left -= 1 }
    if top > 0 { top -= 1 }
    if right < w - 1 { right += 1 }
    if bottom < h - 1 { bottom += 1 }
    var wide = right - left + 1
    var tall = bottom - top + 1
    var to = room((wide * tall * 4) as u64) as int
    y = 0
    for y < tall {
        plain(from + ((top + y) * w + left) * 4, to + y * wide * 4, wide, strength)
        y += 1
    }
    out.rgba = to as anyptr
    out.w = wide as i32
    out.h = tall as i32
    out.x += left as f32 / scale
    out.y += top as f32 / scale
}

// `n` pixels, 0xAARRGGBB premultiplied, as RGBA that is not, `strength` of 255 as strong.
fn plain(int from, int to, int n, int strength) {
    var i = 0
    for i < n {
        var p = *((from + i * 4) as anyptr as ptr<u32>) as int
        var a = p >> 24
        var r = p >> 16 & 255
        var g = p >> 8 & 255
        var b = p & 255
        if a > 0 && a < 255 {
            r = least((r * 255 + a / 2) / a, 255)
            g = least((g * 255 + a / 2) / a, 255)
            b = least((b * 255 + a / 2) / a, 255)
        }
        *((to + i * 4) as anyptr as ptr<u32>) = (r | g << 8 | b << 16 | (a * strength + 127) / 255 << 24) as u32
        i += 1
    }
}

fn least(int a, int b):int {
    if a < b { return a }
    return b
}

pub fn text_width(string s, f32 size, int weight, int flags):f32 {
    if s.len() == 0 { return 0.0 }
    return up(canvas().fonts().measure(font_of(size, weight, flags), s))
}

// As much of `s` as fits into `max` points with an ellipsis, which stands at its end or in its middle. There, as in SwiftUI,
// what is before it takes half of the width at most, what is after it all that is left, and no space is beside it.
fn shortened(string s, fonts.font_t f, f32 max, int flags):string {
    var measure = canvas().fonts()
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
    var room = max - measure.measure(f, '…')
    var head = 0
    for head < n - 1 && starts[head + 1] <= room * share { head += 1 }
    // The ellipsis is wider after some characters.
    var before = str.trim_end(str.runes(s, head))
    room = max - measure.measure(f, dots_after(before))
    for head > 0 && starts[head] > room * share {
        head -= 1
        before = str.trim_end(str.runes(s, head))
        room = max - measure.measure(f, dots_after(before))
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
    for (tail < n || head > 0) && up(measure.measure(f, out)) > max {
        if tail < n { tail += 1 } else { head -= 1 }
        out = elided(s, head, tail)
    }
    return out
}

// What `text` shows of a line that is too long.
pub fn shortened_text(string s, f32 size, int weight, int flags, f32 max):string { return shortened(line_of(s), font_of(size, weight, flags), max, flags) }

// `s` without its characters from the one at `head` up to the one at `tail`.
fn elided(string s, int head, int tail):string {
    var before = str.trim_end(str.runes(s, head))
    var skipped = str.runes(s, tail)
    return str.cat3(before, dots_after(before), str.trim(str.sub(s, skipped.len(), s.len())))
}

// The ellipsis for what is left out after `before`.
pub fn dots_after(string before):string { return '…' }

pub fn text(string s, f32 size, int weight, int flags, f32 max, u32 color):img_t {
    var f = font_of(size, weight, flags)
    var shown = line_of(s)
    var wide = up(canvas().fonts().measure(f, shown))
    if max > 0.0 && wide > max {
        shown = shortened(shown, f, max, flags)
        wide = up(canvas().fonts().measure(f, shown))
    }
    var tall = line_height(size)
    var base = ascent(size)
    var out = drawn(wide, tall, color, fn(ptr<render.frame_t> frame) { frame.text(f, PAD, PAD + base, shown, color_of(color), frame.bounds) })
    out.width = wide
    out.height = tall
    return out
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

// `out` gets s.len() + 1 numbers.
pub fn text_carets(string s, f32 size, int weight, int flags, ptr<vec<f32>> out) {
    str.clear<f32>(out)
    var i = 0
    for i <= s.len() {
        out.push(0.0)
        i += 1
    }
    if s.len() > 0 { carets_of(s, font_of(size, weight, flags), out) }
}

fn carets_of(string s, fonts.font_t f, ptr<vec<f32>> out) {
    var all = canvas().fonts().clusters(f, s, -1)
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

type measuring_t = struct {
    ptr<fonts.font_system_t> system
    fonts.font_t f
}

fn width_in(anyptr p, string s, int from, int to):f32 {
    var m = p as ptr<measuring_t>
    return m.system.measure_in(m.f, s, from, to)
}

pub fn paragraph(string s, f32 size, int weight, int flags, f32 width, int lines, f32 leading, u32 color):img_t {
    var f = font_of(size, weight, flags)
    var m = measuring_t{system: canvas().fonts(), f: f}
    var ranges = vec<core.text_wrap_range_t>.alloc(&ac.heap, core.text_wrap_range_t{}, 0)
    core.text_wrap_break_lines_into(&ranges, s, width, core.text_wrap_measure_custom(&m as anyptr, width_in))
    var n = ranges.len()
    var last = ''
    if lines > 0 && n > lines {
        n = lines
        // What is left goes on one line, up to its first break, and is cut there.
        var rest = str.sub(s, ranges[n - 1].start, s.len())
        var end = str.find(rest, '\n', 0)
        if end >= 0 { rest = str.cat(str.sub(rest, 0, end), dots_after(str.sub(rest, 0, end))) }
        last = rest
        if m.system.measure(f, rest) > width { last = shortened(rest, f, width, flags) }
    }
    var step = leading
    if step <= 0.0 { step = line_height(size) }
    f32 widest = 0.0
    var i = 0
    for i < n {
        var w = m.system.measure(f, part_of(s, ranges[i], last, i == n - 1))
        if w > widest { widest = w }
        i += 1
    }
    var full = up(widest)
    if (flags & CENTER) != 0 { full = width }
    var tall = step * n as f32
    if n == 0 { tall = step }
    var base = ascent(size)
    var system = m.system
    var out = drawn(full, tall, color, fn(ptr<render.frame_t> frame) {
        var k = 0
        for k < n {
            var line = part_of(s, ranges[k], last, k == n - 1)
            f32 x = 0.0
            if (flags & CENTER) != 0 { x = libc.roundf((width - system.measure(f, line)) / 2.0 * scale) / scale }
            frame.text(f, PAD + x, PAD + base + step * k as f32, line, color_of(color), frame.bounds)
            k += 1
        }
    })
    ranges.deinit()
    out.width = up(widest)
    out.height = tall
    return out
}

// A line of `s`, or of a text that was cut, its last.
fn part_of(string s, core.text_wrap_range_t r, string last, bool at_end):string {
    if at_end && last.len() > 0 { return last }
    var end = r.end
    for end > r.start && str.blank(s[end - 1] as int) {
        end -= 1
    }
    return str.sub(s, r.start, end)
}

// All text here is pictures: what own_text.x has instead.
pub const OWN = false
pub const PICTURES = 4194304
pub ptr<fonts.font_system_t> engine = null
pub fn font_set():fonts.font_set_t { return fonts.font_set_default() }
pub fn fonts_early(string file):ptr<core.fonts_early_t> { return null }
pub fn fonts_early_end() {}
pub fn ours(string s, int flags):bool { return false }
pub type laid_t = struct {
    string lines
    int count
    fonts.font_t font
    f32 base
    f32 step
    f32 middle
    f32 width
    f32 height
}
pub fn laid_t.free(*self) {}
pub fn said(string s, f32 size, int weight, int flags, f32 max):ptr<laid_t> { return null }
pub fn said_lines(string s, f32 size, int weight, int flags, f32 width, int lines, f32 leading):ptr<laid_t> { return null }
