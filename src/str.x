// str.x: strings without a collector: what a frame makes goes with the frame after the next, what is kept is on the heap
import allocator as ac
import allocator.types.{allocatable}
import libc
import reflect.{vec_t}

// Blocks handed out from the front, given back all at once.
type frame_heap_t:allocatable = struct {
    vec<anyptr> blocks
    int used
    int room
}

const BLOCK = 4096

fn frame_heap_t.alloc(*self, int size):anyptr {
    var n = (size + 15) & ~15
    if self.blocks.len() == 0 || self.used + n > self.room {
        self.room = BLOCK
        if n > BLOCK { self.room = n }
        self.blocks.push(libc.malloc(self.room as u64))
        self.used = 0
    }
    var p = self.blocks[self.blocks.len() - 1] as int + self.used
    self.used += n
    return p as anyptr
}

fn frame_heap_t.alloc_zeroed(*self, int size):anyptr {
    var p = self.alloc(size)
    libc.memset(p, 0, size as u64)
    return p
}

fn frame_heap_t.dealloc(*self, anyptr p) {}

fn frame_heap_t.reset(*self) {
    var i = 0
    for i < self.blocks.len() {
        libc.free(self.blocks[i])
        i += 1
    }
    clear<anyptr>(&self.blocks)
}

// Two take turns: the engine compares a frame with the one before it.
frame_heap_t heap_a = frame_heap_t{}
frame_heap_t heap_b = frame_heap_t{}
bool turn = false

// Before anything else here.
pub fn start() {
    heap_a.blocks = vec<anyptr>.alloc(&ac.heap, null, 0)
    heap_b.blocks = vec<anyptr>.alloc(&ac.heap, null, 0)
}

pub fn next_frame() {
    turn = !turn
    if turn { heap_b.reset() } else { heap_a.reset() }
}

// Room for `n` bytes and a zero after them, for the frame.
#inline never
fn place(int n):int {
    var p = 0
    if turn { p = heap_b.alloc(n + 1) as int } else { p = heap_a.alloc(n + 1) as int }
    *((p + n) as anyptr as ptr<u8>) = 0
    return p
}

pub fn at(anyptr p, int n):string {
    if n <= 0 { return '' }
    if turn { return string.alloc(&heap_b, p, n) }
    return string.alloc(&heap_a, p, n)
}

// The `n` bytes at `p` where they are, which stay and end with a zero.
pub fn over(anyptr p, int n):string {
    var s = ''
    if n <= 0 { return s }
    var h = &s as anyptr as ptr<vec_t>
    h.data = p
    h.length = n as i64
    h.capacity = n as i64
    return s
}

pub fn keep(string s):string {
    if s.len() == 0 { return '' }
    return string.alloc(&ac.heap, s.ref(), s.len())
}

// Frees what keep gave.
pub fn drop(ptr<string> s) {
    if s.len() > 0 { s.deinit() }
    *s = ''
}

pub fn assign(ptr<string> s, string to) {
    if *s == to { return }
    var copy = keep(to)
    drop(s)
    *s = copy
}

pub type buf_t = struct { vec<u8> b }

pub fn buf():buf_t { return buf_t{b: vec<u8>.alloc(&ac.heap, 0, 0)} }

#inline never
pub fn buf_t.byte(*self, int c) { self.b.push(c as u8) }

pub fn buf_t.bytes(*self, anyptr p, int n) {
    if n <= 0 { return }
    var from = self.b.len()
    var i = 0
    if n < 24 {
        for i < n {
            self.b.push(*((p as int + i) as anyptr as ptr<u8>))
            i += 1
        }
        return
    }
    self.reserve(from + n)
    var h = &self.b as anyptr as ptr<vec_t>
    h.length = (from + n) as i64
    libc.memmove(&self.b[from] as anyptr, p, n as u64)
}

pub fn buf_t.reserve(*self, int n) {
    for self.b.cap() < n {
        self.b.grow()
    }
}

pub fn buf_t.add(*self, string s) { self.bytes(s.ref(), s.len()) }

// The same with a backslash and a letter for each line end, tab and backslash. words.plain reads it.
pub fn buf_t.escaped(*self, string s) {
    var from = 0
    var i = 0
    for i < s.len() {
        var c = s[i] as int
        if c == 92 || c == 10 || c == 9 {
            self.bytes((s.ref() as int + from) as anyptr, i - from)
            self.byte(92)
            if c == 10 { self.byte(110) } else if c == 9 { self.byte(116) } else { self.byte(92) }
            from = i + 1
        }
        i += 1
    }
    self.bytes((s.ref() as int + from) as anyptr, s.len() - from)
}

