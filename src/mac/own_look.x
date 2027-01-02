#!target linux, windows
mod mac

// own_look.x: colors, and the windows beside the launcher as far as they are the same where there is no glass: what macOS has lie on it is
// part of the engine's picture here (../glass.x), on a background that lets a little through
import cpui.src.core
import nacoo.src.str

// Whether the system lays glass and the caret over the engine's picture.
pub const GLASS = false
pub const SIDEBAR = 43.0
// How wide a field for a shortcut is: names on caps are longer than signs.
pub const FIELD = 150.0
// They make room for the cross at its end.
pub const CROSS = 9.0

// The settings as they are followed: 0 the system's, 1 light, 2 dark.
i32 chosen_look = 0
// How it looked when the pictures were made.
int looked = 0

pub fn dark():bool {
    if chosen_look != 0 { return chosen_look == 2 }
    return system_dark == 1
}

fn mixed(int c, int with, int part):int {
    var out = 0
    var i = 16
    for i >= 0 {
        out = out | ((c >> i & 255) * (255 - part) + (with >> i & 255) * part) / 255 << i
        i -= 8
    }
    return out
}

// A color of the system by its name on macOS: all come from the desktop's accent.
pub fn color(string name):u32 {
    var accent = system_accent
    if accent < 0 {
        accent = 0x007aff
        if dark() { accent = 0x0a84ff }
    }
    if name == 'selectedContentBackgroundColor' { return (0xff000000 | mixed(accent, 0, 38)) as u32 }
    if name == 'keyboardFocusIndicatorColor' { return (0x80000000 | accent) as u32 }
    if name == 'selectedTextBackgroundColor' {
        if dark() { return (0xff000000 | mixed(accent, 0, 110)) as u32 }
        return (0xff000000 | mixed(accent, 0xffffff, 178)) as u32
    }
    return (0xff000000 | accent) as u32
}

// Over the background, for the buttons that lie on it: as macOS's glass on glass, darker in dark and lighter in light.
pub fn shade():u32 {
    if dark() { return 0x40000000 }
    return 0x66ffffff
}

// Of the menus.
pub fn raised():u32 {
    if dark() { return 0xff2c2c30 }
    return 0xffffffff
}

// How many pixels `v` points have.
pub fn pixels(f32 v):i32 { return (v * scale + 0.5) as i32 }

// --- what is only where there is glass ---------------------------------------------------------------------------------------------

pub fn flush() {}
pub fn together(i32 later) {}
pub fn glass(i32 slot, i32 shown, f32 x, f32 y, f32 w, f32 h, f32 radius) {}
pub fn glass_pixels(i32 slot, anyptr px, i32 w, i32 h) {}
pub fn caret(i32 slot, f32 x, f32 y, f32 w, f32 h, u32 color, f64 since, f32 under) {}
pub fn compact_shape(f32 wide, anyptr buttons, i32 n, f32 melt) {}
pub fn glass_pop(i32 slot, f32 by, f32 opacity, f32 x, f32 y) {}
pub fn glass_tint(i32 slot, u32 color) {}

// --- the windows beside it ------------------------------------------------------------------------------------------------------

type float_t = struct {
    core.platform_native_handle_t window
    bool made
    bool shown
    f32 w
    f32 h
    f32 radius
}

[float_t; 3] floats = []
f32 pointer_x = 0.0
f32 pointer_y = 0.0
bool pointer_down = false

// Whether the event was for one of them.
fn floating(core.platform_native_event_t e):bool {
    var i = 0
    for i < 3 && !(floats[i].made && e.window == floats[i].window.id) {
        i += 1
    }
    if i == 3 { return false }
    if i != DIALOG || !floats[i].shown { return true }
    if e.kind == core.PLATFORM_NATIVE_EVENT_SHORTCUT && e.b == 1 {
        var key = -1
        if e.a == core.KEY_ESCAPE { key = 0 } else if e.a == core.KEY_ENTER { key = 1 } else if e.a == core.KEY_TAB {
            key = 2
            if (e.wparam & (core.PLATFORM_MOD_SHIFT as u64)) != 0 { key = 3 }
        } else if e.a == core.KEY_LEFT || e.a == core.KEY_DOWN { key = 4 } else if e.a == core.KEY_RIGHT || e.a == core.KEY_UP { key = 5 }
        if key >= 0 { post(PRESS, key, '') }
    } else if e.kind == core.PLATFORM_NATIVE_EVENT_MOUSE_MOVE {
        pointer_x = e.a as f32
        pointer_y = e.b as f32
        if pointer_down { point(2) } else { point(0) }
    } else if e.kind == core.PLATFORM_NATIVE_EVENT_MOUSE_DOWN {
        pointer_down = true
        point(1)
    } else if e.kind == core.PLATFORM_NATIVE_EVENT_MOUSE_UP {
        pointer_down = false
        point(3)
    } else if e.kind == core.PLATFORM_NATIVE_EVENT_MOUSE_LEAVE { point(4) }
    return true
}

fn point(int what) { post(POINT, what, str.cat3(str.of(pointer_x as int), ' ', str.of(pointer_y as int))) }

// `of` 255 of a premultiplied pixel.
fn dimmed(u32 p, u32 of):u32 {
    var low = (p & 0x00FF00FF) * of + 0x00800080
    var high = (p >> 8 & 0x00FF00FF) * of + 0x00800080
    low = low + (low >> 8 & 0x00FF00FF) >> 8 & 0x00FF00FF
    high = high + (high >> 8 & 0x00FF00FF) & 0xFF00FF00
    return low | high
}
