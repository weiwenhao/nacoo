//! Arithmetic asked in words: rounding, other notations, lists, primes, roots, proportions.

use super::parser::{Amount, number, value};
use super::token::{Op, Token, joined, mentions, operands};
use super::units::{Kind, Unit};
use super::{Answer, Value, math, write};

fn quantity(query: &str, badge: &'static str, amount: &Amount) -> Option<Answer> {
    amount.n.is_finite().then(|| Answer::phrase(query, badge, Value::of(amount)))
}

fn count(query: &str, badge: &'static str, n: f64) -> Option<Answer> {
    n.is_finite().then(|| Answer::phrase(query, badge, Value::number(n, "")))
}

fn text(query: &str, badge: &'static str, text: impl Into<String>) -> Answer {
    Answer::phrase(query, badge, Value::text(text))
}

// --- rounding ---------------------------------------------------------------------------------

/// `1/3 to 2 dp`, `round 17 up to nearest 5`, `0.75 as fraction`.
pub fn rounding(tokens: &[Token], query: &str) -> Option<Answer> {
    const WORDS: [&str; 13] = [
        "round", "rounded", "nearest", "dp", "decimal", "decimals", "digit", "digits", "places",
        "fraction", "frac", "improper", "mixed",
    ];
    if !mentions(tokens, &WORDS) {
        return None;
    }
    fraction(tokens, query).or_else(|| rounded(tokens, query))
}

type Rule = fn(f64) -> f64;

/// `up` or `down`.
fn direction(rest: &mut &[Token]) -> Option<Rule> {
    let (first, after) = rest.split_first()?;
    let rule: Rule = match first.as_word()? {
        "up" => f64::ceil,
        "down" => f64::floor,
        _ => return None,
    };
    *rest = after;
    Some(rule)
}

fn rounded(tokens: &[Token], query: &str) -> Option<Answer> {
    let mut rest = tokens;
    let mut rule = None;
    let leads = rest.first()?.is("round");
    if leads {
        rest = &rest[1..];
        rule = direction(&mut rest);
    }
    let stops: &[&str] = if leads { &["rounded", "to", "up", "down"] } else { &["rounded", "to"] };
    let end = rest.iter().position(|token| token.is_any(stops))?;
    let mut amount = value(&rest[..end]).filter(|amount| !amount.percent)?;
    rest = &rest[end..];
    let named = rest[0].is("rounded");
    if named || leads && !rest[0].is("to") {
        if rule.is_some() {
            return None;
        }
        rest = &rest[usize::from(named)..];
        rule = direction(&mut rest);
    }
    let round = |n: f64, rule: Option<Rule>| rule.unwrap_or(f64::round)(n);
    amount.n = match precision(rest, &mut rule, named)? {
        Precision::Step(step) => round(amount.n / step, rule) * step,
        Precision::Places(places) => {
            let scale = 10f64.powf(places);
            round(amount.n * scale, rule) / scale
        }
    };
    quantity(query, "Rounded", &amount)
}

enum Precision {
    Step(f64),
    Places(f64),
}

/// `to nearest 5`, `to the next 10`, `to nearest 8th`, `to 2 dp`; `to 10` only after `up` or `down`.
/// Nothing is to whole numbers, when the words before `named` rounding.
fn precision(tokens: &[Token], rule: &mut Option<Rule>, named: bool) -> Option<Precision> {
    let Some((to, mut target)) = tokens.split_first() else {
        return (rule.is_some() || named).then_some(Precision::Step(1.0));
    };
    if !to.is("to") {
        return None;
    }
    if target.first().is_some_and(|first| first.is("the")) {
        target = &target[1..];
    }
    let first = target.first()?;
    let step = |tokens| number(tokens).filter(|&step| step > 0.0).map(Precision::Step);
    if first.is_any(&["next", "last"]) {
        // They tell the direction, which may not be the other one already.
        let up = first.is("next");
        if rule.is_some_and(|rule| (rule(0.5) == 1.0) != up) {
            return None;
        }
        *rule = Some(if up { f64::ceil } else { f64::floor });
    } else if !first.is("nearest") {
        if rule.is_some()
            && let Some(step) = step(target)
        {
            return Some(step);
        }
        let places = first.number().filter(|&n| n.round() == n && (0.0..=15.0).contains(&n))?;
        let words = "dp|digit|digits|decimal|decimals|places";
        let counted = operands(&target[1..], words)
            .or_else(|| operands(&target[1..], "decimal places|place|point|points"));
        return counted.map(|_| Precision::Places(places));
    }
    match &target[1..] {
        [Token::Word(name)] if let Some(size) = size(name) => Some(Precision::Step(size)),
        [n, end] if end.is_any(&["st", "nd", "rd", "th"]) && n.number().is_some_and(|n| n >= 2.0) => {
            Some(Precision::Step(1.0 / n.number()?))
        }
        target => step(target),
    }
}

