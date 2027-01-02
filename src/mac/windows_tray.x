#!target windows
mod mac

// windows_tray.x: the icon beside the clock with its menu, which is what the menu bar has on macOS, and the icon of windows
import cpui.src.image
import libc
import nacoo.src.str

#linkid Shell_NotifyIconW
fn tray_icon(u32 what, anyptr data):i32

#linkid CreateIconFromResourceEx
fn icon_from(anyptr bytes, u32 n, i32 icon, u32 version, i32 w, i32 h, u32 how):anyptr

#linkid DestroyIcon
fn icon_done(anyptr icon):i32

#linkid RegisterWindowMessageW
fn message_named(anyptr name):u32

#linkid CreatePopupMenu
fn create_menu():anyptr

#linkid DestroyMenu
fn menu_done(anyptr menu):i32

#linkid AppendMenuW
fn add_to_menu(anyptr menu, u32 how, u64 id, anyptr text):i32

#linkid SetMenuDefaultItem
fn menu_usual(anyptr menu, u32 id, u32 by_place):i32

#linkid TrackPopupMenuEx
fn menu_at(anyptr menu, u32 how, i32 x, i32 y, anyptr window, anyptr without):i32

#linkid GetSystemMetricsForDpi
fn measure_of(i32 what, u32 dpi):i32

#linkid GetDpiForWindow
fn dpi_of(anyptr window):u32

#linkid SendMessageW
fn ask_window(anyptr window, u32 what, u64 w, i64 l):i64

// --- icons ----------------------------------------------------------------------------------------------------------------------

// As the system wants it, of a picture that goes with this.
fn icon_of(img_t m):anyptr {
    if m.rgba == null { return null }
    var png = image.png_encode(m.w as u32, m.h as u32, m.rgba, m.w as int * m.h as int * 4)
    var icon = icon_from(&png[0] as anyptr, png.len() as u32, 1, 0x30000, m.w, m.h, 0)
    png.deinit()
    room_free(m.rgba)
    return icon
}

fn svg_icon(string svg, int px, u32 color):anyptr {
    var m = img_t{}
    svg_draw(svg.ref(), svg.len(), px, px, color, &m)
    return icon_of(m)
}

// WM_SETICON, for the taskbar and for the title bar.
fn window_icon(anyptr window) {
    var dpi = dpi_of(window)
    // SM_CXICON, SM_CXSMICON
    ask_window(window, 0x0080, 1, svg_icon(PICTURE_NACOO, measure_of(11, dpi) as int, 0xff000000) as i64)
    ask_window(window, 0x0080, 0, svg_icon(PICTURE_NACOO, measure_of(49, dpi) as int, 0xff000000) as i64)
}

// The class of the windows that are only a picture.
fn window_class():string {
    if picture_class == null {
        picture_class = str.wide('NacooPicture')
        var c = class_t{proc: libc.to_cfn(usual_answer as anyptr), program: module_handle(null), name: picture_class}
        c.size = @sizeof(class_t) as u32
        register_class(&c as anyptr)
    }
    return 'NacooPicture'
}

anyptr picture_class = null

// --- the tray ---------------------------------------------------------------------------------------------------------------------

// NOTIFYICONDATAW
type tray_t = struct {
    u32 size
    anyptr window
    u32 id
    u32 flags
    u32 message
    anyptr icon
    [u16; 128] tip
    u32 state
    u32 state_mask
    [u16; 256] info
    u32 version
    [u16; 64] info_title
    u32 info_flags
    guid_t item
    anyptr balloon
}

// Lines of what it says, its key, and the link it stands for, with a tab between them; '-' is a line. Empty without an icon.
string tray_items = ''
anyptr tray_picture = null
// The taskbar tells all windows when it is new, as after the explorer ended.
u32 tray_created = 0

fn tray_data():tray_t {
    var d = tray_t{window: ear, id: 1}
    d.size = @sizeof(tray_t) as u32
    return d
}

pub fn menu_bar(string items) {
    str.assign(&tray_items, items)
    if tray_created == 0 { tray_created = message_named(str.wide('TaskbarCreated')) }
    tray_show()
}

pub fn no_menu_bar() {
    if tray_items.len() == 0 { return }
    str.assign(&tray_items, '')
    var d = tray_data()
    // NIM_DELETE
    tray_icon(2, &d as anyptr)
}

fn tray_show() {
    if tray_items.len() == 0 { return }
    var dpi = dpi_of(find_window(str.wide('Shell_TrayWnd'), null))
    if dpi == 0 { dpi = 96 }
    // White on a dark taskbar, which has a look of its own.
    var light = user_number('Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize', 'SystemUsesLightTheme') == 1
    var had = tray_picture
    tray_picture = svg_icon(MARK_LOGO, measure_of(49, dpi) as int, light ? 0xff1a1a1a : 0xffffffff)
    var d = tray_data()
    d.icon = tray_picture
    d.message = TRAYED
    // NIF_MESSAGE, ICON, TIP and SHOWTIP
    d.flags = 0x87
    str.to_wide(65001, 0, 'Nacoo'.ref(), 5, &d.tip as anyptr, 127)
    // NIM_MODIFY, or else NIM_ADD and NIM_SETVERSION
    if tray_icon(1, &d as anyptr) == 0 {
        tray_icon(0, &d as anyptr)
        d.version = 4
        tray_icon(4, &d as anyptr)
    }
    if had != null { icon_done(had) }
}

// NIN_SELECT and NIN_KEYSELECT: a click opens the launcher. WM_CONTEXTMENU: the menu.
fn tray_told(int what) {
    if what == 0x0400 || what == 0x0401 { tray_opens(0) } else if what == 0x007B { tray_menu() }
}

fn tray_opens(int at) {
    var lines = str.split(tray_items, 10)
    var parts = str.split(lines[at], 9)
    if parts.len() == 3 { post(OPEN, 0, parts[2]) }
    parts.deinit()
    lines.deinit()
}

fn tray_menu() {
    var menu = create_menu()
    var lines = str.split(tray_items, 10)
    for i in 0..lines.len() {
        if lines[i].len() == 0 { continue }
        // MF_SEPARATOR
        if lines[i] == '-' {
            add_to_menu(menu, 0x800, 0, null)
            continue
        }
        var parts = str.split(lines[i], 9)
        add_to_menu(menu, 0, (i + 1) as u64, str.wide(parts[0]))
        parts.deinit()
    }
    lines.deinit()
    menu_usual(menu, 0, 1)
    var at = spot_t{}
    cursor_at(&at as anyptr)
    // Or a click elsewhere would not close it.
    to_front(ear)
    // TPM_RETURNCMD, NONOTIFY and RIGHTBUTTON
    var picked = menu_at(menu, 0x182, at.x, at.y, ear, null) as int
    menu_done(menu)
    if picked > 0 { tray_opens(picked - 1) }
}

// What the system draws for the program, menus and the bars of lists, goes with its look: SetPreferredAppMode and FlushMenuThemes, which
// have no names.
fn wear_menus() {
    var theme = load_library('uxtheme.dll'.to_cstr())
    call(function_at(theme, 135), dark() ? 2 : 3, 0, 0, 0, 0, 0)
    call(function_at(theme, 136), 0, 0, 0, 0, 0, 0)
}

#linkid GetProcAddress
fn function_at(anyptr library, u64 number):anyptr
