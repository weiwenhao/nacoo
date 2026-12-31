// table.x: the tables of data/calculator.tsv, which stay where they lie: only where the lines begin and where the names are is kept
mod calc

import allocator as ac
import libc
import nacoo.src.mac
import nacoo.src.str
import nacoo.src.words

const UNITS = 0
const MONEY = 1
const SIGNS = 2
const ZONES = 3
const CUPS = 4
const ATOMS = 5
const MOONS = 6

int data = 0
vec<i32> lines = []
// The first line of each table; one more that ends the last.
[int;8] firsts = []
// Where a name lies in the data, 0 for none: from the place of its hash on, up to a free one. The last word of a time zone's name is there
// too, with a blank before it.
const PLACES = 4096
vec<i32> places = []

type dim_t = struct { [f64;8] of }

type unit_t = struct {
    string symbol
    string name
    int kind
    f64 factor
    f64 offset
    // What it is made of; false for what has no such thing.
    bool made
    dim_t dim
    int money = -1
}

// The units that were asked for so far, one for each row.
vec<ptr<unit_t>> units = []

fn load() {
    if data != 0 { return }
    var d = mac.data(2)
    data = d[0] as int
    var n = d[1]
    lines = vec<i32>.alloc(&ac.heap, 0, 0)
    places = vec<i32>.alloc(&ac.heap, 0, PLACES)
    // The field of each table that has the names.
    [int;7] named = [5, 2, 0, 1, 0, 0, -1]
    var table = -1
    var i = 0
    for i < n {
        if byte(i) == 35 {
            table += 1
            firsts[table] = lines.len()
        } else {
            lines.push(i as i32)
            var field = 0
            for field < named[table] {
                if byte(i) == 9 { field += 1 }
                i += 1
            }
            var from = i
            var word = i
            for named[table] >= 0 {
                var c = byte(i)
                if c == 32 && table == ZONES { word = i + 1 }
                if c == 9 || c == 10 || c == 124 {
                    place(from, i)
                    if word > from { place(word, i) }
                    if c != 124 { break }
                    from = i + 1
                }
                i += 1
            }
        }
        for byte(i) != 10 {
            i += 1
        }
        i += 1
    }
    firsts[table + 1] = lines.len()
    lines.push(n as i32)
    units = vec<ptr<unit_t>>.alloc(&ac.heap, null, firsts[1])
}

fn byte(int at):int { return *((data + at) as anyptr as ptr<u8>) as int }

fn slot(string name):int { return (str.hash(name) as int) & (PLACES - 1) }

fn place(int from, int to) {
    var i = slot(str.over((data + from) as anyptr, to - from))
    for places[i] != 0 {
        i = (i + 1) & (PLACES - 1)
    }
    places[i] = from as i32
}

// The row in `table` that has the name `s`, -1 for none.
fn find(int table, string s):int {
    load()
    if s.len() == 0 || s.len() > 64 { return -1 }
    var at = lies(table, s, false)
    if at < 0 && !ascii(s) { at = lies(table, composed(s), false) }
    return at < 0 ? -1 : row_at(at) - firsts[table]
}

// Where the name `s` lies in the data, or with `last` the last word of one; -1 for nowhere.
fn lies(int table, string s, bool last):int {
    load()
    var n = s.len()
    var from = lines[firsts[table]] as int
    var to = lines[firsts[table + 1]] as int
    var i = slot(s)
    for places[i] != 0 {
        var at = places[i] as int
        if at >= from && at < to && libc.memcmp((data + at) as anyptr, s.ref(), n as u64) == 0 {
            var c = byte(at + n)
            if (c == 9 || c == 10 || c == 124) && (byte(at - 1) == 32) == last { return at }
        }
        i = (i + 1) & (PLACES - 1)
    }
    return -1
}

// The line that has the byte `at`.
fn row_at(int at):int {
    var a = 0
    var b = lines.len()
    for b - a > 1 {
        var m = (a + b) / 2
        if (lines[m] as int) <= at { a = m } else { b = m }
    }
    return a
}

#inline never
fn field(int table, int row, int n):string {
    load()
    var at = lines[firsts[table] + row] as int
    var i = 0
    for i < n {
        if byte(at) == 9 { i += 1 }
        at += 1
    }
    var to = at
    for byte(to) != 9 && byte(to) != 10 {
        to += 1
    }
    return str.over((data + at) as anyptr, to - at)
}

