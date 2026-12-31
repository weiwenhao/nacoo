// format.x: numbers as the user's region writes them; the engine itself reads and writes English
mod calc

import nacoo.src.str

// As CalcNumberFormat: only a decimal point or comma, and nothing between groups that could be something else. English otherwise.
pub fn format(string decimal, string group, int first, int other):format_t {
    if decimal != '.' && decimal != ',' { return format_t{decimal: '.', group: ',', first: 3} }
    var f = format_t{decimal: decimal, group: '', first: 3}
    if group != decimal && one_of(group, '.|,|\'|’| | | ') { f.group = group }
    // Only English reads other groups than threes back.
    if decimal == '.' && f.group == ',' {
        if first >= 1 && first <= 3 { f.first = first }
        if other >= 1 && other <= 3 && other != f.first { f.other = other }
    }
    return f
}

fn format_t.is_english(*self):bool { return self.decimal == '.' && self.group == ',' && self.first == 3 && self.other == 0 }

fn at(string s, int i, string p):bool { return p.len() > 0 && i + p.len() <= s.len() && same(s, i, i + p.len(), p) }
fn digit_at(string s, int i):bool { return i >= 0 && i < s.len() && digit(s[i] as int) }

// A digit, or the decimal separator before one (,5) that none comes before.
fn number_starts(string s, int i, string decimal):bool {
    if digit_at(s, i) { return true }
    return at(s, i, decimal) && digit_at(s, i + decimal.len()) && !digit_at(s, i - 1)
}

// Where the digits and the separators between them end; a decimal separator at the very end belongs to them.
fn number_end(string s, int from, string decimal, string group):int {
    var i = from
    for i < s.len() {
        if digit_at(s, i) {
            i += 1
            continue
        }
        var n = at(s, i, decimal) ? decimal.len() : (at(s, i, group) ? group.len() : 0)
        if n == 0 { return i }
        if !digit_at(s, i + n) { return at(s, i, decimal) && i + n == s.len() && i > from ? i + n : i }
        i += n
    }
    return i
}

// Of a clock, whose parts of a second always stand behind a point; or the day and month of `until 29.10.`
fn is_date(string s, int from, int to):bool {
    if (from > 0 && s[from - 1] == 58) || (to < s.len() && s[to] == 58) { return true }
    var at = 0
    var run = s[from..to]
    var i = 0
    for i < 2 {
        var n = piece(run, &at, 46)
        if n.len() < 1 || n.len() > 2 { return false }
        i += 1
    }
    if at < run.len() { return false }
    return one_of(word_before(s, from, false), 'until|till|til|since')
}

// The word that stands before `end`, blanks between; with `digits` they are part of it, but not its first.
fn word_before(string s, int end, bool digits):string {
    var to = end
    for to > 0 && space(before(s, to)) {
        to = back(s, to)
    }
    var from = to
    for from > 0 && (letter(before(s, from)) || (digits && digit_at(s, from - 1))) {
        from = back(s, from)
    }
    for from < to && digit_at(s, from) {
        from += 1
    }
    return lower(s[from..to])
}

fn back(string s, int i):int {
    var at = i - 1
    for at > 0 && ((s[at] as int) & 0xc0) == 0x80 {
        at -= 1
    }
    return at
}

// The digits of `s` without what stands between its groups, which have three each but the first; '' when they do not.
fn ungrouped(string s, string group):(bool, string) {
    if group.len() == 0 || !str.has(s, group) { return (true, s) }
    var from = 0
    var i = str.find(s, group, 0)
    if i < 1 || i > 3 { return (false, '') }
    for i >= 0 {
        from = i + group.len()
        i = str.find(s, group, from)
        if (i >= 0 ? i : s.len()) - from != 3 { return (false, '') }
    }
    return (true, replace(s, group, ''))
}

