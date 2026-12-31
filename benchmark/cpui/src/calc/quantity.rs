//! Amounts of units and money: what they come to, and what they are in other units.

use super::math;
use super::money::Money;
use super::parser::{Amount, Of, Parser, number};
use super::token::{Op, Token};
use super::units::{self, Kind, Unit};
use super::{Answer, Value, write};
use crate::words;

// --- where a conversion is --------------------------------------------------------------------

/// The `to` that converts `tokens` from `from` on, and to what; one in brackets does not.
pub fn conversion_target(tokens: &[Token], from: usize) -> Option<(usize, String)> {
    let mut depth = 0;
    for (at, token) in tokens.iter().enumerate().skip(from) {
        match token {
            Token::Op(Op::Open) => depth += 1,
            Token::Op(Op::Close) => depth -= 1,
            _ => {}
        }
        let target = &tokens[at + 1..];
        if depth != 0 || target.is_empty() || !token.converts() {
            continue;
        }
        let name = target_name(target);
        if matches!(target, [Token::Word(_)])
            || matches!(target.len(), 2 | 3) && units::pair(&name).is_some()
            || units::whole(target).is_some()
        {
            return Some((at, name));
        }
    }
    None
}

/// What is converted to when a unit starts at `at`, and where that ends.
pub fn conversion_prefix(tokens: &[Token], at: usize) -> Option<(String, usize)> {
    let (_, end) = units::expression(tokens, at)?;
    Some((target_name(&tokens[at..end]), end))
}

fn target_name(tokens: &[Token]) -> String {
    let parts = tokens.iter().map(|token| match token {
        Token::Word(name) => name.to_string(),
        Token::Op(op) => op.text().to_owned(),
        Token::Number(n) => write::plain(*n),
        _ => String::new(),
    });
    parts.collect::<Vec<_>>().join(" ")
}

// --- typed arithmetic -------------------------------------------------------------------------

/// A calculation with units or money, or one with numbers alone. With `keep`, `50 cm` is an answer
/// to itself and is not told in inches.
pub fn evaluate(tokens: &[Token], query: &str, keep: bool) -> Option<Answer> {
    if let [Token::Literal(..)] = tokens {
        return None;
    }
    let target = conversion_target(tokens, 0);
    let (tokens, target) = match &target {
        Some((at, name)) => (&tokens[..*at], Some(&**name)),
        None => (tokens, None),
    };
    // `10 km to mi` has its own answer, which names both units.
    let simple = match tokens {
        [Token::Word(_)] => true,
        [a, b] => {
            a.number().is_some() && b.as_word().is_some()
                || a.as_word().is_some() && b.number().is_some()
        }
        _ => false,
    };
    if simple
        && let Some(target) = target
        && (Unit::known(target) || Money::named(target).is_some())
    {
        return None;
    }
    let mut parser = Parser::new(tokens);
    let answer = answered(&mut parser, tokens, query, target, keep);
    parser.issue.map(|issue| Answer::error(query, issue)).or(answer)
}

