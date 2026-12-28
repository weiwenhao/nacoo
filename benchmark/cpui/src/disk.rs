//! The index of the files on the disk, which `mac::walk` writes, and the search in it. How it is
//! laid out is told in `native/mac.h`.

use std::cmp::Reverse;
use std::collections::BinaryHeap;
use std::fs;
use std::path::Path;

use crate::link::decoded;
use crate::mac::{self, Mapped};

/// A file or a folder that was found.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Hit {
    pub path: Box<str>,
    pub folder: bool,
}

/// What the list of favorites knows a file by: its path after this, a folder's with a `/`.
const FAVORITE: &str = "file:";

impl Hit {
    pub fn key(&self) -> String {
        format!("{FAVORITE}{}{}", self.path, if self.folder { "/" } else { "" })
    }

    pub fn of_key(key: &str) -> Option<Hit> {
        let path = key.strip_prefix(FAVORITE)?;
        let folder = path.strip_suffix('/');
        Some(Hit {
            path: folder.unwrap_or(path).into(),
            folder: folder.is_some(),
        })
    }
}

// --- the file ---------------------------------------------------------------------------------

/// The file stays mapped, so its pages belong to the system and are read as they are needed.
pub struct Index {
    file: Mapped,
}

/// The parts of the file.
struct Parts<'a> {
    /// Where each name begins in `text` and in `folded`.
    name_at: &'a [u32],
    fold_at: &'a [u32],
    masks: &'a [u64],
    /// Of each entry: which name it has, its folder, when it changed, and what it is.
    names: &'a [u32],
    parents: &'a [u32],
    changed: &'a [u32],
    flags: &'a [u8],
    text: &'a [u8],
    folded: &'a [u8],
}

const HEAD: usize = 32;
const FOLDER: u8 = 1;
/// Set for a file that is the user's own.
const OWN: u8 = 4;

/// Takes `count` numbers off the front of `bytes`.
fn numbers<'a, T>(bytes: &mut &'a [u8], count: usize) -> Option<&'a [T]> {
    let (part, rest) = bytes.split_at_checked(count.checked_mul(size_of::<T>())?)?;
    *bytes = rest;
    // SAFETY: only used for unsigned numbers, for which any bytes do.
    let (before, numbers, after) = unsafe { part.align_to::<T>() };
    (before.is_empty() && after.is_empty()).then_some(numbers)
}

impl<'a> Parts<'a> {
    fn of(file: &'a [u8]) -> Option<Parts<'a>> {
        let mut rest = file.get(HEAD..)?;
        let head: &[u32] = numbers(&mut &file[..HEAD], HEAD / 4)?;
        let [magic, names, entries, text, folded] = head[..5] else {
            return None;
        };
        if magic != u32::from_le_bytes(*b"NKI1") {
            return None;
        }
        let (names, entries) = (names as usize, entries as usize);
        let rest = &mut rest;
        Some(Parts {
            name_at: numbers(rest, names + 1)?,
            fold_at: numbers(rest, names + 1)?,
            masks: numbers(rest, names)?,
            names: numbers(rest, entries)?,
            parents: numbers(rest, entries)?,
            changed: numbers(rest, entries)?,
            flags: numbers(rest, entries.next_multiple_of(4))?.get(..entries)?,
            text: numbers(rest, text as usize)?,
            folded: numbers(rest, folded as usize)?,
        })
    }

    /// The name that this entry has.
    fn name(&self, entry: usize) -> &'a str {
        let id = self.names[entry] as usize;
        str::from_utf8(part(self.text, self.name_at, id)).unwrap_or_default()
    }

    fn is_folder(&self, entry: usize) -> bool {
        self.flags[entry] & FOLDER != 0
    }

    /// How likely it is that the entry is meant.
    fn likely(&self, entry: usize) -> i32 {
        const WORTH: i32 = 1500;
        i32::from(self.flags[entry] >> 1 & 3) * WORTH
    }

    fn is_root(&self, entry: usize) -> bool {
        self.parents[entry] as usize == entry
    }

    fn hit(&self, entry: usize) -> Hit {
        let mut names = Vec::new();
        let mut at = entry;
        while !self.is_root(at) {
            names.push(self.name(at));
            at = self.parents[at] as usize;
        }
        let mut path = self.name(at).to_owned();
        for name in names.into_iter().rev() {
            if !path.ends_with('/') {
                path.push('/');
            }
            path.push_str(name);
        }
        Hit {
            path: path.into(),
            folder: self.is_folder(entry),
        }
    }

