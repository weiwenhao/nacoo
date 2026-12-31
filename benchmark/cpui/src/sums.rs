//! What was calculated before: what the user took an answer of, 200 at most.

use std::fs;
use std::io::Write as _;
use std::path::PathBuf;

use crate::store::{Store, escaped, unescaped, write_file};
use crate::usage::now;

const MOST: usize = 200;

/// Written as in English, whatever the user's numbers look like.
#[derive(Clone, Debug, PartialEq)]
pub struct Sum {
    /// When, in seconds since 1970.
    pub at: f64,
    pub expression: String,
    pub shown: String,
    pub copied: String,
}

impl Sum {
    fn read(line: &str) -> Option<Sum> {
        let mut fields = line.split('\t');
        let mut next = || fields.next();
        Some(Sum {
            at: next()?.parse().ok()?,
            expression: unescaped(next()?),
            shown: unescaped(next()?),
            copied: unescaped(next()?),
        })
    }

    fn write(&self, out: &mut String) {
        out.push_str(&(self.at as i64).to_string());
        for field in [&self.expression, &self.shown, &self.copied] {
            out.push('\t');
            escaped(field, out);
        }
        out.push('\n');
    }
}

pub struct Sums {
    file: PathBuf,
    /// The newest last, as in the file. Read when they are first needed.
    all: Option<Vec<Sum>>,
    /// Counts changes.
    pub version: u32,
}

impl Sums {
    pub fn new(store: &Store) -> Sums {
        Sums {
            file: store.path("sums"),
            all: None,
            version: 0,
        }
    }

    pub fn load(&mut self) -> &mut Vec<Sum> {
        self.all.get_or_insert_with(|| {
            let text = fs::read_to_string(&self.file).unwrap_or_default();
            text.lines().filter_map(Sum::read).collect()
        })
    }

    pub fn all(&self) -> &[Sum] {
        self.all.as_deref().unwrap_or_default()
    }

    fn write(&mut self) {
        self.version += 1;
        let mut text = String::new();
        self.all().iter().for_each(|sum| sum.write(&mut text));
        // A disk that is full leaves the old file.
        let _ = write_file(&self.file, text.as_bytes());
    }

    /// Puts it at the end, unless it is there already.
    pub fn record(&mut self, expression: &str, shown: &str, copied: &str) {
        let sum = Sum {
            at: now().floor(),
            expression: expression.to_owned(),
            shown: shown.to_owned(),
            copied: copied.to_owned(),
        };
        let all = self.load();
        if all.last().is_some_and(|last| *last == Sum { at: last.at, ..sum.clone() }) {
            return;
        }
        let mut line = String::new();
        sum.write(&mut line);
        all.push(sum);
        if all.len() > MOST {
            all.drain(..all.len() - MOST);
            return self.write();
        }
        self.version += 1;
        let file = fs::OpenOptions::new().append(true).create(true).open(&self.file);
        let _ = file.and_then(|mut file| file.write_all(line.as_bytes()));
    }

    pub fn remove(&mut self, at: usize) {
        self.load().remove(at);
        self.write();
    }

    pub fn clear(&mut self) {
        self.load().clear();
        self.write();
    }
}
