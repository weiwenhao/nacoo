//! How well an entry answers a query, and in which order the answers come.

use std::cmp::Ordering;

use crate::items::{Entry, Items, Kind, Text};
use crate::mac;
use crate::store::Store;
use crate::usage::{self, Usage};

// --- a query over a text ----------------------------------------------------------------------

const NO: i32 = -1_000_000_000;
const EXACT: i32 = 1_000_000_000;

/// How a query lies over a text: its score, and how many separators had nothing to land on.
#[derive(Clone, Copy)]
struct Match {
    score: i32,
    skipped: i32,
}

const NO_MATCH: Match = Match {
    score: NO,
    skipped: 0,
};

fn separator(c: u16) -> bool {
    matches!(u8::try_from(c), Ok(b' ' | b'\t' | b'\n' | b'(' | b')' | b'-' | b'.' | b'/' | b'[' | b']'))
}

fn begins(text: &Text, with: &Text) -> bool {
    !with.units.is_empty() && text.units.starts_with(&with.units)
}

/// The rows of the alignment, kept from one text to the next.
#[derive(Default)]
struct Aligner {
    before: Vec<i32>,
    now: Vec<i32>,
}

impl Aligner {
    /// The best alignment of `q` over `t`, where the start of a word is worth more than another
    /// letter and a gap costs a point.
    fn align(&mut self, q: &Text, t: &Text) -> Match {
        let (query, text) = (&*q.units, &*t.units);
        if query.is_empty() || text.is_empty() {
            return NO_MATCH;
        }
        if query == text {
            return Match {
                score: EXACT,
                skipped: 0,
            };
        }
        let letters = query.iter().filter(|&&c| !separator(c)).count();
        if letters > text.len() || letters > 2 && !in_order(query, text) {
            return NO_MATCH;
        }
        if self.before.len() < text.len() {
            self.before.resize(text.len(), NO);
            self.now.resize(text.len(), NO);
        }

        let points = |k: usize| match k {
            0 => 4,
            _ if separator(text[k - 1]) && !separator(text[k]) => 3,
            _ if k < 64 && t.humps >> k & 1 != 0 => 3,
            _ => 2,
        };
        // Where the unit before landed first, and what of `before` it wrote.
        let mut anchor: Option<usize> = None;
        let mut written = 0..0;
        let (mut matched, mut skipped) = (0, 0);
        for &c in query {
            let parts = separator(c);
            let low = anchor.map_or(0, |a| a + 1);
            // Room for the letters still to come.
            let high = (text.len() + matched + 1).saturating_sub(letters).min(text.len());
            let mut first = None;
            let mut gap = NO;
            for k in low..high {
                if let Some(a) = anchor
                    && k >= a + 2
                {
                    gap = gap.max(self.before[k - 2]);
                }
                let d = text[k];
                let points = if d == c {
                    points(k)
                } else if parts && separator(d) {
                    1
                } else {
                    self.now[k] = NO;
                    continue;
                };
                self.now[k] = if anchor.is_none() {
                    points
                } else {
                    let after = |score: i32, cost| if score == NO { NO } else { score + points - cost };
                    after(self.before[k - 1], 0).max(after(gap, 1))
                };
                first = first.or(Some(k));
            }
            if first.is_some() {
                anchor = first;
                matched += 1;
                written = low..high;
                std::mem::swap(&mut self.before, &mut self.now);
            } else if parts {
                skipped += 1;
            } else {
                return NO_MATCH;
            }
        }
        if anchor.is_none() {
            return NO_MATCH;
        }
        Match {
            score: self.before[written].iter().copied().max().unwrap_or(NO),
            skipped,
        }
    }
}

/// Whether the letters of `query` come one after another in `text`: rules most texts out at once.
fn in_order(query: &[u16], text: &[u16]) -> bool {
    let mut rest = text;
    query.iter().all(|&c| {
        if separator(c) {
            if rest.first().is_some_and(|&d| separator(d)) {
                rest = &rest[1..];
            }
            return true;
        }
        let at = rest.iter().position(|&d| d == c);
        rest = at.map_or(&[], |at| &rest[at + 1..]);
        at.is_some()
    })
}

/// How loose an answer may be.
#[derive(Clone, Copy)]
enum Sensitivity {
    Low,
    Medium,
    High,
}

impl Sensitivity {
    fn of(store: &Store) -> Sensitivity {
        match store.num("sensitivity", 1) {
            0 => Sensitivity::Low,
            1 => Sensitivity::Medium,
            _ => Sensitivity::High,
        }
    }

