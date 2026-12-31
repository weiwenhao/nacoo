// date.x: days and times in words, and sums with them: days until christmas, 9am + 90 min, 3 weeks ago, easter 2027 to iso
mod calc

import libc
import nacoo.src.mac
import nacoo.src.str
import nacoo.src.words

type moment_t = struct {
    bool ok
    f64 at
    // It has a time and is no whole day.
    bool timed
}

fn whole_day(int day):moment_t { return moment_t{ok: true, at: midnight(day)} }

// Of a day that comes every week or year, which one is meant.
const FUTURE = 0
const PAST = 1
const NEAREST = 2

// --- as text ----------------------------------------------------------------------------------------------------------------

#inline never
fn told(f64 t, string letters):string { return mac.moment(t + TO_1970, zone, letters, false, here.locale) }

fn weekday_text(f64 t):string { return told(t, 'EEEE') }
fn this_year(f64 t):bool { return year_at(t) == year_at(now) }
fn date_text(f64 t):string { return told(t, this_year(t) ? 'EEEE, d MMMM' : 'EEEE, d MMMM, yyyy') }

// As the region writes it, with 12 hours or 24.
fn time_text(f64 t):string { return mac.moment(t + TO_1970, zone, libc.fmod(clock_at(t), 60.0) < 1.0 ? 'jmm' : 'jmmss', true, here.locale) }

fn with_time(string day, string time):string { return words.fill2(words.t('%@ at %@'), day, time) }
fn moment_text(f64 t, bool timed):string { return timed ? with_time(date_text(t), time_text(t)) : date_text(t) }

// Of an answer, which has the weekday beside it.
fn short_text(f64 t, bool timed):string {
    var day = told(t, this_year(t) ? 'd MMMM' : 'd MMMM, yyyy')
    return timed ? with_time(day, time_text(t)) : day
}

// The answer is a moment.
fn moment_card(string echo, string source, f64 t, bool timed):answer_t {
    var a = card(echo, source, weekday_text(t))
    a.text(short_text(t, timed))
    return a
}

// --- words ------------------------------------------------------------------------------------------------------------------

#inline never
fn without_apostrophes(string s):string { return replace(replace(s, '\'', ''), '’', '') }

fn starts_as_number(string atom):bool {
    var g = glyph(atom, 0)
    return numeral(g[0])
}

fn all_numerals(string atom):bool {
    var i = 0
    for i < atom.len() {
        var g = glyph(atom, i)
        if !numeral(g[0]) { return false }
        i += g[1]
    }
    return true
}

// Runs of letters and runs of digits with : / - and . in them. In `the 29th of october` only 29 and october say something.
fn atoms_of(string s):vec<string> {
    var all = strings()
    var from = 0
    var number = false
    var i = 0
    for i < s.len() {
        var g = glyph(s, i)
        var c = g[0]
        var is_letter = letter(c)
        var is_number = !is_letter && (numeral(c) || (c >= 45 && c <= 47) || c == 58)
        if c == 32 {
            if i > from { all.push(s[from..i]) }
            from = i + 1
        } else if i == from {
            number = is_number
        } else if (is_letter && number) || (is_number && !number) {
            all.push(s[from..i])
            from = i
            number = is_number
        }
        i += g[1]
    }
    if s.len() > from { all.push(s[from..s.len()]) }

    var out = strings()
    i = 0
    for i < all.len() {
        var a = all[i]
        var next = i + 1 < all.len() ? all[i + 1] : ''
        var behind_day = out.len() > 0 && all_numerals(out[out.len() - 1])
        if !(behind_day && (one_of(a, 'st|nd|rd|th') || (a == 'of' && month(next) > 0))) && !(a == 'the' && next.len() > 0 && starts_as_number(next)) { out.push(a) }
        i += 1
    }
    return out
}

// The number of a day, also with a point behind it: 28. aug.
#inline never
fn day_number(string atom):(bool, int) { return whole(str.ends(atom, '.') ? atom[0..(atom.len() - 1)] : atom) }

// 25.8.27
fn has_points(string atom):bool {
    var at = 0
    var i = 0
    for i < 3 {
        var p = piece(atom, &at, 46)
        var n = whole(p)
        if !n[0] || (i == 2 && p.len() != 2 && p.len() != 4) { return false }
        i += 1
    }
    return at > atom.len()
}

// A day beside a month, aug 25, or a date with points: nobody searches for that.
fn names_day(string s):bool {
    var a = atoms_of(s)
    if a.len() == 1 { return has_points(a[0]) }
    if a.len() < 2 || a.len() > 3 { return false }
    var months = 0
    var days = 0
    var i = 0
    for i < a.len() {
        var n = day_number(a[i])
        if n[0] { days += 1 }
        if month(a[i]) > 0 { months += 1 }
        i += 1
    }
    return months == 1 && days == a.len() - 1
}

// 5:30, or an hour alone.
fn clock_in(string s):(bool, int, int) {
    var i = str.find(s, ':', 0)
    if i < 0 {
        var h = whole(s)
        return (h[0], h[1], 0)
    }
    var h = whole(s[0..i])
    var m = whole(s[(i + 1)..s.len()])
    return (h[0] && m[0] && m[1] >= 0 && m[1] < 60, h[1], m[1])
}

// The same with am or pm (1, 2; 0 for neither), as one of 24 hours.
fn of_day((bool, int, int) c, int half):(bool, int, int) {
    if half == 0 { return (c[0] && c[1] >= 0 && c[1] < 24, c[1], c[2]) }
    return (c[0] && c[1] > 0 && c[1] < 13, c[1] % 12 + (half - 1) * 12, c[2])
}

// Takes am or pm off the end: 1, 2, or 0 for neither.
fn half_off(ptr<string> s):int {
    var half = 0
    var i = 0
    for i < 2 {
        if str.ends(*s, i == 0 ? 'am' : 'pm') {
            half = i + 1
            var all = *s
            *s = all[0..(all.len() - 2)]
        }
        i += 1
    }
    return half
}

