#!target linux
mod mac

// linux_clip.x: the clipboard: what others copy is read as it comes through their pipe, and what was chosen is put there and pasted
import allocator as ac
import cpui.src.core
import libc
import nacoo.src.str

bool clip_on = false
string clip_folder = ''
string clip_except = ''

// The copy that is being read: what of it, from which app, through which pipe, and as far as it came.
int copy_what = 0
string copy_from = ''
i32 copy_fd = -1
str.buf_t copy_got = str.buf_t{}

const MOST_TEXT = 1000000
const EAGAIN = 11
const MOST_FILES = 32
// Of a picture, in bytes: a photograph of a large screen as PNG is far below it. What is larger is not kept.
const MOST_PICTURE = 100000000

pub fn clip_watch(bool on, string folder, string except) {
    clip_on = on
    str.assign(&clip_folder, folder)
    str.assign(&clip_except, str.cat3('\n', except, '\n'))
    if on { make_folder(folder) } else { copy_end() }
    core.platform_native_watch_clipboard(on)
}

// Another program copied something.
fn clip_look() {
    copy_end()
    if !clip_on || core.platform_native_clipboard_has(core.PLATFORM_CLIPBOARD_SECRET) { return }
    var from = front_id()
    if str.has(clip_except, str.cat3('\n', from, '\n')) { return }
    str.assign(&copy_from, from)
    copy_read(core.PLATFORM_CLIPBOARD_FILES)
}

// Reads it as `what`, or as what comes after that: files, a text, a picture.
fn copy_read(int what) {
    if !core.platform_native_clipboard_has(what) {
        copy_next(what)
        return
    }
    copy_fd = core.platform_native_clipboard_open(what)
    if copy_fd < 0 { return }
    copy_what = what
    copy_got = str.buf()
    // F_SETFL, O_NONBLOCK
    var nonblock = 2048
    libc.fcntl(copy_fd, 4, nonblock as anyptr)
    wait_for(copy_fd, copy_more)
}

fn copy_next(int what) { if what == core.PLATFORM_CLIPBOARD_FILES { copy_read(core.PLATFORM_CLIPBOARD_TEXT) } else if what == core.PLATFORM_CLIPBOARD_TEXT { copy_read(core.PLATFORM_CLIPBOARD_PNG) } }

fn copy_end() {
    if copy_fd < 0 { return }
    no_more_of(copy_fd)
    libc.close(copy_fd)
    copy_fd = -1
    copy_got.b.deinit()
}

// Reads all that has come by now.
fn copy_more() {
    var most = MOST_TEXT * 4 // a character has four bytes at most
    if copy_what == core.PLATFORM_CLIPBOARD_PNG { most = MOST_PICTURE }
    [u8; 65536] part = []
    var n = 0
    for true {
        n = libc.read(copy_fd, &part[0] as anyptr, 65536) as int
        if n <= 0 { break }
        copy_got.bytes(&part[0] as anyptr, n)
        if copy_got.len() > most {
            copy_end()
            return
        }
    }
    if n < 0 && *errno_at() == EAGAIN { return }
    var what = copy_what
    var taken = n < 0
    if !taken && copy_got.len() > 0 {
        if what == core.PLATFORM_CLIPBOARD_FILES { taken = took_files() } else if what == core.PLATFORM_CLIPBOARD_TEXT { taken = took_text() } else { taken = took_picture() }
    }
    copy_end()
    if !taken { copy_next(what) }
}

fn copied(int kind, string s) {
    var o = str.buf()
    o.byte(kind)
    o.add(copy_from)
    o.byte(10)
    o.add(s)
    post(CLIP, 0, o.done())
}

// The path in file:///home/a%20b; '' for what is no file of this computer.
fn path_of(string uri):string {
    if !str.starts(uri, 'file://') { return '' }
    var i = str.find(uri, '/', 7)
    if i < 0 { return '' }
    var o = str.buf()
    for i < uri.len() {
        var c = uri[i] as int
        i += 1
        if c == 37 && i + 1 < uri.len() && hex(uri[i] as int) >= 0 && hex(uri[i + 1] as int) >= 0 {
            c = hex(uri[i] as int) * 16 + hex(uri[i + 1] as int)
            i += 2
        }
        o.byte(c)
    }
    return o.done()
}

