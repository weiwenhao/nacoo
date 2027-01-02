#!target windows
mod mac

// windows_window.x: the launcher's window and those beside it. What is behind them shows through as the system's own windows have it
// (DWMWA_SYSTEMBACKDROP_TYPE), and the system rounds their corners and draws their edge and shadow
import allocator as ac
import cpui.src.core
import libc
import nacoo.src.str

pub const NO_WINDOWS = 'Nacoo needs a desktop'
pub const POPUP = false
pub const ROOT = 'This PC'

core.platform_native_handle_t launcher = core.platform_native_handle_t{}
bool launcher_shown = false
// The window of the settings or the guide, which is an ordinary one.
bool titled = false
// The system has the background that lets through what is behind: Windows 11 since its second year.
bool lets_through = false
f32 panel_w = 0.0
f32 panel_most = 0.0
f32 panel_high = 0.0

type rect_t = struct {
    i32 left
    i32 top
    i32 right
    i32 bottom
}

type spot_t = struct {
    i32 x
    i32 y
}

// The round corners of the system's windows, whatever those of macOS are, and it draws their edge.
pub fn corner(f32 r):f32 { return 8.0 }
pub const FRAMED = true

fn hwnd():anyptr { return launcher.id as anyptr }

// --- how it looks -----------------------------------------------------------------------------------------------------------------

// 1 dark; the accent as 0xRRGGBB, -1 for none; and how often one of them changed.
int system_dark = 0
int system_accent = -1
int looks = 0

fn read_look() {
    system_dark = user_number('Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize', 'AppsUseLightTheme') == 0 ? 1 : 0
    // 0xAABBGGRR
    var a = user_number('Software\\Microsoft\\Windows\\DWM', 'AccentColor')
    system_accent = a < 0 ? -1 : ((a & 255) << 16 | (a & 0xFF00) | (a >> 16 & 255))
}

fn look_changed() {
    read_look()
    looks += 1
    wear_look()
    tray_show()
    post(LOOK, 0, '')
}

pub fn look(i32 look) {
    chosen_look = look
    wear_look()
}

// DWMWA_USE_IMMERSIVE_DARK_MODE of each window: the title bar, and what the background lets through.
fn wear_look() {
    i32 on = dark() ? 1 : 0
    wear_menus()
    if launcher.id != 0 { set_attribute(hwnd(), 20, on) }
    for i in 0..3 { if floats[i].made { set_attribute(floats[i].window.id as anyptr, 20, on) } }
}

fn set_attribute(anyptr window, int which, i32 value):bool {
    var v = value
    return call(late('dwmapi.dll', 'DwmSetWindowAttribute'), window as i64, which as i64, &v as anyptr as i64, 4, 0, 0) as i32 == 0
}

pub fn motion(bool on) {}

#linkid SystemParametersInfoW
fn system_parameter(u32 what, u32 with, anyptr value, u32 save):i32

// SPI_GETCLIENTAREAANIMATION: the user wants no motion.
pub fn still():bool {
    i32 on = 1
    system_parameter(0x1042, 0, &on as anyptr, 0)
    return on == 0
}

// The system has its own for windows; where it does not it is as good as opaque.
pub fn backing():u32 {
    if lets_through { return 0 }
    if dark() { return 0xf21e1e21 }
    return 0xf5f7f7f9
}

// What the settings are drawn on, where the system has no background of its own for them, and what lies on that: LayerFillColorDefault of
// WinUI.
pub fn ground(u32 usual):u32 {
    if lets_through { return 0 }
    return usual
}

pub fn layer(u32 usual):u32 {
    if !lets_through { return usual }
    if dark() { return 0x4c3a3a3a }
    return 0x80ffffff
}

// --- displays ---------------------------------------------------------------------------------------------------------------------

type display_t = struct {
    anyptr monitor
    f32 scale
    rect_t frame
    // Without the taskbar.
    rect_t work
}