// 9am, 5:30 pm, 14:00, noon
fn written_clock(string typed):(bool, int, int) {
    if typed == 'noon' { return (true, 12, 0) }
    if typed == 'midnight' { return (true, 0, 0) }
    var s = typed
    var half = half_off(&s)
    return of_day(clock_in(trim(s)), half)
}

fn full_year(int year):int {
    if year >= 100 { return year }
    return year <= 68 ? 2000 + year : 1900 + year
}

// --- moments ----------------------------------------------------------------------------------------------------------------

#inline never
fn date_in(int year, int month, int day):moment_t {
    if month < 1 || month > 12 || day < 1 || day > 31 || year > 999999 || year < -999999 { return moment_t{} }
    var n = day_of(year, month, day)
    var d = date_of(n)
    if d.day != day || d.month != month { return moment_t{} }
    return whole_day(n)
}

fn day_in_month(int month, int day, int which):moment_t {
    var year = year_at(now)
    var m = date_in(year, month, day)
    var today = midnight(day_at(now))
    if !m.ok || which == NEAREST { return m }
    if which == FUTURE && m.at < today { return date_in(year + 1, month, day) }
    if which == PAST && m.at > today { return date_in(year - 1, month, day) }
    return m
}

fn on_weekday(int weekday, int which, bool today):moment_t {
    var day = day_at(now)
    var n = after_down(weekday - weekday_of(day), 7)
    if which == PAST {
        n -= 7
    } else if n == 0 && !today {
        n = 7
    }
    return whole_day(day + n)
}

fn at_time(int hour, int minute, int which):moment_t {
    if hour < 0 || hour > 23 || minute < 0 || minute > 59 { return moment_t{} }
    f64 t = at_clock(day_at(now), hour, minute)
    if which == FUTURE && t <= now { t = add_days(t, 1) }
    if which == PAST && t > now { t = add_days(t, -1) }
    return moment_t{ok: true, at: t, timed: true}
}

fn holiday_moment(string name, int which):moment_t {
    var year = year_at(now)
    var d = holiday(name, year)
    var today = day_at(now)
    if d[0] && which == FUTURE && d[1] < today { d = holiday(name, year + 1) }
    if d[0] && which == PAST && d[1] > today { d = holiday(name, year - 1) }
    if !d[0] { return moment_t{} }
    return whole_day(d[1])
}

// easter 2027: the year, 0 when it is nothing of the kind.
fn holiday_year(string s):int {
    var i = find_last(s, ' ')
    if i < 0 { return 0 }
    var year = whole(s[(i + 1)..s.len()])
    return year[0] && year[1] >= 1000 && year[1] <= 9999 && is_holiday(s[0..i]) ? year[1] : 0
}

// end of the month, start of next year
fn boundary(string s):moment_t {
    var none = moment_t{}
    if !str.has(s, ' of ') { return none }
    var w = without(filled(s, 32), 'the')
    var n = w.len()
    if n < 3 || n > 4 || w[1] != 'of' || !one_of(w[0], 'end|start|beginning') { return none }
    var which = nth(w[2], 'last|this|next')
    if (n == 4) != (which >= 0) || !one_of(w[n - 1], 'month|year') { return none }
    var end = w[0] == 'end' ? 1 : 0
    var months = w[n - 1] == 'year' ? 12 : 1
    var d = date_of(day_at(now))
    var m = d.year * 12 + (months == 1 ? d.month - 1 : 0) + ((n == 4 ? which - 1 : 0) + end) * months
    return whole_day(day_of(down(m, 12), after_down(m, 12) + 1, 1) - end)
}

fn moment(string s, int which):moment_t {
    var none = moment_t{}
    if s.len() == 0 { return none }
    var t = iso_time(s)
    if !t[0] { t = unix_time(s) }
    if t[0] { return moment_t{ok: true, at: t[1], timed: true} }
    var edge = boundary(s)
    if edge.ok { return edge }
    var name = without_apostrophes(s)
    if is_holiday(name) { return holiday_moment(name, which) }
    var year = holiday_year(name)
    if year > 0 {
        var d = holiday(name[0..(name.len() - 5)], year)
        return d[0] ? whole_day(d[1]) : none
    }
    var i = str.find(s, ' at ', 0)
    if i >= 0 { return moment_at(s[0..i], s[(i + 4)..s.len()], which) }

    var a = atoms_of(s)
    if a.len() == 1 { return moment_of_one(a[0], which) }
    if a.len() == 2 { return moment_of_two(a[0], a[1], which) }
    if a.len() != 3 { return none }
    // august 26 2026
    var y = whole(a[2])
    var m = month(a[0])
    var d = day_number(a[1])
    if m == 0 || !d[0] {
        m = month(a[1])
        d = day_number(a[0])
    }
    if !y[0] || !d[0] { return none }
    return date_in(full_year(y[1]), m, d[1])
}

// monday at 9am: today when that is still to come.
fn moment_at(string day, string time, int which):moment_t {
    var none = moment_t{}
    var c = written_clock(time)
    if !c[0] { return none }
    var a = atoms_of(day)
    var again = weekday(day) > 0 || month(day) > 0 || is_holiday(without_apostrophes(day)) || (a.len() == 2 && names_day(day)) || (a.len() == 1 && filled(day, 47).len() == 2)
    var m = moment(day, again && which != NEAREST ? FUTURE : which)
    if !m.ok { return none }
    if again && which != NEAREST {
        f64 t = at_clock(day_at(m.at), c[1], c[2])
        if (t <= now) == (which == FUTURE) {
            f64 real_now = now
            now = add_days(now, which == FUTURE ? 1 : -1)
            m = moment(day, which)
            now = real_now
            if !m.ok { return none }
        }
    }
    f64 t = at_clock(day_at(m.at), c[1], c[2])
    // Where noon was that of the sun, the system finds no time that has minutes.
    if c[2] > 0 && libc.fmod(ahead(t), 60.0) != 0.0 { return none }
    if day_at(t) != day_at(m.at) || libc.floor(clock_at(t) / 60.0) as int != c[1] * 60 + c[2] { return none }
    return moment_t{ok: true, at: t, timed: true}
}

