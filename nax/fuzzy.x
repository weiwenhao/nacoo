// fuzzy.x: how well something typed answers for a name, as in short lists and among the emoji; and numbers, the largest first

fn byte(int at):int { return *(at as anyptr as ptr<u8>) as int }

pub fn letter(int c):bool { return c >= 128 || (c >= 48 && c <= 57) || (c >= 97 && c <= 122) || (c >= 65 && c <= 90) }

// A character at `at` and how many bytes it takes.
fn rune(int at):(int, int) {
    var c = byte(at)
    if c < 128 { return (c, 1) }
    var n = 2
    if c >= 0xf0 { n = 4 } else if c >= 0xe0 { n = 3 }
    var i = 1
    for i < n {
        c = c << 8 | byte(at + i)
        i += 1
    }
    return (c, n)
}

// How many characters.
pub fn count(int at, int n):int {
    var out = 0
    var i = 0
    for i < n {
        if (byte(at + i) & 0xc0) != 0x80 { out += 1 }
        i += 1
    }
    return out
}

// Where `q` first stands from `from` on in the `n` bytes at `at`, or -1.
pub fn find(string q, int at, int n, int from):int {
    var first = q[0] as int
    var i = from
    for i + q.len() <= n {
        if byte(at + i) == first {
            var k = 1
            for k < q.len() && byte(at + i + k) == (q[k] as int) {
                k += 1
            }
            if k == q.len() { return i }
        }
        i += 1
    }
    return -1
}

pub const EXACT = 100000
pub const START = 90000

// How well `q` answers for the `n` bytes at `at`, both folded; 0 not at all.
pub fn score(string q, int at, int n):int {
    var m = q.len()
    if m == 0 { return EXACT }
    var i = find(q, at, n, 0)
    if i == 0 {
        if m == n { return EXACT }
        return START - count(at, n)
    }
    if i > 0 {
        if letter(byte(at + i - 1)) { return 70000 - count(at, n) }
        return 80000 - count(at, n)
    }
    // Its characters in this order at least: the more of them together and at the start of words, the better.
    var out = 0
    var run = 0
    var last = -2
    var k = 0
    var here = 0
    var before = 0
    var want = rune(q.ref() as int)
    i = 0
    for i < n {
        var c = rune(at + i)
        if c[0] == want[0] {
            var bonus = 1
            if here == last + 1 {
                run += 1
                bonus += run * 3
            } else {
                run = 0
            }
            if here == 0 { bonus += 12 } else if !letter(before) { bonus += 8 }
            out += bonus
            last = here
            k += want[1]
            if k >= m { return out }
            want = rune(q.ref() as int + k)
        }
        before = c[0]
        i += c[1]
        here += 1
    }
    return 0
}

pub fn of(string q, string name):int { return score(q, name.ref() as int, name.len()) }

fn sink(vec<int> v, int from, int n) {
    var i = from
    for true {
        var k = 2 * i + 1
        if k >= n { return }
        if k + 1 < n && v[k + 1] < v[k] { k += 1 }
        if v[i] <= v[k] { return }
        var x = v[i]
        v[i] = v[k]
        v[k] = x
        i = k
    }
}

// Sorts, the largest first.
pub fn sort(vec<int> v) {
    var n = v.len()
    var i = n / 2 - 1
    for i >= 0 {
        sink(v, i, n)
        i -= 1
    }
    i = n - 1
    for i > 0 {
        var x = v[0]
        v[0] = v[i]
        v[i] = x
        sink(v, 0, i)
        i -= 1
    }
}
