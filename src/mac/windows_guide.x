#!target windows
mod mac

// windows_guide.x: what the guide of the first launch shows besides its pages, as native/welcome.m has it: nacoo's mark in its colors, the keys,
// what lies behind them, and the opening that leads to the window
import allocator as ac
import cpui.src.core
import cpui.src.render
import libc
import nacoo.src.str

const BRAND = 0xFF4A24
// The parts of the rocket in data/pictures/nacoo.svg, and a square around it, in the middle of which it is turned.
const ROCKET = '<path d="M404 430C404 335.4 493 258 512 258C531 258 620 335.4 620 430V452a22 22 0 0 1 -22 22H426a22 22 0 0 1 -22 -22Z" fill="#FF4A24"/><rect x="410" y="502" width="204" height="74" rx="22" fill="#FF7A2E"/><rect x="424" y="604" width="176" height="54" rx="20" fill="#FFA63D"/><rect x="444" y="686" width="136" height="38" rx="17" fill="#FFCB57"/><rect x="468" y="752" width="88" height="24" rx="12" fill="#FFE59A"/>'
const ROCKET_PLACE = 'rotate(45) translate(-512 -528.962)'
const ROCKET_SIDE = 401.6486
const ROCKET_MIDDLE = 528.962

// --- pictures ---------------------------------------------------------------------------------------------------------------------

// A text with each @ replaced by the next number, which stands for hundredths.
type drawing_t = struct {
    str.buf_t o
}

fn drawing_t.add(*self, string s, [f32; 6] with) {
    var k = 0
    for i in 0..s.len() {
        if s[i] == 64 {
            self.o.add(decimal(with[k]))
            k += 1
        } else { self.o.byte(s[i] as int) }
    }
}

// What is drawn so far, as a picture with `room` points around its w × h.
fn drawing_t.picture(*self, f32 w, f32 h, f32 around):img_t {
    self.o.add('</svg>')
    var m = own_picture(self.o.done(), w + around * 2.0, h + around * 2.0)
    m.x = -around
    m.y = -around
    m.width = w
    m.height = h
    return m
}

fn drawing_new(f32 w, f32 h, f32 around):drawing_t {
    var d = drawing_t{o: str.buf()}
    d.add('<svg viewBox="@ @ @ @">', [-around, -around, w + around * 2.0, h + around * 2.0, 0.0, 0.0])
    return d
}

// The mark with its light, `side` points high.
fn mark_picture(f32 side):img_t {
    var around = libc.ceilf(side * 0.66)
    var d = drawing_new(side, side, around)
    d.add('<defs><filter id="b"><feGaussianBlur stdDeviation="@"/></filter></defs>', [side * 0.22, 0.0, 0.0, 0.0, 0.0, 0.0])
    d.o.add('<g opacity="0.62" filter="url(#b)">')
    rocket_on(&d, side)
    d.o.add('</g>')
    rocket_on(&d, side)
    return d.picture(side, side, around)
}

fn rocket_on(ptr<drawing_t> d, f32 side) {
    var by = side / ROCKET_SIDE
    d.add('<g transform="translate(@ @) ', [side / 2.0, side / 2.0, 0.0, 0.0, 0.0, 0.0])
    d.o.add('scale(')
    // In hundred thousandths.
    d.o.add('0.')
    var n = libc.roundf(by * 100000.0) as int
    var digits = str.of(100000 + n)
    d.o.add(str.sub(digits, 1, 6))
    d.o.add(') ')
    d.o.add(ROCKET_PLACE)
    d.o.add('">')
    d.o.add(ROCKET)
    d.o.add('</g>')
}

const STOP = '<stop offset="@" stop-color="#'

fn drawing_t.stop(*self, f32 at, string color, f32 much) {
    self.add(STOP, [at, 0.0, 0.0, 0.0, 0.0, 0.0])
    self.o.add(color)
    self.o.add('" stop-opacity="')
    thousandths(&self.o, much)
    self.o.add('"/>')
}

