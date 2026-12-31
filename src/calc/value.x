// value.x: arithmetic with units and money
mod calc

import libc
import nacoo.src.str
import nacoo.src.words

// --- functions --------------------------------------------------------------------------------------------------------------

const ONE = 'sqrt|log|ln|sin|cos|tan|abs|floor|ceil|round|cot|sec|csc|asin|acos|atan|arcsin|arccos|arctan|sinh|cosh|tanh|asinh|acosh|atanh|cbrt|exp|log2|sign|trunc'
const MANY = 'hypot|round|log|gcd|lcm|atan2|pow|root|fmod|min|max|sum|avg|mean|average|median|count|stddev|stdev'
// Of the many, those whose answer has the unit of what they take.
const MEASURES = 'hypot|round|min|max|sum|avg|mean|average|median|stddev|stdev'

#inline never
fn is_function(string name):bool { return one_of(name, ONE) || one_of(name, MANY) }

fn constant(string name):f64 {
    [f64;7] all = [3.141592653589793, 3.141592653589793, 2.718281828459045, 6.283185307179586, 6.283185307179586, 1.618033988749895, 0.5]
    var n = nth(name, 'pi|π|e|tau|τ|phi|half')
    if n < 0 { return 0.0 }
    return all[n]
}

fn call_one(int n, f64 x):f64 {
    if n < 5 {
        if n == 0 { return libc.sqrt(x) }
        if n == 1 { return libc.log10(x) }
        if n == 2 { return libc.log(x) }
        if n == 3 { return libc.sin(x) }
        return libc.cos(x)
    }
    if n < 10 {
        if n == 5 { return libc.tan(x) }
        if n == 6 { return libc.fabs(x) }
        if n == 7 { return libc.floor(x) }
        if n == 8 { return libc.ceil(x) }
        return libc.round(x)
    }
    if n < 13 {
        if n == 10 { return 1.0 / libc.tan(x) }
        if n == 11 { return 1.0 / libc.cos(x) }
        return 1.0 / libc.sin(x)
    }
    if n < 19 {
        if n == 13 || n == 16 { return libc.asin(x) }
        if n == 14 || n == 17 { return libc.acos(x) }
        return libc.atan(x)
    }
    if n < 25 {
        if n == 19 { return libc.sinh(x) }
        if n == 20 { return libc.cosh(x) }
        if n == 21 { return libc.tanh(x) }
        if n == 22 { return libc.asinh(x) }
        if n == 23 { return libc.acosh(x) }
        return libc.atanh(x)
    }
    if n == 25 { return libc.cbrt(x) }
    if n == 26 { return libc.exp(x) }
    if n == 27 { return libc.log2(x) }
    if n == 28 { return x > 0.0 ? 1.0 : (x < 0.0 ? -1.0 : 0.0) }
    return libc.trunc(x)
}

fn factorial(f64 v):f64 {
    f64 out = 1.0
    f64 next = 2.0
    for next <= v {
        out *= next
        next += 1.0
    }
    return out
}

// A whole number that a float has exactly.
fn exactly(f64 v):bool { return libc.fabs(v) < EXACT && is_whole(v) }

fn mean(vec<f64> v):f64 {
    f64 out = 0.0
    var i = 0
    for i < v.len() {
        out += v[i] / (v.len() as f64)
        i += 1
    }
    return out
}

// The greatest number both can be divided by.
fn common(int a, int b):int {
    var x = a
    var y = b
    for y != 0 {
        var rest = x % y
        x = y
        y = rest
    }
    return x
}

fn call_two(string name, f64 a, f64 b):(bool, f64) {
    if name == 'round' {
        if !is_whole(b) || libc.fabs(b) > 308.0 { return (false, 0.0) }
        f64 scale = libc.pow(10.0, b)
        if !finite(a * scale) { return (true, a) }
        return (true, libc.round(a * scale) / scale)
    }
    if name == 'log' { return (a > 0.0 && b > 0.0 && b != 1.0, libc.log(a) / libc.log(b)) }
    if name == 'atan2' { return (true, libc.atan2(a, b)) }
    if name == 'pow' { return (true, libc.pow(a, b)) }
    if name == 'fmod' { return (true, libc.fmod(a, b)) }
    if name != 'root' || b == 0.0 { return (false, 0.0) }
    if a < 0.0 && libc.fmod(b, 2.0) != 0.0 && is_whole(b) { return (true, -libc.pow(-a, 1.0 / b)) }
    return (true, libc.pow(a, 1.0 / b))
}