fn moment_of_one(string a, int which):moment_t {
    var i = nth(a, 'yesterday|today|tomorrow|now|noon|midnight')
    if i == 3 { return moment_t{ok: true, at: now, timed: true} }
    if i > 3 { return at_time(i == 4 ? 12 : 0, 0, which) }
    if i >= 0 { return whole_day(day_at(now) + i - 1) }
    if weekday(a) > 0 { return on_weekday(weekday(a), which == PAST ? PAST : FUTURE, true) }
    if month(a) > 0 { return day_in_month(month(a), 1, which) }
    return moment_in_digits(a, which)
}

// 14:00, 2027-04-09, 9/4, 9/4/2027, 9.4.27
fn moment_in_digits(string a, int which):moment_t {
    var none = moment_t{}
    if has_byte(a, 58) {
        var c = clock_in(a)
        return c[0] ? at_time(c[1], c[2], which) : none
    }
    var by = has_byte(a, 45) ? 45 : (has_byte(a, 47) ? 47 : 46)
    var p = filled(a, by)
    if p.len() < 2 || p.len() > 3 { return none }
    var x = whole(p[0])
    var y = whole(p[1])
    if !x[0] || !y[0] { return none }
    if p.len() == 2 { return by == 47 ? day_in_month(x[1], y[1], which) : none }
    var z = whole(p[2])
    if !z[0] { return none }
    if by == 45 { return x[1] > 31 ? date_in(x[1], y[1], z[1]) : none }
    if by == 47 { return date_in(full_year(z[1]), x[1], y[1]) }
    return p[2].len() == 2 || p[2].len() == 4 ? date_in(full_year(z[1]), y[1], x[1]) : none
}

// 26 aug, aug 26, 9:30 pm, next week, last friday, this may
fn moment_of_two(string a, string b, int which):moment_t {
    var none = moment_t{}
    var d = day_number(a)
    if month(b) > 0 && d[0] { return day_in_month(month(b), d[1], which) }
    d = day_number(b)
    if month(a) > 0 && d[0] { return day_in_month(month(a), d[1], which) }
    if b == 'am' || b == 'pm' {
        var c = clock_in(a)
        if c[0] {
            c = of_day(c, b == 'am' ? 1 : 2)
            return c[0] ? at_time(c[1], c[2], which) : none
        }
    }
    var way = nth(a, 'last|this|next')
    if way < 0 { return none }
    if weekday(b) > 0 { return on_weekday(weekday(b), way == 0 ? PAST : FUTURE, way == 1) }
    if month(b) > 0 { return day_in_month(month(b), 1, way == 0 ? PAST : (way == 1 ? NEAREST : FUTURE)) }
    var n = nth(b, 'week|month|year')
    if n < 0 || way == 1 { return none }
    f64 today = midnight(day_at(now))
    if n == 0 { return moment_t{ok: true, at: add_days(today, (way - 1) * 7)} }
    return moment_t{ok: true, at: add_months(today, (way - 1) * (n == 1 ? 1 : 12))}
}

// --- lengths of time --------------------------------------------------------------------------------------------------------

const BY_SECOND = 0
const BY_DAY = 3
const BY_WEEK = 4
const BY_WORKDAY = 5
const BY_MONTH = 6
const BY_YEAR = 7

// The number of what the last word of `s` says, up to weeks; -1 for none.
fn span_of(string s):int {
    var w = s[(find_last(s, ' ') + 1)..s.len()]
    var i = 0
    for i < 5 && !one_of(w, one_span(i)) {
        i += 1
    }
    return i < 5 ? i : -1
}

fn one_span(int i):string {
    if i == 0 { return 's|sec|secs|second|seconds' }
    if i == 1 { return 'min|mins|minute|minutes' }
    if i == 2 { return 'h|hr|hrs|hour|hours' }
    return i == 3 ? 'd|day|days' : 'wk|week|weeks'
}

fn seconds_in(int span):f64 {
    [f64;5] all = [1.0, 60.0, 3600.0, 86400.0, 604800.0]
    return all[span]
}

const WORKDAYS = 'businessday|businessdays|workday|workdays|workingday|workingdays|weekday|weekdays'

// So many seconds, days, workdays, months or years.
type length_t = struct {
    int count
    int span
}

// 1 week 3 days, 2h 30m; empty when it is something else.
fn lengths(string s):vec<length_t> {
    var none = vec<length_t>.alloc(ar, length_t{}, 0)
    var out = vec<length_t>.alloc(ar, length_t{}, 0)
    if s.len() == 0 || letter(code_at(s, 0)) { return none }
    var a = atoms_of(s)
    var i = 0
    for i + 1 < a.len() {
        var n = real(a[i])
        var name = a[i + 1]
        if !n[0] || !finite(n[1]) { return none }
        i += 2
        if i < a.len() && one_of(str.cat(name, a[i]), WORKDAYS) {
            name = 'workday'
            i += 1
        }
        f64 count = n[1]
        var span = BY_MONTH
        if one_of(name, WORKDAYS) {
            span = BY_WORKDAY
        } else if one_of(name, 'yr|year|years') {
            span = BY_YEAR
        } else if !one_of(name, 'mo|month|months') {
            span = span_of(name)
            if span < 0 || (span >= BY_DAY && !is_whole(count)) { return none }
            count *= seconds_in(span) / (span >= BY_DAY ? DAY : 1.0)
            span = span >= BY_DAY ? BY_DAY : BY_SECOND
        }
        if !is_whole(count) || libc.fabs(count) >= 9223372036854775807.0 { return none }
        // Beyond that there is no date.
        if libc.fabs(count) > 1.0e15 { count = count > 0.0 ? 1.0e15 : -1.0e15 }
        out.push(length_t{count: count as int, span: span})
    }
    return i == a.len() ? out : none
}