fn thousandths(ptr<str.buf_t> o, f32 v) {
    var n = libc.roundf(v * 1000.0) as int
    o.num(n / 1000)
    o.byte(46)
    o.add(str.sub(str.of(1000 + n % 1000), 1, 4))
}

// Theme.Onboarding.Keycap's: dark or light, resting or pressed.
fn key_picture(f32 w, f32 h, bool pressed):img_t {
    var on = dark()
    var r = h * 0.14
    var d = drawing_new(w, h, 26.0)
    f32 far = pressed ? 2.0 : 7.0
    f32 near = pressed ? 0.5 : 1.0
    d.add('<defs><filter id="a"><feGaussianBlur stdDeviation="@"/></filter><filter id="n"><feGaussianBlur stdDeviation="@"/></filter>', [far, near, 0.0, 0.0, 0.0, 0.0])
    // The light on its face, from the top down, that from below, and that on its rim.
    d.o.add('<linearGradient id="t" x1="0" y1="0" x2="0" y2="1">')
    if on {
        d.stop(0.0, 'fff', 0.045)
        d.stop(1.0, 'fff', 0.0)
    } else {
        d.stop(0.0, '000', 0.0)
        d.stop(1.0, '000', 0.025)
    }
    d.add('</linearGradient><radialGradient id="g" gradientUnits="userSpaceOnUse" cx="@" cy="@" r="@">', [w / 2.0, h, libc.fmaxf(w, h) * 0.6, 0.0, 0.0, 0.0])
    d.stop(0.0, 'fff', 0.055)
    d.stop(1.0, 'fff', 0.0)
    d.o.add('</radialGradient><linearGradient id="r" x1="0" y1="0" x2="0" y2="1">')
    f32 much = pressed ? 0.5 : 1.0
    if on {
        d.stop(0.0, 'fff', 0.2 * much)
        d.stop(0.18, 'fff', 0.05 * much)
        d.stop(0.6, 'fff', 0.015 * much)
        d.stop(1.0, 'fff', 0.03 * much)
    } else {
        d.stop(0.0, 'fff', much)
        d.stop(0.18, 'fff', 0.6 * much)
        d.stop(0.6, 'fff', 0.0)
        d.stop(1.0, 'fff', 0.0)
    }
    d.o.add('</linearGradient></defs>')
    // Its edge and what that throws on the ground, near and around it; the face lets some of it through.
    var edge = '<rect x="-0.5" y="@" width="@" height="@" rx="@" fill="#000" '
    d.add(edge, [(pressed ? 1.0 : 4.0) - 0.5, w + 1.0, h + 1.0, r + 0.5, 0.0, 0.0])
    d.o.add(on ? 'fill-opacity="0.35" filter="url(#a)"/>' : 'fill-opacity="0.08" filter="url(#a)"/>')
    d.add(edge, [near - 0.5, w + 1.0, h + 1.0, r + 0.5, 0.0, 0.0])
    d.o.add(on ? 'fill-opacity="0.5" filter="url(#n)"/>' : 'fill-opacity="0.12" filter="url(#n)"/>')
    d.add(edge, [-0.5, w + 1.0, h + 1.0, r + 0.5, 0.0, 0.0])
    d.o.add(on ? 'fill-opacity="0.85"/>' : 'fill-opacity="0.11"/>')
    var face = '<rect width="@" height="@" rx="@" '
    [f32; 6] of = [w, h, r, 0.0, 0.0, 0.0]
    d.add(face, of)
    if on { d.o.add(pressed ? 'fill="#171717" fill-opacity="0.78"/>' : 'fill="#202020" fill-opacity="0.78"/>') } else { d.o.add(pressed ? 'fill="#f4f4f4"/>' : 'fill="#fff"/>') }
    if pressed {
        d.add(face, of)
        d.o.add(on ? 'fill="#FF4A24" fill-opacity="0.16"/>' : 'fill="#FF4A24" fill-opacity="0.07"/>')
    }
    d.add(face, of)
    d.o.add('fill="url(#t)"/>')
    if on {
        d.add(face, of)
        d.o.add('fill="url(#g)"/>')
    }
    d.add('<rect x="0.5" y="0.5" width="@" height="@" rx="@" fill="none" stroke="url(#r)"/>', [w - 1.0, h - 1.0, r - 0.5, 0.0, 0.0, 0.0])
    return d.picture(w, h, 26.0)
}