fn call_many(string name, vec<f64> v):(bool, f64) {
    var n = v.len()
    if n == 0 { return (false, 0.0) }
    var i = 0
    for i < n {
        if !finite(v[i]) { return (false, 0.0) }
        i += 1
    }
    f64 out = v[0]
    i = 1
    if name == 'min' || name == 'max' || name == 'sum' || name == 'hypot' {
        if name == 'hypot' { out = libc.fabs(out) }
        for i < n {
            if name == 'sum' { out += v[i] } else if name == 'hypot' { out = libc.hypot(out, v[i]) } else if (v[i] < out) == (name == 'min') && v[i] != out { out = v[i] }
            i += 1
        }
    } else if one_of(name, 'avg|mean|average') {
        out = mean(v)
    } else if name == 'count' {
        out = n as f64
    } else if name == 'median' {
        // Sorted where they are; there are never many.
        for i < n {
            var k = i
            for k > 0 && v[k] < v[k - 1] {
                f64 x = v[k]
                v[k] = v[k - 1]
                v[k - 1] = x
                k -= 1
            }
            i += 1
        }
        out = n % 2 == 1 ? v[n / 2] : (v[n / 2 - 1] + v[n / 2]) / 2.0
    } else if name == 'stddev' || name == 'stdev' {
        // Of a sample, as in spreadsheets.
        if n < 2 { return (false, 0.0) }
        f64 middle = mean(v)
        out = 0.0
        i = 0
        for i < n {
            out += (v[i] - middle) * (v[i] - middle)
            i += 1
        }
        out = libc.sqrt(out / ((n - 1) as f64))
    } else if name == 'gcd' || name == 'lcm' {
        var all = name == 'gcd' ? 0 : 1
        i = 0
        for i < n {
            if !exactly(v[i]) { return (false, 0.0) }
            var x = libc.fabs(v[i]) as int
            var both = common(all, x)
            if name == 'gcd' || both == 0 {
                all = both
            } else {
                if (all / both) as f64 * (x as f64) > 9.2e18 { return (false, 0.0) }
                all = all / both * x
            }
            i += 1
        }
        return (all as f64 < EXACT, all as f64)
    } else if n == 1 && one_of(name, ONE) {
        out = call_one(nth(name, ONE), v[0])
    } else {
        if n != 2 { return (false, 0.0) }
        var two = call_two(name, v[0], v[1])
        return (two[0] && finite(two[1]), two[1])
    }
    return (finite(out), out)
}

fn bits(int op, f64 a, f64 b):(bool, f64) {
    if !exactly(a) || !exactly(b) { return (false, 0.0) }
    i64 x = a as i64
    i64 y = b as i64
    i64 out = 0
    if op == AND { out = x & y } else if op == OR { out = x | y } else if op == XOR { out = x ^ y } else if op == FLIP { out = ~x } else {
        if y < 0 || y > 63 { return (false, 0.0) }
        out = op == LEFT ? x << y : x >> y
        if op == LEFT && (out >> y) != x { return (false, 0.0) }
    }
    f64 v = out as f64
    return (libc.fabs(v) < EXACT, v)
}

// --- what units are made of -------------------------------------------------------------------------------------------------

const D_TIME = 2
const D_MONEY = 6

fn dim_t.plus(*self, ptr<dim_t> b, f64 times):dim_t {
    var d = dim_t{}
    var i = 0
    for i < 8 {
        d.of[i] = self.of[i] + b.of[i] * times
        i += 1
    }
    return d
}

fn dim_t.power(*self, f64 p):dim_t {
    var d = dim_t{}
    var i = 0
    for i < 8 {
        d.of[i] = self.of[i] * p
        i += 1
    }
    return d
}

fn dim_t.same(*self, ptr<dim_t> b):bool {
    var i = 0
    for i < 8 {
        if self.of[i] != b.of[i] { return false }
        i += 1
    }
    return true
}

#inline never
fn dim_t.equals(*self, string s):bool {
    var d = dims(s)
    return self.same(&d)
}

fn unit_t.fits(*self, ptr<unit_t> b):bool {
    if self.kind != COMPOUND && self.kind == b.kind { return true }
    return self.made && b.made && self.dim.same(&b.dim)
}

// The unit an answer made of `d` comes in: one of the plain ones, null when there is none.
[ptr<unit_t>;28] bases = []
fn base(ptr<dim_t> d):ptr<unit_t> {
    if bases[0] == null {
        var at = 0
        var i = 0
        for i < 28 {
            bases[i] = unit(piece('m|kg|s|m2|m3|b|m/s|pa|bps|m/s2|n|j|w|hz|a|v|ohm|as|m3/s|px|px2|ppi|farad|henry|siemens|wb|tesla|mol', &at, 124))
            i += 1
        }
    }
    // The last one that fits, as there are two for some.
    var i = 27
    for i >= 0 {
        if bases[i] != null && bases[i].made && bases[i].dim.same(d) { return bases[i] }
        i -= 1
    }
    return null
}

fn new_unit(string symbol, f64 factor, dim_t d, int money):ptr<unit_t> {
    return ar.new(unit_t{symbol: symbol, name: words.t('Compound Units'), kind: COMPOUND, factor: factor, made: true, dim: d, money: money})
}

// The unit of that name, or money as one.
fn named(string name):ptr<unit_t> {
    var u = unit(name)
    if u != null { return u }
    return money_unit(find(MONEY, name))
}

fn money_unit(int money):ptr<unit_t> {
    if money < 0 { return null }
    var u = new_unit(code(money), 1.0, dims('$'), money)
    u.name = money_name(money)
    return u
}

fn is_compound(string symbol):bool { return has_byte(symbol, 47) || str.has(symbol, '·') }

fn combine(ptr<unit_t> a, ptr<unit_t> b, bool dividing):ptr<unit_t> {
    if !a.made || !b.made || (a.money >= 0 && b.money >= 0 && a.money != b.money) { return null }
    var d = a.dim.plus(&b.dim, dividing ? -1.0 : 1.0)
    if libc.fabs(d.of[D_MONEY]) > 1.0 { return null }
    f64 factor = dividing ? a.factor / b.factor : a.factor * b.factor
    if !finite(factor) || factor <= 0.0 { return null }
    var symbol = b.symbol
    if dividing && is_compound(symbol) { symbol = str.cat3('(', symbol, ')') }
    var money = a.money >= 0 ? a.money : b.money
    if d.of[D_MONEY] == 0.0 { money = -1 }
    return new_unit(str.cat3(a.symbol, dividing ? '/' : '·', symbol), factor, d, money)
}

