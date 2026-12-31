#!target linux
mod mac

// linux_files.x: files: their bytes, what is known of them, and what kind they are (freedesktop's shared MIME information)
import allocator as ac
import libc
import nacoo.src.str

#linkid mmap
fn mmap(anyptr at, u64 n, i32 what, i32 how, i32 fd, i64 from):anyptr

#linkid munmap
fn munmap(anyptr at, u64 n):i32

// A file's bytes without reading them in; null when there is none or it is empty. Usable from any thread.
fn mapped_file(libc.cstr path):(anyptr, int) {
    // O_NONBLOCK: opening a pipe would wait for its writer. It has no end to seek to.
    var fd = libc.open(path, (FD_CLOEXEC | 2048) as i32, 0)
    if fd < 0 { return (null, 0) }
    var n = libc.lseek(fd, 0, 2) as int
    anyptr at = null
    if n > 0 { at = mmap(null, n as u64, 1, 2, fd, 0) }
    libc.close(fd)
    if n <= 0 || at as int == -1 { return (null, 0) }
    return (at, n)
}

// What a file says; false when there is none. A pipe is none: it would keep the reader waiting.
fn text_in(string path):(bool, str.buf_t) {
    var s = stat_of(path)
    if !s.ok || (s.mode() & 0xf000) != 0x8000 { return (false, str.buf()) }
    return str.read_file(path)
}

pub fn mapped(string path):(anyptr, int) { return mapped_file(path.to_cstr()) }
pub fn unmap(anyptr p, int n) { munmap(p, n as u64) }

// Where the program keeps its files (0), made if it is not there; the user's folder (1).
pub fn folder(int which):string {
    if which == 1 { return home() }
    var path = env_or('NACOO_HOME', str.cat(env_or('XDG_DATA_HOME', str.cat(home(), '/.local/share')), '/nacoo'))
    make_folder(path)
    return path
}

#linkid mkdir
fn mkdir(libc.cstr path, u32 mode):i32

fn make_folder(string path) {
    if path.len() < 2 || exists(path) { return }
    var i = path.len() - 1
    for i > 0 && path[i] != 47 {
        i -= 1
    }
    make_folder(str.sub(path, 0, i))
    mkdir(path.to_cstr(), 0x1C0)
}

// --- kinds of files -------------------------------------------------------------------------------------------------------------

// mime.cache, which update-mime-database makes: numbers with the high byte first, places from its start.
anyptr mimes = null
int mimes_n = 0
bool mimes_read = false

fn read_mimes():bool {
    if mimes_read { return mimes != null }
    mimes_read = true
    // The system's: a user's own kinds are few, and are in another file.
    var all = data_folders('/mime/mime.cache')
    var i = all.len() - 1
    for i >= 0 && mimes == null {
        var (at, n) = mapped(all[i])
        if n > 40 && big16(at as int) == 1 {
            mimes = at
            mimes_n = n
        } else if at != null { unmap(at, n) }
        i -= 1
    }
    all.deinit()
    return mimes != null
}

fn mime_number(int at):int {
    if at < 0 || at + 4 > mimes_n { return 0 }
    return big32(mimes as int + at)
}

fn mime_text(int at):string {
    if at <= 0 || at >= mimes_n { return '' }
    var end = at
    for end < mimes_n && byte_at(mimes as int + end) != 0 {
        end += 1
    }
    return str.at((mimes as int + at) as anyptr, end - at)
}

// Looks up a name in a list of names and what each stands for, in order of the names.
fn mime_look(int list, string name, int step):int {
    var low = 0
    var high = mime_number(list) - 1
    for low <= high {
        var mid = (low + high) / 2
        var at = list + 4 + mid * step
        var known = mime_text(mime_number(at))
        if known == name { return at }
        if str.less(known, name) { low = mid + 1 } else { high = mid - 1 }
    }
    return -1
}

