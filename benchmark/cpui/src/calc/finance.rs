//! Interest, loans and returns, change at a steady rate, and rates over a time.

use super::parser::{Amount, Of, number, value};
use super::token::{Op, Token, joined, mentions, operands};
use super::units::{Kind, Unit};
use super::{Answer, Value, write};

const PERCENT: Token = Token::Op(Op::Percent);

fn ratio(a: &[Token], b: &[Token]) -> Option<f64> {
    number(&joined(a, Op::Divide, b))
}

fn one(unit: &str) -> [Token; 1] {
    [Token::word(unit)]
}

fn percent(query: &str, badge: &'static str, value: f64) -> Option<Answer> {
    value.is_finite().then(|| Answer::phrase(query, badge, Value::number(value, "%")))
}

fn amount(query: &str, badge: &'static str, amount: &Amount) -> Option<Answer> {
    amount.n.is_finite().then(|| Answer::phrase(query, badge, Value::of(amount)))
}

// --- money over years -------------------------------------------------------------------------

/// `$1,000 after 3 years at 7%`.
pub fn evaluate(tokens: &[Token], query: &str) -> Option<Answer> {
    if let Some(answer) = returned(tokens, query) {
        return Some(answer);
    }
    if !mentions(tokens, &["at"]) || !tokens.contains(&PERCENT) {
        return None;
    }
    capital(tokens, query).or_else(|| terms(tokens, query))
}

/// How many times a year.
fn per_year(name: &str) -> Option<f64> {
    Some(match name {
        "annual" | "annualized" | "annually" | "yearly" => 1.0,
        "quarterly" => 4.0,
        "monthly" => 12.0,
        "weekly" => 52.0,
        "daily" => 365.0,
        _ => return None,
    })
}

fn years(tokens: &[Token]) -> Option<f64> {
    let time = value(tokens)?;
    let unit = time.unit().filter(|unit| unit.kind == Kind::Time)?;
    Some(time.n * unit.factor / Unit::named("yr")?.factor)
}

/// Which question the first words ask: `interest on`, `monthly payment on`.
const QUESTIONS: [(&str, &str); 12] = [
    ("interest on", "Interest"),
    ("present value of", "Present Value"),
    ("interest repayment on", "Total Interest"),
    ("monthly payment|payments|repayment|repayments on", "Monthly Payment"),
    ("annual|yearly payment|payments|repayment|repayments on", "Annual Payment"),
    ("total payment|payments|repayment|repayments on", "Total Payment"),
    ("monthly interest on", "Monthly Interest"),
    ("annual|yearly interest on", "Annual Interest"),
    ("total interest on", "Total Interest"),
    ("monthly interest repayment on", "Monthly Interest"),
    ("annual|yearly interest repayment on", "Annual Interest"),
    ("total interest repayment on", "Total Interest"),
];

fn terms(tokens: &[Token], query: &str) -> Option<Answer> {
    let asked = QUESTIONS.iter().find_map(|&(lead, badge)| {
        let words = lead.split(' ').count();
        let (head, rest) = tokens.split_at_checked(words)?;
        operands(head, lead).map(|_| (badge, rest))
    });
    let (badge, mut rest) = asked.unwrap_or(("Future Value", tokens));
    // `compounding monthly`; once a year when it does not say.
    let mut times = 1.0;
    if let [before @ .., how, often] = rest
        && !before.is_empty()
        && how.is_any(&["compounding", "compounded"])
        && let Some(n) =
            often.as_word().filter(|&name| !name.starts_with("annual") || name == "annually")
        && let Some(n) = per_year(n)
    {
        (rest, times) = (before, n);
    }

    let (principal, term, rate) = match operands(rest, "_ for|after|over _ at _ %") {
        Some(parts) => (parts[0], parts[1], parts[2]),
        None => {
            let parts = operands(rest, "_ at _ % for|after|over _")?;
            (parts[0], parts[2], parts[1])
        }
    };
    let mut sum = value(principal).filter(|sum| !sum.percent)?;
    let years = years(term).filter(|&years| years > 0.0 && years <= 1000.0)?;
    let rate = number(rate)? / 100.0;

    let growth = (1.0 + rate / times).powf(times * years);
    let months = years * 12.0;
    let monthly = rate / 12.0;
    let payment =
        if monthly == 0.0 { 1.0 / months } else { monthly / (1.0 - (1.0 + monthly).powf(-months)) };
    let span = match badge.split(' ').next() {
        Some("Monthly") => 1.0,
        Some("Annual") => 12.0,
        _ => months,
    };
    match badge {
        "Future Value" => sum.n *= growth,
        "Interest" => sum.n *= growth - 1.0,
        "Present Value" => sum.n /= growth,
        _ if badge.ends_with("Payment") => sum.n *= payment * span,
        // What the payments are more than the sum, over the same time.
        _ => sum.n *= (payment * months - 1.0) * span / months,
    }
    amount(query, badge, &sum)
}

