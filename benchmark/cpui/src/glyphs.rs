//! The emoji and symbols: their names and keywords, which of them were used or pinned, and the
//! search among them.

use std::borrow::Cow;
use std::cmp::Reverse;
use std::collections::HashMap;
use std::fmt::Write;
use std::fs;
use std::ops::Range;
use std::path::PathBuf;

use crate::fuzzy::{self, Fit};
use crate::mac;
use crate::store::write_file;
use crate::usage::now;

/// The codes of the kinds in the table, in the order of their sections.
const CODES: [&str; 14] =
    ["sp", "an", "fd", "ac", "tp", "ob", "sy", "fl", "xa", "xc", "xm", "xs", "xj", "xk"];
/// The kinds of what is a symbol rather than an emoji: these and all from the arrows on.
const SYMBOLS: usize = 6;
const ARROWS: usize = 8;

/// So many are remembered as used.
const MOST_USED: usize = 300;
/// So many of those used most come first among equals.
const FAVORED: usize = 100;
const MOST_FOUND: usize = 320;

pub struct Glyph {
    shape: &'static str,
    pub name: &'static str,
    /// Its place in the order of the sections.
    pub kind: usize,
    has_tones: bool,
    /// Where its name and its keywords are in the folded copy of the table.
    folded_name: Range<u32>,
    keywords: Range<u32>,
}

impl Glyph {
    pub fn is_symbol(&self) -> bool {
        self.kind == SYMBOLS || self.is_letter()
    }

    /// Whether it is drawn in the color of texts, not in its own.
    pub fn is_letter(&self) -> bool {
        self.kind >= ARROWS
    }

    /// As it is shown and pasted, in the skin tone of the settings: 0 for none, up to 5.
    pub fn shape(&self, tone: i32) -> Cow<'static, str> {
        const TONES: [char; 5] = ['\u{1f3fb}', '\u{1f3fc}', '\u{1f3fd}', '\u{1f3fe}', '\u{1f3ff}'];
        /// Asks for a colored picture, which a tone does by itself.
        const COLORED: char = '\u{fe0f}';
        let tone = usize::try_from(tone - 1).ok().and_then(|at| TONES.get(at));
        match tone.filter(|_| self.has_tones) {
            Some(&tone) => {
                self.shape.chars().filter(|&c| c != COLORED).chain([tone]).collect::<String>().into()
            }
            None => self.shape.into(),
        }
    }
}

/// What is known of one that was used or pinned.
struct Used {
    shape: Box<str>,
    /// Its place in the table, if it is there.
    at: Option<usize>,
    uses: u32,
    /// In seconds.
    last: u64,
    /// Its order among the pinned, 0 for one that is not.
    pin: u32,
}

pub struct Glyphs {
    pub all: Vec<Glyph>,
    folded: String,
    path: PathBuf,
    /// The last used first.
    used: Vec<Used>,
    /// Counts changes to what was used and pinned.
    pub version: u32,
}

impl Glyphs {
    pub fn open(path: PathBuf) -> Glyphs {
        let folded = mac::fold(mac::data(mac::Data::Emoji));
        // The English keywords and, for who reads it, the Chinese ones.
        let chinese = mac::languages().lines().any(|language| language.starts_with("zh"));
        let mut all = Vec::with_capacity(2200);
        let mut start = 0;
        for (line, low) in mac::data(mac::Data::Emoji).lines().zip(folded.lines()) {
            let mut fields = line.split('\t');
            let mut field = || fields.next().unwrap_or_default();
            let (shape, code, tones, name) = (field(), field(), field(), field());
            // The copy has the same fields, though not at the same places.
            let mut ends = low.match_indices('\t').map(|(at, _)| start + at as u32).skip(2);
            let line_end = start + low.len() as u32;
            let mut end = || ends.next().unwrap_or(line_end);
            let (name_start, words_start, words_end) = (end() + 1, end() + 1, end());
            start = line_end + 1;
            let Some(kind) = CODES.iter().position(|&known| known == code) else {
                continue;
            };
            all.push(Glyph {
                shape,
                name,
                kind,
                has_tones: tones == "1",
                folded_name: name_start..words_start - 1,
                keywords: words_start..if chinese { line_end } else { words_end },
            });
        }
        let places: HashMap<&str, usize> =
            all.iter().enumerate().map(|(at, glyph)| (glyph.shape, at)).collect();
        let used = fs::read_to_string(&path)
            .unwrap_or_default()
            .lines()
            .filter_map(|line| {
                let mut fields = line.split('\t');
                let shape = fields.next()?;
                let mut number = || fields.next()?.parse::<u64>().ok();
                Some(Used {
                    shape: shape.into(),
                    at: places.get(shape).copied(),
                    uses: number()? as u32,
                    last: number()?,
                    pin: number()? as u32,
                })
            })
            .collect();
        Glyphs {
            all,
            folded,
            path,
            used,
            version: 1,
        }
    }

    fn write(&mut self) {
        self.used.retain(|used| used.uses > 0 || used.pin > 0);
        let mut text = String::new();
        for Used { shape, uses, last, pin, .. } in &self.used {
            let _ = writeln!(text, "{shape}\t{uses}\t{last}\t{pin}");
        }
        let _ = write_file(&self.path, text.as_bytes());
        self.version += 1;
    }

    /// What is known of the glyph, which has the first place then.
    fn first(&mut self, glyph: usize) -> &mut Used {
        let known = self.used.iter().position(|used| used.at == Some(glyph));
        let used = match known {
            Some(at) => self.used.remove(at),
            None => Used {
                shape: self.all[glyph].shape.into(),
                at: Some(glyph),
                uses: 0,
                last: 0,
                pin: 0,
            },
        };
        self.used.insert(0, used);
        &mut self.used[0]
    }