// False when it goes beyond the year 9999; far enough back it is always the same day.
fn on(f64 from, ptr<length_t> n, int sign):(bool, f64) {
    var count = n.count * sign * (n.span == BY_YEAR ? 12 : 1)
    if n.span == BY_WORKDAY && (count > MOST_WORKDAYS || count < -MOST_WORKDAYS) { return (false, from) }
    if n.span != BY_SECOND && count > 4000000 { return (false, from) }
    f64 never = (NEVER as f64) * DAY
    if (n.span == BY_DAY && count < NEVER) || (n.span >= BY_MONTH && count < NEVER / 30) { return (true, never) }
    f64 t = from
    if t < (FIRST as f64) * DAY { t = (FIRST as f64) * DAY }
    if n.span == BY_SECOND {
        t += count as f64
    } else if n.span == BY_DAY {
        t = add_days(t, count)
    } else if n.span == BY_WORKDAY {
        t = add_workdays(t, count)
    } else {
        t = add_months(t, count)
    }
    if t < never { t = never }
    return (t < 1.0e12 && year_at(t) < 10000, t)
}

// A moment and one term, a length of time or a number of what the moment has: hours or days.
fn shifted(moment_t m, string term, int sign):moment_t {
    var s = trim(term)
    var n = real(s)
    if n[0] { s = str.cat(s, m.timed ? ' hours' : ' days') }
    var all = lengths(s)
    if all.len() == 0 { return moment_t{} }
    var out = m
    var i = 0
    for i < all.len() {
        var t = on(out.at, &all[i], sign)
        if !t[0] { return moment_t{} }
        out.at = t[1]
        out.timed = out.timed || all[i].span == BY_SECOND
        i += 1
    }
    return out
}

// Where the next + or - between blanks stands from `from` on, or the end.
fn next_sign(string s, int from):int {
    var i = from
    for i + 2 < s.len() && !(s[i] == 32 && (s[i + 1] == 43 || s[i + 1] == 45) && s[i + 2] == 32) {
        i += 1
    }
    return i + 2 < s.len() ? i : s.len()
}

// The moment with all that is added and taken away from `at` on, where a sign stands.
fn with_terms(moment_t m, string s, int at):moment_t {
    var out = m
    var i = at
    for i < s.len() && out.ok {
        var end = next_sign(s, i + 3)
        out = shifted(out, s[(i + 3)..end], s[i + 1] == 45 ? -1 : 1)
        i = end
    }
    return out
}

// 3 days, 1 day
fn number_of(int n, string name):string { return str.cat(str.cat3(str.of(n), ' ', name), n == 1 || n == -1 ? '' : 's') }

// From one moment to another: whole days between days, else the time that goes by.
fn between(ptr<moment_t> a, ptr<moment_t> b):string { return a.timed || b.timed ? timespan(b.at - a.at) : number_of(days_between(day_at(a.at), day_at(b.at)), 'day') }

fn measured(f64 a, f64 b, int span):f64 {
    if span < BY_DAY { return (b - a) / seconds_in(span) }
    return (days_between(day_at(a), day_at(b)) as f64) / (span == BY_WEEK ? 7.0 : 1.0)
}

// 1 hour, 2.5 hours
fn answer_t.spans(*self, f64 v, int span) { self.number(v, str.cat3(' ', cell('second|minute|hour|day|week|workday', span), libc.fabs(v) == 1.0 ? '' : 's')) }

// --- timestamps -------------------------------------------------------------------------------------------------------------

fn looks_iso(string s):bool { return s.len() >= 20 && (s[10] | 32) == 116 }

// 2026-07-24T00:18:00.5+05:30
fn iso_time(string s):(bool, f64) {
    var none = (false, 0.0)
    if !looks_iso(s) { return none }
    // A 0 stands for a digit.
    var form = '0000-00-00t00:00:00'
    [int;6] n = []
    var k = 0
    var i = 0
    for i < 19 {
        if form[i] == 48 {
            if !digit(s[i] as int) { return none }
            n[k] = n[k] * 10 + (s[i] as int) - 48
        } else {
            if s[i] != form[i] && i != 10 { return none }
            k += 1
        }
        i += 1
    }
    f64 part = 0.0
    if s[i] == 46 {
        var end = digits_end(s, i + 1)
        if end == i + 1 || end > i + 10 || end == s.len() { return none }
        var v = real(s[i..end])
        part = v[1]
        i = end
    }
    var east = 0
    if s.len() != i + 1 || (s[i] | 32) != 122 {
        if s.len() != i + 6 || (s[i] != 43 && s[i] != 45) || s[i + 3] != 58 { return none }
        var h = whole(s[(i + 1)..(i + 3)])
        var m = whole(s[(i + 4)..(i + 6)])
        if !digit(s[i + 1] as int) || !digit(s[i + 4] as int) || !h[0] || !m[0] || h[1] > 23 || m[1] > 59 { return none }
        // No zone is further away.
        if h[1] * 60 + m[1] > 18 * 60 { return none }
        east = (h[1] * 3600 + m[1] * 60) * (s[i] == 45 ? -1 : 1)
    }
    if n[0] < 1 || n[1] < 1 || n[1] > 12 || n[3] > 23 || n[4] > 59 || n[5] > 59 { return none }
    var day = day_of(n[0], n[1], n[2])
    var d = date_of(day)
    if d.day != n[2] || d.month != n[1] { return none }
    return (true, (day * 86400 + n[3] * 3600 + n[4] * 60 + n[5] - east) as f64 + part)
}

// unix 1784852280, 1784852280 unix, unix 1784852280000 ms
fn unix_time(string s):(bool, f64) {
    var none = (false, 0.0)
    if !str.has(s, 'unix') && !str.has(s, 'timestamp') { return none }
    var w = filled(s, 32)
    if w.len() < 2 || w.len() > 3 { return none }
    var first = one_of(w[0], 'unix|timestamp')
    if !first && !one_of(w[1], 'unix|timestamp') { return none }
    var unit = w.len() == 3 ? nth(w[2], 's|seconds|ms|milliseconds') : 0
    var v = real(first ? w[1] : w[0])
    f64 t = v[1] / (unit > 1 ? 1000.0 : 1.0)
    // The years 1 to 9999.
    return (v[0] && unit >= 0 && t >= -62135596800.0 && t < 253402300800.0, t - TO_1970)
}

