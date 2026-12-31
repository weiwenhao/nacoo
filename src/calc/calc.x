// calc.x: what a query comes to, when it is one for a calculator: the steps of Tinycast's engine
mod calc

import allocator.arena
import libc
import nacoo.src.str
import nacoo.src.words

pub type format_t = struct {
    string decimal
    string group
    int first
    int other
}

// Where and when it is asked.
pub type place_t = struct {
    f64 now
    string zone
    // Of the dates; '' the user's.
    string locale
    int first_day
    int min_days
    format_t format
}

// `ok` when there is something to show; `failed` when that is a message, in `shown`.
pub type answer_t = struct {
    bool ok
    bool failed
    string expression
    string source
    string target
    string shown
    string copied
    bool chains
    bool timed
}

ptr<place_t> here = null

pub fn answer(string query, ptr<place_t> at):answer_t {
    here = at
    ar = arena.init(8192)
    zone = at.zone
    now = at.now - TO_1970
    var a = evaluate(query, &at.format)
    if a.ok {
        a.expression = kept(a.expression)
        a.source = kept(a.source)
        a.target = kept(a.target)
        a.shown = kept(a.shown)
        a.copied = kept(a.copied)
    }
    ar.deinit()
    ar = null
    return a
}

fn kept(string s):string { return str.at(s.ref(), s.len()) }

fn evaluate(string raw, ptr<format_t> f):answer_t {
    var none = answer_t{}
    var typed = trim(raw)
    if typed.len() > 0 && typed[typed.len() - 1] == 63 { typed = trim(typed[0..(typed.len() - 1)]) }
    if typed.len() == 0 || (typed.len() > 256 && count(typed) > 256) { return none }
    if has_byte(typed, 34) || has_byte(typed, 0xe2) {
        var a = quoted(typed)
        if a.ok { return a }
    }
    var query = typed
    if f != null {
        var c = canonical(typed, f)
        if !c[0] { return none }
        query = c[1]
    }
    var a = solve(query)
    if a.ok || !has_byte(query, OPEN) { return a }
    return in_brackets(query)
}

fn again(string query):answer_t { return evaluate(query, null) }

fn timed(answer_t a):answer_t {
    var out = a
    out.chains = false
    out.timed = true
    return out
}

fn solve(string query):answer_t {
    var none = answer_t{}
    if letters_end(query, 0) == query.len() && ascii(query) { return timed_word(query) }
    var asked = question(query)
    if asked.len() > 0 {
        var a = again(asked)
        if a.ok { return a }
    }
    var fact = date_fact(query)
    if fact.ok { return timed(sighted(fact, query)) }
    var date = date_answer(query)
    if date.ok { return timed(sighted(date, query)) }
    if may_name_zone(query) {
        var a = zone_answer(query)
        if a.ok { return timed(a) }
    }
    var known = science(query)
    if known[0] { return known[1] }

    var typed = tokenize(minutes_per(query))
    if typed.len() == 0 { return none }
    var t = asked_tokens(typed)
    if mentions(t, 'split|between|among') || mentions(t, HEADS) {
        var a = share(query)
        if a.ok { return a }
    }
    var a = half_typed(t, query)
    if a.ok { return a }

    if t.len() == 1 {
        // A number alone is something to search for, unless it is written in a way of its own.
        if t[0].kind == LITERAL {
            a = card(query, base_name(t[0].base), words.t('Decimal'))
            a.copied = in_base(t[0].bits, 10)
            a.shown = grouped(a.copied)
        }
        if t[0].kind == SHORT {
            a = result(query)
            a.number(t[0].value, '')
        }
        return a
    }
    a = to_base(t, query)
    if a.ok { return a }
    a = number_form(t, query)
    if a.ok { return a }
    a = quantity(t, query, false)
    if a.ok && (!a.failed || !is_exchange(t)) { return a }
    a = unit_conversion(t, query)
    if a.ok { return a }
    // After the units, so that 10 pounds to kg is a weight.
    a = money_conversion(t, query)
    if a.ok { return a }
    a = alone_conversion(t)
    if a.ok { return a }
    return phrases(t, query)
}

fn may_name_zone(string query):bool {
    var i = 0
    for i < query.len() {
        var c = query[i] as int
        if c >= 128 || c == 58 || ((c | 32) >= 97 && (c | 32) <= 122) { return true }
        i += 1
    }
    return false
}