// A box of the mark's color with light on its upper and its lower edge.
fn badge_picture(f32 w, f32 h):img_t {
    var d = drawing_new(w, h, 0.0)
    // The color between the mark's and that of text, as SwiftUI mixes them.
    var ink = dark() ? 'FF957C' : '8B240F'
    d.add('<defs><radialGradient id="u" gradientUnits="userSpaceOnUse" cx="@" cy="2" r="14">', [w / 2.0, 0.0, 0.0, 0.0, 0.0, 0.0])
    d.stop(0.0, ink, 0.32)
    d.stop(1.0, ink, 0.0)
    d.add('</radialGradient><radialGradient id="l" gradientUnits="userSpaceOnUse" cx="@" cy="@" r="14">', [w / 2.0, h - 2.0, 0.0, 0.0, 0.0, 0.0])
    d.stop(0.0, ink, 0.188)
    d.stop(1.0, ink, 0.0)
    d.add('</radialGradient></defs><rect x="2" y="2" width="@" height="@" rx="10" fill="#FF4A24" fill-opacity="0.14"/>', [w - 4.0, h - 4.0, 0.0, 0.0, 0.0, 0.0])
    var rim = '<rect x="2.5" y="2.5" width="@" height="@" rx="9.5" fill="none" stroke='
    d.add(rim, [w - 5.0, h - 5.0, 0.0, 0.0, 0.0, 0.0])
    d.o.add('"url(#u)"/>')
    d.add(rim, [w - 5.0, h - 5.0, 0.0, 0.0, 0.0, 0.0])
    d.o.add('"url(#l)"/>')
    return d.picture(w, h, 0.0)
}

// What is behind the pages: light of the mark's color from above, and a grain.
fn atmosphere(f32 w, f32 h):img_t {
    var on = dark()
    var d = drawing_new(w, h, 0.0)
    d.add('<defs><radialGradient id="g" gradientUnits="userSpaceOnUse" cx="@" cy="@" r="@">', [w * 0.49, h * 0.05, w * 0.63, 0.0, 0.0, 0.0])
    d.stop(0.0, 'FF4A24', on ? 0.24 : 0.1)
    d.stop(1.0, 'FF4A24', 0.0)
    d.add('</radialGradient></defs><rect width="@" height="@" fill="#', [w, h, 0.0, 0.0, 0.0, 0.0])
    d.o.add(on ? '130D0B"/>' : 'F3F3F3"/>')
    d.add('<rect width="@" height="@" fill="url(#g)"/>', [w, h, 0.0, 0.0, 0.0, 0.0])
    var m = d.picture(w, h, 0.0)
    f32 much = on ? 0.085 : 0.04
    [u8; 16384] grain = []
    var seed = 0x71AC57 as u32
    for i in 0..16384 {
        seed = seed * 1664525 + 1013904223
        grain[i] = (seed >> 24) as u8
    }
    for y in 0..(m.h as int) {
        for x in 0..(m.w as int) {
            var g = grain[(y & 127) * 128 + (x & 127)] as f32 / 255.0
            var p = m.rgba as int + (y * m.w as int + x) * 4
            for k in 0..3 {
                var at = (p + k) as anyptr as ptr<u8>
                var c = *at as f32 / 255.0
                // Soft light
                var to = c - (1.0 - 2.0 * g) * c * (1.0 - c)
                if g > 0.5 { to = c + (2.0 * g - 1.0) * (libc.sqrtf(c) - c) }
                *at = ((c + (to - c) * much) * 255.0 + 0.5) as u8
            }
        }
    }
    return m
}

// --- the window ---------------------------------------------------------------------------------------------------------------------

