//! The calculator: what a query of the launcher comes to, when it is a calculation.
//!
//! Queries and answers are written as in English here. `Format` is for what the user writes and
//! sees.

mod calendar;
mod dates;
mod facts;
mod finance;
mod format;
mod holidays;
mod math;
mod money;
mod parser;
mod percent;
mod phrases;
mod quantity;
mod science;
mod spoken;
mod table;
mod token;
mod units;
mod write;
mod zones;

use std::borrow::Cow;

use unicode_segmentation::UnicodeSegmentation;

use crate::words;
use calendar::Calendar;
pub use format::{Format, canonical, localized, localized_expression};
use token::{Op, Token, tokens};

/// Where and when something is asked.
#[derive(Clone, Copy)]
pub struct Place<'a> {
    /// In seconds since 1970.
    pub now: f64,
    pub zone: &'a str,
    /// For names of days and for times; empty: the user's.
    pub locale: &'a str,
    /// The first day of the week, 1 for Sunday, and how many days the first week of a year has.
    pub first_day: i32,
    pub min_days: i32,
    pub format: &'a Format,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Answer {
    /// What was understood.
    pub expression: String,
    /// What is told under both sides, or nothing.
    pub source: String,
    pub target: String,
    /// Or why there is none.
    pub value: Result<Value, String>,
    /// Whether one can go on calculating with it.
    pub chains: bool,
    /// Whether it depends on the time.
    pub timed: bool,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Value {
    pub shown: String,
    pub copied: String,
}

/// Queries that are longer are no calculations.
const LONGEST: usize = 256;

/// Written as in English, whatever the format of the query.
pub fn answer(query: &str, at: &Place) -> Option<Answer> {
    let query = query.trim();
    let query = query.strip_suffix('?').map_or(query, str::trim);
    if query.is_empty() || query.len() > LONGEST && query.graphemes(true).count() > LONGEST {
        return None;
    }
    if query.bytes().any(|byte| matches!(byte, b'"' | 0xe2))
        && let Some(answer) = phrases::quoted(query)
    {
        return Some(answer);
    }
    let query = &*canonical(query, at.format)?;
    solve(query, at).or_else(|| if query.contains('(') { brackets(query, at) } else { None })
}

/// Of a query that is a part of another, or made of one.
fn again(query: &str, at: &Place) -> Option<Answer> {
    answer(query, &Place { format: &Format::ENGLISH, ..*at })
}

fn solve(query: &str, at: &Place) -> Option<Answer> {
    let timed = |answer| Answer { timed: true, chains: false, ..answer };
    let cal = Calendar::new(at);
    if query.bytes().all(|byte| byte.is_ascii_alphabetic()) {
        return dates::named(query, &cal).map(timed);
    }
    if let Some(answer) = phrases::asked(query).and_then(|asked| again(asked, at)) {
        return Some(answer);
    }
    if let Some(answer) = facts::evaluate(query, &cal).or_else(|| dates::evaluate(query, &cal)) {
        return Some(timed(sighted(answer, query)));
    }
    // Before it is read as a calculation, which `5pm ldn in sf` is not.
    if query.bytes().any(|byte| byte.is_ascii_alphabetic() || byte >= 128 || byte == b':')
        && let Some(answer) = zones::evaluate(query, &cal)
    {
        return Some(timed(answer));
    }
    if let Some(answer) = science::evaluate(query, |query| again(query, at)) {
        return answer;
    }

    let typed = tokens(&pace_in_minutes(query)).filter(|tokens| !tokens.is_empty())?;
    let tokens = &*phrases::conversion(&typed).unwrap_or(typed);
    let answer = phrases::share(tokens, query).or_else(|| partial(tokens, query, at));
    if answer.is_some() {
        return answer;
    }
    match tokens {
        // A number alone is a search, unless it was written in some way.
        [Token::Literal(value, base)] => {
            let digits = value.to_string();
            let value = Value { shown: write::commas(&digits), copied: digits };
            return Some(Answer::new(query, &base_name(*base), words::t("Decimal"), value));
        }
        [Token::Short(value)] => return Some(Answer::result(query, *value)),
        [_] => return None,
        _ => {}
    }
    let answer = in_base(tokens, query).or_else(|| spoken::notation(tokens, query));
    if answer.is_some() {
        return answer;
    }
    // Arithmetic before single conversions, for `pounds` to be the weight in both.
    let quantity = quantity::evaluate(tokens, query, false);
    if quantity.as_ref().is_some_and(|answer| answer.value.is_ok() || !quantity::is_money_pair(tokens)) {
        return quantity;
    }
    quantity::unit_conversion(tokens, query)
        .or_else(|| quantity::money_conversion(tokens, query))
        .or_else(|| quantity::bare_unit(tokens))
        .or_else(|| percent::evaluate(tokens, query))
        .or_else(|| spoken::rounding(tokens, query))
        .or_else(|| finance::evaluate(tokens, query))
        .or_else(|| finance::growth(tokens, query))
        .or_else(|| spoken::evaluate(tokens, query))
        .or_else(|| spoken::list(tokens, query))
        .or_else(|| finance::rates(tokens, query))
        .or_else(|| science::cooked(tokens, query))
        .or_else(|| science::screen(tokens, query))
        .or_else(|| science::pitch(tokens, query))
}