// 4:30 min/km has a pace of 4.5 minutes.
fn minutes_per(string query):string {
    if !has_byte(query, 58) || !has_byte(query, 47) { return query }
    var i = str.find(query, ':', 0)
    for i >= 0 {
        var from = i
        for from > 0 && i - from < 2 && digit(query[from - 1] as int) {
            from -= 1
        }
        var end = i + 3
        var before = from > 0 ? (query[from - 1] as int) : 0
        if from < i && !digit(before) && before != 58 && end <= query.len() && query[i + 1] >= 48 && query[i + 1] <= 53 && digit(query[i + 2] as int) {
            var unit = space_end(query, end)
            if str.starts(query[unit..query.len()], 'min') && code_at(query, space_end(query, unit + 3)) == OVER {
                f64 v = str.number(query[from..i]) as f64 + str.number(query[(i + 1)..end]) as f64 / 60.0
                return str.cat3(query[0..from], plain(v), query[end..query.len()])
            }
        }
        i = str.find(query, ':', i + 1)
    }
    return query
}

// --- brackets ---------------------------------------------------------------------------------------------------------------

// Each phrase in brackets gives way to its answer: (20% off 50) * 2.
fn in_brackets(string query):answer_t {
    var none = answer_t{}
    var text = query
    var dated = false
    var changed = false
    var from = 0
    for true {
        var close = str.find(text, ')', from)
        if close < 0 { break }
        from = close + 1
        var open = close
        for open >= 0 && text[open] != 40 {
            open -= 1
        }
        if open < 0 { continue }
        var inner = text[(open + 1)..close]
        var t = tokenize(inner)
        // A quantity alone and a phrase half typed are left to what stands around them.
        if t.len() > 0 && (t.len() < 3 || (t[t.len() - 1].kind < ARROW && t[t.len() - 1].kind != COMMA)) { continue }
        var a = again(inner)
        if !a.ok { continue }
        if a.failed || (!a.chains && !is_span(a.copied)) { continue }
        dated = dated || a.timed
        var copy = replace(a.copied, ',', '')
        if copy.len() > 0 && copy[0] == 45 { copy = str.cat3('-(', copy[1..copy.len()], ')') }
        from = open + copy.len() + 2
        text = str.cat3(str.cat(text[0..open], '('), copy, str.cat(')', text[(close + 1)..text.len()]))
        changed = true
    }
    var a = wrapped(text)
    if !a.ok && changed { a = solve(text) }
    if !a.ok { return none }
    a.timed = a.timed || dated
    a.expression = as_typed(query)
    return a
}

// 3 days of an answer about dates can be counted on.
fn is_span(string copy):bool {
    var w = filled(copy, 32)
    return w.len() > 0 && one_of(w[w.len() - 1], 'day|days|wk|hr|min|s')
}

// (2m) is 2 m, where 2m would be told in feet.
fn wrapped(string text):answer_t {
    var none = answer_t{}
    if !str.starts(text, '(') || !str.ends(text, ')') { return none }
    var i = 0
    for i < text.len() && !digit(text[i] as int) {
        i += 1
    }
    if i == text.len() { return none }
    var t = tokenize(text)
    if t.len() == 0 { return none }
    var a = quantity(t, text, true)
    if a.failed { return none }
    return a
}

// --- a query half typed -----------------------------------------------------------------------------------------------------

// With an operator at the end the answer of what stands before it stays.
fn half_typed(vec<token_t> t, string query):answer_t {
    var none = answer_t{}
    var last = t[t.len() - 1].kind
    if last != TIMES && last != OVER && last != PLUS && last != MINUS && last != TO_THE { return none }
    var left = t[0..(t.len() - 1)]
    if left.len() == 0 { return none }
    var a = result(as_typed(query))
    if left.len() == 1 && left[0].plain() {
        a.number(left[0].value, '')
        return a
    }
    var again_query = query_of(left)
    var b = quantity(left, again_query, true)
    if b.ok {
        var op = last == TIMES ? '×' : (last == OVER ? '÷' : sign_text(last))
        b.expression = str.cat3(b.expression, ' ', op)
        return b
    }
    b = again(again_query)
    if b.ok {
        b.expression = a.expression
        return b
    }
    var v = scalar(left)
    if !v[0] { return none }
    a.number(v[1], '')
    return a
}

// A query that is read as these tokens.
fn query_of(vec<token_t> t):string {
    var w = strings()
    var i = 0
    for i < t.len() {
        var k = t[i].kind
        if t[i].plain() {
            w.push(exact(t[i].value))
        } else if k == LITERAL {
            w.push(str.cat(base_prefix(t[i].base), lower(in_base(t[i].bits, t[i].base))))
        } else if k == WORD {
            w.push(t[i].name)
        } else if k == ARROW {
            w.push('->')
        } else {
            w.push(sign_text(k))
        }
        i += 1
    }
    return join(w, ' ')
}

// --- questions --------------------------------------------------------------------------------------------------------------

