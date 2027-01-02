#!target windows
mod mac

// windows_clip.x: the clipboard: what others copy is read when the system tells of it, and what was chosen is put there and pasted
import allocator as ac
import cpui.src.core
import libc
import nacoo.src.str

#linkid AddClipboardFormatListener
fn listen_clipboard(anyptr window):i32

#linkid RemoveClipboardFormatListener
fn unlisten_clipboard(anyptr window):i32

#linkid OpenClipboard
fn open_clipboard(anyptr window):i32

#linkid CloseClipboard
fn close_clipboard():i32

#linkid EmptyClipboard
fn empty_clipboard():i32

#linkid GetClipboardData
fn clipboard_get(u32 what):anyptr

#linkid SetClipboardData
fn clipboard_put(u32 what, anyptr memory):anyptr

#linkid IsClipboardFormatAvailable
fn clipboard_has(u32 what):i32

#linkid RegisterClipboardFormatW
fn clipboard_kind(anyptr name):u32

#linkid GetClipboardSequenceNumber
fn clipboard_number():u32

#linkid GetClipboardOwner
fn clipboard_owner():anyptr

#linkid GlobalAlloc
fn shared_room(u32 how, u64 n):anyptr

#linkid GlobalLock
fn shared_at(anyptr memory):anyptr

#linkid GlobalUnlock
fn shared_done(anyptr memory):i32

#linkid GlobalSize
fn shared_size(anyptr memory):u64

#linkid DragQueryFileW
fn dropped_file(anyptr drop, u32 i, anyptr out, u32 most):u32

#linkid GetTempPathW
fn temporary_path(u32 most, anyptr out):u32

const UNICODE_TEXT = 13
const BITMAP = 2
const DROPPED_FILES = 15

const MOST_TEXT = 1000000
const MOST_FILES = 32
// Of a picture, in bytes: a photograph of a large screen as PNG is far below it. What is larger is not kept.
const MOST_PICTURE = 100000000

bool clip_on = false
string clip_folder = ''
string clip_except = ''
// The copy that is read: how often another program had the clipboard then, and which app it is from.
int clip_tries = 0
string copy_from = ''
// The number of the clipboard after this program put something there.
u32 clip_own = 0

pub fn clip_watch(bool on, string folder, string except) {
    if on != clip_on { if on { listen_clipboard(ear) } else { unlisten_clipboard(ear) } }
    clip_on = on
    str.assign(&clip_folder, folder)
    str.assign(&clip_except, str.cat3('\n', str.lower(except), '\n'))
    if on { create_folders(null, str.wide(backward(folder)), null) }
}

fn excepted(string id):bool { return id.len() > 0 && str.has(clip_except, str.cat3('\n', str.lower(id), '\n')) }

// The program says that what it copied is not for a history: each of these is what Windows' own, or others before it, go by.
fn is_secret():bool {
    if clipboard_has(clipboard_kind(str.wide('ExcludeClipboardContentFromMonitorProcessing'))) != 0 || clipboard_has(clipboard_kind(str.wide('Clipboard Viewer Ignore'))) != 0 { return true }
    var kind = clipboard_kind(str.wide('CanIncludeInClipboardHistory'))
    if clipboard_has(kind) == 0 { return false }
    var memory = clipboard_get(kind)
    if memory == null { return false }
    var at = shared_at(memory)
    var no = at != null && *(at as ptr<u32>) == 0
    shared_done(memory)
    return no
}

// Another program copied something.
fn clip_look() {
    clip_tries = 0
    clip_read()
}

fn clip_read() {
    if !clip_on || clipboard_number() == clip_own { return }
    // Others look at it at the same time.
    if open_clipboard(ear) == 0 {
        clip_tries += 1
        if clip_tries < 10 { after(20, clip_read) }
        return
    }
    if !is_secret() {
        var window = clipboard_owner()
        var o = owner_t{}
        if window != null {
            u32 process = 0
            process_of_window(window, &process)
            o = owner_of_process(process)
        }
        // What came over from another computer, or was copied by the system for an app.
        if app_of(o) < 0 { o = owner_of(front_window()) }
        var i = app_of(o)
        var program = name_of(o.program)
        if !excepted(program) && (i < 0 || !excepted(apps_found[i].id)) {
            str.assign(&copy_from, i >= 0 ? apps_found[i].id : program)
            if !took_files() && !took_text() { take_picture() }
        }
    }
    close_clipboard()
}

