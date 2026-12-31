//! How numbers and answers are written, always as in English.

use super::money::Money;
use super::parser::{Amount, Of};
use super::units::{Kind, Unit};
use super::{Answer, Value};
use crate::words;

/// As C's printf does with a number of digits.
fn printed(format: &std::ffi::CStr, digits: i32, value: f64) -> String {
    let mut text = [0u8; 400];
    // SAFETY: the format takes an int and a double, and the buffer is given with its size.
    let n =
        unsafe { libc::snprintf(text.as_mut_ptr().cast(), text.len(), format.as_ptr(), digits, value) };
    let n = usize::try_from(n).unwrap_or_default().min(text.len() - 1);
    String::from_utf8_lossy(&text[..n]).into_owned()
}

pub fn fixed(value: f64, digits: i32) -> String {
    printed(c"%.*f", digits, value)
}

/// Up to here all whole numbers are exact.
pub const EXACT: f64 = 9_007_199_254_740_992.0;

/// Whole numbers in full, others with ten digits.
pub fn plain(value: f64) -> String {
    if value.round() == value && value.abs() <= EXACT {
        return (value as i64).to_string();
    }
    printed(c"%.*g", 10, value)
}

/// The same with commas.
pub fn grouped(value: f64) -> String {
    commas(&plain(value))
}

/// Commas between the thousands of a number in digits.
pub fn commas(text: &str) -> String {
    let digits = text.strip_prefix('-').unwrap_or(text);
    let whole = digits.find('.').unwrap_or(digits.len());
    if text.contains(['e', 'E']) || whole <= 3 {
        return text.to_owned();
    }
    let mut out = text[..text.len() - digits.len()].to_owned();
    for (at, digit) in digits.char_indices() {
        if at > 0 && at < whole && (whole - at).is_multiple_of(3) {
            out.push(',');
        }
        out.push(digit);
    }
    out
}

/// Two decimals, more below a cent.
pub fn money(value: f64) -> String {
    let size = value.abs();
    if size < 1e-9 {
        return "0.00".to_owned();
    }
    if size >= 0.01 {
        return fixed(value, 2);
    }
    let text = fixed(value, 3 - size.log10().floor() as i32);
    text.trim_end_matches('0').to_owned()
}

/// `2 hr 25 min`. Weeks are the longest: a month has no fixed length.
pub fn span(seconds: f64) -> String {
    let mut rest = seconds.abs().round();
    let mut parts = Vec::new();
    for (step, name) in [(604800.0, "wk"), (86400.0, "day"), (3600.0, "hr"), (60.0, "min"), (1.0, "s")] {
        if rest >= step {
            let count = (rest / step).trunc();
            rest -= count * step;
            parts.push(format!("{} {name}", commas(&fixed(count, 0))));
        }
    }
    if parts.is_empty() {
        return format!("{} s", grouped(seconds));
    }
    format!("{}{}", if seconds < 0.0 { "-" } else { "" }, parts.join(" "))
}

/// `5 feet 8.9 inches`.
pub fn feet_and_inches(feet: f64) -> String {
    let whole = feet.abs().trunc();
    let inches = grouped((feet.abs() - whole) * 12.0);
    let mut text = if feet < 0.0 { "-".to_owned() } else { String::new() };
    if whole > 0.0 {
        text += &format!("{} {} ", grouped(whole), if whole == 1.0 { "foot" } else { "feet" });
    }
    text + &format!("{inches} {}", if inches == "1" { "inch" } else { "inches" })
}

/// With one blank between words.
pub fn spaced(query: &str) -> String {
    query.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// A calculation as it is shown.
pub fn expression(query: &str) -> String {
    spaced(query).replace('*', "×").replace('/', "÷")
}

/// Its first letter large.
pub fn capitalized(text: &str) -> String {
    let mut inside = false;
    text.chars().fold(String::with_capacity(text.len()), |mut out, c| {
        match (c.is_alphanumeric(), inside) {
            (true, false) => out.extend(c.to_uppercase()),
            (true, true) => out.extend(c.to_lowercase()),
            _ => out.push(c),
        }
        inside = c.is_alphanumeric() || inside && matches!(c, '\'' | '’');
        out
    })
}

impl Value {
    pub fn text(text: impl Into<String>) -> Value {
        let shown = text.into();
        Value { copied: shown.clone(), shown }
    }

    pub fn number(value: f64, after: &str) -> Value {
        let text = plain(value);
        Value { shown: commas(&text) + after, copied: text + after }
    }

    /// Lengths in pixels are copied as a stylesheet has them.
    pub fn measure(value: f64, unit: &Unit) -> Value {
        let (text, symbol) = (plain(value), &unit.symbol);
        let between = if unit.kind == Kind::Pixels { "" } else { " " };
        Value {
            shown: format!("{} {symbol}", commas(&text)),
            copied: format!("{text}{between}{symbol}"),
        }
    }

    pub fn money(value: f64, of: Money) -> Value {
        let (text, code) = (money(value), of.code());
        Value { shown: format!("{} {code}", commas(&text)), copied: format!("{text} {code}") }
    }

    pub fn of(amount: &Amount) -> Value {
        match &amount.of {
            Of::Plain => Value::number(amount.value(), ""),
            Of::Unit(unit) => Value::measure(amount.n, unit),
            Of::Money(money) => Value::money(amount.n, *money),
        }
    }
}

impl Answer {
    pub fn new(expression: impl Into<String>, source: &str, target: &str, value: Value) -> Answer {
        Answer {
            expression: expression.into(),
            source: source.to_owned(),
            target: target.to_owned(),
            value: Ok(value),
            chains: true,
            timed: false,
        }
    }

    /// To a query that is told as it was typed; `target` is a word of the list.
    pub fn phrase(query: &str, target: &'static str, value: Value) -> Answer {
        Answer::new(spaced(query), words::t("Expression"), words::t(target), value)
    }

    /// Of a calculation.
    pub fn result(expression: impl Into<String>, value: f64) -> Answer {
        let (source, target) = (words::t("Expression"), words::t("Result"));
        Answer::new(expression, source, target, Value::number(value, ""))
    }

    pub fn error(query: &str, why: String) -> Answer {
        Answer { value: Err(why), ..Answer::new(query, "", "", Value::text("")) }
    }

    /// Typed again, what is copied is not this answer.
    pub fn ending(self) -> Answer {
        Answer { chains: false, ..self }
    }
}
