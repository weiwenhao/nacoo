// spoken.x: what else is asked in words: is 97 prime, 5 choose 3, $50/hr for 3 hours, c4 to hz, 1 cup of flour in grams
mod calc

import libc
import nacoo.src.str
import nacoo.src.words

// The first of the patterns a|b|c that fits, and which one that is.
#inline never
fn match_any(vec<token_t> t, string list, ptr<int> which):parts_t {
    var at = 0
    *which = -1
    for at <= list.len() {
        *which += 1
        var m = match_all(t, piece(list, &at, 124))
        if m.ok { return m }
    }
    return parts_t{}
}

fn spoken_math(vec<token_t> t, string query):answer_t {
    if !mentions(t, 'remainder|prime|clamp|root|to|choose|combination|combinations|permutation|permutations|logarithm|log|what|multiplier') { return answer_t{} }
    var a = remainder(t, query)
    if !a.ok { a = prime(t, query) }
    if !a.ok { a = clamp(t, query) }
    if !a.ok { a = nth_root(t, query) }
    if !a.ok { a = proportion(t, query) }
    if !a.ok { a = arrangements(t, query) }
    if !a.ok { a = logarithm(t, query) }
    if !a.ok { a = multiplier(t, query) }
    return a
}

fn remainder(vec<token_t> t, string query):answer_t {
    var m = match_all(t, 'remainder of _ / _')
    if !m.ok { return answer_t{} }
    var a = scalar(m.of(t, 0))
    var b = scalar(m.of(t, 1))
    if !a[0] || !b[0] || b[1] == 0.0 { return answer_t{} }
    return number_card(query, 'Remainder', libc.fmod(a[1], b[1]), '')
}

fn prime(vec<token_t> t, string query):answer_t {
    var which = 0
    var m = match_any(t, 'is _ a prime number|is _ a prime|is _ prime|is prime _', &which)
    if !m.ok { return answer_t{} }
    var v = scalar(m.of(t, 0))
    if !v[0] || v[1] < 0.0 || !is_whole(v[1]) || v[1] > EXACT { return answer_t{} }
    return text_card(query, 'Prime Number', is_prime(v[1] as int) ? 'true' : 'false')
}

// After Miller and Rabin; with these bases it is certain.
fn is_prime(int n):bool {
    [int;12] bases = [2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37]
    if n < 2 { return false }
    var odd = n - 1
    var twos = 0
    for odd % 2 == 0 {
        odd = odd / 2
        twos += 1
    }
    var i = 0
    for i < 12 {
        if n % bases[i] == 0 { return n == bases[i] }
        i += 1
    }
    i = 0
    for i < 12 {
        var x = 1
        var by = bases[i]
        var power = odd
        for power > 0 {
            if (power & 1) == 1 { x = times_in(x, by, n) }
            by = times_in(by, by, n)
            power = power >> 1
        }
        var k = 1
        for k < twos && x != 1 && x != n - 1 {
            x = times_in(x, x, n)
            // From here on it stays 1.
            if x == 1 { return false }
            k += 1
        }
        if x != 1 && x != n - 1 { return false }
        i += 1
    }
    return true
}

// a × b % n: the product is too large, but what it is beyond n times the quotient is right, one n more or less.
fn times_in(int a, int b, int n):int {
    var q = ((a as f64) * (b as f64) / (n as f64)) as int
    var rest = a * b - q * n
    for rest < 0 {
        rest += n
    }
    for rest >= n {
        rest -= n
    }
    return rest
}

fn clamp(vec<token_t> t, string query):answer_t {
    var none = answer_t{}
    if !t[0].says('clamp') { return none }
    var which = 0
    var m = match_any(t, 'clamp _ between _ and _|clamp _ from _ to _', &which)
    if !m.ok {
        if t.len() != 4 || !t[1].plain() || !t[2].plain() || !t[3].plain() { return none }
        var i = 0
        for i < 6 {
            m.ends[i] = 1 + (i + 1) / 2
            i += 1
        }
    }
    var low = m.of(t, 1)
    var high = m.of(t, 2)
    var span = value(both(high, MINUS, low))
    if !span.ok || span.amount < 0.0 { return none }
    var call = tokens()
    call.push(word('max'))
    call.push(sign(OPEN))
    put(&call, low)
    call.push(sign(COMMA))
    call.push(word('min'))
    call.push(sign(OPEN))
    put(&call, m.of(t, 0))
    call.push(sign(COMMA))
    put(&call, high)
    call.push(sign(CLOSE))
    call.push(sign(CLOSE))
    var v = value(call)
    return value_card(query, 'Clamped', &v)
}