    /// Whether the entry is one of those a filter leaves: 1 folders, then documents, images,
    /// audio, video and archives.
    fn passes(&self, entry: usize, filter: usize) -> bool {
        match filter {
            0 => true,
            1 => self.is_folder(entry),
            _ => usize::from(self.flags[entry] >> 3) == filter - 1,
        }
    }
}

fn part<'a>(bytes: &'a [u8], starts: &[u32], at: usize) -> &'a [u8] {
    &bytes[starts[at] as usize..starts[at + 1] as usize]
}

// --- a name -----------------------------------------------------------------------------------

/// The places of characters from beyond ASCII in a mask.
const BEYOND: u32 = 48;

/// The characters of a folded text, a bit each, as the index has them for its names.
fn mask(text: &str) -> u64 {
    text.bytes().fold(0, |mask, byte| {
        let bit = match byte {
            b'a'..=b'z' => byte - b'a',
            b'0'..=b'9' => 26 + byte - b'0',
            0x80.. => BEYOND as u8 + byte % 16,
            _ => 36 + byte % 12,
        };
        mask | 1 << bit
    })
}

/// Where `term` first is in `text` from `from` on.
fn find(text: &[u8], term: &str, from: usize) -> Option<usize> {
    let term = term.as_bytes();
    let last = text.len().checked_sub(term.len())?;
    let first = *term.first()?;
    (from..=last).find(|&at| text[at] == first && text[at..].starts_with(term))
}

fn is_letter(byte: u8) -> bool {
    byte.is_ascii_alphanumeric() || !byte.is_ascii()
}

struct Name<'a> {
    folded: &'a [u8],
    /// As it is written, if its letters are at the same places.
    raw: Option<&'a [u8]>,
}

impl<'a> Name<'a> {
    fn of(parts: &Parts<'a>, id: usize) -> Name<'a> {
        let folded = part(parts.folded, parts.fold_at, id);
        let raw = part(parts.text, parts.name_at, id);
        let same = parts.masks[id] >> BEYOND == 0 && raw.len() == folded.len();
        Name {
            folded,
            raw: same.then_some(raw),
        }
    }

    /// Whether a word begins there: after what is no letter, or with a capital.
    fn begins_word(&self, at: usize) -> bool {
        at == 0
            || !is_letter(self.folded[at - 1])
            || self.raw.is_some_and(|raw| {
                raw[at - 1].is_ascii_lowercase() && raw[at].is_ascii_uppercase()
            })
    }

    /// The points for where the first term of a query is.
    fn lead(&self, term: &str, at: usize) -> i32 {
        let begins = match at {
            0 => 2000,
            _ if self.begins_word(at) => 1000,
            _ => 0,
        };
        // `report` is to find report.pdf before reporting.pdf.
        let ends = self.folded.get(at + term.len()).is_none_or(|&byte| !is_letter(byte));
        begins + if ends { 500 } else { 0 } - 4 * self.folded.len() as i32
    }

    /// `None` when one of the terms is not in it.
    fn score(&self, query: &Query) -> Option<i32> {
        let mut places = query.terms.iter().map(|term| find(self.folded, term, 0));
        let first = places.next()??;
        if places.any(|place| place.is_none()) {
            return None;
        }
        let whole = match &*query.terms {
            [_] => Some(first),
            _ => find(self.folded, &query.whole, 0),
        };
        let more = match whole {
            Some(0) if self.folded.len() == query.whole.len() => 4000,
            Some(_) if query.terms.len() > 1 => 1500,
            _ => 0,
        };
        Some(self.lead(&query.terms[0], first) + more)
    }
}

// --- a query ----------------------------------------------------------------------------------

struct Query {
    /// Folded.
    terms: Vec<String>,
    masks: Vec<u64>,
    /// All of them, and one space between two.
    whole: String,
    mask: u64,
}

/// The words of a query. No name has a slash, so those of a path are looked for one by one.
pub fn terms(query: &str) -> Vec<String> {
    let query = if query == "~" { "" } else { query.strip_prefix("~/").unwrap_or(query) };
    let words = query.split(|c: char| c == '/' || c.is_whitespace());
    words.filter(|word| !word.is_empty()).map(mac::fold).collect()
}

impl Query {
    fn new(query: &str) -> Query {
        let terms = terms(query);
        let masks: Vec<u64> = terms.iter().map(|term| mask(term)).collect();
        Query {
            whole: terms.join(" "),
            mask: masks.iter().fold(0, |all, mask| all | mask),
            terms,
            masks,
        }
    }
}

/// The path a query is, if it is one: it says where something is, not what it is called.
pub fn place(query: &str) -> Option<String> {
    if query.starts_with('/') {
        return Some(query.to_owned());
    }
    if query == "~" || query.starts_with("~/") {
        return Some(mac::folder(mac::Folder::Home) + &query[1..]);
    }
    let link = query.get(..5).filter(|scheme| scheme.eq_ignore_ascii_case("file:"));
    let link = link.map(|scheme| &query[scheme.len()..])?;
    let path = match link.strip_prefix("//") {
        Some(rest) => {
            let (host, _) = rest.split_once('/')?;
            let here = host.is_empty() || host.eq_ignore_ascii_case("localhost");
            here.then(|| &rest[host.len()..])?
        }
        None => link,
    };
    let odd = path.starts_with("//")
        || path.contains(['?', '#'])
        || path.to_ascii_lowercase().contains("%2f");
    if odd || !path.starts_with('/') { None } else { decoded(path) }
}

// --- the best of many -------------------------------------------------------------------------

/// Keeps the entries with the most points; of two alike the one that comes first.
struct Best {
    most: usize,
    /// The least of them on top.
    kept: BinaryHeap<Reverse<(i32, Reverse<u32>)>>,
}

impl Best {
    fn new(most: usize) -> Best {
        Best {
            most,
            kept: BinaryHeap::with_capacity(most),
        }
    }