fn power_unit(ptr<unit_t> u, f64 power):ptr<unit_t> {
    if !u.made { return null }
    var d = u.dim.power(power)
    f64 money = d.of[D_MONEY]
    if libc.fabs(money) > 1.0 || !is_whole(money) { return null }
    f64 factor = libc.pow(u.factor, power)
    if !finite(factor) || factor <= 0.0 { return null }
    var symbol = u.symbol
    if is_compound(symbol) { symbol = str.cat3('(', symbol, ')') }
    var raised = power == 2.0 ? '²' : (power == 3.0 ? '³' : str.cat('^', plain(power)))
    return new_unit(str.cat(symbol, raised), factor, d, money == 0.0 ? -1 : u.money)
}

// The unit that the tokens from `*at` on write, with its power; `at` goes on behind it. Null for none, and `at` is lost.
fn unit_factor(vec<token_t> t, ptr<int> at):ptr<unit_t> {
    if *at >= t.len() { return null }
    ptr<unit_t> u = null
    if t[*at].kind == WORD {
        u = named(t[*at].name)
        *at += 1
    } else if t[*at].kind == OPEN {
        *at += 1
        u = unit_product(t, at)
        if u == null || *at >= t.len() || t[*at].kind != CLOSE { return null }
        *at += 1
    }
    if u == null || *at >= t.len() || t[*at].kind != TO_THE { return u }
    *at += 1
    var minus = *at < t.len() && t[*at].kind == MINUS
    if minus { *at += 1 }
    if *at >= t.len() || t[*at].kind != NUMBER || t[*at].value > 16.0 { return null }
    f64 power = t[*at].value
    *at += 1
    return power_unit(u, minus ? -power : power)
}

fn unit_product(vec<token_t> t, ptr<int> at):ptr<unit_t> {
    var u = unit_factor(t, at)
    for u != null && *at < t.len() && (t[*at].kind == TIMES || t[*at].kind == OVER) {
        var next = *at + 1
        var b = unit_factor(t, &next)
        if b == null { break }
        var both = combine(u, b, t[*at].kind == OVER)
        if both == null { break }
        u = both
        *at = next
    }
    return u
}

// The unit that all of `t` is, or null.
fn unit_in(vec<token_t> t):ptr<unit_t> {
    var at = 0
    var u = unit_product(t, &at)
    if at != t.len() { return null }
    return u
}

// What an amount per time makes over a time: 60 mph * 2 h is miles. Null for nothing of its own.
fn product_unit(ptr<unit_t> a, ptr<unit_t> b):ptr<unit_t> {
    var rate = a
    var time = b
    if a.kind == TIME {
        rate = b
        time = a
    }
    if time.kind != TIME { return null }
    var symbol = replace(replace(rate.symbol, '²', '2'), '³', '3')
    var above = look('mph=mi|kn=nmi', symbol)
    if above.len() == 0 {
        var at = 0
        for above.len() == 0 && at < symbol.len() {
            above = piece(symbol, &at, 47)
        }
    }
    if above != symbol && rate.made {
        var u = unit_of(above)
        var second = dims('T')
        var over = rate.dim.plus(&second, 1.0)
        if u != null && u.made && u.dim.same(&over) { return u }
    }
    if time.factor < 60.0 { return null }
    if rate.kind == POWER { return unit(rate.factor >= 1000.0 ? 'kwh' : 'wh') }
    if rate.kind == CURRENT { return unit(rate.factor <= 0.001 ? 'mah' : 'ah') }
    return null
}

fn change_unit(f64 v, ptr<unit_t> from, ptr<unit_t> to):f64 { return (v * from.factor + from.offset - to.offset) / to.factor }

fn is_fuel(ptr<unit_t> u):bool { return u.kind == ECONOMY || u.kind == CONSUMPTION }

// 30 mpg to l/100km, 10 km/h to min/km: one over the other. An area is made of the same as what a car burns, so that goes by its name.
fn turned(ptr<unit_t> from, ptr<unit_t> to, bool fuel):bool {
    if !from.made || !to.made { return false }
    if is_fuel(to) && (is_fuel(from) || fuel) {
        var d = from.dim.plus(&to.dim, 1.0)
        return d.equals('')
    }
    return (from.dim.equals('LT-1') && to.dim.equals('L-1T')) || (from.dim.equals('L-1T') && to.dim.equals('LT-1'))
}

fn turn(f64 v, ptr<unit_t> from, ptr<unit_t> to):(bool, f64) {
    f64 plain = v * from.factor
    if plain == 0.0 { return (false, 0.0) }
    f64 out = 1.0 / plain / to.factor
    return (finite(out), out)
}

// A nautical mile is a minute of an arc of latitude: 4° in nmi.
fn arc(f64 v, ptr<unit_t> from, ptr<unit_t> to):(bool, f64) {
    f64 radian = 20001600.0 / 3.141592653589793
    if from.kind == ANGLE && to.symbol == 'nmi' { return (true, v * from.factor * radian / to.factor) }
    if from.symbol == 'nmi' && to.kind == ANGLE { return (true, v * from.factor / radian / to.factor) }
    return (false, 0.0)
}

