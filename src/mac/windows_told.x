#!target windows
mod mac

// windows_told.x: one nacoo for each data folder, what its processes tell each other, and how the system starts them: a launcher has a window
// nobody sees, named after the folder, and gets what it is told with WM_COPYDATA. The first letter tells what `next` makes of it: O for OPEN,
// T for TOLD
import allocator as ac
import cpui.src.core
import libc
import nacoo.src.str

#linkid setlocale
fn c_setlocale(i32 what, libc.cstr name):anyptr

#linkid CreateMutexW
fn create_mutex(anyptr how, i32 own, anyptr name):anyptr

#linkid FindWindowW
fn find_window(anyptr class, anyptr title):anyptr

#linkid GetWindowThreadProcessId
fn process_of_window(anyptr window, ptr<u32> process):u32

#linkid AllowSetForegroundWindow
fn let_come_forward(u32 process):i32

#linkid SendMessageTimeoutW
fn send_message(anyptr window, u32 what, u64 w, i64 l, u32 how, u32 ms, anyptr out):i64

#linkid Sleep
fn sleep(u32 ms):void

#linkid CreateProcessW
fn create_process(anyptr program, anyptr line, anyptr how, anyptr how_thread, i32 inherit, u32 flags, anyptr env, anyptr folder, anyptr start, anyptr out):i32

#linkid OpenProcess
fn open_process(u32 rights, i32 inherit, u32 id):anyptr

#linkid WaitForSingleObject
fn wait_for_end(anyptr h, u32 ms):u32

const LAUNCHER_EAR = 'NacooLauncher'
const SETTINGS_EAR = 'NacooSettings'
const GUIDE_EAR = 'NacooGuide'

// The data folder in the names that all of its processes know.
fn name_of_folder():string {
    var h = str.hash(str.lower(folder(0)))
    var o = str.buf()
    var i = 60
    for i >= 0 {
        o.byte('0123456789abcdef'[(h >> i as u64 & 15) as int] as int)
        i -= 4
    }
    return o.done()
}

fn ear_of(string class):anyptr { return find_window(str.wide(class), str.wide(name_of_folder())) }

fn say(anyptr window, string what) {
    if window == null { return }
    // COPYDATASTRUCT
    [i64; 3] data = [0, what.len() as i64, what.ref() as i64]
    // SMTO_ABORTIFHUNG
    send_message(window, 0x004A, ear as u64, &data[0] as anyptr as i64, 2, 2000, null)
}

// What the program was started for: a link, or nothing but to come.
fn wanted():string {
    var a = argument(1)
    if str.starts(a, 'nacoo:') { return str.cat('O', a) }
    return 'O'
}

// The first thing of all: true when this process has done what it was started for. A second nacoo tells the first what it was started with.
pub fn helper():bool {
    // LC_CTYPE: the C library takes names of files as UTF-8 from here on.
    c_setlocale(2, '.UTF8'.to_cstr())
    if argument(1) == '--walk' { libc.exit(walked() as i32) }
    // Before the first window.
    core.platform_native_warm_up()
    ole_start(null)
    if argument(1) == '--settings' || argument(1) == '--welcome' { return false }
    create_mutex(null, 0, str.wide(str.cat('Local\\nacoo-', name_of_folder())))
    // ERROR_ALREADY_EXISTS
    if last_error() != 183 { return false }
    // The first may only just have started.
    var i = 0
    for i < 40 && ear_of(LAUNCHER_EAR) == null {
        sleep(50)
        i += 1
    }
    var window = ear_of(LAUNCHER_EAR)
    u32 process = 0
    process_of_window(window, &process)
    let_come_forward(process)
    say(window, wanted())
    return true
}

pub fn warm() {}

fn tell_start(i32 role) {
    if role == 0 {
        ear_open(LAUNCHER_EAR, name_of_folder())
        link_kind()
        // At login it waits to be asked.
        if argument(1) != '--login' { heard(null, wanted()) }
        return
    }
    if role == 1 { ear_open(SETTINGS_EAR, name_of_folder()) } else { ear_open(GUIDE_EAR, name_of_folder()) }
    // It ends with the launcher, however that ends.
    u32 process = 0
    process_of_window(ear_of(LAUNCHER_EAR), &process)
    // SYNCHRONIZE
    var launcher_process = open_process(0x100000, 0, process)
    if launcher_process != null { work(launcher_process, wait_forever, launcher_ended) }
}