    fn add(&mut self, score: i32, entry: usize) {
        let one = Reverse((score, Reverse(entry as u32)));
        if self.kept.len() < self.most {
            self.kept.push(one);
        } else if let Some(mut least) = self.kept.peek_mut()
            && one < *least
        {
            *least = one;
        }
    }

    /// The best first, and of those alike the one with the shorter path.
    fn give(self, parts: &Parts<'_>, out: &mut Vec<Hit>) {
        let mut hits: Vec<(Reverse<i32>, usize, Hit)> = (self.kept.into_iter())
            .map(|Reverse((score, Reverse(entry)))| {
                let hit = parts.hit(entry as usize);
                (Reverse(score), hit.path.chars().count(), hit)
            })
            .collect();
        hits.sort_unstable_by(|a, b| (a.0, a.1, &a.2.path).cmp(&(b.0, b.1, &b.2.path)));
        out.extend(hits.into_iter().map(|(_, _, hit)| hit));
    }
}

// --- the search -------------------------------------------------------------------------------

const MOST: usize = 200;
const NEWEST: usize = 20;

impl Index {
    /// `None` when there is no such file or it is not a whole one.
    pub fn open(path: &Path) -> Option<Index> {
        let file = Mapped::open(path)?;
        Parts::of(&file)?;
        Some(Index { file })
    }

    fn parts(&self) -> Parts<'_> {
        Parts::of(&self.file).expect("it was a whole one when it was opened")
    }

    /// How many files and folders are in it.
    pub fn count(&self) -> usize {
        self.parts().names.len()
    }

    /// When it was made, in seconds since 1970.
    pub fn made(&self) -> f64 {
        const AT: usize = 24;
        f64::from_le_bytes(self.file[AT..HEAD].try_into().expect("eight bytes"))
    }

    /// The files of the user that changed last.
    pub fn newest(&self, filter: usize) -> Vec<Hit> {
        let parts = &self.parts();
        let mut best = Best::new(NEWEST);
        for (entry, (&flags, &changed)) in parts.flags.iter().zip(parts.changed).enumerate() {
            if flags & (OWN | FOLDER) == OWN && parts.passes(entry, filter) {
                best.add(changed.min(i32::MAX as u32) as i32, entry);
            }
        }
        let mut out = Vec::new();
        best.give(parts, &mut out);
        out
    }

    /// What answers a query, the best first.
    pub fn search(&self, query: &str, filter: usize) -> Vec<Hit> {
        let query = &Query::new(query);
        let mut out = Vec::new();
        if query.terms.is_empty() {
            return out;
        }
        let parts = &self.parts();
        by_name(parts, query, filter, &mut out);
        // Some of the words may be in the names of the folders above.
        if (2..=8).contains(&query.terms.len()) && out.len() < MOST {
            through_folders(parts, query, filter, &mut out);
        }
        out
    }
}

