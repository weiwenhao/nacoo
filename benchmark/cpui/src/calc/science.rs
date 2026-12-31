//! What is known: constants of nature, weights of molecules and of what is cooked, pitches, screens.

use super::parser::value;
use super::quantity;
use super::table::{Part, rows};
use super::token::{Op, Token, joined, operands};
use super::units::{Kind, Unit};
use super::{Answer, Value, write};
use crate::words;

// --- constants --------------------------------------------------------------------------------

const CONSTANTS: [(&str, &str); 24] = [
    ("speed of light", "299792458 m/s"),
    ("light speed", "299792458 m/s"),
    ("speed of sound", "343 m/s"),
    ("standard gravity", "9.80665 m/s2"),
    ("gravity", "9.80665 m/s2"),
    ("gravitational constant", "6.6743e-11 m³/(kg·s²)"),
    ("planck constant", "6.62607015e-34 J*s"),
    ("planck's constant", "6.62607015e-34 J*s"),
    ("boltzmann constant", "1.380649e-23 J/K"),
    ("avogadro constant", "6.02214076e23 /mol"),
    ("avogadro number", "6.02214076e23"),
    ("avogadro's number", "6.02214076e23"),
    ("gas constant", "8.314462618 J/(mol·K)"),
    ("elementary charge", "1.602176634e-19 coulomb"),
    ("electron mass", "9.1093837015e-31 kg"),
    ("proton mass", "1.67262192369e-27 kg"),
    ("neutron mass", "1.67492749804e-27 kg"),
    ("earth mass", "5.9722e24 kg"),
    ("mass of earth", "5.9722e24 kg"),
    ("earth radius", "6371 km"),
    ("radius of earth", "6371 km"),
    ("solar mass", "1.98847e30 kg"),
    ("mass of the sun", "1.98847e30 kg"),
    ("absolute zero", "-273.15 °C"),
];

/// One of these is in every phrase, which rules most queries out at once.
fn is_anchor(word: &str) -> bool {
    matches!(
        word,
        "molar"
            | "molecular"
            | "light"
            | "sound"
            | "gravity"
            | "gravitational"
            | "planck"
            | "boltzmann"
            | "avogadro"
            | "gas"
            | "elementary"
            | "electron"
            | "proton"
            | "neutron"
            | "earth"
            | "solar"
            | "sun"
            | "absolute"
    )
}

/// `Some(None)` when it names something but has no answer; nothing else is tried then.
pub fn evaluate(query: &str, solve: impl Fn(&str) -> Option<Answer>) -> Option<Option<Answer>> {
    let lower = query.to_ascii_lowercase();
    let anchors = || lower.split(|c: char| !c.is_ascii_alphabetic()).filter(|word| is_anchor(word));
    anchors().next()?;
    if anchors().any(|word| matches!(word, "molar" | "molecular"))
        && let Some(formula) = weighed(query, &lower)
    {
        return Some(molar_mass(query, formula));
    }
    anchors().find_map(|anchor| {
        CONSTANTS.iter().find_map(|&(phrase, literal)| {
            phrase.split([' ', '\'']).find(|&word| word == anchor)?;
            let start = lower.find(phrase)?;
            let end = start + phrase.len();
            let inside = query[..start].chars().next_back().is_some_and(char::is_alphabetic)
                || query[end..].chars().next().is_some_and(char::is_alphabetic);
            (!inside).then(|| constant(query, start..end, literal, &solve))
        })
    })
}

fn constant(
    query: &str,
    at: std::ops::Range<usize>,
    literal: &str,
    solve: impl Fn(&str) -> Option<Answer>,
) -> Option<Answer> {
    let name = write::capitalized(&query[at.clone()]);
    let rest = [&query[..at.start], &query[at.end..]].concat();
    if rest.trim().is_empty() || rest.trim().eq_ignore_ascii_case("the") {
        let (number, unit) = literal.split_at(literal.find(' ').unwrap_or(literal.len()));
        let value = Value::number(number.parse().ok()?, unit);
        return Some(Answer::new(query, &name, words::t("Value"), value));
    }
    let mut full = query.to_owned();
    full.replace_range(at, literal);
    let solved = solve(&full).filter(|answer| answer.value.is_ok())?;
    Some(Answer { expression: query.to_owned(), source: name, ..solved })
}