fn copied(int kind, string from, string s) {
    var o = str.buf()
    o.byte(kind)
    o.add(from)
    o.byte(10)
    o.add(s)
    post(CLIP, 0, o.done())
}

// What will be gone soon is not worth keeping.
fn lasts(string path):bool {
    [u16; 400] out = []
    var n = temporary_path(400, &out as anyptr) as int
    return exists(path) && !str.starts(str.lower(path), str.lower(str.narrow(&out as anyptr, n)))
}

fn took_files():bool {
    var drop = clipboard_has(DROPPED_FILES) != 0 ? clipboard_get(DROPPED_FILES) : null
    if drop == null { return false }
    var o = str.buf()
    var n = 0
    // The last is the newest, so the first of them comes last.
    var i = dropped_file(drop, 0xFFFFFFFF, null, 0) as int - 1
    for i >= 0 {
        [u16; 4096] name = []
        var path = str.narrow(&name as anyptr, dropped_file(drop, i as u32, &name as anyptr, 4096) as int)
        i -= 1
        if path.len() == 0 || n == MOST_FILES || !lasts(path) { continue }
        if n > 0 { o.byte(10) }
        o.add(path)
        n += 1
    }
    var all = o.done()
    if n > 0 { copied(70, copy_from, all) }
    return n > 0
}

fn took_text():bool {
    var memory = clipboard_has(UNICODE_TEXT) != 0 ? clipboard_get(UNICODE_TEXT) : null
    if memory == null { return false }
    var at = shared_at(memory)
    if at == null { return false }
    var most = (shared_size(memory) / 2) as int
    var n = 0
    for n < most && *((at as int + n * 2) as anyptr as ptr<u16>) != 0 {
        n += 1
    }
    var s = n > MOST_TEXT * 2 ? '' : str.narrow(at, n)
    shared_done(memory)
    var o = str.buf()
    for i in 0..s.len() {
        // Lines end with one character here.
        if !(s[i] == 13 && i + 1 < s.len() && s[i + 1] == 10) { o.byte(s[i] as int) }
    }
    s = o.done()
    if str.trim(s).len() == 0 { return n > MOST_TEXT * 2 }
    if str.count(s) <= MOST_TEXT { copied(84, copy_from, s) }
    return true
}

// A picture on its way into a file: its bytes as they came, or its pixels.
type copy_t = struct {
    str.buf_t bytes
    img_t pixels
    string from
    u64 name
}

fn take_picture() {
    var c = copy_t{bytes: str.buf(), from: copy_from}
    // Browsers and editors have it as a file too, with what is clear of it.
    var png = clipboard_kind(str.wide('PNG'))
    var memory = clipboard_has(png) != 0 ? clipboard_get(png) : null
    if memory != null {
        var n = shared_size(memory) as int
        var at = shared_at(memory)
        if at != null && n <= MOST_PICTURE { c.bytes.bytes(at, n) }
        shared_done(memory)
    } else if clipboard_has(BITMAP) != 0 { c.pixels = pixels_of(clipboard_get(BITMAP), true) }
    if c.bytes.len() == 0 && c.pixels.rgba == null {
        c.bytes.b.deinit()
        return
    }
    c.from = str.keep(copy_from)
    work(ac.new(c) as anyptr, picture_read, picture_taken)
}

fn picture_read(anyptr p) {
    var c = p as ptr<copy_t>
    if c.pixels.rgba != null {
        c.bytes.b.deinit()
        c.bytes = png_of(&c.pixels)
        room_free(c.pixels.rgba)
    }
    c.name = str.hash_more(0xcbf29ce484222325 as u64, c.bytes.ref(), c.bytes.len())
}

// Its bytes name the file, so that the same picture copied twice is one.
fn picture_taken(anyptr p) {
    var c = p as ptr<copy_t>
    var o = str.buf()
    o.add(clip_folder)
    o.add(SLASH)
    var i = 60
    for i >= 0 {
        o.byte('0123456789abcdef'[(c.name >> i as u64 & 15) as int] as int)
        i -= 4
    }
    o.add('.png')
    var path = o.done()
    if clip_on && (exists(path) || str.write_file(path, c.bytes.ref(), c.bytes.len())) { copied(73, c.from, path) }
    c.bytes.b.deinit()
    str.drop(&c.from)
    ac.free(c)
}

