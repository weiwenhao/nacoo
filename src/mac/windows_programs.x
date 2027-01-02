#!target windows
mod mac

// windows_programs.x: the apps that run, as far as they have windows: which is in front, bringing one there, and ending it
import allocator as ac
import libc
import nacoo.src.str

#linkid EnumWindows
fn each_window(anyptr take, i64 with):i32

#linkid IsWindowVisible
fn is_visible(anyptr window):i32

#linkid IsIconic
fn is_small(anyptr window):i32

#linkid GetWindow
fn window_beside(anyptr window, u32 which):anyptr

#linkid FindWindowExW
fn window_in(anyptr window, anyptr after, anyptr class, anyptr title):anyptr

#linkid GetWindowTextLengthW
fn title_length(anyptr window):i32

#linkid SHGetPropertyStoreForWindow
fn window_store(anyptr window, anyptr face, anyptr out):i32

#linkid GetApplicationUserModelId
fn package_of(anyptr process, ptr<u32> n, anyptr out):i32

#linkid QueryFullProcessImageNameW
fn program_of(anyptr process, u32 how, anyptr out, ptr<u32> n):i32

#linkid SetWinEventHook
fn watch_windows(u32 first, u32 last, anyptr module, anyptr told, u32 process, u32 thread, u32 how):anyptr

#linkid UnhookWinEvent
fn unwatch_windows(anyptr hook):i32

// The app that starts again when its last window is gone, '' for none.
string returning = ''

// What a window or a process is of: the app's id, when it says one, and its program.
type owner_t = struct {
    string id
    string program
}

fn owner_of_process(u32 id):owner_t {
    var o = owner_t{}
    // PROCESS_QUERY_LIMITED_INFORMATION
    var process = open_process(0x1000, 0, id)
    if process == null { return o }
    [u16; 1024] s = []
    u32 n = 1024
    if package_of(process, &n, &s as anyptr) == 0 { o.id = str.narrow(&s as anyptr, -1) }
    n = 1024
    if program_of(process, 0, &s as anyptr, &n) != 0 { o.program = str.narrow(&s as anyptr, n as int) }
    close_handle(process)
    return o
}

fn owner_of(anyptr window):owner_t {
    u32 process = 0
    process_of_window(window, &process)
    var o = owner_of_process(process)
    // What the window says itself goes first: a page of a browser may be an app of its own. IPropertyStore, PKEY_AppUserModel_ID
    var f = guid('886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99')
    anyptr store = null
    if window_store(window, &f as anyptr, &store as anyptr) != 0 { return o }
    var key = key_t{of: guid('9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3'), id: 5}
    // PROPVARIANT: VT_LPWSTR, and where it is.
    [i64; 3] value = []
    com(store, 5, &key as anyptr as i64, &value as anyptr as i64, 0, 0, 0)
    if (value[0] & 0xFFFF) == 31 { o.id = given(value[1] as anyptr) }
    release(store)
    return o
}

// Which of the apps it is, -1 for none.
fn app_of(owner_t o):int {
    if o.id.len() > 0 { for i in 0..apps_found.len() { if apps_found[i].id == o.id { return i } } }
    if o.program.len() == 0 { return -1 }
    var program = str.lower(o.program)
    for i in 0..apps_found.len() { if apps_found[i].target.len() == program.len() && str.lower(apps_found[i].target) == program { return i } }
    return -1
}

// --- the windows ------------------------------------------------------------------------------------------------------------------

vec<anyptr> seen_windows = []

// As the system's own list for Alt+Tab has them: seen, of no other window, and with a name.
fn is_apps(anyptr window):bool {
    if is_visible(window) == 0 || title_length(window) == 0 { return false }
    var how = window_long(window, -20)
    // WS_EX_TOOLWINDOW; GW_OWNER, WS_EX_APPWINDOW
    if (how & 0x80) != 0 || (window_beside(window, 4) != null && (how & 0x40000) == 0) { return false }
    // DWMWA_CLOAKED: on another desktop, or an app of the store that rests.
    u32 cloaked = 0
    call(late('dwmapi.dll', 'DwmGetWindowAttribute'), window as i64, 14, &cloaked as anyptr as i64, 4, 0, 0)
    return cloaked == 0
}

fn window_seen(anyptr window, i64 with):i32 {
    if is_apps(window) { seen_windows.push(window) }
    return 1
}

// The front one first.
fn windows():vec<anyptr> {
    if seen_windows.cap() == 0 { seen_windows = vec<anyptr>.alloc(&ac.heap, null, 0) }
    str.clear<anyptr>(&seen_windows)
    each_window(libc.to_cfn(window_seen as anyptr), 0)
    return seen_windows
}

