#!target linux
mod mac

// linux_thumb.x: small pictures of files, made on a thread of their own: the picture a file is, or the one a file manager has made of it
// (freedesktop's thumbnail specification)
import allocator as ac
import libc
import nacoo.src.str

type thumb_t = struct {
    // Zero-terminated, as the thread takes them: the file, and the file managers' pictures of it, the smallest first.
    anyptr path
    [anyptr; 4] stored
    // When the file was changed last, which such a picture says too.
    int changed
    int w
    int h
    bool own
    img_t made
}

vec<anyptr> thumbs = []
// Pointers go to the thread through one pipe and come back through the other.
[i32; 2] thumbs_there = [-1, -1]
[i32; 2] thumbs_back = [-1, -1]

#linkid pthread_create
fn thread_create(ptr<u64> thread, anyptr how, anyptr start, anyptr with):i32

#linkid pthread_attr_init
fn thread_how(anyptr how):i32

#linkid pthread_attr_setstacksize
fn thread_stack(anyptr how, u64 n):i32

#linkid pipe2
fn pipe_with(ptr<i32> ends, i32 flags):i32

#linkid memmem
fn find_bytes(anyptr all, u64 n, anyptr one, u64 m):anyptr

fn thumbs_start() {
    thumbs = vec<anyptr>.alloc(&ac.heap, null, 0)
    pipe_with(&thumbs_there[0], FD_CLOEXEC as i32)
    pipe_with(&thumbs_back[0], FD_CLOEXEC as i32)
    [u8; 64] how = []
    thread_how(&how[0] as anyptr)
    thread_stack(&how[0] as anyptr, 1 << 20)
    u64 thread = 0
    thread_create(&thread, &how[0] as anyptr, libc.to_cfn(thumbs_make as anyptr), null)
    wait_for(thumbs_back[0], thumbs_made)
}

fn thumbs_make(anyptr with):anyptr {
    for true {
        anyptr p = null
        if libc.read(thumbs_there[0], &p as anyptr, 8) != 8 { return null }
        var t = p as ptr<thumb_t>
        t.make()
        libc.write(thumbs_back[1], &p as anyptr, 8)
    }
    return null
}

// A picture there is that is large enough, else the file itself, which can take long, else a small one.
fn thumb_t.make(*self) {
    var i = 0
    for i < 4 && !self.own && self.made.rgba == null {
        if (128 << i) >= self.w || (128 << i) >= self.h { self.take(self.stored[i]) }
        i += 1
    }
    if self.made.rgba == null { self.made = read_picture(self.path as libc.cstr, self.w, self.h, false) }
    i = 3
    for i >= 0 && !self.own && self.made.rgba == null {
        self.take(self.stored[i])
        i -= 1
    }
}

fn thumb_t.take(*self, anyptr path) {
    var (at, n) = mapped_file(path as libc.cstr)
    if at == null { return }
    var tag = find_bytes(at, n as u64, 'Thumb::MTime'.ref(), 12)
    // Its number follows a zero, and what comes after that ends it.
    var same = tag != null && libc.atol((tag as int + 13) as libc.cstr) as int == self.changed
    unmap(at, n)
    if same { self.made = read_picture(path as libc.cstr, self.w, self.h, false) }
}

fn thumbs_made() {
    anyptr p = null
    if libc.read(thumbs_back[0], &p as anyptr, 8) != 8 { return }
    var t = p as ptr<thumb_t>
    thumbs.push(p)
    var has = 0
    if t.made.rgba != null { has = 1 }
    post(READY, has, str.at(t.path, libc.strlen(t.path as libc.cstr) as int))
}

fn kept_bytes(string s):anyptr {
    var p = libc.malloc((s.len() + 1) as u64)
    libc.memcpy(p, s.to_cstr() as anyptr, (s.len() + 1) as u64)
    return p
}

pub fn thumb(string path, f32 w, f32 h, bool own) {
    if thumbs_there[0] < 0 { thumbs_start() }
    var t = ac.new(thumb_t{path: kept_bytes(path), w: libc.roundf(w * scale) as int, h: libc.roundf(h * scale) as int, own: own})
    var s = stat_of(path)
    t.changed = s.number(STAT_CHANGED)
    var name = str.cat(md5(uri_of(path)), '.png')
    var cache = str.cat(env_or('XDG_CACHE_HOME', str.cat(home(), '/.cache')), '/thumbnails/')
    [string; 4] sizes = ['normal/', 'large/', 'x-large/', 'xx-large/']
    var i = 0
    for i < 4 {
        t.stored[i] = kept_bytes(str.cat3(cache, sizes[i], name))
        i += 1
    }
    var p = t as anyptr
    libc.write(thumbs_there[1], &p as anyptr, 8)
}

pub fn thumb_take(string path):(bool, img_t) {
    var i = 0
    for i < thumbs.len() {
        var t = thumbs[i] as ptr<thumb_t>
        if str.at(t.path, libc.strlen(t.path as libc.cstr) as int) != path {
            i += 1
            continue
        }
        str.remove<anyptr>(&thumbs, i)
        var m = t.made
        m.width = m.w as f32 / scale
        m.height = m.h as f32 / scale
        libc.free(t.path)
        var k = 0
        for k < 4 {
            libc.free(t.stored[k])
            k += 1
        }
        libc.free(t as anyptr)
        return (m.rgba != null, m)
    }
    return (false, img_t{})
}

#linkid sin
fn sine(f64 v):f64

#linkid fabs
fn positive(f64 v):f64

// MD5 (RFC 1321) in hexadecimal, by which the pictures are named.
fn md5(string s):string {
    var text = str.buf()
    text.add(s)
    text.byte(128)
    for text.len() % 64 != 56 {
        text.byte(0)
    }
    var i = 0
    for i < 8 {
        text.byte((s.len() * 8) >> (i * 8) & 255)
        i += 1
    }
    [u32; 4] h = [0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476]
    [u32; 16] turns = [7, 12, 17, 22, 5, 9, 14, 20, 4, 11, 16, 23, 6, 10, 15, 21]
    var at = 0
    for at < text.len() {
        var a = h[0]
        var b = h[1]
        var c = h[2]
        var d = h[3]
        i = 0
        for i < 64 {
            u32 f = 0
            var g = i
            if i < 16 { f = (b & c) | (~b & d) } else if i < 32 {
                f = (d & b) | (~d & c)
                g = (5 * i + 1) % 16
            } else if i < 48 {
                f = b ^ c ^ d
                g = (3 * i + 5) % 16
            } else {
                f = c ^ (b | ~d)
                g = 7 * i % 16
            }
            var word = *((text.ref() as int + at + g * 4) as anyptr as ptr<u32>)
            f = f + a + word + (positive(sine((i + 1) as f64)) * 4294967296.0) as u64 as u32
            a = d
            d = c
            c = b
            var by = turns[i / 16 * 4 + i % 4]
            b = b + (f << by | f >> (32 - by))
            i += 1
        }
        h[0] = h[0] + a
        h[1] = h[1] + b
        h[2] = h[2] + c
        h[3] = h[3] + d
        at += 64
    }
    text.b.deinit()
    var o = str.buf()
    i = 0
    for i < 16 {
        var v = (h[i / 4] >> ((i % 4 * 8) as u32) & 255) as int
        o.byte('0123456789abcdef'[v >> 4] as int)
        o.byte('0123456789abcdef'[v & 15] as int)
        i += 1
    }
    return o.done()
}