fn number_in(int table, int row, int n):f64 {
    var v = real(field(table, row, n))
    return v[1]
}

// --- units ------------------------------------------------------------------------------------------------------------------

const LENGTH = 0
const WEIGHT = 1
const TEMPERATURE = 2
const TIME = 3
const VOLUME = 5
const ANGLE = 7
const POWER = 14
const FREQUENCY = 15
const CURRENT = 16
const ECONOMY = 28
const CONSUMPTION = 29
const PIXELS = 30
const DENSITY = 32
const COMPOUND = 33

// What a unit measures: as in the table, as people read it, and what that is made of: Length, Mass, Time, Data, a current I, Pixels, $ and
// an amount of substance N, each with its power.
const KINDS = `length|Length|L
weight|Weight|M
temperature|Temperature|
time|unit-category-time|T
area|Area|L2
volume|Volume|L3
digitalStorage|Digital Storage|D
angle|Angle|
speed|Speed|LT-1
pressure|Pressure|L-1MT-2
dataRate|Data Transfer Rate|DT-1
acceleration|Acceleration|LT-2
force|Force|LMT-2
energy|Energy|L2MT-2
power|Power|L2MT-3
frequency|Frequency|T-1
electricCurrent|Electric Current|I
voltage|Voltage|L2MT-3I-1
resistance|Resistance|L2MT-3I-2
electricCharge|Electric Charge|TI
volumeFlow|Volume Flow Rate|L3T-1
capacitance|Capacitance|L-2M-1T4I2
inductance|Inductance|L2MT-2I-2
conductance|Conductance|L-2M-1T3I2
magneticFlux|Magnetic Flux|L2MT-2I-1
magneticFluxDensity|Magnetic Flux Density|MT-2I-1
torque|Torque|L2MT-2
substance|Amount of Substance|N
fuelEconomy|Fuel Economy|L-2
fuelConsumption|Fuel Consumption|L2
pixels|Pixels|P
pixelArea|Pixel Area|P2
pixelDensity|Pixel Density|L-1P
compound|Compound Units|`

const DIMS = 'LMTDIP$N'

fn kind_row(int kind):string {
    var at = 0
    var i = 0
    for i < kind {
        piece(KINDS, &at, 10)
        i += 1
    }
    return piece(KINDS, &at, 10)
}

// The number of a kind.
fn kind_of(string name):int {
    var at = 0
    var i = 0
    for true {
        var row = piece(KINDS, &at, 10)
        if cell(row, 0) == name { return i }
        i += 1
    }
    return -1
}

#inline never
fn kind_name(int kind):string { return words.t(cell(kind_row(kind), 1)) }

fn dims(string s):dim_t {
    var d = dim_t{}
    var i = 0
    for i < s.len() {
        var k = 0
        for DIMS[k] != s[i] {
            k += 1
        }
        i += 1
        var from = i
        for i < s.len() && s[i] < 58 && s[i] != 36 {
            i += 1
        }
        d.of[k] = i == from ? 1.0 : str.number(s[from..i]) as f64
    }
    return d
}

fn is_unit(string name):bool { return find(UNITS, name) >= 0 }

fn unit(string name):ptr<unit_t> {
    var row = find(UNITS, name)
    if row < 0 { return null }
    if units[row] == null {
        var u = ac.new(unit_t{symbol: field(UNITS, row, 0), name: field(UNITS, row, 1), kind: kind_of(field(UNITS, row, 2)), factor: number_in(UNITS, row, 3), offset: number_in(UNITS, row, 4)})
        var made = cell(kind_row(u.kind), 2)
        u.made = made.len() > 0
        u.dim = dims(made)
        units[row] = u
    }
    return units[row]
}

// By the name as written, or else in small letters.
fn unit_of(string name):ptr<unit_t> {
    var u = unit(name)
    if u != null { return u }
    return unit(lower(name))
}

// --- money ------------------------------------------------------------------------------------------------------------------

fn code(int money):string { return field(MONEY, money, 0) }
fn money_name(int money):string { return field(MONEY, money, 1) }
