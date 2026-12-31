// zone.x: the clocks of other places: time in tokyo, 5pm london in sf + 2h, 9am-5pm et in cet, diff paris and lima
mod calc

import libc
import nacoo.src.mac
import nacoo.src.str
import nacoo.src.words

// --- places -----------------------------------------------------------------------------------------------------------------

// The zone of a place, '' for none.
fn zone_named(string s):string {
    var row = find(ZONES, s)
    var id = ''
    if row >= 0 {
        var name = field(ZONES, row, 0)
        // With the zero that the system wants at the end.
        id = str.at(name.ref(), name.len())
    } else {
        id = zone_by_hours(s)
    }
    if id.len() == 0 || mac.ahead(id, here.now) == mac.NO_ZONE { return '' }
    return id
}

fn zone_of(vec<string> w):string {
    if w.len() == 0 { return '' }
    var s = join(w, ' ')
    return zone_named(ascii(s) ? s : mac.fold(s))
}

// utc+5, gmt-5:30
fn zone_by_hours(string s):string {
    if s.len() < 5 || !(str.starts(s, 'utc') || str.starts(s, 'gmt')) || (s[3] != 43 && s[3] != 45) { return '' }
    var i = str.find(s, ':', 4)
    var end = i < 0 ? s.len() : i
    var h = whole(s[4..end])
    if end < 5 || end > 6 || !h[0] || h[1] < 0 || h[1] > 14 { return '' }
    var m = (true, 0)
    if i >= 0 {
        if s.len() != i + 3 { return '' }
        m = whole(s[(i + 1)..s.len()])
        if !m[0] || m[1] < 0 || m[1] > 59 { return '' }
    }
    var o = str.buf()
    o.add('GMT')
    o.byte(s[3] as int)
    o.pad2(h[1])
    o.pad2(m[1])
    return o.done()
}

// The city of a zone, or the hours from UTC.
fn zone_label(string id):string {
    if id == 'GMT' || id == 'UTC' { return 'UTC' }
    if str.starts(id, 'GMT+') || str.starts(id, 'GMT-') {
        var minutes = mac.ahead(id, here.now) / 60
        if minutes == 0 { return 'UTC' }
        var o = str.buf()
        o.add(minutes < 0 ? 'UTC-' : 'UTC+')
        if minutes < 0 { minutes = -minutes }
        o.num(minutes / 60)
        if minutes % 60 > 0 {
            o.byte(58)
            o.pad2(minutes % 60)
        }
        return o.done()
    }
    return replace(id[(find_last(id, '/') + 1)..id.len()], '_', ' ')
}

#inline never
fn clock_text(f64 t, string id):string { return mac.moment(t + TO_1970, id, 'jmm', true, here.locale) }

fn day_text(f64 t, string id):string {
    var home = zone
    zone = id
    var s = date_text(t)
    zone = home
    return s
}

fn day_in(f64 t, string id):int { return libc.floor((t + mac.ahead(id, t + TO_1970) as f64) / DAY) as int }

// (tomorrow), where that is another day than here.
fn day_note(f64 t, string from, string to):string {
    var days = day_in(t, to) - day_in(t, from)
    return days == 0 ? '' : str.cat3(' (', mac.days_away(days, here.locale), ')')
}

// --- clocks -----------------------------------------------------------------------------------------------------------------

// 5pm, 5:30pm, 17:30; a number alone is none.
fn clock_word(string w):(bool, int, int) {
    var s = w
    var half = half_off(&s)
    var none = (false, 0, 0)
    if half == 0 && !has_byte(s, 58) { return none }
    var from = 0
    for from < s.len() && s[from] == 58 {
        from += 1
    }
    s = s[from..s.len()]
    var i = str.find(s, ':', 0)
    var h = whole(i < 0 ? s : s[0..i])
    var m = (true, 0)
    if i >= 0 && i + 1 < s.len() { m = whole(s[(i + 1)..s.len()]) }
    if !h[0] || !m[0] || m[1] < 0 || m[1] > 59 { return none }
    return of_day((true, h[1], m[1]), half)
}

fn is_clock_word(string w):bool {
    var c = clock_word(w)
    return c[0]
}