// The query as the engine reads it; false when a number in it can be read in two ways.
pub fn canonical(string query, ptr<format_t> f):(bool, string) {
    if f.decimal == '.' && f.group == ',' { return (true, query) }
    var comma = f.decimal == ','
    var o = str.buf()
    var i = 0
    for i < query.len() {
        if comma && query[i] == 59 {
            // With a blank, or the comma would stand between two digits.
            o.add(', ')
            i += 1
            continue
        }
        if !number_starts(query, i, f.decimal) {
            o.byte(query[i] as int)
            i += 1
            continue
        }
        var end = number_end(query, i, f.decimal, f.group)
        var run = query[i..end]
        if is_date(query, i, end) {
            o.add(run)
        } else {
            var n = canonical_number(run, f)
            if !n[0] {
                o.b.deinit()
                return (false, '')
            }
            o.add(n[1])
        }
        i = end
    }
    return (true, o.done())
}

fn canonical_number(string run, ptr<format_t> f):(bool, string) {
    var comma = f.decimal == ','
    var grouped = f.group.len() > 0 && str.has(run, f.group)
    var point = str.find(run, f.decimal, 0)
    if point >= 0 && str.find(run, f.decimal, point + 1) >= 0 {
        // Where the point is the decimal one, 19.2.27 is the date that it is in English.
        return (!comma && !grouped, run)
    }
    var end = point < 0 ? run.len() : point
    if point >= 0 && f.group.len() > 0 && str.find(run, f.group, point) >= 0 { return (false, '') }
    var n = ungrouped(run[0..end], f.group)
    if !n[0] {
        // The same date, where the points stand between groups.
        return (f.group == '.' && point < 0 && find_last(run, '.') > str.find(run, '.', 0), run)
    }
    if point < 0 { return n }
    return (true, str.cat3(n[1], '.', run[(point + 1)..run.len()]))
}

// An answer with its numbers as `f` writes them; the rest stays.
pub fn localized(string text, ptr<format_t> f):string { return rewritten(text, f, false) }

// The same of an expression, where commas between arguments change as well.
pub fn localized_expression(string text, ptr<format_t> f):string { return rewritten(text, f, true) }

fn rewritten(string text, ptr<format_t> f, bool arguments):string {
    if f.is_english() { return text }
    var o = str.buf()
    var depth = 0
    // As in `tokenize`: in a function every comma parts arguments.
    var inside = -1
    var i = 0
    for i < text.len() {
        if !number_starts(text, i, '.') {
            var c = text[i] as int
            if c == OPEN {
                if inside < 0 && is_function(word_before(text, i, true)) { inside = depth }
                depth += 1
            } else if c == CLOSE {
                depth -= 1
                if inside == depth { inside = -1 }
            }
            o.byte(c == COMMA && arguments && f.decimal == ',' ? 59 : c)
            i += 1
            continue
        }
        var end = number_end(text, i, '.', inside < 0 ? ',' : '')
        var run = text[i..end]
        if is_date(text, i, end) || !f.number(run, &o) { o.add(run) }
        i = end
    }
    return o.done()
}

// Writes the English number `run`; false when it is none.
fn format_t.number(*self, string run, ptr<str.buf_t> o):bool {
    var point = str.find(run, '.', 0)
    if point >= 0 && (str.find(run, '.', point + 1) >= 0 || str.find(run, ',', point) >= 0) { return false }
    var end = point < 0 ? run.len() : point
    var n = ungrouped(run[0..end], ',')
    if !n[0] { return false }
    var digits = n[1]
    var split = digits.len() < end
    var i = 0
    for i < digits.len() {
        if split && i > 0 && self.breaks(digits.len() - i) { o.add(self.group) }
        o.byte(digits[i] as int)
        i += 1
    }
    if point >= 0 {
        o.add(self.decimal)
        o.add(run[(point + 1)..run.len()])
    }
    return true
}

// Whether a group ends where `left` digits follow.
fn format_t.breaks(*self, int left):bool {
    if left < self.first { return false }
    return (left - self.first) % (self.other > 0 ? self.other : self.first) == 0
}
