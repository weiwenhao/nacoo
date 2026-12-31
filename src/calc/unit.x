// unit.x: amounts, and what they are in other units
mod calc

import libc
import nacoo.src.str
import nacoo.src.words

// The number, in the answer `a`.
fn answer_t.number(*self, f64 v, string behind) {
    var s = plain(v)
    self.shown = str.cat(grouped(s), behind)
    self.copied = str.cat(s, behind)
}

fn answer_t.text(*self, string s) {
    self.shown = s
    self.copied = s
}

fn answer_t.quantity(*self, ptr<value_t> v) {
    if v.unit != null {
        var s = plain(v.amount)
        self.shown = str.cat3(grouped(s), ' ', v.unit.symbol)
        // 24px, as a style sheet has it.
        self.copied = str.cat3(s, v.unit.kind == PIXELS ? '' : ' ', v.unit.symbol)
    } else if v.money >= 0 {
        var s = cents(v.amount)
        var c = code(v.money)
        self.shown = str.cat3(grouped(s), ' ', c)
        self.copied = str.cat3(s, ' ', c)
    } else {
        self.number(v.effective(), '')
    }
}

fn card(string expression, string source, string target):answer_t { return answer_t{ok: true, expression: expression, source: source, target: target, chains: true} }

#inline never
fn result(string expression):answer_t { return card(expression, words.t('Expression'), words.t('Result')) }

// Of a phrase, which is given back with single blanks.
fn phrase(string query, string target):answer_t { return card(join(words_of(query), ' '), words.t('Expression'), words.t(target)) }

fn message(string query, string text):answer_t { return answer_t{ok: true, failed: true, expression: query, shown: text, chains: true} }

fn value_card(string query, string target, ptr<value_t> v):answer_t {
    if !v.ok || !finite(v.amount) { return answer_t{} }
    var a = phrase(query, target)
    a.quantity(v)
    return a
}

fn number_card(string query, string target, f64 v, string behind):answer_t {
    if !finite(v) { return answer_t{} }
    var a = phrase(query, target)
    a.number(v, behind)
    return a
}

// Text that is no query of its own.
#inline never
fn text_card(string query, string target, string text):answer_t {
    var a = phrase(query, target)
    a.text(text)
    a.chains = false
    return a
}

// --- an expression with units -----------------------------------------------------------------------------------------------

// `alone`: 2 m stays 2 m, where otherwise it is told in feet.
fn quantity(vec<token_t> t, string query, bool alone):answer_t {
    if t.len() == 1 && t[0].kind == LITERAL { return answer_t{} }
    var to = target_of(t, 0, t.len())
    var left = t
    if to.ok { left = t[0..to.at] }
    var span = one_of(to.name, 'timespan|duration')
    if to.ok && !span && is_simple(left) && (is_unit(to.name) || find(MONEY, to.name) >= 0) { return answer_t{} }
    var p = parser_t{t: left}
    var a = p.quantity(query, &to, alone)
    if p.issue.len() > 0 { return message(query, p.issue) }
    return a
}

// 10 km, $10, km: these are told with the names of both units.
fn is_simple(vec<token_t> t):bool {
    if t.len() == 1 { return t[0].kind == WORD }
    return t.len() == 2 && ((t[0].plain() && t[1].kind == WORD) || (t[0].kind == WORD && t[1].plain()))
}

fn parser_t.quantity(*self, string query, ptr<target_t> to, bool alone):answer_t {
    var none = answer_t{}
    var t = self.t
    var v = self.parse()
    if !v.ok { return none }
    if v.truth {
        if to.ok { return none }
        var a = result(expression_of(t))
        a.target = words.t('Boolean')
        a.text(v.amount == 0.0 ? 'false' : 'true')
        a.chains = false
        return a
    }
    if self.dimensions == 0 {
        if to.ok || (self.operations == 0 && (alone || t.len() < 2)) { return none }
        var a = result(as_typed(query))
        a.quantity(&v)
        return a
    }
    if to.ok { return self.told_in(&v, to.name) }
    if v.unit != null {
        if !alone && self.operations == 0 && self.dimensions == 1 && t[t.len() - 1].kind == WORD && is_unit(t[t.len() - 1].name) { return none }
        // 5 usd per gallon is no calculation either.
        if self.operations == 0 && !alone && (self.dimensions < 2 || v.unit.money >= 0) { return none }
        return self.measured(&v)
    }
    if self.operations > 0 { return self.measured(&v) }
    // An amount alone is something to search for.
    if v.money < 0 || !alone { return none }
    var amount = str.cat3(display(v.amount), ' ', code(v.money))
    var a = card(amount, words.t('Expression'), money_name(v.money))
    a.quantity(&v)
    return a
}