fn size(name: &str) -> Option<f64> {
    Some(match name {
        "ten" => 10.0,
        "hundred" => 100.0,
        "thousand" => 1000.0,
        "million" => 1e6,
        "half" => 0.5,
        "third" => 1.0 / 3.0,
        "quarter" => 0.25,
        "tenth" => 0.1,
        "hundredth" => 0.01,
        "thousandth" => 0.001,
        _ => return None,
    })
}

fn fraction(tokens: &[Token], query: &str) -> Option<Answer> {
    let mixed = mentions(tokens, &["mixed"]);
    let forms: &[&str] = if mixed {
        &["mixed", "mixed number|fraction", "a mixed number|fraction"]
    } else {
        &["fraction|frac|improper", "a fraction", "improper fraction", "an improper fraction"]
    };
    let parts = ["as", "to", "in"]
        .iter()
        .find_map(|to| forms.iter().find_map(|form| operands(tokens, &format!("_ {to} {form}"))))?;
    let value = number(parts[0])?;
    let (top, bottom) = simplest(value.abs())?;
    let sign = if value < 0.0 && top > 0 { "-" } else { "" };
    let shown = match bottom {
        1 => format!("{sign}{top}"),
        _ if mixed && top > bottom => format!("{sign}{} {}/{bottom}", top / bottom, top % bottom),
        _ => format!("{sign}{top}/{bottom}"),
    };
    Some(text(query, "Fraction", shown))
}

/// The first fraction of the continued ones that is as good as `target`.
fn simplest(target: f64) -> Option<(i64, i64)> {
    if target.is_nan() || target >= 1e9 {
        return None;
    }
    let (mut top, mut bottom) = ((0.0, 1.0), (1.0, 0.0));
    let mut rest = target;
    for _ in 0..32 {
        let whole = rest.floor();
        top = (top.1, whole * top.1 + top.0);
        bottom = (bottom.1, whole * bottom.1 + bottom.0);
        if bottom.1 > 10_000.0 {
            return None;
        }
        if (top.1 / bottom.1 - target).abs() <= 1e-9 * target.max(1.0) {
            return Some((top.1 as i64, bottom.1 as i64));
        }
        rest = 1.0 / (rest - whole);
        if !rest.is_finite() {
            return None;
        }
    }
    None
}

// --- other notations --------------------------------------------------------------------------

/// `1234567 to sci`, `51.4772° to dms`, `5400 s to hms`.
pub fn notation(tokens: &[Token], query: &str) -> Option<Answer> {
    const FORMS: [(&str, &str); 9] = [
        ("scientific|sci", "Scientific"),
        ("scientific notation", "Scientific"),
        ("sci not", "Scientific"),
        ("dms", "Degrees, Minutes, Seconds"),
        ("hms", "Hours, Minutes, Seconds"),
        ("laptime", "Lap Time"),
        ("lap time", "Lap Time"),
        ("multiplier|multiple", "Multiplier"),
        ("number|num", "Result"),
    ];
    const ENDS: [&str; 12] = [
        "notation",
        "not",
        "scientific",
        "sci",
        "dms",
        "hms",
        "laptime",
        "time",
        "multiplier",
        "multiple",
        "number",
        "num",
    ];
    if tokens.len() < 3 || !tokens.last()?.is_any(&ENDS) {
        return None;
    }
    let forms = FORMS.into_iter().chain([("plain number", "Result")]);
    let (amount, badge) = forms.into_iter().find_map(|(form, badge)| {
        let start = tokens.len().checked_sub(form.split(' ').count() + 1).filter(|&at| at > 0)?;
        operands(&tokens[start + 1..], form).filter(|_| tokens[start].converts())?;
        Some((value(&tokens[..start])?, badge))
    })?;
    let unit = amount.unit();
    let of = |kind| unit.filter(|unit| unit.kind == kind).map(|unit| amount.n * unit.factor);
    let shown = match badge {
        "Degrees, Minutes, Seconds" => {
            let degrees = match of(Kind::Angle) {
                Some(radians) => radians / Unit::named("deg")?.factor,
                None => amount.is_plain().then_some(amount.value())?,
            };
            sexagesimal(degrees, ["° ", "′ ", "″"])?
        }
        "Hours, Minutes, Seconds" => sexagesimal(of(Kind::Time)? / 3600.0, ["h ", "m ", "s"])?,
        "Lap Time" => lap(of(Kind::Time).filter(|seconds| (0.0..9.22e18).contains(seconds))?),
        _ if !amount.is_plain() => return None,
        "Scientific" => return Some(text(query, badge, scientific(amount.value()))),
        "Multiplier" => return multiple(query, amount.value()),
        _ => return count(query, badge, amount.value()),
    };
    Some(text(query, badge, shown).ending())
}