// --- molecules --------------------------------------------------------------------------------

/// The formula whose weight is asked for.
fn weighed<'q>(query: &'q str, lower: &str) -> Option<&'q str> {
    const LEADS: [&str; 4] =
        ["molar mass of ", "molar mass ", "molecular weight of ", "molecular mass of "];
    if let Some(lead) = LEADS.iter().find(|&lead| lower.starts_with(lead)) {
        return Some(&query[lead.len()..]);
    }
    lower.strip_suffix(" molar mass").map(|formula| &query[..formula.len()])
}

fn molar_mass(query: &str, formula: &str) -> Option<Answer> {
    let formula = formula.trim();
    if formula.is_empty() || formula.chars().count() > 64 || formula.starts_with("of") {
        return None;
    }
    let grams = (mass(formula)? * 1000.0).round() / 1000.0;
    let value = Value::number(grams, " g/mol");
    Some(Answer::new(query, formula, words::t("Molar Mass"), value).ending())
}

fn weight(symbol: &str) -> Option<f64> {
    rows(Part::Atoms).find_map(|row| row.strip_prefix(symbol)?.strip_prefix('\t'))?.parse().ok()
}

fn mass(formula: &str) -> Option<f64> {
    // In small letters it needs a digit, as `water` would be W, At and Er.
    let cased = formula.contains(char::is_uppercase);
    if !cased && !formula.contains(char::is_numeric) {
        return None;
    }
    let written = if cased { formula.to_owned() } else { with_case(formula)? };
    let parts = written.split(['·', '*', '•', '.']).filter(|part| !part.is_empty());
    let total = parts.map(|part| {
        let atoms = part.trim_start_matches(char::is_numeric);
        let times = part[..part.len() - atoms.len()].parse().unwrap_or(1.0);
        let chars: Vec<char> = atoms.chars().chain(['\0']).collect();
        let mut at = 0;
        let mass = group(&chars, &mut at, 0)?;
        (at + 1 == chars.len()).then_some(mass * times)
    });
    total.sum::<Option<f64>>().filter(|&total| total > 0.0)
}

/// Atoms and brackets with their counts.
fn group(chars: &[char], at: &mut usize, depth: u32) -> Option<f64> {
    if depth >= 8 {
        return None;
    }
    let mut total = 0.0;
    loop {
        let part = match chars[*at] {
            '(' | '[' => {
                *at += 1;
                let inner = group(chars, at, depth + 1)?;
                if !matches!(chars[*at], ')' | ']') {
                    return None;
                }
                inner
            }
            c if c.is_uppercase() => {
                let mut symbol = c.to_string();
                if chars[*at + 1].is_lowercase() {
                    *at += 1;
                    symbol.push(chars[*at]);
                }
                weight(&symbol)?
            }
            _ => return (total > 0.0).then_some(total),
        };
        *at += 1;
        let mut count = 0;
        while let Some(digit) = chars[*at].to_digit(10) {
            if count >= 100_000 {
                return None;
            }
            count = count * 10 + digit;
            *at += 1;
        }
        total += part * f64::from(count.max(1));
    }
}

/// Large letters for a formula in small ones, when it can be read in one way: `h2o`, not `co2`.
fn with_case(formula: &str) -> Option<String> {
    let mut out = String::new();
    let mut rest = formula;
    while !rest.is_empty() {
        let end = rest.find(|c: char| !c.is_alphabetic()).unwrap_or(rest.len());
        out += &symbols(&rest[..end])?;
        rest = &rest[end..];
        let end = rest.find(char::is_alphabetic).unwrap_or(rest.len());
        out += &rest[..end];
        rest = &rest[end..];
    }
    Some(out)
}