// 5 root of 32; the parser reads root 5 of 32.
fn nth_root(vec<token_t> t, string query):answer_t {
    var none = answer_t{}
    var m = match_all(t, '_ root of _')
    if !m.ok { return none }
    var degree = scalar(m.of(t, 0))
    var v = scalar(m.of(t, 1))
    if !degree[0] || degree[1] < 2.0 || !is_whole(degree[1]) || !v[0] { return none }
    var r = call_two('root', v[1], degree[1])
    if !r[0] { return none }
    return number_card(query, 'Root', r[1], '')
}

// 6 km is to 600 km as what is to 8 kg
fn proportion(vec<token_t> t, string query):answer_t {
    var which = 0
    var m = match_any(t, '_ is to _ as what is to _|_ to _ as what to _|_ to _ is what to _', &which)
    var over = 1
    if !m.ok {
        m = match_any(t, '_ is to _ as _ is to what|_ to _ as _ to what|_ to _ is _ to what', &which)
        over = 0
    }
    if !m.ok { return answer_t{} }
    var v = value(both(both(m.of(t, 1 - over), TIMES, m.of(t, 2)), OVER, m.of(t, over)))
    return value_card(query, 'Proportion', &v)
}

// 5 choose 3, 3 combinations of 5
fn arrangements(vec<token_t> t, string query):answer_t {
    var none = answer_t{}
    var which = 0
    var m = match_any(t, '_ combinations of _|_ combination of _|_ permutations of _|_ permutation of _|_ choose _|_ combination _|_ permutation _', &which)
    if !m.ok { return none }
    var ordered = which == 2 || which == 3 || which == 6
    var n = scalar(m.of(t, which < 4 ? 1 : 0))
    var k = scalar(m.of(t, which < 4 ? 0 : 1))
    if !n[0] || !k[0] || !is_whole(n[1]) || !is_whole(k[1]) || k[1] < 0.0 || n[1] < k[1] || n[1] > 1.0e15 { return none }
    f64 steps = k[1]
    if !ordered && n[1] - k[1] < steps { steps = n[1] - k[1] }
    f64 out = 1.0
    f64 i = 0.0
    // Never more than the answer itself, up to a step.
    for i < steps {
        out *= n[1] - i
        if !ordered { out /= i + 1.0 }
        if !finite(out) { return none }
        i += 1.0
    }
    return number_card(query, ordered ? 'Permutations' : 'Combinations', ordered ? out : libc.round(out), '')
}

// First those that name the number before the base, then the others.
const LOGARITHMS = 'logarithm _ base _|logarithm of _ to base _|logarithm of _ with base _|_ is _ ^ what|_ is _ to what power|logarithm base _ of _|log base _ of _|logarithm _ of _|_ to what power is _|_ to what ^ is _|_ with what power is _|_ with what ^ is _'

fn logarithm(vec<token_t> t, string query):answer_t {
    if !mentions(t, 'logarithm|log|what') { return answer_t{} }
    var i = 0
    for i < 12 {
        var m = match_all(t, cell(LOGARITHMS, i))
        if m.ok {
            var v = scalar(m.of(t, i < 5 ? 0 : 1))
            var base = scalar(m.of(t, i < 5 ? 1 : 0))
            var r = call_two('log', v[1], base[1])
            if v[0] && base[0] && r[0] && finite(r[1]) { return number_card(query, 'Logarithm', r[1], '') }
        }
        i += 1
    }
    return answer_t{}
}

// 5 as multiplier of 1, 10 to 20 as multiplier
fn multiplier(vec<token_t> t, string query):answer_t {
    if !mentions(t, 'multiplier') { return answer_t{} }
    var i = 0
    for i < 12 {
        var lead = cell('as multiplier|as a multiplier|is what multiplier', i / 4)
        var how = i % 4
        var m = how < 3 ? match_all(t, str.cat(str.cat3('_ ', lead, ' '), cell('of _|on _|off _', how))) : match_all(t, str.cat('_ to _ ', lead))
        if m.ok {
            var r = how < 3 ? ratio(m.of(t, 0), m.of(t, 1)) : ratio(m.of(t, 1), m.of(t, 0))
            f64 v = r[1]
            if how == 1 { v -= 1.0 }
            if how == 2 { v = 1.0 - v }
            if r[0] { return times_card(query, v) }
        }
        i += 1
    }
    return answer_t{}
}