// Without a title bar, as the pages go up to its edge; they have a cross instead.
pub fn guide(core.platform_native_handle_t made, string title, f32 w, f32 h):bool {
    launcher = made
    titled = true
    core.platform_native_window_set_title(made, title)
    // WS_POPUP, WS_SYSMENU, WS_MINIMIZEBOX; WS_EX_APPWINDOW
    set_window_long(hwnd(), -16, 0x800A0000)
    set_window_long(hwnd(), -20, 0x40000)
    set_attribute(hwnd(), 33, 2)
    wear_look()
    window_icon(hwnd())
    var d = display_now(true)
    // Where the scale is another one it is told first. SWP_NOZORDER, NOACTIVATE, FRAMECHANGED
    for turn in 0..2 {
        var wide = rounded(w * d.scale)
        var tall = rounded(h * d.scale)
        place_window(hwnd(), null, (d.work.left + d.work.right - wide) / 2, (d.work.top + d.work.bottom - tall) / 2, wide, tall, 0x34)
    }
    scale = d.scale
    // Covered until it has its picture.
    set_attribute(hwnd(), 13, 1)
    core.platform_native_window_show(made)
    launcher_shown = true
    return core.platform_native_window_valid(made)
}

// --- the opening ------------------------------------------------------------------------------------------------------------------

// How high the mark is when it has come out of the dark, and how long all takes, in seconds.
const MARK_HIGH = 96.0
const LASTS = 3.16
const UNVEILS = 1.2
const FEATHER = 480.0

// Three windows over all others: the dark, the mark with its light, and the guide as far as it is unveiled.
anyptr night = null
anyptr star = null
anyptr veil = null
// When it began, 0 when there is none.
u64 opening = 0
display_t opening_on = display_t{}
rect_t guide_at = rect_t{}
// Where the mark of the page is, and how high.
f32 landing_x = 0.0
f32 landing_y = 0.0
f32 landing_side = 0.0
bool glowing = false
// The guide as it will be, 0xAARRGGBB.
anyptr guide_picture = null
ptr<core.offscreen_t> stage = null
img_t star_light = img_t{}

fn part_of_way(f32 t, f32 begins, f32 over):f32 { return libc.fminf(libc.fmaxf((t - begins) / over, 0.0), 1.0) }
fn eased(f32 p):f32 { return p * p * p * (p * (6.0 * p - 15.0) + 10.0) }

fn bezier(f32 s, f32 a, f32 b):f32 { return s * (3.0 * (1.0 - s) * ((1.0 - s) * a + s * b) + s * s) }

fn on_curve(f32 t, f32 x1, f32 y1, f32 x2, f32 y2):f32 {
    if t <= 0.0 { return 0.0 }
    if t >= 1.0 { return 1.0 }
    f32 low = 0.0
    f32 high = 1.0
    for i in 0..24 {
        var s = (low + high) / 2.0
        if bezier(s, x1, x2) < t { low = s } else { high = s }
    }
    return bezier(low, y1, y2)
}

fn zoom_at(f32 t):f32 { return eased(part_of_way(t, 0.99, 1.41)) }
fn seen_at(f32 t):f32 { return eased(part_of_way(zoom_at(t), 0.48, 0.44)) }

// Shows the guide, after the opening when there is one. Gives after how many seconds it is there. (x, y): the middle of the mark on its page.
pub fn guide_open(bool opens, f32 x, f32 y, f32 side):f32 {
    window_rect(hwnd(), &guide_at as anyptr)
    if !opens || still() {
        panel_show()
        return 0.0
    }
    opening_on = display_from(monitor_of(hwnd(), 2))
    landing_x = (guide_at.left - opening_on.frame.left) as f32 + x * scale
    landing_y = (guide_at.top - opening_on.frame.top) as f32 + y * scale
    landing_side = side
    var w = opening_on.frame.right - opening_on.frame.left
    var h = opening_on.frame.bottom - opening_on.frame.top
    night = picture_window()
    star = picture_window()
    veil = picture_window()
    var n = (w * h) as int
    var px = room((n * 4) as u64)
    for i in 0..n { *((px as int + i * 4) as anyptr as ptr<u32>) = 0xff120806 }
    lay(night, opening_on.frame.left, opening_on.frame.top, w, h, px, 0)
    room_free(px)
    stage = ac.new(core.offscreen_new_transparent(1.0, 1.0, scale).with_threads(4))
    // Its light alone, which is soft: small, for all sizes.
    var d = drawing_new(128.0, 128.0, 84.0)
    d.o.add('<defs><filter id="b"><feGaussianBlur stdDeviation="28"/></filter></defs><g opacity="0.62" filter="url(#b)">')
    rocket_on(&d, 128.0)
    d.o.add('</g>')
    var had = scale
    scale = 1.0
    star_light = d.picture(128.0, 128.0, 84.0)
    scale = had
    glowing = false
    show_window(night, 8)
    show_window(star, 8)
    opening = ticks()
    beat_asked()
    return LASTS + UNVEILS
}