fn answered(
    parser: &mut Parser,
    tokens: &[Token],
    query: &str,
    target: Option<&str>,
    keep: bool,
) -> Option<Answer> {
    let value = parser.parse()?;
    let word = words::t("Expression");
    if value.truth {
        let text = if value.n == 0.0 { "false" } else { "true" };
        let answer = Answer::new(echo(tokens), word, words::t("Boolean"), Value::text(text));
        return target.is_none().then(|| answer.ending());
    }
    if parser.units == 0 {
        let counts = parser.operations > 0 || !keep && tokens.len() > 1;
        return (target.is_none() && counts)
            .then(|| Answer::result(write::expression(query), value.value()));
    }

    if let Some(target) = target {
        let source = match value.unit() {
            Some(unit) if parser.operations == 0 => unit.name,
            _ => word,
        };
        if matches!(target, "timespan" | "duration") {
            let unit = value.unit().filter(|unit| unit.kind == Kind::Time)?;
            let seconds = value.n * unit.factor;
            let text = seconds.is_finite().then(|| Value::text(write::span(seconds)))?;
            return Some(Answer::new(echo(tokens), source, words::t("Timespan"), text));
        }
        if let Some(pair) = units::pair(target) {
            let unit = value.unit().filter(|unit| unit.kind == pair.0.kind)?;
            let text = Value::text(units::mixed(value.n, unit, &pair)?);
            let both = if unit.kind == Kind::Time {
                words::t("Timespan").to_owned()
            } else {
                words::tf("%@ and %@", &[pair.0.name, pair.1.name])
            };
            return Some(Answer::new(echo(tokens), source, &both, text));
        }
        return told(&parser.converted(&value, target)?, echo(tokens), word);
    }

    match &value.of {
        Of::Plain => (parser.operations > 0).then(|| Answer::result(echo(tokens), value.value())),
        Of::Unit(unit) => {
            // `5 usd per gallon` is no calculation either.
            if !keep && parser.operations == 0 && (parser.units == 1 || unit.money.is_some()) {
                return None;
            }
            told(&value, echo(tokens), word)
        }
        Of::Money(money) => {
            if parser.operations > 0 {
                return told(&value, echo(tokens), word);
            }
            // An amount alone is something to search for.
            let typed = format!("{} {}", write::grouped(value.n), money.code());
            if keep { told(&value, typed, word) } else { None }
        }
    }
}

/// An amount, badged by its unit.
fn told(value: &Amount, expression: String, source: &str) -> Option<Answer> {
    let target = match &value.of {
        Of::Plain => return None,
        Of::Unit(unit) => unit.name,
        Of::Money(money) => money.name(),
    };
    Some(Answer::new(expression, source, target, Value::of(value)))
}

/// The tokens as they are shown: symbols, and money after its amount.
fn echo(tokens: &[Token]) -> String {
    let mut out = String::new();
    // Whether the next one touches the one before.
    let mut touches = true;
    let mut skip = false;
    for (at, token) in tokens.iter().enumerate() {
        if std::mem::take(&mut skip) {
            continue;
        }
        let next = tokens.get(at + 1);
        let mut piece = match token {
            Token::Number(n) | Token::Short(n) => write::plain(*n),
            Token::Literal(n, _) => n.to_string(),
            Token::Word(name) => match (Unit::named(name), Money::named(name)) {
                (Some(unit), _) => unit.symbol.into_owned(),
                (None, Some(money)) => match next.and_then(Token::number) {
                    Some(n) => {
                        skip = true;
                        format!("{} {}", write::plain(n), money.code())
                    }
                    None => money.code().to_owned(),
                },
                (None, None) => name.to_string(),
            },
            Token::Op(Op::Multiply) => "×".to_owned(),
            Token::Op(Op::Divide) => "÷".to_owned(),
            Token::Op(op) => op.text().to_owned(),
            Token::Arrow => "→".to_owned(),
            Token::Comma => ",".to_owned(),
        };
        let closes = matches!(token, Token::Comma | Token::Op(Op::Close | Op::Percent | Op::Factorial));
        if !touches && !closes {
            piece.insert(0, ' ');
        }
        out += &piece;
        touches = match token {
            Token::Op(Op::Open) => true,
            Token::Op(Op::Add | Op::Subtract) => is_sign(at.checked_sub(1).map(|at| &tokens[at])),
            Token::Word(name) => next == Some(&Token::Op(Op::Open)) && math::known(name),
            _ => false,
        };
    }
    out
}

/// Whether a plus or minus after `before` belongs to the number that follows.
fn is_sign(before: Option<&Token>) -> bool {
    match before {
        None => true,
        Some(Token::Op(op)) => !matches!(op, Op::Close | Op::Percent | Op::Factorial),
        Some(Token::Word(name)) => {
            !Unit::known(name) && Money::named(name).is_none() && math::constant(name).is_none()
        }
        _ => false,
    }
}

// --- conversions of one amount ----------------------------------------------------------------

/// The number before a unit; one when there is none.
fn count(tokens: &[Token]) -> Option<f64> {
    if tokens.is_empty() { Some(1.0) } else { number(tokens) }
}

