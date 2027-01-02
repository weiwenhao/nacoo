#!target windows
mod mac

// windows_pictures.x: what the shell shows of files and apps: their icons, and small pictures of what is in them, made on other threads
import allocator as ac
import cpui.src.render
import libc
import nacoo.src.str

#linkid SHCreateItemFromParsingName
fn shell_item(anyptr name, anyptr with, anyptr face, anyptr out):i32

#linkid GetDC
fn screen_canvas(anyptr window):anyptr

#linkid ReleaseDC
fn canvas_done(anyptr window, anyptr canvas):i32

type far_seven_t = fn(i64, i64, i64, i64, i64, i64, i64):i64

// A bitmap's pixels; `solid`: nothing of it is clear, whatever it says. Usable from any thread.
fn pixels_of(anyptr bitmap, bool solid):img_t {
    var o = img_t{}
    // BITMAP: its kind, width, height, the bytes of a row, planes and bits, and where they are.
    [i32; 8] b = []
    call(late('gdi32.dll', 'GetObjectW'), bitmap as i64, 32, &b as anyptr as i64, 0, 0, 0)
    var n = b[1] as int * b[2] as int
    if n <= 0 { return o }
    o.w = b[1]
    o.h = b[2]
    o.rgba = room((n * 4) as u64)
    // BITMAPINFOHEADER: the first row on top, 32 bits each.
    [i32; 13] head = [40, b[1], 0 - b[2], 0x200001]
    var canvas = screen_canvas(null)
    var far = far_t{at: late('gdi32.dll', 'GetDIBits')}
    var get = (&far as anyptr) as far_seven_t
    get(canvas as i64, bitmap as i64, 0, b[2] as i64, o.rgba as i64, &head as anyptr as i64, 0)
    canvas_done(null, canvas)
    var at = o.rgba as int
    var clear = !solid
    if clear {
        // Pictures without a say in it have 0 for all.
        u32 some = 0
        for i in 0..n { some = some | *((at + i * 4) as anyptr as ptr<u32>) }
        clear = (some >> 24) != 0
    }
    for i in 0..n {
        if clear { break }
        var p = (at + i * 4) as anyptr as ptr<u32>
        *p = *p | 0xff000000
    }
    plain(at, at, n, 255)
    return o
}

// The shell's picture of what `name` says, in UTF-16, in w × h pixels at most. Usable from any thread.
fn shell_picture(anyptr name, int w, int h, int how):img_t {
    // IShellItemImageFactory
    var f = guid('BCC18B79-BA16-442F-80C4-8A59C30C463B')
    anyptr item = null
    anyptr bitmap = null
    var o = img_t{}
    if shell_item(name, null, &f as anyptr, &item as anyptr) != 0 { return o }
    if com(item, 3, (w | h << 32) as i64, how as i64, &bitmap as anyptr as i64, 0, 0) == 0 {
        o = pixels_of(bitmap, false)
        call(late('gdi32.dll', 'DeleteObject'), bitmap as i64, 0, 0, 0, 0, 0)
    }
    release(item)
    return o
}

#linkid CreateStreamOnHGlobal
fn memory_stream(anyptr memory, i32 owns, anyptr out):i32

#linkid GetHGlobalFromStream
fn memory_of(anyptr stream, anyptr out):i32

