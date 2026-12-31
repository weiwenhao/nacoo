//! How a region writes numbers. The engine itself reads and writes them as in English.

use super::math;

/// Characters that take no part in calculations, or not in the middle of a number.
const GROUPS: [char; 7] = ['.', ',', '\'', '\u{2019}', '\u{a0}', '\u{202f}', '\u{2009}'];

#[derive(Clone, Debug, PartialEq)]
pub struct Format {
    decimal: char,
    group: Option<char>,
    /// Digits in the last group and in the ones before it: 3 and 2 write `1,00,000`.
    first: usize,
    other: usize,
}

impl Default for Format {
    fn default() -> Format {
        Format::ENGLISH
    }
}

impl Format {
    pub const ENGLISH: Format = Format { decimal: '.', group: Some(','), first: 3, other: 3 };

    /// An empty `group` for none; `other` is 0 when it is the same. The English one when a decimal
    /// sign can be in no calculation.
    pub fn new(decimal: &str, group: &str, first: usize, other: usize) -> Format {
        let decimal = match decimal {
            "." => '.',
            "," => ',',
            _ => return Format::ENGLISH,
        };
        let mut chars = group.chars();
        let group =
            chars.next().filter(|c| chars.next().is_none() && *c != decimal && GROUPS.contains(c));
        // Only English signs are read back in groups of any size.
        let english = decimal == '.' && group == Some(',');
        let of = |size, usual| if english && (1..=3).contains(&size) { size } else { usual };
        let first = of(first, 3);
        Format { decimal, group, first, other: of(other, first) }
    }
}

/// Where the number ends that starts at `at`; `None` when none does. A sign at the very end belongs to
/// it, so `2,` is one too.
fn end(chars: &[char], at: usize, decimal: char, group: Option<char>) -> Option<usize> {
    let digit = |at: usize| chars.get(at).is_some_and(char::is_ascii_digit);
    let leads = chars[at] == decimal && digit(at + 1) && (at == 0 || !digit(at - 1));
    if !digit(at) && !leads {
        return None;
    }
    let mut end = at;
    loop {
        if digit(end) {
            end += 1;
            continue;
        }
        let Some(&c) = chars.get(end).filter(|&&c| c == decimal || Some(c) == group) else { break };
        if !digit(end + 1) {
            if c == decimal && end + 1 == chars.len() {
                end += 1;
            }
            break;
        }
        end += 1;
    }
    Some(end)
}

/// The word before `at`, of what `belongs` to one.
fn word_before(chars: &[char], at: usize, belongs: fn(char) -> bool) -> String {
    let blank = chars[..at].iter().rev().take_while(|c| c.is_whitespace()).count();
    let end = at - blank;
    let length = chars[..end].iter().rev().take_while(|&&c| belongs(c)).count();
    chars[end - length..end].iter().collect::<String>().to_lowercase()
}

/// A part of a time (`00:18:00.123`), or the day and month in `until 29.10`.
fn is_no_number(chars: &[char], start: usize, end: usize) -> bool {
    if start > 0 && chars[start - 1] == ':' || chars.get(end) == Some(&':') {
        return true;
    }
    let mut parts: Vec<_> = chars[start..end].split(|&c| c == '.').map(<[char]>::len).collect();
    if parts.len() == 3 && parts[2] == 0 {
        parts.pop();
    }
    parts.len() == 2
        && parts.iter().all(|length| (1..=2).contains(length))
        && matches!(&*word_before(chars, start, char::is_alphabetic), "until" | "till" | "til" | "since")
}

/// The digits of a number in whole groups.
fn ungrouped(whole: &[char], group: Option<char>) -> Option<Vec<char>> {
    let groups: Vec<&[char]> = whole.split(|&c| Some(c) == group).collect();
    let right = (1..=3).contains(&groups[0].len()) && groups[1..].iter().all(|group| group.len() == 3);
    (groups.len() == 1 || right).then(|| groups.concat())
}

