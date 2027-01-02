#!target windows
mod mac

// windows_beside.x: what opens beside the launcher: the system's window to choose folders, the field for text in a dialog, a look into a file,
// sharing one, and dragging files out
import allocator as ac
import cpui.src.core
import libc
import nacoo.src.str

#linkid DestroyWindow
fn end_window(anyptr window):i32

#linkid SetWindowTextW
fn write_in(anyptr window, anyptr text):i32

#linkid GetWindowTextLengthW
fn length_in(anyptr window):i32

#linkid GetWindowTextW
fn text_in(anyptr window, anyptr out, i32 most):i32

// Access is for the user to give on macOS only.
pub fn allowed(int what, bool ask):bool { return true }

// --- the window to choose files -------------------------------------------------------------------------------------------------

// A path for each line, '' when there was none chosen: folders, as many as the user wants.
pub fn choose(int kind):string {
    // IFileOpenDialog
    var dialog = made_of('DC1C5A9C-E88A-4DDE-A5A1-60F82A20AEF7', 'D57C7288-D4AD-4768-BE02-9D969532D960')
    if dialog == null { return '' }
    var o = str.buf()
    // SetOptions: PICKFOLDERS, ALLOWMULTISELECT, FORCEFILESYSTEM, PATHMUSTEXIST; Show, GetResults
    com(dialog, 9, 0xA60, 0, 0, 0, 0)
    anyptr items = null
    if com(dialog, 3, hwnd() as i64, 0, 0, 0, 0) == 0 && com(dialog, 27, &items as anyptr as i64, 0, 0, 0, 0) == 0 {
        // IShellItemArray: GetCount, GetItemAt
        u32 n = 0
        com(items, 7, &n as anyptr as i64, 0, 0, 0, 0)
        for i in 0..(n as int) {
            anyptr item = null
            anyptr name = null
            com(items, 8, i as i64, &item as anyptr as i64, 0, 0, 0)
            // SIGDN_FILESYSPATH
            com(item, 5, 0x80058000, &name as anyptr as i64, 0, 0, 0)
            o.add(given(name))
            o.byte(10)
            release(item)
        }
        release(items)
    }
    release(dialog)
    return o.done()
}

// --- the field for text ------------------------------------------------------------------------------------------------------------

// The system's own, in a window over the dialog: what the engine draws lets through what is behind, which a control cannot lie on.
anyptr writing = null
anyptr writing_proc = null

// CHARFORMATW
type letters_t = struct {
    u32 size
    u32 says
    u32 effects
    i32 height
    i32 lifted
    u32 color
    [u8; 72] more
}

// 0xRRGGBB as the system has it.
fn turned(u32 c):u32 { return (c & 0xff) << 16 | (c & 0xff00) | (c >> 16 & 0xff) }

pub fn field(string text, f32 x, f32 y, f32 w, f32 h, f32 size) {
    no_field()
    load_library('Msftedit.dll'.to_cstr())
    var f = &floats[DIALOG]
    var s = scale
    var at = rect_t{}
    window_rect(f.window.id as anyptr, &at as anyptr)
    // WS_EX_TOPMOST, TOOLWINDOW; WS_POPUP, WS_VSCROLL, ES_MULTILINE, AUTOVSCROLL, NOHIDESEL and WANTRETURN
    writing = create_window(0x88, str.wide('RICHEDIT50W'), null, 0x80201144, at.left + rounded(x * s), at.top + rounded(y * s), rounded(w * s), rounded(h * s), f.window.id as anyptr, null, module_handle(null), null)
    if writing == null { return }
    writing_proc = set_window_long(writing, -4, libc.to_cfn(writes as anyptr) as i64) as anyptr
    // DWMWCP_ROUNDSMALL, and no line around it: DWMWA_BORDER_COLOR, DWMWA_COLOR_NONE
    set_attribute(writing, 33, 3)
    set_attribute(writing, 34, -2)
    set_attribute(writing, 20, dark() ? 1 : 0)
    call(late('uxtheme.dll', 'SetWindowTheme'), writing as i64, str.wide(dark() ? 'DarkMode_Explorer' : 'Explorer') as i64, 0, 0, 0, 0)
    // EM_SETTEXTMODE, TM_PLAINTEXT; EM_EXLIMITTEXT; EM_SETBKGNDCOLOR
    ask_window(writing, 0x0459, 1, 0)
    ask_window(writing, 0x0435, 0, 0x7FFFFFFF)
    ask_window(writing, 0x0443, 0, turned(dark() ? 0x2d2d31 : 0xfbfbfc) as i64)
    // LOGFONTW: its height, the weight at 16, and its name at 28.
    [i32; 23] font = []
    font[0] = 0 - rounded(size * s)
    font[4] = 400
    str.to_wide(65001, 0, 'Consolas'.ref(), 8, (&font as anyptr as int + 28) as anyptr, 31)
    ask_window(writing, 0x0030, call(late('gdi32.dll', 'CreateFontIndirectW'), &font as anyptr as i64, 0, 0, 0, 0, 0) as u64, 0)
    // EM_SETCHARFORMAT with CFM_COLOR, for all
    var c = letters_t{says: 0x40000000, color: turned(dark() ? 0xe8e8ea : 0x1d1d1f)}
    c.size = @sizeof(letters_t) as u32
    ask_window(writing, 0x0444, 4, &c as anyptr as i64)
    var gap = rounded(10.0 * s)
    var inside = rect_t{left: gap, top: rounded(8.0 * s), right: rounded(w * s) - gap / 2, bottom: rounded((h - 8.0) * s)}
    // EM_SETRECT
    ask_window(writing, 0x00B3, 0, &inside as anyptr as i64)
    write_in(writing, str.wide(text))
    // EM_EMPTYUNDOBUFFER, and the caret at the end: EM_SETSEL
    ask_window(writing, 0x00CD, 0, 0)
    ask_window(writing, 0x00B1, 0x7FFFFFFF, 0x7FFFFFFF)
    if !dialog_covered { dialog_comes() }
}