/// Months that begin when the moon is seen can do so a day off; what is copied does not say it.
fn sighted(mut answer: Answer, query: &str) -> Answer {
    let query = query.to_lowercase();
    if query.split(|c: char| !c.is_alphabetic()).any(holidays::is_sighted)
        && let Ok(value) = &mut answer.value
    {
        value.shown = format!("{} {}", value.shown, words::t("(±1 day)"));
    }
    answer
}

/// `5:30 min/km` with the minutes as one number.
fn pace_in_minutes(query: &str) -> Cow<'_, str> {
    let digit = |c: char| c.is_ascii_digit();
    let paces = query.match_indices(':').filter(|_| query.contains('/'));
    let pace = paces.filter_map(|(colon, _)| {
        let before = query[..colon].trim_end_matches(digit);
        let (seconds, after) = query[colon + 1..].split_at_checked(2)?;
        let after_unit = after.trim_start().strip_prefix("min")?;
        let minutes = &query[before.len()..colon];
        let is_pace = (1..=2).contains(&minutes.len())
            && !before.ends_with(':')
            && seconds.chars().all(digit)
            && seconds < "60"
            && after_unit.trim_start().starts_with('/');
        let minutes = minutes.parse::<f64>().ok()? + seconds.parse::<f64>().ok()? / 60.0;
        is_pace.then(|| format!("{before}{}{after}", write::plain(minutes)))
    });
    pace.take(1).next().map_or(query.into(), Cow::from)
}

// --- brackets ---------------------------------------------------------------------------------

/// With the phrases in brackets replaced by what they come to: `(20% of 50) + 3`.
fn brackets(query: &str, at: &Place) -> Option<Answer> {
    let mut text = query.to_owned();
    let (mut timed, mut changed) = (false, false);
    let mut from = 0;
    while let Some(close) = text[from..].find(')').map(|close| from + close) {
        from = close + 1;
        let Some(open) = text[..close].rfind('(') else { continue };
        let inner = &text[open + 1..close];
        let Some(answer) = is_phrase(inner).then(|| again(inner, at)).flatten() else { continue };
        match &answer.value {
            Ok(value) if answer.chains || is_span(&value.copied) => {
                let value = value.copied.replace(',', "");
                let value = match value.strip_prefix('-') {
                    Some(size) => format!("(-({size}))"),
                    None => format!("({value})"),
                };
                text.replace_range(open..=close, &value);
                from = open + value.len();
                (timed, changed) = (timed | answer.timed, true);
            }
            _ => {}
        }
    }
    let answer = in_brackets(&text).or_else(|| if changed { solve(&text, at) } else { None })?;
    Some(Answer {
        expression: write::expression(query),
        timed: answer.timed | timed,
        ..answer
    })
}

/// `(2m)`, which stays that, where `2m` is told in feet.
fn in_brackets(text: &str) -> Option<Answer> {
    if !text.starts_with('(') || !text.ends_with(')') || !text.contains(|c: char| c.is_ascii_digit()) {
        return None;
    }
    quantity::evaluate(&tokens(text)?, text, true).filter(|answer| answer.value.is_ok())
}