fn wait_forever(anyptr process) { wait_for_end(process, 0xFFFFFFFF) }
fn launcher_ended(anyptr process) { post(TOLD, 0, 'quit') }

// For the launcher to its settings and its guide, for these to the launcher.
pub fn tell(string what) {
    var s = str.cat('T', what)
    if other[SETTINGS] == null && other[GUIDE] == null && argument(1) != '--settings' && argument(1) != '--welcome' { return }
    if argument(1) == '--settings' || argument(1) == '--welcome' { say(ear_of(LAUNCHER_EAR), s) } else {
        say(ear_of(SETTINGS_EAR), s)
        say(ear_of(GUIDE_EAR), s)
    }
}

// 1 with OPEN: the link is from outside.
fn heard(anyptr from, string s) {
    var what = str.sub(s, 1, s.len())
    if s[0] == 79 { post(OPEN, 1, what) } else if what == HOLD { hold_keys(from) } else if what == LET { let_keys(null) } else { post(TOLD, 0, what) }
}

// --- the windows that are processes of their own --------------------------------------------------------------------------------

[anyptr; 2] other = [null, null]

// Starts a program with a command line; null when that did not go.
fn start_process(string line):anyptr {
    // STARTUPINFOW, and PROCESS_INFORMATION: the process and its thread.
    [u64; 13] start = [104]
    [anyptr; 3] out = [null, null, null]
    if create_process(null, str.wide(line), null, null, 0, 0, null, null, &start[0] as anyptr, &out[0] as anyptr) == 0 { return null }
    close_handle(out[1])
    return out[0]
}

// Starts the program again as `nacoo option page`.
pub fn again(int which, string option, string page) {
    if other[which] != null { close_handle(other[which]) }
    other[which] = start_process(str.cat3('"', own_path(), str.cat3('" ', option, str.cat(' ', page))))
}

// WAIT_TIMEOUT: it has not ended.
pub fn is_there(int which):bool { return other[which] != null && wait_for_end(other[which], 0) == 258 }

// --- what starts the program ------------------------------------------------------------------------------------------------------

const AT_LOGIN = 'Software\\Microsoft\\Windows\\CurrentVersion\\Run'
// What the task manager keeps of what it was told to leave out.
const AT_LOGIN_SAID = 'Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\StartupApproved\\Run'
const PROGRAM = 'Nacoo'

// Whether the system starts this program at login: 1 makes it, 0 takes it away, -1 only tells.
pub fn login_item(int on):bool {
    if on == 1 {
        set_user_text(AT_LOGIN, PROGRAM, str.cat3('"', own_path(), '" --login'))
        reg_delete(USER as anyptr, str.wide(AT_LOGIN_SAID), str.wide(PROGRAM))
    } else if on == 0 { reg_delete(USER as anyptr, str.wide(AT_LOGIN), str.wide(PROGRAM)) }
    if user_text(AT_LOGIN, PROGRAM).len() == 0 { return false }
    [u8; 16] said = []
    u32 n = 16
    // RRF_RT_REG_BINARY. An odd first byte: turned off in the task manager.
    if reg_get(USER as anyptr, str.wide(AT_LOGIN_SAID), str.wide(PROGRAM), 8, null, &said[0] as anyptr, &n) != 0 { return true }
    return (said[0] & 1) == 0
}

// Links that start with nacoo: come to this program.
fn link_kind() {
    var key = 'Software\\Classes\\nacoo'
    var line = str.cat3('"', own_path(), '" "%1"')
    if user_text(str.cat(key, '\\shell\\open\\command'), '') == line { return }
    set_user_text(key, '', 'URL:Nacoo')
    set_user_text(key, 'URL Protocol', '')
    set_user_text(str.cat(key, '\\shell\\open\\command'), '', line)
}
