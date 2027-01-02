#!target linux
mod mac

// linux_walk.x: what the list of all files asks of Linux. A watch in the kernel for each folder would take about a kilobyte; asking them when
// they changed takes some 20 ms for as many thousand
import libc
import nacoo.src.str

#linkid fnmatch
fn matches(anyptr pattern, anyptr s, i32 how):i32

#linkid strcasecmp
fn compare_loosely(anyptr a, anyptr b):i32

#linkid realpath
fn real_path(libc.cstr path, anyptr out):anyptr

#linkid fstatat
fn c_statat(i32 folder, anyptr name, anyptr out, i32 how):i32

#linkid setpriority
fn set_priority(i32 which, u32 who, i32 to):i32

#linkid kill
fn c_kill(i32 pid, i32 signal):i32

// The number of the call getdents64.
#target amd64
const GETDENTS = 217
#target arm64
const GETDENTS = 61

const SELF = '/proc/self/exe'
// What makes a name a pattern.
const WILD = '*?[\\'

fn at_home(string s):string {
    if s == '~' || str.starts(s, '~/') { return str.cat(home(), str.sub(s, 1, s.len())) }
    return s
}

// The path as the disk has it, '' when nothing is there.
pub fn real(string path):string {
    [u8; 4097] to = []
    if real_path(path.to_cstr(), &to[0] as anyptr) == null { return '' }
    return str.at(&to[0] as anyptr, libc.strlen(&to[0] as anyptr as libc.cstr) as int)
}

const SYSTEM = ' bin boot dev etc lib lib32 lib64 opt proc root run sbin snap srv sys tmp usr var '

// Whether a path is the system's, by the folder below the root it is in.
fn of_system(int path, int n):bool {
    var end = 1
    for end < n && byte_at(path + end) != 47 {
        end += 1
    }
    var i = 0
    for i + end < SYSTEM.len() {
        if SYSTEM[i] == 32 && SYSTEM[i + end] == 32 && libc.memcmp((path + 1) as anyptr, (SYSTEM.ref() as int + i + 1) as anyptr, (end - 1) as u64) == 0 { return true }
        i += 1
    }
    return false
}

// Folders below the user's that are only for programs are all hidden here.
fn of_programs(int path, int n):bool { return false }

// What is in the folder at `path`, one level; `room` is for BUFFER bytes.
fn listing_t.read(*self, ptr<rules_t> p, anyptr path, anyptr room) {
    str.clear<u8>(&self.text)
    str.clear<item_t>(&self.items)
    // O_DIRECTORY and O_NOFOLLOW have other numbers on arm64.
    var fd = libc.open(path as libc.cstr, (FOLDER_ONLY | FD_CLOEXEC) as i32, 0)
    if fd < 0 { return }
    var path_n = c_length(path)
    [u8; 144] s = []
    c_fstat(fd, &s[0] as anyptr)
    var disk = *(&s[0] as anyptr as ptr<u64>)
    for true {
        var got = syscall(GETDENTS, fd as i64, room as i64, BUFFER, 0, 0) as int
        if got <= 0 { break }
        // struct linux_dirent64: inode, offset, u16 how long it is, u8 what it is, the name.
        var at = room as int
        var end = at + got
        for at < end {
            var name = at + 19
            var kind = byte_at(at + 18)
            var here = at
            at += *((here + 16) as anyptr as ptr<u16>) as int
            if byte_at(name) == 46 && (byte_at(name + 1) == 0 || (byte_at(name + 1) == 46 && byte_at(name + 2) == 0)) { continue }
            var n = c_length(name as anyptr)
            // A line of its own is what a path has here; a name with a line end cannot be told.
            if libc.memchr(name as anyptr, 10, n as u64) != null || p.leave(path, path_n, name as anyptr, n) { continue }
            // AT_SYMLINK_NOFOLLOW
            if c_statat(fd, name as anyptr, &s[0] as anyptr, 0x100) != 0 { continue }
            var mode = *(&s[STAT_MODE] as anyptr as ptr<u32>) & 0xf000
            // Files, links and folders.
            if mode != 0x8000 && mode != 0xa000 && mode != 0x4000 { continue }
            // Another disk; but the subvolumes of Btrfs, whose first inode is 256, are the same one.
            if mode == 0x4000 && *(&s[0] as anyptr as ptr<u64>) != disk && *(&s[8] as anyptr as ptr<u64>) != 256 { continue }
            var when = *(&s[STAT_CHANGED] as anyptr as ptr<i64>)
            if when < 0 { when = 0 }
            self.items.push(item_t{at: self.text.len(), n: n, hash: hash_name(name as anyptr, n), mtime: when as u32, folder: mode == 0x4000})
            var i = 0
            for i <= n {
                self.text.push(byte_at(name + i) as u8)
                i += 1
            }
        }
    }
    libc.close(fd)
}

#target amd64
const FOLDER_ONLY = 0x30000
#target arm64
const FOLDER_ONLY = 0xC000

#linkid fstat
fn c_fstat(i32 fd, anyptr out):i32

// When what is at a path changed, without following a link; -1 when nothing is there.
fn changed_at(anyptr path):int {
    [u8; 144] s = []
    if c_statat(-100, path, &s[0] as anyptr, 0x100) != 0 { return -1 }
    var when = *(&s[STAT_CHANGED] as anyptr as ptr<i64>) as int
    return when < 0 ? 0 : when
}

// The same of a folder that can be read, else -1.
fn open_folder(string path):int {
    var s = stat_of(path)
    if !s.is_folder() || libc.access(path.to_cstr(), 4) != 0 { return -1 }
    return s.number(STAT_CHANGED)
}

fn kind_by_ending(string ending):int { return kind_of_mime(mime_of_name(str.cat('a', ending))) }

fn kind_of_mime(string m):int {
    if str.starts(m, 'image/') {
        if mime_is(m, 'text/plain', 0) { return 7 }
        return 2
    }
    if str.starts(m, 'audio/') { return 3 }
    if str.starts(m, 'video/') { return 4 }
    if mime_is(m, 'text/plain', 0) || m == 'application/pdf' || str.starts(m, 'application/vnd.oasis.opendocument') || str.starts(m, 'application/vnd.openxml') || str.starts(m, 'application/vnd.ms-') || m == 'application/msword' || m == 'application/rtf' || m == 'application/epub+zip' || m == 'application/postscript' { return 1 }
    // Many documents are packed the same way, but only of these is that the point.
    if str.has(' application/zip application/gzip application/x-tar application/x-7z-compressed application/vnd.rar application/x-rar application/x-xz application/x-bzip application/x-bzip2 application/zstd application/x-lzma application/x-cpio application/x-archive application/vnd.debian.binary-package application/x-rpm application/java-archive application/x-iso9660-image application/vnd.efi.iso ', str.cat3(' ', m, ' ')) || str.ends(m, '-compressed-tar') { return 5 }
    return 0
}

#linkid gettimeofday
fn time_of_day(anyptr out, anyptr zone):i32

fn seconds():f64 {
    [i64; 2] t = [0, 0]
    time_of_day(&t[0] as anyptr, null)
    return t[0] as f64 + t[1] as f64 / 1000000.0
}

// Others come first.
fn step_back() { set_priority(0, 0, 5) }

i32 walk_pid = 0

fn start_walk(vec<string> words, string what):bool {
    if !run(words, '', what, walk_over) { return false }
    walk_pid = children[children.len() - 1].pid
    return true
}

fn stop_walk() { c_kill(walk_pid, 15) }
