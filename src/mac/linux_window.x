#!target linux
mod mac

// linux_window.x: the launcher's window and those beside it, on the compositor's layer over all others. There is no glass: what macOS has
// lie on it is part of the engine's picture here (../glass.x), on a background that lets a little through
import allocator as ac
import cpui.src.core
import cpui.src.render
import libc
import nacoo.src.str

pub const NO_WINDOWS = 'Nacoo needs a Wayland compositor'

core.platform_native_handle_t launcher = core.platform_native_handle_t{}
bool launcher_shown = false
bool blurs = false

pub fn app(i32 role) {
    core.platform_native_set_app_id('com.nacoo.app')
    ask_settings()
    tell_start(role != 0)
}

pub fn look(i32 look) { chosen_look = look }

pub fn motion(bool on) {}

// What windows have for a background, more of it where nothing behind them is blurred.
pub fn backing():u32 {
    if dark() {
        if blurs { return 0xb81c1c1f }
        return 0xf21e1e21
    }
    if blurs { return 0xb8f4f4f6 }
    return 0xf5f7f7f9
}
pub fn ground(u32 usual):u32 { return usual }
pub fn layer(u32 usual):u32 { return usual }
pub fn corner(f32 r):f32 { return r }
pub const FRAMED = false

pub const POPUP = false
pub const USUAL = '49|1'
pub const ROOT = '/'

// --- the launcher's window ------------------------------------------------------------------------------------------------------

pub fn panel(core.platform_native_handle_t window, string title, f32 w, f32 h, f32 radius):bool {
    launcher = window
    core.platform_native_window_set_always_on_top(window, true)
    core.platform_native_window_set_transparent(window, true)
    [core.platform_native_blur_t; core.PLATFORM_NATIVE_BLURS] areas = []
    areas[0] = core.platform_native_blur_t{area: render.rect_new(0.0, 0.0, w, h), radius: radius}
    blurs = core.platform_native_window_set_blur(window, &areas, 1)
    return core.platform_native_window_valid(window)
}

// How high the screens are, in points. Which one the window comes to is the compositor's choice: the first counts, until it was on one.
fn screen_height():f32 {
    var all = core.platform_native_monitors(launcher)
    defer all.deinit()
    var (has, at) = core.platform_native_window_current_monitor(launcher)
    var i = 0
    for i < all.len() {
        var m = all[i]
        i += 1
        if !has || (m.physical.x == at.x && m.physical.y == at.y) { return m.physical.h / m.scale }
    }
    return 1080.0
}

// Before a frame is drawn for the window: it is on its screen from here on, whose scale is known now. True when the pictures have to be made
// again.
pub fn panel_open(ptr<core.app_runner_native_t> nat):bool {
    core.platform_native_window_set_position(launcher, core.PLATFORM_CENTERED as i32, libc.roundf(screen_height() * 0.18) as i32)
    core.platform_native_window_show_focused(launcher, true)
    launcher_shown = true
    look_at_files()
    pump(nat)
    session.wait(100)
    var now = looks
    if core.platform_native_window_scale(launcher) == scale && now == looked { return false }
    scale = core.platform_native_window_scale(launcher)
    looked = now
    return true
}

pub fn panel_show() {}
pub fn panel_visible():bool { return launcher_shown }

pub fn panel_hide(i32 give_back) {
    launcher_shown = false
    if returning.len() == 0 { core.platform_native_watch_toplevels(false) }
    core.platform_native_window_hide(launcher)
}

f32 launcher_high = 0.0

// The window stays as high as it can be: where it shows nothing the pointer goes through.
pub fn panel_height(f32 h) {
    if h == launcher_high { return }
    launcher_high = h
    var info = core.platform_native_window_rect(launcher)
    var area = render.rect_new(0.0, 0.0, info.width as f32, h)
    core.platform_native_window_set_input_area(launcher, true, area)
}

// The wait for events lasts until the last frame is on the screen, so the next one can be drawn at once.
pub const PACED = true
pub fn next_picture() {}
pub fn panel_drag():bool { return false }
pub fn panel_follow(bool on) {}
pub fn panel_at(string display, f32 x, f32 y, bool middle) {}
pub fn panel_nowhere() {}

// What is behind the launcher is blurred, but not between the bar and its round buttons.
pub fn compact(i32 shown, i32 buttons, i32 chosen) {
    if !blurs { return }
    var w = core.platform_native_window_rect(launcher).width as f32
    [core.platform_native_blur_t; core.PLATFORM_NATIVE_BLURS] areas = []
    if shown == 0 {
        areas[0] = core.platform_native_blur_t{area: render.rect_new(0.0, 0.0, w, launcher_high), radius: 26.0}
        core.platform_native_window_set_blur(launcher, &areas, 1)
        return
    }
    var n = buttons as int
    if n >= core.PLATFORM_NATIVE_BLURS { n = core.PLATFORM_NATIVE_BLURS - 1 }
    var wide = w - 64.0 * n as f32
    areas[0] = core.platform_native_blur_t{area: render.rect_new(0.0, 0.0, wide, launcher_high), radius: launcher_high / 2.0}
    var i = 0
    for i < n {
        areas[i + 1] = core.platform_native_blur_t{area: render.rect_new(wide + 10.0 + 64.0 * i as f32, 1.0, 54.0, 54.0), radius: 27.0}
        i += 1
    }
    core.platform_native_window_set_blur(launcher, &areas, n + 1)
}


// --- what the engine's windows are told -----------------------------------------------------------------------------------------