// How strong a window is that stays as it is otherwise.
fn strengthen(anyptr window, f32 much) {
    var blend = ((libc.roundf(much * 255.0) as int) << 16 | 1 << 24) as u32
    update_layered(window, null, null, null, null, null, 0, &blend as anyptr, 2)
}

fn opening_step() {
    var t = (ticks() - opening) as f32 / 1000.0
    if t >= LASTS + UNVEILS {
        opening = 0
        // Under what covers it, which goes when the display has it.
        panel_show()
        after(60, opening_ends)
        return
    }
    if t < LASTS {
        var q = 1.0 - part_of_way(t, 0.0, 1.3)
        strengthen(night, (1.0 - q * q * q * q * q * (6.0 - 5.0 * q)) * 0.94)
        draw_star(t)
    } else {
        draw_veil((t - LASTS) / UNVEILS)
        // EaseInEaseOut
        strengthen(night, 0.94 * (1.0 - on_curve(part_of_way(t - LASTS, UNVEILS / 2.0, UNVEILS / 2.0), 0.42, 0.0, 0.58, 1.0)))
    }
    beat_asked()
}

fn opening_ends() {
    end_window(night)
    end_window(star)
    end_window(veil)
    room_free(guide_picture)
    room_free(star_light.rgba)
    stage.deinit()
    ac.free(stage)
}