pub fn buf_t.num(*self, int v) {
    if v < 0 {
        self.byte(45)
        self.num(-v)
        return
    }
    if v >= 10 { self.num(v / 10) }
    self.byte(48 + v % 10)
}

pub fn buf_t.pad2(*self, int v) {
    self.byte(48 + v / 10 % 10)
    self.byte(48 + v % 10)
}

pub fn buf_t.len(*self):int { return self.b.len() }
pub fn buf_t.clear(*self) { clear<u8>(&self.b) }

#inline never
pub fn buf_t.ref(*self):anyptr {
    if self.b.len() == 0 { return ''.ref() }
    return &self.b[0] as anyptr
}

// What it holds, for the frame; the buffer is gone after it.
pub fn buf_t.done(*self):string {
    var s = at(self.ref(), self.b.len())
    self.b.deinit()
    return s
}

pub fn buf_t.kept(*self):string {
    var s = ''
    if self.b.len() > 0 { s = string.alloc(&ac.heap, self.ref(), self.b.len()) }
    self.b.deinit()
    return s
}

pub fn clear<T>(ptr<vec<T>> v) {
    var h = v as anyptr as ptr<vec_t>
    h.length = 0
}

// Room for `n` in all, where growing would leave up to twice as much.
pub fn room<T>(ptr<vec<T>> v, int n) {
    if v.cap() >= n { return }
    var h = v as anyptr as ptr<vec_t>
    h.data = libc.realloc(h.data, (n * @sizeof(T)) as u64)
    h.capacity = n as i64
}

pub fn cut<T>(ptr<vec<T>> v, int n) {
    var h = v as anyptr as ptr<vec_t>
    if (h.length as int) > n { h.length = n }
}

// Takes the item at `i` out.
pub fn remove<T>(ptr<vec<T>> v, int i) {
    var n = v.len()
    var k = i
    for k + 1 < n {
        (*v)[k] = (*v)[k + 1]
        k += 1
    }
    cut<T>(v, n - 1)
}

pub fn insert<T>(ptr<vec<T>> v, int i, T x) {
    v.push(x)
    var k = v.len() - 1
    for k > i {
        (*v)[k] = (*v)[k - 1]
        k -= 1
    }
    (*v)[i] = x
}

pub fn cat(string a, string b):string {
    if a.len() == 0 { return b }
    if b.len() == 0 { return a }
    var n = a.len() + b.len()
    var p = place(n)
    libc.memcpy(p as anyptr, a.ref(), a.len() as u64)
    libc.memcpy((p + a.len()) as anyptr, b.ref(), b.len() as u64)
    return over(p as anyptr, n)
}

pub fn cat3(string a, string b, string c):string { return cat(cat(a, b), c) }

pub fn of(int v):string {
    var o = buf()
    o.num(v)
    return o.done()
}

pub fn sub(string s, int from, int to):string {
    var a = from
    var b = to
    if a < 0 { a = 0 }
    if b > s.len() { b = s.len() }
    if b <= a { return '' }
    if a == 0 && b == s.len() { return s }
    return at((s.ref() as int + a) as anyptr, b - a)
}

pub fn starts(string s, string p):bool {
    return s.len() >= p.len() && (p.len() == 0 || libc.memcmp(s.ref(), p.ref(), p.len() as u64) == 0)
}

pub fn ends(string s, string p):bool {
    if s.len() < p.len() { return false }
    return p.len() == 0 || libc.memcmp((s.ref() as int + s.len() - p.len()) as anyptr, p.ref(), p.len() as u64) == 0
}

// Where `p` first occurs in `s` from `from` on, or -1.
pub fn find(string s, string p, int from):int {
    var n = p.len()
    if n == 0 { return from }
    var i = from
    var first = p[0]
    var base = s.ref() as int
    for i + n <= s.len() {
        if *((base + i) as anyptr as ptr<u8>) == first && libc.memcmp((base + i) as anyptr, p.ref(), n as u64) == 0 { return i }
        i += 1
    }
    return -1
}

pub fn has(string s, string p):bool { return find(s, p, 0) >= 0 }

fn low(int c):int {
    if c >= 65 && c <= 90 { return c + 32 }
    return c
}

// With A to Z small.
pub fn lower(string s):string {
    var i = 0
    for i < s.len() && (s[i] < 65 || s[i] > 90) {
        i += 1
    }
    if i == s.len() { return s }
    var o = buf()
    i = 0
    for i < s.len() {
        o.byte(low(s[i] as int))
        i += 1
    }
    return o.done()
}

