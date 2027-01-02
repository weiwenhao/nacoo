#!target windows
mod mac

// windows_drag.x: moving the launcher: two lines down the display beside its place and one over it show where it belongs, and it snaps to
// them, as in PaletteWindowController.swift. The lines are windows of their own (UpdateLayeredWindow), as FancyZones has its
import allocator as ac
import cpui.src.core
import libc
import nacoo.src.str

#linkid UpdateLayeredWindow
fn update_layered(anyptr window, anyptr screen, anyptr at, anyptr size, anyptr from, anyptr from_at, u32 key, anyptr blend, u32 how):i32

#linkid GetMessageW
fn get_message(anyptr out, anyptr window, u32 least, u32 most):i32

#linkid TranslateMessage
fn translate_message(anyptr m):i32

#linkid DispatchMessageW
fn dispatch_message(anyptr m):i64

#linkid GetAsyncKeyState
fn key_state(i32 key):i16

// --- a window that is a picture ----------------------------------------------------------------------------------------------------

// A picture in a window of its size, 0xAARRGGBB premultiplied, `strength` of 255 as strong.
fn lay(anyptr window, i32 x, i32 y, i32 w, i32 h, anyptr px, int strength) {
    // BITMAPINFOHEADER: its size, the picture's, the first row first, one plane and 32 bits.
    [i32; 10] info = [40, w, 0 - h, 1 | 32 << 16]
    var dc = call(late('gdi32.dll', 'CreateCompatibleDC'), 0, 0, 0, 0, 0, 0)
    anyptr bits = null
    var picture = call(late('gdi32.dll', 'CreateDIBSection'), dc, &info[0] as anyptr as i64, 0, &bits as anyptr as i64, 0, 0)
    if bits != null {
        libc.memcpy(bits, px, ((w * h) as int * 4) as u64)
        var had = call(late('gdi32.dll', 'SelectObject'), dc, picture, 0, 0, 0, 0)
        var at = spot_t{x: x, y: y}
        var size = spot_t{x: w, y: h}
        var from = spot_t{}
        // BLENDFUNCTION: how strong, and AC_SRC_ALPHA.
        var blend = (strength << 16 | 1 << 24) as u32
        update_layered(window, null, &at as anyptr, &size as anyptr, dc as anyptr, &from as anyptr, 0, &blend as anyptr, 2)
        call(late('gdi32.dll', 'SelectObject'), dc, had, 0, 0, 0, 0)
    }
    call(late('gdi32.dll', 'DeleteObject'), picture, 0, 0, 0, 0, 0)
    call(late('gdi32.dll', 'DeleteDC'), dc, 0, 0, 0, 0, 0)
}

// One for `lay`, over all others, through which the pointer goes: WS_EX_LAYERED, TRANSPARENT, TOPMOST, TOOLWINDOW and NOACTIVATE.
fn picture_window():anyptr { return create_window(0x080800A8, str.wide(window_class()), null, 0x80000000, 0, 0, 0, 0, null, null, module_handle(null), null) }

// --- the lines -----------------------------------------------------------------------------------------------------------------------

// Theme.Size.dropGuide… and Theme.Duration.dropGuide.
const WIDE = 2.0
const DASH = 8.0
const HOLE = 12.0
const DIM_FROM = 36.0
const DIM_OVER = 180.0
const GUIDE_MS = 240

// How far something has gone from 0 to 1 or back.
type way_t = struct {
    f32 at
    f32 to
}

fn way_t.moves(*self, f32 by):bool {
    if self.at == self.to { return false }
    if self.at < self.to { self.at = libc.fminf(self.at + by, self.to) } else { self.at = libc.fmaxf(self.at - by, self.to) }
    return true
}

fn way_t.now(*self):f32 { return self.at * self.at * (3.0 - 2.0 * self.at) }

// Left, right, across.
[anyptr; 3] lines = [null, null, null]
// Of those down and of the one across: how strong, and how far it has the accent's color.
[f32; 2] line_strength = [0.0, 0.0]
[way_t; 2] line_armed = [way_t{}, way_t{}]
way_t lines_shown = way_t{}
u64 armed_until = 0
u64 stepped = 0
bool stepping = false
display_t lines_on = display_t{}

fn nearness(f32 far):f32 { return libc.fmaxf(1.0 - libc.fmaxf(far - DIM_FROM, 0.0) / DIM_OVER, 0.0) }

fn far(i32 a, i32 b):f32 { return libc.fabsf((a - b) as f32) }

