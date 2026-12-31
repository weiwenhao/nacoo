// ask.x: answers the queries it reads, one on a line, as tools/calculator.swift does for Tinycast: what it reads can be those
// answers, and then a diff shows what differs. `make test` does that.
import libc
import nacoo.src.calc
import nacoo.src.str
import nacoo.src.words

calc.place_t where = calc.place_t{}
bool english = true

fn stand(string line) {
    var f = str.split(line[1..line.len()], 9)
    where = calc.place_t{now: str.number(f[0]) as f64, zone: str.keep(f[1]), locale: str.keep(f[2]), first_day: str.number(f[7]), min_days: str.number(f[8])}
    where.format = calc.format(str.keep(f[3]), str.keep(f[4]), str.number(f[5]), str.number(f[6]))
    english = where.format.decimal == '.' && where.format.group == ',' && where.format.first == 3 && where.format.other == 0
}

fn put(ptr<str.buf_t> o, string s) {
    o.byte(9)
    o.add(s)
}

fn tell(ptr<str.buf_t> o, string line) {
    var a = calc.answer(line, &where)
    o.add(line)
    if !a.ok {
        put(o, '-')
        o.byte(10)
        return
    }
    put(o, a.failed ? '!' : '=')
    put(o, a.expression)
    put(o, a.source)
    put(o, a.target)
    put(o, a.shown)
    put(o, a.copied)
    o.byte(9)
    if a.chains { o.byte(99) }
    if a.timed { o.byte(116) }
    if !english {
        put(o, calc.localized_expression(a.expression, &where.format))
        put(o, a.failed ? a.shown : calc.localized(a.shown, &where.format))
        put(o, a.failed ? '' : calc.localized(a.copied, &where.format))
    }
    o.byte(10)
}

fn read_line(ptr<str.buf_t> o, string line) {
    if line.len() > 0 && line[0] == 64 {
        stand(line)
        o.add(line)
        o.byte(10)
    } else {
        var end = str.find(line, '\t', 0)
        tell(o, end < 0 ? line : line[0..end])
    }
    str.next_frame()
    str.next_frame()
}

fn main() {
    str.start()
    words.start()
    words.choose('en')
    var line = str.buf()
    var o = str.buf()
    [u8;4096] room = []
    for true {
        var n = libc.read(0, &room[0] as anyptr, 4096) as int
        var i = 0
        for i < n {
            if room[i] == 10 {
                read_line(&o, str.over(line.ref(), line.len()))
                line.clear()
            } else {
                line.byte(room[i] as int)
            }
            i += 1
        }
        libc.write(1, o.ref(), o.len() as u64)
        o.clear()
        if n <= 0 { return }
    }
}