/// Neither one quantity (`2m`) nor something that is not finished (`2 +`).
fn is_phrase(inner: &str) -> bool {
    tokens(inner).is_none_or(|tokens| tokens.len() > 2 && !matches!(tokens.last(), Some(Token::Op(_))))
}

fn is_span(copied: &str) -> bool {
    let unit = copied.rsplit(' ').next();
    unit.is_some_and(|unit| matches!(unit, "day" | "days" | "wk" | "hr" | "min" | "s"))
}

// --- while one still types --------------------------------------------------------------------

/// `2 + 3 *` is answered as `2 + 3`.
fn partial(tokens: &[Token], query: &str, at: &Place) -> Option<Answer> {
    let (Token::Op(op), tokens) = tokens.split_last()? else { return None };
    let sign = match op {
        Op::Multiply => "×",
        Op::Divide => "÷",
        Op::Add | Op::Subtract | Op::Power => op.text(),
        _ => return None,
    };
    let result = |n| Answer::result(write::expression(query), n);
    if let [one] = tokens
        && let Some(n) = one.number()
    {
        return Some(result(n));
    }
    if tokens.is_empty() {
        return None;
    }
    let text = tokens.iter().map(retyped).collect::<Vec<_>>().join(" ");
    if let Some(answer) = quantity::evaluate(tokens, &text, true) {
        return Some(Answer { expression: format!("{} {sign}", answer.expression), ..answer });
    }
    match again(&text, at) {
        Some(answer) => Some(Answer { expression: write::expression(query), ..answer }),
        None => parser::number(tokens).map(result),
    }
}

fn retyped(token: &Token) -> String {
    match token {
        &(Token::Number(n) | Token::Short(n)) => {
            // Whole numbers have no exponent as long as 64 bits hold them.
            let whole = n.fract() == 0.0 && n.abs() < 9.2e18;
            if whole || (1e-4..18_014_398_509_481_984.0).contains(&n.abs()) {
                return format!("{n}");
            }
            let text = format!("{n:e}");
            let (digits, exponent) = text.split_once('e').unwrap_or((&text, "0"));
            let (sign, exponent) = exponent.strip_prefix('-').map_or(('+', exponent), |e| ('-', e));
            format!("{digits}e{sign}{exponent:0>2}")
        }
        Token::Literal(value, base) => {
            let prefix = base_named(*base).map_or("", |(_, prefix)| prefix);
            prefix.to_owned() + &digits(*value, *base).to_ascii_lowercase()
        }
        Token::Word(word) => word.to_string(),
        Token::Op(op) => op.text().to_owned(),
        Token::Arrow => "->".to_owned(),
        Token::Comma => ",".to_owned(),
    }
}

// --- bases ------------------------------------------------------------------------------------

/// What a base is called and what its numbers begin with.
fn base_named(base: u32) -> Option<(&'static str, &'static str)> {
    Some(match base {
        2 => ("Binary", "0b"),
        8 => ("Octal", "0o"),
        10 => ("Decimal", ""),
        16 => ("Hexadecimal", "0x"),
        _ => return None,
    })
}

fn base_name(base: u32) -> Cow<'static, str> {
    match base_named(base) {
        Some((name, _)) => words::t(name).into(),
        None => words::tf("Base %lld", &[&base.to_string()]).into(),
    }
}

fn digits(mut value: u64, base: u32) -> String {
    let mut digits = Vec::new();
    loop {
        digits.extend(char::from_digit((value % u64::from(base)) as u32, base));
        value /= u64::from(base);
        if value == 0 {
            return digits.iter().rev().map(char::to_ascii_uppercase).collect();
        }
    }
}