// With its first letter large.
pub fn capital(string s):string {
    if s.len() == 0 || s[0] < 97 || s[0] > 122 { return s }
    var o = buf()
    o.byte((s[0] as int) - 32)
    o.add(sub(s, 1, s.len()))
    return o.done()
}

// Whether `p`, which is small already, stands in `s`, written large or small.
pub fn holds(string s, string p):bool {
    var n = p.len()
    if n == 0 { return true }
    var at = s.ref() as int
    var end = at + s.len() - n
    var first = p[0] as int
    for at <= end {
        if low(*(at as anyptr as ptr<u8>) as int) == first {
            var k = 1
            for k < n && low(*((at + k) as anyptr as ptr<u8>) as int) == (p[k] as int) {
                k += 1
            }
            if k == n { return true }
        }
        at += 1
    }
    return false
}

// How many characters.
pub fn count(string s):int {
    var n = 0
    var i = 0
    for i < s.len() {
        if ((s[i] as int) & 0xc0) != 0x80 { n += 1 }
        i += 1
    }
    return n
}

// The first `n` characters.
pub fn runes(string s, int n):string {
    var k = 0
    var i = 0
    for i < s.len() {
        if ((s[i] as int) & 0xc0) != 0x80 {
            if k == n { return sub(s, 0, i) }
            k += 1
        }
        i += 1
    }
    return s
}

pub fn blank(int c):bool { return c == 32 || (c >= 9 && c <= 13) }

pub fn trim_end(string s):string {
    var end = s.len()
    for end > 0 && blank(s[end - 1] as int) {
        end -= 1
    }
    return sub(s, 0, end)
}

pub fn trim(string s):string {
    var a = 0
    var b = s.len()
    for a < b && blank(s[a] as int) {
        a += 1
    }
    for b > a && blank(s[b - 1] as int) {
        b -= 1
    }
    return sub(s, a, b)
}

// Less in byte order.
pub fn less(string a, string b):bool {
    var n = a.len()
    if b.len() < n { n = b.len() }
    if n > 0 {
        var c = libc.memcmp(a.ref(), b.ref(), n as u64)
        if c != 0 { return c < 0 }
    }
    return a.len() < b.len()
}

// The character at byte `i` and how many bytes it takes.
pub fn rune(string s, int i):(int, int) {
    var c = s[i] as int
    var n = 1
    var v = c
    if c >= 0xf0 {
        n = 4
        v = c & 7
    } else if c >= 0xe0 {
        n = 3
        v = c & 15
    } else if c >= 0xc0 {
        n = 2
        v = c & 31
    }
    if i + n > s.len() { return (0xfffd, s.len() - i) }
    var k = 1
    for k < n {
        v = (v << 6) | ((s[i + k] as int) & 63)
        k += 1
    }
    return (v, n)
}

// How many of the `n` bytes at `p` are text, before the first that is none.
pub fn utf8(anyptr p, int n):int {
    var at = p as int
    var i = 0
    for i < n {
        var c = *((at + i) as anyptr as ptr<u8>) as int
        var more = 0
        if c == 0 { return i }
        if c >= 0xf0 && c < 0xf5 { more = 3 } else if c >= 0xe0 && c < 0xf0 { more = 2 } else if c >= 0xc2 && c < 0xe0 { more = 1 } else if c >= 128 { return i }
        if i + more >= n { return i }
        var k = 1
        for k <= more {
            if ((*((at + i + k) as anyptr as ptr<u8>) as int) & 0xc0) != 0x80 { return i }
            k += 1
        }
        i += more + 1
    }
    return n
}

// The number `s` starts with, 0 for none.
pub fn number(string s):int {
    var v = 0
    var i = 0
    var minus = s.len() > 0 && s[0] == 45
    if minus { i = 1 }
    for i < s.len() && s[i] >= 48 && s[i] <= 57 {
        v = v * 10 + (s[i] as int) - 48
        i += 1
    }
    if minus { return -v }
    return v
}

// The same with what follows a point.
pub fn real(string s):f32 { return libc.atof(s.to_cstr()) as f32 }

pub fn hash_more(u64 h, anyptr p, int n):u64 {
    var v = h
    var i = 0
    var at = p as int
    for i + 8 <= n {
        v = (v ^ *((at + i) as anyptr as ptr<u64>)) * (0x9e3779b97f4a7c15 as u64)
        v = v ^ (v >> 29)
        i += 8
    }
    for i < n {
        v = (v ^ (*((at + i) as anyptr as ptr<u8>) as u64)) * (0x100000001b3 as u64)
        i += 1
    }
    return v ^ (v >> 32)
}

