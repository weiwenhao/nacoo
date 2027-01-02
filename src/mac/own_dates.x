#!target linux, windows
mod mac

// own_dates.x: dates and times of the calculator, in words and in the letters of Unicode's date formats
import libc
import nacoo.src.str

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
fn date_part(ptr<str.buf_t> o, libc.tm t, int ahead_by, int c, int many, bool chinese) {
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
        var minutes = ahead_by / 60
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
    var (t, off) = clock_in(zone, when as int)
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
            date_part(&o, t, off, c, i - from, chinese)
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