// 2h, 90 min, and with `hours` a number alone: in seconds.
fn seconds_of(string text, bool hours):(bool, f64) {
    var s = replace(text, ' ', '')
    var end = digits_end(s, 0)
    var n = whole(s[0..end])
    if !n[0] || n[1] >= 100000 { return (false, 0.0) }
    var unit = s[end..s.len()]
    var i = unit == 'm' ? 1 : 0
    for i < 3 && unit != 'm' && !one_of(unit, one_span(i)) {
        i += 1
    }
    if unit.len() == 0 && hours { i = 2 }
    if i == 3 { return (false, 0.0) }
    return (true, (n[1] as f64) * seconds_in(i))
}

// Takes + 2h or - 30 min off the end.
fn shift_off(ptr<string> s):f64 {
    var all = *s
    var i = 0
    for i < 2 {
        var at = find_last(all, i == 0 ? ' + ' : ' - ')
        if at >= 0 {
            var by = seconds_of(all[(at + 3)..all.len()], true)
            if by[0] {
                *s = all[0..at]
                return i == 0 ? by[1] : -by[1]
            }
        }
        i += 1
    }
    return 0.0
}

// Whether there is a colon, or am or pm behind a digit or a blank.
fn hints_at_clock(string s):bool {
    var i = 0
    for i < s.len() {
        if s[i] == 58 { return true }
        if i > 1 && (s[i] | 32) == 109 && ((s[i - 1] | 32) == 97 || (s[i - 1] | 32) == 112) && (s[i - 2] == 32 || digit(s[i - 2] as int)) { return true }
        i += 1
    }
    return false
}

// Whether a query can end in this word: a place, the last word of one, or a length of time.
fn ends_place(string word):bool {
    var w = ascii(word) ? word : mac.fold(word)
    if zone_named(w).len() > 0 { return true }
    var by = seconds_of(w, true)
    return by[0] || w == 'm' || one_of(w, one_span(0)) || one_of(w, one_span(1)) || one_of(w, one_span(2)) || lies(ZONES, w, true) >= 0
}

// --- questions --------------------------------------------------------------------------------------------------------------

fn zone_answer(string raw):answer_t {
    var none = answer_t{}
    if count(raw) > 128 { return none }
    var w = words_of(lower(raw))
    var n = w.len()
    if n < 2 { return none }
    var plain_words = without_now(w)
    if plain_words.len() < n { return zone_answer(join(plain_words, ' ')) }
    var other = when_query(w)
    if other.len() == 0 { other = time_query(w) }
    if other.len() > 0 { return zone_answer(other) }
    var a = date_there(w)
    if a.ok { return a }
    var s = trim(lower(raw))
    if has_byte(raw, 44) {
        a = world_clock(s)
        if a.ok { return a }
    }
    if hints_at_clock(raw) {
        a = clock_range(w)
        if a.ok { return a }
        a = dated_clock(s)
        if a.ok { return a }
    }
    var i = 0
    for i < n && !one_of(w[i], 'in|to|at|diff|difference') {
        i += 1
    }
    if i == n && !is_clock_word(w[0]) && !is_clock_word(str.cat(w[0], w[1])) { return none }
    // The last word decides: 10 km to mi has a `to` as well.
    if !ends_place(w[n - 1]) { return none }
    a = difference(w)
    if a.ok { return a }

    f64 shift = shift_off(&s)
    w = words_of(s)
    if w.len() < 2 { return none }
    var to = zone
    var from = w
    var lasts = false
    i = last_of(w, 'in|to|at')
    if i >= 0 {
        var place = w[(i + 1)..w.len()]
        from = w[0..i]
        to = zone_of(place)
        if to.len() == 0 {
            // time in 4 hours: here.
            var by = seconds_of(join(place, ' '), false)
            if !by[0] { return none }
            to = zone
            lasts = true
            shift += by[1]
        }
    } else {
        if w[1] == 'am' || w[1] == 'pm' {
            from = strings()
            from.push(str.cat(w[0], w[1]))
            i = 2
            for i < w.len() {
                from.push(w[i])
                i += 1
            }
        }
        if !is_clock_word(from[0]) || zone_of(from[1..from.len()]).len() == 0 { return none }
    }
    var given = time_there(from, !lasts)
    if !given[0] { return none }
    f64 t = given[1] + shift
    a = card(clock_text(t, given[2]), zone_label(given[2]), zone_label(to))
    a.copied = clock_text(t, to)
    a.shown = str.cat(a.copied, day_note(t, given[2], to))
    return a
}