#linkid GetCursorPos
fn cursor_at(anyptr spot):i32

// A point goes in a register as one number.
#linkid MonitorFromPoint
fn monitor_at(u64 spot, u32 or):anyptr

#linkid MonitorFromWindow
fn monitor_of(anyptr window, u32 or):anyptr

#linkid GetMonitorInfoW
fn monitor_info(anyptr monitor, anyptr out):i32

#linkid EnumDisplayDevicesW
fn display_device(anyptr of, u32 i, anyptr out, u32 how):i32

fn spot_as(i32 x, i32 y):u64 { return (x as u32) as u64 | (y as u32) as u64 << 32 }

// MONITORINFOEXW: its size, the display, the part without the taskbar, flags, and its name.
type monitor_t = struct {
    u32 size
    rect_t frame
    rect_t work
    u32 flags
    [u16; 32] name
}

fn display_from(anyptr monitor):display_t {
    var m = monitor_t{}
    m.size = @sizeof(monitor_t) as u32
    monitor_info(monitor, &m as anyptr)
    u32 dpi = 96
    u32 again_dpi = 96
    // MDT_EFFECTIVE_DPI
    call(late('shcore.dll', 'GetDpiForMonitor'), monitor as i64, 0, &dpi as anyptr as i64, &again_dpi as anyptr as i64, 0, 0)
    return display_t{monitor: monitor, scale: dpi as f32 / 96.0, frame: m.frame, work: m.work}
}

// The one the pointer is on; or the first, which has the taskbar.
fn display_now(bool pointer):display_t {
    var at = spot_t{}
    if pointer { cursor_at(&at as anyptr) }
    return display_from(monitor_at(spot_as(at.x, at.y), 2))
}

// What it is called from one start of the system to the next: by the name of its device, as FancyZones knows displays.
fn display_name(anyptr monitor):string {
    var m = monitor_t{}
    m.size = @sizeof(monitor_t) as u32
    monitor_info(monitor, &m as anyptr)
    // DISPLAY_DEVICEW, of 840 bytes: its size, two names, flags, and the device's path. EDD_GET_DEVICE_INTERFACE_NAME
    [u32; 210] d = []
    d[0] = 840
    display_device(&m.name[0] as anyptr, 0, &d[0] as anyptr, 1)
    var h = str.hash(str.narrow((&d[0] as anyptr as int + 328) as anyptr, -1))
    return str.cat('d', str.of((h >> 8) as int))
}

// --- where the launcher stands: a place is that of its top left --------------------------------------------------------------------

const BAR = 56.0
// So much of the bar has to be seen.
const GRASP = 44.0

bool follows = true

type kept_place_t = struct {
    string display
    f32 x
    f32 y
    bool middle
}

vec<kept_place_t> places = []

pub fn panel_follow(bool on) { follows = on }

pub fn panel_at(string display, f32 x, f32 y, bool middle) { places.push(kept_place_t{display: str.keep(display), x: x, y: y, middle: middle}) }

pub fn panel_nowhere() {
    if places.cap() == 0 { places = vec<kept_place_t>.alloc(&ac.heap, kept_place_t{display: ''}, 0) }
    for p in places { str.drop(&p.display) }
    str.clear<kept_place_t>(&places)
}

fn rounded(f32 v):i32 { return libc.roundf(v) as i32 }

fn home_of(ptr<display_t> d):spot_t {
    return spot_t{
        x: d.work.left + rounded(((d.work.right - d.work.left) as f32 - panel_w * d.scale) / 2.0),
        y: d.work.top + rounded((d.work.bottom - d.work.top) as f32 * 0.18),
    }
}

fn middle_of(ptr<display_t> d):i32 { return (d.work.top + d.work.bottom) / 2 - rounded(panel_most * d.scale / 2.0) }