#inline never
fn parser_t.measured(*self, ptr<value_t> v):answer_t {
    if !v.ok { return answer_t{} }
    var a = result(expression_of(self.t))
    if v.unit != null { a.target = v.unit.name }
    if v.money >= 0 { a.target = money_name(v.money) }
    a.quantity(v)
    return a
}

fn parser_t.told_in(*self, ptr<value_t> v, string name):answer_t {
    var none = answer_t{}
    if one_of(name, 'timespan|duration') {
        if !v.is_kind(TIME) || !finite(v.amount * v.unit.factor) { return none }
        var a = result(expression_of(self.t))
        if self.operations == 0 { a.source = v.unit.name }
        a.target = words.t('Timespan')
        a.text(timespan(v.amount * v.unit.factor))
        return a
    }
    var two = two_units(name)
    var large = two[0]
    var small = two[1]
    if large != null {
        if !v.is_kind(large.kind) || !finite(v.amount * v.unit.factor / small.factor) { return none }
        var a = result(expression_of(self.t))
        if self.operations == 0 { a.source = v.unit.name }
        a.target = v.unit.kind == TIME ? words.t('Timespan') : words.fill2(words.t('%@ and %@'), large.name, small.name)
        a.text(in_both(v.amount, v.unit, large, small))
        return a
    }
    var to = self.convert(v, name)
    if to.ok && to.is_number() { return none }
    return self.measured(&to)
}

// 5 ft 3 in: whole ones of the larger unit; of time whole ones of both.
fn in_both(f64 amount, ptr<unit_t> from, ptr<unit_t> large, ptr<unit_t> small):string {
    f64 ratio = large.factor / small.factor
    f64 total = libc.fabs(amount) * from.factor / small.factor
    if from.kind == TIME { total = libc.round(total) }
    f64 whole = libc.floor(total / ratio)
    f64 rest = total - whole * ratio
    if rest < ratio * 0.0000000001 { rest = 0.0 }
    // 11.9999999999 inches would be shown as 12.
    var shown = real(plain(rest))
    if shown[1] >= ratio {
        whole += 1.0
        rest = 0.0
    }
    var o = str.buf()
    if amount < 0.0 { o.byte(45) }
    if whole > 0.0 {
        o.add(str.cat3(display(whole), ' ', large.symbol))
        if rest > 0.0 { o.byte(32) }
    }
    if rest > 0.0 || whole <= 0.0 { o.add(str.cat3(display(rest), ' ', small.symbol)) }
    return o.done()
}

// Seconds in weeks, days, hours, minutes and seconds: 2 hr 25 min.
fn timespan(f64 seconds):string {
    f64 rest = libc.round(libc.fabs(seconds))
    if !finite(seconds) { return display(seconds) }
    if rest == 0.0 { return str.cat(display(seconds), ' s') }
    [f64;5] steps = [604800.0, 86400.0, 3600.0, 60.0, 1.0]
    var o = str.buf()
    if seconds < 0.0 { o.byte(45) }
    var first = true
    var i = 0
    for i < 5 {
        if rest >= steps[i] {
            f64 n = libc.trunc(rest / steps[i])
            rest -= n * steps[i]
            if !first { o.byte(32) }
            first = false
            o.add(grouped(fixed(n, 0)))
            o.byte(32)
            o.add(cell('wk|day|hr|min|s', i))
        }
        i += 1
    }
    return o.done()
}

// --- the expression, told again ---------------------------------------------------------------------------------------------

// The query with single blanks and the signs of arithmetic.
fn as_typed(string query):string {
    var o = str.buf()
    var blank = false
    var i = 0
    for i < query.len() {
        var g = glyph(query, i)
        var next = i + g[1]
        if space(g[0]) {
            blank = o.len() > 0
        } else {
            if blank { o.byte(32) }
            blank = false
            // A sign with an accent on it is none.
            var alone = next >= query.len() || query[next] < 128 || after(query, i) == next
            if g[0] == TIMES && alone { o.add('×') } else if g[0] == OVER && alone { o.add('÷') } else { o.add(query[i..next]) }
        }
        i = next
    }
    return o.done()
}

