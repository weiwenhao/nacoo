#!target windows
mod mac

// windows.x: what the rest of the layer stands on: functions that are looked up, COM, a window nobody sees for what the system tells, work
// on other threads, and the registry
import allocator as ac
import cpui.src.core
import libc
import nacoo.src.str

// What lists of the settings have before they are changed: the folders apps are looked for in besides the system's, the apps whose copies
// are not recorded, and the names and folders that file search leaves.
pub const SCOPES = ''
pub const EXCEPT = 'keepassxc.exe\x1fkeepass.exe\x1fbitwarden.exe\x1f1password.exe\x1fdashlane.exe\x1fenpass.exe'
pub const IGNORED = 'node_modules\x1f.git\x1f.build\x1fbuild\x1fdist\x1ftarget\x1f.next\x1f.venv\x1f__pycache__\x1f$RECYCLE.BIN\x1fSystem Volume Information\x1f~/AppData\x1f~/.cache\x1f~/.cargo/registry\x1f~/.rustup\x1f~/.gradle\x1f~/.nuget\x1f**/.claude/worktrees\x1f**/.codex/worktrees\x1f**/.cursor/worktrees\x1f**/.gemini/worktrees\x1f**/.windsurf/worktrees\x1f**/.local/share/opencode/worktree\x1f**/conductor/workspaces'

// --- functions that are looked up -------------------------------------------------------------------------------------------

#linkid LoadLibraryA
fn load_library(libc.cstr name):anyptr

#linkid GetProcAddress
fn function_of(anyptr library, libc.cstr name):anyptr

// A function as nax calls one: where it is, and what it has with it, which is nothing.
type far_t = struct {
    anyptr at
    anyptr with
}

type far_call_t = fn(i64, i64, i64, i64, i64, i64):i64

// Of a library that is not linked. The system has them all since Windows 10.
fn late(string library, string name):anyptr { return function_of(load_library(library.to_cstr()), name.to_cstr()) }

// Calls one whose arguments are whole numbers and pointers: what it does not take it does not see.
fn call(anyptr function, i64 a, i64 b, i64 c, i64 d, i64 e, i64 f):i64 {
    var far = far_t{at: function}
    var it = (&far as anyptr) as far_call_t
    return it(a, b, c, d, e, f)
}

// --- COM ----------------------------------------------------------------------------------------------------------------------

type guid_t = struct {
    u64 a
    u64 b
}

// 43826D1E-E718-42EE-BC55-A1E261C37BFE. The first three numbers have their low byte first.
fn guid(string s):guid_t {
    var out = guid_t{}
    var to = &out as anyptr as int
    var n = 0
    var i = 0
    for i < s.len() {
        if s[i] == 45 {
            i += 1
            continue
        }
        var at = n
        if n < 4 { at = 3 - n } else if n < 8 { at = n ^ 1 }
        *((to + at) as anyptr as ptr<u8>) = (hex(s[i] as int) << 4 | hex(s[i + 1] as int)) as u8
        n += 1
        i += 2
    }
    return out
}

// Calls the method at `slot` of an object, and gives how it went: below 0 it did not.
fn com(anyptr object, int slot, i64 a, i64 b, i64 c, i64 d, i64 e):i32 {
    var table = *(object as ptr<anyptr>)
    return call(*((table as int + slot * 8) as anyptr as ptr<anyptr>), object as i64, a, b, c, d, e) as i32
}

fn release(anyptr object) { if object != null { com(object, 2, 0, 0, 0, 0, 0) } }

// The same object by another of its faces, null when it has not that one.
fn face(anyptr object, guid_t of):anyptr {
    anyptr out = null
    if object != null { com(object, 0, &of as anyptr as i64, &out as anyptr as i64, 0, 0, 0) }
    return out
}

#linkid CoCreateInstance
fn co_create(anyptr class, anyptr outer, u32 where, anyptr face, anyptr out):i32

#linkid CoInitializeEx
fn co_start(anyptr nothing, u32 how):i32

#linkid CoUninitialize
fn co_end():void

#linkid CoTaskMemFree
fn co_free(anyptr p):void

#linkid OleInitialize
fn ole_start(anyptr nothing):i32

// An object of a class, null when there is none. CLSCTX_ALL
fn made_of(string class, string of):anyptr {
    var c = guid(class)
    var f = guid(of)
    anyptr out = null
    co_create(&c as anyptr, null, 23, &f as anyptr, &out as anyptr)
    return out
}

