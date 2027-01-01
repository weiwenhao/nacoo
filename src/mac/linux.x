#!target linux
mod mac

// linux.x: what the rest of the layer stands on: room for pixels, what the program waits for besides its windows, the events for `next`, and
// other programs it runs
import allocator as ac
import cpui.src.core
import libc
import nacoo.src.str

// What lists of the settings have before they are changed: the folders apps are looked for in besides the system's, the apps whose copies
// are not recorded, and the names and folders that file search leaves.
pub const SCOPES = ''
pub const EXCEPT = 'org.keepassxc.KeePassXC\x1fcom.bitwarden.desktop\x1fbitwarden\x1fcom.onepassword.OnePassword\x1f1password\x1forg.gnome.World.Secrets\x1forg.gnome.seahorse.Application'
pub const IGNORED = 'node_modules\x1f.git\x1f.build\x1fbuild\x1fdist\x1ftarget\x1f.next\x1f.venv\x1f__pycache__\x1f~/.cache\x1f~/.npm\x1f~/.cargo/registry\x1f~/.rustup\x1f~/.var/app\x1f~/.local/share/Trash\x1f~/.local/share/containers\x1f~/.local/share/flatpak\x1f~/.local/share/Steam\x1f**/.claude/worktrees\x1f**/.codex/worktrees\x1f**/.cursor/worktrees\x1f**/.gemini/worktrees\x1f**/.windsurf/worktrees\x1f**/.local/share/opencode/worktree\x1f**/conductor/workspaces'

// Nothing is kept for the turn, and pixels are the heap's: what takes more than 128 KB goes back to the system as soon as it is free.
pub fn pool():anyptr { return null }
pub fn drain(anyptr p) {}
pub fn free(anyptr p) { libc.free(p) }
pub fn room(u64 n):anyptr { return libc.calloc(n, 1) }
pub fn room_free(anyptr p) { libc.free(p) }

// --- what the program waits for ---------------------------------------------------------------------------------------------

type source_t = struct {
    i32 fd = -1
    fn():void ready
}

fn nobody() {}

vec<source_t> sources = []
// All of them as one file, which the engine's loop waits for with the windows.
i32 waiting = -1

#linkid epoll_create1
fn epoll_create(i32 flags):i32

#linkid epoll_ctl
fn epoll_ctl(i32 all, i32 what, i32 fd, anyptr event):i32

#linkid epoll_wait
fn epoll_wait(i32 all, anyptr events, i32 most, i32 ms):i32

// struct epoll_event: what happened, u32, and our number for the file, packed on amd64 only.
#target amd64
const EVENT_NUMBER = 4
#target arm64
const EVENT_NUMBER = 8
const EVENT_SIZE = EVENT_NUMBER + 8

const FD_CLOEXEC = 0x80000

// `ready` is called when `fd` has something to read, and has to read it.
fn wait_for(i32 fd, fn():void ready) {
    if waiting < 0 {
        sources = vec<source_t>.alloc(&ac.heap, source_t{ready: nobody}, 0)
        waiting = epoll_create(FD_CLOEXEC as i32)
        core.platform_native_watch_fd(waiting)
    }
    [u8; 16] event = []
    event[0] = 1
    *(&event[EVENT_NUMBER] as anyptr as ptr<i32>) = fd
    epoll_ctl(waiting, 1, fd, &event[0] as anyptr)
    sources.push(source_t{fd: fd, ready: ready})
}

fn no_more_of(i32 fd) {
    var i = 0
    for i < sources.len() {
        if sources[i].fd == fd {
            epoll_ctl(waiting, 2, fd, null)
            str.remove<source_t>(&sources, i)
            return
        }
        i += 1
    }
}

#linkid timerfd_create
fn timer_create(i32 clock, i32 flags):i32

#linkid timerfd_settime
fn timer_set(i32 fd, i32 flags, anyptr to, anyptr before):i32

type timer_t = struct {
    i32 fd
    fn():void due
}

