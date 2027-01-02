#!target windows
mod mac

// windows_walk.x: what the list of all files asks of Windows. A folder's whole content comes with sizes and dates at once; asking a folder
// when it changed takes some 20 µs
import libc
import nacoo.src.str

#linkid _stricmp
fn compare_loosely(anyptr a, anyptr b):i32

#linkid _strnicmp
fn compare_some(anyptr a, anyptr b, u64 n):i32

#linkid FindFirstFileExW
fn find_first(anyptr pattern, i32 what, anyptr out, i32 which, anyptr nothing, u32 how):anyptr

#linkid FindNextFileW
fn find_next(anyptr search, anyptr out):i32

#linkid FindClose
fn find_close(anyptr search):i32

#linkid GetCurrentProcess
fn this_process():anyptr

#linkid SetPriorityClass
fn set_priority(anyptr process, u32 to):i32

#linkid TerminateProcess
fn end_process(anyptr process, u32 with):i32

#linkid GetExitCodeProcess
fn ended_with(anyptr process, ptr<u32> out):i32

#linkid GetSystemTimeAsFileTime
fn system_time(anyptr out):void

#linkid GetTickCount64
fn ticks():u64

fn milliseconds():int { return ticks() as int }

fn seconds():f64 {
    i64 t = 0
    system_time(&t as anyptr)
    return t as f64 / 10000000.0 - 11644473600.0
}

const SELF = ''
// What makes a name a pattern.
const WILD = '*?['

fn at_home(string s):string {
    var path = backward(s)
    if path == '~' || str.starts(path, '~\\') { return str.cat(home(), str.sub(path, 1, path.len())) }
    return path
}

fn small(int c):int { return c >= 65 && c <= 90 ? c + 32 : c }

// As fnmatch with FNM_CASEFOLD, 0 when `s` is like the pattern: * stands for any of it, ? for a character, [a-z] for one of these.
fn matches(anyptr pattern, anyptr s, i32 how):i32 {
    var p = pattern as int
    var at = s as int
    // After the last *, and how far that has come.
    var star = 0
    var from = 0
    for byte_at(at) != 0 {
        var c = byte_at(p)
        if c == 42 {
            p += 1
            star = p
            from = at
            continue
        }
        var fits = c == 63 || small(c) == small(byte_at(at))
        var end = p + 1
        if c == 91 {
            fits = false
            for byte_at(end) != 0 && (byte_at(end) != 93 || end == p + 1) {
                var low = small(byte_at(end))
                if byte_at(end + 1) == 45 && byte_at(end + 2) != 93 { end += 2 }
                if small(byte_at(at)) >= low && small(byte_at(at)) <= small(byte_at(end)) { fits = true }
                end += 1
            }
            end += 1
        }
        if fits {
            p = end
            at += 1
            // The rest of the character.
            for c == 63 && (byte_at(at) & 0xC0) == 0x80 { at += 1 }
            continue
        }
        if star == 0 { return 1 }
        from += 1
        at = from
        p = star
    }
    for byte_at(p) == 42 { p += 1 }
    return byte_at(p) == 0 ? 0 : 1
}

const SYSTEM = 'Windows|Windows.old|Program Files|Program Files (x86)|Program Files (Arm)|ProgramData|PerfLogs|Recovery|$Recycle.Bin|$WinREAgent|MSOCache|inetpub|'

// Whether a path is the system's, by the folder below the disk it is in.
fn of_system(int path, int n):bool {
    var end = 3
    for end < n && byte_at(path + end) != 92 {
        end += 1
    }
    var from = 0
    for i in 0..SYSTEM.len() {
        if SYSTEM[i] != 124 { continue }
        if i - from == end - 3 && compare_some((path + 3) as anyptr, (SYSTEM.ref() as int + from) as anyptr, (i - from) as u64) == 0 { return true }
        from = i + 1
    }
    return false
}

// Whether it is in the folder that the user's programs have for themselves.
fn of_programs(int path, int n):bool { return n >= 8 && compare_some(path as anyptr, '\\AppData'.ref(), 8) == 0 && (n == 8 || byte_at(path + 8) == 92) }