// `local time in …` and `time now in …` ask for the time.
fn without_now(vec<string> w):vec<string> {
    var n = w.len()
    if n < 3 { return w }
    var skip = -1
    if w[0] == 'local' && w[1] == 'time' { skip = 0 } else if w[n - 2] == 'local' && w[n - 1] == 'time' { skip = n - 2 }
    var out = left_out(w, skip)
    n = out.len()
    if n < 3 || out[0] != 'time' { return out }
    return left_out(out, out[1] == 'now' ? 1 : (out[n - 1] == 'now' ? n - 1 : -1))
}

fn left_out(vec<string> w, int skip):vec<string> {
    var out = strings()
    var i = 0
    for i < w.len() {
        if i != skip { out.push(w[i]) }
        i += 1
    }
    return out
}

// time in tokyo when it's 5pm in london: 5pm london in tokyo
fn when_query(vec<string> w):string {
    var i = index_of(w, 'when')
    if i < 0 { return '' }
    var asked = without(w[0..i], 'what|whats|is|it|its|it\'s|it’s')
    var given = without(w[(i + 1)..w.len()], 'what|whats|is|it|its|it\'s|it’s|in|at')
    if asked.len() == 0 || asked[0] != 'time' || given.len() < 2 { return '' }
    var from = asked.len() > 1 && (asked[1] == 'in' || asked[1] == 'at') ? 2 : 1
    var place = asked[from..asked.len()]
    if zone_of(place).len() == 0 { return '' }
    return str.cat3(join(given, ' '), ' in ', join(place, ' '))
}

// tokyo time, timezone in lima, paris time to tokyo
fn time_query(vec<string> w):string {
    if w[0] == 'time' || w[0] == 'timezone' {
        var place = w[(w[0] == 'timezone' && w[1] == 'in' ? 2 : 1)..w.len()]
        if zone_of(place).len() > 0 { return str.cat('time in ', join(place, ' ')) }
    }
    var to = index_of(w, 'to')
    var end = to < 0 ? w.len() : to
    if end > 1 && w[end - 2] == 'time' && w[end - 1] == 'zone' { end -= 2 } else if end > 0 && (w[end - 1] == 'time' || w[end - 1] == 'timezone') { end -= 1 } else { return '' }
    var place = w[0..end]
    if zone_of(place).len() == 0 { return '' }
    if to < 0 { return str.cat('time in ', join(place, ' ')) }
    var other = w[(to + 1)..w.len()]
    if zone_of(other).len() == 0 { return '' }
    return str.cat(str.cat3('time ', join(place, ' '), ' to '), join(other, ' '))
}

// date in tokyo, tokyo date
fn date_there(vec<string> w):answer_t {
    var none = answer_t{}
    var n = w.len()
    var place = w
    if w[0] == 'date' { place = w[(w[1] == 'in' || w[1] == 'at' ? 2 : 1)..n] } else if w[n - 1] == 'date' { place = w[0..(n - 1)] } else { return none }
    var id = zone_of(place)
    if id.len() == 0 { return none }
    var a = card(join(w, ' '), words.t('Date'), zone_label(id))
    a.text(mac.moment(here.now, id, 'EEEE, d MMMM', false, here.locale))
    return a
}

// diff paris, difference between london and tokyo
fn difference(vec<string> all):answer_t {
    var none = answer_t{}
    var w = all[(all[0] == 'time' ? 1 : 0)..all.len()]
    if w.len() < 2 || !one_of(w[0], 'diff|difference') { return none }
    w = w[(w[1] == 'between' ? 2 : 1)..w.len()]
    var from = ''
    var to = ''
    var i = 0
    for i < w.len() && w[i] != 'and' && w[i] != '&' {
        i += 1
    }
    if i < w.len() {
        from = zone_of(w[0..i])
        to = zone_of(w[(i + 1)..w.len()])
    } else {
        // Without `and`, where both parts are places.
        i = 1
        for i < w.len() && (from.len() == 0 || to.len() == 0) {
            from = zone_of(w[0..i])
            to = zone_of(w[i..w.len()])
            i += 1
        }
    }
    if from.len() == 0 || to.len() == 0 {
        from = zone
        to = zone_of(w)
        if to.len() == 0 { return none }
    }
    var minutes = (mac.ahead(to, here.now) - mac.ahead(from, here.now)) / 60
    var o = str.buf()
    o.byte(minutes < 0 ? 45 : 43)
    if minutes < 0 { minutes = -minutes }
    o.num(minutes / 60)
    o.byte(104)
    if minutes % 60 > 0 {
        o.byte(32)
        o.num(minutes % 60)
        o.byte(109)
    }
    var a = card(clock_text(now, from), zone_label(from), zone_label(to))
    a.copied = o.done()
    a.shown = str.cat(str.cat3(clock_text(now, to), ' (', a.copied), ')')
    return a
}

