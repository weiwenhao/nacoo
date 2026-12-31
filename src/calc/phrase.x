// phrase.x: sums that are asked in words: 20% off 50, split 85 between 3, average of 1, 2 and 3
mod calc

import libc
import nacoo.src.str
import nacoo.src.words

// Those that come after everything else.
fn phrases(vec<token_t> t, string query):answer_t {
    var a = percent(t, query)
    if !a.ok { a = rounding(t, query) }
    if !a.ok { a = finance(t, query) }
    if !a.ok { a = growth(t, query) }
    if !a.ok { a = spoken_math(t, query) }
    if !a.ok { a = statistics(t, query) }
    if !a.ok { a = rate_phrase(t, query) }
    if !a.ok { a = substance(t, query) }
    if !a.ok { a = pixel_density(t, query) }
    if !a.ok { a = pitch(t, query) }
    return a
}

// The last field but `n` of a row, as a number.
fn ratio(vec<token_t> a, vec<token_t> b):(bool, f64) { return scalar(both(a, OVER, b)) }

// --- percent ----------------------------------------------------------------------------------------------------------------

const TAXES = 'tax|vat|gst'

// A pattern, what the answer is called, which part keeps its unit, and what the percentage in the other one makes of it.
const SCALED = `_ % tip on _|Tip|1|part
_ % tip of _|Tip|1|part
_ % off _|Discounted|1|less
_ % off of _|Discounted|1|less
take _ % off _|Discounted|1|less
_ % of _|Result|1|part
_ % from _|Result|1|part
_ % on _|Increased|1|more
_ is _ % of what|Total|0|of
_ is _ % off what|Total|0|off
_ is _ % on what|Total|0|on
_ % of what is _|Total|1|of
_ % off what is _|Total|1|off
_ % on what is _|Total|1|on
_ % tax in _|Tax|1|in
_ % vat in _|Tax|1|in
_ % gst in _|Tax|1|in
_ % increase from _|Increased|1|more
_ % decrease from _|Decreased|1|less
_ % increase on _|Increased|1|more
_ % decrease on _|Decreased|1|less
_ % increase of _|Increased|1|more
_ % decrease of _|Decreased|1|less`

// A pattern, what the answer is called, and how it comes from the two parts a and b: a of b, b of a, with 100 taken off.
const SHARES = `_ as % of _|Percentage|a/b
_ as a % of _|Percentage|a/b
_ is what % of _|Percentage|a/b
_ is what % off _|Percent Change|100-a/b
_ is what % on _|Percent Change|a/b-100
_ to _ is what %|Percent Change|b/a-100
_ to _ as %|Percent Change|b/a-100
what % is _ of _|Percentage|a/b
_ is % of _|Percentage|a/b
_ is what % _|Percentage|a/b
_ as % _|Percentage|a/b
_ is what % with _|Percentage|a/(a+b)
_ as % with _|Percentage|a/(a+b)
_ out of _|Percentage|a/b
_ as discount off _|Percent Change|100-a/b
_ is what discount off _|Percent Change|100-a/b
% change from _ to _|Percent Change|b/a-100
% increase from _ to _|Percent Change|b/a-100
% decrease from _ to _|Percent Change|b/a-100
what % change is _ to _|Percent Change|b/a-100
_ as % after adding _|Percent Change|b/(a-b)
_ as % after _|Percent Change|b/(a-b)
_ is what % after adding _|Percent Change|b/(a-b)
_ is what % after _|Percent Change|b/(a-b)
_ as %|Percentage|a
_ is what %|Percentage|a`

fn percent(vec<token_t> all, string query):answer_t {
    var t = without_comment(all)
    var target = ''
    var v = scaled(t, &target)
    if !v.ok { v = proportion_amount(t, &target) }
    if !v.ok { v = with_tax(t, &target) }
    if v.ok { return value_card(query, target, &v) }
    var s = percentage(t, &target)
    if !s[0] { s = proportion_percent(t, &target) }
    if s[0] { return number_card(query, target, s[1], '%') }
    return ratio_of(t, query)
}

