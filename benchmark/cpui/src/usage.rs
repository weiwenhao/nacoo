//! What was opened before, how often and by which terms.

use std::collections::BTreeMap;
use std::fmt::Write;
use std::fs;
use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};

use crate::mac;
use crate::store::{PART, joined, write_file};

/// A score halves in ten days: ln 2 over their seconds.
const DECAY: f64 = 0.000_000_802_253_681_203_6;
/// Terms older than this no longer count, in seconds.
const TERMS_LAST: f64 = 408.0 * 3600.0;
const MOST_TERMS: usize = 3;
const LONGEST_TERM: usize = 64;

#[derive(Default)]
struct Visit {
    /// When its score is down to 1.
    anchor: f64,
    opened: f64,
    /// Folded, the last one last.
    terms: String,
}

pub struct Usage {
    path: PathBuf,
    visits: BTreeMap<Box<str>, Visit>,
    /// Counts changes.
    pub version: u32,
}

pub fn now() -> f64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0.0, |t| t.as_secs_f64())
}

/// As a query is compared: read in latin letters, folded.
pub fn spoken(query: &str) -> String {
    let query = query.trim();
    mac::latin(query).unwrap_or_else(|| mac::fold(query))
}

fn score(anchor: f64, at: f64) -> f64 {
    (DECAY * (anchor - at)).clamp(0.0, 700.0).exp()
}

impl Usage {
    pub fn open(path: PathBuf) -> Usage {
        let mut usage = Usage {
            path,
            visits: BTreeMap::new(),
            version: 0,
        };
        usage.read();
        usage
    }

    /// From the file again, as when the settings had it forgotten.
    pub fn read(&mut self) {
        self.version += 1;
        self.visits = fs::read_to_string(&self.path)
            .unwrap_or_default()
            .lines()
            .filter_map(|line| {
                let mut fields = line.split('\t');
                let key = fields.next()?.into();
                let visit = Visit {
                    anchor: fields.next()?.parse().ok()?,
                    opened: fields.next()?.parse().ok()?,
                    terms: fields.next()?.to_owned(),
                };
                Some((key, visit))
            })
            .collect();
    }

    fn write(&mut self) {
        let now = now();
        self.visits.retain(|_, visit| visit.anchor > now);
        let mut text = String::new();
        for (key, visit) in &self.visits {
            let (anchor, opened) = (visit.anchor as i64, visit.opened as i64);
            let _ = writeln!(text, "{key}\t{anchor}\t{opened}\t{}", visit.terms);
        }
        let _ = write_file(&self.path, text.as_bytes());
        self.version += 1;
    }

    pub fn is_empty(&self) -> bool {
        self.visits.is_empty()
    }

    pub fn known(&self, key: &str) -> bool {
        self.visits.contains_key(key)
    }

    /// 1 for what was never opened, more the more often and the later it was.
    pub fn frecency(&self, key: &str, now: f64) -> f64 {
        self.visits.get(key).map_or(1.0, |visit| score(visit.anchor, now))
    }

    /// The terms it was found by, the newest first.
    pub fn terms(&self, key: &str, now: f64) -> impl Iterator<Item = &str> {
        self.visits.get(key)
            .filter(|visit| now - visit.opened <= TERMS_LAST && visit.anchor > now)
            .into_iter()
            .flat_map(|visit| visit.terms.rsplit(PART))
            .filter(|term| !term.is_empty())
    }

    /// Notes that `key` was opened; `query` is empty when what was typed was no search for it.
    pub fn visit(&mut self, key: &str, query: &str) {
        let now = now();
        let visit = self.visits.entry(key.into()).or_default();
        visit.anchor = now + (score(visit.anchor, now) + 100.0).ln() / DECAY;
        visit.opened = now;
        let term = spoken(query);
        if !term.is_empty() && term.len() <= LONGEST_TERM {
            let mut terms: Vec<&str> =
                visit.terms.split(PART).filter(|t| !t.is_empty() && *t != term).collect();
            if terms.len() >= MOST_TERMS {
                terms.remove(0);
            }
            terms.push(&term);
            visit.terms = joined(terms);
        }
        self.write();
    }

    pub fn forget(&mut self, key: &str) {
        self.visits.remove(key);
        self.write();
    }

    pub fn forget_all(&mut self) {
        self.visits.clear();
        self.write();
    }
}
