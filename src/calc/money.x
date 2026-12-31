// money.x: interest, loans and growth, and lists that are added up
mod calc

import libc
import nacoo.src.str
import nacoo.src.words

// --- interest and loans -----------------------------------------------------------------------------------------------------

fn finance(vec<token_t> t, string query):answer_t {
    var a = investment_return(t, query)
    if a.ok || !mentions(t, 'at') || token_at(t, PERCENT) < 0 { return a }
    a = investment_required(t, query)
    if a.ok { return a }
    return terms(t, query)
}

// How many years these tokens are; 0 for none.
fn years_of(vec<token_t> t):f64 {
    var v = value(t)
    if !v.is_kind(TIME) { return 0.0 }
    return v.amount * v.unit.factor / unit('yr').factor
}

const WORTH = 0
const INTEREST = 1
const PRESENT = 2
const PAYMENT = 3
const LOAN = 4

// $1,000 after 3 years at 7%; monthly payment on $200,000 over 30 years at 4%
fn terms(vec<token_t> all, string query):answer_t {
    var none = answer_t{}
    var n = all.len()
    var ask = WORTH
    // How often it is paid: 0 monthly, 1 yearly, 2 all at once.
    var often = 2
    var from = 0
    if words_at(all, 0, 'interest on') {
        ask = INTEREST
        from = 2
    } else if words_at(all, 0, 'present value of') {
        ask = PRESENT
        from = 3
    } else if words_at(all, 0, 'interest repayment on') {
        ask = LOAN
        from = 3
    } else if n > 3 && all[0].kind == WORD && all[1].kind == WORD {
        var k = nth(all[0].name, 'monthly|annual|yearly|total')
        if k >= 0 {
            often = k == 0 ? 0 : (k < 3 ? 1 : 2)
            if one_of(all[1].name, 'payment|payments|repayment|repayments') && all[2].says('on') {
                ask = PAYMENT
                from = 3
            } else if words_at(all, 1, 'interest on') || words_at(all, 1, 'interest repayment on') {
                ask = LOAN
                from = all[2].says('on') ? 3 : 4
            }
        }
    }
    f64 times = 1.0
    if n - from > 2 && all[n - 1].kind == WORD && all[n - 2].kind == WORD && one_of(all[n - 2].name, 'compounding|compounded') {
        var k = nth(all[n - 1].name, 'daily|weekly|monthly|quarterly|yearly|annually')
        [f64;6] every = [365.0, 52.0, 12.0, 4.0, 1.0, 1.0]
        if k >= 0 {
            times = every[k]
            n -= 2
        }
    }
    var t = tokens()
    put(&t, all[from..n])
    var i = 0
    for i < t.len() {
        if t[i].kind == WORD && one_of(t[i].name, 'after|over') { t[i] = word('for') }
        i += 1
    }
    // The time and the rate in either order.
    var m = match_all(t, '_ for _ at _ %')
    var time = 1
    if !m.ok {
        m = match_all(t, '_ at _ % for _')
        time = 2
    }
    if !m.ok { return none }
    var v = value(m.of(t, 0))
    f64 years = years_of(m.of(t, time))
    var percent = scalar(m.of(t, 3 - time))
    if !v.ok || v.percent || !(years > 0.0) || years > 1000.0 || !percent[0] { return none }
    f64 rate = percent[1] / 100.0

    if ask < PAYMENT {
        f64 grown = libc.pow(1.0 + rate / times, times * years)
        if ask == INTEREST {
            v.amount *= grown - 1.0
        } else if ask == PRESENT {
            v.amount /= grown
        } else {
            v.amount *= grown
        }
        return value_card(query, cell('Future Value|Interest|Present Value', ask), &v)
    }
    f64 months = years * 12.0
    f64 month = rate / 12.0
    f64 pay = month == 0.0 ? 1.0 / months : month / (1.0 - libc.pow(1.0 + month, -months))
    f64 paid = often == 0 ? 1.0 : (often == 1 ? 12.0 : months)
    if ask == PAYMENT {
        v.amount *= pay * paid
    } else {
        // What is paid beyond the loan, spread as the payments are.
        v.amount *= (pay * months - 1.0) * paid / months
    }
    return value_card(query, cell('Monthly Payment|Annual Payment|Total Payment|Monthly Interest|Annual Interest|Total Interest', often + (ask == PAYMENT ? 0 : 3)), &v)
}