// What is in the folder at `path`, one level; `room` is for BUFFER bytes.
fn listing_t.read(*self, ptr<rules_t> p, anyptr path, anyptr room) {
    str.clear<u8>(&self.text)
    str.clear<item_t>(&self.items)
    var n = c_length(path)
    if n > 4000 { return }
    join_into(room, path, n, '*'.ref(), 1)
    [u16; 4400] pattern = []
    long_path(room, &pattern)
    // WIN32_FIND_DATAW
    [u32; 150] found = []
    // FindExInfoBasic, FindExSearchNameMatch, FIND_FIRST_EX_LARGE_FETCH
    var search = find_first(&pattern as anyptr, 1, &found as anyptr, 0, null, 2)
    if search as int == NO_FILE { return }
    self.take(p, path, n, &found as anyptr as int)
    for find_next(search, &found as anyptr) != 0 {
        self.take(p, path, n, &found as anyptr as int)
    }
    find_close(search)
}

fn listing_t.take(*self, ptr<rules_t> p, anyptr folder, int folder_n, int found) {
    var attributes = *(found as anyptr as ptr<u32>)
    // FILE_ATTRIBUTE_HIDDEN
    if (attributes & 2) != 0 && !p.hidden { return }
    [u8; 800] text = []
    var name = &text as anyptr
    var n = str.from_wide(65001, 0, (found + 44) as anyptr, -1, name, 800, null, null) as int - 1
    if n <= 0 || (byte_at(name as int) == 46 && (n == 1 || (n == 2 && byte_at(name as int + 1) == 46))) { return }
    if p.leave(folder, folder_n, name, n) { return }
    var is_folder = (attributes & 16) != 0
    // A link to a folder is none, which the name of its kind tells (IsReparseTagNameSurrogate); what a cloud keeps is one.
    if (attributes & 0x400) != 0 && (*((found + 36) as anyptr as ptr<u32>) & 0x20000000) != 0 { is_folder = false }
    var when = unix_time(*((found + 20) as anyptr as ptr<u32>), *((found + 24) as anyptr as ptr<u32>))
    self.items.push(item_t{at: self.text.len(), n: n, hash: hash_name(name, n), mtime: when as u32, folder: is_folder})
    for i in 0..(n + 1) { self.text.push(text[i]) }
}

// When what is at a path changed, without following a link; -1 when nothing is there.
fn changed_at(anyptr path):int {
    [u16; 4400] name = []
    long_path(path, &name)
    var k = known_t{}
    if known_of(&name as anyptr, 0, &k as anyptr) == 0 { return -1 }
    return unix_time(k.changed, k.changed_high)
}

// The same of a folder that is there, else -1.
fn open_folder(string path):int {
    if (attributes_of(str.wide(path)) & 16) == 0 { return -1 }
    return changed_at(path.ref())
}

// BELOW_NORMAL_PRIORITY_CLASS: others come first.
fn step_back() { set_priority(this_process(), 0x4000) }

// --- the process that does it --------------------------------------------------------------------------------------------------

anyptr walk_process = null

// A word of a command line as CommandLineToArgvW reads it: a backslash is one unless a quote follows.
fn put_word(ptr<str.buf_t> o, string word) {
    o.byte(34)
    var slashes = 0
    for i in 0..word.len() {
        var c = word[i] as int
        if c == 92 { slashes += 1 } else {
            if c == 34 { for k in 0..(slashes + 1) { o.byte(92) } }
            slashes = 0
        }
        o.byte(c)
    }
    for k in 0..slashes { o.byte(92) }
    o.byte(34)
}

fn start_walk(vec<string> words, string what):bool {
    var o = str.buf()
    put_word(&o, own_path())
    for i in 1..words.len() {
        o.byte(32)
        put_word(&o, words[i])
    }
    walk_process = start_process(o.done())
    if walk_process == null { return false }
    work(walk_process, wait_forever, walk_gone)
    return true
}

fn walk_gone(anyptr process) {
    u32 code = 0
    ended_with(process, &code)
    close_handle(process)
    if process != walk_process { return }
    walk_process = null
    walk_over(str.of(walk_at), code as int)
}

// Waits for it: the files it has open cannot be taken away before.
fn stop_walk() {
    end_process(walk_process, 1)
    wait_for_end(walk_process, 2000)
    walk_process = null
}