/// `1.234567e6`, with ten digits.
fn scientific(value: f64) -> String {
    if value == 0.0 {
        return "0e0".to_owned();
    }
    let exponent = value.abs().log10().floor() as i32;
    let digits = write::fixed(value / 10f64.powf(exponent.into()), 9);
    match digits.trim_end_matches('0').trim_end_matches('.') {
        // 9.9999999999 is written as 10.
        "10" => format!("1e{}", exponent + 1),
        "-10" => format!("-1e{}", exponent + 1),
        digits => format!("{digits}e{exponent}"),
    }
}

/// `01:23:45.6`.
fn lap(seconds: f64) -> String {
    let all = (seconds * 1000.0).round();
    let (whole, thousandths) = ((all / 1000.0) as i64, all % 1000.0);
    let text = format!("{:02}:{:02}:{:02}", whole / 3600, whole / 60 % 60, whole % 60);
    if thousandths > 0.0 {
        return text + "." + format!("{thousandths:03}").trim_end_matches('0');
    }
    text
}

/// A whole, its sixtieths and theirs, the last with two decimals.
fn sexagesimal(value: f64, marks: [&str; 3]) -> Option<String> {
    let all = Some((value.abs() * 360_000.0).round()).filter(|all| all.is_finite())?;
    let whole = (all / 360_000.0).floor();
    let minutes = ((all - whole * 360_000.0) / 6_000.0).floor();
    let seconds = (all - whole * 360_000.0 - minutes * 6_000.0) / 100.0;
    let parts = [whole, minutes, seconds].map(write::grouped);
    let sign = if value < 0.0 { "-" } else { "" };
    Some(format!("{sign}{}{}{}{}{}{}", parts[0], marks[0], parts[1], marks[1], parts[2], marks[2]))
}

fn multiple(query: &str, value: f64) -> Option<Answer> {
    value.is_finite().then(|| Answer::phrase(query, "Multiplier", Value::number(value, "x")).ending())
}

// --- lists ------------------------------------------------------------------------------------

/// `average of 10, 20 and 30`: the first words, the function and the badge.
const LISTS: [(&str, &str, &str); 14] = [
    ("average|avg|mean|midpoint of", "average", "Average"),
    ("midpoint|halfway between", "average", "Average"),
    ("sum|total of", "sum", "Sum"),
    ("min|smaller|lesser of", "min", "Minimum"),
    ("max|larger|greater of", "max", "Maximum"),
    ("median of", "median", "Median"),
    ("count of", "count", "Count"),
    ("stddev of", "stddev", "Standard Deviation"),
    ("gcd|gcf of", "gcd", "Result"),
    ("lcm of", "lcm", "Result"),
    ("standard deviation of", "stddev", "Standard Deviation"),
    ("std dev of", "stddev", "Standard Deviation"),
    ("greatest common divisor|factor of", "gcd", "Result"),
    ("lowest|least common multiple of", "lcm", "Result"),
];