// A text that COM gave, which goes back to it.
fn given(anyptr p):string {
    if p == null { return '' }
    var s = str.narrow(p, -1)
    co_free(p)
    return s
}

// --- the window for what the system tells -----------------------------------------------------------------------------------------

type class_t = struct {
    u32 size
    u32 style
    anyptr proc
    i32 more
    i32 more_each
    anyptr program
    anyptr icon
    anyptr cursor
    anyptr back
    anyptr menu
    anyptr name
    anyptr small
}

#linkid RegisterClassExW
fn register_class(anyptr class):u16

#linkid CreateWindowExW
fn create_window(u32 more, anyptr class, anyptr title, u32 style, i32 x, i32 y, i32 w, i32 h, anyptr parent, anyptr menu, anyptr program, anyptr with):anyptr

#linkid DefWindowProcW
fn usual_answer(anyptr window, u32 what, u64 w, i64 l):i64

#linkid GetModuleHandleW
fn module_handle(anyptr name):anyptr

#linkid PostMessageW
fn post_message(anyptr window, u32 what, u64 w, i64 l):i32

#linkid SetTimer
fn set_timer(anyptr window, u64 id, u32 ms, anyptr proc):u64

#linkid KillTimer
fn kill_timer(anyptr window, u64 id):i32

#linkid GetLastError
fn last_error():u32

// Broadcasts come to it, which a window for messages only does not get: a theme, a display, the taskbar.
anyptr ear = null

const WORKED = 0x8001
const TRAYED = 0x8002
const PICTURED = 0x8003

fn ear_open(string class, string title) {
    var c = class_t{proc: libc.to_cfn(ear_hears as anyptr), program: module_handle(null), name: str.wide(class)}
    c.size = @sizeof(class_t) as u32
    register_class(&c as anyptr)
    // WS_EX_TOOLWINDOW, WS_POPUP
    ear = create_window(0x80, c.name, str.wide(title), 0x80000000, 0, 0, 0, 0, null, null, c.program, null)
}

fn ear_hears(anyptr window, u32 what, u64 w, i64 l):i64 {
    if what == 0x0312 { post(HOTKEY, w as int, '') } else if what == 0x031D { clip_look() } else if what == 0x0113 { timer_due(w) } else if what == WORKED { work_done(l as anyptr) } else if what == TRAYED { tray_told(l as int & 0xFFFF) } else if what == PICTURED { beat_told() } else if what == 0x004A {
        // WM_COPYDATA: a number, how many bytes, and where they are.
        var n = *((l + 8) as anyptr as ptr<u32>) as int
        if n > 0 { heard(w as anyptr, str.at(*((l + 16) as anyptr as ptr<anyptr>), n)) }
        return 1
    } else if what == 0x001A {
        // WM_SETTINGCHANGE
        var name = ''
        if l != 0 { name = str.narrow(l as anyptr, -1) }
        if name == 'ImmersiveColorSet' { look_changed() } else if name == 'intl' { region_changed() }
    } else if what == 0x0320 { look_changed() } else if tray_created != 0 && what == tray_created { tray_show() }
    return usual_answer(window, what, w, l)
}

// The system's messages come with those of the windows, in `pump`.
fn look_at_sources() {}

type timer_t = struct {
    u64 id
    fn():void due
}

fn nobody() {}

vec<timer_t> timers = []
u64 timer_last = 0

// Calls `due` once, in `ms`.
fn after(int ms, fn():void due) {
    if timers.cap() == 0 { timers = vec<timer_t>.alloc(&ac.heap, timer_t{due: nobody}, 0) }
    timer_last += 1
    timers.push(timer_t{id: timer_last, due: due})
    set_timer(ear, timer_last, ms as u32, null)
}

fn timer_due(u64 id) {
    kill_timer(ear, id)
    var i = 0
    for i < timers.len() {
        if timers[i].id == id {
            var due = timers[i].due
            str.remove<timer_t>(&timers, i)
            due()
            return
        }
        i += 1
    }
}

// --- work on a thread of its own ---------------------------------------------------------------------------------------------------

#linkid CreateThread
fn create_thread(anyptr how, u64 stack, anyptr start, anyptr with, u32 flags, anyptr id):anyptr

#linkid CloseHandle
fn close_handle(anyptr h):i32

