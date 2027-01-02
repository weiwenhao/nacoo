#!target windows
mod mac

// windows_calc.x: what the calculator asks of the system: how the user's region writes, and the clocks of the world, which ICU knows, a part of
// Windows
import allocator as ac
import libc
import nacoo.src.str

// --- the region -------------------------------------------------------------------------------------------------------------

#linkid GetLocaleInfoEx
fn locale_says(anyptr locale, u32 what, anyptr out, i32 most):i32

// One of the user's own settings, by its LOCALE_ number.
fn regional(u32 what):string {
    [u16; 128] out = []
    if locale_says(null, what, &out as anyptr, 128) == 0 { return '' }
    return str.narrow(&out as anyptr, -1)
}

string regional_zone = ''
bool half_days = false
bool regional_read = false

// Twelve hours where the region has them. LOCALE_STIMEFORMAT
fn twelve():bool {
    if !regional_read {
        half_days = str.has(regional(0x1003), 'h')
        regional_read = true
    }
    return half_days
}

// The user has changed them.
fn region_changed() {
    regional_read = false
    str.assign(&regional_zone, '')
    post(LOOK, 0, '')
}

pub fn region():string {
    var o = str.buf()
    // LOCALE_SDECIMAL, STHOUSAND, and SGROUPING: digits in the first group and in the others, 3;0 or 3;2;0.
    o.add(regional(0xE))
    o.byte(9)
    o.add(regional(0xF))
    o.byte(9)
    var digits = str.split(regional(0x10), 59)
    var first = str.number(digits[0])
    var other = 0
    if digits.len() > 1 { other = str.number(digits[1]) }
    digits.deinit()
    o.num(first > 0 ? first : 3)
    o.byte(9)
    o.num(other)
    o.byte(9)
    o.add(own_zone())
    o.byte(9)
    // LOCALE_IFIRSTDAYOFWEEK, 0 for Monday
    o.num((str.number(regional(0x100C)) + 1) % 7 + 1)
    o.byte(9)
    // LOCALE_IFIRSTWEEKOFYEAR: the one with January 1, the first whole one, the first with four days.
    var week = str.number(regional(0x100D))
    o.num(week == 1 ? 7 : (week == 2 ? 4 : 1))
    return o.done()
}

// --- the clocks of the world --------------------------------------------------------------------------------------------------

fn icu(string name):anyptr { return late('icu.dll', name) }

// The name of the user's time zone, Asia/Shanghai.
fn own_zone():string {
    if regional_zone.len() == 0 {
        [u16; 128] out = []
        i32 status = 0
        var n = call(icu('ucal_getDefaultTimeZone'), &out as anyptr as i64, 128, &status as anyptr as i64, 0, 0, 0) as i32 as int
        str.assign(&regional_zone, n > 0 ? str.narrow(&out as anyptr, n) : 'UTC')
    }
    return regional_zone
}

// GMT+0530
fn by_hours(string zone):bool { return zone.len() == 8 && str.starts(zone, 'GMT') && (zone[3] == 43 || zone[3] == 45) }

fn is_zone(string name):bool {
    if by_hours(name) { return true }
    [u16; 128] out = []
    u64 known = 0
    i32 status = 0
    call(icu('ucal_getCanonicalTimeZoneID'), str.wide(name) as i64, -1, &out as anyptr as i64, 128, &known as anyptr as i64, &status as anyptr as i64)
    return (known & 255) != 0
}

type set_time_t = fn(i64, f64, i64):void

// How many seconds the clocks of a zone are ahead at a time.
fn ahead_at(string zone, int when):int {
    i32 status = 0
    var s = &status as anyptr as i64
    var calendar = call(icu('ucal_open'), str.wide(zone) as i64, -1, 'en'.ref() as i64, 0, s, 0)
    if calendar == 0 { return 0 }
    var far = far_t{at: icu('ucal_setMillis')}
    var set_time = (&far as anyptr) as set_time_t
    set_time(calendar, when as f64 * 1000.0, s)
    // UCAL_ZONE_OFFSET, UCAL_DST_OFFSET
    var ms = (call(icu('ucal_get'), calendar, 15, s, 0, 0, 0) as i32 as int) + (call(icu('ucal_get'), calendar, 16, s, 0, 0, 0) as i32 as int)
    call(icu('ucal_close'), calendar, 0, 0, 0, 0, 0)
    return ms / 1000
}

#linkid _localtime64_s
fn c_local_time(ptr<libc.tm> out, ptr<libc.time_t> when):i32

#linkid _gmtime64_s
fn c_utc_time(ptr<libc.tm> out, ptr<libc.time_t> when):i32

fn local_time(ptr<libc.time_t> when, ptr<libc.tm> out) { c_local_time(out, when) }

// The clock of a zone at a time, and how many seconds it is ahead.
fn clock_in(string zone, int when):(libc.tm, int) {
    var off = ahead_at(zone.len() > 0 ? zone : own_zone(), when)
    libc.time_t t = (when + off) as libc.time_t
    var out = libc.tm{}
    c_utc_time(&out, &t)
    return (out, off)
}

// NO_ZONE when there is no such zone.
pub fn ahead(string zone, f64 when):int {
    if !is_zone(zone) { return NO_ZONE }
    return ahead_at(zone, when as int)
}

// --- languages ------------------------------------------------------------------------------------------------------------------

#linkid GetUserPreferredUILanguages
fn preferred_languages(u32 how, ptr<u32> many, anyptr out, ptr<u32> n):i32

// The languages of the interface, the preferred first: zh-CN, en-US.
vec<string> tongues = []

fn read_tongues() {
    if tongues.len() > 0 { return }
    tongues = vec<string>.alloc(&ac.heap, '', 0)
    [u16; 1024] out = []
    u32 many = 0
    u32 n = 1024
    // MUI_LANGUAGE_NAME
    if preferred_languages(8, &many, &out as anyptr, &n) != 0 {
        var at = &out as anyptr as int
        for k in 0..(many as int) {
            var s = str.narrow(at as anyptr, -1)
            tongues.push(str.keep(s))
            at += s.len() * 2 + 2
        }
    }
    if tongues.len() == 0 { tongues.push(str.keep('en')) }
}
