// data.x: writes what is built into the program on Linux or Windows, the files of data/, as text of nax:
//   nax build -o build/data tools/data.x && SYSTEM=linux build/data > src/mac/linux_data.x
import allocator as ac
import libc

vec<u8> made = []

fn byte(int c) { made.push(c as u8) }

fn out(string s) {
    var i = 0
    for i < s.len() {
        byte(s[i] as int)
        i += 1
    }
}

fn hex(int v):int {
    if v < 10 { return 48 + v }
    return 87 + v
}

fn read(string path):vec<u8> {
    var f = libc.fopen(path.to_cstr(), 'rb'.to_cstr())
    if f == (0 as libc.fileptr) {
        libc.perror(path.to_cstr())
        libc.exit(1)
    }
    var all = vec<u8>.alloc(&ac.heap, 0, 0)
    for true {
        var c = libc.fgetc(f) as int
        if c < 0 { break }
        all.push(c as u8)
    }
    libc.fclose(f)
    return all
}

fn quoted(vec<u8> all, int from, int to) {
    var i = from
    for i < to {
        var c = all[i] as int
        i += 1
        if c >= 32 && c < 127 && c != 39 && c != 92 { byte(c) } else {
            byte(92)
            byte(120)
            byte(hex(c >> 4))
            byte(hex(c & 15))
        }
    }
}

fn give(string name, vec<u8> all) {
    out('const ')
    out(name)
    out(' = \'')
    quoted(all, 0, all.len())
    out('\'\n')
}

// One past the end of what starts at `i`: the line's with 10, its first word's with 9.
fn end(vec<u8> all, int i, u8 mark):int {
    for i < all.len() && all[i] != mark {
        i += 1
    }
    return i + 1
}

// Whether a line of `list` has the same first word as the one at `i` of `all`.
fn has(vec<u8> list, vec<u8> all, int i):bool {
    var n = end(all, i, 9) - i
    var at = 0
    for at < list.len() {
        if end(list, at, 9) - at == n && libc.memcmp(&list[at] as anyptr, &all[i] as anyptr, n as u64) == 0 { return true }
        at = end(list, at, 10)
    }
    return false
}

// The words of data/words.tsv, but for those that data/linux.tsv or data/windows.tsv has.
fn words(string system):vec<u8> {
    var name = vec<u8>.alloc(&ac.heap, 0, 0)
    for c in 'data/' { name.push(c) }
    for c in system { name.push(c) }
    for c in '.tsv' { name.push(c) }
    var own = read(string.alloc(&ac.heap, &name[0] as anyptr, name.len()))
    var all = read('data/words.tsv')
    var both = vec<u8>.alloc(&ac.heap, 0, 0)
    var i = 0
    for i < own.len() {
        both.push(own[i])
        i += 1
    }
    i = 0
    for i < all.len() {
        var next = end(all, i, 10)
        var skipped = has(own, all, i)
        for i < next && i < all.len() {
            if !skipped { both.push(all[i]) }
            i += 1
        }
    }
    return both
}

fn main() {
    made = vec<u8>.alloc(&ac.heap, 0, 0)
    var named = libc.getenv('SYSTEM'.to_cstr()) as anyptr as ptr<[u8; 8]>
    var name = vec<u8>.alloc(&ac.heap, 0, 0)
    for i in 0..8 {
        if (*named)[i] == 0 { break }
        name.push((*named)[i])
    }
    var system = string.alloc(&ac.heap, &name[0] as anyptr, name.len())
    out('#!target ')
    out(system)
    out('\nmod mac\n\n// ')
    out(system)
    out('_data.x: made by tools/data.x\n')
    give('WORDS', words(system))
    if system == 'windows' { give('PAGES', read('data/windows_panes.tsv')) }
    give('EMOJI', read('data/emoji.tsv'))
    give('CALCULATOR', read('data/calculator.tsv'))
    give('PINYIN', read('data/pinyin'))
    give('MARK_LOGO', read('data/pictures/logo.svg'))
    give('MARK_GITHUB', read('data/pictures/github.svg'))
    give('PICTURE_NACOO', read('data/pictures/nacoo.svg'))
    give('PICTURE_COMPACT', read('data/pictures/compact.svg'))
    give('PICTURE_EXPANDED', read('data/pictures/expanded.svg'))
    libc.fwrite(&made[0] as anyptr, 1, made.len() as u64, libc.fdopen(1, 'wb'.to_cstr()))
    libc.fflush(null as libc.fileptr)
}