// Words that only say what a percentage is for are left out: 20% discount off 100.
fn without_comment(vec<token_t> all):vec<token_t> {
    var t = tokens()
    var i = 0
    var taxed = false
    for i < all.len() {
        if !taxed && all[i].says('sales') {
            taxed = true
            if i + 1 < all.len() && all[i + 1].says('tax') {
                i += 1
                continue
            }
        }
        t.push(all[i])
        i += 1
    }
    var p = token_at(t, PERCENT)
    if p < 0 || p + 2 >= t.len() || t[p + 1].kind != WORD || t[p + 2].kind != WORD { return t }
    var name = t[p + 1].name
    var next = t[p + 2].name
    // A tip is the tip alone, and a tax in a price is part of it.
    if one_of(name, 'tip|of|on|off|is|what|with|change|increase|decrease|after') || is_unit(name) || find(MONEY, name) >= 0 { return t }
    if !one_of(next, 'of|on|off|in') || (next == 'in' && one_of(name, TAXES)) { return t }
    var out = tokens()
    put(&out, t[0..(p + 1)])
    put(&out, t[(p + 2)..t.len()])
    return out
}

fn scaled(vec<token_t> t, ptr<string> target):value_t {
    if token_at(t, PERCENT) < 0 { return value_t{} }
    var at = 0
    for at < SCALED.len() {
        var row = piece(SCALED, &at, 10)
        var m = match_all(t, cell(row, 0))
        if !m.ok { continue }
        var which = str.number(cell(row, 2))
        var v = value(m.of(t, which))
        var p = scalar(m.of(t, 1 - which))
        if !v.ok || v.percent || !p[0] { continue }
        f64 x = p[1]
        f64 by = match cell(row, 3) {
            'part' -> x / 100.0
            'less' -> 1.0 - x / 100.0
            'more' -> 1.0 + x / 100.0
            'of' -> 100.0 / x
            'off' -> 1.0 / (1.0 - x / 100.0)
            'on' -> 1.0 / (1.0 + x / 100.0)
            _ -> x / (100.0 + x)
        }
        *target = cell(row, 1)
        return v.like(v.amount * by)
    }
    return value_t{}
}

// 100 + 20% tax
fn with_tax(vec<token_t> t, ptr<string> target):value_t {
    var n = t.len()
    if n < 4 || t[n - 1].kind != WORD || !one_of(t[n - 1].name, TAXES) || t[n - 2].kind != PERCENT { return value_t{} }
    var v = value(t[0..(n - 1)])
    if v.percent { v.ok = false }
    *target = 'Total'
    return v
}

// How much of `b` `a` is, in percent; units of one kind go away.
fn share_of(vec<token_t> a, vec<token_t> b):(bool, f64) {
    var r = ratio(a, b)
    return (r[0], r[1] * 100.0)
}

fn percentage(vec<token_t> t, ptr<string> target):(bool, f64) {
    if token_at(t, PERCENT) < 0 && !mentions(t, 'out|discount') { return (false, 0.0) }
    var at = 0
    for at < SHARES.len() {
        var row = piece(SHARES, &at, 10)
        var m = match_all(t, cell(row, 0))
        if !m.ok { continue }
        *target = cell(row, 1)
        var how = cell(row, 2)
        var a = m.of(t, 0)
        if how == 'a' {
            var v = scalar(a)
            if v[0] && finite(v[1] * 100.0) { return (true, v[1] * 100.0) }
            continue
        }
        var b = m.of(t, 1)
        var s = match how {
            'a/(a+b)' -> share_of(a, both(a, PLUS, b))
            'b/(a-b)' -> share_of(b, both(a, MINUS, b))
            'b/a-100' -> share_of(b, a)
            _ -> share_of(a, b)
        }
        f64 v = s[1]
        if how == '100-a/b' { v = 100.0 - v }
        if str.ends(how, '-100') { v = v - 100.0 }
        if s[0] && finite(v) { return (true, v) }
    }
    return (false, 0.0)
}