// As GLib writes them: others know a file's picture by it.
fn uri_of(string path):string {
    var o = str.buf()
    o.add('file://')
    var i = 0
    for i < path.len() {
        var c = path[i] as int
        i += 1
        if (c >= 48 && c <= 57) || ((c | 32) >= 97 && (c | 32) <= 122) || str.has("/-._~!$&'()*+,:=@", str.at(&path[i - 1] as anyptr, 1)) { o.byte(c) } else {
            o.byte(37)
            o.byte('0123456789ABCDEF'[c >> 4] as int)
            o.byte('0123456789ABCDEF'[c & 15] as int)
        }
    }
    return o.done()
}

// What will be gone soon is not worth keeping.
fn lasts(string path):bool { return exists(path) && !str.starts(path, '/tmp/') && !str.starts(path, '/var/tmp/') && !str.starts(path, str.cat(env_or('XDG_CACHE_HOME', str.cat(home(), '/.cache')), '/')) }

fn took_files():bool {
    var lines = str.split(str.at(copy_got.ref(), copy_got.len()), 10)
    var o = str.buf()
    var n = 0
    // The last is the newest, so the first of them comes last.
    var i = lines.len() - 1
    for i >= 0 {
        var path = path_of(str.trim(lines[i]))
        i -= 1
        if path.len() == 0 || n == MOST_FILES || !lasts(path) { continue }
        if n > 0 { o.byte(10) }
        o.add(path)
        n += 1
    }
    lines.deinit()
    var all = o.done()
    if n > 0 { copied(70, all) }
    return n > 0
}

fn took_text():bool {
    var o = str.buf()
    var i = 0
    var n = copy_got.len()
    for i < n {
        // Lines end as here, whatever the other program ends them with.
        if !(copy_got.b[i] == 13 && i + 1 < n && copy_got.b[i + 1] == 10) { o.byte(copy_got.b[i] as int) }
        i += 1
    }
    var s = o.done()
    if str.trim(s).len() == 0 { return false }
    if str.utf8(s.ref(), s.len()) == s.len() && str.count(s) <= MOST_TEXT { copied(84, s) }
    return true
}

// Its bytes name the file, so that the same picture copied twice is one.
fn took_picture():bool {
    var h = str.hash_more(0xcbf29ce484222325 as u64, copy_got.ref(), copy_got.len())
    var o = str.buf()
    o.add(clip_folder)
    o.byte(47)
    var i = 60
    for i >= 0 {
        o.byte('0123456789abcdef'[(h >> i as u64 & 15) as int] as int)
        i -= 4
    }
    o.add('.png')
    var path = o.done()
    if exists(path) || str.write_file(path, copy_got.ref(), copy_got.len()) { copied(73, path) }
    return true
}

// --- what nacoo puts there --------------------------------------------------------------------------------------------------

pub fn clip_text(string s) { core.platform_native_set_clipboard_text(s) }

pub fn clip_files(string paths):bool {
    var all = str.split(paths, 10)
    var uris = str.buf()
    var text = str.buf()
    var i = 0
    for i < all.len() {
        if exists(all[i]) {
            uris.add(uri_of(all[i]))
            uris.add('\r\n')
            if text.len() > 0 { text.byte(10) }
            text.add(all[i])
        }
        i += 1
    }
    all.deinit()
    var ok = uris.len() > 0
    var list = uris.done()
    var plain = text.done()
    return ok && core.platform_native_set_clipboard_files(list, plain)
}

pub fn clip_image(string path):bool {
    var (ok, got) = str.read_file(path)
    var made = core.clipboard_image_from_png(got.b)
    ok = made.ok && core.platform_native_set_clipboard_image(made.image)
    made.image.png_data.deinit()
    return ok
}

const KEY_V = 47

// The launcher stays and has lent the keyboard to the window below it.
bool lent = false

fn press_paste() {
    var mods = core.PLATFORM_MOD_CTRL as int
    // In a terminal Ctrl+V is for the program in it.
    if front_is_terminal() { mods = mods | core.PLATFORM_MOD_SHIFT }
    if launcher_shown {
        lent = true
        core.platform_native_window_show_focused(launcher, false)
    }
    core.platform_native_press_key('v', KEY_V, mods)
    if launcher_shown { core.platform_native_window_show_focused(launcher, true) }
}

pub fn paste(int delay):bool {
    if !core.platform_native_can_press_keys() { return false }
    after(delay, press_paste)
    return true
}