// The dialog has its picture: it is seen, and has the keyboard, or its field has.
fn dialog_comes() {
    dialog_covered = false
    if writing == null {
        to_front(floats[DIALOG].window.id as anyptr)
        return
    }
    show_window(writing, 5)
    to_front(writing)
}

pub fn no_field() {
    if writing == null { return }
    var had = writing
    writing = null
    end_window(had)
}

pub fn field_text():string {
    if writing == null { return '' }
    var n = length_in(writing) as int
    var p = room(((n + 1) * 2) as u64)
    n = text_in(writing, p, (n + 1) as i32) as int
    var s = str.narrow(p, n)
    room_free(p)
    var o = str.buf()
    for i in 0..s.len() {
        if s[i] == 13 {
            if i + 1 == s.len() || s[i + 1] != 10 { o.byte(10) }
            continue
        }
        o.byte(s[i] as int)
    }
    return o.done()
}

// The keys of the dialog that it does not write.
fn writes(anyptr window, u32 what, u64 w, i64 l):i64 {
    var control = key_state(0x11) < 0
    if what == 0x0100 && (w == 0x1B || w == 9 || (w == 13 && control)) {
        post(PRESS, w == 0x1B ? 0 : (w == 13 ? 1 : (key_state(0x10) < 0 ? 3 : 2)), '')
        return 0
    }
    // WM_CHAR of these
    if what == 0x0102 && (w == 0x1B || w == 9 || w == 10) { return 0 }
    return engine_answer(writing_proc, window, what, w, l)
}

bool dialog_covered = true
bool dialog_had_keys = false

// Who clicks elsewhere says no to the dialog. Its field is a window of its own.
fn dialog_left() {
    var front = front_window()
    if !floats[DIALOG].shown || dialog_covered { dialog_had_keys = false } else if front == (floats[DIALOG].window.id as anyptr) || (writing != null && front == writing) { dialog_had_keys = true } else if dialog_had_keys && front != null {
        dialog_had_keys = false
        post(PRESS, 0, '')
    }
}

// --- a look into a file -------------------------------------------------------------------------------------------------------------

// It is a picture of it, a player, or what the program for such files shows of them in the explorer (IPreviewHandler).
anyptr look_window = null
img_t looking_at = img_t{}
anyptr looking_player = null
anyptr looking_shown = null
string looking_path = ''

#linkid BeginPaint
fn begin_paint(anyptr window, anyptr out):anyptr

#linkid EndPaint
fn end_paint(anyptr window, anyptr p):i32

#linkid GetClientRect
fn inside_of(anyptr window, anyptr out):i32

#linkid FillRect
fn fill_area(anyptr canvas, anyptr area, anyptr brush):i32

#linkid InvalidateRect
fn paint_again(anyptr window, anyptr area, i32 clear):i32