// 1 for seconds, 1000 for milliseconds, 0 for what is no timestamp.
fn stamp_scale(string s):f64 {
    var n = nth(s, 'unix|timestamp|unix timestamp|unix s|unix seconds|unix ms|unix milliseconds|timestamp ms|timestamp milliseconds')
    return n < 0 ? 0.0 : (n < 5 ? 1.0 : 1000.0)
}

// now to unix, tomorrow to iso, 1784852280 to date
fn timestamp(string typed, string echo):answer_t {
    var none = answer_t{}
    var s = one_of(typed, 'current timestamp|current unix timestamp|new timestamp') ? 'now to unix' : typed
    var i = find_last(s, ' to ')
    if i >= 0 {
        var to = s[(i + 4)..s.len()]
        f64 scale = stamp_scale(to)
        var iso = one_of(to, 'iso|iso8601')
        if iso || scale > 0.0 {
            var end = next_sign(s[0..i], 0)
            var m = with_terms(moment(s[0..end], NEAREST), s[0..i], end)
            if !m.ok { return none }
            var a = card(echo, words.t('Date'), 'ISO 8601')
            if iso {
                a.text(told(m.at, 'yyyy-MM-dd\'T\'HH:mm:ssxxx'))
                return a
            }
            f64 v = (m.at + TO_1970) * scale
            f64 near = libc.round(v)
            // As exact as a moment is; beyond that it is the one that has begun.
            if libc.fabs(v - near) > (libc.nextafter(libc.fabs(m.at), 1.0e300) - libc.fabs(m.at)) * scale { near = libc.floor(v) }
            a.copied = str.of(near as int)
            a.shown = grouped(a.copied)
            a.target = words.t(scale == 1.0 ? 'Unix Seconds' : 'Unix Milliseconds')
            return a
        }
    }
    if str.ends(s, ' to date') {
        s = s[0..(s.len() - 8)]
        var v = real(s)
        // Thirteen digits are milliseconds: as seconds they are beyond the year 5138.
        if v[0] { s = str.cat3('unix ', s, libc.fabs(v[1]) >= 1.0e11 ? ' ms' : '') }
    }
    var t = iso_time(s)
    if !t[0] { t = unix_time(s) }
    return t[0] ? moment_card(echo, date_text(now), t[1], true) : none
}

// --- questions --------------------------------------------------------------------------------------------------------------

// What the words of a query hint at.
const DIGIT = 1
const UNTIL = 2
const SINCE = 4
const SUM = 8
const FROM = 16
const IN = 32
const AT = 64
const NEXT = 128
const STAMP = 256
const MOMENT = 512
const DAY_NAME = 1024
const SPAN = 2048
const SYNONYM = 4096

fn hints(string s):int {
    var out = 0
    var w = words_of(s)
    var n = w.len()
    var i = 0
    for i < n {
        var first = i == 0
        var last = i == n - 1
        var k = nth(w[i], 'until|till|til|since|+|-|from|after|before|in|at|ago|to|through|between|next|last|this|previous|midday|unix|timestamp|date|iso|iso8601|new')
        if k >= 0 && k < 11 && !first && !last {
            out |= k < 3 ? UNTIL : (k == 3 ? SINCE : (k < 6 ? SUM : (k < 9 ? FROM : (k == 9 ? IN : AT))))
        }
        if k == 11 && !first { out |= FROM }
        if k > 11 && k < 15 && !last { out |= SPAN }
        if k > 14 && k < 19 && first { out |= NEXT }
        if k == 18 || k == 19 { out |= SYNONYM }
        if k > 18 && k < 22 { out |= MOMENT }
        if k == 20 || k == 21 || (k > 21 && k < 25 && last && i > 0 && w[i - 1] == 'to') { out |= STAMP }
        if k == 25 && !last && str.starts(w[i + 1], 'year') { out |= MOMENT }
        out |= hints_in(w[i])
        i += 1
    }
    return out
}

fn hints_in(string w):int {
    var out = 0
    var points = 0
    var lines = 0
    var i = 0
    for i < w.len() {
        var c = w[i] as int
        if digit(c) { out |= DIGIT }
        if c == 46 { points += 1 }
        if c == 45 { lines += 1 }
        if c == 58 || c == 47 { out |= MOMENT }
        var end = i
        for end < w.len() && w[end] >= 97 && w[end] <= 122 {
            end += 1
        }
        if end - i > 1 {
            var name = w[i..end]
            if month(name) > 0 { out |= DAY_NAME | MOMENT }
            if weekday(name) > 0 || one_of(name, 'now|today|tomorrow|yesterday|noon|midnight|am|pm') || one_of(name, HOLIDAY_WORDS) { out |= MOMENT }
        }
        i = end > i ? end : i + 1
    }
    if points > 1 {
        out |= DAY_NAME | MOMENT
        if str.ends(w, '.m.') { out |= SYNONYM }
    }
    if lines > 1 { out |= MOMENT }
    return out
}