    fn passes(self, m: Match, length: usize) -> bool {
        let n = length as i32 - m.skipped;
        match (m.score, self) {
            (NO, _) => false,
            (EXACT, _) | (_, Sensitivity::Low) => true,
            (score, Sensitivity::Medium) => 2 * score >= 3 * (n - 2) + 8,
            (score, Sensitivity::High) => score > 2 * n,
        }
    }
}

// --- the order --------------------------------------------------------------------------------

/// How the query and a term it was found by before go together. Later ones are better.
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Term {
    No,
    /// It begins the query, which runs on for three letters at most.
    Outrun,
    /// The query begins it.
    Begins,
    Same,
}

#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Alias {
    No,
    Begins,
    Same,
}

/// What the order goes by.
#[derive(Clone, Copy)]
struct Fact {
    entry: u32,
    place: u32,
    alias: Alias,
    aliased: bool,
    title_exact: bool,
    title_begins: bool,
    sub_exact: bool,
    title: i32,
    sub: i32,
    term: Term,
    term_len: usize,
    often: f64,
    priority: u8,
}

/// `true` first.
fn yes(a: bool, b: bool) -> Ordering {
    b.cmp(&a)
}

impl Fact {
    /// Takes in how well one of the entry's names answers.
    fn titled(&mut self, score: i32) {
        self.title = self.title.max(score);
        self.title_exact |= score == EXACT;
    }

    /// Of an entry that is listed without a query.
    fn plain(at: usize, entry: &Entry, usage: &Usage, now: f64) -> Fact {
        Fact {
            entry: at as u32,
            place: entry.place,
            alias: Alias::No,
            aliased: entry.alias.is_some(),
            title_exact: false,
            title_begins: false,
            sub_exact: false,
            title: NO,
            sub: NO,
            term: Term::No,
            term_len: 0,
            often: usage.frecency(&entry.key, now),
            priority: match entry.kind {
                Kind::App => 4,
                Kind::Pane => 1,
                Kind::Action | Kind::Command => 3,
            },
        }
    }

    /// Notes the best of the terms the entry was found by before.
    fn found_by<'a>(&mut self, terms: impl Iterator<Item = &'a str>, query: &str) {
        for term in terms {
            let how = if term == query {
                Term::Same
            } else if term.starts_with(query) {
                Term::Begins
            } else if query.starts_with(term) && query.len() - term.len() <= 3 {
                Term::Outrun
            } else {
                continue;
            };
            let longer = how == Term::Outrun && self.term == how && term.len() > self.term_len;
            if how > self.term || longer {
                (self.term, self.term_len) = (how, term.len());
            }
        }
    }

    fn oftener(&self, b: &Fact) -> Ordering {
        b.often.total_cmp(&self.often)
    }

    fn tie(&self, b: &Fact) -> Ordering {
        self.oftener(b)
            .then_with(|| yes(self.aliased, b.aliased))
            .then_with(|| b.priority.cmp(&self.priority))
            .then_with(|| self.place.cmp(&b.place))
    }

    /// The first rule that tells two answers to a query of `length` apart decides.
    fn order(&self, b: &Fact, length: usize) -> Ordering {
        let a = self;
        if a.alias != b.alias && (a.alias == Alias::Same || b.alias == Alias::Same) {
            return b.alias.cmp(&a.alias);
        }
        if length > 3 && (a.title_exact || b.title_exact) {
            return yes(a.title_exact, b.title_exact)
                .then_with(|| b.term.cmp(&a.term))
                .then_with(|| match a.term {
                    Term::Outrun => b.term_len.cmp(&a.term_len),
                    _ => Ordering::Equal,
                })
                .then_with(|| a.tie(b));
        }
        if a.term == Term::Same || b.term == Term::Same {
            return yes(a.term == Term::Same, b.term == Term::Same).then_with(|| a.tie(b));
        }
        if a.sub_exact || b.sub_exact {
            return yes(a.sub_exact, b.sub_exact)
                .then_with(|| a.oftener(b))
                .then_with(|| b.title.cmp(&a.title))
                .then_with(|| a.tie(b));
        }
        let begun = b.alias.cmp(&a.alias);
        let begun = begun.then_with(|| yes(a.term == Term::Begins, b.term == Term::Begins));
        if begun.is_ne() {
            return begun;
        }
        if a.term == Term::Begins && b.term == Term::Begins {
            let often = a.oftener(b);
            if often.is_ne() {
                return often;
            }
        }
        let long = |f: &Fact| f.term == Term::Outrun && f.term_len >= 3;
        if a.term == Term::Outrun && b.term == Term::Outrun && a.term_len != b.term_len && (long(a) || long(b))
        {
            return b.term_len.cmp(&a.term_len);
        }
        yes(long(a), long(b))
            .then_with(|| b.title.max(b.sub).cmp(&a.title.max(a.sub)))
            .then_with(|| a.oftener(b))
            .then_with(|| b.title.cmp(&a.title))
            .then_with(|| yes(a.title_begins, b.title_begins))
            .then_with(|| b.priority.cmp(&a.priority))
            .then_with(|| a.place.cmp(&b.place))
    }
}