// 30 is 20%, what is 50%: the parts in the order 30, 20, 50. Commas and a leading `if` say nothing.
fn proportion_parts(vec<token_t> all, ptr<vec<token_t>> t, bool of_percent):parts_t {
    var i = 0
    if all[0].says('if') { i = 1 }
    for i < all.len() {
        if all[i].kind != COMMA { t.push(all[i]) }
        i += 1
    }
    var m = match_all(*t, of_percent ? '_ is _ % what is _ %' : '_ is _ % what is _')
    if m.ok { return m }
    m = match_all(*t, of_percent ? '_ % is _ what is _ %' : '_ % is _ what is _')
    var a = m.ends[0]
    var b = m.ends[1]
    m.ends[0] = m.ends[2]
    m.ends[1] = m.ends[3]
    m.ends[2] = a
    m.ends[3] = b
    return m
}

fn proportion_amount(vec<token_t> all, ptr<string> target):value_t {
    var t = tokens()
    var m = proportion_parts(all, &t, true)
    if !m.ok { return value_t{} }
    var v = value(m.of(t, 0))
    var given = scalar(m.of(t, 1))
    var asked = scalar(m.of(t, 2))
    if !v.ok || v.percent || !given[0] || given[1] == 0.0 || !asked[0] { return value_t{} }
    *target = 'Proportion'
    return v.like(v.amount * (asked[1] / given[1]))
}

fn proportion_percent(vec<token_t> all, ptr<string> target):(bool, f64) {
    var t = tokens()
    var m = proportion_parts(all, &t, false)
    if !m.ok { return (false, 0.0) }
    var s = share_of(m.of(t, 2), m.of(t, 0))
    var given = scalar(m.of(t, 1))
    f64 v = s[1] / 100.0 * given[1]
    *target = 'Percentage'
    return (s[0] && given[0] && finite(v), v)
}

// ratio of 16 to 9, of whole numbers
fn ratio_of(vec<token_t> t, string query):answer_t {
    var none = answer_t{}
    if t.len() < 5 || !words_at(t, 0, 'ratio of') { return none }
    var to = 0
    for to < t.len() && !t[to].says('to') {
        to += 1
    }
    if to < 2 || to >= t.len() { return none }
    var a = scalar(t[2..to])
    var b = scalar(t[(to + 1)..t.len()])
    if !a[0] || !b[0] || !is_whole(a[1]) || !is_whole(b[1]) || libc.fabs(a[1]) > 1.0e15 || libc.fabs(b[1]) > 1.0e15 { return none }
    f64 by = common(libc.fabs(a[1]) as int, libc.fabs(b[1]) as int) as f64
    if by == 0.0 { return none }
    return text_card(query, 'Ratio', str.cat3(display(a[1] / by), ' : ', display(b[1] / by)))
}

// --- shares -----------------------------------------------------------------------------------------------------------------

const HEADS = 'people|persons|person|ways|way|guests|friends|diners'
const JOINTS = 'between|among|by|into|in'