fn returned(tokens: &[Token], query: &str) -> Option<Answer> {
    if !mentions(tokens, &["invested", "grew"]) {
        return None;
    }
    let mut rest = tokens;
    for ending in ["as a %", "as %"] {
        let before = rest.len().saturating_sub(ending.split(' ').count());
        if before > 0 && operands(&rest[before..], ending).is_some() {
            rest = &rest[..before];
        }
    }
    if let Some(parts) = operands(rest, "_ invested _ returned")
        && let Some(gain) = ratio(parts[1], parts[0])
    {
        return percent(query, "Return", (gain - 1.0) * 100.0);
    }
    let [often, noun, on, rest @ ..] = rest else { return None };
    let times = per_year(often.as_word().filter(|&name| name != "annually")?)?;
    if !noun.is("return") || !on.is("on") {
        return None;
    }
    let parts = operands(rest, "_ invested _ returned after|over _")
        .or_else(|| operands(rest, "_ that grew to _ after|over _"))?;
    let gain = ratio(parts[1], parts[0]).filter(|&gain| gain > 0.0)?;
    let years = years(parts[2]).filter(|&years| years > 0.0)?;
    percent(query, "Return", (gain.powf(1.0 / (years * times)) - 1.0) * 100.0)
}

/// `investment required for $50,000/year at 4%`: what yields that for ever.
fn capital(tokens: &[Token], query: &str) -> Option<Answer> {
    let parts = operands(tokens, "investment required for _ at _ %")?;
    let rate = number(parts[1]).filter(|&rate| rate > 0.0)?;
    let mut sum = value(&joined(parts[0], Op::Multiply, &one("yr"))).filter(|sum| !sum.percent)?;
    sum.n /= rate / 100.0;
    amount(query, "Investment", &sum)
}

// --- a steady rate ----------------------------------------------------------------------------

/// `20 after 5 years at 5% every year`, `time from 20 to 30 at 5% every year`.
pub fn growth(tokens: &[Token], query: &str) -> Option<Answer> {
    if !mentions(tokens, &["every"]) {
        return None;
    }
    compounded(tokens, query).or_else(|| time_to(tokens, query)).or_else(|| rate_over(tokens, query))
}

/// Finds `pattern` with `at 5% every year`, `growth` or `decay` after the percentage; the rate is
/// the part before the last, and has its sign.
fn steady<T>(
    tokens: &[Token],
    pattern: &str,
    then: impl Fn(&[&[Token]], f64) -> Option<T>,
) -> Option<T> {
    ["", " growth", " decay"].iter().find_map(|kind| {
        let parts = operands(tokens, &format!("{pattern} at _ %{kind} every _"))?;
        let rate = number(parts[2])? / 100.0;
        let rate = match *kind {
            "" => rate,
            " growth" => rate.abs(),
            _ => -rate.abs(),
        };
        then(&parts, rate)
    })
}

fn compounded(tokens: &[Token], query: &str) -> Option<Answer> {
    let sum = steady(tokens, "_ after _", |parts, rate| {
        let mut sum = value(parts[0]).filter(|sum| !sum.percent)?;
        let periods = ratio(parts[1], parts[3]).filter(|&periods| periods >= 0.0)?;
        sum.n *= (1.0 + rate).powf(periods);
        Some(sum)
    })?;
    amount(query, "Future Value", &sum)
}

fn time_to(tokens: &[Token], query: &str) -> Option<Answer> {
    let [lead, from, rest @ ..] = tokens else { return None };
    let lead = lead.as_word().filter(|_| from.is("from"))?;
    let unit = Unit::named(lead);
    if lead != "time" && unit.as_ref().is_none_or(|unit| unit.kind != Kind::Time) {
        return None;
    }
    let by_percent = steady(rest, "_ to _", |parts, rate| {
        if rate <= -1.0 || rate == 0.0 {
            return None;
        }
        let growth = ratio(parts[1], parts[0]).filter(|&growth| growth > 0.0)?;
        Some((growth.ln() / (1.0 + rate).ln(), parts[3].to_vec()))
    });
    let (periods, period) = by_percent.or_else(|| {
        let parts = operands(rest, "_ to _ at _ every _")?;
        let steps = ratio(&joined(parts[1], Op::Subtract, parts[0]), parts[2])?;
        Some((steps, parts[3].to_vec()))
    })?;
    if !periods.is_finite() || periods < 0.0 {
        return None;
    }
    let bracketed = [&[Token::Op(Op::Open)], &*period, &[Token::Op(Op::Close)]].concat();
    let mut time = value(&bracketed)?;
    let own = time.unit().filter(|unit| unit.kind == Kind::Time).cloned()?;
    time.n *= periods;
    if let Some(unit) = unit
        && unit.symbol != own.symbol
    {
        time = Amount::new(own.convert(time.n, &unit), Of::Unit(unit));
    }
    amount(query, "Duration", &time)
}

