#!target linux
mod mac

// linux_trash.x: the trash as freedesktop.org's specification has it: files in `files`, and for each a note in `info` of where it was
import allocator as ac
import libc
import libc.dirent
import nacoo.src.str

const O_WRITE_NEW = 0x80000 | 1 | 64 | 128 // O_CLOEXEC, O_WRONLY, O_CREAT, O_EXCL
const EPERM = 1
const EEXIST = 17

#linkid __errno_location
fn errno_at():ptr<i32>

string not_trashed = ''

// The system's words for why the last `trash` gave false.
pub fn why():string { return not_trashed }

fn failed():bool {
    var said = libc.strerror(*errno_at()) as anyptr
    str.assign(&not_trashed, str.at(said, libc.strlen(said as libc.cstr) as int))
    return false
}

fn folder_of(string path):string {
    var i = path.len() - 1
    for i > 0 && path[i] != 47 {
        i -= 1
    }
    if i <= 0 { return '/' }
    return str.sub(path, 0, i)
}

fn home_trash():string { return str.cat(env_or('XDG_DATA_HOME', str.cat(home(), '/.local/share')), '/Trash') }

fn volume_of(string path):int {
    var s = unfollowed(path)
    return s.number(0)
}

fn unfollowed(string path):stat_t {
    var s = stat_t{}
    s.ok = c_lstat(path.to_cstr(), &s.at[0] as anyptr) == 0
    return s
}

// Whether a trash is this user's, or is still to be made: another one may have put a link there, or a folder of their own.
fn is_mine(string bin):bool {
    var s = unfollowed(bin)
    return !s.ok || (s.is_folder() && *(&s.at[STAT_OWNER] as anyptr as ptr<u32>) == libc.getuid() as u32)
}

// This user's part of the trash that all users of the volume mounted on `top` share, if its owner made one, else a trash of their own; ''
// when neither can be trusted. The checks are the specification's, and as GLib does them.
fn trash_on(string top):string {
    var own = str.of(libc.getuid() as int)
    var shared = str.cat(top, '/.Trash')
    var s = unfollowed(shared)
    // It has to be a folder, not a link to one, whose files only their owners remove.
    if s.is_folder() && (s.mode() & 0x200) != 0 && is_mine(str.cat3(shared, '/', own)) { return str.cat3(shared, '/', own) }
    var bin = str.cat3(top, '/.Trash-', own)
    if is_mine(bin) { return bin }
    return ''
}

pub fn trash(string path):bool {
    var bin = home_trash()
    var top = ''
    var volume = volume_of(path)
    // Files stay on their volume: moving them to another would be copying.
    if volume != volume_of(home()) {
        top = folder_of(path)
        for top.len() > 1 && volume_of(folder_of(top)) == volume {
            top = folder_of(top)
        }
        if top.len() == 1 { bin = trash_on('') } else { bin = trash_on(top) }
        if bin.len() == 0 {
            *errno_at() = EPERM
            return failed()
        }
    }
    make_folder(str.cat(bin, '/files'))
    make_folder(str.cat(bin, '/info'))
    var name = name_of(path)
    var dot = str.find(name, '.', 1)
    if dot < 0 { dot = name.len() }
    var kept = name
    var note = ''
    i32 fd = -1
    var n = 1
    // The note is made first: who makes it has the name.
    for true {
        note = str.cat(bin, str.cat3('/info/', kept, '.trashinfo'))
        fd = libc.open(note.to_cstr(), O_WRITE_NEW as i32, 0x180)
        if fd >= 0 { break }
        if *errno_at() != EEXIST { return failed() }
        n += 1
        kept = str.cat3(str.sub(name, 0, dot), str.cat('.', str.of(n)), str.sub(name, dot, name.len()))
    }
    var t = day_of(now_seconds())
    var o = str.buf()
    o.add('[Trash Info]\nPath=')
    var uri = uri_of(path)
    if top.len() > 1 { uri = uri_of(str.sub(path, top.len() + 1, path.len())) }
    o.add(str.sub(uri, 7, uri.len()))
    o.add('\nDeletionDate=')
    o.num(t.tm_year as int + 1900)
    o.byte(45)
    o.pad2(t.tm_mon as int + 1)
    o.byte(45)
    o.pad2(t.tm_mday as int)
    o.byte(84)
    o.pad2(t.tm_hour as int)
    o.byte(58)
    o.pad2(t.tm_min as int)
    o.byte(58)
    o.pad2(t.tm_sec as int)
    o.byte(10)
    var written = libc.write(fd, o.ref(), o.len() as u64) as int == o.len()
    o.b.deinit()
    if !written || libc.rename(path.to_cstr(), str.cat3(bin, '/files/', kept).to_cstr()) != 0 {
        failed()
        libc.close(fd)
        libc.unlink(note.to_cstr())
        return false
    }
    libc.close(fd)
    return true
}

// The user's trashes that have something: the home folder's and those of the other volumes.
fn full_trashes():vec<string> {
    var out = vec<string>.alloc(&ac.heap, '', 0)
    if holds_some(home_trash()) { out.push(home_trash()) }
    var mounts = bytes_of('/proc/self/mounts')
    var lines = str.split(str.at(mounts.ref(), mounts.len()), 10)
    var i = 0
    for i < lines.len() {
        var parts = str.split(lines[i], 32)
        i += 1
        if parts.len() > 1 && str.starts(parts[0], '/dev/') {
            var top = unescaped_mount(parts[1])
            if top == '/' { top = '' }
            var bin = trash_on(top)
            var known = false
            var k = 0
            for k < out.len() {
                known = known || out[k] == bin
                k += 1
            }
            if !known && bin.len() > 0 && holds_some(bin) { out.push(bin) }
        }
        parts.deinit()
    }
    lines.deinit()
    mounts.b.deinit()
    return out
}

// The kernel writes a space in a path as \040.
fn unescaped_mount(string s):string {
    var o = str.buf()
    var i = 0
    for i < s.len() {
        var c = s[i] as int
        i += 1
        if c == 92 && i + 2 < s.len() {
            c = (s[i] as int - 48) * 64 + (s[i + 1] as int - 48) * 8 + s[i + 2] as int - 48
            i += 3
        }
        o.byte(c)
    }
    return o.done()
}

fn holds_some(string bin):bool {
    var d = dirent.opendir(str.cat(bin, '/files').to_cstr() as anyptr)
    if d as anyptr == null { return false }
    var n = 0
    // Two are the folder itself and the one it is in.
    for n < 3 && dirent.readdir(d) as anyptr != null {
        n += 1
    }
    dirent.closedir(d)
    return n > 2
}

// Deletes what is in these trashes, the notes after the files; `ended` is told when it is done.
fn empty_trashes(vec<string> bins, fn(string, int):void ended):bool {
    var words = vec<string>.alloc(&ac.heap, '', 0)
    words.push('rm')
    words.push('-rf')
    words.push('--')
    var i = 0
    for i < bins.len() {
        words.push(str.cat(bins[i], '/files'))
        words.push(str.cat(bins[i], '/info'))
        words.push(str.cat(bins[i], '/directorysizes'))
        i += 1
    }
    var ok = run(words, '', '', ended)
    words.deinit()
    return ok
}