// --- values -----------------------------------------------------------------------------------------------------------------

// A number, or so much of a unit or of money.
type value_t = struct {
    bool ok
    f64 amount
    ptr<unit_t> unit
    int money = -1
    bool percent
    bool truth
    // A volume by a length, which is made of what an area is: 24.5 l / 350 km.
    bool fuel
}

fn value_t.is_number(*self):bool { return self.unit == null && self.money < 0 }
#inline never
fn value_t.effective(*self):f64 { return self.percent ? self.amount / 100.0 : self.amount }
fn value_t.is_kind(*self, int kind):bool { return self.ok && self.unit != null && self.unit.kind == kind }

fn value_t.like(*self, f64 amount):value_t { return value_t{ok: finite(amount), amount: amount, unit: self.unit, money: self.money} }

fn value_of(f64 v):value_t { return value_t{ok: finite(v), amount: v} }

type parser_t = struct {
    vec<token_t> t
    int at
    int operations
    int dimensions
    // Why there is no answer.
    string issue
}

fn value(vec<token_t> t):value_t {
    var p = parser_t{t: t}
    var v = p.parse()
    if v.truth { v.ok = false }
    return v
}

#inline never
fn scalar(vec<token_t> t):(bool, f64) {
    var v = value(t)
    return (v.ok && v.is_number(), v.effective())
}

fn parser_t.kind(*self, int ahead):int {
    if self.at + ahead >= self.t.len() { return 0 }
    return self.t[self.at + ahead].kind
}

fn parser_t.says(*self, int ahead, string name):bool { return self.at + ahead < self.t.len() && self.t[self.at + ahead].says(name) }

#inline never
fn parser_t.fail(*self, string key, string a, string b):value_t {
    self.issue = words.fill2(words.t(key), a, b)
    return value_t{}
}

fn parser_t.parse(*self):value_t {
    var v = self.expression(0)
    if !v.ok || self.at != self.t.len() || !finite(v.effective()) { return value_t{} }
    if v.unit != null && v.unit.kind == COMPOUND && v.unit.made && (v.unit.dim.equals('') || v.unit.dim.equals('$')) {
        var simple = derived(v.effective() * v.unit.factor, &v.unit.dim, v.unit)
        if simple.ok {
            self.operations += 1
            return simple
        }
    }
    return v
}

// How strongly the operators bind; `to` stands between + and *: 2 * 500 usd in eur is of the product, 5 ft 3 in in cm of both.
const BIND_TO = 15
const BIND_SIGN = 25
const BIND_NEXT = 40

#inline never
fn binding(int op):int {
    if op == EQUAL || op == UNEQUAL || op == LESS || op == MORE || op == AT_MOST || op == AT_LEAST { return 2 }
    if op == OR { return 5 }
    if op == XOR { return 6 }
    if op == AND { return 7 }
    if op == LEFT || op == RIGHT { return 8 }
    if op == PLUS || op == MINUS { return 10 }
    if op == TIMES || op == OVER { return 20 }
    if op == TO_THE { return 30 }
    return 0
}

fn parser_t.expression(*self, int least):value_t {
    var left = self.operand()
    if !left.ok || !finite(left.effective()) { return value_t{} }
    for true {
        if BIND_TO >= least && self.at < self.t.len() && self.t[self.at].joins() {
            // One that ends all there is stays for later: 10kg + 500g to lb is of the sum.
            var end = self.at + 1
            var to = unit_product(self.t, &end)
            if to != null && end < self.t.len() && binding(self.t[end].kind) > 0 {
                var name = target_name(self.t[(self.at + 1)..end])
                self.at = end
                self.operations += 1
                left = self.convert(&left, name)
                if !left.ok { return left }
                continue
            }
        }
        var op = self.kind(0)
        var bind = binding(op)
        var step = 1
        if op == WORD {
            var name = self.t[self.at].name
            var n = nth(name, 'mod|power|xor|of')
            if n >= 0 {
                [int;4] ops = [PERCENT, TO_THE, XOR, TIMES]
                op = ops[n]
                bind = n == 0 ? 20 : binding(op)
            } else if constant(name) != 0.0 || is_function(name) || ((name == 'square' || name == 'cube') && self.says(1, 'root')) {
                op = TIMES
                bind = 20
                step = 0
            }
        } else if op == OPEN {
            op = TIMES
            bind = 20
            step = 0
        }
        if bind == 0 && !left.is_number() && self.quantity_next() {
            op = PLUS
            bind = BIND_NEXT
            step = 0
        }
        if bind == 0 || bind < least { return left }
        self.at += step
        self.operations += 1
        var right = self.expression(op == TO_THE ? bind : bind + 1)
        if !right.ok { return right }
        left = self.apply(op, &left, &right, step == 0)
        if !left.ok || !finite(left.effective()) { return value_t{} }
    }
    return left
}

// Another amount right behind one: 5 feet 3 inches, 5 $3.
fn parser_t.quantity_next(*self):bool {
    var k = self.kind(0)
    if k == NUMBER || k == SHORT || k == LITERAL { return true }
    if k != WORD || self.at + 1 >= self.t.len() || !self.t[self.at + 1].plain() { return false }
    var name = self.t[self.at].name
    return !is_unit(name) && find(MONEY, name) >= 0
}

