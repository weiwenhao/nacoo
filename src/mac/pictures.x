#!target linux, windows
mod mac

// pictures.x: pictures from files, PNG, SVG, JPEG and WebP, and those that are built in
import allocator as ac
import cpui.src.core
import libc
import nacoo.src.str

fn byte_at(int at):int { return *(at as anyptr as ptr<u8>) as int }
fn big16(int at):int { return byte_at(at) << 8 | byte_at(at + 1) }
fn big32(int at):int { return big16(at) << 16 | big16(at + 2) }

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