// --- rates ------------------------------------------------------------------------------------------------------------------

fn value_t.is_rate(*self):bool { return self.ok && self.unit != null && self.unit.made && self.unit.dim.of[D_TIME] < 0.0 }

fn rate_phrase(vec<token_t> t, string query):answer_t {
    if !mentions(t, 'for|at|is|as') { return answer_t{} }
    var a = transfer(t, query)
    if !a.ok { a = playback(t, query) }
    if !a.ok { a = per_unit(t, query) }
    if a.ok { return a }
    // $50/hr for 3 hours
    var m = match_all(t, '_ for _')
    if !m.ok { return a }
    var rate = value(m.of(t, 0))
    var time = value(m.of(t, 1))
    if !rate.is_rate() || !time.is_kind(TIME) { return a }
    var v = value(both(m.of(t, 0), TIMES, m.of(t, 1)))
    return value_card(query, 'Total', &v)
}

// download 20 GB at 10 MB/s
fn transfer(vec<token_t> t, string query):answer_t {
    var none = answer_t{}
    if t[0].kind != WORD || !one_of(t[0].name, 'download|downloading|upload|uploading|transfer|transferring|send|sending') { return none }
    var rest = t[1..t.len()]
    var m = match_all(rest, '_ at _')
    if !m.ok { return none }
    var v = value(both(m.of(rest, 0), OVER, m.of(rest, 1)))
    if !v.is_kind(TIME) { return none }
    f64 seconds = v.amount * v.unit.factor
    if !finite(seconds) || seconds < 0.0 { return none }
    var a = text_card(query, 'Duration', timespan(seconds))
    a.chains = true
    return a
}

// 1 hour at 1.5x speed; time saved on 1 hour at 2x
fn playback(vec<token_t> t, string query):answer_t {
    var none = answer_t{}
    var at = t.len() - 1
    for at >= 0 && !t[at].says('at') {
        at -= 1
    }
    var n = t.len()
    if at >= 0 && t[n - 1].says('speed') { n -= 1 }
    if at < 0 || n != at + 3 || !t[at + 1].plain() || t[at + 1].value <= 0.0 || !(t[at + 2].says('x') || t[at + 2].kind == TIMES) { return none }
    f64 speed = t[at + 1].value
    var from = 0
    var saved = at > 1 && words_at(t, 0, 'time saved')
    if saved {
        from = 2
        if at > 2 && (t[2].says('for') || t[2].says('on')) { from = 3 }
    }
    var v = value(t[from..at])
    if !v.is_kind(TIME) { return none }
    v.amount *= saved ? 1.0 - 1.0 / speed : 1.0 / speed
    return value_card(query, saved ? 'Time Saved' : 'Duration', &v)
}

// $100,000/year is how much per month
fn per_unit(vec<token_t> t, string query):answer_t {
    var none = answer_t{}
    var which = 0
    var m = match_any(t, '_ is what / _|_ is how much / _|_ as / _', &which)
    if !m.ok { return none }
    var one = m.of(t, 1)
    if one.len() != 1 || one[0].kind != WORD { return none }
    var per = unit(one[0].name)
    if per == null || per.kind != TIME { return none }
    var rate = value(m.of(t, 0))
    if !rate.is_rate() { return none }
    var v = value(both(m.of(t, 0), TIMES, one))
    var a = value_card(query, 'Rate', &v)
    var behind = str.cat('/', per.symbol)
    a.shown = str.cat(a.shown, behind)
    a.copied = str.cat(a.copied, behind)
    a.chains = false
    return a
}

// --- pitch ------------------------------------------------------------------------------------------------------------------