// 100 invested 150 returned; annual return on 100 invested 150 returned after 3 years
fn investment_return(vec<token_t> all, string query):answer_t {
    var none = answer_t{}
    if !mentions(all, 'invested|grew') { return none }
    var t = all
    var n = t.len()
    if n > 3 && words_at(t, n - 3, 'as a %') { n -= 3 } else if n > 2 && words_at(t, n - 2, 'as %') { n -= 2 }
    // `as %` can stand there once more.
    if n < all.len() && n > 2 && n == all.len() - 3 && words_at(t[0..n], n - 2, 'as %') { n -= 2 }
    t = t[0..n]
    var m = match_all(t, '_ invested _ returned')
    if m.ok {
        var gain = ratio(m.of(t, 1), m.of(t, 0))
        if gain[0] { return number_card(query, 'Return', (gain[1] - 1.0) * 100.0, '%') }
    }
    if n < 4 || t[0].kind != WORD || !words_at(t, 1, 'return on') { return none }
    var k = nth(t[0].name, 'annual|annualized|yearly|quarterly|monthly|weekly|daily')
    if k < 0 { return none }
    [f64;7] every = [1.0, 1.0, 1.0, 4.0, 12.0, 52.0, 365.0]
    var rest = tokens()
    put(&rest, t[3..n])
    var i = 0
    for i < rest.len() {
        if rest[i].says('over') { rest[i] = word('after') }
        i += 1
    }
    m = match_all(rest, '_ invested _ returned after _')
    if !m.ok { m = match_all(rest, '_ that grew to _ after _') }
    if !m.ok { return none }
    var gain = ratio(m.of(rest, 1), m.of(rest, 0))
    f64 years = years_of(m.of(rest, 2))
    if !gain[0] || gain[1] <= 0.0 || !(years > 0.0) { return none }
    return number_card(query, 'Return', (libc.pow(gain[1], 1.0 / (years * every[k])) - 1.0) * 100.0, '%')
}

// investment required for $50,000/year at 4%: what yields that for good.
fn investment_required(vec<token_t> t, string query):answer_t {
    var none = answer_t{}
    var m = match_all(t, 'investment required for _ at _ %')
    if !m.ok { return none }
    var rate = scalar(m.of(t, 1))
    if !rate[0] || rate[1] <= 0.0 { return none }
    var year = tokens()
    year.push(word('yr'))
    var v = value(both(m.of(t, 0), TIMES, year))
    if !v.ok || v.percent { return none }
    v.amount /= rate[1] / 100.0
    return value_card(query, 'Investment', &v)
}

// --- growth -----------------------------------------------------------------------------------------------------------------

// 20 after 5 years at 5% every year; time from 20 to 30 at 5% every year; growth every year from 1 to 2 over 5 years
fn growth(vec<token_t> t, string query):answer_t {
    var none = answer_t{}
    if !mentions(t, 'every') { return none }
    var i = 0
    for i < 3 {
        var m = match_all(t, cell('_ after _ at _ % every _|_ after _ at _ % growth every _|_ after _ at _ % decay every _', i))
        if m.ok {
            var v = value(m.of(t, 0))
            var rate = rate_in(m.of(t, 2), i)
            var periods = ratio(m.of(t, 1), m.of(t, 3))
            if v.ok && !v.percent && rate[0] && periods[0] && periods[1] >= 0.0 {
                v.amount *= libc.pow(1.0 + rate[1], periods[1])
                return value_card(query, 'Future Value', &v)
            }
        }
        i += 1
    }
    var a = time_to_reach(t, query)
    if a.ok { return a }
    if t[0].kind != WORD || !one_of(t[0].name, 'growth|decay') { return none }
    var m = match_all(t, str.cat(t[0].name, ' every _ from _ to _ over _'))
    if !m.ok { return none }
    var change = ratio(m.of(t, 2), m.of(t, 1))
    var periods = ratio(m.of(t, 3), m.of(t, 0))
    if !change[0] || change[1] <= 0.0 || !periods[0] || periods[1] <= 0.0 { return none }
    f64 each = libc.pow(change[1], 1.0 / periods[1]) - 1.0
    return number_card(query, 'Growth Rate', (t[0].says('decay') ? -each : each) * 100.0, '%')
}