pub fn hash(string s):u64 { return hash_more(0xcbf29ce484222325 as u64, s.ref(), s.len()) }

// The words of `s`; as with split.
pub fn words(string s):vec<string> {
    var out = vec<string>.alloc(&ac.heap, '', 0)
    var from = 0
    var i = 0
    for i <= s.len() {
        if i == s.len() || blank(s[i] as int) {
            if i > from { out.push(sub(s, from, i)) }
            from = i + 1
        }
        i += 1
    }
    return out
}

// The parts of `s` between bytes `c`, for the frame; the caller frees the list.
pub fn split(string s, int c):vec<string> {
    var out = vec<string>.alloc(&ac.heap, '', 0)
    var from = 0
    var i = 0
    for i <= s.len() {
        if i == s.len() || (s[i] as int) == c {
            out.push(sub(s, from, i))
            from = i + 1
        }
        i += 1
    }
    return out
}

pub fn read_file(string path):(bool, buf_t) {
    var o = buf()
    var f = libc.fopen(path.to_cstr(), 'rb'.to_cstr())
    if f == (0 as libc.fileptr) { return (false, o) }
    libc.fseek(f, 0 as i64, libc.SEEK_END)
    var n = libc.ftell(f) as int
    libc.fseek(f, 0 as i64, libc.SEEK_SET)
    if n > 0 {
        o.b.deinit()
        o.b = vec<u8>.alloc(&ac.heap, 0, n)
        var got = libc.fread(&o.b[0] as anyptr, 1 as u64, n as u64, f) as int
        cut<u8>(&o.b, got)
    }
    libc.fclose(f)
    return (true, o)
}

pub fn append_file(string path, anyptr p, int n) {
    var f = libc.fopen(path.to_cstr(), 'ab'.to_cstr())
    if f == (0 as libc.fileptr) { return }
    libc.fwrite(p, 1 as u64, n as u64, f)
    libc.fclose(f)
}

// Written beside and moved into place, so that a reader never sees half of it.
pub fn write_file(string path, anyptr p, int n):bool {
    var part = cat(path, '.new')
    var f = libc.fopen(part.to_cstr(), 'wb'.to_cstr())
    if f == (0 as libc.fileptr) { return false }
    var put = libc.fwrite(p, 1 as u64, n as u64, f) as int
    libc.fclose(f)
    if put != n { return false }
    return moved(part, path)
}

// Puts a file in the place of another.
#target darwin, linux
pub fn moved(string from, string to):bool { return libc.rename(from.to_cstr(), to.to_cstr()) == 0 }

#target windows
#linkid MoveFileExW
fn move_file(anyptr from, anyptr to, u32 how):i32

// MOVEFILE_REPLACE_EXISTING, which rename does not do there.
#target windows
pub fn moved(string from, string to):bool { return move_file(wide(from), wide(to), 1) != 0 }

#target windows
#linkid MultiByteToWideChar
pub fn to_wide(u32 page, u32 how, anyptr from, i32 n, anyptr to, i32 most):i32

#target windows
#linkid WideCharToMultiByte
pub fn from_wide(u32 page, u32 how, anyptr from, i32 n, anyptr to, i32 most, anyptr instead, anyptr used):i32

// UTF-16 with a zero at its end, as Windows has all text, for the frame.
#target windows
pub fn wide(string s):anyptr {
    var p = place(s.len() * 2 + 2) as anyptr
    var n = to_wide(65001, 0, s.ref(), s.len() as i32, p, s.len() as i32) as int
    *((p as int + n * 2) as anyptr as ptr<u16>) = 0
    return p
}

// `n` units of it, or those before its zero with -1, as a string for the frame.
#target windows
pub fn narrow(anyptr p, int n):string {
    var units = n
    for units < 0 || (n < 0 && *((p as int + units * 2) as anyptr as ptr<u16>) != 0) { units += 1 }
    if units == 0 { return '' }
    var most = from_wide(65001, 0, p, units as i32, null, 0, null, null) as int
    var o = vec<u8>.alloc(&ac.heap, 0, most)
    from_wide(65001, 0, p, units as i32, &o[0] as anyptr, most as i32, null, null)
    var s = at(&o[0] as anyptr, most)
    o.deinit()
    return s
}
