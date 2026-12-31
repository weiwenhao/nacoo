//! Days that have a name and are the same everywhere.

use super::calendar::number;
use super::table::{Part, rows};

enum Holiday {
    /// The month and the day.
    Fixed(i64, i64),
    /// So many days after Easter, or after the Orthodox one.
    Easter(i64),
    Orthodox(i64),
    /// A field of the table of moons, and so many days after it.
    Moon(usize, i64),
}

fn named(name: &str) -> Option<Holiday> {
    Some(match name {
        "christmas" | "christmas day" | "xmas" => Holiday::Fixed(12, 25),
        "christmas eve" => Holiday::Fixed(12, 24),
        "boxing day" => Holiday::Fixed(12, 26),
        "new year" | "new years" | "new years day" => Holiday::Fixed(1, 1),
        "new years eve" | "nye" => Holiday::Fixed(12, 31),
        "halloween" => Holiday::Fixed(10, 31),
        "valentines" | "valentines day" | "saint valentines day" => Holiday::Fixed(2, 14),
        "orthodox christmas" | "orthodox christmas day" => Holiday::Fixed(1, 7),
        "easter" | "easter sunday" => Holiday::Easter(0),
        "good friday" | "holy friday" => Holiday::Easter(-2),
        "holy saturday" | "easter saturday" | "easter eve" => Holiday::Easter(-1),
        "easter monday" => Holiday::Easter(1),
        "orthodox easter" | "orthodox easter sunday" | "orthodox pascha" => Holiday::Orthodox(0),
        "orthodox good friday" => Holiday::Orthodox(-2),
        "chinese new year" | "lunar new year" | "spring festival" => Holiday::Moon(1, 0),
        "chinese new years eve" | "lunar new years eve" => Holiday::Moon(1, -1),
        "ramadan" | "ramadan start" | "start of ramadan" => Holiday::Moon(2, 0),
        "ramadan end" | "end of ramadan" => Holiday::Moon(3, 0),
        "eid al fitr" | "eid al-fitr" | "eid ul fitr" | "eid ul-fitr" | "eid-ul-fitr" => {
            Holiday::Moon(4, 0)
        }
        "eid al adha" | "eid al-adha" | "eid ul adha" | "eid ul-adha" | "eid-ul-adha"
        | "eid ul azha" | "eid ul-azha" | "eid-ul-azha" => Holiday::Moon(5, 0),
        "hanukkah" | "chanukah" | "hanukah" | "start of hanukkah" | "hanukkah start" => {
            Holiday::Moon(6, 0)
        }
        "end of hanukkah" | "hanukkah end" => Holiday::Moon(6, 8),
        _ => return None,
    })
}

pub fn is_holiday(name: &str) -> bool {
    named(name).is_some()
}

/// A word that only holidays have.
pub fn is_word(word: &str) -> bool {
    is_sighted(word)
        || matches!(
            word,
            "christmas"
                | "xmas"
                | "boxing"
                | "nye"
                | "halloween"
                | "valentines"
                | "orthodox"
                | "easter"
                | "pascha"
                | "chinese"
                | "lunar"
                | "spring"
                | "hanukkah"
                | "chanukah"
                | "hanukah"
        )
}

/// A word of a day that begins when the moon is seen, which may be a day off.
pub fn is_sighted(word: &str) -> bool {
    matches!(word, "ramadan" | "eid" | "fitr" | "adha" | "azha")
}

/// The day it has in a year.
pub fn date(name: &str, year: i64) -> Option<i64> {
    let holiday = named(name).filter(|_| (1583..=9999).contains(&year))?;
    match holiday {
        Holiday::Fixed(month, day) => number(year, month, day),
        Holiday::Easter(after) => {
            // By Meeus, Jones and Butcher.
            let (a, b, c) = (year % 19, year / 100, year % 100);
            let g = (b - (b + 8) / 25 + 1) / 3;
            let h = (19 * a + b - b / 4 - g + 15) % 30;
            let l = (32 + 2 * (b % 4) + 2 * (c / 4) - h - c % 4) % 7;
            let m = (a + 11 * h + 22 * l) / 451;
            let f = h + l - 7 * m + 114;
            Some(number(year, f / 31, f % 31 + 1)? + after)
        }
        Holiday::Orthodox(after) => {
            // By Meeus, in the Julian calendar, which is some days behind.
            let d = (19 * (year % 19) + 15) % 30;
            let f = d + (2 * (year % 4) + 4 * (year % 7) - d + 34) % 7 + 114;
            let behind = year / 100 - year / 400 - 2;
            Some(number(year, f / 31, f % 31 + 1)? + behind + after)
        }
        Holiday::Moon(field, after) => {
            let row = rows(Part::Moons).nth(usize::try_from(year - 1900).ok()?)?;
            let day: i64 = row.split('\t').nth(field)?.parse().ok()?;
            (day > 0).then_some(number(year, 1, 1)? + day - 1 + after)
        }
    }
}
