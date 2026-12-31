//! Percentages in words: `20% off 500`, `50 as % of 200`, `if 30 is 20% what is 100%`.

use super::parser::{Amount, is_named, number, value};
use super::token::{Op, Token, joined, mentions, operands};
use super::{Answer, Value, write};

const PERCENT: Token = Token::Op(Op::Percent);
const TAXES: [&str; 3] = ["tax", "vat", "gst"];

pub fn evaluate(tokens: &[Token], query: &str) -> Option<Answer> {
    if !tokens.contains(&PERCENT) && !mentions(tokens, &["out", "discount", "ratio"]) {
        return None;
    }
    let tokens = &without_comment(tokens);
    let amount = adjusted(tokens).or_else(|| proportional_amount(tokens)).or_else(|| with_tax(tokens));
    if let Some((amount, badge)) = amount {
        return Some(Answer::phrase(query, badge, Value::of(&amount)));
    }
    if let Some((percent, badge)) = percentage(tokens).or_else(|| proportional_percentage(tokens)) {
        return Some(Answer::phrase(query, badge, Value::number(percent, "%")));
    }
    ratio(tokens, query)
}

/// What a discount, a tip or a markup comes to, for one who shares it out.
pub fn amount(tokens: &[Token]) -> Option<Amount> {
    adjusted(&without_comment(tokens)).map(|(amount, _)| amount)
}

/// Without words that only name the percentage: `20% discount off 100` is `20% off 100`.
fn without_comment(tokens: &[Token]) -> Vec<Token> {
    let mut tokens = tokens.to_vec();
    if let Some(at) = tokens.iter().position(|token| token.is("sales"))
        && tokens.get(at + 1).is_some_and(|next| next.is("tax"))
    {
        tokens.remove(at);
    }
    let Some(at) = tokens.iter().position(|token| *token == PERCENT) else { return tokens };
    let [_, name, relation, ..] = &tokens[at..] else { return tokens };
    // A tip is the tip alone, and tax in a price is inside of it.
    let means = name.is_any(&[
        "tip", "of", "on", "off", "is", "what", "with", "change", "increase", "decrease", "after",
    ]) || name.is_any(&TAXES) && relation.is("in");
    if !means
        && relation.is_any(&["of", "on", "off", "in"])
        && name.as_word().is_some_and(|name| !is_named(name))
    {
        tokens.remove(at + 1);
    }
    tokens
}

fn with_tax(tokens: &[Token]) -> Option<(Amount, &'static str)> {
    let [rest @ .., PERCENT, name] = tokens else { return None };
    if rest.len() < 2 || !name.is_any(&TAXES) {
        return None;
    }
    let total = value(&tokens[..tokens.len() - 1]).filter(|total| !total.percent)?;
    Some((total, "Total"))
}

/// An amount, which keeps its unit, times what the percentage makes of it: the pattern, the badge,
/// which operand is the amount, the factor.
type Adjustment = (&'static str, &'static str, usize, fn(f64) -> f64);

const ADJUSTMENTS: [Adjustment; 16] = [
    ("_ % tip on|of _", "Tip", 1, |p| p / 100.0),
    ("_ % off _", "Discounted", 1, |p| 1.0 - p / 100.0),
    ("_ % off of _", "Discounted", 1, |p| 1.0 - p / 100.0),
    ("take _ % off _", "Discounted", 1, |p| 1.0 - p / 100.0),
    ("_ % of _", "Result", 1, |p| p / 100.0),
    ("_ % from _", "Result", 1, |p| p / 100.0),
    ("_ % on _", "Increased", 1, |p| 1.0 + p / 100.0),
    ("_ is _ % of what", "Total", 0, |p| 100.0 / p),
    ("_ is _ % off what", "Total", 0, |p| 1.0 / (1.0 - p / 100.0)),
    ("_ is _ % on what", "Total", 0, |p| 1.0 / (1.0 + p / 100.0)),
    ("_ % of what is _", "Total", 1, |p| 100.0 / p),
    ("_ % off what is _", "Total", 1, |p| 1.0 / (1.0 - p / 100.0)),
    ("_ % on what is _", "Total", 1, |p| 1.0 / (1.0 + p / 100.0)),
    ("_ % tax|vat|gst in _", "Tax", 1, |p| p / (100.0 + p)),
    ("_ % increase from|on|of _", "Increased", 1, |p| 1.0 + p / 100.0),
    ("_ % decrease from|on|of _", "Decreased", 1, |p| 1.0 - p / 100.0),
];

fn adjusted(tokens: &[Token]) -> Option<(Amount, &'static str)> {
    let found = ADJUSTMENTS.iter().find_map(|&(pattern, badge, at, factor)| {
        let parts = operands(tokens, pattern)?;
        let mut amount = value(parts[at]).filter(|amount| !amount.percent)?;
        amount.n *= factor(number(parts[1 - at])?);
        Some((amount, badge))
    });
    found.filter(|(amount, _)| amount.n.is_finite())
}

