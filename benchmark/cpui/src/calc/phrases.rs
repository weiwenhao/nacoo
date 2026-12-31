//! Questions in whole sentences: `how many feet in a mile`, `85 + 20% split 3`, and texts in quotes.

use unicode_segmentation::UnicodeSegmentation;

use super::money::Money;
use super::token::{Op, Token, mentions, operands, tokens as read};
use super::units::Unit;
use super::{Answer, Value, percent, quantity, write};
use crate::words;

// --- questions --------------------------------------------------------------------------------

/// What comes after `what is` or `calculate`.
pub fn asked(query: &str) -> Option<&str> {
    const LEADS: [&str; 7] =
        ["what is ", "what's ", "whats ", "how much is ", "calculate ", "compute ", "evaluate "];
    let lead =
        |lead: &&str| query.get(..lead.len()).is_some_and(|start| start.eq_ignore_ascii_case(lead));
    let rest = query[LEADS.iter().find(|&l| query.len() > 8 && lead(l))?.len()..].trim();
    (!rest.is_empty()).then_some(rest)
}

/// The `amount to unit` that a question asks for.
pub fn conversion(tokens: &[Token]) -> Option<Vec<Token>> {
    if tokens.len() < 3 {
        return None;
    }
    match tokens[0].as_word() {
        Some("convert") => {
            let to = |token: &Token| if token.is("into") { Token::word("to") } else { token.clone() };
            let rest: Vec<Token> = tokens[1..].iter().map(to).collect();
            (rest.iter().any(Token::converts) || quantity::is_money_pair(&rest)).then_some(rest)
        }
        Some("how") => {
            if !tokens[1].is_any(&["many", "much"]) {
                return None;
            }
            let rest = tokens[2..].iter().filter(|token| !token.is_any(&["are", "is"]));
            let rest = rest.map(|token| match token {
                Token::Op(Op::Divide) => Token::word("in"),
                token if token.is("per") => Token::word("in"),
                token => token.clone(),
            });
            unit_in(&rest.collect::<Vec<_>>())
        }
        Some(_) => unit_in(tokens).or_else(|| asked_what(tokens)),
        None => asked_what(tokens),
    }
}

/// `5 km is what in miles`.
fn asked_what(tokens: &[Token]) -> Option<Vec<Token>> {
    const PATTERNS: [&str; 3] = ["_ is what in|as _", "_ is how many _", "_ is how much in _"];
    let parts = PATTERNS.iter().find_map(|pattern| operands(tokens, pattern))?;
    Some([parts[0], &[Token::word("to")], parts[1]].concat())
}

/// `feet in a mile`, `cm in 5 inches`.
fn unit_in(tokens: &[Token]) -> Option<Vec<Token>> {
    let [target, to, first, rest @ ..] = tokens else { return None };
    let name = target.as_word()?;
    if !to.is("in") || rest.is_empty() || !Unit::known(name) && Money::named(name).is_none() {
        return None;
    }
    let first = match first {
        Token::Number(_) | Token::Short(_) | Token::Op(Op::Open) => first.clone(),
        first if first.is_any(&["a", "an", "one"]) => Token::Number(1.0),
        _ => return None,
    };
    Some([&[first], rest, &[Token::word("to"), target.clone()]].concat())
}

// --- shares -----------------------------------------------------------------------------------

const HEADS: [&str; 8] = ["people", "persons", "person", "ways", "way", "guests", "friends", "diners"];
const JOINERS: [&str; 5] = ["between", "among", "by", "into", "in"];
const SPLITS: [&str; 3] = ["split", "between", "among"];

/// `85 + 20% split 3`, `split $120 between 4`, `120 / 4 people`.
pub fn share(tokens: &[Token], query: &str) -> Option<Answer> {
    if !mentions(tokens, &SPLITS) && !mentions(tokens, &HEADS) {
        return None;
    }
    let (amount, count) = shared(query)?;
    let tokens = read(&amount).filter(|tokens| !tokens.is_empty())?;
    let badge = words::t("Per Person");
    if let Some(mut share) = percent::amount(&tokens) {
        share.n /= count;
        return Some(Answer::phrase(query, "Per Person", Value::of(&share)));
    }
    // Before rounding and before a `to`: `$1 / 6 split 2` is `$1 / 6 / 2`.
    let end = quantity::conversion_target(&tokens, 0).map_or(tokens.len(), |target| target.0);
    let (open, close) = (Token::Op(Op::Open), Token::Op(Op::Close));
    let by = [close, Token::Op(Op::Divide), Token::Number(count)];
    let divided = [&[open], &tokens[..end], &by, &tokens[end..]].concat();
    let each = quantity::evaluate(&divided, &amount, true)?;
    (each.value.is_ok() && each.chains).then(|| Answer {
        expression: write::spaced(query),
        target: badge.to_owned(),
        ..each
    })
}