    pub fn count_use(&mut self, glyph: usize) {
        let used = self.first(glyph);
        used.uses += 1;
        used.last = now() as u64;
        if self.used.iter().filter(|used| used.uses > 0).count() > MOST_USED
            && let Some(oldest) = self.used.iter_mut().rfind(|used| used.uses > 0)
        {
            oldest.uses = 0;
        }
        self.write();
    }

    /// Those that were used, the last one first.
    pub fn recent(&self) -> impl Iterator<Item = usize> {
        self.used.iter().filter(|used| used.uses > 0).filter_map(|used| used.at)
    }

    /// The pinned in their order.
    pub fn pinned(&self) -> Vec<usize> {
        let pinned = self.used.iter().filter(|used| used.pin > 0);
        let mut pinned: Vec<_> = pinned.filter_map(|used| Some((used.pin, used.at?))).collect();
        pinned.sort_unstable();
        pinned.into_iter().map(|(_, at)| at).collect()
    }

    /// Pins the glyph after the others, or lets it go.
    pub fn turn_pin(&mut self, glyph: usize) {
        let last = self.used.iter().map(|used| used.pin).max().unwrap_or(0);
        match self.used.iter_mut().find(|used| used.at == Some(glyph)) {
            Some(used) => used.pin = if used.pin > 0 { 0 } else { last + 1 },
            None => self.used.push(Used {
                shape: self.all[glyph].shape.into(),
                at: Some(glyph),
                uses: 0,
                last: 0,
                pin: last + 1,
            }),
        }
        self.write();
    }

    /// Two that are pinned change their places.
    pub fn swap_pins(&mut self, one: usize, other: usize) {
        let place = |glyph| self.used.iter().position(|used| used.at == Some(glyph));
        if let (Some(one), Some(other)) = (place(one), place(other)) {
            let pin = self.used[one].pin;
            self.used[one].pin = self.used[other].pin;
            self.used[other].pin = pin;
            self.write();
        }
    }

    /// Those that answer `query`, the best first.
    pub fn search(&self, query: &str) -> Vec<usize> {
        let folded = mac::fold(query);
        let mut query = folded.trim();
        // `:smile:` as it is written elsewhere.
        if query.chars().count() > 2
            && let Some(inside) = query.strip_prefix(':').and_then(|rest| rest.strip_suffix(':'))
        {
            query = inside;
        }
        let terms: Vec<&str> = query.split_whitespace().collect();
        let query = terms.join(" ");
        if query.is_empty() {
            return Vec::new();
        }
        let bonus = self.bonus();
        let found = self.all.iter().zip(bonus).enumerate();
        let mut found: Vec<_> = found
            .filter_map(|(at, (glyph, bonus))| {
                Some((Reverse(self.score(&query, &terms, glyph)? + i32::from(bonus)), at))
            })
            .collect();
        found.sort_unstable();
        found.truncate(MOST_FOUND);
        found.into_iter().map(|(_, at)| at).collect()
    }

    /// What each is worth more for being used often.
    fn bonus(&self) -> Vec<u8> {
        let mut most: Vec<&Used> = self.used.iter().filter(|used| used.uses > 0).collect();
        most.sort_by_key(|used| Reverse((used.uses, used.last)));
        let mut bonus = vec![0; self.all.len()];
        for (rank, used) in most.into_iter().take(FAVORED).enumerate() {
            if let Some(at) = used.at {
                bonus[at] = (FAVORED - rank) as u8;
            }
        }
        bonus
    }

    /// A whole word at the name's start is nearly as good as the whole name; words here and there
    /// are less than any phrase.
    fn score(&self, query: &str, terms: &[&str], glyph: &Glyph) -> Option<i32> {
        const LEADING: i32 = 95_000;
        const NAMED: i32 = 60_000;
        const MIXED: i32 = 50_000;
        /// Of two that fit alike, the one with it in its name comes first.
        const KEYWORD: i32 = -500;
        let part = |at: &Range<u32>| &self.folded[at.start as usize..at.end as usize];
        let (name, keywords) = (part(&glyph.folded_name), part(&glyph.keywords));
        let several = terms.len() > 1;
        let mut named = true;
        for term in terms.iter().filter(|_| several) {
            if !fuzzy::begins_word(term, name) {
                if term.contains(',') || !fuzzy::begins_word(term, keywords) {
                    return None;
                }
                named = false;
            }
        }
        let fit = Fit::of(query, name);
        let mut best = match fit {
            Some(Fit::Exact) => return Some(Fit::Exact.score(name)),
            Some(Fit::Begins) if !name[query.len()..].starts_with(char::is_alphanumeric) => {
                Some(LEADING - name.chars().count() as i32)
            }
            fit => fit.map(|fit| fit.score(name)),
        };
        if several {
            let points = if let Some(Fit::Loose(points)) = fit { points } else { 0 };
            best = best.max(Some(points + if named { NAMED } else { MIXED }));
        }
        if fuzzy::in_order(query, keywords) {
            for word in keywords.split([',', '\t']).filter(|word| !word.is_empty()) {
                let Some(fit) = Fit::of(query, word) else {
                    continue;
                };
                best = best.max(Some(fit.score(word).min(LEADING) + KEYWORD));
                if fit == Fit::Exact {
                    break;
                }
            }
        }
        best
    }
}