/// A merge sort that takes any `order`: the rules above are not one that `sort_by` accepts, as
/// a before b and b before c do not always put a before c.
fn sort(facts: &mut Vec<Fact>, order: impl Fn(&Fact, &Fact) -> Ordering) {
    let mut from = std::mem::take(facts);
    let mut to = Vec::with_capacity(from.len());
    let mut width = 1;
    while width < from.len() {
        for pair in from.chunks(2 * width) {
            let (mut a, mut b) = pair.split_at(width.min(pair.len()));
            while let ([x, rest_a @ ..], [y, rest_b @ ..]) = (a, b) {
                if order(x, y).is_le() {
                    to.push(*x);
                    a = rest_a;
                } else {
                    to.push(*y);
                    b = rest_b;
                }
            }
            to.extend_from_slice(a);
            to.extend_from_slice(b);
        }
        std::mem::swap(&mut from, &mut to);
        to.clear();
        width *= 2;
    }
    *facts = from;
}

// --- the launcher's rows ----------------------------------------------------------------------

/// How a query names a kind of entries.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Named {
    No,
    Begins,
    Exactly,
}

/// Whether `query` names the kind, in the user's language or in English.
pub fn names_kind(kind: Kind, query: &str) -> Named {
    let query = mac::fold(query);
    if query.is_empty() {
        return Named::No;
    }
    let (one, many) = kind.names();
    let mut named = Named::No;
    for name in [kind.section(), kind.label(), many, one] {
        let name = mac::fold(name);
        if name == query {
            return Named::Exactly;
        }
        let begins = name.starts_with(&query) || first_after_space(&name, &query);
        if begins && query.chars().count() >= 3 {
            named = Named::Begins;
        }
    }
    named
}

/// Whether the first place `query` is at in `name` starts a word.
fn first_after_space(name: &str, query: &str) -> bool {
    name.find(query).is_some_and(|at| name[..at].ends_with(' '))
}

const MOST_RESULTS: usize = 200;
const SUGGESTED: usize = 5;
const NEW_SUGGESTED: usize = 2;
/// An app this many seconds on the disk is new.
const NEW: f64 = 300.0;

/// What the launcher lists: the favorites, then the suggestions, then what matched, then the
/// rest by kind.
#[derive(Default)]
pub struct Answer {
    /// Places in `Items::all`.
    pub found: Vec<u32>,
    pub favorites: usize,
    pub suggested: usize,
    pub matched: usize,
}

struct Asked<'a> {
    items: &'a Items,
    store: &'a Store,
    usage: &'a Usage,
    now: f64,
    answer: Answer,
}

pub fn answer(items: &Items, store: &Store, usage: &Usage, query: &str) -> Answer {
    let mut asked = Asked {
        items,
        store,
        usage,
        now: usage::now(),
        answer: Answer::default(),
    };
    let query = query.trim();
    if query.is_empty() {
        asked.home();
    } else if let Some(&kind) =
        Kind::ALL.iter().find(|&&kind| names_kind(kind, query) == Named::Exactly)
    {
        asked.rest(kind);
    } else {
        asked.search(query);
        for kind in Kind::ALL {
            if names_kind(kind, query) == Named::Begins {
                asked.rest(kind);
            }
        }
    }
    asked.answer
}

/// The entries of a kind that answer `query`, hidden or not, in the order of `items`; for the
/// lists of the settings.
pub fn filter(items: &Items, store: &Store, usage: &Usage, query: &str, kind: Kind) -> Vec<u32> {
    let asked = Asked {
        items,
        store,
        usage,
        now: usage::now(),
        answer: Answer::default(),
    };
    let query = query.trim();
    if query.is_empty() {
        let all = (0..).zip(&items.all);
        return all.filter(|(_, entry)| entry.kind == kind).map(|(at, _)| at).collect();
    }
    let (facts, _) = asked.matching(query, |entry| entry.kind == kind);
    facts.iter().map(|fact| fact.entry).collect()
}