// The moment of `5pm london`, `time in 4 hours in sf`, `now`, and the zone it is told in.
fn time_there(vec<string> words, bool joins):(bool, f64, string) {
    var none = (false, 0.0, '')
    var w = without(words, 'what|whats|the|is|it|current')
    f64 shift = 0.0
    var i = last_of(w, 'in|at')
    if i >= 0 && i + 1 < w.len() {
        var by = seconds_of(join(w[(i + 1)..w.len()], ' '), false)
        if by[0] {
            shift = by[1]
            w = w[0..i]
        }
    }
    if w.len() == 0 { return none }
    var head = w[0]
    var at = 1
    if w.len() > 1 && (w[1] == 'am' || w[1] == 'pm') {
        if str.ends(head, 'am') || str.ends(head, 'pm') { return none }
        head = str.cat(head, w[1])
        at = 2
    }
    var anytime = one_of(head, 'time|now|clock')
    var c = clock_word(head)
    if !anytime && !c[0] { return none }
    if joins && at < w.len() && (w[at] == 'in' || w[at] == 'at') {
        at += 1
        if at == w.len() { return none }
    }
    var id = at == w.len() ? zone : zone_of(w[at..w.len()])
    if id.len() == 0 { return none }
    if anytime { return (true, now + shift, id) }
    var home = zone
    zone = id
    var day = day_at(now)
    f64 t = instant(day, (c[1] * 3600 + c[2] * 60) as f64)
    var there = clock_at(t) as int == c[1] * 3600 + c[2] * 60 && day_at(t) == day
    zone = home
    return (there, t + shift, id)
}

// --- a day and a clock, spans and several places ----------------------------------------------------------------------------

// Where the words of the place begin that the answer is for, with `in` or `to` before it; the end when there is none.
fn place_from(vec<string> w):int {
    var i = last_of(w, 'in|to')
    return i > 0 && zone_of(w[(i + 1)..w.len()]).len() > 0 ? i : w.len()
}

// 1 pm as one word; `at` and `on` say nothing.
fn clock_words(vec<string> w):vec<string> {
    var out = strings()
    var i = 0
    for i < w.len() {
        var n = out.len()
        if (w[i] == 'am' || w[i] == 'pm') && n > 0 && is_clock_word(out[n - 1]) && is_clock_word(str.cat(out[n - 1], w[i])) {
            out[n - 1] = str.cat(out[n - 1], w[i])
        } else if w[i] != 'at' && w[i] != 'on' {
            out.push(w[i])
        }
        i += 1
    }
    return out
}

// The next place in `w`, the longest first and the last of these, that leaves `least` words: `*size` and `*at` say where the one before
// it stood.
fn next_place(vec<string> w, int least, ptr<int> size, ptr<int> at):string {
    if *size == 0 {
        *size = w.len() - least < 3 ? w.len() - least : 3
        *at = w.len() - *size + 1
    }
    for *size > 0 {
        *at -= 1
        if *at < 0 {
            *size -= 1
            *at = w.len() - *size + 1
            continue
        }
        var id = zone_of(w[*at..(*at + *size)])
        if id.len() > 0 { return id }
    }
    return ''
}

fn without_place(vec<string> w, int at, int size):vec<string> {
    var out = strings()
    var i = 0
    for i < w.len() {
        if i < at || i >= at + size { out.push(w[i]) }
        i += 1
    }
    return out
}

// The moment that `s` is by the clocks of a zone; none when it has no time.
fn moment_there(string s, string id):moment_t {
    var home = zone
    zone = id
    var m = moment(s, NEAREST)
    zone = home
    if !m.timed { m.ok = false }
    return m
}

// oct 28 at 1pm et, tomorrow 3pm pst in tokyo
fn dated_clock(string typed):answer_t {
    var none = answer_t{}
    var s = typed
    f64 shift = shift_off(&s)
    var all = words_of(s)
    if all.len() < 3 { return none }
    var end = place_from(all)
    var to = end < all.len() ? zone_of(all[(end + 1)..all.len()]) : zone
    var w = clock_words(all[0..end])
    if w.len() < 3 { return none }
    var size = 0
    var at = 0
    for true {
        var id = next_place(w, 2, &size, &at)
        if id.len() == 0 { return none }
        var rest = without_place(w, at, size)
        var n = rest.len()
        var day = ''
        if is_clock_word(rest[n - 1]) {
            day = str.cat3(join(rest[0..(n - 1)], ' '), ' at ', rest[n - 1])
        } else if is_clock_word(rest[0]) {
            day = str.cat3(join(rest[1..n], ' '), ' at ', rest[0])
        } else {
            continue
        }
        var m = moment_there(day, id)
        if !m.ok { continue }
        f64 t = m.at + shift
        var a = card(with_time(day_text(t, id), clock_text(t, id)), zone_label(id), zone_label(to))
        a.text(with_time(day_text(t, to), clock_text(t, to)))
        return a
    }
    return none
}