fn parser_t.apply(*self, int op, ptr<value_t> a, ptr<value_t> b, bool next):value_t {
    if a.truth || b.truth { return value_t{} }
    if op == PLUS || op == MINUS { return self.add(op, a, b, next) }
    if op == TIMES { return self.multiply(a, b) }
    if op == OVER { return self.divide(a, b) }
    if op == TO_THE {
        if !b.is_number() { return value_t{} }
        return raise(a, b.effective())
    }
    if binding(op) == 2 {
        var c = self.comparable(b, a)
        if !c[0] || !finite(c[1]) { return value_t{} }
        f64 x = a.effective()
        f64 y = c[1]
        var yes = match {
            op == EQUAL -> x == y
            op == UNEQUAL -> x != y
            op == LESS -> x < y
            op == MORE -> x > y
            op == AT_MOST -> x <= y
            _ -> x >= y
        }
        return value_t{ok: true, amount: yes ? 1.0 : 0.0, truth: true}
    }
    if !a.is_number() || !b.is_number() { return value_t{} }
    if op == PERCENT { return value_of(libc.fmod(a.effective(), b.effective())) }
    var c = bits(op, a.effective(), b.effective())
    return value_t{ok: c[0], amount: c[1]}
}

// How a side is called in a message.
fn value_t.kind_name(*self):string {
    if self.unit != null { return kind_name(self.unit.kind) }
    return words.t('Currency')
}

fn parser_t.add(*self, int op, ptr<value_t> a, ptr<value_t> b, bool next):value_t {
    f64 way = op == PLUS ? 1.0 : -1.0
    if b.percent { return a.like(a.effective() * (1.0 + way * b.amount / 100.0)) }
    // A number alone takes the unit beside it, but right behind one it is a unit half typed.
    if a.is_number() || b.is_number() {
        if next && !(a.is_number() && b.is_number()) { return value_t{} }
        if b.is_number() { return a.like(a.effective() + way * b.effective()) }
        return b.like(a.effective() + way * b.amount)
    }
    if a.unit == null && b.unit == null {
        // 5 feet 3 inches are feet; with a sign the last one counts.
        var c = next ? exchange(b.amount, b.money, a.money) : exchange(a.amount, a.money, b.money)
        if !c[0] { return value_t{} }
        return next ? a.like(a.amount + way * c[1]) : b.like(c[1] + way * b.amount)
    }
    if a.unit == null || b.unit == null || !a.unit.fits(b.unit) {
        if a.unit != null && b.unit != null { return self.fail(op == PLUS ? 'Cannot add %@ and %@.' : 'Cannot subtract %@ and %@.', a.kind_name(), b.kind_name()) }
        if b.unit == null { return self.fail(op == PLUS ? 'Cannot add %@ and Currency.' : 'Cannot subtract %@ and Currency.', a.kind_name(), '') }
        return self.fail(op == PLUS ? 'Cannot add Currency and %@.' : 'Cannot subtract Currency and %@.', b.kind_name(), '')
    }
    if a.unit.kind == TEMPERATURE && a.unit.symbol != b.unit.symbol { return self.fail('Cannot combine temperatures with different units.', '', '') }
    var c = next ? self.measure(b.amount, b.unit, a.unit) : self.measure(a.amount, a.unit, b.unit)
    if !c[0] { return value_t{} }
    return next ? a.like(a.amount + way * c[1]) : b.like(c[1] + way * b.amount)
}

fn parser_t.multiply(*self, ptr<value_t> a, ptr<value_t> b):value_t {
    if a.is_number() { return b.like(a.effective() * b.effective()) }
    if b.is_number() { return a.like(a.effective() * b.effective()) }
    if a.unit == null && b.unit == null { return self.fail('Multiplication of these unit values is not supported.', '', '') }
    return self.join_units(a, b, false)
}

fn parser_t.divide(*self, ptr<value_t> a, ptr<value_t> b):value_t {
    if b.effective() == 0.0 { return value_t{} }
    if b.is_number() { return a.like(a.effective() / b.effective()) }
    if a.is_number() {
        var u = b.as_unit()
        if u == null { return value_t{} }
        var under = power_unit(u, -1.0)
        if under == null { return value_t{} }
        var plain = base(&under.dim)
        return derived(a.effective() / (b.effective() * u.factor), &under.dim, plain != null ? plain : under)
    }
    if a.unit != null && b.unit != null {
        if !a.unit.fits(b.unit) || a.unit.money >= 0 || b.unit.money >= 0 {
            var v = self.join_units(a, b, true)
            v.fuel = (a.unit.kind == VOLUME && b.unit.kind == LENGTH) || (a.unit.kind == LENGTH && b.unit.kind == VOLUME)
            return v
        }
        if a.unit.kind == TEMPERATURE { return self.fail('Division of temperature values is not supported.', '', '') }
        return value_of(a.amount * a.unit.factor / (b.amount * b.unit.factor))
    }
    if a.unit == null && b.unit == null {
        var c = exchange(b.amount, b.money, a.money)
        if !c[0] { return value_t{} }
        return value_of(a.amount / c[1])
    }
    return self.join_units(a, b, true)
}

fn value_t.as_unit(*self):ptr<unit_t> { return self.unit != null ? self.unit : money_unit(self.money) }