fn place_on(ptr<display_t> d):spot_t {
    var at = home_of(d)
    var name = display_name(d.monitor)
    for p in places {
        if p.display != name { continue }
        var to = spot_t{x: d.work.left + rounded(p.x * d.scale), y: d.work.top + rounded(p.y * d.scale)}
        if p.middle { to = spot_t{x: at.x, y: middle_of(d)} }
        var wide = least(to.x as int + rounded(panel_w * d.scale) as int, d.work.right as int) - most(to.x as int, d.work.left as int)
        var tall = least(to.y as int + rounded(BAR * d.scale) as int, d.work.bottom as int) - most(to.y as int, d.work.top as int)
        if wide as f32 >= GRASP * d.scale && tall as f32 >= GRASP * d.scale { at = to }
    }
    return at
}

fn most(int a, int b):int {
    if a > b { return a }
    return b
}

// --- the launcher's window ----------------------------------------------------------------------------------------------------------

#linkid SetWindowPos
fn place_window(anyptr window, anyptr after, i32 x, i32 y, i32 w, i32 h, u32 how):i32

#linkid ShowWindow
fn show_window(anyptr window, i32 how):i32

#linkid SetForegroundWindow
fn to_front(anyptr window):i32

#linkid SetWindowLongPtrW
fn set_window_long(anyptr window, i32 which, i64 value):i64

#linkid GetWindowLongPtrW
fn window_long(anyptr window, i32 which):i64

#linkid CallWindowProcW
fn engine_answer(anyptr proc, anyptr window, u32 what, u64 w, i64 l):i64

#linkid GetWindowRect
fn window_rect(anyptr window, anyptr out):i32

// What had the keyboard when the launcher came.
anyptr before = null
anyptr engine_proc = null

// WM_NCACTIVATE: a window that does not have the keyboard looks as one that has, or its background would let nothing through;
// with -1 no frame is painted for it. WM_NCCALCSIZE and WM_NCHITTEST: all of it is its inside.
fn hears(anyptr window, u32 what, u64 w, i64 l):i64 {
    if what == 0x0086 { return usual_answer(window, what, 1, -1) }
    if what == 0x0083 && w != 0 { return 0 }
    if what == 0x0084 { return 1 }
    return engine_answer(engine_proc, window, what, w, l)
}

// A window without a title bar over all others, which the taskbar does not have. DWMWCP_ROUND and DWMSBT_TRANSIENTWINDOW.
fn lift(anyptr window) {
    // WS_POPUP, and WS_THICKFRAME, without which the background is grey until the window gets another size; WS_EX_TOPMOST, WS_EX_TOOLWINDOW
    set_window_long(window, -16, 0x80040000)
    set_window_long(window, -20, 0x88)
    engine_proc = set_window_long(window, -4, libc.to_cfn(hears as anyptr) as i64) as anyptr
    set_attribute(window, 33, 2)
    lets_through = set_attribute(window, 38, 3)
    set_attribute(window, 20, dark() ? 1 : 0)
    // HWND_TOPMOST; SWP_FRAMECHANGED and the window as it is
    place_window(window, (0 - 1) as anyptr, 0, 0, 0, 0, 0x33)
}

pub fn app(i32 role) {
    read_look()
    tell_start(role)
}

pub fn panel(core.platform_native_handle_t window, string title, f32 w, f32 h, f32 radius):bool {
    launcher = window
    panel_w = w
    panel_most = h
    panel_high = h
    core.platform_native_window_set_title(window, title)
    lift(hwnd())
    return core.platform_native_window_valid(window)
}

// Its place and size on a display, in the pixels of that.
fn stand(ptr<display_t> d, spot_t at, u32 how) {
    place_window(hwnd(), (0 - 1) as anyptr, at.x, at.y, rounded(panel_w * d.scale), rounded(panel_high * d.scale), how)
}