// The mark, which the light fills while it is larger than the display, and which then has its colors.
fn draw_star(f32 t) {
    var s = scale
    var wide = (opening_on.frame.right - opening_on.frame.left) as f32 / s
    var tall = (opening_on.frame.bottom - opening_on.frame.top) as f32 / s
    var diagonal = libc.sqrtf(wide * wide + tall * tall)
    var zoom = zoom_at(t)
    var seen = seen_at(t)
    var glow = on_curve(part_of_way(t, 0.14, 1.32), 0.16, 0.0, 0.35, 1.0) * (1.0 - seen)
    var lift = on_curve(part_of_way(t, 2.49, LASTS - 2.49), 0.72, 0.0, 0.28, 1.0)
    var high = MARK_HIGH + (landing_side - MARK_HIGH) * lift
    var size = high * libc.powf(diagonal * 4.4 / MARK_HIGH, 1.0 - zoom)
    // It grows around its nose, which is off its middle by so much of its height.
    f32 off = 0.22703926
    var nose_x = wide / 2.0 + (landing_x / s - wide / 2.0) * lift + off * high
    var nose_y = tall / 2.0 + (landing_y / s - tall / 2.0) * lift - off * high
    var mid_x = nose_x - off * size
    var mid_y = nose_y + off * size
    // What there is to draw.
    f32 x = 0.0
    f32 y = 0.0
    var right = wide
    var bottom = tall
    var reach = size * (seen > 0.0 ? 1.0 : 0.51)
    if zoom > 0.0 {
        x = libc.floorf(libc.fmaxf(mid_x - reach, 0.0))
        y = libc.floorf(libc.fmaxf(mid_y - reach, 0.0))
        right = libc.ceilf(libc.fminf(mid_x + reach, wide))
        bottom = libc.ceilf(libc.fminf(mid_y + reach, tall))
    } else if glowing {
        strengthen(star, glow)
        return
    }
    var at_rest = zoom == 0.0
    glowing = true
    var got = stage.draw_transparent(right - x, bottom - y, fn(ptr<render.frame_t> frame) {
        if seen < 1.0 {
            var path = render.path_new()
            for i in 0..5 { rocket_part(&path, i, mid_x - x, mid_y - y, size / ROCKET_SIDE) }
            var brand = render.color_hex(BRAND)
            [render.color_stop_t; 3] stops = [render.color_stop_new(brand.alpha(0.4), 0.0), render.color_stop_new(brand.alpha(0.18), 0.5), render.color_stop_new(brand.alpha(0.0), 1.0)]
            // The engine's circle goes through the corners of what it is given.
            var half = diagonal * 0.57 / 1.41421356
            var area = render.rect_new(wide / 2.0 - x - half, tall / 2.0 - y - half, half * 2.0, half * 2.0)
            frame.with_opacity(at_rest ? 1.0 : glow, fn(ptr<render.frame_t> frame) { frame.fill_path_gradient(path, 0, render.gradient_radial(), &stops[0], 3, area, frame.bounds) })
            path_done(&path)
        }
        if seen > 0.0 {
            frame.with_opacity(seen, fn(ptr<render.frame_t> frame) {
                var out = size * (0.5 + 84.0 / 128.0)
                frame.pixels_scaled(render.rect_new(mid_x - x - out, mid_y - y - out, out * 2.0, out * 2.0), star_light.w as int, star_light.h as int, star_light.rgba, (star_light.w * star_light.h) as int * 4, frame.bounds)
                [u32; 5] colors = [0xFF4A24, 0xFF7A2E, 0xFFA63D, 0xFFCB57, 0xFFE59A]
                for i in 0..5 {
                    var path = render.path_new()
                    rocket_part(&path, i, mid_x - x, mid_y - y, size / ROCKET_SIDE)
                    frame.fill_path(path, 0, render.color_hex(colors[i]), frame.bounds)
                    path_done(&path)
                }
            })
        }
    })
    lay(star, opening_on.frame.left + rounded(x * s), opening_on.frame.top + rounded(y * s), got.width as i32, got.height as i32, &got.pixels[0] as anyptr, at_rest ? libc.roundf(glow * 255.0) as int : 255)
    got.pixels.deinit()
}

fn path_done(ptr<render.path_t> p) {
    p.verbs.deinit()
    p.points.deinit()
}

// The i-th part of the mark, turned around its middle, which comes to (x, y).
fn rocket_part(ptr<render.path_t> to, int i, f32 x, f32 y, f32 by) {
    fn(f32, f32):(f32, f32) at = fn(f32 a, f32 b):(f32, f32) {
        var u = (a - 512.0) * 0.70710678 * by
        var v = (b - ROCKET_MIDDLE) * 0.70710678 * by
        return (x + u - v, y + u + v)
    }
    [f32; 5] b = [404.0, 420.0, 216.0, 54.0, 22.0]
    if i == 1 { b = [410.0, 502.0, 204.0, 74.0, 22.0] } else if i == 2 { b = [424.0, 604.0, 176.0, 54.0, 20.0] } else if i == 3 { b = [444.0, 686.0, 136.0, 38.0, 17.0] } else if i == 4 { b = [468.0, 752.0, 88.0, 24.0, 12.0] }
    var left = b[0]
    var top = b[1]
    var right = b[0] + b[2]
    var bottom = b[1] + b[3]
    // A quarter of a circle as a curve leaves this much of its radius to the corner.
    var r = b[4]
    var k = r * 0.44771525
    var p = at(left, top + r)
    to.move_to(p[0], p[1])
    fn(f32, f32, f32, f32, f32, f32):void curve = fn(f32 a, f32 b, f32 c, f32 d, f32 e, f32 f) {
        var one = at(a, b)
        var two = at(c, d)
        var three = at(e, f)
        to.cubic_to(one[0], one[1], two[0], two[1], three[0], three[1])
    }
    fn(f32, f32):void line = fn(f32 a, f32 b) {
        var q = at(a, b)
        to.line_to(q[0], q[1])
    }
    if i == 0 {
        line(404.0, 430.0)
        curve(404.0, 335.4, 493.0, 258.0, 512.0, 258.0)
        curve(531.0, 258.0, 620.0, 335.4, 620.0, 430.0)
    } else {
        curve(left, top + k, left + k, top, left + r, top)
        line(right - r, top)
        curve(right - k, top, right, top + k, right, top + r)
    }
    line(right, bottom - r)
    curve(right, bottom - k, right - k, bottom, right - r, bottom)
    line(left + r, bottom)
    curve(left + k, bottom, left, bottom - k, left, bottom - r)
    to.close()
}