// 5 ft + 3 in: units by their symbols, money behind its amount.
fn expression_of(vec<token_t> t):string {
    var o = str.buf()
    // Whether the next one stands right beside the last.
    var close = true
    var i = 0
    for i < t.len() {
        var k = t[i].kind
        var name = t[i].name
        var text = ''
        var closes = k == CLOSE || k == PERCENT || k == NOT || k == COMMA
        var opens = k == OPEN || (k == WORD && i + 1 < t.len() && t[i + 1].kind == OPEN && is_function(name))
        if k == WORD {
            var u = unit(name)
            var m = -1
            if u == null { m = find(MONEY, name) }
            if m >= 0 && i + 1 < t.len() && t[i + 1].plain() {
                i += 1
                text = str.cat3(plain(t[i].value), ' ', code(m))
            } else if u != null {
                text = u.symbol
            } else if m >= 0 {
                text = code(m)
            } else {
                text = name
            }
        } else if k == NUMBER || k == SHORT {
            text = plain(t[i].value)
        } else if k == LITERAL {
            text = in_base(t[i].bits, 10)
        } else if k == ARROW {
            text = '→'
        } else if k == TIMES {
            text = '×'
        } else if k == OVER {
            text = '÷'
        } else {
            text = sign_text(k)
            if k == PLUS || k == MINUS { opens = i == 0 || begins(&t[i - 1]) }
        }
        if o.len() > 0 && !close && !closes { o.byte(32) }
        o.add(text)
        close = opens
        i += 1
    }
    return o.done()
}

// Whether a sign behind it belongs to what follows.
fn begins(ptr<token_t> t):bool {
    if t.kind == WORD { return !is_unit(t.name) && find(MONEY, t.name) < 0 && constant(t.name) == 0.0 }
    return t.kind < ARROW && t.kind != CLOSE && t.kind != PERCENT && t.kind != NOT && t.kind != COMMA
}

// --- from one unit to another -----------------------------------------------------------------------------------------------

// The number that stands before a unit, 1 when there is none.
fn amount_of(vec<token_t> t):(bool, f64) {
    if t.len() == 0 { return (true, 1.0) }
    return scalar(t)
}

fn converted(f64 input, ptr<unit_t> from, ptr<unit_t> to, f64 output):answer_t {
    if !finite(output) { return answer_t{} }
    var a = card(str.cat3(display(input), ' ', from.symbol), from.name, to.name)
    var v = value_t{ok: true, amount: output, unit: to}
    a.quantity(&v)
    return a
}

// 10 km to mi, and km mi.
fn unit_conversion(vec<token_t> t, string query):answer_t {
    var none = answer_t{}
    var n = t.len()
    if n < 2 || t[n - 1].kind != WORD { return none }
    var to = unit(t[n - 1].name)
    if to == null { return none }
    if n == 2 {
        if t[0].kind != WORD { return none }
        var from = unit(t[0].name)
        // Of one kind only, as other words are looked for in pairs.
        if from == null || from.kind != to.kind { return none }
        return converted(1.0, from, to, change_unit(1.0, from, to))
    }
    if !t[n - 2].joins() || t[n - 3].kind != WORD { return none }
    var from = unit(t[n - 3].name)
    if from == null { return none }
    var input = amount_of(t[0..(n - 3)])
    if !input[0] { return none }
    if from.kind != to.kind && turned(from, to, false) {
        var c = turn(input[1], from, to)
        if !c[0] { return none }
        return converted(input[1], from, to, c[1])
    }
    var c = arc(input[1], from, to)
    if c[0] { return converted(input[1], from, to, c[1]) }
    if from.kind != to.kind { return message(query, words.fill2(words.t('Cannot convert %@ to %@.'), kind_name(from.kind), kind_name(to.kind))) }
    return converted(input[1], from, to, change_unit(input[1], from, to))
}

// 20 eur to usd, $20 usd, and between them only when there is an amount: `try all` are words.
type exchange_t = struct {
    bool ok
    f64 amount
    int from
    int to
    // Of one side that is no money, its kind; -1.
    int kind = -1
}

fn exchange_of(vec<token_t> all):exchange_t {
    var none = exchange_t{}
    var t = all
    var n = t.len()
    if n >= 2 && t[0].kind == WORD && t[1].plain() && find(MONEY, t[0].name) >= 0 {
        t = tokens()
        t.push(all[1])
        t.push(all[0])
        put(&t, all[2..n])
    }
    if n < 3 || t[n - 1].kind != WORD { return none }
    var joined = t[n - 2].joins()
    var at = joined ? n - 3 : n - 2
    if t[at].kind != WORD { return none }
    var x = exchange_t{from: find(MONEY, t[at].name), to: find(MONEY, t[n - 1].name)}
    if x.from < 0 && x.to < 0 { return none }
    if x.from < 0 || x.to < 0 {
        var u = unit(x.from < 0 ? t[at].name : t[n - 1].name)
        if !joined || u == null { return none }
        x.kind = u.kind
        x.ok = true
        return x
    }
    var amount = amount_of(t[0..at])
    x.ok = amount[0]
    x.amount = amount[1]
    return x
}