/// What is shared, and by how many.
fn shared(query: &str) -> Option<(String, f64)> {
    let words: Vec<&str> = query.split_whitespace().collect();
    if words.len() < 3 || query.chars().count() > 128 {
        return None;
    }
    let lower: Vec<String> = words.iter().map(|word| word.to_lowercase()).collect();
    let lower: Vec<&str> = lower.iter().map(|word| &**word).collect();
    let find = |from: usize, among: &[&str]| {
        lower.iter().skip(from).position(|word| among.contains(word)).map(|at| at + from)
    };
    let (amount, mut heads) = if lower[0] == "split"
        && let Some(joiner) = find(2, &JOINERS)
    {
        (&words[1..joiner], &lower[joiner + 1..])
    } else if let Some(split) = find(1, &SPLITS) {
        let rest = &lower[split + 1..];
        let joined = rest.first().is_some_and(|word| JOINERS.contains(word));
        (&words[..split], &rest[usize::from(joined)..])
    } else {
        // `120 / 4 people` divides already.
        let [before @ .., sign, n, people] = &lower[..] else { return None };
        if n.parse::<i64>().is_err() || !["/", "÷"].contains(sign) || !HEADS.contains(people) {
            return None;
        }
        (&words[..before.len()], &lower[before.len() + 1..])
    };
    if let [rest @ .., last] = heads
        && HEADS.contains(last)
    {
        heads = rest;
    }
    let [count] = heads else { return None };
    let count = count.parse::<i32>().ok().filter(|count| (1..=10_000).contains(count))?;
    (!amount.is_empty()).then(|| (amount.join(" "), f64::from(count)))
}

// --- texts ------------------------------------------------------------------------------------

/// `length of "hello"`, `"hello world" to uppercase`, `first 2 words of "a b c"`.
pub fn quoted<'q>(query: &'q str) -> Option<Answer> {
    const QUOTES: [char; 3] = ['"', '“', '”'];
    let (before, rest) = query.split_at(query.find(QUOTES)?);
    let (text, after) = rest.split_at(rest.rfind(QUOTES).filter(|&close| close > 0)?);
    let inside = |quoted: &'q str| quoted.strip_prefix(QUOTES).unwrap_or_default();
    let (text, before, after) = (inside(text), before.to_lowercase(), inside(after).to_lowercase());
    let mut asked: Vec<&str> = before.split_whitespace().collect();
    let after: Vec<&str> = after.split_whitespace().collect();
    if matches!(asked.last(), Some(&("of" | "in"))) {
        asked.pop();
    }
    match &after[..] {
        [] => {}
        ["to" | "in" | "as", rest @ ..] if asked.is_empty() => asked = rest.to_vec(),
        _ => return None,
    }

    let source = words::t("Text");
    let counted =
        |badge, n: usize| Some(Answer::new(query, source, words::t(badge), Value::number(n as f64, "")));
    let changed = match &*asked.join(" ") {
        "length" | "len" | "count" | "character count" | "characters" | "chars" | "letters"
        | "count characters" => return counted("Characters", text.graphemes(true).count()),
        "word count" | "words" | "count words" => {
            return counted("Words", text.split_whitespace().count());
        }
        "uppercase" | "upper case" | "upper" | "caps" => text.to_uppercase(),
        "lowercase" | "lower case" | "lower" => text.to_lowercase(),
        "capitalize" | "capitalized" | "title case" => write::capitalized(text),
        "reverse" | "reversed" => text.graphemes(true).rev().collect(),
        "trim" | "trimmed" => text.trim().to_owned(),
        _ => {
            let [end @ ("first" | "last"), n, what] = asked[..] else { return None };
            let n = usize::try_from(n.parse::<i64>().ok()?).ok()?;
            let part = |all: Vec<&str>, between: &str| {
                let left = all.len().saturating_sub(n);
                let part = if end == "first" { &all[..all.len() - left] } else { &all[left..] };
                part.join(between)
            };
            match what {
                "characters" | "character" | "chars" | "char" | "letters" => {
                    part(text.graphemes(true).collect(), "")
                }
                "words" | "word" => part(text.split_whitespace().collect(), " "),
                _ => return None,
            }
        }
    };
    (!changed.is_empty())
        .then(|| Answer::new(query, source, words::t("Result"), Value::text(changed)).ending())
}