fn guides(ptr<display_t> d, spot_t home, spot_t at) {
    if lines[0] == null { for i in 0..3 { lines[i] = picture_window() } }
    lines_on = *d
    line_strength[0] = nearness(far(at.x, home.x) / d.scale)
    line_strength[1] = libc.fminf(line_strength[0], nearness(far(at.y, home.y) / d.scale))
    lines_shown.to = 1.0
    draw_lines()
    step_lines()
}

fn guides_away() {
    lines_shown.to = 0.0
    step_lines()
}

fn guide_flash(bool down, bool across) {
    line_armed[0].to = down ? 1.0 : 0.0
    line_armed[1].to = across ? 1.0 : 0.0
    armed_until = ticks() + GUIDE_MS * 2
}

fn step_lines() {
    if stepping { return }
    stepping = true
    stepped = ticks()
    after(10, lines_step)
}

fn lines_step() {
    stepping = false
    var now = ticks()
    var by = (now - stepped) as f32 / GUIDE_MS as f32
    if still() { by = 1.0 }
    if now >= armed_until {
        line_armed[0].to = 0.0
        line_armed[1].to = 0.0
    }
    var moving = lines_shown.moves(by)
    moving = line_armed[0].moves(by) || moving
    moving = line_armed[1].moves(by) || moving
    if moving { draw_lines() }
    if lines_shown.at == 0.0 && lines_shown.to == 0.0 {
        for i in 0..3 { show_window(lines[i], 0) }
        return
    }
    if moving || now < armed_until { step_lines() }
}

fn draw_lines() {
    var d = &lines_on
    var home = home_of(d)
    var s = d.scale
    var left = (home.x - d.frame.left) as f32 / s - WIDE
    var top = (home.y - d.frame.top) as f32 / s - WIDE / 2.0
    var across = panel_w + WIDE * 2.0
    var thick = rounded(WIDE * s)
    var high = d.frame.bottom - d.frame.top
    var wide = d.frame.right - d.frame.left
    draw_line(0, d.frame.left + rounded((left - WIDE / 2.0) * s), d.frame.top, thick, high, DASH, top)
    draw_line(1, d.frame.left + rounded((left + across - WIDE / 2.0) * s), d.frame.top, thick, high, DASH, top)
    draw_line(2, d.frame.left, d.frame.top + rounded((top - WIDE / 2.0) * s), wide, thick, across / libc.fmaxf(libc.roundf(across / (DASH + HOLE)), 1.0) - HOLE, left)
}

// A line of dashes, of which none is where it crosses the others, at `cross`.
fn draw_line(int i, i32 x, i32 y, i32 w, i32 h, f32 dash, f32 cross) {
    var kind = i / 2
    var armed = line_armed[kind].now()
    var c = mixed(dark() ? 0xffffff : 0, dark() ? 0x0a84ff : 0x007aff, (armed * 255.0) as int) as u32
    var strength = ((0.35 + 0.65 * armed) * 255.0) as u32
    var pixel = dimmed(c | 0xff000000, strength)
    var long = most(w as int, h as int)
    var px = room(((w * h) as int * 4) as u64)
    var period = (dash + HOLE) * lines_on.scale
    var start = (dash + HOLE / 2.0 - cross) * lines_on.scale
    for start < 0.0 { start += period }
    for k in 0..long {
        var at = start + k as f32
        if at - libc.floorf(at / period) * period >= dash * lines_on.scale { continue }
        for m in 0..((w * h) as int / long) {
            var to = w > h ? m * long + k : k * (w as int) + m
            *((px as int + to * 4) as anyptr as ptr<u32>) = pixel
        }
    }
    lay(lines[i], x, y, w, h, px, (line_strength[kind] * lines_shown.now() * 255.0) as int)
    show_window(lines[i], 8)
    room_free(px)
}

// --- the drag ----------------------------------------------------------------------------------------------------------------------

// paletteSnapDistance, and maxSnapEntrySpeedPointsPerSecond.
const NEAR = 8.0
const FAST = 600.0
// The heights it snaps to, on the center line only.
const FREE = 0
const HOME = 1
const IN_MIDDLE = 2

type snap_t = struct {
    spot_t at
    bool line
    int height
}

fn snapped(spot_t p, spot_t home, ptr<display_t> d, snap_t was, f32 speed):snap_t {
    var slow = speed <= FAST
    f32 reach = was.line ? NEAR * 2.0 : NEAR
    if far(p.x, home.x) / d.scale > reach || !(was.line || slow) { return snap_t{at: p} }
    var middle = middle_of(d)
    var to_home = far(p.y, home.y) / d.scale
    var to_middle = far(p.y, middle) / d.scale
    var height = FREE
    if to_home <= NEAR && to_home <= to_middle { height = HOME } else if to_middle <= NEAR { height = IN_MIDDLE }
    if !slow && height != was.height { height = FREE }
    var y = p.y
    if height == HOME { y = home.y } else if height == IN_MIDDLE { y = middle }
    return snap_t{at: spot_t{x: home.x, y: y}, line: true, height: height}
}

