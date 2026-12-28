//! The interface's words in the user's language.

use std::collections::HashMap;
use std::sync::OnceLock;
use std::sync::atomic::{AtomicBool, Ordering};

use crate::mac;
use crate::store::unescaped;

struct Word {
    en: &'static str,
    zh: &'static str,
}

static WORDS: OnceLock<HashMap<&'static str, Word>> = OnceLock::new();
static CHINESE: AtomicBool = AtomicBool::new(false);

/// A field of the list. The few that are written with a backslash stay for good.
fn plain(field: &'static str) -> &'static str {
    if field.contains('\\') { unescaped(field).leak() } else { field }
}

fn all() -> &'static HashMap<&'static str, Word> {
    WORDS.get_or_init(|| {
        let mut words = HashMap::new();
        for line in mac::data(mac::Data::Words).lines() {
            let mut fields = line.split('\t').map(plain);
            if let (Some(key), Some(zh)) = (fields.next(), fields.next()) {
                let en = fields.next().unwrap_or(key);
                words.insert(key, Word { en, zh });
            }
        }
        words
    })
}

/// Takes the language the settings ask for, or the first of the user's.
pub fn set_language(setting: &str) {
    let chinese = match setting {
        "en" => false,
        "zh-Hans" => true,
        _ => mac::languages().starts_with("zh"),
    };
    CHINESE.store(chinese, Ordering::Relaxed);
}

pub fn chinese() -> bool {
    CHINESE.load(Ordering::Relaxed)
}

/// So much further apart lines of text of 13 points are when their font has Chinese letters. A
/// line that is cut stands lower by as much, as its ellipsis comes from there.
pub fn sinks() -> f32 {
    if chinese() { 0.5 } else { 0.0 }
}

fn word(key: &str) -> Option<&'static str> {
    let word = all().get(key)?;
    Some(if chinese() { word.zh } else { word.en })
}

/// The word for `key`, which is the one Tinycast's sources have.
pub fn t(key: &'static str) -> &'static str {
    word(key).unwrap_or(key)
}

/// `text` with `parts` where it has `%@`, `%lld`, or `%2$@` for the second.
pub fn fill(text: &str, parts: &[&str]) -> String {
    let mut out = String::with_capacity(text.len() + 16);
    let mut rest = text;
    let mut next = 0;
    while let Some(at) = rest.find('%') {
        out.push_str(&rest[..at]);
        rest = &rest[at + 1..];
        if let Some(after) = rest.strip_prefix('%') {
            out.push('%');
            rest = after;
            continue;
        }
        let bytes = rest.as_bytes();
        let which = if bytes.len() > 1 && bytes[1] == b'$' {
            let which = usize::from(bytes[0].wrapping_sub(b'1'));
            rest = &rest[2..];
            which
        } else {
            next += 1;
            next - 1
        };
        let end = rest.find(['@', 'd']).map_or(rest.len(), |end| end + 1);
        rest = &rest[end..];
        out.push_str(parts.get(which).unwrap_or(&""));
    }
    out.push_str(rest);
    out
}

/// The word for `key` with `parts` in it.
pub fn tf(key: &str, parts: &[&str]) -> String {
    fill(word(key).unwrap_or(key), parts)
}

/// With commas between the thousands.
pub fn grouped(n: usize) -> String {
    let digits = n.to_string();
    let mut out = String::new();
    for (i, digit) in digits.chars().enumerate() {
        if i > 0 && (digits.len() - i).is_multiple_of(3) {
            out.push(',');
        }
        out.push(digit);
    }
    out
}