type work_t = struct {
    anyptr what
    fn(anyptr):void job
    fn(anyptr):void done
}

// `job` gets `what` on a thread, where nothing of `str` may be used, then `done` gets it here.
fn work(anyptr what, fn(anyptr):void job, fn(anyptr):void done) {
    var w = ac.new(work_t{what: what, job: job, done: done})
    close_handle(create_thread(null, 0, libc.to_cfn(working as anyptr), w as anyptr, 0, null))
}

fn working(anyptr p):u32 {
    var w = p as ptr<work_t>
    // What the shell makes of files wants COINIT_APARTMENTTHREADED.
    co_start(null, 2)
    var job = w.job
    job(w.what)
    co_end()
    // The first work is asked for before there is one to tell.
    for ear == null { sleep(1) }
    post_message(ear, WORKED, 0, p as i64)
    return 0
}

fn work_done(anyptr p) {
    var w = p as ptr<work_t>
    var done = w.done
    done(w.what)
    ac.free(w)
}

// --- the registry, of the user ---------------------------------------------------------------------------------------------------

#linkid RegGetValueW
fn reg_get(anyptr root, anyptr path, anyptr name, u32 kinds, anyptr kind, anyptr out, ptr<u32> n):i32

#linkid RegSetKeyValueW
fn reg_set(anyptr root, anyptr path, anyptr name, u32 kind, anyptr value, u32 n):i32

#linkid RegDeleteKeyValueW
fn reg_delete(anyptr root, anyptr path, anyptr name):i32

// HKEY_CURRENT_USER
const USER = 0x80000001

// -1 when there is none.
fn user_number(string path, string name):int {
    u32 v = 0
    u32 n = 4
    if reg_get(USER as anyptr, str.wide(path), str.wide(name), 0x10, null, &v as anyptr, &n) != 0 { return -1 }
    return v as int
}

fn set_user_number(string path, string name, int value) {
    var v = value as u32
    reg_set(USER as anyptr, str.wide(path), str.wide(name), 4, &v as anyptr, 4)
}

fn user_text(string path, string name):string {
    [u16; 2048] s = []
    u32 n = 4096
    if reg_get(USER as anyptr, str.wide(path), str.wide(name), 2, null, &s[0] as anyptr, &n) != 0 { return '' }
    return str.narrow(&s[0] as anyptr, -1)
}

fn set_user_text(string path, string name, string value) {
    var w = str.wide(value)
    var n = 0
    for *((w as int + n) as anyptr as ptr<u16>) != 0 {
        n += 2
    }
    reg_set(USER as anyptr, str.wide(path), str.wide(name), 1, w, (n + 2) as u32)
}

// --- this program -------------------------------------------------------------------------------------------------------------------

#linkid GetCommandLineW
fn command_line():anyptr

#linkid CommandLineToArgvW
fn words_of_line(anyptr line, ptr<i32> n):anyptr

#linkid GetEnvironmentVariableW
fn get_environment(anyptr name, anyptr out, u32 most):u32

#linkid GetFileAttributesW
fn attributes_of(anyptr path):u32

#linkid GetModuleFileNameW
fn module_path(anyptr module, anyptr out, u32 most):u32

vec<string> arguments = []

pub fn argument(int i):string {
    if arguments.cap() == 0 {
        arguments = vec<string>.alloc(&ac.heap, '', 0)
        i32 n = 0
        var all = words_of_line(command_line(), &n) as int
        for k in 0..(n as int) { arguments.push(str.keep(str.narrow(*((all + k * 8) as anyptr as ptr<anyptr>), -1))) }
    }
    if i >= arguments.len() { return '' }
    return arguments[i]
}

fn env(string name):string {
    [u16; 4096] s = []
    var n = get_environment(str.wide(name), &s[0] as anyptr, 4096) as int
    if n == 0 || n >= 4096 { return '' }
    return str.narrow(&s[0] as anyptr, n)
}

fn home():string { return env('USERPROFILE') }

// INVALID_FILE_ATTRIBUTES
const NOTHING_THERE = 0xFFFFFFFF

fn exists(string path):bool { return attributes_of(str.wide(path)) != NOTHING_THERE }

// Where this program is on the disk.
fn own_path():string {
    [u16; 4096] s = []
    var n = module_path(null, &s[0] as anyptr, 4096) as int
    return str.narrow(&s[0] as anyptr, n)
}
