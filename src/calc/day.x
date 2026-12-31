// day.x: the calendar: days and clocks in a zone, as the one of macOS has them, and the holidays
mod calc

import libc
import nacoo.src.mac
import nacoo.src.str
import nacoo.src.words

// Instants are seconds since 2001, as in macOS, so that what is rounded comes out the same. Days are counted from there too; the first one
// was a Monday.
const TO_1970 = 978307200.0
const DAY = 86400.0

// Whose clocks are read, and when that is: those of the place, unless a query names others.
string zone = ''
f64 now = 0.0

fn ahead(f64 t):f64 { return mac.ahead(zone, t + TO_1970) as f64 }

// The calendar begins on the first of January of the year 4713 before Christ, and formats nothing that is before the other one.
const FIRST = -2451911
const NEVER = -2133158343

#inline never
fn day_at(f64 t):int {
    var day = libc.floor((t + ahead(t)) / DAY) as int
    return day < FIRST ? FIRST : day
}

// The seconds since midnight, by the clock.
fn clock_at(f64 t):f64 {
    if t < (FIRST as f64) * DAY { return 0.0 }
    f64 wall = t + ahead(t)
    return wall - libc.floor(wall / DAY) * DAY
}

// When the clock of a day says so many seconds. Of a time that comes twice the first; one that is skipped is as much later.
fn instant(int day, f64 clock):f64 {
    f64 wall = (day as f64) * DAY + clock
    f64 before = ahead(wall - DAY)
    if ahead(wall - before) == before { return wall - before }
    f64 behind = ahead(wall + DAY)
    if ahead(wall - behind) == behind { return wall - behind }
    return wall - before
}

// The same, but for a time that is skipped the first there is after it.
fn at_clock(int day, int hour, int minute):f64 {
    f64 clock = (hour * 3600 + minute * 60) as f64
    f64 t = instant(day, clock)
    f64 late = t + ahead(t) - (day as f64) * DAY - clock
    if late <= 0.0 { return t }
    f64 then = ahead(t)
    f64 low = t - late
    f64 high = t
    for high - low > 1.0 {
        f64 m = libc.floor((low + high) / 2.0)
        if ahead(m) == then { high = m } else { low = m }
    }
    return high
}

fn midnight(int day):f64 { return instant(day, 0.0) }

// a / b, rounded down.
#inline never
fn down(int a, int b):int { return a >= 0 ? a / b : -((b - 1 - a) / b) }
fn after_down(int a, int b):int { return a - down(a, b) * b }

type date_t = struct {
    int year
    int month
    int day
}

// From here on the calendar is Gregorian: 15 October 1582.
const GREGORIAN = -152750
// 2001 in days since the first of March of the year 0; years begin in March here, so that a leap day is their last.
const TO_2001 = 730791

#inline never
fn day_of(int year, int month, int day):int {
    var y = year
    if month < 3 { y -= 1 }
    var n = 365 * y + down(y, 4) + (153 * ((month + 9) % 12) + 2) / 5 + day - 1 - TO_2001
    var g = n - down(y, 100) + down(y, 400)
    return g >= GREGORIAN ? g : n - 2
}

fn date_of(int day):date_t {
    var y = 0
    var left = 0
    if day >= GREGORIAN {
        var n = day + TO_2001
        var rest = after_down(n, 146097)
        var k = (rest - rest / 1460 + rest / 36524 - rest / 146096) / 365
        y = down(n, 146097) * 400 + k
        left = rest - 365 * k - k / 4 + k / 100
    } else {
        var n = day + TO_2001 + 2
        var rest = after_down(n, 1461)
        var k = (rest - rest / 1460) / 365
        y = down(n, 1461) * 4 + k
        left = rest - 365 * k
    }
    var m = (5 * left + 2) / 153
    return date_t{year: m < 10 ? y : y + 1, month: m < 10 ? m + 3 : m - 9, day: left - (153 * m + 2) / 5 + 1}
}

// As it is written: before the year 1 comes the year 1 before Christ.
fn year_at(f64 t):int {
    var d = date_of(day_at(t))
    return d.year > 0 ? d.year : 1 - d.year
}