// A number with a fraction, as the settings have it.
fn decimal(f32 v):string {
    var n = libc.roundf(v * 100.0) as int
    var o = str.buf()
    if n < 0 {
        o.byte(45)
        n = 0 - n
    }
    o.num(n / 100)
    if n % 100 > 0 {
        o.byte(46)
        o.pad2(n % 100)
    }
    return o.done()
}

// From a press until the button is let go. Whether the press was one.
pub fn panel_drag():bool {
    // VK_LBUTTON
    if key_state(1) >= 0 { return false }
    if titled { return core.platform_native_window_drag(launcher) }
    var from = spot_t{}
    cursor_at(&from as anyptr)
    var origin = rect_t{}
    window_rect(hwnd(), &origin as anyptr)
    var dragging = false
    var moved = false
    var d = display_from(monitor_of(hwnd(), 2))
    var home = home_of(&d)
    var raw = spot_t{x: origin.left, y: origin.top}
    var snap = snap_t{at: raw}
    u64 then = 0
    // The height at which it came to the center line.
    var has_entered = false
    i32 entered = 0
    // MSG: the window, what, two arguments, when and where.
    [u64; 6] m = []
    for get_message(&m[0] as anyptr, null, 0, 0) > 0 {
        var what = m[1] as u32
        // WM_MOUSEMOVE. The engine waits for the end, WM_LBUTTONUP.
        if what != 0x0200 {
            translate_message(&m[0] as anyptr)
            dispatch_message(&m[0] as anyptr)
            if what == 0x0202 || key_state(1) >= 0 { break }
            continue
        }
        var at = spot_t{}
        cursor_at(&at as anyptr)
        var p = spot_t{x: origin.left + at.x - from.x, y: origin.top + at.y - from.y}
        if !dragging {
            if libc.fmaxf(far(at.x, from.x), far(at.y, from.y)) <= 3.0 * d.scale { continue }
            dragging = true
            // Being near alone does not hold a fast drag before its first move.
            var s = snapped(raw, home, &d, snap, 0.0)
            snap = snap_t{at: raw, line: s.line && far(s.at.x, raw.x) <= 1.0, height: far(s.at.y, raw.y) <= 1.0 ? s.height : FREE}
        }
        var now = ticks()
        f32 ms = then == 0 ? 16.0 : libc.fmaxf((now - then) as f32, 1.0)
        var speed = libc.sqrtf(far(p.x, raw.x) * far(p.x, raw.x) + far(p.y, raw.y) * far(p.y, raw.y)) / d.scale / ms * 1000.0
        then = now
        raw = p
        var over = monitor_at(spot_as(p.x + rounded(panel_w * d.scale / 2.0), p.y + rounded(panel_high * d.scale / 2.0)), 2)
        if over != d.monitor {
            d = display_from(over)
            home = home_of(&d)
            snap = snap_t{at: p}
            has_entered = false
        }
        var next = snapped(p, home, &d, snap, speed)
        var to_line = next.line && !snap.line
        var to_home = next.height == HOME && snap.height != HOME
        if to_line {
            entered = p.y
            has_entered = true
        }
        // dropGuideCombinedFlashTolerance
        if !next.line || far(p.y, entered) / d.scale > 6.0 { has_entered = false }
        if to_home {
            guide_flash(has_entered, true)
            has_entered = false
        } else if to_line { guide_flash(true, false) }
        guides(&d, home, next.at)
        snap = next
        moved = true
        // SWP_NOSIZE, SWP_NOACTIVATE
        place_window(hwnd(), (0 - 1) as anyptr, next.at.x, next.at.y, 0, 0, 0x11)
    }
    if !moved { return dragging }
    guides_away()
    var name = display_name(d.monitor)
    var x = (snap.at.x - d.work.left) as f32 / d.scale
    var y = (snap.at.y - d.work.top) as f32 / d.scale
    var what = snap.line ? snap.height : 0
    for i, p in places {
        if p.display == name {
            str.drop(&places[i].display)
            str.remove<kept_place_t>(&places, i)
            break
        }
    }
    if what != HOME { panel_at(name, x, y, what == IN_MIDDLE) }
    post(MOVED, what, str.cat3(name, ' ', str.cat3(decimal(x), ' ', decimal(y))))
    return true
}