// Before a frame is drawn for the window: it is on its display from here on, but covered (DWMWA_CLOAK) until that frame is there. True when the
// pictures have to be made again.
pub fn panel_open(ptr<core.app_runner_native_t> nat):bool {
    var d = display_now(follows)
    var at = place_on(&d)
    set_attribute(hwnd(), 13, 1)
    // Where the scale is another one it is told first. SWP_NOACTIVATE
    stand(&d, at, 0x10)
    stand(&d, at, 0x10)
    // SW_SHOWNOACTIVATE
    show_window(hwnd(), 4)
    running_watch(true)
    look_at_files()
    pump(nat)
    var now = looks
    if d.scale == scale && now == looked { return false }
    scale = d.scale
    looked = now
    return true
}

pub fn panel_show() {
    launcher_shown = true
    set_attribute(hwnd(), 13, 0)
    // SW_RESTORE, for one that is asked for again
    if titled { show_window(hwnd(), 9) }
    pull_forward(hwnd())
}

pub fn panel_visible():bool { return launcher_shown }

pub fn panel_hide(i32 give_back) {
    if !launcher_shown { return }
    launcher_shown = false
    if give_back != 0 && before != null { to_front(before) }
    show_window(hwnd(), 0)
    running_watch(false)
}

pub fn panel_height(f32 h) {
    if h == panel_high { return }
    panel_high = h
    // SWP_NOMOVE, SWP_NOZORDER, SWP_NOACTIVATE
    place_window(hwnd(), null, 0, 0, rounded(panel_w * scale), rounded(h * scale), 0x16)
}

pub fn compact(i32 shown, i32 buttons, i32 chosen) {}

// --- the beat of the display ----------------------------------------------------------------------------------------------------

#linkid CreateEventW
fn create_signal(anyptr how, i32 by_hand, i32 on, anyptr name):anyptr

#linkid SetEvent
fn set_signal(anyptr signal):i32

pub const PACED = false
anyptr beat = null
bool picture_asked = false

// PICTURE comes when the display has shown the last one.
pub fn next_picture() {
    picture_asked = true
    beat_asked()
}

fn beat_told() {
    if picture_asked {
        picture_asked = false
        post(PICTURE, 0, '')
    }
    if opening != 0 { opening_step() }
}

fn beat_asked() {
    if beat == null {
        beat = create_signal(null, 0, 0, null)
        close_handle(create_thread(null, 0, libc.to_cfn(beating as anyptr), late('dwmapi.dll', 'DwmFlush'), 0, null))
    }
    set_signal(beat)
}

fn beating(anyptr flush_display):u32 {
    for true {
        wait_for_end(beat, 0xFFFFFFFF)
        call(flush_display, 0, 0, 0, 0, 0, 0)
        post_message(ear, PICTURED, 0, 0)
    }
    return 0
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
        if floating(e) { continue }
        if e.window != launcher.id { continue }
        if e.kind == core.PLATFORM_NATIVE_EVENT_BLUR { left = true }
        // Its picture is always that of the whole window, of which the compact bar shows the top.
        if e.kind == core.PLATFORM_NATIVE_EVENT_RESIZE && !titled {
            e.a = panel_w as i32
            e.b = panel_most as i32
        }
        if nat.apply_event(e) { changed += 1 }
    }
    if left && launcher_shown && !titled && !lent && front_window() != hwnd() { post(RESIGN, 0, '') }
    dialog_left()
    var s = core.platform_native_window_scale(launcher)
    if launcher_shown && s != scale {
        scale = s
        post(LOOK, 0, '')
    }
    return changed
}

// --- the settings and the guide, ordinary windows -------------------------------------------------------------------------------