// 9am-5pm is three words, 2026-10-28 is one.
fn hyphen_words(vec<string> w):vec<string> {
    var out = strings()
    var i = 0
    for i < w.len() {
        var p = filled(replace(w[i], '–', '-'), 45)
        if p.len() == 2 && is_clock_word(p[0]) && is_clock_word(p[1]) {
            out.push(p[0])
            out.push('-')
            out.push(p[1])
        } else {
            out.push(w[i])
        }
        i += 1
    }
    return out
}

// 9am-5pm et in cet, 9am to 5pm london in tokyo
fn clock_range(vec<string> typed):answer_t {
    var none = answer_t{}
    var all = hyphen_words(typed)
    if all.len() < 3 { return none }
    var end = place_from(all)
    var to = end < all.len() ? zone_of(all[(end + 1)..all.len()]) : zone
    var w = clock_words(all[0..end])
    var i = 0
    for i + 2 < w.len() && !(is_clock_word(w[i]) && one_of(w[i + 1], '-|to|until') && is_clock_word(w[i + 2])) {
        i += 1
    }
    if i + 2 >= w.len() { return none }
    var first = w[i]
    var last = w[i + 2]
    w = without_place(w, i, 3)
    var size = 0
    var at = 0
    for true {
        var id = next_place(w, 0, &size, &at)
        if id.len() == 0 { break }
        var a = range_there(id, to, without_place(w, at, size), first, last)
        if a.ok { return a }
    }
    return range_there(zone, to, w, first, last)
}

fn range_there(string from, string to, vec<string> day, string first, string last):answer_t {
    var none = answer_t{}
    if from == to || (zone_label(from) == 'UTC' && zone_label(to) == 'UTC') { return none }
    var name = day.len() == 0 ? 'today' : join(day, ' ')
    var a = moment_there(str.cat3(name, ' at ', first), from)
    var b = moment_there(str.cat3(name, ' at ', last), from)
    if !a.ok || !b.ok { return none }
    if b.at <= a.at {
        var home = zone
        zone = from
        b.at = add_days(b.at, 1)
        // Where the clock is set forward that time can be missing.
        var c = clock_word(last)
        var kept = libc.floor(clock_at(b.at) / 60.0) as int == c[1] * 60 + c[2]
        zone = home
        if !kept { return none }
    }
    var out = card(range_text(&a, &b, from, day.len() > 0), zone_label(from), zone_label(to))
    out.copied = range_text(&a, &b, to, day.len() > 0)
    out.shown = day.len() > 0 ? out.copied : str.cat(out.copied, day_note(a.at, from, to))
    return out
}

fn range_text(ptr<moment_t> a, ptr<moment_t> b, string id, bool dated):string {
    var s = str.cat3(clock_text(a.at, id), ' – ', clock_text(b.at, id))
    return dated ? str.cat3(day_text(a.at, id), ', ', s) : s
}

// 1pm et in london, tokyo and sydney
fn world_clock(string s):answer_t {
    var none = answer_t{}
    var i = find_last(s, ' in ')
    var k = find_last(s, ' to ')
    if k > i { i = k }
    if i < 0 { return none }
    var places = filled(replace(s[(i + 4)..s.len()], ' and ', ','), 44)
    if places.len() < 2 || places.len() > 6 { return none }
    var out = none
    k = 0
    for k < places.len() {
        var place = trim(places[k])
        if place.len() == 0 { return none }
        var a = zone_answer(str.cat3(s[0..i], ' in ', place))
        if !a.ok { return none }
        var copied = str.cat3(a.target, ' ', a.copied)
        if k == 0 {
            out = a
            out.copied = copied
        } else {
            out.target = str.cat3(out.target, ' · ', a.target)
            out.shown = str.cat3(out.shown, ' · ', a.shown)
            out.copied = str.cat3(out.copied, ', ', copied)
        }
        k += 1
    }
    return out
}