// 1 is Sunday.
fn weekday_of(int day):int { return after_down(day + 1, 7) + 1 }

fn is_weekend(int day):bool { return weekday_of(day) == 1 || weekday_of(day) == 7 }

// The first day of the first week of what begins with `day`, a year or a month: often it is a little earlier or later.
fn first_week(int day):int {
    var back = after_down(weekday_of(day) - here.first_day, 7)
    return 7 - back >= here.min_days ? day - back : day - back + 7
}

// The week of its year that a day is in, and that year.
fn week_of(int day):(int, int) {
    var d = date_of(day)
    var y = d.year + 1
    for day < first_week(day_of(y, 1, 1)) {
        y -= 1
    }
    return ((day - first_week(day_of(y, 1, 1))) / 7 + 1, y)
}

// So many days on, at the same time by the clock.
fn add_days(f64 t, int days):f64 {
    f64 then = t + (days as f64) * DAY
    f64 change = ahead(t) - ahead(then)
    if change == 0.0 { return then }
    // Where that time is skipped, it is later by as much.
    if change < 0.0 && ahead(then + change) != ahead(then) { return then }
    return then + change
}

// So many months on, or on the last day of the month when it has no such day.
fn add_months(f64 t, int months):f64 {
    var d = date_of(day_at(t))
    var m = d.year * 12 + d.month - 1 + months
    var first = day_of(down(m, 12), after_down(m, 12) + 1, 1)
    var next = day_of(down(m + 1, 12), after_down(m + 1, 12) + 1, 1)
    var day = first + d.day - 1
    return instant(day < next ? day : next - 1, clock_at(t))
}

// Days that are no weekend: whole weeks at once, the rest one by one.
fn add_workdays(f64 from, int count):f64 {
    var step = count < 0 ? -1 : 1
    var left = count * step
    f64 t = from
    var weekend = is_weekend(day_at(t))
    for left > 0 && weekend {
        t = add_days(t, step)
        weekend = is_weekend(day_at(t))
        if !weekend { left -= 1 }
    }
    t = add_days(t, left / 5 * 7 * step)
    left = left % 5
    for left > 0 {
        t = add_days(t, step)
        if !is_weekend(day_at(t)) { left -= 1 }
    }
    return t
}

const MOST_WORKDAYS = 10000

// Whole ones from midnight to midnight: after a midnight that the clock skips there is one less.
fn days_between(int a, int b):int { return a < b && clock_at(midnight(a)) > clock_at(midnight(b)) ? b - a - 1 : b - a }

// Those from one day up to another; false when it is too long a time.
fn workdays(int a, int b):(bool, int) {
    var first = a < b ? a : b
    var n = days_between(first, a < b ? b : a)
    if n > MOST_WORKDAYS { return (false, 0) }
    var count = n / 7 * 5
    var i = 0
    for i < n % 7 {
        if !is_weekend(first + i) { count += 1 }
        i += 1
    }
    return (true, a <= b ? count : -count)
}

// --- names ------------------------------------------------------------------------------------------------------------------

// The number of a month, 0 for none: its name or the first three letters.
fn month(string w):int {
    if w.len() < 3 { return 0 }
    if w.len() == 3 { return nth(w, 'jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec') + 1 }
    if w == 'sept' { return 9 }
    return nth(w, 'january|february|march|april|may|june|july|august|september|october|november|december') + 1
}

fn weekday(string w):int {
    if w.len() < 3 { return 0 }
    if w.len() == 3 { return nth(w, 'sun|mon|tue|wed|thu|fri|sat') + 1 }
    if w == 'tues' { return 3 }
    if w == 'thurs' { return 5 }
    return nth(w, 'sunday|monday|tuesday|wednesday|thursday|friday|saturday') + 1
}

// --- holidays ---------------------------------------------------------------------------------------------------------------