// split 85 between 3; 85 + 20% split 3 ways; 120 / 4 people
fn share(string query):answer_t {
    var none = answer_t{}
    if count(query) > 128 { return none }
    var w = words_of(query)
    var n = w.len()
    if n < 3 { return none }
    var small = words_of(lower(query))
    // The words of the amount, and where the number of heads stands.
    var from = 0
    var end = 0
    var at = n - 2
    var last = one_of(small[n - 1], HEADS)
    if small[0] == 'split' {
        end = 2
        for end < n && !one_of(small[end], JOINTS) {
            end += 1
        }
        if end < n {
            from = 1
            at = end + 1
        } else {
            end = 0
        }
    }
    if end == 0 {
        end = 1
        for end < n && !one_of(small[end], 'split|between|among') {
            end += 1
        }
        at = end + 1
        if at < n && one_of(small[at], JOINTS) { at += 1 }
        if end >= n {
            var heads = whole(small[n - 2])
            if !last || !heads[0] || !one_of(small[n - 3], '/|÷') { return none }
            end = n - 3
            at = n - 2
        }
    }
    if end <= from || at != (last ? n - 2 : n - 1) { return none }
    var heads = whole(small[at])
    if !heads[0] || heads[1] < 1 || heads[1] > 10000 { return none }

    var amount = join(w[from..end], ' ')
    var t = tokenize(amount)
    if t.len() == 0 { return none }
    var a = card(join(w, ' '), words.t('Expression'), words.t('Per Person'))
    var target = ''
    var v = scaled(without_comment(t), &target)
    if v.ok {
        v.amount /= heads[1] as f64
        a.quantity(&v)
        return a
    }
    // Before it is rounded, and before a `to`.
    var to = target_of(t, 0, t.len())
    var before = to.ok ? to.at : t.len()
    var all = tokens()
    wrap(&all, t[0..before])
    all.push(sign(OVER))
    all.push(figure(heads[1] as f64))
    put(&all, t[before..t.len()])
    var each = quantity(all, amount, true)
    if !each.ok || each.failed || !each.chains { return none }
    each.expression = a.expression
    each.target = a.target
    return each
}

// --- rounding, fractions and other ways to write a number -------------------------------------------------------------------

// Else to the nearest.
const UP = 1
const DOWN = 2

// round 3.14159 to 2 dp; 17 to the nearest 5
fn rounding(vec<token_t> t, string query):answer_t {
    if !mentions(t, 'round|rounded|nearest|dp|decimal|decimals|digit|digits|places|fraction|frac|improper|mixed') { return answer_t{} }
    var a = fraction(t, query)
    if a.ok { return a }
    var v = rounded(t)
    return value_card(query, 'Rounded', &v)
}

// up or down at `*at`, which goes on behind it; -1 for neither.
fn direction(vec<token_t> t, ptr<int> at):int {
    if *at >= t.len() || t[*at].kind != WORD { return -1 }
    var n = nth(t[*at].name, 'up|down')
    if n < 0 { return -1 }
    *at += 1
    return n + 1
}

fn rounded(vec<token_t> t):value_t {
    var none = value_t{}
    var at = 0
    var way = -1
    var leads = t[0].says('round')
    if leads {
        at = 1
        way = direction(t, &at)
    }
    var end = at
    for end < t.len() && !(t[end].kind == WORD && one_of(t[end].name, leads ? 'rounded|to|up|down' : 'rounded|to')) {
        end += 1
    }
    if end >= t.len() { return none }
    var v = value(t[at..end])
    if !v.ok || v.percent { return none }
    at = end
    var named = t[at].says('rounded')
    if named || (leads && !t[at].says('to')) {
        if way >= 0 { return none }
        if named { at += 1 }
        way = direction(t, &at)
    }
    if at >= t.len() {
        if way < 0 && !named { return none }
        return v.like(rounded_to(v.amount, 1.0, way))
    }
    if !t[at].says('to') { return none }
    return precision(&v, t[(at + 1)..t.len()], way)
}

fn rounded_to(f64 v, f64 step, int way):f64 { return by_way(v / step, way) * step }

fn by_way(f64 v, int way):f64 {
    if way == UP { return libc.ceil(v) }
    if way == DOWN { return libc.floor(v) }
    return libc.round(v)
}