/// Entries whose names have all the terms. Each name is there once, so it is judged once.
fn by_name(parts: &Parts<'_>, query: &Query, filter: usize, out: &mut Vec<Hit>) {
    const NO: i32 = 0;
    /// Makes all scores more than that.
    const LIFT: i32 = 1 << 20;
    let mut scores = vec![NO; parts.masks.len()];
    let mut some = false;
    for (id, &mask) in parts.masks.iter().enumerate() {
        if mask & query.mask == query.mask
            && let Some(score) = Name::of(parts, id).score(query)
        {
            scores[id] = score + LIFT;
            some = true;
        }
    }
    if !some {
        return;
    }
    let mut best = Best::new(MOST);
    for (entry, &id) in parts.names.iter().enumerate() {
        let score = scores[id as usize];
        if score != NO && parts.passes(entry, filter) && !parts.is_root(entry) {
            best.add(score - LIFT + parts.likely(entry), entry);
        }
    }
    best.give(parts, out);
}

/// Which terms a name has, a bit each, and which of them begin a word of it.
#[derive(Clone, Copy, Default)]
struct Holds {
    any: u8,
    begun: u8,
}

/// Entries whose names have some of the terms, and the folders above them the others.
fn through_folders(parts: &Parts<'_>, query: &Query, filter: usize, out: &mut Vec<Hit>) {
    let holds: Vec<Holds> = (parts.masks.iter().enumerate())
        .map(|(id, &mask)| {
            let mut holds = Holds::default();
            for (i, (term, &wants)) in query.terms.iter().zip(&query.masks).enumerate() {
                if mask & wants != wants {
                    continue;
                }
                let name = Name::of(parts, id);
                let next = |at: &usize| find(name.folded, term, at + 1);
                let mut places = std::iter::successors(find(name.folded, term, 0), next).peekable();
                holds.any |= u8::from(places.peek().is_some()) << i;
                holds.begun |= u8::from(places.any(|at| name.begins_word(at))) << i;
            }
            holds
        })
        .collect();
    let every = (1_u16 << query.terms.len()) as u8;
    let every = every.wrapping_sub(1);
    // What the names from the root down to a folder begin; folders come before what is in them.
    let mut above = vec![0_u8; parts.names.len()];
    let mut best = Best::new(MOST - out.len());
    for (entry, &id) in parts.names.iter().enumerate() {
        if parts.is_root(entry) {
            continue;
        }
        let from = above[parts.parents[entry] as usize];
        let own = holds[id as usize];
        if parts.is_folder(entry) {
            above[entry] = from | own.begun;
        }
        let answers = own.any != 0 && own.any != every && own.any | from == every;
        if answers && parts.passes(entry, filter) {
            let name = Name::of(parts, id as usize);
            let term = &query.terms[own.any.trailing_zeros() as usize];
            let at = find(name.folded, term, 0).unwrap_or(0);
            let whole = name.folded.len() == term.len();
            let score = name.lead(term, at) + if whole { 4000 } else { 0 };
            best.add(score + parts.likely(entry), entry);
        }
    }
    best.give(parts, out);
}