fn symbols(letters: &str) -> Option<String> {
    let letters: Vec<char> = letters.chars().collect();
    // From each letter on: how it is read, and in how many ways, up to two.
    let mut read: Vec<(Option<String>, u32)> = vec![(None, 0); letters.len()];
    read.push((Some(String::new()), 1));
    for start in (0..letters.len()).rev() {
        for end in start + 1..=(start + 2).min(letters.len()) {
            let symbol = write::capitalized(&letters[start..end].iter().collect::<String>());
            if let (Some(rest), ways) = read[end].clone()
                && weight(&symbol).is_some()
            {
                read[start] = (Some(symbol + &rest), (read[start].1 + ways).min(2));
            }
        }
    }
    let (text, ways) = read.swap_remove(0);
    text.filter(|_| ways == 1)
}

// --- the kitchen ------------------------------------------------------------------------------

const CUP: f64 = 236.5882365;

/// `1 cup of flour in grams`, `density of honey`.
pub fn cooked(tokens: &[Token], query: &str) -> Option<Answer> {
    let known = |word: &str| rows(Part::Cups).any(|row| row.split([' ', '\t']).any(|part| part == word));
    if !tokens.iter().any(|token| token.as_word().is_some_and(known)) {
        return None;
    }
    density(tokens, query).or_else(|| weight_or_volume(tokens))
}

/// The one that `tokens` end with, the longest there is: its name, where it starts, grams in a cup.
fn ingredient(tokens: &[Token]) -> Option<(String, usize, f64)> {
    (1..=tokens.len().min(3)).rev().find_map(|length| {
        let start = tokens.len() - length;
        let words = tokens[start..].iter().map(Token::as_word).collect::<Option<Vec<_>>>()?;
        let name = words.join(" ");
        let grams = rows(Part::Cups).find_map(|row| row.strip_prefix(&*name)?.strip_prefix('\t'))?;
        Some((name, start, grams.parse().ok()?))
    })
}

fn density(tokens: &[Token], query: &str) -> Option<Answer> {
    let of = operands(tokens, "density of _").or_else(|| operands(tokens, "_ density"))?[0];
    let (name, _, grams) = ingredient(of).filter(|found| found.1 == 0)?;
    let text = Value::text(write::grouped(grams / CUP) + " g/cm³");
    Some(Answer::new(query, &write::capitalized(&name), words::t("Density"), text).ending())
}

fn weight_or_volume(tokens: &[Token]) -> Option<Answer> {
    let [rest @ .., to, target] = tokens else { return None };
    let target = Unit::named(target.as_word().filter(|_| to.converts())?)?;
    let (name, start, grams) = ingredient(rest)?;
    let amount = rest[..start].strip_suffix(&[Token::word("of")]).unwrap_or(&rest[..start]);
    let amount = value(amount)?;
    let from = amount.unit()?;
    let dense = grams / CUP;
    let n = match (from.kind, target.kind) {
        (Kind::Volume, Kind::Weight) => amount.n * from.factor * 1e6 * dense / 1000.0 / target.factor,
        (Kind::Weight, Kind::Volume) => amount.n * from.factor * 1000.0 / dense / 1e6 / target.factor,
        (Kind::Volume, Kind::Volume) | (Kind::Weight, Kind::Weight) => from.convert(amount.n, &target),
        _ => return None,
    };
    let typed = format!("{} {} {name}", write::grouped(amount.n), from.symbol);
    let answer = Answer::new(typed, &write::capitalized(&name), target.name, Value::measure(n, &target));
    n.is_finite().then_some(answer)
}

// --- screens ----------------------------------------------------------------------------------

/// `3000 px to inches at 300 ppi`, `ppi of 27 inch display at 3840x2160`.
pub fn screen(tokens: &[Token], query: &str) -> Option<Answer> {
    let with = tokens.iter().rposition(|token| token.is_any(&["at", "with"])).filter(|&at| at > 0)?;
    let (before, after) = (&tokens[..with], &tokens[with + 1..]);
    printed(before, after, query).or_else(|| dots(before, after, query))
}

