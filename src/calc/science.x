// science.x: constants by their names, and what a mole of something weighs
mod calc

import libc
import nacoo.src.str
import nacoo.src.words

const ANCHORS = 'molar|molecular|light|sound|gravity|gravitational|planck|boltzmann|avogadro|gas|elementary|electron|proton|neutron|earth|solar|sun|absolute'

const CONSTANTS = `speed of light|299792458 m/s
light speed|299792458 m/s
speed of sound|343 m/s
standard gravity|9.80665 m/s2
gravity|9.80665 m/s2
gravitational constant|6.6743e-11 m³/(kg·s²)
planck constant|6.62607015e-34 J*s
planck's constant|6.62607015e-34 J*s
boltzmann constant|1.380649e-23 J/K
avogadro constant|6.02214076e23 /mol
avogadro number|6.02214076e23
avogadro's number|6.02214076e23
gas constant|8.314462618 J/(mol·K)
elementary charge|1.602176634e-19 coulomb
electron mass|9.1093837015e-31 kg
proton mass|1.67262192369e-27 kg
neutron mass|1.67492749804e-27 kg
earth mass|5.9722e24 kg
mass of earth|5.9722e24 kg
earth radius|6371 km
radius of earth|6371 km
solar mass|1.98847e30 kg
mass of the sun|1.98847e30 kg
absolute zero|-273.15 °C`

// True when one of these was named: then nothing else is tried, even if this gives no answer.
fn science(string query):(bool, answer_t) {
    var found = strings()
    var from = 0
    var i = 0
    for i <= query.len() {
        if i < query.len() && (query[i] | 32) >= 97 && (query[i] | 32) <= 122 {
            i += 1
            continue
        }
        if i - from > 2 && i - from < 14 {
            var w = str.lower(query[from..i])
            if one_of(w, ANCHORS) { found.push(w) }
        }
        i += 1
        from = i
    }
    if found.len() == 0 { return (false, answer_t{}) }
    if index_of(found, 'molar') >= 0 || index_of(found, 'molecular') >= 0 {
        var m = molar_mass(query)
        if m[0] { return m }
    }
    i = 0
    for i < found.len() {
        var at = 0
        for at < CONSTANTS.len() {
            var row = piece(CONSTANTS, &at, 10)
            var name = cell(row, 0)
            if find_word(name, found[i]) < 0 { continue }
            var k = find_word(query, name)
            if k >= 0 { return (true, with_constant(query, k, name, cell(row, 1))) }
        }
        i += 1
    }
    return (false, answer_t{})
}

// Where `w` first stands in `s`, in letters of any size; -1 when that is within a word.
fn find_word(string s, string w):int {
    var i = 0
    for i + w.len() <= s.len() {
        if str.lower(s[i..(i + w.len())]) == w {
            var end = i + w.len()
            return (i == 0 || !letter(before(s, i))) && (end == s.len() || !letter(code_at(s, end))) ? i : -1
        }
        i += 1
    }
    return -1
}

fn with_constant(string query, int at, string name, string literal):answer_t {
    var behind = query[(at + name.len())..query.len()]
    var rest = trim(str.cat(query[0..at], behind))
    var a = card(query, cased(name, TITLE), words.t('Value'))
    if rest.len() == 0 || str.lower(rest) == 'the' {
        var n = str.find(literal, ' ', 0)
        if n < 0 { n = literal.len() }
        var v = real(literal[0..n])
        a.number(v[1], literal[n..literal.len()])
        return a
    }
    var solved = again(str.cat3(query[0..at], literal, behind))
    if !solved.ok || solved.failed { return answer_t{} }
    solved.expression = a.expression
    solved.source = a.source
    return solved
}