/// What is asked about two operands `a` and `b`, or one.
#[derive(Clone, Copy)]
enum Asked {
    /// a of b.
    Share,
    /// How much a is under and over b.
    Under,
    Over,
    /// How much b is over a.
    Change,
    /// a of a and b together.
    With,
    /// By how much adding b made it a.
    After,
    Alone,
}

const PERCENTAGES: [(&str, Asked); 24] = [
    ("_ as % of _", Asked::Share),
    ("_ as a % of _", Asked::Share),
    ("_ is what % of _", Asked::Share),
    ("_ is what % off _", Asked::Under),
    ("_ is what % on _", Asked::Over),
    ("_ to _ is what %", Asked::Change),
    ("_ to _ as %", Asked::Change),
    ("what % is _ of _", Asked::Share),
    ("_ is % of _", Asked::Share),
    ("_ is what % _", Asked::Share),
    ("_ as % _", Asked::Share),
    ("_ is what % with _", Asked::With),
    ("_ as % with _", Asked::With),
    ("_ out of _", Asked::Share),
    ("_ as discount off _", Asked::Under),
    ("_ is what discount off _", Asked::Under),
    ("% change|increase|decrease from _ to _", Asked::Change),
    ("what % change is _ to _", Asked::Change),
    ("_ as % after adding _", Asked::After),
    ("_ as % after _", Asked::After),
    ("_ is what % after adding _", Asked::After),
    ("_ is what % after _", Asked::After),
    ("_ as %", Asked::Alone),
    ("_ is what %", Asked::Alone),
];

/// `a` of `b` as a percentage. The parser divides, so that units go away.
fn share(a: &[Token], b: &[Token]) -> Option<f64> {
    Some(number(&joined(a, Op::Divide, b))? * 100.0)
}

fn percentage(tokens: &[Token]) -> Option<(f64, &'static str)> {
    PERCENTAGES.iter().find_map(|&(pattern, asked)| {
        let parts = operands(tokens, pattern)?;
        let (a, b) = (parts[0], *parts.last()?);
        let value = match asked {
            Asked::Share => share(a, b)?,
            Asked::Under => 100.0 - share(a, b)?,
            Asked::Over => share(a, b)? - 100.0,
            Asked::Change => share(b, a)? - 100.0,
            Asked::With => share(a, &joined(a, Op::Add, b))?,
            Asked::After => share(b, &joined(a, Op::Subtract, b))?,
            Asked::Alone => number(a)? * 100.0,
        };
        let badge = match asked {
            Asked::Share | Asked::With | Asked::Alone => "Percentage",
            _ => "Percent Change",
        };
        value.is_finite().then_some((value, badge))
    })
}

// --- the rule of three ------------------------------------------------------------------------

/// The known amount, its percentage and what is asked, of `if 30 is 20% what is 100%` or
/// `20% is 30, what is 45`.
fn proportion(tokens: &[Token], asked: &str) -> Option<[Vec<Token>; 3]> {
    let rest = tokens.strip_prefix(&[Token::word("if")]).unwrap_or(tokens);
    let words: Vec<Token> = rest.iter().filter(|&token| *token != Token::Comma).cloned().collect();
    let parts = |start: &str| operands(&words, &format!("{start} what is {asked}"));
    let [known, percent, asked] = match parts("_ is _ %") {
        Some(parts) => [parts[0], parts[1], parts[2]],
        None => parts("_ % is _").map(|parts| [parts[1], parts[0], parts[2]])?,
    };
    Some([known, percent, asked].map(<[Token]>::to_vec))
}

fn proportional_amount(tokens: &[Token]) -> Option<(Amount, &'static str)> {
    let [known, percent, asked] = proportion(tokens, "_ %")?;
    let mut amount = value(&known).filter(|amount| !amount.percent)?;
    let percent = number(&percent).filter(|&percent| percent != 0.0)?;
    amount.n *= number(&asked)? / percent;
    amount.n.is_finite().then_some((amount, "Proportion"))
}

fn proportional_percentage(tokens: &[Token]) -> Option<(f64, &'static str)> {
    let [known, percent, asked] = proportion(tokens, "_")?;
    let value = share(&asked, &known)? / 100.0 * number(&percent)?;
    value.is_finite().then_some((value, "Percentage"))
}

/// `ratio of 1920 to 1080` is 16 : 9.
fn ratio(tokens: &[Token], query: &str) -> Option<Answer> {
    let parts = operands(tokens, "ratio of _ to _")?;
    let whole = |tokens| number(tokens).filter(|n| n.round() == *n && n.abs() <= 1e15);
    let (a, b) = (whole(parts[0])?, whole(parts[1])?);
    let (mut divisor, mut rest) = (a.abs(), b.abs());
    while rest > 0.0 {
        (divisor, rest) = (rest, divisor % rest);
    }
    let text = format!("{} : {}", write::grouped(a / divisor), write::grouped(b / divisor));
    (divisor > 0.0).then(|| Answer::phrase(query, "Ratio", Value::text(text)).ending())
}