// F: month and day; E, O: days from Easter, from that of the Orthodox; M: the field in #moons, and days from there.
const HOLIDAYS = 'christmas=F1225|christmas day=F1225|xmas=F1225|christmas eve=F1224|boxing day=F1226|new year=F101|new years=F101|new years day=F101|new years eve=F1231|nye=F1231|halloween=F1031|valentines=F214|valentines day=F214|saint valentines day=F214|orthodox christmas=F107|orthodox christmas day=F107|easter=E0|easter sunday=E0|good friday=E-2|holy friday=E-2|holy saturday=E-1|easter saturday=E-1|easter eve=E-1|easter monday=E1|orthodox easter=O0|orthodox easter sunday=O0|orthodox pascha=O0|orthodox good friday=O-2|chinese new year=M10|lunar new year=M10|spring festival=M10|chinese new years eve=M1-1|lunar new years eve=M1-1|ramadan=M20|ramadan start=M20|start of ramadan=M20|ramadan end=M30|end of ramadan=M30|eid al fitr=M40|eid al-fitr=M40|eid ul fitr=M40|eid ul-fitr=M40|eid-ul-fitr=M40|eid al adha=M50|eid al-adha=M50|eid ul adha=M50|eid ul-adha=M50|eid-ul-adha=M50|eid ul azha=M50|eid ul-azha=M50|eid-ul-azha=M50|hanukkah=M60|chanukah=M60|hanukah=M60|start of hanukkah=M60|hanukkah start=M60|end of hanukkah=M68|hanukkah end=M68'

// The words of those names that are in nothing else, and those of them that go by the moon as it is seen.
const HOLIDAY_WORDS = 'christmas|boxing|xmas|nye|halloween|valentines|orthodox|easter|pascha|chinese|lunar|spring|ramadan|eid|fitr|adha|azha|hanukkah|chanukah|hanukah'
const SIGHTED = 'ramadan|eid|fitr|adha|azha'

fn is_holiday(string name):bool { return look(HOLIDAYS, name).len() > 0 }

// The day of a holiday in a year; false for a year whose moons are not known.
fn holiday(string name, int year):(bool, int) {
    var h = look(HOLIDAYS, name)
    if h.len() == 0 || year < 1583 || year > 9999 { return (false, 0) }
    var rest = whole(h[1..h.len()])
    var n = rest[1]
    if h[0] == 70 { return (true, day_of(year, n / 100, n % 100)) }
    if h[0] == 69 { return (true, easter(year) + n) }
    if h[0] == 79 { return (true, orthodox_easter(year) + n) }
    if year < 1900 || year > 2199 { return (false, 0) }
    rest = whole(h[2..h.len()])
    var day = str.number(field(MOONS, year - 1900, (h[1] as int) - 48))
    return (day > 0, day_of(year, 1, 1) + day - 1 + rest[1])
}

// After Meeus, Jones and Butcher.
fn easter(int year):int {
    var a = year % 19
    var b = year / 100
    var c = year % 100
    var h = (19 * a + b - b / 4 - (b - (b + 8) / 25 + 1) / 3 + 15) % 30
    var l = (32 + 2 * (b % 4) + 2 * (c / 4) - h - c % 4) % 7
    var f = h + l - 7 * ((a + 11 * h + 22 * l) / 451) + 114
    return day_of(year, f / 31, f % 31 + 1)
}

// After Meeus in the Julian calendar, which is some days behind.
fn orthodox_easter(int year):int {
    var d = (19 * (year % 19) + 15) % 30
    var f = d + (2 * (year % 4) + 4 * (year % 7) - d + 34) % 7 + 114
    return day_of(year, f / 31, f % 31 + 1) + year / 100 - year / 400 - 2
}

// By the moon as it is seen a day can be another one.
#inline never
fn sighted(answer_t a, string query):answer_t {
    if a.failed { return a }
    var small = lower(query)
    var i = 0
    for i < small.len() {
        var end = letters_end(small, i)
        if end > i && one_of(small[i..end], SIGHTED) {
            var out = a
            out.shown = str.cat3(a.shown, ' ', words.t('(±1 day)'))
            return out
        }
        i = end
        if i < small.len() {
            var g = glyph(small, i)
            i += g[1]
        }
    }
    return a
}