/// Puts what the query names itself, if it is there, before all others.
pub fn put_place(path: &str, filter: usize, out: &mut Vec<Hit>) {
    let Ok(real) = fs::canonicalize(path) else {
        return;
    };
    let path = real.to_string_lossy();
    let folder = mac::facts(&path).what == Some('d');
    let found = out.iter().position(|hit| *hit.path == *path);
    // Of what kind a file is, the index knows.
    let passes = match filter {
        0 => true,
        1 => folder,
        _ => found.is_some(),
    };
    if passes {
        if let Some(at) = found {
            out.remove(at);
        }
        out.truncate(MOST - 1);
        out.insert(0, Hit { path: path.into(), folder });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// An index as `mac::walk` writes it, of paths below a root; folders end with a slash.
    fn file(root: &str, paths: &[&str]) -> Vec<u8> {
        let mut entries = vec![(root.to_owned(), 0_u32, FOLDER)];
        let mut known = vec![String::new()];
        for path in paths {
            let bare = path.trim_end_matches('/');
            let (above, name) = bare.rsplit_once('/').unwrap_or(("", bare));
            let parent = known.iter().position(|each| each == above).expect("its folder is listed");
            let flags = if path.ends_with('/') { FOLDER | OWN } else { OWN };
            entries.push((name.to_owned(), parent as u32, flags));
            known.push(bare.to_owned());
        }
        let mut names: Vec<String> = entries.iter().map(|entry| entry.0.clone()).collect();
        names.sort();
        names.dedup();
        let folded: Vec<String> = names.iter().map(|name| mac::fold(name)).collect();
        let bytes = |texts: &[String]| texts.iter().map(String::len).sum::<usize>() as u32;
        let head = [u32::from_le_bytes(*b"NKI1"), names.len() as u32, entries.len() as u32];
        let mut out: Vec<u32> = head.into();
        out.extend([bytes(&names), bytes(&folded), 0, 0, 0]);
        for texts in [&names, &folded] {
            let mut at = 0;
            out.push(at);
            for text in texts {
                at += text.len() as u32;
                out.push(at);
            }
        }
        for text in &folded {
            let mask = mask(text);
            out.extend([mask as u32, (mask >> 32) as u32]);
        }
        let id = |name: &String| names.iter().position(|each| each == name).unwrap() as u32;
        out.extend(entries.iter().map(|entry| id(&entry.0)));
        out.extend(entries.iter().map(|entry| entry.1));
        out.extend(0..entries.len() as u32);
        let mut out: Vec<u8> = out.into_iter().flat_map(u32::to_le_bytes).collect();
        out.extend(entries.iter().map(|entry| entry.2));
        out.resize(out.len().next_multiple_of(4), 0);
        for texts in [names, folded] {
            out.extend(texts.concat().bytes());
        }
        out
    }

    /// Searches such an index, from a place that numbers can be read from.
    fn found(paths: &[&str], query: &str) -> Vec<String> {
        let file = file("/home", paths);
        let path = std::env::temp_dir().join(format!("nacoo_index_{query}").replace(['/', ' '], "_"));
        std::fs::write(&path, file).unwrap();
        let index = Index::open(&path).expect("a whole index");
        std::fs::remove_file(path).unwrap();
        let hits = index.search(query, 0);
        hits.iter().map(|hit| hit.path.strip_prefix("/home/").unwrap().to_owned()).collect()
    }

    #[test]
    fn the_nearer_name_comes_first() {
        let paths = ["reporting.pdf", "my report.pdf", "report.pdf", "report", "xreport", "other"];
        let sorted = ["report", "report.pdf", "reporting.pdf", "my report.pdf", "xreport"];
        assert_eq!(found(&paths, "Report"), sorted);
    }

    #[test]
    fn words_may_be_in_the_folders_above() {
        let paths = ["dev/", "dev/tinycast/", "dev/tinycast/app.swift", "dev/app.swift", "app"];
        assert_eq!(found(&paths, "tiny app"), ["dev/tinycast/app.swift"]);
        assert_eq!(found(&paths, "dev/app"), ["dev/app.swift", "dev/tinycast/app.swift"]);
        // `ev` begins no word of a folder.
        assert!(found(&paths, "ev app").is_empty());
    }

    #[test]
    fn accents_do_not_count() {
        let paths = ["Résumé Final.pdf", "resume.txt"];
        assert_eq!(found(&paths, "resume final"), ["Résumé Final.pdf"]);
        assert_eq!(found(&paths, "RÉSUMÉ"), ["resume.txt", "Résumé Final.pdf"]);
    }

    #[test]
    fn words_of_a_query() {
        assert_eq!(terms("  annual\treport "), ["annual", "report"]);
        assert_eq!(terms("~/.claude/skills"), [".claude", "skills"]);
        assert!(terms("~").is_empty());
    }

    #[test]
    fn paths_name_a_place() {
        let same = |path: &str| assert_eq!(place(path).as_deref(), Some(path));
        same("/Users/test/My Notes");
        same("/");
        let notes = Some("/Users/test/My Notes/");
        assert_eq!(place("file:///Users/test/My%20Notes/").as_deref(), notes);
        assert_eq!(place("FILE://LOCALHOST/Users/test").as_deref(), Some("/Users/test"));
        for query in [
            "Dev/tinycast",
            "~report",
            "https://example.com/a",
            "file://other-mac.example/Users/test",
            "file://%FF/Users/test",
            "file:////other-mac/path",
            "file:///Users/test%2Ffoo",
            "file:///Users/test#other",
            "file:///Users/test?%FF",
        ] {
            assert_eq!(place(query), None, "{query}");
        }
    }
}