fn date_answer(string typed):answer_t {
    var none = answer_t{}
    var echo = trim(typed)
    var s = without_apostrophes(lower(echo))
    if s.len() == 0 { return none }
    // in 3 days
    if str.starts(s, 'in ') {
        var rest = lengths(s[3..s.len()])
        if rest.len() > 0 { s = str.cat(s[3..s.len()], ' from now') }
    }
    var h = hints(s)
    if (h & SYNONYM) > 0 {
        var w = words_of(replace(replace(s, 'a.m.', 'am'), 'p.m.', 'pm'))
        var i = 0
        for i < w.len() {
            if w[i] == 'previous' { w[i] = 'last' }
            if w[i] == 'midday' { w[i] = 'noon' }
            i += 1
        }
        s = join(w, ' ')
    }
    // A day alone, tomorrow, is something to search for.
    var edge = str.starts(s, 'the ') ? moment_t{} : boundary(s)
    var bare = (h & (AT | NEXT)) > 0 || (h & (DIGIT | MOMENT)) == (DIGIT | MOMENT) && holiday_year(s) > 0 || (h & (DIGIT | DAY_NAME)) == (DIGIT | DAY_NAME) && names_day(s) || looks_iso(s) || edge.ok
    if !bare && (h & (UNTIL | SINCE | FROM | IN | STAMP)) == 0 && ((h & MOMENT) == 0 || (h & (SUM | SPAN)) == 0) { return none }

    var q = join(words_of(s), ' ')
    var a = none
    if (h & STAMP) > 0 || (str.ends(q, ' to date') && looks_iso(q)) { a = timestamp(q, echo) }
    if !a.ok && (h & UNTIL) > 0 { a = interval(q, str.has(q, ' until ') ? ' until ' : (str.has(q, ' till ') ? ' till ' : ' til '), echo) }
    if !a.ok && (h & SINCE) > 0 { a = interval(q, ' since ', echo) }
    if !a.ok && (h & SUM) > 0 && (h & MOMENT) > 0 { a = sum(q, echo) }
    if !a.ok && (h & SPAN) > 0 && (h & MOMENT) > 0 { a = span(q, echo) }
    if !a.ok && (h & FROM) > 0 { a = away(q, echo) }
    if !a.ok && (h & IN) > 0 { a = weekday_in(q, echo) }
    if !a.ok && bare { a = bare_moment(q, echo) }
    return a
}

fn bare_moment(string s, string echo):answer_t {
    var m = moment(s, NEAREST)
    if !m.ok { return answer_t{} }
    return moment_card(echo, date_text(now), m.at, m.timed)
}

// The few words that say a moment alone.
fn timed_word(string query):answer_t {
    var s = lower(query)
    var a = answer_t{}
    if one_of(s, 'now|today|tomorrow|yesterday') { a = bare_moment(s, query) }
    if s == 'time' {
        a = card(query, date_text(now), zone_label(zone))
        a.text(clock_text(now, zone))
    }
    return a.ok ? timed(a) : a
}

// days until christmas, hours since 9am
fn interval(string s, string by, string echo):answer_t {
    var none = answer_t{}
    var i = str.find(s, by, 0)
    if i < 0 || str.find(s, by, i + by.len()) >= 0 { return none }
    var unit = span_of(s[0..i])
    if unit < 0 { return none }
    var past = by == ' since '
    var what = s[(i + by.len())..s.len()]
    var m = moment(what, past ? PAST : FUTURE)
    if !m.ok { m = day_and_month(what, past ? PAST : FUTURE) }
    if !m.ok { return none }
    f64 from = past ? m.at : now
    f64 to = past ? now : m.at
    var a = unit < BY_DAY ? card(echo, time_text(from), time_text(to)) : card(echo, date_text(from), date_text(to))
    a.spans(measured(from, to, unit), unit)
    return a
}

// 29.10 or 29/10, which is a date behind `until`.
fn day_and_month(string s, int which):moment_t {
    var none = moment_t{}
    var t = str.ends(s, '.') ? s[0..(s.len() - 1)] : s
    var by = has_byte(t, 47) ? 47 : 46
    var at = 0
    var d = piece(t, &at, by)
    var m = piece(t, &at, by)
    if at <= t.len() || d.len() > 2 || m.len() > 2 { return none }
    var day = whole(d)
    var month = whole(m)
    return day[0] && month[0] ? day_in_month(month[1], day[1], which) : none
}

// tomorrow + 3 weeks - 1 day, christmas - today, 5pm - 9am in minutes
fn sum(string typed, string echo):answer_t {
    var none = answer_t{}
    var s = typed
    ptr<unit_t> to = null
    var i = 0
    for i < 2 && to == null {
        var k = find_last(s, cell(' to | in ', i))
        if k >= 0 {
            to = unit(s[(k + 4)..s.len()])
            if to != null && to.kind == TIME { s = s[0..k] } else { to = null }
        }
        i += 1
    }
    var at = next_sign(s, 0)
    if at == s.len() { return none }
    var left = s[0..at]
    var second = next_sign(s, at + 3)
    var term = s[(at + 3)..second]
    var length = lengths(term)
    var number = real(term)
    var shifts = length.len() > 0 || number[0]
    var m = moment(left, shifts ? NEAREST : FUTURE)
    if m.ok && !shifts && m.timed { m = moment(left, NEAREST) }
    if !m.ok { return none }
    if to == null {
        var end = with_terms(m, s, at)
        if end.ok { return moment_card(echo, moment_text(m.at, m.timed), end.at, end.timed) }
    }
    // Between two moments; 5/2 - 1/2 are fractions.
    if s[at + 1] != 45 || !(to != null || m.timed || has_letter(left) || has_letter(s[(at + 3)..s.len()]) || has_byte(left, 45) || names_points(left)) { return none }
    var other = moment(term, m.timed ? NEAREST : FUTURE)
    if !other.ok { return none }
    var end = with_terms(m, s, second)
    if !end.ok { return none }
    var a = card(echo, moment_text(m.at, m.timed), '')
    if to != null {
        a.target = to.name
        var v = value_t{ok: true, amount: (end.at - other.at) / to.factor, unit: to}
        a.quantity(&v)
    } else {
        a.target = moment_text(other.at, other.timed)
        a.text(between(&other, &end))
    }
    return a
}

fn has_letter(string s):bool {
    var i = 0
    for i < s.len() {
        var g = glyph(s, i)
        if letter(g[0]) { return true }
        i += g[1]
    }
    return false
}

fn names_points(string s):bool {
    var a = atoms_of(s)
    return a.len() > 0 && has_points(a[0])
}

fn named_span(string s):int {
    if one_of(replace(s, ' ', ''), WORKDAYS) { return BY_WORKDAY }
    return has_byte(s, 32) ? -1 : span_of(s)
}