/// A query as in English; `None` when a number in it can be read in two ways.
pub fn canonical(query: &str, format: &Format) -> Option<String> {
    let Format { decimal, group, .. } = *format;
    if decimal == '.' && group == Some(',') {
        return Some(query.to_owned());
    }
    let chars: Vec<char> = query.chars().collect();
    let mut out = String::with_capacity(query.len());
    let mut at = 0;
    while at < chars.len() {
        let Some(end) = end(&chars, at, decimal, group) else {
            match chars[at] {
                // Between arguments, where the comma is taken.
                ';' if decimal == ',' => out.push_str(", "),
                c => out.push(c),
            }
            at += 1;
            continue;
        };
        let run = &chars[at..end];
        if is_no_number(&chars, at, end) {
            out.extend(run);
        } else {
            out.extend(canonical_number(run, decimal, group)?);
        }
        at = end;
    }
    Some(out)
}

fn canonical_number(run: &[char], decimal: char, group: Option<char>) -> Option<Vec<char>> {
    let grouped = |part: &[char]| part.iter().any(|&c| Some(c) == group);
    let parts: Vec<&[char]> = run.split(|&c| c == decimal).collect();
    match parts[..] {
        [whole] => ungrouped(whole, group).or_else(|| {
            // `25.8.2027` where dots are for groups.
            let dots = whole.iter().filter(|&&c| c == '.').count();
            (group == Some('.') && dots > 1).then(|| whole.to_vec())
        }),
        [whole, fraction] if !grouped(fraction) => {
            Some([&ungrouped(whole, group)?, &['.'][..], fraction].concat())
        }
        // `19.2.27`.
        [_, _, _, ..] if decimal == '.' && !grouped(run) => Some(run.to_vec()),
        _ => None,
    }
}

/// An answer's numbers in the format; the other text stays as it is.
pub fn localized(text: &str, format: &Format) -> String {
    rewritten(text, format, false)
}

/// The same for a calculation, where commas are between arguments too.
pub fn localized_expression(text: &str, format: &Format) -> String {
    rewritten(text, format, true)
}

fn rewritten(text: &str, format: &Format, expression: bool) -> String {
    if *format == Format::ENGLISH {
        return text.to_owned();
    }
    let chars: Vec<char> = text.chars().collect();
    let mut out = String::with_capacity(text.len() + 4);
    // Brackets that are open, and how many were when a function's was: in it no comma is in a number.
    let mut depth = 0;
    let mut call = None;
    let mut at = 0;
    while at < chars.len() {
        let group = call.is_none().then_some(',');
        let Some(end) = end(&chars, at, '.', group) else {
            match chars[at] {
                '(' => {
                    let name = word_before(&chars, at, |c| c.is_alphabetic() || c.is_ascii_digit());
                    if call.is_none()
                        && math::known(name.trim_start_matches(|c: char| c.is_ascii_digit()))
                    {
                        call = Some(depth);
                    }
                    depth += 1;
                }
                ')' => {
                    depth -= 1;
                    call = call.filter(|&call| call != depth);
                }
                _ => {}
            }
            out.push(if chars[at] == ',' && expression && format.decimal == ',' {
                ';'
            } else {
                chars[at]
            });
            at += 1;
            continue;
        };
        let run = &chars[at..end];
        let number = if is_no_number(&chars, at, end) { None } else { format.number(run) };
        match number {
            Some(number) => out.extend(number),
            None => out.extend(run),
        }
        at = end;
    }
    out
}

impl Format {
    /// `None` for what is no English number, such as `25.8.27`.
    fn number(&self, run: &[char]) -> Option<Vec<char>> {
        let mut parts = run.split(|&c| c == '.');
        let (whole, fraction) = (parts.next()?, parts.next());
        if parts.next().is_some() || fraction.is_some_and(|fraction| fraction.contains(&',')) {
            return None;
        }
        let digits = ungrouped(whole, Some(','))?;
        let group = self.group.filter(|_| whole.contains(&','));
        let mut out = Vec::with_capacity(run.len());
        for (at, digit) in digits.iter().enumerate() {
            let left = digits.len() - at;
            let between = left == self.first
                || left > self.first && (left - self.first).is_multiple_of(self.other);
            out.extend(group.filter(|_| at > 0 && between));
            out.push(*digit);
        }
        if let Some(fraction) = fraction {
            out.push(self.decimal);
            out.extend(fraction);
        }
        Some(out)
    }
}