fn rate_over(tokens: &[Token], query: &str) -> Option<Answer> {
    let parts = operands(tokens, "growth|decay every _ from _ to _ over _")?;
    let change = ratio(parts[2], parts[1]).filter(|&change| change > 0.0)?;
    let periods = ratio(parts[3], parts[0]).filter(|&periods| periods > 0.0)?;
    let rate = (change.powf(1.0 / periods) - 1.0) * 100.0;
    percent(query, "Growth Rate", if tokens[0].is("decay") { -rate } else { rate })
}

// --- a rate for a while -----------------------------------------------------------------------

/// `$50/hr for 3 hours`, `download 20 GB at 10 MB/s`, `1 hour at 1.5x`.
pub fn rates(tokens: &[Token], query: &str) -> Option<Answer> {
    if !mentions(tokens, &["for", "at", "is", "as"]) {
        return None;
    }
    transfer(tokens, query)
        .or_else(|| playback(tokens, query))
        .or_else(|| per_unit(tokens, query))
        .or_else(|| accrued(tokens, query))
}

fn is_rate(amount: &Amount) -> bool {
    amount.unit().and_then(|unit| unit.powers).is_some_and(|powers| powers[2] < 0.0)
}

fn is_time(amount: &Amount) -> bool {
    amount.unit().is_some_and(|unit| unit.kind == Kind::Time)
}

fn accrued(tokens: &[Token], query: &str) -> Option<Answer> {
    let parts = operands(tokens, "_ for _")?;
    value(parts[0]).filter(is_rate)?;
    value(parts[1]).filter(is_time)?;
    let total = value(&joined(parts[0], Op::Multiply, parts[1]))?;
    Some(Answer::phrase(query, "Total", Value::of(&total)))
}

fn transfer(tokens: &[Token], query: &str) -> Option<Answer> {
    let parts = operands(
        tokens,
        "download|downloading|upload|uploading|transfer|transferring|send|sending _ at _",
    )?;
    let time = value(&joined(parts[0], Op::Divide, parts[1])).filter(is_time)?;
    let seconds = time.n * time.unit()?.factor;
    let text = (seconds.is_finite() && seconds >= 0.0).then(|| write::span(seconds))?;
    Some(Answer::phrase(query, "Duration", Value::text(text)))
}

fn playback(tokens: &[Token], query: &str) -> Option<Answer> {
    let at = tokens.iter().rposition(|token| token.is("at"))?;
    let mut speed = &tokens[at + 1..];
    if let [rest @ .., last] = speed
        && last.is("speed")
    {
        speed = rest;
    }
    // An `x` at the end is a word or a sign.
    let [n, x] = speed else { return None };
    if !x.is("x") && *x != Token::Op(Op::Multiply) {
        return None;
    }
    let speed = n.number().filter(|&n| n > 0.0)?;
    let lead = &tokens[..at];
    let (lead, saved) = match lead {
        [time, saved, on, rest @ ..] if time.is("time") && saved.is("saved") => {
            (if on.is_any(&["for", "on"]) { rest } else { &lead[2..] }, true)
        }
        _ => (lead, false),
    };
    let mut time = value(lead).filter(is_time)?;
    time.n *= if saved { 1.0 - 1.0 / speed } else { 1.0 / speed };
    amount(query, if saved { "Time Saved" } else { "Duration" }, &time)
}

/// `5 mb/s is how much per hour`.
fn per_unit(tokens: &[Token], query: &str) -> Option<Answer> {
    let patterns = ["_ is what / _", "_ is how much / _", "_ as / _"];
    let parts = patterns.iter().find_map(|pattern| operands(tokens, pattern))?;
    let [Token::Word(name)] = parts[1] else { return None };
    let per = Unit::named(name).filter(|unit| unit.kind == Kind::Time)?;
    value(parts[0]).filter(is_rate)?;
    let Value { shown, copied } = Value::of(&value(&joined(parts[0], Op::Multiply, parts[1]))?);
    let value =
        Value { shown: format!("{shown}/{}", per.symbol), copied: format!("{copied}/{}", per.symbol) };
    Some(Answer::phrase(query, "Rate", value).ending())
}