// A picture as the bytes of a PNG, by the system's own encoder (Windows Imaging Component); nothing of it is clear. Usable from any thread.
fn png_of(ptr<img_t> m):str.buf_t {
    var o = str.buf()
    var w = m.w as int
    var h = m.h as int
    // Each row is BGR, and whole numbers of 32 bits.
    var row = (w * 3 + 3) / 4 * 4
    var rows = room((row * h) as u64)
    for y in 0..h {
        for x in 0..w {
            var from = m.rgba as int + (y * w + x) * 4
            var to = rows as int + y * row + x * 3
            for i in 0..3 { *((to + i) as anyptr as ptr<u8>) = *((from + 2 - i) as anyptr as ptr<u8>) }
        }
    }
    // IWICImagingFactory; GUID_ContainerFormatPng, GUID_WICPixelFormat24bppBGR
    var factory = made_of('CACAF262-9370-4615-A13B-9F5539DA4C0A', 'EC5EC8A9-C395-4314-9C77-54D7A935FF70')
    var png = guid('1B7CFAF4-713F-473C-BBCD-6137425FAEAF')
    var bgr = guid('6FDDC324-4E03-4BFE-B185-3D77768DC90C')
    anyptr stream = null
    anyptr encoder = null
    anyptr frame = null
    memory_stream(null, 1, &stream as anyptr)
    // CreateEncoder; its Initialize, without a cache, and CreateNewFrame
    com(factory, 8, &png as anyptr as i64, 0, &encoder as anyptr as i64, 0, 0)
    com(encoder, 3, stream as i64, 2, 0, 0, 0)
    com(encoder, 10, &frame as anyptr as i64, 0, 0, 0, 0)
    // The frame's Initialize, SetSize, SetPixelFormat, WritePixels and Commit, then the encoder's
    com(frame, 3, 0, 0, 0, 0, 0)
    com(frame, 4, w as i64, h as i64, 0, 0, 0)
    com(frame, 6, &bgr as anyptr as i64, 0, 0, 0, 0)
    com(frame, 10, h as i64, row as i64, (row * h) as i64, rows as i64, 0)
    var done = com(frame, 12, 0, 0, 0, 0, 0) == 0 && com(encoder, 11, 0, 0, 0, 0, 0) == 0
    anyptr memory = null
    if done && memory_of(stream, &memory as anyptr) == 0 {
        // STATSTG, whose size is at 16: the memory is larger.
        [i64; 10] s = []
        com(stream, 12, &s as anyptr as i64, 1, 0, 0, 0)
        o.bytes(shared_at(memory), s[2] as int)
        shared_done(memory)
    }
    release(frame)
    release(encoder)
    release(stream)
    release(factory)
    room_free(rows)
    return o
}

// How much of its square a picture fills, the way it fills more.
fn filling(ptr<img_t> m, int px):f32 {
    var left = m.w as int
    var right = -1
    var top = m.h as int
    var bottom = -1
    for y in 0..(m.h as int) {
        for x in 0..(m.w as int) {
            if byte_at(m.rgba as int + (y * m.w as int + x) * 4 + 3) < 16 { continue }
            left = least(left, x)
            right = most(right, x)
            top = least(top, y)
            bottom = y
        }
    }
    if right < 0 { return 1.0 }
    return most(right - left + 1, bottom - top + 1) as f32 / px as f32
}

// An icon whose painted part takes `part` of the side: some leave room around them, others do not.
fn shell_icon(string name, f32 side, f32 part):img_t {
    var px = libc.roundf(side * scale) as int
    var wide = str.wide(name)
    // SIIGBF_ICONONLY
    var m = shell_picture(wide, px, px, 4)
    if m.rgba == null { return img_t{width: side, height: side} }
    var by = part / filling(&m, px)
    if by < 0.96 || by > 1.04 {
        var fit = libc.roundf(px as f32 * by) as int
        var again = shell_picture(wide, fit, fit, 4)
        if again.rgba != null {
            room_free(m.rgba)
            m = again
        }
    }
    return in_square(m, px, side)
}

const SETTINGS_APP = 'shell:AppsFolder\\windows.immersivecontrolpanel_cw5n1h2txyewy!microsoft.windows.immersivecontrolpanel'

// The icon of the app or file at `path`, or that of a folder when it starts with ':'.
pub fn icon(string path, f32 side):img_t {
    if path == argument(0) { return own_picture(PICTURE_NACOO, side, side) }
    if str.starts(path, ':') { return file_icon(env('SystemRoot'), side) }
    if str.starts(path, PANES) { return shell_icon(SETTINGS_APP, side, 0.83) }
    return shell_icon(path, side, 0.83)
}

pub fn file_icon(string path, f32 side):img_t { return shell_icon(path, side, 0.83) }

// The picture in a file, scaled down to fit w × h points.
pub fn picture(string path, f32 w, f32 h):img_t {
    if path == ':compact' { return own_picture(PICTURE_COMPACT, w, h) }
    if path == ':expanded' { return own_picture(PICTURE_EXPANDED, w, h) }
    if path == ':mark' { return mark_picture(h) }
    if path == ':badge' { return badge_picture(w, h) }
    if path == ':key' || path == ':pressed' { return key_picture(w, h, path == ':pressed') }
    if path == ':atmosphere' { return atmosphere(w, h) }
    var m = read_picture(path.to_cstr(), libc.roundf(w * scale) as int, libc.roundf(h * scale) as int, false)
    m.width = m.w as f32 / scale
    m.height = m.h as f32 / scale
    return m
}