#linkid AdjustWindowRectExForDpi
fn with_frame(anyptr area, u32 style, i32 menu, u32 more, u32 dpi):i32

const LOOK_CLASS = 'NacooLook'
// WS_OVERLAPPEDWINDOW without the buttons that make it small, WS_CLIPCHILDREN
const LOOK_STYLE = 0x02CD0000

pub fn quick_looking():bool { return look_window != null }

pub fn no_quick_look() {
    if look_window == null { return }
    look_empty()
    var had = look_window
    look_window = null
    end_window(had)
    if launcher_shown { to_front(hwnd()) }
}

fn look_empty() {
    if looking_player != null {
        // Shutdown
        com(looking_player, 38, 0, 0, 0, 0, 0)
        release(looking_player)
        looking_player = null
    }
    if looking_shown != null {
        // Unload
        com(looking_shown, 6, 0, 0, 0, 0, 0)
        release(looking_shown)
        looking_shown = null
    }
    if looking_at.rgba != null { room_free(looking_at.rgba) }
    looking_at = img_t{}
}

// What kind it is as the system groups them: PERCEIVED_TYPE_IMAGE 2, AUDIO 3 and VIDEO 4.
fn perceived(string path):int {
    var dot = path.len() - 1
    for dot > 0 && path[dot] != 46 && path[dot] != 92 {
        dot -= 1
    }
    if path[dot] != 46 { return 0 }
    i32 kind = 0
    u32 flags = 0
    call(late('shlwapi.dll', 'AssocGetPerceivedType'), str.wide(str.sub(path, dot, path.len())) as i64, &kind as anyptr as i64, &flags as anyptr as i64, 0, 0, 0)
    return kind as int
}

pub fn quick_look(string path) {
    look_empty()
    str.assign(&looking_path, path)
    var d = display_from(monitor_of(hwnd(), 2))
    var s = d.scale
    var most_w = (d.work.right - d.work.left) as f32 * 0.7
    var most_h = (d.work.bottom - d.work.top) as f32 * 0.75
    var w = libc.fminf(820.0 * s, most_w)
    var h = libc.fminf(680.0 * s, most_h)
    var kind = perceived(path)
    if kind == 2 {
        // SIIGBF_THUMBNAILONLY and BIGGERSIZEOK
        looking_at = shell_picture(str.wide(path), rounded(most_w) as int, rounded(most_h) as int, 9)
        if looking_at.rgba != null {
            var by = libc.fminf(libc.fminf(most_w / looking_at.w as f32, most_h / looking_at.h as f32), 1.0)
            w = libc.fmaxf(looking_at.w as f32 * by, 240.0 * s)
            h = libc.fmaxf(looking_at.h as f32 * by, 160.0 * s)
        }
    } else if kind == 4 { h = libc.fminf(w * 0.5625, most_h) }
    var r = rect_t{right: rounded(w), bottom: rounded(h)}
    with_frame(&r as anyptr, LOOK_STYLE, 0, 0x88, rounded(s * 96.0) as u32)
    var wide = r.right - r.left
    var tall = r.bottom - r.top
    if look_window == null {
        // IDC_ARROW
        var c = class_t{proc: libc.to_cfn(look_hears as anyptr), program: module_handle(null), name: str.wide(LOOK_CLASS), cursor: load_cursor(null, 32512 as anyptr)}
        c.size = @sizeof(class_t) as u32
        register_class(&c as anyptr)
        look_window = create_window(0x88, c.name, null, LOOK_STYLE, 0, 0, 0, 0, null, null, c.program, null)
        set_attribute(look_window, 20, dark() ? 1 : 0)
    }
    write_in(look_window, str.wide(name_of(path)))
    place_window(look_window, (0 - 1) as anyptr, (d.work.left + d.work.right - wide) / 2, (d.work.top + d.work.bottom - tall) / 2, wide, tall, 0)
    show_window(look_window, 5)
    to_front(look_window)
    paint_again(look_window, null, 1)
    // What may take a moment comes when the window is there.
    if looking_at.rgba == null { after(1, look_more) }
}

#linkid LoadCursorW
fn load_cursor(anyptr program, anyptr name):anyptr