// the nearest 5, next 10, nearest 8th, 2 dp; a 10 alone is a step only behind `up` or `down`.
fn precision(ptr<value_t> v, vec<token_t> all, int before):value_t {
    var none = value_t{}
    var way = before
    var t = all
    if t.len() > 0 && t[0].says('the') { t = t[1..t.len()] }
    if t.len() == 0 { return none }
    var n = t[0].kind == WORD ? nth(t[0].name, 'nearest|next|last') : -1
    if n < 0 {
        if way >= 0 {
            var step = scalar(t)
            if step[0] && step[1] > 0.0 { return v.like(rounded_to(v.amount, step[1], way)) }
        }
        if !t[0].plain() || !is_whole(t[0].value) || t[0].value < 0.0 || t[0].value > 15.0 { return none }
        var i = 0
        for i < 10 && !(words_at(t, 1, cell(PLACE_WORDS, i)) && t.len() == words_of(cell(PLACE_WORDS, i)).len() + 1) {
            i += 1
        }
        if i == 10 { return none }
        f64 scale = libc.pow(10.0, t[0].value)
        return v.like(by_way(v.amount * scale, way) / scale)
    }
    if n > 0 {
        if way >= 0 && way != n { return none }
        way = n
    }
    t = t[1..t.len()]
    if t.len() == 1 && t[0].kind == WORD {
        var i = nth(t[0].name, 'ten|hundred|thousand|million|half|third|quarter|tenth|hundredth|thousandth')
        [f64;10] steps = [10.0, 100.0, 1000.0, 1000000.0, 0.5, 0.3333333333333333, 0.25, 0.1, 0.01, 0.001]
        if i >= 0 { return v.like(rounded_to(v.amount, steps[i], way)) }
    }
    if t.len() == 2 && t[0].plain() && t[0].value >= 2.0 && t[1].kind == WORD && one_of(t[1].name, 'st|nd|rd|th') { return v.like(rounded_to(v.amount, 1.0 / t[0].value, way)) }
    var step = scalar(t)
    if !step[0] || step[1] <= 0.0 { return none }
    return v.like(rounded_to(v.amount, step[1], way))
}

const PLACE_WORDS = 'dp|digit|digits|decimal|decimals|places|decimal places|decimal place|decimal point|decimal points'

// 0.75 as a fraction; 1.75 as mixed
fn fraction(vec<token_t> t, string query):answer_t {
    var none = answer_t{}
    var mixed = mentions(t, 'mixed')
    var names = mixed ? 'mixed|mixed number|a mixed number|mixed fraction|a mixed fraction' : 'fraction|a fraction|frac|improper|improper fraction|an improper fraction'
    var m = parts_t{}
    var i = 0
    for i < 18 && !m.ok {
        var name = cell(names, i % 6)
        if name.len() > 0 { m = match_all(t, str.cat(str.cat3('_ ', cell('as|to|in', i / 6), ' '), name)) }
        i += 1
    }
    if !m.ok { return none }
    var v = scalar(m.of(t, 0))
    if !v[0] { return none }
    var f = simplest(libc.fabs(v[1]))
    if f[1] == 0 { return none }
    var over = f[0]
    var under = f[1]
    var o = str.buf()
    if v[1] < 0.0 && over > 0 { o.byte(45) }
    if mixed && under > 1 && over > under {
        o.num(over / under)
        o.byte(32)
        over = over % under
    }
    o.num(over)
    if under > 1 {
        o.byte(47)
        o.num(under)
    }
    var a = phrase(query, 'Fraction')
    a.text(o.done())
    return a
}

// The fraction that comes within a billionth of `v`, by its continued fraction; 0 below for none that can be read.
fn simplest(f64 v):(int, int) {
    if !(v < 1000000000.0) { return (0, 0) }
    f64 above = 1.0
    f64 above_last = 0.0
    f64 below = 0.0
    f64 below_last = 1.0
    f64 rest = v
    var i = 0
    for i < 32 {
        f64 n = libc.floor(rest)
        f64 x = n * above + above_last
        above_last = above
        above = x
        x = n * below + below_last
        below_last = below
        below = x
        if below > 10000.0 { return (0, 0) }
        if libc.fabs(above / below - v) <= 0.000000001 * (v > 1.0 ? v : 1.0) { return (above as int, below as int) }
        rest = 1.0 / (rest - n)
        if !finite(rest) { return (0, 0) }
        i += 1
    }
    return (0, 0)
}