// --- what nacoo puts there --------------------------------------------------------------------------------------------------

pub fn clip_text(string s) {
    var o = str.buf()
    for i in 0..s.len() {
        // Lines end with two here.
        if s[i] == 10 && (i == 0 || s[i - 1] != 13) { o.byte(13) }
        o.byte(s[i] as int)
    }
    core.platform_native_set_clipboard_text(o.done())
    clip_own = clipboard_number()
}

pub fn clip_files(string paths):bool {
    // DROPFILES: where the names begin, a place, and that they are UTF-16; then each with a zero after it, and one more.
    var o = str.buf()
    [u32; 5] head = [20, 0, 0, 0, 1]
    o.bytes(&head as anyptr, 20)
    var all = str.split(paths, 10)
    var some = false
    for path in all {
        if !exists(path) { continue }
        some = true
        var wide = str.wide(path) as int
        for true {
            o.bytes(wide as anyptr, 2)
            if *(wide as anyptr as ptr<u16>) == 0 { break }
            wide += 2
        }
    }
    all.deinit()
    o.byte(0)
    o.byte(0)
    var done = false
    if some && open_clipboard(ear) != 0 {
        empty_clipboard()
        // GMEM_MOVEABLE
        var memory = shared_room(2, o.len() as u64)
        libc.memcpy(shared_at(memory), o.ref(), o.len() as u64)
        shared_done(memory)
        done = clipboard_put(DROPPED_FILES, memory) != null
        close_clipboard()
        clip_own = clipboard_number()
    }
    o.b.deinit()
    return done
}

pub fn clip_image(string path):bool {
    var (ok, got) = str.read_file(path)
    var made = core.clipboard_image_from_png(got.b)
    ok = made.ok && core.platform_native_set_clipboard_image(made.image)
    made.image.png_data.deinit()
    clip_own = clipboard_number()
    return ok
}

// --- pasting --------------------------------------------------------------------------------------------------------------------

#linkid SendInput
fn send_input(u32 n, anyptr all, i32 size):u32

// INPUT: that it is a key, which, and what of it.
type input_t = struct {
    u64 kind
    u16 key
    u16 scan
    u32 how
    u32 when
    u64 more
    u64 rest
}

fn press(int key, bool up) {
    // Programs of XAML go by the scan code.
    var i = input_t{kind: 1, key: key as u16, scan: map_key(key as u32, 0) as u16, how: up ? 2 : 0}
    send_input(1, &i as anyptr, @sizeof(input_t) as i32)
}

// The launcher stays and has lent the keyboard to the window below it.
bool lent = false
anyptr paste_to = null
u32 paste_number = 0

pub fn paste(int delay):bool {
    paste_to = before
    paste_number = clipboard_number()
    after(delay, press_paste)
    return true
}

fn press_paste() {
    // Something else was copied since, or the user went elsewhere.
    if clipboard_number() != paste_number || paste_to == null { return }
    if launcher_shown {
        lent = true
        to_front(paste_to)
    }
    if front_window() != paste_to {
        lent = false
        return
    }
    // Those of the shortcut that are still held would make another one of it: Shift, Alt and the one with Windows' mark.
    [int; 6] held = [0xA0, 0xA1, 0xA4, 0xA5, 0x5B, 0x5C]
    for i in 0..6 { if key_state(held[i] as i32) < 0 { press(held[i], true) } }
    press(0x11, false)
    press(0x56, false)
    press(0x56, true)
    press(0x11, true)
    // It takes the keys in a moment.
    if lent { after(50, come_back) }
}

// The system lets a program come to the front that made the last input, so an empty one of the mouse goes before, as PowerToys does it.
fn pull_forward(anyptr window) {
    var i = input_t{}
    send_input(1, &i as anyptr, @sizeof(input_t) as i32)
    to_front(window)
}

fn come_back() {
    if launcher_shown { pull_forward(hwnd()) }
    lent = false
}