// molar mass of C6H12O6; true when it was asked for.
fn molar_mass(string query):(bool, answer_t) {
    var none = answer_t{}
    var small = str.lower(query)
    var i = 0
    for i < 4 && !str.starts(small, cell('molar mass of |molar mass |molecular weight of |molecular mass of ', i)) {
        i += 1
    }
    var formula = ''
    if i < 4 {
        formula = query[cell('molar mass of |molar mass |molecular weight of |molecular mass of ', i).len()..query.len()]
    } else if str.ends(small, ' molar mass') {
        formula = query[0..(query.len() - 11)]
    } else {
        return (false, none)
    }
    formula = trim(formula)
    if formula.len() == 0 || count(formula) > 64 || str.starts(formula, 'of') { return (true, none) }
    f64 grams = mass_of(formula)
    if grams <= 0.0 { return (true, none) }
    var a = card(query, formula, words.t('Molar Mass'))
    a.number(libc.round(grams * 1000.0) / 1000.0, ' g/mol')
    a.chains = false
    return (true, a)
}

fn is_upper(int c):bool { return c >= 65 && c <= 90 }
fn is_lower(int c):bool { return c >= 97 && c <= 122 }

// 0 for what is no formula.
fn mass_of(string formula):f64 {
    var large = false
    var number = false
    var i = 0
    for i < formula.len() {
        large = large || is_upper(formula[i] as int)
        number = number || digit(formula[i] as int)
        i += 1
    }
    // In small letters it takes a digit, or water would be W, At and Er.
    if !large && !number { return 0.0 }
    var s = large ? formula : with_symbols(formula)
    // CuSO4·5H2O
    var parts = filled(replace(replace(replace(s, '·', '.'), '•', '.'), '*', '.'), 46)
    f64 sum = 0.0
    i = 0
    for i < parts.len() {
        var part = parts[i]
        var at = digits_end(part, 0)
        var times = real(part[0..at])
        f64 g = group_mass(part, &at, 0)
        if g <= 0.0 || at < part.len() { return 0.0 }
        sum += g * (times[0] ? times[1] : 1.0)
        i += 1
    }
    return sum
}

// Up to the end or a bracket that closes; 0 when something in it is wrong.
fn group_mass(string s, ptr<int> at, int depth):f64 {
    f64 sum = 0.0
    for depth < 8 && *at < s.len() {
        var c = s[*at] as int
        f64 part = 0.0
        if c == 40 || c == 91 {
            *at += 1
            part = group_mass(s, at, depth + 1)
            if part <= 0.0 || *at >= s.len() || (s[*at] != 41 && s[*at] != 93) { return 0.0 }
            *at += 1
        } else if is_upper(c) {
            var from = *at
            *at += 1
            if *at < s.len() && is_lower(s[*at] as int) { *at += 1 }
            var row = find(ATOMS, s[from..*at])
            if row < 0 { return 0.0 }
            part = number_in(ATOMS, row, 1)
        } else {
            return sum
        }
        var n = 0
        for *at < s.len() && digit(s[*at] as int) {
            if n >= 100000 { return 0.0 }
            n = n * 10 + (s[*at] as int) - 48
            *at += 1
        }
        sum += part * ((n > 1 ? n : 1) as f64)
    }
    return sum
}

// A formula in small letters with those of its symbols large, when there is one way only to read it: co2 could be CO₂ or Co₂.
fn with_symbols(string s):string {
    var o = str.buf()
    var i = 0
    for i < s.len() {
        var end = i
        for end < s.len() && is_lower(s[end] as int) {
            end += 1
        }
        if end == i {
            o.byte(s[i] as int)
            i += 1
            continue
        }
        // For each letter how many ways lead from there to the end, and how long the symbol there is.
        var ways = vec<int>.alloc(ar, 0, end - i + 1)
        var long = vec<int>.alloc(ar, 0, end - i + 1)
        ways[end - i] = 1
        var k = end - i - 1
        for k >= 0 {
            var n = 1
            for n < 3 && k + n <= end - i {
                if ways[k + n] > 0 && find(ATOMS, str.capital(s[(i + k)..(i + k + n)])) >= 0 {
                    ways[k] += ways[k + n]
                    long[k] = n
                }
                n += 1
            }
            if ways[k] > 2 { ways[k] = 2 }
            k -= 1
        }
        if ways[0] != 1 {
            o.b.deinit()
            return ''
        }
        k = 0
        for i + k < end {
            o.add(str.capital(s[(i + k)..(i + k + long[k])]))
            k += long[k]
        }
        i = end
    }
    return o.done()
}