// 1234567 to sci, 51.4772° to dms, 5400 s to hms
fn number_form(vec<token_t> t, string query):answer_t {
    var none = answer_t{}
    var n = t.len()
    if n < 3 || t[n - 1].kind != WORD { return none }
    var form = nth(t[n - 1].name, 'notation|not|scientific|sci|dms|hms|laptime|time|multiplier|multiple|number|num')
    if form < 0 { return none }
    // Two words or one.
    var at = n - 2
    if (form == 0 && t[n - 2].says('scientific')) || (form == 1 && t[n - 2].says('sci')) || (form == 7 && t[n - 2].says('lap')) { at = n - 3 } else if form < 2 || form == 7 { return none }
    if form == 10 && t[n - 2].says('plain') { at = n - 3 }
    if at < 1 || !t[at].joins() { return none }
    var v = value(t[0..at])
    if !v.ok { return none }
    if form < 4 || form > 7 {
        if form < 4 {
            if !v.is_number() { return none }
            var a = phrase(query, 'Scientific')
            a.text(scientific(v.effective()))
            return a
        }
        if !v.is_number() { return none }
        if form < 10 { return times_card(query, v.effective()) }
        return number_card(query, 'Result', v.effective(), '')
    }
    if form == 4 {
        f64 degrees = v.effective()
        if v.is_kind(ANGLE) { degrees = v.amount * v.unit.factor / unit('deg').factor } else if !v.is_number() { return none }
        return text_card(query, 'Degrees, Minutes, Seconds', sixtieths(degrees, '° ', '′ ', '″'))
    }
    if !v.is_kind(TIME) { return none }
    f64 seconds = v.amount * v.unit.factor
    if form == 5 { return text_card(query, 'Hours, Minutes, Seconds', sixtieths(seconds / unit('hr').factor, 'h ', 'm ', 's')) }
    if seconds < 0.0 { return none }
    return text_card(query, 'Lap Time', lap(seconds))
}

fn times_card(string query, f64 v):answer_t {
    var a = number_card(query, 'Multiplier', v, 'x')
    a.chains = false
    return a
}

fn scientific(f64 v):string {
    if v == 0.0 { return '0e0' }
    var power = libc.floor(libc.log10(libc.fabs(v))) as int
    var s = without_zeros(fixed(v / libc.pow(10.0, power as f64), 9))
    if s[s.len() - 1] == 46 { s = s[0..(s.len() - 1)] }
    // 9.9999999999 is 1e1. The zeros of 10 are gone, but then it has a point.
    if s == '10' || s == '-10' {
        s = s[0..(s.len() - 1)]
        power += 1
    }
    return str.cat3(s, 'e', str.of(power))
}

fn lap(f64 seconds):string {
    f64 all = libc.round(seconds * 1000.0)
    var whole = (all / 1000.0) as int
    var part = libc.fmod(all, 1000.0) as int
    var o = str.buf()
    if whole / 3600 > 99 { o.num(whole / 3600) } else { o.pad2(whole / 3600) }
    o.byte(58)
    o.pad2(whole / 60 % 60)
    o.byte(58)
    o.pad2(whole % 60)
    if part > 0 {
        o.byte(46)
        o.add(without_zeros(str.sub(str.of(1000 + part), 1, 4)))
    }
    return o.done()
}

// Whole ones, sixtieths and their sixtieths, the last with two places.
fn sixtieths(f64 v, string a, string b, string c):string {
    f64 all = libc.round(libc.fabs(v) * 360000.0)
    f64 whole = libc.floor(all / 360000.0)
    f64 minutes = libc.floor((all - whole * 360000.0) / 6000.0)
    f64 seconds = (all - whole * 360000.0 - minutes * 6000.0) / 100.0
    return str.cat3(str.cat3(v < 0.0 ? '-' : '', display(whole), a), str.cat(plain(minutes), b), str.cat(display(seconds), c))
}
