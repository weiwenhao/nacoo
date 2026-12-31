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

fn is_zone(string name):bool {
    if name == 'UTC' || name == 'GMT' || by_hours(name).len() > 0 { return true }
    return name.len() > 0 && name[0] != 47 && str.find(name, '..', 0) < 0 && exists(str.cat('/usr/share/zoneinfo/', name))
}

// The clock of a zone at a time. Only the thread of the interface asks for dates, so it may set the zone meanwhile.
fn clock_in(string zone, int when):libc.tm {
    var own = whole(env('TZ'))
    var had = own.len() > 0
    var name = by_hours(zone)
    if name.len() == 0 { name = zone }
    libc.setenv('TZ'.to_cstr(), name.to_cstr(), 1)
    libc.tzset()
    var t = day_of(when)
    if had { libc.setenv('TZ'.to_cstr(), own.to_cstr(), 1) } else { c_unsetenv('TZ'.to_cstr()) }
    libc.tzset()
    return t
}

// NO_ZONE when there is no such zone.
pub fn ahead(string zone, f64 when):int {
    if !is_zone(zone) { return NO_ZONE }
    return clock_in(zone, when as int).__tm_gmtoff as int
}

const MONTH_NAMES = 'January February March April May June July August September October November December '
const DAY_NAMES = 'Sunday Monday Tuesday Wednesday Thursday Friday Saturday '
const MONTHS_ZH = '一月 二月 三月 四月 五月 六月 七月 八月 九月 十月 十一月 十二月 '
const DAYS_ZH = '星期日 星期一 星期二 星期三 星期四 星期五 星期六 '
const SHORT_DAYS_ZH = '周日 周一 周二 周三 周四 周五 周六 '

fn numeral(ptr<str.buf_t> o, int v, int digits) { if digits == 2 { o.pad2(v % 100) } else { o.num(v) } }

fn name_in(string names, string chinese_names, int i, bool chinese, bool whole):string {
    if chinese { return word_at(chinese_names, i) }
    var name = word_at(names, i)
    if whole { return name }
    return str.sub(name, 0, 3)
}

// So many of the letter `c` of Unicode's date formats.
fn date_part(ptr<str.buf_t> o, libc.tm t, int c, int many, bool chinese) {
    var hour = t.tm_hour as int
    if c == 121 { numeral(o, t.tm_year as int + 1900, many) } else if c == 77 {
        var month = t.tm_mon as int
        if many < 3 { numeral(o, month + 1, many) } else if chinese && many == 3 {
            o.num(month + 1)
            o.add('月')
        } else { o.add(name_in(MONTH_NAMES, MONTHS_ZH, month, chinese, many > 3)) }
    } else if c == 100 { numeral(o, t.tm_mday as int, many) } else if c == 69 {
        var names = SHORT_DAYS_ZH
        if many > 3 { names = DAYS_ZH }
        o.add(name_in(DAY_NAMES, names, t.tm_wday as int, chinese, many > 3))
    } else if c == 72 { numeral(o, hour, many) } else if c == 104 { numeral(o, (hour + 11) % 12 + 1, many) } else if c == 109 { numeral(o, t.tm_min as int, many) } else if c == 115 { numeral(o, t.tm_sec as int, many) } else if c == 97 {
        if hour < 12 { o.add(chinese ? '上午' : 'AM') } else { o.add(chinese ? '下午' : 'PM') }
    } else if c == 120 {
        var minutes = t.__tm_gmtoff as int / 60
        if minutes < 0 {
            o.byte(45)
            minutes = 0 - minutes
        } else { o.byte(43) }
        o.pad2(minutes / 60)
        o.byte(58)
        o.pad2(minutes % 60)
    }
}

// `when` in `zone`, in the letters of Unicode's date formats. `fit` comes only with those of a clock, jmm and jmmss.
pub fn moment(f64 when, string zone, string letters, bool fit, string locale):string {
    var chinese = in_chinese()
    if locale.len() > 0 { chinese = str.starts(locale, 'zh') }
    var t = clock_in(zone, when as int)
    var form = letters
    if fit {
        var rest = str.sub(letters, 1, letters.len())
        form = 'HH:mm'
        if twelve() { form = chinese ? 'ah:mm' : 'h:mm a' }
        if rest == 'mmss' {
            form = 'HH:mm:ss'
            if twelve() { form = chinese ? 'ah:mm:ss' : 'h:mm:ss a' }
        }
    }
    var o = str.buf()
    var i = 0
    for i < form.len() {
        var c = form[i] as int
        var from = i
        i += 1
        if c == 39 {
            for i < form.len() && form[i] != 39 {
                o.byte(form[i] as int)
                i += 1
            }
            i += 1
        } else if c >= 65 && c <= 90 || c >= 97 && c <= 122 {
            for i < form.len() && form[i] as int == c { i += 1 }
            date_part(&o, t, c, i - from, chinese)
        } else { o.byte(c) }
    }
    return o.done()
}

// "tomorrow", "in 2 days", "2 days ago".
pub fn days_away(int days, string locale):string {
    var chinese = in_chinese()
    if locale.len() > 0 { chinese = str.starts(locale, 'zh') }
    if days >= -2 && days <= 2 && chinese { return word_at('前天 昨天 今天 明天 后天 ', days + 2) }
    if days >= -1 && days <= 1 { return word_at('yesterday today tomorrow ', days + 1) }
    if days < 0 {
        if chinese { return str.cat(str.of(0 - days), '天前') }
        return str.cat(str.of(0 - days), ' days ago')
    }
    if chinese { return str.cat(str.of(days), '天后') }
    return str.cat3('in ', str.of(days), ' days')
}