// The guide, seen from the mark outward with a soft edge, `p` of the way.
fn draw_veil(f32 p) {
    var w = guide_at.right - guide_at.left
    var h = guide_at.bottom - guide_at.top
    if guide_picture == null {
        guide_picture = window_picture(hwnd(), w, h)
        show_window(veil, 8)
    }
    var x = landing_x - (guide_at.left - opening_on.frame.left) as f32
    var y = landing_y - (guide_at.top - opening_on.frame.top) as f32
    var far_x = libc.fmaxf(x, w as f32 - x)
    var far_y = libc.fmaxf(y, h as f32 - y)
    var feather = FEATHER * scale
    var far = libc.sqrtf(far_x * far_x + far_y * far_y)
    // What is nearer is there, what is further than `feather` more is not.
    var edge = (far + feather) * on_curve(p, 0.43, 0.0, 0.27, 1.0) - feather
    var n = (w * h) as int
    var px = room((n * 4) as u64)
    var round = corner(0.0) * scale
    for j in 0..(h as int) {
        for i in 0..(w as int) {
            var dx = i as f32 + 0.5 - x
            var dy = j as f32 + 0.5 - y
            var q = libc.fminf(libc.fmaxf((libc.sqrtf(dx * dx + dy * dy) - edge) / feather, 0.0), 1.0)
            var much = 1.0 - q * q * (3.0 - 2.0 * q)
            // The round corners of the window.
            var cx = libc.fmaxf(round - i as f32 - 0.5, i as f32 + 0.5 - (w as f32 - round))
            var cy = libc.fmaxf(round - j as f32 - 0.5, j as f32 + 0.5 - (h as f32 - round))
            if cx > 0.0 && cy > 0.0 { much = much * libc.fminf(libc.fmaxf(round + 0.5 - libc.sqrtf(cx * cx + cy * cy), 0.0), 1.0) }
            var at = (j * w as int + i) * 4
            *((px as int + at) as anyptr as ptr<u32>) = dimmed(*((guide_picture as int + at) as anyptr as ptr<u32>) | 0xff000000, (much * 255.0 + 0.5) as u32)
        }
    }
    lay(veil, guide_at.left, guide_at.top, w, h, px, 255)
    room_free(px)
}

#linkid PrintWindow
fn print_window(anyptr window, anyptr canvas, u32 how):i32

// What a window shows, which may be covered.
fn window_picture(anyptr window, i32 w, i32 h):anyptr {
    [i32; 10] info = [40, w, 0 - h, 1 | 32 << 16]
    var px = room(((w * h) as int * 4) as u64)
    var dc = call(late('gdi32.dll', 'CreateCompatibleDC'), 0, 0, 0, 0, 0, 0)
    anyptr bits = null
    var picture = call(late('gdi32.dll', 'CreateDIBSection'), dc, &info[0] as anyptr as i64, 0, &bits as anyptr as i64, 0, 0)
    var had = call(late('gdi32.dll', 'SelectObject'), dc, picture, 0, 0, 0, 0)
    // PW_RENDERFULLCONTENT
    print_window(window, dc as anyptr, 2)
    libc.memcpy(px, bits, ((w * h) as int * 4) as u64)
    call(late('gdi32.dll', 'SelectObject'), dc, had, 0, 0, 0, 0)
    call(late('gdi32.dll', 'DeleteObject'), picture, 0, 0, 0, 0, 0)
    call(late('gdi32.dll', 'DeleteDC'), dc, 0, 0, 0, 0, 0)
    return px
}
