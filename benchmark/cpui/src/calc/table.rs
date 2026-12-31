//! The calculator's tables, which are read when the first query needs them and stay where they are.

use std::borrow::Cow;
use std::collections::HashMap;
use std::sync::LazyLock;

use crate::mac;

/// The parts of the file, in its order.
#[derive(Clone, Copy)]
pub enum Part {
    Units,
    Money,
    Signs,
    Zones,
    Cups,
    Atoms,
    Moons,
}

static PARTS: LazyLock<Vec<&'static str>> = LazyLock::new(|| {
    let parts = mac::data(mac::Data::Calculator).split('#').skip(1);
    parts.map(|part| part.split_once('\n').map_or("", |(_, rows)| rows)).collect()
});

/// The rows of one part.
pub fn rows(of: Part) -> impl Iterator<Item = &'static str> {
    PARTS.get(of as usize).copied().unwrap_or_default().lines()
}

/// Rows that go by several names, which one of their fields has.
pub struct Named {
    rows: Vec<&'static str>,
    names: HashMap<&'static str, u16>,
}

/// A name as the table has it, when its accents were typed as letters of their own.
fn composed(name: &str) -> Cow<'_, str> {
    const LETTERS: [(&str, &str); 5] =
        [("a\u{30a}", "å"), ("e\u{308}", "ë"), ("i\u{301}", "í"), ("o\u{301}", "ó"), ("o\u{308}", "ö")];
    if !name.contains(['\u{301}', '\u{308}', '\u{30a}']) {
        return name.into();
    }
    LETTERS.iter().fold(name.to_owned(), |name, (apart, one)| name.replace(apart, one)).into()
}

/// The row of a word that only ends a name.
const ENDS: u16 = u16::MAX;

impl Named {
    fn read(of: Part, field: usize) -> Named {
        let rows: Vec<_> = rows(of).collect();
        let mut names = HashMap::with_capacity(4 * rows.len());
        for (at, row) in rows.iter().enumerate() {
            let all = row.split('\t').nth(field).unwrap_or_default();
            names.extend(all.split('|').map(|name| (name, at as u16)));
        }
        Named { rows, names }
    }

    pub fn find(&self, name: &str) -> Option<u16> {
        self.names.get(&*composed(name)).copied().filter(|&at| at != ENDS)
    }

    pub fn row(&self, at: u16) -> &'static str {
        self.rows[usize::from(at)]
    }

    /// Whether it is a name or the last word of one.
    pub fn ends(&self, word: &str) -> bool {
        self.names.contains_key(word)
    }
}

pub static UNITS: LazyLock<Named> = LazyLock::new(|| Named::read(Part::Units, 5));
pub static MONEY: LazyLock<Named> = LazyLock::new(|| Named::read(Part::Money, 2));
pub static PLACES: LazyLock<Named> = LazyLock::new(|| {
    let mut places = Named::read(Part::Zones, 1);
    let ends: Vec<_> = places.names.keys().filter_map(|name| Some(name.rsplit_once(' ')?.1)).collect();
    for end in ends {
        places.names.entry(end).or_insert(ENDS);
    }
    places
});