vec<timer_t> timers = []

// Calls `due` once, in `ms`.
fn after(int ms, fn():void due) {
    if timers.cap() == 0 { timers = vec<timer_t>.alloc(&ac.heap, timer_t{due: nobody}, 0) }
    var fd = timer_create(1, (FD_CLOEXEC | 2048) as i32)
    // struct itimerspec: then every so often, never here, and the first time, in seconds and nanoseconds.
    [i64; 4] when = [0, 0, (ms / 1000) as i64, (ms % 1000 * 1000000 + 1) as i64]
    timer_set(fd, 0, &when[0] as anyptr, null)
    timers.push(timer_t{fd: fd, due: due})
    wait_for(fd, timer_due)
}

fn timer_due() {
    var i = 0
    for i < timers.len() {
        var t = timers[i]
        i64 times = 0
        if libc.read(t.fd, &times as anyptr, 8) != 8 {
            i += 1
            continue
        }
        str.remove<timer_t>(&timers, i)
        no_more_of(t.fd)
        libc.close(t.fd)
        var due = t.due
        due()
    }
}

fn look_at_sources() {
    if waiting < 0 { return }
    [u8; 256] events = []
    var n = epoll_wait(waiting, &events[0] as anyptr, 16, 0) as int
    var i = 0
    for i < n {
        var fd = *(&events[i * EVENT_SIZE + EVENT_NUMBER] as anyptr as ptr<i32>)
        i += 1
        // One before it may have ended it.
        var k = 0
        for k < sources.len() && sources[k].fd != fd {
            k += 1
        }
        if k < sources.len() {
            var ready = sources[k].ready
            ready()
        }
    }
}

// --- events -----------------------------------------------------------------------------------------------------------------

type event_t = struct {
    int kind
    int value
    string text
}

vec<event_t> events = []
int taken = 0

fn post(int kind, int value, string text) {
    if events.cap() == 0 { events = vec<event_t>.alloc(&ac.heap, event_t{text: ''}, 0) }
    events.push(event_t{kind: kind, value: value, text: str.keep(text)})
}

pub fn next():(int, int, string) {
    if taken == events.len() {
        str.clear<event_t>(&events)
        taken = 0
        look_at_sources()
        if events.len() == 0 { return (0, 0, '') }
    }
    var e = &events[taken]
    taken += 1
    var text = str.at(e.text.ref(), e.text.len())
    str.drop(&e.text)
    return (e.kind, e.value, text)
}

// --- this program and others ------------------------------------------------------------------------------------------------

string line = ''

// The words of the command line, each with a zero after it.
fn command_line():string {
    if line.len() == 0 {
        var got = bytes_of('/proc/self/cmdline')
        line = got.kept()
    }
    return line
}

// What a file has whose size the system does not tell, as those of /proc.
fn bytes_of(string path):str.buf_t {
    var o = str.buf()
    var fd = libc.open(path.to_cstr(), FD_CLOEXEC as i32, 0)
    if fd < 0 { return o }
    [u8; 4096] part = []
    for true {
        var n = libc.read(fd, &part[0] as anyptr, 4096) as int
        if n <= 0 { break }
        o.bytes(&part[0] as anyptr, n)
    }
    libc.close(fd)
    return o
}

pub fn argument(int i):string {
    var all = command_line()
    var from = 0
    var k = 0
    var at = 0
    for at < all.len() {
        if all[at] == 0 {
            if k == i { return str.sub(all, from, at) }
            k += 1
            from = at + 1
        }
        at += 1
    }
    return ''
}

fn env(string name):string {
    var v = libc.getenv(name.to_cstr())
    if v == null { return '' }
    return str.at(v as anyptr, libc.strlen(v) as int)
}

fn env_or(string name, string usual):string {
    var v = env(name)
    if v.len() == 0 { return usual }
    return v
}

fn home():string { return env_or('HOME', '/') }