// A product or a quotient of two units.
fn parser_t.join_units(*self, ptr<value_t> a, ptr<value_t> b, bool dividing):value_t {
    var x = a.as_unit()
    var y = b.as_unit()
    if x == null || y == null { return value_t{} }
    f64 amount = b.effective()
    if x.money < 0 && y.money < 0 && x.made && y.made {
        var d = x.dim.plus(&y.dim, dividing ? -1.0 : 1.0)
        ptr<unit_t> u = null
        if !dividing { u = product_unit(x, y) }
        if u == null { u = base(&d) }
        if u != null || d.equals('') {
            f64 v = dividing ? a.effective() * x.factor / (amount * y.factor) : a.effective() * x.factor * amount * y.factor
            return derived(v, &d, u)
        }
    }
    if x.money >= 0 && y.money >= 0 && x.money != y.money {
        var c = exchange(1.0, y.money, x.money)
        if !c[0] || !y.made { return value_t{} }
        amount *= libc.pow(c[1], y.dim.of[D_MONEY])
        y = ar.new(unit_t{symbol: replace(y.symbol, code(y.money), code(x.money)), name: y.name, kind: y.kind, factor: y.factor, made: true, dim: y.dim, money: x.money})
    }
    var both = combine(x, y, dividing)
    if both == null { return self.fail('Multiplication of these unit values is not supported.', '', '') }
    f64 v = dividing ? a.effective() * x.factor / (amount * y.factor) : a.effective() * x.factor * amount * y.factor
    ptr<unit_t> u = null
    if !dividing { u = product_unit(x, y) }
    if u == null { u = base(&both.dim) }
    if u == null { u = both }
    return derived(v, &both.dim, u)
}

// `v`, counted in what the plain units are, as so much of `u`.
fn derived(f64 v, ptr<dim_t> d, ptr<unit_t> u):value_t {
    if !finite(v) { return value_t{} }
    if d.equals('') { return value_of(v) }
    if u == null { u = base(d) }
    if u == null { return value_t{} }
    if u.money >= 0 && d.equals('$') { return value_t{ok: true, amount: v, money: u.money} }
    return value_t{ok: finite(v / u.factor), amount: v / u.factor, unit: u}
}

// Odd roots keep the sign: the cube root of -8m3 is -2 m.
fn root_of(ptr<value_t> v, f64 degree):value_t {
    if libc.fmod(degree, 2.0) != 1.0 || v.effective() >= 0.0 { return raise(v, 1.0 / degree) }
    var size = *v
    size.amount = -v.amount
    var out = raise(&size, 1.0 / degree)
    out.amount = -out.amount
    return out
}

fn raise(ptr<value_t> v, f64 power):value_t {
    if v.money >= 0 { return value_t{} }
    if v.unit == null { return value_of(libc.pow(v.effective(), power)) }
    if !v.unit.made { return value_t{} }
    var d = v.unit.dim.power(power)
    var u = base(&d)
    if u == null { u = power_unit(v.unit, power) }
    return derived(libc.pow(v.amount * v.unit.factor, power), &d, u)
}

// The unit or the money called `name`, on the amount `v`.
fn quantity_of(f64 v, string name):value_t {
    var u = unit(name)
    if u != null { return value_t{ok: true, amount: v, unit: u} }
    var m = find(MONEY, name)
    return value_t{ok: m >= 0, amount: v, money: m}
}

fn parser_t.operand(*self):value_t {
    var v = self.prefix()
    for v.ok {
        var k = self.kind(0)
        if k == WORD {
            if !v.is_number() || v.percent || v.truth { return v }
            var q = quantity_of(v.amount, self.t[self.at].name)
            if !q.ok { return v }
            v = q
            self.dimensions += 1
            self.at += 1
        } else if k == TIMES || k == OVER {
            // 5 m / s, but not 5 m / 2 s.
            if v.is_number() || self.kind(1) != WORD { return v }
            var end = self.at + 1
            var by = unit_factor(self.t, &end)
            if by == null || (end < self.t.len() && self.t[end].plain()) { return v }
            var both = combine(v.as_unit(), by, k == OVER)
            if both == null { return v }
            v.unit = both
            v.money = -1
            self.dimensions += 1
            self.at = end
        } else if k == PERCENT {
            if !v.is_number() || v.percent || v.truth { return value_t{} }
            v.percent = true
            self.at += 1
        } else if k == NOT {
            if !v.is_number() || v.percent || v.truth || v.amount < 0.0 || !is_whole(v.amount) || v.amount > 170.0 { return value_t{} }
            v.amount = factorial(v.amount)
            self.at += 1
        } else {
            return v
        }
    }
    return v
}

fn parser_t.prefix(*self):value_t {
    var k = self.kind(0)
    if k == OPEN { return self.group() }
    if k == NUMBER || k == SHORT || k == LITERAL {
        self.at += 1
        return value_t{ok: true, amount: self.t[self.at - 1].value}
    }
    if k == FLIP || k == MINUS || k == PLUS {
        self.at += 1
        var v = self.expression(BIND_SIGN)
        if !v.ok || v.truth { return value_t{} }
        if k == PLUS { return v }
        if k == MINUS { return v.like(-v.effective()) }
        if !v.is_number() { return value_t{} }
        var c = bits(FLIP, v.effective(), 0.0)
        return value_t{ok: c[0], amount: c[1]}
    }
    if k == WORD { return self.word() }
    return value_t{}
}