pub fn list(tokens: &[Token], query: &str) -> Option<Answer> {
    if tokens.len() < 3 {
        return None;
    }
    let (rest, function, badge) = LISTS.iter().find_map(|&(lead, function, badge)| {
        let (head, rest) = tokens.split_at_checked(lead.split(' ').count())?;
        operands(head, lead).map(|_| (rest, function, badge))
    })?;
    // As the arguments of the function, so that units are kept.
    let mut call = vec![Token::word(function), Token::Op(Op::Open)];
    let (mut depth, mut items, mut empty) = (0, 1, true);
    for token in rest {
        match token {
            Token::Op(Op::Open) => depth += 1,
            Token::Op(Op::Close) => depth -= 1,
            _ => {}
        }
        if depth != 0 || *token != Token::Comma && !token.is("and") {
            call.push(token.clone());
            empty = false;
        } else if empty {
            return None;
        } else {
            call.push(Token::Comma);
            items += 1;
            empty = true;
        }
    }
    if items < 2 || empty {
        return None;
    }
    call.push(Token::Op(Op::Close));
    Some(Answer::phrase(query, badge, Value::of(&value(&call)?)))
}

// --- the rest ---------------------------------------------------------------------------------

/// `is 97 prime`, `5 choose 3`, `6 is to 600 as 8 is to what`.
pub fn evaluate(tokens: &[Token], query: &str) -> Option<Answer> {
    const WORDS: [&str; 14] = [
        "remainder",
        "prime",
        "clamp",
        "root",
        "to",
        "choose",
        "combination",
        "combinations",
        "permutation",
        "permutations",
        "logarithm",
        "log",
        "what",
        "multiplier",
    ];
    if !mentions(tokens, &WORDS) {
        return None;
    }
    type Phrase = fn(&[Token], &str) -> Option<Answer>;
    const ALL: [Phrase; 8] =
        [remainder, prime, clamp, root, proportion, arrangements, logarithm, multiplier];
    ALL.iter().find_map(|one| one(tokens, query))
}

fn first<'t>(tokens: &'t [Token], patterns: &[&str]) -> Option<Vec<&'t [Token]>> {
    patterns.iter().find_map(|pattern| operands(tokens, pattern))
}

fn remainder(tokens: &[Token], query: &str) -> Option<Answer> {
    let parts = operands(tokens, "remainder of _ / _")?;
    count(query, "Remainder", number(parts[0])? % number(parts[1])?)
}

fn prime(tokens: &[Token], query: &str) -> Option<Answer> {
    const PATTERNS: [&str; 4] = ["is _ a prime number", "is _ a prime", "is _ prime", "is prime _"];
    let n = number(first(tokens, &PATTERNS)?[0])?;
    if !(0.0..=write::EXACT).contains(&n) || n.round() != n {
        return None;
    }
    Some(text(query, "Prime Number", is_prime(n as u64).to_string()).ending())
}

/// By Miller and Rabin, with bases that decide for all numbers of 64 bits.
fn is_prime(n: u64) -> bool {
    const BASES: [u64; 12] = [2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37];
    if n < 2 {
        return false;
    }
    if let Some(&base) = BASES.iter().find(|&&base| n.is_multiple_of(base)) {
        return n == base;
    }
    let times = |a: u64, b: u64| (u128::from(a) * u128::from(b) % u128::from(n)) as u64;
    let twos = (n - 1).trailing_zeros();
    BASES.iter().all(|&base| {
        let (mut power, mut square) = (1, base);
        let mut odd = (n - 1) >> twos;
        while odd > 0 {
            if odd & 1 == 1 {
                power = times(power, square);
            }
            square = times(square, square);
            odd >>= 1;
        }
        power == 1
            || (0..twos).any(|_| {
                let last = power;
                power = times(power, power);
                last == n - 1
            })
    })
}

fn clamp(tokens: &[Token], query: &str) -> Option<Answer> {
    let parts = match tokens {
        [clamp, rest @ ..] if clamp.is("clamp") => {
            first(tokens, &["clamp _ between _ and _", "clamp _ from _ to _"]).or_else(|| {
                let numbers = rest.len() == 3 && rest.iter().all(|token| token.number().is_some());
                numbers.then(|| rest.chunks(1).collect())
            })?
        }
        _ => return None,
    };
    let [n, low, high] = parts[..] else { return None };
    value(&joined(high, Op::Subtract, low)).filter(|span| span.n >= 0.0)?;
    let call = |name, a: &[Token], b: &[Token]| {
        let (open, close) = (Token::Op(Op::Open), Token::Op(Op::Close));
        [&[Token::word(name), open], a, &[Token::Comma], b, &[close]].concat()
    };
    quantity(query, "Clamped", &value(&call("max", low, &call("min", n, high)))?)
}

