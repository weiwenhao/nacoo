//! The settings: a line `key=value` each, as the launcher and the settings window share them.

use std::collections::BTreeMap;
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};

use crate::mac;

/// Between the parts of a list inside a value.
pub const PART: char = '\x1f';
/// The value of a list that was emptied.
const EMPTIED: &str = "\x1f";

pub struct Store {
    folder: PathBuf,
    values: BTreeMap<String, String>,
    /// Counts changes, for what is worked out from the settings.
    pub version: u32,
}

impl Store {
    pub fn open() -> Store {
        let mut store = Store {
            folder: PathBuf::from(mac::folder(mac::Folder::Own)),
            values: BTreeMap::new(),
            version: 0,
        };
        store.read();
        store
    }

    /// One of the program's files.
    pub fn path(&self, name: &str) -> PathBuf {
        self.folder.join(name)
    }

    /// From the file again, as when the other process changed it.
    pub fn read(&mut self) {
        let text = fs::read_to_string(self.path("settings")).unwrap_or_default();
        self.values = text
            .lines()
            .filter_map(|line| line.split_once('='))
            .filter(|(key, _)| !key.is_empty())
            .map(|(key, value)| (key.to_owned(), value.to_owned()))
            .collect();
        self.version += 1;
    }

    /// The value of `key`, empty when it has none.
    pub fn get(&self, key: &str) -> &str {
        self.values.get(key).map_or("", String::as_str)
    }

    /// Those of the keys that begin with `prefix`, without it.
    pub fn below<'a>(&'a self, prefix: &'a str) -> impl Iterator<Item = (&'a str, &'a str)> {
        self.values
            .range(prefix.to_owned()..)
            .map_while(move |(key, value)| Some((key.strip_prefix(prefix)?, value.as_str())))
            .filter(|(_, value)| !value.is_empty())
    }

    pub fn put(&mut self, key: &str, value: &str) {
        if self.get(key) == value {
            return;
        }
        self.values.insert(key.to_owned(), value.to_owned());
        self.version += 1;
        let mut text = String::new();
        for (key, value) in &self.values {
            if !value.is_empty() {
                text.extend([key, "=", value, "\n"]);
            }
        }
        // A disk that is full leaves the old file; the new value holds while the program runs.
        let _ = write_file(&self.path("settings"), text.as_bytes());
        mac::tell("settings");
    }

    pub fn on(&self, key: &str, usual: bool) -> bool {
        match self.get(key) {
            "" => usual,
            value => value == "1",
        }
    }

    pub fn turn(&mut self, key: &str, on: bool) {
        self.put(key, if on { "1" } else { "0" });
    }

    pub fn num(&self, key: &str, usual: i32) -> i32 {
        self.get(key).parse().unwrap_or(usual)
    }

    /// The items of the list at `key`.
    pub fn list(&self, key: &str) -> impl Iterator<Item = &str> {
        self.get(key).split(PART).filter(|item| !item.is_empty())
    }

    /// The same, or `usual` when it was never set.
    pub fn list_or<'a>(&'a self, key: &str, usual: &[&'a str]) -> Vec<&'a str> {
        if self.get(key).is_empty() { usual.to_vec() } else { self.list(key).collect() }
    }

    pub fn has(&self, key: &str, item: &str) -> bool {
        self.list(key).any(|each| each == item)
    }

    /// Without items it is one that was emptied, not one that was never set.
    pub fn put_list<'a>(&mut self, key: &str, items: impl IntoIterator<Item = &'a str>) {
        let value = joined(items);
        self.put(key, if value.is_empty() { EMPTIED } else { &value });
    }

    /// Changes a list, which is `usual` when it was never set.
    pub fn change_list(
        &mut self,
        key: &str,
        usual: &[&'static str],
        change: impl FnOnce(&mut Vec<String>),
    ) {
        let mut items = self.list_or(key, usual).into_iter().map(str::to_owned).collect();
        change(&mut items);
        self.put_list(key, items.iter().map(String::as_str));
    }

    /// Puts `item` at the end of a list or takes it out.
    pub fn list_set(&mut self, key: &str, item: &str, on: bool) {
        if self.has(key, item) == on {
            return;
        }
        let kept = self.list(key).filter(|&each| each != item);
        let value = joined(kept.chain(on.then_some(item)));
        self.put(key, &value);
    }
}

pub fn joined<'a>(items: impl IntoIterator<Item = &'a str>) -> String {
    let mut out = String::new();
    for item in items {
        if !out.is_empty() {
            out.push(PART);
        }
        out.push_str(item);
    }
    out
}

/// Written beside and moved into place, so that a reader never sees half of it.
pub fn write_file(path: &Path, bytes: &[u8]) -> io::Result<()> {
    let part = path.with_added_extension("new");
    let mut file = fs::File::create(&part)?;
    file.write_all(bytes)?;
    drop(file);
    fs::rename(part, path)
}

/// `text` as a field of a line: backslash, line end and tab written with a backslash.
pub fn escaped(text: &str, out: &mut String) {
    for c in text.chars() {
        match c {
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\t' => out.push_str("\\t"),
            c => out.push(c),
        }
    }
}

/// What [`escaped`] was given.
pub fn unescaped(field: &str) -> String {
    let mut out = String::with_capacity(field.len());
    let mut chars = field.chars();
    while let Some(c) = chars.next() {
        match c {
            '\\' => match chars.next() {
                Some('n') => out.push('\n'),
                Some('t') => out.push('\t'),
                Some(c) => out.push(c),
                None => {}
            },
            c => out.push(c),
        }
    }
    out
}