// The kind that the end of a name says, from the longest end there is. `at` and `n` are the nodes for the character before `end`.
fn mime_ending(string name, int end, int n, int at):string {
    var low = 0
    var high = n - 1
    if end == 0 { return '' }
    // Names of files are nearly all ASCII; others have no ending that is known by its characters.
    var want = name[end - 1] as int
    for low <= high {
        var mid = (low + high) / 2
        var node = at + mid * 12
        var c = mime_number(node)
        if c < want { low = mid + 1 } else if c > want { high = mid - 1 } else {
            var many = mime_number(node + 4)
            var below = mime_number(node + 8)
            var longer = mime_ending(name, end - 1, many, below)
            if longer.len() > 0 { return longer }
            // The leaves have the character 0 and come first: a kind, and how much it counts when there are more, as for .md.
            var best = 0
            var weight = -1
            var i = 0
            for i < many && below + (i + 1) * 12 <= mimes_n && mime_number(below + i * 12) == 0 {
                var own = mime_number(below + i * 12 + 8) & 255
                if own > weight {
                    weight = own
                    best = mime_number(below + i * 12 + 4)
                }
                i += 1
            }
            return mime_text(best)
        }
    }
    return ''
}

fn name_of(string path):string {
    var i = path.len()
    for i > 1 && path[i - 1] != 47 {
        i -= 1
    }
    return str.sub(path, i, path.len())
}

// What kind a name says, '' for none.
fn mime_of_name(string name):string {
    if !read_mimes() { return '' }
    var literal = mime_look(mime_number(12), name, 12)
    if literal >= 0 { return mime_text(mime_number(literal + 4)) }
    var tree = mime_number(16)
    var kind = mime_ending(name, name.len(), mime_number(tree), mime_number(tree + 4))
    if kind.len() == 0 { kind = mime_ending(str.lower(name), name.len(), mime_number(tree), mime_number(tree + 4)) }
    return kind
}

fn mime_of(string path):string {
    var s = stat_of(path)
    if s.is_folder() { return 'inode/directory' }
    var kind = mime_of_name(name_of(path))
    if kind.len() > 0 { return kind }
    if s.ok && (s.mode() & 0x49) != 0 { return 'application/x-executable' }
    return 'application/octet-stream'
}

// Whether a kind is one of `what`: a program's source is a text.
fn mime_is(string kind, string what, int depth):bool {
    if kind == what || (what == 'text/plain' && str.starts(kind, 'text/')) { return true }
    if depth == 8 || kind.len() == 0 { return false }
    var at = mime_look(mime_number(8), kind, 8)
    if at < 0 { return false }
    var list = mime_number(at + 4)
    var n = mime_number(list)
    var i = 0
    for i < n && list + 4 * (i + 1) < mimes_n {
        i += 1
        if mime_is(mime_text(mime_number(list + 4 * i)), what, depth + 1) { return true }
    }
    return false
}

// The icon for a file and the one to take when the theme has none like it.
fn icon_names(string path):(string, string) {
    var kind = mime_of(path)
    if kind == 'inode/directory' { return (folder_icon(path), 'folder') }
    var own = str.buf()
    var i = 0
    var slash = 0
    for i < kind.len() {
        if kind[i] == 47 {
            own.byte(45)
            slash = i
        } else { own.byte(kind[i] as int) }
        i += 1
    }
    var name = own.done()
    if !read_mimes() { return (name, 'text-x-generic') }
    var named = mime_look(mime_number(32), kind, 8)
    if named >= 0 { name = mime_text(mime_number(named + 4)) }
    var like = mime_look(mime_number(36), kind, 8)
    if like >= 0 { return (name, mime_text(mime_number(like + 4))) }
    return (name, str.cat(str.sub(kind, 0, slash), '-x-generic'))
}