fn exists(string path):bool { return libc.access(path.to_cstr(), 0) == 0 }

#linkid posix_spawnp
fn spawn(ptr<i32> pid, libc.cstr path, anyptr files, anyptr how, anyptr args, anyptr env):i32

#linkid posix_spawnattr_init
fn how_init(anyptr how):i32

#linkid posix_spawnattr_setflags
fn how_flags(anyptr how, i16 flags):i32

#linkid posix_spawnattr_setsigmask
fn how_mask(anyptr how, anyptr set):i32

#linkid posix_spawnattr_setsigdefault
fn how_signals(anyptr how, anyptr set):i32

#linkid posix_spawn_file_actions_init
fn files_init(anyptr files):i32

#linkid posix_spawn_file_actions_addopen
fn files_open(anyptr files, i32 fd, libc.cstr path, i32 flags, u32 mode):i32

#linkid posix_spawn_file_actions_adddup2
fn files_dup(anyptr files, i32 fd, i32 to):i32

#linkid posix_spawn_file_actions_addchdir_np
fn files_folder(anyptr files, libc.cstr path):i32

#linkid posix_spawn_file_actions_destroy
fn files_free(anyptr files):i32

#linkid waitpid
fn wait_pid(i32 pid, ptr<i32> status, i32 how):i32

#linkid syscall
fn syscall(i64 number, i64 a, i64 b, i64 c, i64 d, i64 e):i64

const PIDFD_OPEN = 434

// A program that was started: `ended` gets what it was given and with what it ended, 0 when all went well.
type child_t = struct {
    i32 pid
    i32 fd = -1
    string what
    fn(string, int):void ended
}

fn forgotten(string what, int status) {}

vec<child_t> children = []

fn child_ended() {
    var i = 0
    for i < children.len() {
        i32 status = 0
        if wait_pid(children[i].pid, &status, 1) == 0 {
            i += 1
            continue
        }
        var c = children[i]
        str.remove<child_t>(&children, i)
        no_more_of(c.fd)
        libc.close(c.fd)
        var what = str.at(c.what.ref(), c.what.len())
        str.drop(&c.what)
        // A signal that ended it counts as its number, as in a shell.
        var code = status as int >> 8 & 255
        if (status as int & 127) != 0 { code = 128 + (status as int & 127) }
        var ended = c.ended
        ended(what, code)
    }
}

// What this program was started with, which others get too.
str.buf_t environment = str.buf_t{}

fn pointers(ptr<vec<anyptr>> out) {
    if environment.b.len() == 0 { environment = bytes_of('/proc/self/environ') }
    var from = 0
    var i = 0
    for i < environment.b.len() {
        if environment.b[i] == 0 {
            out.push(&environment.b[from] as anyptr)
            from = i + 1
        }
        i += 1
    }
    out.push(null)
}

// Starts a program in a session of its own, in `folder` unless that is '', and gives its number, 0 when there is no such program. What it
// writes goes to `out` unless that is -1.
fn started(vec<string> words, string folder, i32 out):i32 {
    var args = vec<anyptr>.alloc(&ac.heap, null, 0)
    var i = 0
    for i < words.len() {
        args.push(words[i].to_cstr() as anyptr)
        i += 1
    }
    args.push(null)
    // As large as these are in musl, and more.
    [u8; 512] how = []
    [u8; 128] files = []
    [u8; 128] none = []
    [u8; 128] all = []
    i = 0
    for i < 128 {
        all[i] = 255
        i += 1
    }
    how_init(&how[0] as anyptr)
    // POSIX_SPAWN_SETSIGDEF, SETSIGMASK and SETSID: no signals held back or ignored.
    how_flags(&how[0] as anyptr, 4 | 8 | 128)
    how_mask(&how[0] as anyptr, &none[0] as anyptr)
    how_signals(&how[0] as anyptr, &all[0] as anyptr)
    files_init(&files[0] as anyptr)
    files_open(&files[0] as anyptr, 0, '/dev/null'.to_cstr(), 0, 0)
    if out >= 0 { files_dup(&files[0] as anyptr, out, 1) }
    if folder.len() > 0 && exists(folder) { files_folder(&files[0] as anyptr, folder.to_cstr()) }
    var with = vec<anyptr>.alloc(&ac.heap, null, 0)
    pointers(&with)
    i32 pid = 0
    var ok = spawn(&pid, words[0].to_cstr(), &files[0] as anyptr, &how[0] as anyptr, &args[0] as anyptr, &with[0] as anyptr) == 0
    files_free(&files[0] as anyptr)
    args.deinit()
    with.deinit()
    if !ok { return 0 }
    return pid
}