// --- small pictures of files ----------------------------------------------------------------------------------------------------

type thumb_t = struct {
    // Its path, and the same in UTF-16, as the thread takes them.
    string path
    anyptr name
    int w
    int h
    bool own
    img_t made
}

const THUMB_THREADS = 3

vec<ptr<thumb_t>> thumbs_asked = []
vec<ptr<thumb_t>> thumbs = []
int thumbs_busy = 0

// UTF-16 that stays, for other threads.
fn kept_wide(string s):anyptr {
    var n = (s.len() * 2 + 2) as u64
    var p = libc.malloc(n)
    str.to_wide(65001, 0, s.to_cstr() as anyptr, -1, p, (s.len() + 1) as i32)
    return p
}

pub fn thumb(string path, f32 w, f32 h, bool own) {
    if thumbs.cap() == 0 {
        thumbs_asked = vec<ptr<thumb_t>>.alloc(&ac.heap, null, 0)
        thumbs = vec<ptr<thumb_t>>.alloc(&ac.heap, null, 0)
    }
    thumbs_asked.push(ac.new(thumb_t{path: str.keep(path), name: kept_wide(path), w: libc.roundf(w * scale) as int, h: libc.roundf(h * scale) as int, own: own}))
    thumbs_go()
}

// What was asked for last is what is looked at now.
fn thumbs_go() {
    for thumbs_busy < THUMB_THREADS && thumbs_asked.len() > 0 {
        var t = thumbs_asked[thumbs_asked.len() - 1]
        str.cut<ptr<thumb_t>>(&thumbs_asked, thumbs_asked.len() - 1)
        thumbs_busy += 1
        work(t as anyptr, thumb_make, thumb_made)
    }
}

fn thumb_make(anyptr p) {
    var t = p as ptr<thumb_t>
    // SIIGBF_THUMBNAILONLY
    if t.own { t.made = read_picture(t.path.ref() as libc.cstr, t.w, t.h, false) } else { t.made = shell_picture(t.name, t.w, t.h, 8) }
}

const PAGE_LINES = 56

// The top of a text as a sheet of paper, which the shell does not make as macOS does; nothing where it is no text. `h` pixels high.
fn sheet_of(string path, int h):img_t {
    var got = mapped(path)
    var n = least(got[1], 6000)
    if n == 0 || str.utf8(got[0], n) < n - 3 {
        unmap(got[0], got[1])
        return img_t{}
    }
    var o = str.buf()
    for i in 0..str.utf8(got[0], n) {
        var c = byte_at(got[0] as int + i)
        if c == 9 { o.add('    ') } else if c >= 32 || c == 10 { o.byte(c) }
    }
    unmap(got[0], got[1])
    var lines = str.split(o.done(), 10)
    var tall = h as f32 / scale
    var step = tall / (PAGE_LINES as f32 + 8.0)
    var f = font_of(step * 0.8, 400, MONO)
    var m = drawn(libc.roundf(tall * 0.77), tall, 0xff000000, fn(ptr<render.frame_t> frame) {
        var page = render.rect_new(PAD, PAD, libc.roundf(tall * 0.77), tall)
        frame.rect(page, render.color_hex(0xffffff))
        for i in 0..least(lines.len(), PAGE_LINES) { frame.text(f, PAD + step * 4.0, PAD + step * (i as f32 + 5.0), lines[i], render.color_hex(0x1d1d1f), page) }
    })
    lines.deinit()
    return m
}

fn thumb_made(anyptr p) {
    var t = p as ptr<thumb_t>
    if t.made.rgba == null && !t.own { t.made = sheet_of(t.path, t.h) }
    thumbs.push(t)
    thumbs_busy -= 1
    post(READY, t.made.rgba != null ? 1 : 0, t.path)
    thumbs_go()
}

pub fn thumb_take(string path):(bool, img_t) {
    for i in 0..thumbs.len() {
        var t = thumbs[i]
        if t.path != path { continue }
        str.remove<ptr<thumb_t>>(&thumbs, i)
        var m = t.made
        m.width = m.w as f32 / scale
        m.height = m.h as f32 / scale
        str.drop(&t.path)
        libc.free(t.name)
        ac.free(t)
        return (m.rgba != null, m)
    }
    return (false, img_t{})
}
