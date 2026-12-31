// scan.x: the loops of src/calc/scan.x against plain ones, on text that ends where the memory does: what reads on crashes
import libc
import nacoo.src.calc

#linkid mmap
fn pages(anyptr at, u64 n, i32 may, i32 how, i32 file, i64 from):anyptr

#linkid mprotect
fn protect(anyptr at, u64 n, i32 may):i32

const PAGE = 65536
// MAP_PRIVATE | MAP_ANON
const MAC_OWN = 0x1002
const LINUX_OWN = 0x22

u64 seed = 88172645463325252

fn below(int n):int {
    seed = seed ^ (seed << 13)
    seed = seed ^ (seed >> 7)
    seed = seed ^ (seed << 17)
    return (seed >> 8) as int % n
}

fn at(int p):u8 { return *(p as anyptr as ptr<u8>) }
fn put(int p, int c) { *(p as anyptr as ptr<u8>) = c as u8 }

fn plain_byte(int p, int from, int n, u8 c):int {
    for i in from..n {
        if at(p + i) == c { return i }
    }
    return from > n ? from : n
}

fn plain_word(int w, int n, int p, int m, u8 stop):int {
    for i in 0..m {
        if i > 0 && at(p + i - 1) != 124 { continue }
        if i + n > m { return -1 }
        var k = 0
        for k < n && at(p + i + k) == at(w + k) && at(w + k) != 124 {
            k += 1
        }
        if k == n && (i + n == m ? stop == 124 : at(p + i + n) == stop) { return i }
    }
    return -1
}

// Room for `size` bytes with nothing behind it.
fn edge(int size):int {
    var own = pages(null, PAGE * 2, 3, MAC_OWN, -1, 0)
    if own as int == -1 { own = pages(null, PAGE * 2, 3, LINUX_OWN, -1, 0) }
    protect((own as int + PAGE) as anyptr, PAGE, 0)
    return own as int + PAGE - size
}

fn main() {
    var list_end = edge(0)
    var word_end = edge(0)
    var bad = 0
    for round in 0..400000 {
        var m = below(71)
        var n = 1 + below(round % 7 == 0 ? 20 : 4)
        var p = list_end - m
        var w = word_end - n
        // Few letters, so that there is much that nearly fits.
        [u8;6] letters = ['a'[0], 'b'[0], 'a'[0], '|'[0], '='[0], 'c'[0]]
        for i in 0..m { put(p + i, letters[below(6)] as int) }
        for i in 0..n { put(w + i, letters[below(round % 3 == 0 ? 6 : 3)] as int) }
        // And often the word itself.
        if m >= n && round % 2 == 0 {
            var to = below(m - n + 1)
            for i in 0..n { put(p + to + i, at(w + i) as int) }
            if to > 0 { put(p + to - 1, 124) }
        }
        var stop = round % 5 == 0 ? '='[0] : '|'[0]
        if calc.word_in(w as anyptr as ptr<u8>, n, p as anyptr as ptr<u8>, m, stop) != plain_word(w, n, p, m, stop) { bad += 1 }
        var from = below(m + 1)
        if calc.next_byte(p as anyptr as ptr<u8>, from, m, stop) != plain_byte(p, from, m, stop) { bad += 1 }
    }
    if bad > 0 {
        println('scan: wrong', bad, 'times')
        libc.exit(1)
    }
}