fn converted(n: f64, from: &Unit, to: &Unit, value: f64) -> Option<Answer> {
    let typed = format!("{} {}", write::grouped(n), from.symbol);
    value.is_finite().then(|| Answer::new(typed, from.name, to.name, Value::measure(value, to)))
}

fn mismatch(query: &str, from: &str, to: &str) -> Option<Answer> {
    Some(Answer::error(query, words::tf("Cannot convert %@ to %@.", &[from, to])))
}

/// `10 km to mi`. By where it stands, the last `in` is the word and not inches.
pub fn unit_conversion(tokens: &[Token], query: &str) -> Option<Answer> {
    if let [a, b] = tokens {
        // `day s`; of one kind only, as two words are more often a search.
        let (a, b) = (Unit::named(a.as_word()?)?, Unit::named(b.as_word()?)?);
        return if a.kind == b.kind { converted(1.0, &a, &b, a.convert(1.0, &b)) } else { None };
    }
    let [n @ .., from, to, target] = tokens else { return None };
    if !to.converts() {
        return None;
    }
    let (target, from) = (Unit::named(target.as_word()?)?, Unit::named(from.as_word()?)?);
    let n = count(n)?;
    let value = if from.kind != target.kind && from.is_reciprocal(&target, false) {
        from.reciprocal(n, &target)?
    } else if let Some(value) = from.arc(n, &target) {
        value
    } else if from.kind == target.kind {
        from.convert(n, &target)
    } else {
        return mismatch(query, from.kind.name(), target.kind.name());
    };
    converted(n, &from, &target, value)
}

/// An amount of money and other money, or money and a unit.
enum Pair {
    Money(f64, Money, Money),
    Mismatch(&'static str, &'static str),
}

/// `100 usd to nzd`, `$100 to nzd`, `100 usd nzd`.
fn money_pair(tokens: &[Token]) -> Option<Pair> {
    let mut tokens = tokens.to_vec();
    if let [a, b, ..] = &tokens[..]
        && b.number().is_some()
        && a.as_word().is_some_and(|name| Money::named(name).is_some())
    {
        tokens.swap(0, 1);
    }
    let (n, from, to) = match &tokens[..] {
        [n @ .., from, to, target] if to.converts() => (n, from, target),
        // Codes are words as well, so without a `to` there has to be an amount.
        [n @ .., from, target] if !n.is_empty() => {
            let (from, to) = (Money::named(from.as_word()?)?, Money::named(target.as_word()?)?);
            return Some(Pair::Money(count(n)?, from, to));
        }
        _ => return None,
    };
    let (from, to) = (from.as_word()?, to.as_word()?);
    match (Money::named(from), Money::named(to)) {
        (Some(from), Some(to)) => Some(Pair::Money(count(n)?, from, to)),
        (Some(_), None) => Some(Pair::Mismatch(words::t("Currency"), Unit::named(to)?.kind.name())),
        (None, Some(_)) => Some(Pair::Mismatch(Unit::named(from)?.kind.name(), words::t("Currency"))),
        (None, None) => None,
    }
}

pub fn is_money_pair(tokens: &[Token]) -> bool {
    matches!(money_pair(tokens), Some(Pair::Money(..)))
}

pub fn money_conversion(tokens: &[Token], query: &str) -> Option<Answer> {
    match money_pair(tokens)? {
        Pair::Mismatch(from, to) => mismatch(query, from, to),
        Pair::Money(n, from, to) => {
            let value = Value::money(from.convert(n, to)?, to);
            let typed = format!("{} {}", write::grouped(n), from.code());
            Some(Answer::new(typed, from.name(), to.name(), value))
        }
    }
}

/// `10 km`: in the unit that is most asked for. `5 k` is not kelvin.
pub fn bare_unit(tokens: &[Token]) -> Option<Answer> {
    let (last, n) = tokens.split_last()?;
    let from = Unit::named(last.as_word().filter(|&name| name != "k" && !n.is_empty())?)?;
    let to = units::counterpart(&from)?;
    let n = number(n)?;
    let value = from.convert(n, &to);
    let mut answer = converted(n, &from, &to, value)?;
    if from.symbol == "m" {
        answer.value = Ok(Value::text(write::feet_and_inches(value)));
    }
    Some(answer)
}