impl Asked<'_> {
    fn listed(&self, at: usize) -> bool {
        self.answer.found.contains(&(at as u32))
    }

    /// Adds the first `most` of the entries that `wanted` picks and that are not listed yet, the
    /// most used first.
    fn add(&mut self, most: usize, wanted: impl Fn(&Entry) -> bool) {
        let mut facts: Vec<Fact> = (self.items.all.iter().enumerate())
            .filter(|&(at, entry)| !entry.hidden && wanted(entry) && !self.listed(at))
            .map(|(at, entry)| Fact::plain(at, entry, self.usage, self.now))
            .collect();
        facts.sort_by(Fact::tie);
        self.answer.found.extend(facts.iter().take(most).map(|fact| fact.entry));
    }

    fn rest(&mut self, kind: Kind) {
        self.add(usize::MAX, |entry| entry.kind == kind);
    }

    fn home(&mut self) {
        let items = self.items;
        let favorites = self.store.list("favorites").filter_map(|key| items.by_key(key));
        let shown = favorites.filter(|&at| !items.all[at].hidden).map(|at| at as u32);
        self.answer.found.extend(shown);
        self.answer.favorites = self.answer.found.len();
        if self.store.on("suggestions", true) {
            self.suggest();
            self.answer.suggested = self.answer.found.len() - self.answer.favorites;
        }
        Kind::ALL.into_iter().for_each(|kind| self.rest(kind));
    }

    /// Apps just installed, then what is used most and has no shortcut, then the commands.
    fn suggest(&mut self) {
        let (usage, now) = (self.usage, self.now);
        let full = self.answer.found.len() + SUGGESTED;
        self.add(NEW_SUGGESTED, |entry| {
            let new = entry.kind == Kind::App && now - entry.put_at < NEW;
            new && !entry.second && usage.frecency(&entry.key, now) <= 1.0
        });
        self.add(full - self.answer.found.len(), |entry| {
            !entry.second && entry.hotkey.is_none() && usage.frecency(&entry.key, now) > 1.0
        });
        for id in ["command:clipboard-history", "command:search-files", "command:search-emoji"] {
            if self.answer.found.len() == full {
                break;
            }
            let Some(at) = self.items.find(id) else {
                continue;
            };
            let entry = &self.items.all[at];
            let reached = entry.alias.is_some() || entry.hotkey.is_some();
            if !entry.hidden && !reached && !self.listed(at) {
                self.answer.found.push(at as u32);
            }
        }
    }

    /// The entries of those `wanted` picks that answer the query, in their order.
    fn matching(&self, query: &str, wanted: impl Fn(&Entry) -> bool) -> (Vec<Fact>, usize) {
        let term = usage::spoken(query);
        let search = Search {
            latin: Text::folded(&term),
            typed: Text::folded(&mac::fold(query)),
            term,
            sensitivity: Sensitivity::of(self.store),
        };
        let mut aligner = Aligner::default();
        let facts = (self.items.all.iter().enumerate())
            .filter(|(_, entry)| wanted(entry))
            .filter_map(|(at, entry)| {
                let fact = Fact::plain(at, entry, self.usage, self.now);
                let mut fact = search.score(entry, fact, &mut aligner)?;
                fact.found_by(self.usage.terms(&entry.key, self.now), &search.term);
                Some(fact)
            })
            .collect();
        (facts, search.latin.units.len())
    }

    fn search(&mut self, query: &str) {
        let (mut facts, length) = self.matching(query, |entry| !entry.hidden);
        sort(&mut facts, |a, b| a.order(b, length));
        self.answer.found.extend(facts.iter().take(MOST_RESULTS).map(|fact| fact.entry));
        self.answer.matched = self.answer.found.len();
    }
}

struct Search {
    /// The query as it reads in latin letters, and as it was typed.
    latin: Text,
    typed: Text,
    term: String,
    sensitivity: Sensitivity,
}

impl Search {
    /// Adds to `fact` how the texts of `entry` answer; `None` when none does.
    fn score(&self, entry: &Entry, mut fact: Fact, aligner: &mut Aligner) -> Option<Fact> {
        let mut answers = false;
        let mut look = |query: &Text, text: &Text| {
            let m = aligner.align(query, text);
            answers |= self.sensitivity.passes(m, query.units.len());
            m.score
        };
        if let Some((_, alias)) = &entry.alias {
            fact.alias = if alias.units == self.typed.units {
                Alias::Same
            } else if begins(alias, &self.typed) {
                Alias::Begins
            } else {
                fact.titled(look(&self.typed, alias));
                Alias::No
            };
        }
        fact.titled(look(&self.latin, &entry.title));
        fact.title_begins = begins(&entry.title, &self.latin);
        for name in &entry.also {
            fact.titled(look(&self.typed, name));
            fact.title_begins |= begins(name, &self.typed);
        }
        for words in &entry.words {
            look(&self.latin, words);
        }
        if let Some(sub) = &entry.sub {
            fact.sub = look(&self.latin, sub);
            fact.sub_exact = fact.sub == EXACT;
        }
        (answers || fact.alias != Alias::No).then_some(fact)
    }
}
