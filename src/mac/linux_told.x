#!target linux
mod mac

// linux_told.x: one nacoo for each user, and what its processes tell each other: through a socket in the folder the session gives its
// programs. A zero ends each thing said, as no word of a command line can have one: a link has what any page wrote. The first letter tells
// what `next` makes of it: O for OPEN, T for TOLD, G for TOGGLE
import allocator as ac
import libc
import nacoo.src.str

#linkid socket
fn c_socket(i32 family, i32 kind, i32 protocol):i32

#linkid bind
fn c_bind(i32 fd, anyptr address, u32 n):i32

#linkid connect
fn c_connect(i32 fd, anyptr address, u32 n):i32

#linkid listen
fn c_listen(i32 fd, i32 waiting):i32

#linkid accept4
fn c_accept(i32 fd, anyptr address, anyptr n, i32 flags):i32

#linkid flock
fn c_flock(i32 fd, i32 how):i32

#linkid send
fn c_send(i32 fd, anyptr p, u64 n, i32 flags):i64

// Who listens to `tell`: for the launcher the settings, for the settings the launcher.
type peer_t = struct {
    i32 fd
    str.buf_t got
}

vec<peer_t> peers = []
i32 listening = -1

fn place(string name):string { return str.cat3(env_or('XDG_RUNTIME_DIR', '/tmp'), '/nacoo', name) }

// A socket, and whether it was bound or connected to the program's place.
fn reach(bool own):i32 {
    // struct sockaddr_un: AF_UNIX, and the path.
    [u8; 110] address = []
    address[0] = 1
    var path = place('.socket')
    if path.len() > 107 { return -1 }
    libc.memcpy(&address[2] as anyptr, path.ref(), path.len() as u64)
    var fd = c_socket(1, (1 | FD_CLOEXEC | 2048) as i32, 0)
    var done = false
    if own {
        libc.unlink(path.to_cstr())
        done = c_bind(fd, &address[0] as anyptr, 110) == 0 && c_listen(fd, 8) == 0
    } else { done = c_connect(fd, &address[0] as anyptr, 110) == 0 }
    if done { return fd }
    libc.close(fd)
    return -1
}

// What the command line asks for: --toggle, with a command's name or without, or --show, with a link or without.
fn wanted():string {
    var a = argument(1)
    if a == '--show' { a = argument(2) }
    if a == '--toggle' {
        var what = argument(2)
        if what.len() == 0 { what = 'launcher' }
        return str.cat('G', what)
    }
    if str.starts(a, 'nacoo:') { return str.cat('O', a) }
    return 'O'
}

// The first thing of all: true when this process has done what it was started for. A second nacoo tells the first what it was started with.
pub fn helper():bool {
    if argument(1) == '--settings' { return false }
    if argument(1) == '--walk' { libc.exit(walked() as i32) }
    var lock = libc.open(place('.lock').to_cstr(), (0x40 | FD_CLOEXEC) as i32, 0x180)
    // LOCK_EX and LOCK_NB; the lock goes with the process.
    if lock < 0 || c_flock(lock, 6) == 0 { return false }
    var fd = reach(false)
    if fd >= 0 {
        say(fd, wanted())
        libc.close(fd)
    }
    return true
}

fn say(i32 fd, string what) {
    // MSG_NOSIGNAL
    c_send(fd, what.to_cstr() as anyptr, (what.len() + 1) as u64, 0x4000)
}

fn meet(i32 fd) {
    if fd < 0 { return }
    if peers.cap() == 0 { peers = vec<peer_t>.alloc(&ac.heap, peer_t{}, 0) }
    peers.push(peer_t{fd: fd, got: str.buf()})
    wait_for(fd, hear)
}

fn come_in() { meet(c_accept(listening, null, null, (FD_CLOEXEC | 2048) as i32)) }

fn tell_start(bool settings) {
    if settings {
        meet(reach(false))
        return
    }
    listening = reach(true)
    if listening >= 0 { wait_for(listening, come_in) }
    // The first one does itself what it was started for; without anything it waits to be asked.
    var first = wanted()
    if first.len() > 1 { heard(first) }
}

pub fn tell(string what) {
    var i = 0
    for i < peers.len() {
        say(peers[i].fd, str.cat('T', what))
        i += 1
    }
}

// 1 with OPEN: the link is from outside.
fn heard(string s) { if s[0] == 79 { post(OPEN, 1, str.sub(s, 1, s.len())) } else if s[0] == 71 { post(TOGGLE, 0, str.sub(s, 1, s.len())) } else { post(TOLD, 0, str.sub(s, 1, s.len())) } }

fn hear() {
    var i = 0
    for i < peers.len() {
        var p = &peers[i]
        [u8; 4096] part = []
        var n = libc.read(p.fd, &part[0] as anyptr, 4096) as int
        if n > 0 {
            p.got.bytes(&part[0] as anyptr, n)
            continue
        }
        var from = 0
        var k = 0
        for k < p.got.len() {
            if p.got.b[k] == 0 {
                if k > from { heard(str.at(&p.got.b[from] as anyptr, k - from)) }
                from = k + 1
            }
            k += 1
        }
        var rest = str.sub(str.at(p.got.ref(), k), from, k)
        p.got.clear()
        p.got.add(rest)
        if n < 0 {
            i += 1
            continue
        }
        // It has ended.
        no_more_of(p.fd)
        libc.close(p.fd)
        p.got.b.deinit()
        str.remove<peer_t>(&peers, i)
    }
}