// Hands the launcher its events, and keeps those of the windows beside it. How many changed something.
pub fn pump(ptr<core.app_runner_native_t> nat):int {
    core.platform_native_pump()
    var changed = 0
    var left = false
    var i = 0
    for i < 256 {
        i += 1
        var e = core.platform_native_poll_event()
        if e.kind == core.PLATFORM_NATIVE_EVENT_NONE { break }
        if e.kind == core.PLATFORM_NATIVE_EVENT_CLIPBOARD { clip_look() } else if e.kind == core.PLATFORM_NATIVE_EVENT_TOPLEVELS { windows_changed() }
        if floating(e) || recorded(e) { continue }
        if e.kind == core.PLATFORM_NATIVE_EVENT_BLUR && e.window == launcher.id { left = !lent } else if e.kind == core.PLATFORM_NATIVE_EVENT_FOCUS && e.window == launcher.id { lent = false }
        if nat.apply_event(e) { changed += 1 }
    }
    if left && launcher_shown && !core.platform_native_window_has_focus(launcher) { post(RESIGN, 0, '') }
    var s = core.platform_native_window_scale(launcher)
    if launcher_shown && s != scale {
        scale = s
        post(LOOK, 0, '')
    }
    return changed
}

// The window of the settings, an ordinary one.
pub fn window(core.platform_native_handle_t made, string title, f32 w, f32 h, f32 sidebar):bool {
    launcher = made
    launcher_shown = true
    core.platform_native_window_set_title(made, title)
    core.platform_native_window_show(made)
    scale = core.platform_native_window_scale(made)
    return core.platform_native_window_valid(made)
}

pub fn window_name(string title) { core.platform_native_window_set_title(launcher, title) }

// --- the windows beside it ------------------------------------------------------------------------------------------------------

pub fn floater(i32 which, i32 shown, f32 w, f32 h, f32 radius) {
    var f = &floats[which as int]
    if shown == 0 {
        if !f.shown { return }
        f.shown = false
        pointer_down = false
        core.platform_native_window_destroy(f.window)
        f.made = false
        return
    }
    f.w = w
    f.h = h
    f.radius = radius
    if !f.made {
        var made = core.platform_native_window_create_styled(w as i32, h as i32, false, false, false)
        if made.status != core.PLATFORM_NATIVE_OK { return }
        f.window = made.handle
        f.made = true
        core.platform_native_window_set_transparent(f.window, true)
        core.platform_native_window_set_always_on_top(f.window, true)
        if which != DIALOG { core.platform_native_window_set_click_through(f.window, true) }
    } else { core.platform_native_window_resize(f.window, w as i32, h as i32) }
    var tall = screen_height()
    var y = (tall - h) / 2.0 - tall * 0.08
    if which == NOTE { y = tall - 48.0 - h } else if which == LEVEL { y = tall * 0.88 - h }
    core.platform_native_window_set_position(f.window, core.PLATFORM_CENTERED as i32, libc.roundf(y) as i32)
    if !f.shown { core.platform_native_window_show_focused(f.window, which == DIALOG) }
    f.shown = true
    scale = core.platform_native_window_scale(f.window)
}

// The picture on it, 0xAARRGGBB premultiplied, with the window's background under it.
pub fn float_pixels(i32 which, anyptr px, i32 w, i32 h) {
    var f = &floats[which as int]
    if !f.made { return }
    var to = core.platform_native_present_begin(f.window, w, h)
    if !to.ok { return }
    var under = canvas().draw_transparent(f.w, f.h, fn(ptr<render.frame_t> frame) { sheet(frame, f.w, f.h, f.radius) })
    var y = 0
    for y < h as int {
        var x = 0
        for x < w as int {
            var over = dimmed(*((px as int + (y * w as int + x) * 4) as anyptr as ptr<u32>), inside(x, y, w as int, h as int, f.radius * scale))
            var below = under.pixels[y * under.width as int + x]
            *((to.base as int + (y * to.stride + x) * 4) as anyptr as ptr<u32>) = over + dimmed(below, 255 - (over >> 24))
            x += 1
        }
        y += 1
    }
    under.pixels.deinit()
    core.platform_native_present_damage(f.window, 0, 0, w, h)
    core.platform_native_present_end(f.window, to.index)
}

// How much of a pixel is within round corners, of 255.
fn inside(int x, int y, int w, int h, f32 radius):u32 {
    var over_x = radius - 0.5 - libc.fminf(x as f32, (w - 1 - x) as f32)
    var over_y = radius - 0.5 - libc.fminf(y as f32, (h - 1 - y) as f32)
    if over_x <= 0.0 || over_y <= 0.0 { return 255 }
    var out = libc.sqrtf(over_x * over_x + over_y * over_y) - radius + 0.5
    if out <= 0.0 { return 255 }
    if out >= 1.0 { return 0 }
    return ((1.0 - out) * 255.0) as u32
}

fn sheet(ptr<render.frame_t> frame, f32 w, f32 h, f32 radius) {
    var c = backing()
    var edge = render.color_hex(0x000000).alpha(0.14)
    if dark() { edge = render.color_hex(0xffffff).alpha(0.16) }
    frame.rounded(render.rect_new(0.0, 0.0, w, h), radius, color_of(c).alpha((c >> 24) as f32 / 255.0))
    var line = 1.0 / scale
    var half = line / 2.0
    frame.stroke_rounded(render.rect_new(half, half, w - line, h - line), render.corners_all(radius - half), render.stroke_style_new(line), edge, render.rect_new(0.0, 0.0, w, h))
}