// 440 hz to pitch is A4, c4 to hz 261.6 Hz
fn pitch(vec<token_t> t, string query):answer_t {
    var none = answer_t{}
    var n = t.len()
    if n < 3 || !t[n - 2].joins() || t[n - 1].kind != WORD { return none }
    if one_of(t[n - 1].name, 'pitch|note') {
        var v = value(t[0..(n - 2)])
        if !v.is_kind(FREQUENCY) { return none }
        f64 key = libc.round(69.0 + 12.0 * libc.log2(v.amount * v.unit.factor / 440.0))
        if !(key >= 0.0 && key <= 127.0) { return none }
        var k = key as int
        return text_card(query, 'Pitch', str.cat(cell('C|C#|D|D#|E|F|F#|G|G#|A|A#|B', k % 12), str.of(k / 12 - 1)))
    }
    if n != 3 || t[0].kind != WORD { return none }
    var to = unit(t[2].name)
    var name = lower(t[0].name)
    if to == null || to.kind != FREQUENCY || name.len() < 2 { return none }
    var step = str.find('c d ef g a b', name[0..1], 0)
    if step < 0 || name[0] == 32 { return none }
    var from = 1
    if name[1] == 98 && name.len() > 2 {
        step -= 1
        from = 2
    }
    var octave = whole(name[from..name.len()])
    var key = (octave[1] + 1) * 12 + step
    if !octave[0] || octave[1] < -1 || octave[1] > 9 || key < 0 || key > 127 { return none }
    var v = value_t{ok: true, amount: 440.0 * libc.pow(2.0, ((key - 69) as f64) / 12.0) / to.factor, unit: to}
    var a = value_card(query, '', &v)
    a.target = to.name
    return a
}

// --- cooking ----------------------------------------------------------------------------------------------------------------

const CUP = 236.5882365

// The row in #cups of what stands at the end of `t`, the longest name first, and where that begins; -1 for none.
fn ingredient(vec<token_t> t):(int, int) {
    var n = t.len() < 3 ? t.len() : 3
    for n > 0 {
        var name = strings()
        var i = t.len() - n
        for i < t.len() && t[i].kind == WORD {
            name.push(t[i].name)
            i += 1
        }
        if i == t.len() {
            var row = find(CUPS, join(name, ' '))
            if row >= 0 { return (row, t.len() - n) }
        }
        n -= 1
    }
    return (-1, 0)
}

// density of honey; 1 cup of flour in grams
fn substance(vec<token_t> t, string query):answer_t {
    var none = answer_t{}
    var n = t.len()
    var of = n > 2 && words_at(t, 0, 'density of')
    if of || (n > 1 && t[n - 1].says('density')) {
        var what = ingredient(of ? t[2..n] : t[0..(n - 1)])
        if what[0] >= 0 && what[1] == 0 {
            var a = card(query, cased(field(CUPS, what[0], 0), TITLE), words.t('Density'))
            a.text(str.cat(display(number_in(CUPS, what[0], 1) / CUP), ' g/cm³'))
            a.chains = false
            return a
        }
    }
    if n < 4 || t[n - 1].kind != WORD || !t[n - 2].joins() { return none }
    var to = unit_of(t[n - 1].name)
    if to == null { return none }
    var what = ingredient(t[0..(n - 2)])
    if what[0] < 0 { return none }
    var end = what[1]
    if end > 0 && t[end - 1].says('of') { end -= 1 }
    var v = value(t[0..end])
    if !v.ok || v.unit == null { return none }
    var from = v.unit
    f64 density = number_in(CUPS, what[0], 1) / CUP
    f64 out = 0.0
    if from.kind == VOLUME && to.kind == WEIGHT {
        out = v.amount * from.factor * 1000000.0 * density / 1000.0 / to.factor
    } else if from.kind == WEIGHT && to.kind == VOLUME {
        out = v.amount * from.factor * 1000.0 / density / 1000000.0 / to.factor
    } else if from.kind == to.kind && (from.kind == VOLUME || from.kind == WEIGHT) {
        out = change_unit(v.amount, from, to)
    } else {
        return none
    }
    if !finite(out) { return none }
    var name = field(CUPS, what[0], 0)
    var a = card(str.cat(str.cat3(display(v.amount), ' ', from.symbol), str.cat(' ', name)), cased(name, TITLE), to.name)
    var there = value_t{ok: true, amount: out, unit: to}
    a.quantity(&there)
    return a
}

// --- pixels -----------------------------------------------------------------------------------------------------------------