// The folders that have an icon of their own, as xdg-user-dirs names them.
fn folder_icon(string path):string {
    if path == home() { return 'user-home' }
    var list = str.split('DESKTOP user-desktop|DOCUMENTS folder-documents|DOWNLOAD folder-download|MUSIC folder-music|PICTURES folder-pictures|PUBLICSHARE folder-publicshare|TEMPLATES folder-templates|VIDEOS folder-videos', 124)
    var out = 'folder'
    var i = 0
    for i < list.len() {
        var gap = str.find(list[i], ' ', 0)
        if user_folder(str.sub(list[i], 0, gap)) == path { out = str.sub(list[i], gap + 1, list[i].len()) }
        i += 1
    }
    list.deinit()
    return out
}

string user_folders = ''

// One of xdg-user-dirs' folders: DOCUMENTS, DOWNLOAD and so on; '' when it is not set.
fn user_folder(string which):string {
    if user_folders.len() == 0 {
        var (ok, got) = text_in(str.cat(env_or('XDG_CONFIG_HOME', str.cat(home(), '/.config')), '/user-dirs.dirs'))
        got.byte(10)
        user_folders = got.kept()
    }
    var from = str.find(user_folders, str.cat3('XDG_', which, '_DIR="'), 0)
    if from < 0 { return '' }
    from += which.len() + 10
    var end = str.find(user_folders, '"', from)
    if end < 0 { return '' }
    var path = str.sub(user_folders, from, end)
    if str.starts(path, '$HOME') { path = str.cat(home(), str.sub(path, 5, path.len())) }
    return path
}

string kind_asked = ''
string kind_said = ''

// What kind of file, in the user's language, as the comment in the file for its kind says.
pub fn kind(string path):string {
    var mime = mime_of(path)
    if mime == kind_asked { return str.at(kind_said.ref(), kind_said.len()) }
    str.assign(&kind_asked, mime)
    read_tongues()
    var best = said_t{}
    var roots = data_folders('/mime/')
    var i = 0
    for i < roots.len() && best.how == 1000 {
        var (ok, got) = text_in(str.cat3(roots[i], mime, '.xml'))
        var all = got.done()
        i += 1
        var at = str.find(all, '<comment', 0)
        for at >= 0 {
            var close = str.find(all, '>', at)
            var end = str.find(all, '</comment>', at)
            if close < 0 || end < close { break }
            var lang = str.find(str.sub(all, at, close), 'xml:lang="', 0)
            var of = ''
            if lang >= 0 { of = str.sub(all, at + lang + 10, close - 1) }
            best.take(of, str.sub(all, close + 1, end))
            at = str.find(all, '<comment', end)
        }
    }
    roots.deinit()
    var text = best.text
    if text.len() > 0 { text = str.capital(text) }
    str.assign(&kind_said, text)
    return text
}

// d (folder), f (file) or - (nothing there), tab, bytes, tab, when made, tab, when changed, tab, what kind, tab, its flags in the index.
pub fn facts(string path):string {
    var s = stat_of(path)
    var o = str.buf()
    if !s.ok { return '-\t0\t0\t0\t' }
    if s.is_folder() { o.byte(100) } else { o.byte(102) }
    o.byte(9)
    o.num(s.number(STAT_SIZE))
    o.byte(9)
    o.num(born_at(path, s.number(STAT_CHANGED)))
    o.byte(9)
    o.num(s.number(STAT_CHANGED))
    o.byte(9)
    o.add(kind(path))
    o.byte(9)
    if s.is_folder() { o.byte(49) } else { o.num(kind_of(path) << 3) }
    return o.done()
}

// The number of the call statx, for which musl has no function.
#target amd64
const STATX = 332
#target arm64
const STATX = 291

// When a file was made, where the file system keeps that.
fn born_at(string path, int or):int {
    [u8; 256] x = []
    // AT_FDCWD, STATX_BTIME; stx_mask first, stx_btime at 80.
    if syscall(STATX, -100, path.to_cstr() as anyptr as i64, 0, 0x800, &x[0] as anyptr as i64) != 0 { return or }
    if (*(&x[0] as anyptr as ptr<u32>) & 0x800) == 0 { return or }
    return *(&x[80] as anyptr as ptr<i64>) as int
}