// The same, and tells when it ended. False when there is no such program.
fn run(vec<string> words, string folder, string what, fn(string, int):void ended):bool {
    var pid = started(words, folder, -1)
    if pid == 0 { return false }
    var fd = syscall(PIDFD_OPEN, pid as i64, 0, 0, 0, 0) as i32
    if children.cap() == 0 { children = vec<child_t>.alloc(&ac.heap, child_t{what: '', ended: forgotten}, 0) }
    children.push(child_t{pid: pid, fd: fd, what: str.keep(what), ended: ended})
    wait_for(fd, child_ended)
    return true
}

// What a command of the shell writes, for one that ends at once; '' when it takes longer than a second.
fn said_by(string command):string {
    var words = vec<string>.alloc(&ac.heap, '', 0)
    words.push('sh')
    words.push('-c')
    words.push(command)
    [i32; 2] ends = [-1, -1]
    if pipe_with(&ends[0], FD_CLOEXEC as i32) != 0 { return '' }
    var pid = started(words, '', ends[1])
    words.deinit()
    libc.close(ends[1])
    var o = str.buf()
    [u8; 512] part = []
    for pid != 0 {
        var n = 0
        if readable(ends[0], 1000) { n = libc.read(ends[0], &part[0] as anyptr, 512) as int } else { c_kill(pid, 9) }
        if n <= 0 { break }
        o.bytes(&part[0] as anyptr, n)
    }
    libc.close(ends[0])
    if pid != 0 {
        i32 status = 0
        wait_pid(pid, &status, 0)
    }
    return o.done()
}

i32 other = 0

fn other_ended(string what, int status) { other = 0 }

// Starts the program again as `nacoo option page`, and tells whether that one is still there.
pub fn again(int which, string option, string page) {
    var words = vec<string>.alloc(&ac.heap, '', 0)
    words.push('/proc/self/exe')
    words.push(option)
    words.push(page)
    if run(words, '', '', other_ended) { other = 1 }
    words.deinit()
}

// Only the settings are one here.
pub fn is_there(int which):bool { return which == SETTINGS && other != 0 }

#linkid readlink
fn read_link(libc.cstr path, anyptr out, u64 most):i64

// Where this program is on the disk.
fn own_path():string {
    [u8; 4096] at = []
    var n = read_link('/proc/self/exe'.to_cstr(), &at[0] as anyptr, 4096) as int
    if n <= 0 { return '' }
    return str.sub(str.at(&at[0] as anyptr, n), 0, n)
}

// Whether the desktop starts this program with the session, by an entry of its own as the autostart specification has it: 1 makes it, 0
// takes it away, -1 only tells.
pub fn login_item(int on):bool {
    var dir = str.cat(env_or('XDG_CONFIG_HOME', str.cat(home(), '/.config')), '/autostart')
    var path = str.cat(dir, '/com.nacoo.app.desktop')
    if on == 1 {
        make_folder(dir)
        var text = str.cat3('[Desktop Entry]\nType=Application\nName=Nacoo\nIcon=com.nacoo.app\nExec="', own_path(), '"\n')
        str.write_file(path, text.ref(), text.len())
    } else if on == 0 { libc.unlink(path.to_cstr()) }
    return exists(path)
}