// 3000 px to inches at 300 ppi; ppi of 27 inch display at 3840x2160
fn pixel_density(vec<token_t> t, string query):answer_t {
    var none = answer_t{}
    var n = t.len()
    var at = n - 1
    for at >= 0 && !(t[at].says('at') || t[at].says('with')) {
        at -= 1
    }
    if at < 1 { return none }
    if at > 2 && t[at - 2].joins() && t[at - 1].kind == WORD {
        var density = value(t[(at + 1)..n])
        var from = value(t[0..(at - 2)])
        if density.is_kind(DENSITY) && (from.is_kind(PIXELS) || from.is_kind(LENGTH)) {
            var all = both(t[0..(at - 2)], from.is_kind(PIXELS) ? OVER : TIMES, t[(at + 1)..n])
            put(&all, t[(at - 2)..at])
            var a = quantity(all, query, false)
            if a.ok { return a }
        }
    }
    if at < 3 || !(t[0].says('ppi') || t[0].says('density')) || !t[1].says('of') || n != at + 4 { return none }
    if !t[at + 1].plain() || !(t[at + 2].kind == TIMES || t[at + 2].says('x')) || !t[at + 3].plain() { return none }
    var end = at
    if t[end - 1].kind == WORD && one_of(t[end - 1].name, 'display|screen|monitor|device') { end -= 1 }
    var size = value(t[2..end])
    if !size.ok || size.percent || !(size.is_number() || size.is_kind(LENGTH)) { return none }
    f64 inches = size.amount
    if size.unit != null { inches = size.amount * size.unit.factor / unit('in').factor }
    f64 w = t[at + 1].value
    f64 h = t[at + 3].value
    if inches <= 0.0 { return none }
    var v = value_t{ok: true, amount: libc.sqrt(w * w + h * h) / inches, unit: unit('ppi')}
    var a = value_card(query, '', &v)
    a.target = v.unit.name
    return a
}

// --- text -------------------------------------------------------------------------------------------------------------------

// The bytes of the quote that stands at `i`, 0 when there is none.
fn quote_at(string s, int i):int {
    if s[i] == 34 { return 1 }
    return i + 2 < s.len() && s[i] == 0xe2 && s[i + 1] == 0x80 && (s[i + 2] == 0x9c || s[i + 2] == 0x9d) ? 3 : 0
}

// "hello" in uppercase, length of "hello", first 2 words of "one two three"
fn quoted(string query):answer_t {
    var none = answer_t{}
    var open = -1
    var close = -1
    var i = 0
    for i < query.len() {
        if quote_at(query, i) > 0 {
            if open < 0 { open = i }
            close = i
        }
        i += 1
    }
    if close <= open { return none }
    var text = query[(open + quote_at(query, open))..close]
    var w = words_of(lower(query[0..open]))
    var behind = words_of(lower(query[(close + quote_at(query, close))..query.len()]))
    var n = w.len()
    if n > 0 && one_of(w[n - 1], 'of|in') { n -= 1 }
    if n == 0 && behind.len() > 0 && one_of(behind[0], 'to|in|as') {
        w = behind[1..behind.len()]
        n = w.len()
    } else if behind.len() > 0 {
        return none
    }
    w = w[0..n]
    var a = card(query, words.t('Text'), words.t('Result'))
    a.chains = false
    var ask = nth(join(w, ' '), 'length|len|count|character count|characters|chars|letters|count characters|word count|words|count words|uppercase|upper case|upper|caps|lowercase|lower case|lower|capitalize|capitalized|title case|reverse|reversed|trim|trimmed')
    if ask < 0 {
        if n != 3 || !one_of(w[0], 'first|last') { return none }
        var k = whole(w[1])
        if !k[0] || k[1] < 0 { return none }
        var first = w[0] == 'first'
        if one_of(w[2], 'characters|character|chars|char|letters') {
            var skip = first ? 0 : count(text) - k[1]
            var from = 0
            for skip > 0 {
                from = after(text, from)
                skip -= 1
            }
            var to = from
            var left = k[1]
            for left > 0 && to < text.len() {
                to = after(text, to)
                left -= 1
            }
            a.text(text[from..to])
        } else if one_of(w[2], 'words|word') {
            var all = words_of(text)
            var some = k[1] < all.len() ? k[1] : all.len()
            a.text(join(first ? all[0..some] : all[(all.len() - some)..all.len()], ' '))
        } else {
            return none
        }
    } else if ask < 11 {
        a.target = words.t(ask < 8 ? 'Characters' : 'Words')
        a.number((ask < 8 ? count(text) : words_of(text).len()) as f64, '')
        a.chains = true
    } else if ask < 21 {
        a.text(cased(text, ask < 15 ? UPPER : (ask < 18 ? LOWER : TITLE)))
    } else if ask < 23 {
        a.text(reversed(text))
    } else {
        a.text(trim(text))
    }
    if a.shown.len() == 0 { return none }
    return a
}

fn reversed(string s):string {
    var o = str.buf()
    var starts = vec<int>.alloc(ar, 0, 0)
    var i = 0
    for i < s.len() {
        starts.push(i)
        i = after(s, i)
    }
    i = starts.len() - 1
    for i >= 0 {
        o.add(s[starts[i]..after(s, starts[i])])
        i -= 1
    }
    return o.done()
}