fn parser_t.root(*self, int skip, f64 degree):value_t {
    self.at += skip
    var v = self.operand()
    if !v.ok || v.truth { return value_t{} }
    self.operations += 1
    return root_of(&v, degree)
}

fn parser_t.word(*self):value_t {
    var name = self.t[self.at].name
    if (name == 'square' || name == 'cube') && self.says(1, 'root') { return self.root(self.says(2, 'of') ? 3 : 2, name == 'square' ? 2.0 : 3.0) }
    if name == 'root' && self.at + 1 < self.t.len() && self.t[self.at + 1].plain() && self.says(2, 'of') {
        f64 degree = self.t[self.at + 1].value
        if degree < 2.0 || !is_whole(degree) { return value_t{} }
        return self.root(3, degree)
    }
    f64 c = constant(name)
    if c != 0.0 {
        self.at += 1
        return value_of(c)
    }
    if self.kind(1) == OPEN && one_of(name, MANY) { return self.function(name) }
    var n = nth(name, ONE)
    if n >= 0 { return self.call(name, n) }
    // 100 / s is over one second; only there, so that m s goes on being two units.
    if self.at > 0 && self.t[self.at - 1].kind == OVER && is_unit(name) {
        self.at += 1
        self.dimensions += 1
        return value_t{ok: true, amount: 1.0, unit: unit(name)}
    }
    if is_unit(name) || self.at + 1 >= self.t.len() || !self.t[self.at + 1].plain() { return value_t{} }
    var m = find(MONEY, name)
    if m < 0 { return value_t{} }
    self.at += 2
    self.dimensions += 1
    return value_t{ok: true, amount: self.t[self.at - 1].value, money: m}
}

// A function of what follows, without brackets as well.
fn parser_t.call(*self, string name, int n):value_t {
    self.at += 1
    var v = self.operand()
    if !v.ok || v.truth { return value_t{} }
    self.operations += 1
    if name == 'log' && self.says(0, 'base') {
        self.at += 1
        if !v.is_number() { return value_t{} }
        var b = self.operand()
        if !b.ok || !b.is_number() || b.truth || !finite(v.effective()) || !finite(b.effective()) { return value_t{} }
        var two = call_two('log', v.effective(), b.effective())
        if !two[0] { return value_t{} }
        return value_of(two[1])
    }
    if v.is_number() { return value_of(call_one(n, v.effective())) }
    if v.is_kind(ANGLE) && one_of(name, 'sin|cos|tan|cot|sec|csc') { return value_of(call_one(n, v.amount * v.unit.factor)) }
    if name == 'sqrt' { return raise(&v, 0.5) }
    if name == 'cbrt' { return root_of(&v, 3.0) }
    if one_of(name, 'abs|floor|ceil|round|trunc') { return v.like(call_one(n, v.amount)) }
    return value_t{}
}

// `b` in what `a` comes in.
fn parser_t.comparable(*self, ptr<value_t> b, ptr<value_t> a):(bool, f64) {
    if a.truth || b.truth { return (false, 0.0) }
    if a.is_number() && b.is_number() { return (true, b.effective()) }
    if a.unit != null && b.unit != null && a.unit.fits(b.unit) { return self.measure(b.effective(), b.unit, a.unit) }
    if a.money >= 0 && b.money >= 0 { return exchange(b.effective(), b.money, a.money) }
    self.fail('Cannot compare values with different dimensions.', '', '')
    return (false, 0.0)
}

fn parser_t.function(*self, string name):value_t {
    self.at += 2
    var keeps = one_of(name, MEASURES)
    var amounts = vec<f64>.alloc(ar, 0.0, 0)
    // All are read before the first one is compared with the others.
    var all = vec<value_t>.alloc(ar, value_t{}, 0)
    for true {
        var end = self.end(true)
        if end < 0 { return value_t{} }
        var v = self.scope(end)
        if !v.ok || v.truth { return value_t{} }
        all.push(v)
        self.at = end + 1
        if self.t[end].kind == CLOSE { break }
    }
    self.operations += 1
    var first = all[0]
    var i = 0
    for i < all.len() {
        var v = all[i]
        if keeps && !(name == 'round' && i == 1) {
            var c = self.comparable(&v, &first)
            if !c[0] { return value_t{} }
            amounts.push(c[1])
        } else {
            if !v.is_number() { return value_t{} }
            amounts.push(v.effective())
        }
        i += 1
    }
    var c = call_many(name, amounts)
    if !c[0] { return value_t{} }
    if keeps { return first.like(c[1]) }
    return value_of(c[1])
}

// Where what begins here ends: at the bracket that closes or, with `commas`, at a comma before it; -1 for neither.
fn parser_t.end(*self, bool commas):int {
    var depth = 0
    var i = self.at
    for i < self.t.len() {
        var k = self.t[i].kind
        if k == OPEN { depth += 1 }
        if depth == 0 && (k == CLOSE || (k == COMMA && commas)) { return i }
        if k == CLOSE { depth -= 1 }
        i += 1
    }
    return -1
}

fn parser_t.group(*self):value_t {
    self.at += 1
    var end = self.end(false)
    if end < 0 { return value_t{} }
    var v = self.scope(end)
    self.at = end + 1
    return v
}

