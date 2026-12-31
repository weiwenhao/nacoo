// calculator.x: what the calculator asks of the layer for Linux; tests/linux/test.sh says what has to come out
import libc
import nacoo.src.mac
import nacoo.src.str

const WINTER = 1767171600.0 // 2025-12-31 09:00 UTC
const SUMMER = 1782896400.0 // 2026-07-01 09:00 UTC

fn main() {
    str.start()
    var r = str.split(mac.region(), 9)
    println('region', r.len(), r[0], r[2], r[5], r[6])
    println('ahead', mac.ahead('America/New_York', WINTER), mac.ahead('America/New_York', SUMMER), mac.ahead('Asia/Kolkata', SUMMER), mac.ahead('UTC', SUMMER))
    println('by hours', mac.ahead('GMT+0530', WINTER), mac.ahead('GMT-0500', SUMMER))
    println('no zone', mac.ahead('Nowhere/Else', WINTER) == mac.NO_ZONE, mac.ahead('../../../etc/passwd', WINTER) == mac.NO_ZONE)
    println(mac.moment(SUMMER, 'Asia/Tokyo', 'EEEE, d MMMM, yyyy', false, 'en_US'))
    println(mac.moment(SUMMER, 'Asia/Tokyo', 'EEEE, d MMMM', false, 'zh_CN'))
    println(mac.moment(WINTER, 'America/New_York', 'yyyy-MM-dd\'T\'HH:mm:ssxxx', false, 'en_US'))
    println(mac.moment(WINTER, 'America/New_York', 'jmm', true, 'en_US'), mac.moment(WINTER + 7.0, 'America/New_York', 'jmmss', true, 'en_US'))
    println(mac.days_away(-3, 'en_US'), mac.days_away(-1, 'en_US'), mac.days_away(1, 'en_US'), mac.days_away(12, 'en_US'))
    println(mac.days_away(-2, 'zh_CN'), mac.days_away(0, 'zh_CN'), mac.days_away(2, 'zh_CN'), mac.days_away(12, 'zh_CN'))
    libc.exit(0)
}