/// Pixels are divided by the density, lengths multiplied.
fn printed(before: &[Token], density: &[Token], query: &str) -> Option<Answer> {
    let [source @ .., to, target] = before else { return None };
    target.as_word().filter(|_| !source.is_empty() && to.converts())?;
    value(density)?.unit().filter(|unit| unit.kind == Kind::PixelDensity)?;
    let op = match value(source)?.unit()?.kind {
        Kind::Pixels => Op::Divide,
        Kind::Length => Op::Multiply,
        _ => return None,
    };
    let all = [&*joined(source, op, density), &[to.clone(), target.clone()]].concat();
    quantity::evaluate(&all, query, false)
}

fn dots(before: &[Token], after: &[Token], query: &str) -> Option<Answer> {
    let mut size = operands(before, "ppi|density of _")?[0];
    let [width, by, height] = after else { return None };
    if !by.is("x") && *by != Token::Op(Op::Multiply) {
        return None;
    }
    let (width, height) = (width.number()?, height.number()?);
    if let [rest @ .., last] = size
        && last.is_any(&["display", "screen", "monitor", "device"])
    {
        size = rest;
    }
    let (ppi, inch) = (Unit::named("ppi")?, Unit::named("in")?);
    let size = value(size)?;
    let inches = match size.unit() {
        None if size.is_plain() => size.n,
        Some(unit) if unit.kind == Kind::Length => size.n * unit.factor / inch.factor,
        _ => return None,
    };
    let density = (width * width + height * height).sqrt() / inches;
    let answer = Answer::new(
        write::spaced(query),
        words::t("Expression"),
        ppi.name,
        Value::measure(density, &ppi),
    );
    (inches > 0.0 && density.is_finite()).then_some(answer)
}

// --- pitches ----------------------------------------------------------------------------------

/// With A4 at 440 Hz: `440 hz to pitch`, `c4 to hz`.
pub fn pitch(tokens: &[Token], query: &str) -> Option<Answer> {
    const NAMES: [&str; 12] = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"];
    let [source @ .., to, target] = tokens else { return None };
    if source.is_empty() || !to.converts() {
        return None;
    }
    if target.is_any(&["pitch", "note"]) {
        let tone = value(source)?;
        let unit = tone.unit().filter(|unit| unit.kind == Kind::Frequency)?;
        let key = (69.0 + 12.0 * (tone.n * unit.factor / 440.0).log2()).round();
        let key = (0.0..=127.0).contains(&key).then_some(key as usize)?;
        let text = format!("{}{}", NAMES[key % 12], key as i32 / 12 - 1);
        return Some(Answer::phrase(query, "Pitch", Value::text(text)).ending());
    }
    let [Token::Word(name)] = source else { return None };
    let (key, unit) = (key(name)?, Unit::named(target.as_word()?)?);
    if unit.kind != Kind::Frequency {
        return None;
    }
    let hertz = 440.0 * 2f64.powf((f64::from(key) - 69.0) / 12.0);
    let value = Value::measure(hertz / unit.factor, &unit);
    Some(Answer::new(write::spaced(query), words::t("Expression"), unit.name, value))
}

/// The MIDI number of `a4`, `c-1` or `bb3`.
fn key(name: &str) -> Option<i32> {
    let (letter, rest) = (name.get(..1)?, &name[1..]);
    let step =
        ["c", "", "d", "", "e", "f", "", "g", "", "a", "", "b"].iter().position(|&n| n == letter)?;
    let flat = rest.strip_prefix('b').filter(|rest| !rest.is_empty());
    let octave: i32 = flat.unwrap_or(rest).parse().ok()?;
    let key = (octave + 1) * 12 + step as i32 - i32::from(flat.is_some());
    ((-1..=9).contains(&octave) && (0..=127).contains(&key)).then_some(key)
}