// What stands behind `what is` or `calculate`; '' when there is nothing of the kind.
fn question(string query):string {
    if query.len() <= 8 || !has_byte('wWhHcCeE', query[0] as int) { return '' }
    var small = lower(query)
    var i = 0
    for i < 7 {
        var lead = cell('what is |what\'s |whats |how much is |calculate |compute |evaluate ', i)
        if str.starts(small, lead) { return trim(query[lead.len()..query.len()]) }
        i += 1
    }
    return ''
}

fn joined(vec<token_t> a, vec<token_t> b):vec<token_t> {
    var out = tokens()
    put(&out, a)
    out.push(word('to'))
    put(&out, b)
    return out
}

// The amount and the unit that a question asks about, as `amount to unit`; the tokens themselves when they ask nothing.
fn asked_tokens(vec<token_t> t):vec<token_t> {
    if t.len() >= 3 && t[0].kind == WORD {
        var lead = t[0].name
        if lead == 'convert' {
            var rest = tokens()
            put(&rest, t[1..t.len()])
            var joins = false
            var i = 0
            for i < rest.len() {
                if rest[i].says('into') { rest[i] = word('to') }
                joins = joins || rest[i].joins()
                i += 1
            }
            return joins || is_exchange(rest) ? rest : t
        }
        if lead == 'how' {
            if !t[1].says('many') && !t[1].says('much') { return t }
            var rest = tokens()
            var i = 2
            for i < t.len() {
                if t[i].kind == OVER || t[i].says('per') { rest.push(word('in')) } else if !t[i].says('are') && !t[i].says('is') { rest.push(t[i]) }
                i += 1
            }
            var a = unit_in_amount(rest)
            return a.len() > 0 ? a : t
        }
        var a = unit_in_amount(t)
        if a.len() > 0 { return a }
    }
    if !mentions(t, 'is') { return t }
    var i = 0
    for i < 4 {
        var m = match_all(t, cell('_ is what in _|_ is what as _|_ is how many _|_ is how much in _', i))
        if m.ok { return joined(m.of(t, 0), m.of(t, 1)) }
        i += 1
    }
    return t
}

// feet in a mile: the unit comes before the amount. Nothing when it is no such thing.
fn unit_in_amount(vec<token_t> t):vec<token_t> {
    var none = tokens()
    if t.len() < 4 || t[0].kind != WORD || !t[1].says('in') || (!is_unit(t[0].name) && find(MONEY, t[0].name) < 0) { return none }
    var first = t[2]
    if first.kind == WORD && one_of(first.name, 'a|an|one') { first = figure(1.0) }
    if !first.plain() && first.kind != OPEN { return none }
    var source = tokens()
    source.push(first)
    put(&source, t[3..t.len()])
    return joined(source, t[0..1])
}

// --- other bases ------------------------------------------------------------------------------------------------------------

fn base_name(int base):string { return words.t(look('2=Binary|8=Octal|10=Decimal|16=Hexadecimal', str.of(base))) }
fn base_prefix(int base):string { return look('2=0b|8=0o|16=0x', str.of(base)) }

// 255 to hex, 2*128 to base 7
fn to_base(vec<token_t> t, string query):answer_t {
    var none = answer_t{}
    var n = t.len()
    if n < 3 { return none }
    var end = n - 2
    var radix = 0
    if t[n - 2].joins() && t[n - 1].kind == WORD {
        radix = str.number(look('bin=2|binary=2|oct=8|octal=8|dec=10|decimal=10|hex=16|hexadecimal=16', t[n - 1].name))
    }
    if radix == 0 {
        if n < 4 || !t[n - 3].joins() || !t[n - 2].says('base') || !t[n - 1].plain() || !is_whole(t[n - 1].value) || t[n - 1].value < 2.0 || t[n - 1].value > 36.0 { return none }
        radix = t[n - 1].value as int
        end = n - 3
    }
    var left = t[0..end]
    var a = card(words_of(query)[0], words.t('Decimal'), base_name(radix))
    if a.target.len() == 0 { a.target = words.fill(words.t('Base %lld'), str.of(radix)) }
    u64 v = 0
    if left.len() == 1 && left[0].kind == LITERAL {
        v = left[0].bits
        a.source = base_name(left[0].base)
    } else {
        var x = scalar(left)
        if !x[0] || x[1] < 0.0 || !is_whole(x[1]) || x[1] > EXACT { return none }
        v = x[1] as u64
        if left.len() != 1 || !left[0].plain() { a.expression = grouped(in_base(v, 10)) }
    }
    a.copied = str.cat(base_prefix(radix), in_base(v, radix))
    a.shown = radix == 10 ? grouped(a.copied) : a.copied
    return a
}