// The two ends of a span, 3 march to 5 may, and whether the last day belongs to it; behind a unit only `between` and `from` begin one.
fn span_ends(string s, bool led):(bool, string, string, bool) {
    var i = 0
    for i < 5 {
        var lead = cell('between |from |from ||', i)
        var by = cell(' and | to | through | through | to ', i)
        if str.starts(s, lead) && (i < 3 || !led) {
            var k = str.find(s, by, lead.len())
            if k >= 0 && str.find(s, by, k + by.len()) < 0 { return (true, s[lead.len()..k], s[(k + by.len())..s.len()], i == 2 || i == 3) }
        }
        i += 1
    }
    return (false, '', '', false)
}

// A time without a day: 9am, 17:30, noon.
fn is_clock(string s):bool {
    var a = atoms_of(s)
    if a.len() == 0 || a.len() > 2 { return false }
    var c = clock_in(a[0])
    if a.len() == 2 { return (a[1] == 'am' || a[1] == 'pm') && c[0] }
    return a[0] == 'noon' || a[0] == 'midnight' || (has_byte(a[0], 58) && c[0])
}

fn clock_today(f64 t):f64 {
    var c = clock_at(t) as int
    return at_clock(day_at(now), c / 3600, c / 60 % 60)
}

// weeks between 3 march and 5 may, 9am to 5pm, halfway from 1 may to 1 june, whole weeks from …
fn span(string typed, string echo):answer_t {
    var none = answer_t{}
    var s = typed
    var middle = str.starts(s, 'halfway ') || str.starts(s, 'midpoint ')
    if middle { s = s[(str.find(s, ' ', 0) + 1)..s.len()] }
    var round = !middle && str.starts(s, 'whole ')
    if round { s = s[6..s.len()] }
    var unit = -1
    var i = find_last(s, ' in ')
    if i >= 0 { unit = named_span(s[(i + 4)..s.len()]) }
    var led = false
    if unit >= 0 {
        s = s[0..i]
    } else {
        i = str.find(s, ' ', 0)
        if i >= 0 { unit = named_span(s[0..i]) }
        led = unit >= 0
        if led { s = s[(i + 1)..s.len()] }
    }
    var ends = span_ends(s, led)
    if !ends[0] { return none }
    var a = moment(ends[1], NEAREST)
    var b = moment(ends[2], NEAREST)
    if !a.ok || !b.ok { return none }
    if unit < 0 && !a.timed && !b.timed && !has_letter(ends[1]) && !has_letter(ends[2]) && !has_byte(ends[1], 45) && !has_byte(ends[2], 45) && !names_points(ends[1]) { return none }
    if is_clock(ends[1]) && is_clock(ends[2]) {
        a.at = clock_today(a.at)
        b.at = clock_today(b.at)
        if b.at <= a.at { b.at = add_days(b.at, 1) }
    }
    if middle {
        if unit >= 0 || ends[3] { return none }
        var timed = a.timed || b.timed
        f64 t = timed ? a.at + (b.at - a.at) / 2.0 : add_days(a.at, libc.round((days_between(day_at(a.at), day_at(b.at)) as f64) / 2.0) as int)
        return moment_card(echo, words.t('Midpoint'), t, timed)
    }
    if round && unit < 0 { return none }
    var out = card(echo, moment_text(a.at, a.timed), moment_text(b.at, b.timed))
    if ends[3] && !a.timed && !b.timed { b.at = add_days(b.at, 1) }
    if unit < 0 {
        out.text(between(&a, &b))
    } else if unit == BY_WORKDAY {
        var n = workdays(day_at(a.at), day_at(b.at))
        if !n[0] { return none }
        out.spans(n[1] as f64, unit)
    } else {
        f64 v = measured(a.at, b.at, unit)
        out.spans(round ? libc.trunc(v) : v, unit)
    }
    return out
}

// 3 days from today, 5 weekdays after easter, 2 weeks ago
fn away(string s, string echo):answer_t {
    var none = answer_t{}
    var i = -1
    var k = 0
    for k < 3 && i < 0 {
        i = str.find(s, cell(' from | after | before ', k), 0)
        k += 1
    }
    var from = ''
    if i >= 0 {
        from = s[(i + cell(' from | after | before ', k - 1).len())..s.len()]
    } else {
        if !str.ends(s, ' ago') { return none }
        i = s.len() - 4
    }
    var all = lengths(s[0..i])
    if all.len() == 0 { return none }
    var seconds = false
    var n = 0
    for n < all.len() {
        seconds = seconds || all[n].span == BY_SECOND
        n += 1
    }
    if from.len() == 0 { from = seconds ? 'now' : 'today' }
    var m = moment(from, FUTURE)
    if !m.ok { return none }
    var end = shifted(m, s[0..i], k == 3 ? -1 : 1)
    if !end.ok { return none }
    // Days from now are told as days.
    var timed = end.timed && (seconds || from != 'now')
    return moment_card(echo, moment_text(m.at, timed), end.at, timed)
}

// monday in 3 weeks: that of the week it is then.
fn weekday_in(string s, string echo):answer_t {
    var none = answer_t{}
    var i = str.find(s, ' in ', 0)
    if i < 0 { return none }
    var want = weekday(trim(s[0..i]))
    var all = lengths(s[(i + 4)..s.len()])
    if want == 0 || all.len() != 1 || all[0].span < BY_DAY || all[0].span == BY_WORKDAY { return none }
    var t = on(midnight(day_at(now)), &all[0], 1)
    if !t[0] { return none }
    var day = day_at(t[1])
    day += after_down(want - here.first_day, 7) - after_down(weekday_of(day) - here.first_day, 7)
    return moment_card(echo, date_text(now), midnight(day), false)
}

// --- facts ------------------------------------------------------------------------------------------------------------------

// What is asked, 0 week of the year, 1 day of the year, 2 week of the month, 3 day of the month, 4 weekday, 5 age; the longest first.
const FACTS = `what day of the year is it|1
what day of year is it|1
what week number is it|0
what week of the year is it|0
what week is it|0
current week number|0
week of the year|0
week of year|0
week of the month|2
week of month|2
day of the month|3
day of month|3
day of the year|1
day of the week|4
week number|0
day of year|1
day number|1
weekday|4
born on|5
born|5
age of|5
age|5`