// Their background is the desktop's picture, DWMSBT_MAINWINDOW. In the middle of the display with the pointer, or where the launcher comes.
fn open_titled(core.platform_native_handle_t made, string title, f32 w, f32 h, bool sized) {
    launcher = made
    titled = true
    core.platform_native_window_set_title(made, title)
    core.platform_native_window_set_resizable(made, sized)
    core.platform_native_window_set_decorations(made, true)
    if !sized {
        // Without WS_MAXIMIZEBOX
        set_window_long(hwnd(), -16, window_long(hwnd(), -16) & ~0x10000)
    }
    wear_look()
    lets_through = set_attribute(hwnd(), 38, 2)
    window_icon(hwnd())
    var d = display_now(true)
    place_window(hwnd(), null, d.work.left, d.work.top, 0, 0, 0x15)
    core.platform_native_window_resize(made, w as i32, h as i32)
    scale = core.platform_native_window_scale(made)
}

pub fn window(core.platform_native_handle_t made, string title, f32 w, f32 h, f32 sidebar):bool {
    open_titled(made, title, w, h, true)
    core.platform_native_window_set_min_size(made, w as i32, h as i32)
    var d = display_now(true)
    var r = rect_t{}
    window_rect(hwnd(), &r as anyptr)
    place_window(hwnd(), null, (d.work.left + d.work.right - r.right + r.left) / 2, (d.work.top + d.work.bottom - r.bottom + r.top) / 2, 0, 0, 0x15)
    launcher_shown = true
    core.platform_native_window_show(made)
    to_front(hwnd())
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
        var had = front_window() == (f.window.id as anyptr)
        // The launcher has the keyboard again, or what had it before.
        if had && launcher_shown { to_front(hwnd()) } else if had && before != null { to_front(before) }
        show_window(f.window.id as anyptr, 0)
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
        lift(f.window.id as anyptr)
        // WS_EX_NOACTIVATE
        if which != DIALOG { set_window_long(f.window.id as anyptr, -20, 0x08000088) }
    }
    var d = display_now(true)
    if launcher_shown { d = display_from(monitor_of(hwnd(), 2)) }
    scale = d.scale
    var wide = rounded(w * d.scale)
    var tall = rounded(h * d.scale)
    var all = (d.work.bottom - d.work.top) as f32
    var y = d.work.top + rounded((all - tall as f32) / 2.0 - all * 0.08)
    if which == NOTE { y = d.work.bottom - rounded(48.0 * d.scale) - tall } else if which == LEVEL { y = d.frame.bottom - rounded((d.frame.bottom - d.frame.top) as f32 * 0.12) - tall }
    var x = (d.work.left + d.work.right - wide) / 2
    // Twice: where the scale is another one it is told first. SWP_NOACTIVATE
    place_window(f.window.id as anyptr, (0 - 1) as anyptr, x, y, wide, tall, 0x10)
    place_window(f.window.id as anyptr, (0 - 1) as anyptr, x, y, wide, tall, 0x10)
    if f.shown { return }
    f.shown = true
    if which == DIALOG && !launcher_shown { before = front_window() }
    if which == DIALOG { dialog_covered = true }
    // Covered until it has its picture.
    set_attribute(f.window.id as anyptr, 13, 1)
    show_window(f.window.id as anyptr, 4)
}

// The picture on it, 0xAARRGGBB premultiplied.
pub fn float_pixels(i32 which, anyptr px, i32 w, i32 h) {
    var f = &floats[which as int]
    if !f.made { return }
    var back = backing()
    if back == 0 { core.platform_native_surface_present_bgra(f.window, px, w, h) } else {
        var under = dimmed(back | 0xff000000, back >> 24)
        var n = (w * h) as int
        var all = room((n * 4) as u64)
        for i in 0..n {
            var over = *((px as int + i * 4) as anyptr as ptr<u32>)
            *((all as int + i * 4) as anyptr as ptr<u32>) = over + dimmed(under, 255 - (over >> 24))
        }
        core.platform_native_surface_present_bgra(f.window, all, w, h)
        room_free(all)
    }
    set_attribute(f.window.id as anyptr, 13, 0)
    if which == DIALOG && f.shown && dialog_covered { dialog_comes() }
}