// The first window of an app, null for none.
fn window_of(int app):anyptr {
    for w in windows() { if app_of(owner_of(w)) == app { return w } }
    return null
}

fn come_forward(anyptr window) {
    // SW_RESTORE
    if is_small(window) != 0 { show_window(window, 9) }
    to_front(window)
}

// The app that a paste goes to, which is the one in front while the launcher is not.
pub fn target():string {
    if !launcher_shown { before = front_window() }
    if before == null { return '' }
    var o = owner_of(before)
    var i = app_of(o)
    if i >= 0 { return str.cat3(apps_found[i].name, '\t', apps_found[i].path) }
    var file = name_of(o.program)
    return str.cat3(str.sub(file, 0, file.len() - 4), '\t', o.program)
}

pub fn running():string {
    var o = str.buf()
    for w in windows() {
        var a = app_of(owner_of(w))
        if a < 0 { continue }
        if o.len() > 0 { o.byte(10) }
        o.add(apps_found[a].path)
    }
    return o.done()
}

anyptr watching = null
bool looking = false

// Only while the launcher is there.
fn running_watch(bool on) {
    if !on {
        if watching != null && returning.len() == 0 {
            unwatch_windows(watching)
            watching = null
        }
        return
    }
    post(RUNNING, 0, '')
    // EVENT_OBJECT_DESTROY to EVENT_OBJECT_HIDE, WINEVENT_SKIPOWNPROCESS
    if watching == null { watching = watch_windows(0x8001, 0x8003, null, libc.to_cfn(windows_changed as anyptr), 0, 0, 2) }
}

// Of all things that come and go only windows matter, and of many at once the last.
fn windows_changed(anyptr hook, u32 what, anyptr window, i32 object, i32 child, u32 thread, u32 when) {
    if object != 0 || child != 0 || looking { return }
    looking = true
    after(150, running_changed)
}

fn running_changed() {
    looking = false
    if returning.len() > 0 {
        var i = app_at(returning)
        if i < 0 || window_of(i) == null {
            str.assign(&returning, '')
            if i >= 0 { start(apps_found[i].path) }
        }
    }
    if launcher_shown { post(RUNNING, 0, '') } else { running_watch(false) }
}

// Brings an app to the front, or puts it away when it is there.
pub fn toggle(string path) {
    var i = app_at(path)
    var front = front_window()
    // SW_MINIMIZE
    if i >= 0 && front != null && app_of(owner_of(front)) == i { show_window(front, 6) } else { open(path) }
}

// As a click on the window's own button: the app may still ask. By `force` its process ends, but for the one that is the desktop too.
pub fn quit(string path, bool force) {
    var i = app_at(path)
    for w in windows() {
        var o = owner_of(w)
        if i < 0 || app_of(o) != i { continue }
        // WM_CLOSE
        if !force || str.lower(name_of(o.program)) == 'explorer.exe' { post_message(w, 0x10, 0, 0) } else {
            // The frame of an app of the store belongs to the system, what is in it to the app.
            var inner = window_in(w, null, str.wide('Windows.UI.Core.CoreWindow'), null)
            u32 id = 0
            process_of_window(inner != null ? inner : w, &id)
            // PROCESS_TERMINATE
            var process = open_process(1, 0, id)
            if process != null {
                end_process(process, 1)
                close_handle(process)
            }
        }
    }
}

pub fn restart(string path) {
    str.assign(&returning, path)
    running_watch(true)
    quit(path, false)
    after(10000, stays)
}

// It asked, and the user kept it.
fn stays() {
    str.assign(&returning, '')
    if !launcher_shown { running_watch(false) }
}

// The programs with windows, without this one and the folders, which are part of the desktop.
fn others(ptr<vec<string>> out, bool close) {
    var own = str.lower(own_path())
    for w in windows() {
        var o = owner_of(w)
        var it = str.lower(o.program)
        if it == own || name_of(it) == 'explorer.exe' { continue }
        if close { post_message(w, 0x10, 0, 0) }
        if o.id.len() > 0 { it = o.id }
        var k = 0
        for k < out.len() && (*out)[k] != it { k += 1 }
        if k == out.len() { out.push(it) }
    }
}

// How many apps "quit-all-apps" would end.
pub fn quits():int {
    var all = vec<string>.alloc(&ac.heap, '', 0)
    others(&all, false)
    var n = all.len()
    all.deinit()
    return n
}

fn quit_all() {
    var all = vec<string>.alloc(&ac.heap, '', 0)
    others(&all, true)
    all.deinit()
}