// A rate as such, or of a growth (1) or a decay (2), whatever its sign.
fn rate_in(vec<token_t> t, int which):(bool, f64) {
    var v = scalar(t)
    f64 r = v[1] / 100.0
    if which == 1 { r = libc.fabs(r) }
    if which == 2 { r = -libc.fabs(r) }
    return (v[0], r)
}

fn time_to_reach(vec<token_t> all, string query):answer_t {
    var none = answer_t{}
    if all.len() < 3 || all[0].kind != WORD || !all[1].says('from') { return none }
    var to = unit(all[0].name)
    if !all[0].says('time') && (to == null || to.kind != TIME) { return none }
    var t = all[2..all.len()]
    var found = false
    f64 periods = 0.0
    var period = t
    var i = 0
    for i < 3 && !found {
        var m = match_all(t, cell('_ to _ at _ % every _|_ to _ at _ % growth every _|_ to _ at _ % decay every _', i))
        if m.ok {
            var rate = rate_in(m.of(t, 2), i)
            var grown = ratio(m.of(t, 1), m.of(t, 0))
            if rate[0] && rate[1] > -1.0 && rate[1] != 0.0 && grown[0] && grown[1] > 0.0 {
                periods = libc.log(grown[1]) / libc.log(1.0 + rate[1])
                period = m.of(t, 3)
                found = true
            }
        }
        i += 1
    }
    if !found {
        var m = match_all(t, '_ to _ at _ every _')
        if !m.ok { return none }
        var steps = ratio(both(m.of(t, 1), MINUS, m.of(t, 0)), m.of(t, 2))
        if !steps[0] { return none }
        periods = steps[1]
        period = m.of(t, 3)
    }
    if !finite(periods) || periods < 0.0 { return none }
    var one = tokens()
    wrap(&one, period)
    var v = value(one)
    if !v.is_kind(TIME) { return none }
    v.amount *= periods
    if to != null && to != v.unit {
        v.amount = change_unit(v.amount, v.unit, to)
        v.unit = to
    }
    return value_card(query, 'Duration', &v)
}

// --- lists ------------------------------------------------------------------------------------------------------------------

const LISTS = `average of|average|Average
avg of|average|Average
mean of|average|Average
midpoint between|average|Average
midpoint of|average|Average
halfway between|average|Average
sum of|sum|Sum
total of|sum|Sum
min of|min|Minimum
smaller of|min|Minimum
lesser of|min|Minimum
max of|max|Maximum
larger of|max|Maximum
greater of|max|Maximum
median of|median|Median
count of|count|Count
standard deviation of|stddev|Standard Deviation
std dev of|stddev|Standard Deviation
stddev of|stddev|Standard Deviation
gcd of|gcd|Result
gcf of|gcd|Result
greatest common divisor of|gcd|Result
greatest common factor of|gcd|Result
lcm of|lcm|Result
lowest common multiple of|lcm|Result
least common multiple of|lcm|Result`

// average of 10, 20 and 30: as the function of that name, so that units stay.
fn statistics(vec<token_t> t, string query):answer_t {
    var none = answer_t{}
    if t.len() < 3 || t[0].kind != WORD { return none }
    var at = 0
    for at < LISTS.len() {
        var row = piece(LISTS, &at, 10)
        var head = cell(row, 0)
        if !words_at(t, 0, head) { continue }
        var call = tokens()
        call.push(word(cell(row, 1)))
        call.push(sign(OPEN))
        var items = 1
        var depth = 0
        var empty = true
        var i = words_of(head).len()
        for i < t.len() {
            if t[i].kind == OPEN { depth += 1 }
            if t[i].kind == CLOSE { depth -= 1 }
            if depth == 0 && (t[i].kind == COMMA || t[i].says('and')) {
                if empty { return none }
                call.push(sign(COMMA))
                items += 1
                empty = true
            } else {
                call.push(t[i])
                empty = false
            }
            i += 1
        }
        if empty || items < 2 { return none }
        call.push(sign(CLOSE))
        var v = value(call)
        return value_card(query, cell(row, 2), &v)
    }
    return none
}