fn look_more() {
    if look_window == null { return }
    var kind = perceived(looking_path)
    var wide = str.wide(looking_path)
    // MFPCreateMediaPlayer, which starts at once
    if kind == 3 || kind == 4 { call(late('mfplay.dll', 'MFPCreateMediaPlayer'), wide as i64, 1, 0, 0, look_window as i64, &looking_player as anyptr as i64) } else { looking_shown = previewed(wide) }
    if looking_shown == null && (looking_player == null || kind == 3) {
        // SIIGBF_BIGGERSIZEOK: what the explorer shows for it, its icon at least.
        var side = rounded(256.0 * scale) as int
        looking_at = shell_picture(wide, side, side, 1)
    }
    paint_again(look_window, null, 1)
}

// The handler that is registered for the kind of a file, showing it in the window; null when there is none.
fn previewed(anyptr path):anyptr {
    [u16; 64] class = []
    u32 n = 64
    // ASSOCSTR_SHELLEXTENSION for IPreviewHandler
    if call(late('shlwapi.dll', 'AssocQueryStringW'), 0x40, 16, file_ending(path) as i64, str.wide('{8895b1c6-b41f-4c1c-a562-0d564250836f}') as i64, &class as anyptr as i64, &n as anyptr as i64) != 0 { return null }
    var c = str.narrow(&class as anyptr, -1)
    var id = guid(str.sub(c, 1, c.len() - 1))
    var f = guid('8895B1C6-B41F-4C1C-A562-0D564250836F')
    anyptr handler = null
    // CLSCTX_LOCAL_SERVER: in a process of the system's for it.
    if co_create(&id as anyptr, null, 4, &f as anyptr, &handler as anyptr) != 0 { return null }
    // IInitializeWithStream, WithFile or WithItem: what it takes.
    var ok = false
    var by = face(handler, guid('B824B49D-22AC-4161-AC8A-9916E8FA3F7F'))
    if by != null {
        anyptr stream = null
        // STGM_SHARE_DENY_NONE
        call(late('shlwapi.dll', 'SHCreateStreamOnFileEx'), path as i64, 0x40, 0, 0, 0, &stream as anyptr as i64)
        ok = stream != null && com(by, 3, stream as i64, 0, 0, 0, 0) == 0
        release(stream)
        release(by)
    }
    if !ok {
        by = face(handler, guid('B7D14566-0509-4CCE-A71F-0A554233BD9B'))
        ok = by != null && com(by, 3, path as i64, 0, 0, 0, 0) == 0
        release(by)
    }
    if !ok {
        by = face(handler, guid('7F73BE3F-FB79-493C-A6C7-7EE14E245841'))
        var of = guid('43826D1E-E718-42EE-BC55-A1E261C37BFE')
        anyptr item = null
        ok = by != null && shell_item(path, null, &of as anyptr, &item as anyptr) == 0 && com(by, 3, item as i64, 0, 0, 0, 0) == 0
        release(item)
        release(by)
    }
    var r = rect_t{}
    inside_of(look_window, &r as anyptr)
    // SetWindow, DoPreview
    if ok && com(handler, 3, look_window as i64, &r as anyptr as i64, 0, 0, 0) >= 0 && com(handler, 5, 0, 0, 0, 0, 0) >= 0 { return handler }
    release(handler)
    return null
}

// Where a path's last dot is, or its end.
fn file_ending(anyptr path):anyptr { return call(late('shlwapi.dll', 'PathFindExtensionW'), path as i64, 0, 0, 0, 0, 0) as anyptr }

fn look_hears(anyptr window, u32 what, u64 w, i64 l):i64 {
    if what == 0x0010 {
        no_quick_look()
        return 0
    }
    // Escape, the space bar or Ctrl and Y
    if what == 0x0100 && (w == 0x1B || w == 0x20 || (w == 0x59 && key_state(0x11) < 0)) {
        no_quick_look()
        return 0
    }
    if what == 0x0005 {
        var r = rect_t{}
        inside_of(window, &r as anyptr)
        // SetRect; UpdateVideo
        if looking_shown != null { com(looking_shown, 4, &r as anyptr as i64, 0, 0, 0, 0) }
        if looking_player != null { com(looking_player, 32, 0, 0, 0, 0, 0) }
        paint_again(window, null, 1)
    }
    if what == 0x0014 { return 1 }
    if what == 0x000F {
        // PAINTSTRUCT
        [u64; 9] p = []
        look_paint(window, begin_paint(window, &p as anyptr))
        end_paint(window, &p as anyptr)
        return 0
    }
    return usual_answer(window, what, w, l)
}

type far_wide_t = fn(i64, i64, i64, i64, i64, i64, i64, i64, i64, i64, i64, i64, i64):i64