// What stands in brackets has a conversion of its own: (20 sgd to usd) * 30.
fn parser_t.scope(*self, int end):value_t {
    var to = target_of(self.t, self.at, end)
    var v = self.scoped(to.ok ? to.at : end)
    if !v.ok { return v }
    self.at = end
    if !to.ok { return v }
    self.operations += 1
    return self.convert(&v, to.name)
}

// A unit alone is one of it.
fn parser_t.scoped(*self, int end):value_t {
    if self.at < end && self.t[self.at].kind == WORD {
        var v = value_t{}
        if end - self.at == 1 { v = quantity_of(1.0, self.t[self.at].name) }
        if !v.ok {
            var u = unit_in(self.t[self.at..end])
            if u != null { v = value_t{ok: true, amount: 1.0, unit: u} }
        }
        if v.ok {
            self.at = end
            self.dimensions += 1
            return v
        }
    }
    var v = self.expression(0)
    if self.at != end { return value_t{} }
    return v
}

// --- conversions ------------------------------------------------------------------------------------------------------------

// What stands behind the `to` at `at`.
type target_t = struct {
    bool ok
    int at
    string name
}

fn target_name(vec<token_t> t):string {
    var names = strings()
    var i = 0
    for i < t.len() {
        var k = t[i].kind
        if k == WORD {
            names.push(t[i].name)
        } else if k == NUMBER {
            names.push(plain(t[i].value))
        } else if k < 128 {
            names.push(sign_text(k))
        }
        i += 1
    }
    return join(names, ' ')
}

// How a sign is written.
fn sign_text(int k):string {
    if k <= AT_LEAST { return cell('xor|<<|>>|==|≠|≤|≥', k - XOR) }
    [u8;1] one = [k as u8]
    return str.at(&one[0] as anyptr, 1)
}

fn target_of(vec<token_t> t, int from, int end):target_t {
    var depth = 0
    var i = from
    for i < end {
        if t[i].kind == OPEN { depth += 1 }
        if t[i].kind == CLOSE { depth -= 1 }
        if depth == 0 && i + 1 < end && t[i].joins() {
            var rest = t[(i + 1)..end]
            if rest.len() == 1 && rest[0].kind == WORD { return target_t{ok: true, at: i, name: rest[0].name} }
            if rest.len() == 2 || rest.len() == 3 {
                var name = target_name(rest)
                var pair = two_units(name)
                if pair[0] != null { return target_t{ok: true, at: i, name: name} }
            }
            if unit_in(rest) != null { return target_t{ok: true, at: i, name: target_name(rest)} }
        }
        i += 1
    }
    return target_t{}
}

// 1.75 m to feet and inches: the larger of the two first.
fn two_units(string name):(ptr<unit_t>, ptr<unit_t>) {
    var w = without(filled(name, 32), 'and|&')
    if w.len() != 2 { return (null, null) }
    var a = unit_of(w[0])
    var b = unit_of(w[1])
    if a == null || b == null || a.kind != b.kind || a.factor == b.factor || a.kind == TEMPERATURE || a.kind == COMPOUND { return (null, null) }
    if a.factor > b.factor { return (a, b) }
    return (b, a)
}

fn parser_t.convert(*self, ptr<value_t> v, string name):value_t {
    if v.is_number() { return value_t{} }
    var to = unit(name)
    if v.unit == null {
        var m = find(MONEY, name)
        if m >= 0 {
            var c = exchange(v.amount, v.money, m)
            return value_t{ok: c[0], amount: c[1], money: m}
        }
        if to == null { return value_t{} }
        return self.fail('Cannot convert %@ to %@.', words.t('Currency'), kind_name(to.kind))
    }
    var from = v.unit
    if to == null && has_byte(name, 32) { to = unit_in(tokenize(name)) }
    if to == null {
        if find(MONEY, name) < 0 { return value_t{} }
        return self.fail('Cannot convert %@ to %@.', kind_name(from.kind), words.t('Currency'))
    }
    var c = (false, 0.0)
    if from.fits(to) {
        c = self.measure(v.effective(), from, to)
    } else if turned(from, to, v.fuel) {
        c = turn(v.effective(), from, to)
    } else {
        c = arc(v.effective(), from, to)
        if !c[0] { return self.fail('Cannot convert %@ to %@.', kind_name(from.kind), kind_name(to.kind)) }
    }
    return value_t{ok: c[0] && finite(c[1]), amount: c[1], unit: to}
}

fn parser_t.measure(*self, f64 amount, ptr<unit_t> from, ptr<unit_t> to):(bool, f64) {
    f64 v = amount
    if from.money >= 0 && to.money >= 0 && from.money != to.money {
        var c = exchange(1.0, from.money, to.money)
        if !c[0] || !from.made { return (false, 0.0) }
        v *= libc.pow(c[1], from.dim.of[D_MONEY])
    }
    return (true, change_unit(v, from, to))
}

// What so much of one money is in another. There are no exchange rates: only a bitcoin is always as many satoshis.
fn exchange(f64 amount, int from, int to):(bool, f64) {
    f64 out = amount
    if from != to {
        if code(from) == 'BTC' && code(to) == 'SATS' { out *= 100000000.0 } else if code(from) == 'SATS' && code(to) == 'BTC' { out *= 0.00000001 } else { return (false, 0.0) }
    }
    return (finite(out), out)
}