fn is_exchange(vec<token_t> t):bool {
    var x = exchange_of(t)
    return x.ok && x.kind < 0
}

fn money_conversion(vec<token_t> t, string query):answer_t {
    var x = exchange_of(t)
    if !x.ok { return answer_t{} }
    if x.kind >= 0 {
        var money = words.t('Currency')
        var other = kind_name(x.kind)
        return message(query, words.fill2(words.t('Cannot convert %@ to %@.'), x.from < 0 ? other : money, x.from < 0 ? money : other))
    }
    var c = exchange(x.amount, x.from, x.to)
    if !c[0] { return answer_t{} }
    var a = card(str.cat3(display(x.amount), ' ', code(x.from)), money_name(x.from), money_name(x.to))
    var v = value_t{ok: true, amount: c[1], money: x.to}
    a.quantity(&v)
    return a
}

// What a unit alone is told in, by symbol. Between | and =, as in `look`.
const TOLD = 'mm=in|cm=in|m=ft|km=mi|dm=cm|in=cm|ft=m|yd=m|mi=km|mg=g|g=oz|kg=lb|oz=g|lb=kg|°C=f|°F=c|K=c|ms=s|s=ms|min=s|hr=min|day=hr|week=day|mo=day|yr=day|workdays=hr|mm²=in2|cm²=in2|m²=ft2|km²=mi2|in²=cm2|ft²=m2|yd²=m2|mi²=km2|acre=m2|ha=acre|dm²=cm2|mL=floz|L=gal|cup=ml|tbsp=ml|tsp=ml|gal=l|qt=l|pt=ml|fl oz=ml|cL=ml|dL=ml|mm³=ml|cm³=ml|dm³=l|m³=l|in³=ml|ft³=l|yd³=l|L/s=l/min|L/min=l/h|L/h=l/min|m³/s=l/s|m³/h=l/min|gal/min=l/min|mpg=km/l|km/L=mpg|bit=b|B=bit|kB=kib|MB=mib|GB=gib|TB=tib|PB=tb|KiB=kb|MiB=mb|GiB=gb|TiB=tb|deg=rad|rad=deg|grad=deg|turn=deg|arcmin=deg|arcsec=deg|km/h=mph|mph=kmh|m/s=kmh|kn=kmh|ft/s=mph|bar=psi|psi=bar|atm=psi|mbar=psi|kPa=psi|hPa=psi|mmHg=psi|Torr=psi|Mbps=kbps|Gbps=mbps|Kbps=bps|bps=kbps|Tbps=gbps|Bps=bps|kBps=kbps|MBps=mbps|GBps=gbps|TBps=tbps|Wh=kwh|mWh=wh|kWh=wh|MWh=kwh|W=kw|mW=w|kW=w|MW=kw|A=ma|mA=a|µA=ma|MA=a|V=mv|mV=v|kV=v|MV=kv|Ω=kohm|mΩ=ohm|kΩ=ohm|MΩ=kohm|As=ah|Ah=mah|mAh=ah|MAh=ah|px=rem|rem=px|em=px|ppi=px/cm|px/cm=ppi|px/mm=ppi|px/m=ppi'

// 50 cm; meters are told in feet and inches. 5 k stays a search.
fn alone_conversion(vec<token_t> t):answer_t {
    var none = answer_t{}
    var n = t.len()
    if n < 2 || t[n - 1].kind != WORD || t[n - 1].says('k') { return none }
    var from = unit(t[n - 1].name)
    if from == null { return none }
    var to = unit(look(TOLD, from.symbol))
    if to == null { return none }
    var input = scalar(t[0..(n - 1)])
    if !input[0] { return none }
    f64 out = change_unit(input[1], from, to)
    var a = converted(input[1], from, to, out)
    if a.ok && from.symbol == 'm' { a.text(feet_inches(out)) }
    return a
}

fn feet_inches(f64 feet):string {
    f64 size = libc.fabs(feet)
    f64 whole = libc.trunc(size)
    var inches = display((size - whole) * 12.0)
    var o = str.buf()
    if feet < 0.0 { o.byte(45) }
    if whole != 0.0 {
        o.add(display(whole))
        o.add(whole == 1.0 ? ' foot ' : ' feet ')
    }
    o.add(inches)
    o.add(inches == '1' ? ' inch' : ' inches')
    return o.done()
}