// week number, day of the year 3 march, age 1990-05-03, days left in the year
fn date_fact(string typed):answer_t {
    var none = answer_t{}
    if typed.len() > 64 || !has_byte('wdabchmsWDABCHMS', typed[0] as int) || !has_byte(typed, 32) { return none }
    var w = words_of(lower(typed))
    var q = join(w, ' ')
    var a = period_count(w, q)
    if !a.ok && w[0] == 'week' { a = week_span(w, q) }
    if a.ok { return a }
    var at = 0
    var ask = -1
    var rest = ''
    for at < FACTS.len() && ask < 0 {
        var row = piece(FACTS, &at, 10)
        var phrase = cell(row, 0)
        if str.starts(q, phrase) && (q.len() == phrase.len() || q[phrase.len()] == 32) {
            ask = str.number(cell(row, 1))
            rest = trim(q[phrase.len()..q.len()])
        }
    }
    if ask < 0 || (ask == 5 && rest.len() == 0) { return none }
    var i = 0
    for i < 3 && ask != 5 {
        var lead = cell('of |for |on ', i)
        if str.starts(rest, lead) { rest = rest[lead.len()..rest.len()] }
        i += 1
    }
    var m = rest.len() == 0 ? whole_day(day_at(now)) : moment(rest, NEAREST)
    if !m.ok { return none }
    var day = day_at(m.at)
    var d = date_of(day)
    if ask == 4 {
        a = card(q, told(m.at, 'd MMMM, yyyy'), words.t('Day of the Week'))
        a.text(weekday_text(m.at))
        return a
    }
    a = card(q, told(m.at, 'EEEE, d MMMM, yyyy'), words.t(cell('Week of the Year|Day of the Year|Week of the Month|Day of the Month||Age', ask)))
    if ask == 5 {
        // A birthday without its year could be any.
        if !writes_year(rest) || m.at > now { return none }
        var today = date_of(day_at(now))
        var years = today.year - d.year
        if add_months(m.at, years * 12) > now { years -= 1 }
        a.number(years as f64, years == 1 ? ' year' : ' years')
        return a
    }
    var n = d.day
    if ask == 0 {
        var week = week_of(day)
        n = week[0]
    }
    if ask == 1 { n = day - day_of(d.year, 1, 1) + 1 }
    if ask == 2 { n = down(day - first_week(day_of(d.year, d.month, 1)), 7) + 1 }
    a.number(n as f64, '')
    return a
}

fn writes_year(string s):bool {
    var i = 0
    for i < s.len() {
        var end = digits_end(s, i)
        if end - i > 3 { return true }
        i = end + 1
    }
    return false
}

// week 30, week 5 2027
fn week_span(vec<string> w, string q):answer_t {
    var none = answer_t{}
    if w.len() < 2 || w.len() > 3 { return none }
    var n = whole(w[1])
    var this = week_of(day_at(now))
    var year = (true, this[1])
    if w.len() == 3 { year = whole(w[2]) }
    if !n[0] || n[1] < 1 || n[1] > 53 || !year[0] || year[1] < 1 || year[1] > 9999 { return none }
    var day = first_week(day_of(year[1], 1, 1)) + (n[1] - 1) * 7
    var week = week_of(day)
    if week[0] != n[1] { return none }
    var a = card(q, str.of(year[1]), words.t('Week of the Year'))
    a.text(str.cat3(told(midnight(day), 'EEE, d MMM'), ' – ', told(midnight(day + 6), 'EEE, d MMM, yyyy')))
    return a
}

// days in february, hours left in the year
fn period_count(vec<string> w, string q):answer_t {
    var none = answer_t{}
    if w.len() < 3 { return none }
    var unit = nth(w[0], 'second|minute|hour|day|week|workday|seconds|minutes|hours|days|weeks|workdays||mins|hrs|||weekdays||||||businessdays') % 6
    if unit < 0 || w[0].len() == 0 { return none }
    var left = one_of(w[1], 'left|remaining')
    var at = left ? 2 : 1
    if w.len() < at + 2 || w[at] != 'in' { return none }
    var s = join(w[(at + 1)..w.len()], ' ')

    // The period: its first day and the one after its last.
    var letters = 'yyyy'
    var today = date_of(day_at(now))
    var from = day_of(today.year, 1, 1)
    var to = day_of(today.year + 1, 1, 1)
    var k = nth(s, 'the year|this year|year|the month|this month|month|today|the day')
    var year = whole(s)
    if k < 0 && s.len() == 4 && year[0] {
        from = day_of(year[1], 1, 1)
        to = day_of(year[1] + 1, 1, 1)
    } else if k > 5 {
        letters = 'EEEE, d MMMM'
        from = day_at(now)
        to = from + 1
    } else if k < 0 || k > 2 {
        if k < 0 {
            var m = moment(str.cat('1 ', s), NEAREST)
            if !m.ok { return none }
            today = date_of(day_at(m.at))
        }
        letters = 'MMMM yyyy'
        from = day_of(today.year, today.month, 1)
        to = day_of(today.month == 12 ? today.year + 1 : today.year, today.month % 12 + 1, 1)
    }
    var a = card(q, told(midnight(from), letters), words.t(left ? 'Remaining' : 'Total'))
    f64 start = midnight(from)
    f64 end = midnight(to)
    if left && start < now {
        if now >= end { return none }
        // What is left of today is no whole day.
        from = day_at(now) + 1
        start = now
    }
    f64 v = (end - start) / seconds_in(unit < BY_DAY ? unit : 0)
    if unit >= BY_DAY { v = (days_between(from, to) as f64) / (unit == BY_WEEK ? 7.0 : 1.0) }
    if unit == BY_WORKDAY {
        var n = workdays(from, to)
        if !n[0] { return none }
        v = n[1] as f64
    }
    a.spans(v, unit)
    return a
}