/// `255 to hex`, `2*128 to base 3`.
fn in_base(tokens: &[Token], query: &str) -> Option<Answer> {
    let (tokens, base) = match tokens {
        [value @ .., to, Token::Word(name)] if to.converts() => {
            let base = match &**name {
                "bin" | "binary" => 2,
                "oct" | "octal" => 8,
                "dec" | "decimal" => 10,
                "hex" | "hexadecimal" => 16,
                _ => return None,
            };
            (value, base)
        }
        [value @ .., to, word, base] if to.converts() && word.is("base") => {
            let base = base.number().filter(|n| n.fract() == 0.0 && (2.0..=36.0).contains(n))?;
            (value, base as u32)
        }
        _ => return None,
    };
    let typed = || query.split_whitespace().next().unwrap_or(query).to_owned();
    let (value, source, text) = match tokens {
        [] => return None,
        [Token::Literal(value, base)] => (*value, *base, typed()),
        tokens => {
            let n = parser::number(tokens)?;
            if n < 0.0 || n.fract() != 0.0 || n > write::EXACT {
                return None;
            }
            let alone = tokens.len() == 1 && tokens[0].number().is_some();
            (n as u64, 10, if alone { typed() } else { write::grouped(n) })
        }
    };
    let digits = digits(value, base);
    let shown = match base_named(base) {
        _ if base == 10 => write::commas(&digits),
        Some((_, prefix)) => prefix.to_owned() + &digits,
        None => digits.clone(),
    };
    let value = Value { copied: shown.replace(',', ""), shown };
    Some(Answer::new(text, &base_name(source), &base_name(base), value))
}

#[cfg(test)]
mod tests {
    use std::fmt::Write as _;
    use std::fs;
    use std::time::Instant;

    use super::*;

    fn told(answer: Option<Answer>, format: &Format) -> String {
        let Some(answer) = answer else { return "-".to_owned() };
        let (sign, shown, copied) = match &answer.value {
            Ok(value) => ('=', &*value.shown, &*value.copied),
            Err(why) => ('!', &**why, ""),
        };
        let Answer { expression, source, target, .. } = &answer;
        let mut text = format!("{sign}\t{expression}\t{source}\t{target}\t{shown}\t{copied}\t");
        let flags = [(answer.chains, 'c'), (answer.timed, 't')];
        text.extend(flags.into_iter().filter(|(is, _)| *is).map(|(_, letter)| letter));
        if *format != Format::ENGLISH {
            let own = |text: &str| if sign == '!' { text.to_owned() } else { localized(text, format) };
            let expression = localized_expression(expression, format);
            write!(text, "\t{expression}\t{}\t{}", own(shown), own(copied)).expect("it is a string");
        }
        text
    }

    /// Tinycast's own answers, which tools/calculator.swift writes.
    #[test]
    fn answers_are_tinycasts() {
        let usual = concat!(env!("CARGO_MANIFEST_DIR"), "/../../tests/calculator/answers.tsv");
        let file = std::env::var("NACOO_ANSWERS").unwrap_or_else(|_| usual.to_owned());
        let Ok(text) = fs::read_to_string(&file) else { return };
        let mut fields: Vec<&str> = Vec::new();
        let mut format = Format::default();
        let (mut asked, mut wrong, mut report) = (0, 0, String::new());
        let mut took = 0.0;
        for line in text.lines() {
            if let Some(line) = line.strip_prefix('@') {
                fields = line.split('\t').collect();
                let size = |at: usize| fields[at].parse().expect("it is a number");
                format = Format::new(fields[3], fields[4], size(5), size(6));
                continue;
            }
            let (query, want) = line.split_once('\t').expect("a query has an answer");
            let number = |at: usize| fields[at].parse().expect("it is a number");
            let at = Place {
                now: number(0),
                zone: fields[1],
                locale: fields[2],
                first_day: number(7) as i32,
                min_days: number(8) as i32,
                format: &format,
            };
            let start = Instant::now();
            let answer = answer(query, &at);
            took += start.elapsed().as_secs_f64();
            asked += 1;
            let got = told(answer, &format);
            if got != want {
                wrong += 1;
                if wrong <= 40 {
                    write!(report, "\n{query}\n  want {want}\n  got  {got}").expect("it is a string");
                }
            }
        }
        eprintln!(
            "{file}: {asked} queries, {wrong} differ, {:.1} µs each",
            took * 1e6 / f64::from(asked)
        );
        assert_eq!(wrong, 0, "{report}");
    }
}
