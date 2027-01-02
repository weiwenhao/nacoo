#!target linux
mod mac

// linux_calc.x: what the calculator asks of the system: how the user's region writes, and the clocks of the world
import allocator as ac
import libc
import nacoo.src.str

// --- the region -------------------------------------------------------------------------------------------------------------

// What `locale` says; it stays as long as the program runs.
string written = ''

// The value of `key` among its lines, without quotes.
fn told(string key):string {
    var start = str.find(written, str.cat3('\n', key, '='), 0)
    if start < 0 { return '' }
    start += key.len() + 2
    var end = str.find(written, '\n', start)
    if end < 0 { end = written.len() }
    if end - start >= 2 && written[start] == 34 { return str.sub(written, start + 1, end - 1) }
    return str.sub(written, start, end)
}

// Of what does not stay where it is.
fn whole(string s):string {
    var o = str.buf()
    o.add(s)
    return o.done()
}

// The name of the user's time zone.
fn own_zone():string {
    var name = env('TZ')
    if str.starts(name, ':') { name = str.sub(name, 1, name.len()) }
    if name.len() > 0 && is_zone(name) { return name }
    [u8; 512] to = []
    var n = read_link('/etc/localtime'.to_cstr(), &to[0] as anyptr, 512) as int
    if n > 0 {
        var path = str.at(&to[0] as anyptr, n)
        var at = str.find(path, 'zoneinfo/', 0)
        if at >= 0 { return whole(str.sub(path, at + 9, n)) }
    }
    return 'UTC'
}

fn number_or(string s, int usual):int {
    if s.len() == 0 { return usual }
    return str.number(s)
}

pub fn region():string {
    if written.len() == 0 { str.assign(&written, str.cat('\n', said_by('locale -k decimal_point thousands_sep grouping week-1stweek first_weekday 2>/dev/null'))) }
    var point = told('decimal_point')
    if point.len() == 0 { point = '.' }
    // Digits in the first group and in the others, `3;3`; -1 for none.
    var digits = str.split(told('grouping'), 59)
    var first = 3
    var other = 0
    if digits.len() > 0 { first = number_or(digits[0], 3) }
    if digits.len() > 1 { other = number_or(digits[1], 0) }
    digits.deinit()
    if other == first || other < 0 { other = 0 }
    var group = told('thousands_sep')
    if first <= 0 || written.len() < 2 {
        first = 3
        group = ''
        if written.len() < 2 { group = ',' }
    }
    var o = str.buf()
    o.add(point)
    o.byte(9)
    o.add(group)
    o.byte(9)
    o.num(first)
    o.byte(9)
    o.num(other)
    o.byte(9)
    o.add(own_zone())
    o.byte(9)
    o.num(number_or(told('first_weekday'), 1))
    o.byte(9)
    o.num(number_or(told('week-1stweek'), 1))
    return o.done()
}

// --- the clocks of the world --------------------------------------------------------------------------------------------------

#linkid unsetenv
fn c_unsetenv(libc.cstr name):i32

// GMT+0530, which is no file, in the way of TZ, where the sign is the other one; '' for any other.
fn by_hours(string zone):string {
    if zone.len() != 8 || !str.starts(zone, 'GMT') || (zone[3] != 43 && zone[3] != 45) { return '' }
    var o = str.buf()
    o.add(zone[3] == 43 ? '<UTC>-' : '<UTC>+')
    o.add(str.sub(zone, 4, 6))
    o.byte(58)
    o.add(str.sub(zone, 6, 8))
    return o.done()
}

// Twelve hours where the clock of the locale has them.
fn twelve():bool { return str.starts(env_or('LC_ALL', env_or('LC_TIME', env('LANG'))), 'en_US') }

fn local_time(ptr<libc.time_t> when, ptr<libc.tm> out) { libc.localtime_r(when, out) }

fn is_zone(string name):bool {
    if name == 'UTC' || name == 'GMT' || by_hours(name).len() > 0 { return true }
    return name.len() > 0 && name[0] != 47 && str.find(name, '..', 0) < 0 && exists(str.cat('/usr/share/zoneinfo/', name))
}

// The clock of a zone at a time, and how many seconds it is ahead. Only the thread of the interface asks for dates, so it may set the zone meanwhile.
fn clock_in(string zone, int when):(libc.tm, int) {
    var own = whole(env('TZ'))
    var had = own.len() > 0
    var name = by_hours(zone)
    if name.len() == 0 { name = zone }
    libc.setenv('TZ'.to_cstr(), name.to_cstr(), 1)
    libc.tzset()
    var t = day_of(when)
    if had { libc.setenv('TZ'.to_cstr(), own.to_cstr(), 1) } else { c_unsetenv('TZ'.to_cstr()) }
    libc.tzset()
    return (t, t.__tm_gmtoff as int)
}

// NO_ZONE when there is no such zone.
pub fn ahead(string zone, f64 when):int {
    if !is_zone(zone) { return NO_ZONE }
    return clock_in(zone, when as int)[1]
}