/// `5 root of 100`; the parser reads `root 5 of 100`.
fn root(tokens: &[Token], query: &str) -> Option<Answer> {
    let parts = operands(tokens, "_ root of _")?;
    let degree = number(parts[0]).filter(|&n| n >= 2.0 && n.round() == n)?;
    count(query, "Root", math::evaluate("root", &[number(parts[1])?, degree])?)
}

/// `6 km is to 600 km as what is to 8 kg`.
fn proportion(tokens: &[Token], query: &str) -> Option<Answer> {
    const THIRD: [&str; 3] = ["_ is to _ as what is to _", "_ to _ as what to _", "_ to _ is what to _"];
    const FOURTH: [&str; 3] =
        ["_ is to _ as _ is to what", "_ to _ as _ to what", "_ to _ is _ to what"];
    let (a, b, by) = match first(tokens, &THIRD) {
        Some(parts) => (parts[0], parts[2], parts[1]),
        None => first(tokens, &FOURTH).map(|parts| (parts[1], parts[2], parts[0]))?,
    };
    quantity(query, "Proportion", &value(&joined(&joined(a, Op::Multiply, b), Op::Divide, by))?)
}

fn arrangements(tokens: &[Token], query: &str) -> Option<Answer> {
    // Whether they are combinations, and whether the smaller number comes first.
    const SHAPES: [(&str, bool, bool); 4] = [
        ("_ combinations|combination of _", true, true),
        ("_ permutations|permutation of _", false, true),
        ("_ choose|combination _", true, false),
        ("_ permutation _", false, false),
    ];
    let (n, k, combined) = SHAPES.iter().find_map(|&(shape, combined, turned)| {
        let parts = operands(tokens, shape)?;
        Some((parts[usize::from(turned)], parts[usize::from(!turned)], combined))
    })?;
    let (n, k) = (number(n)?, number(k)?);
    if n.round() != n || k.round() != k || k < 0.0 || n < k || n > 1e15 {
        return None;
    }
    let steps = if combined { k.min(n - k) } else { k };
    let mut result = 1.0;
    let mut step = 0.0;
    while step < steps {
        result *= n - step;
        if combined {
            result /= step + 1.0;
        }
        if !f64::is_finite(result) {
            return None;
        }
        step += 1.0;
    }
    if combined {
        count(query, "Combinations", result.round())
    } else {
        count(query, "Permutations", result)
    }
}

fn logarithm(tokens: &[Token], query: &str) -> Option<Answer> {
    const VALUE_FIRST: [&str; 4] =
        ["logarithm _ base _", "logarithm of _ to|with base _", "_ is _ ^ what", "_ is _ to what power"];
    const BASE_FIRST: [&str; 4] = [
        "logarithm|log base _ of _",
        "logarithm _ of _",
        "_ to what power|^ is _",
        "_ with what power|^ is _",
    ];
    let log = |value: &[Token], base: &[Token]| math::evaluate("log", &[number(value)?, number(base)?]);
    let value_first = VALUE_FIRST.iter().find_map(|pattern| {
        let parts = operands(tokens, pattern)?;
        log(parts[0], parts[1])
    });
    let result = value_first.or_else(|| {
        BASE_FIRST.iter().find_map(|pattern| {
            let parts = operands(tokens, pattern)?;
            log(parts[1], parts[0])
        })
    })?;
    count(query, "Logarithm", result)
}

/// `30 as multiplier of 20`, `20 to 30 as multiplier`.
fn multiplier(tokens: &[Token], query: &str) -> Option<Answer> {
    type Relation = (&'static str, fn(f64) -> f64);
    const RELATIONS: [Relation; 3] =
        [("of", |ratio| ratio), ("on", |ratio| ratio - 1.0), ("off", |ratio| 1.0 - ratio)];
    if !mentions(tokens, &["multiplier"]) {
        return None;
    }
    let ratio = |a: &[Token], b: &[Token]| number(&joined(a, Op::Divide, b));
    ["as multiplier", "as a multiplier", "is what multiplier"].iter().find_map(|lead| {
        let related = RELATIONS.iter().find_map(|(relation, adjust)| {
            let parts = operands(tokens, &format!("_ {lead} {relation} _"))?;
            Some(adjust(ratio(parts[0], parts[1])?))
        });
        let change = || {
            let parts = operands(tokens, &format!("_ to _ {lead}"))?;
            ratio(parts[1], parts[0])
        };
        multiple(query, related.or_else(change)?)
    })
}