fn look_paint(anyptr window, anyptr canvas) {
    if looking_player != null && looking_at.rgba == null {
        com(looking_player, 32, 0, 0, 0, 0, 0)
        return
    }
    var r = rect_t{}
    inside_of(window, &r as anyptr)
    var back = turned(dark() ? 0x1e1e21 : 0xf7f7f9)
    var brush = call(late('gdi32.dll', 'CreateSolidBrush'), back as i64, 0, 0, 0, 0, 0)
    fill_area(canvas, &r as anyptr, brush as anyptr)
    call(late('gdi32.dll', 'DeleteObject'), brush, 0, 0, 0, 0, 0)
    if looking_at.rgba == null { return }
    var n = looking_at.w as int * looking_at.h as int
    var px = room((n * 4) as u64)
    for i in 0..n {
        var c = *((looking_at.rgba as int + i * 4) as anyptr as ptr<u32>)
        var a = c >> 24
        // 0xBBGGRR as the brush's color, over it, then the other way round.
        var made = dimmed(c & 0xffffff | 0xff000000, a) + dimmed(back | 0xff000000, 255 - a)
        *((px as int + i * 4) as anyptr as ptr<u32>) = turned(made)
    }
    var by = libc.fminf(libc.fminf((r.right as f32) / looking_at.w as f32, (r.bottom as f32) / looking_at.h as f32), 1.0)
    var w = rounded(looking_at.w as f32 * by)
    var h = rounded(looking_at.h as f32 * by)
    [i32; 10] info = [40, looking_at.w, 0 - looking_at.h, 0x200001]
    // HALFTONE
    call(late('gdi32.dll', 'SetStretchBltMode'), canvas as i64, 4, 0, 0, 0, 0)
    var far = far_t{at: late('gdi32.dll', 'StretchDIBits')}
    var stretch = (&far as anyptr) as far_wide_t
    stretch(canvas as i64, ((r.right - w) / 2) as i64, ((r.bottom - h) / 2) as i64, w as i64, h as i64, 0, 0, looking_at.w as i64, looking_at.h as i64, px as i64, &info as anyptr as i64, 0, 0x00CC0020)
    room_free(px)
}

// --- sharing, and dragging files out ---------------------------------------------------------------------------------------------

// The window that the explorer has for it: Share in the menu of a file.
pub fn share(string path, f32 x, f32 y, f32 w, f32 h) {
    // SEE_MASK_INVOKEIDLIST, FLAG_NO_UI
    var e = execute_t{how: 0x40C, window: hwnd(), verb: str.wide('Windows.ModernShare'), file: str.wide(path), shown: 1}
    e.size = @sizeof(execute_t) as u32
    shell_execute(&e as anyptr)
}

#linkid SHParseDisplayName
fn place_named(anyptr name, anyptr with, anyptr out, u32 ask, anyptr says):i32

#linkid SHCreateShellItemArrayFromIDLists
fn items_of(u32 n, anyptr all, anyptr out):i32

#linkid SHDoDragDrop
fn drag_files(anyptr window, anyptr data, anyptr from, u32 how, ptr<u32> did):i32

string dragged = ''

// Once what is drawn now is done: the drag has its own loop.
pub fn drag_out(string paths) {
    str.assign(&dragged, paths)
    after(1, drag_now)
}

fn drag_now() {
    var lines = str.split(dragged, 10)
    [anyptr; 64] places = []
    u32 n = 0
    for i in 0..lines.len() {
        if n < 64 && lines[i].len() > 0 && place_named(str.wide(lines[i]), null, &places[n as int] as anyptr, 0, null) == 0 { n += 1 }
    }
    lines.deinit()
    anyptr items = null
    anyptr data = null
    if n > 0 && items_of(n, &places as anyptr, &items as anyptr) == 0 {
        // BHID_DataObject; IDataObject
        var of = guid('B8C0BD9F-ED24-455C-83E6-D5390C4FE8C4')
        var f = guid('0000010E-0000-0000-C000-000000000046')
        com(items, 3, 0, &of as anyptr as i64, &f as anyptr as i64, &data as anyptr as i64, 0)
        release(items)
    }
    u32 did = 0
    // DROPEFFECT_COPY and LINK
    if data != null { drag_files(hwnd(), data, null, 5, &did) }
    release(data)
    for i in 0..(n as int) { co_free(places[i]) }
    // The engine has not seen the button go up: WM_LBUTTONUP, outside.
    post_message(hwnd(), 0x0202, 0, 0xFFFFFFFF)
}
