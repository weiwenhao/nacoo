//! Days, weeks and clocks of a zone, as the calendar of the user's region has them.

use std::borrow::Cow;

use super::Place;
use crate::mac;

const DAY: f64 = 86400.0;

/// The first day of the Gregorian calendar, 15 October 1582. Days before it have Julian dates.
const REFORM: i64 = -141_427;

/// The number of a day since 1970; `None` when there is no such date.
pub fn number(year: i64, month: i64, day: i64) -> Option<i64> {
    if year.abs() > 5_800_000 || !(1..=12).contains(&month) || !(1..=31).contains(&day) {
        return None;
    }
    let days = numbered(year, month, day);
    (dated(days) == (year, month, day)).then_some(days)
}

fn numbered(year: i64, month: i64, day: i64) -> i64 {
    // Years that begin in March end with the leap day.
    let year = if month <= 2 { year - 1 } else { year };
    let of_year = (153 * ((month + 9) % 12) + 2) / 5 + day - 1;
    let days = 365 * year + year.div_euclid(4) + of_year - 719_468;
    let gregorian = days - year.div_euclid(100) + year.div_euclid(400);
    if gregorian >= REFORM { gregorian } else { days - 2 }
}

/// The year, month and day of a numbered day.
pub fn dated(number: i64) -> (i64, i64, i64) {
    let days = number + 719_468;
    let (year, of_year) = if number >= REFORM {
        let era = days.div_euclid(146_097);
        let of_era = days.rem_euclid(146_097);
        let year = (of_era - of_era / 1460 + of_era / 36524 - of_era / 146_096) / 365;
        (year + era * 400, of_era - (365 * year + year / 4 - year / 100))
    } else {
        let days = days + 2;
        let of_four = days.rem_euclid(1461);
        let year = (of_four - of_four / 1460) / 365;
        (year + days.div_euclid(1461) * 4, of_four - 365 * year)
    };
    let month = (5 * of_year + 2) / 153;
    let day = of_year - (153 * month + 2) / 5 + 1;
    let month = if month < 10 { month + 3 } else { month - 9 };
    (year + i64::from(month <= 2), month, day)
}

/// 1 for Sunday.
pub fn weekday(day: i64) -> i64 {
    (day + 4).rem_euclid(7) + 1
}

pub fn is_weekend(day: i64) -> bool {
    matches!(weekday(day), 1 | 7)
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Step {
    Second,
    Day,
    Month,
    Year,
}

/// Times are seconds since 1970, days are numbered from there.
#[derive(Clone)]
pub struct Calendar<'a> {
    pub zone: Cow<'a, str>,
    pub now: f64,
    pub at: &'a Place<'a>,
}

impl<'a> Calendar<'a> {
    pub fn new(at: &'a Place<'a>) -> Calendar<'a> {
        Calendar { zone: at.zone.into(), now: at.now, at }
    }

    pub fn over(&self, zone: &str) -> Calendar<'a> {
        Calendar { zone: zone.to_owned().into(), now: self.now, at: self.at }
    }

    pub fn ahead(&self, when: f64) -> f64 {
        mac::ahead(&self.zone, when).unwrap_or_default().into()
    }

    /// The day and the second of it.
    fn local(&self, when: f64) -> (i64, f64) {
        let local = when + self.ahead(when);
        let day = (local / DAY).floor();
        (day as i64, local - day * DAY)
    }

    pub fn day(&self, when: f64) -> i64 {
        self.local(when).0
    }

    pub fn today(&self) -> i64 {
        self.day(self.now)
    }

    pub fn year(&self, when: f64) -> i64 {
        dated(self.day(when)).0
    }

    /// Hours, minutes and seconds.
    pub fn clock(&self, when: f64) -> (i64, i64, i64) {
        let second = self.local(when).1 as i64;
        (second / 3600, second / 60 % 60, second % 60)
    }

    /// When the clocks show that. Of a time that comes twice it is the first; one that is skipped is
    /// as much later as the clocks are put forward.
    fn when(&self, day: i64, second: f64) -> f64 {
        let local = day as f64 * DAY + second;
        let before = self.ahead(local - DAY);
        let after = self.ahead(local + DAY);
        if before == after || self.ahead(local - before) == before {
            return local - before;
        }
        if self.ahead(local - after) == after { local - after } else { local - before }
    }

    /// The first moment of a day.
    pub fn start(&self, day: i64) -> f64 {
        self.when(day, 0.0)
    }

    /// That time on a day, or the next one there is.
    pub fn time(&self, day: i64, (hour, minute): (i64, i64)) -> f64 {
        let when = self.when(day, (hour * 3600 + minute * 60) as f64);
        if self.clock(when) == (hour, minute, 0) {
            return when;
        }
        // The clocks were put forward at some time before.
        let ahead = self.ahead(when);
        let (mut low, mut high) = (when - DAY, when);
        while high - low > 1.0 {
            let half = ((low + high) / 2.0).floor();
            if self.ahead(half) == ahead { high = half } else { low = half }
        }
        high
    }

    pub fn add(&self, when: f64, step: Step, count: i64) -> f64 {
        let months = match step {
            Step::Second => return when + count as f64,
            Step::Day => {
                let (day, second) = self.local(when);
                return self.when(day + count, second);
            }
            Step::Month => count,
            Step::Year => count * 12,
        };
        let (day, second) = self.local(when);
        self.when(later(day, months), second)
    }

    // --- weeks ---

    /// The first day of the week a day is in.
    pub fn week_start(&self, day: i64) -> i64 {
        day - (weekday(day) - i64::from(self.at.first_day)).rem_euclid(7)
    }

    /// Where the first week starts of a year or a month that starts with `day`.
    fn first_week(&self, day: i64) -> i64 {
        let start = self.week_start(day);
        if start + 7 - day >= i64::from(self.at.min_days) { start } else { start + 7 }
    }

    /// Where the weeks of a year start.
    pub fn weeks(&self, year: i64) -> i64 {
        self.first_week(numbered(year, 1, 1))
    }

    /// The week of a day and the year it counts to.
    pub fn week(&self, day: i64) -> (i64, i64) {
        let year = dated(day).0;
        let years = [year + 1, year, year - 1];
        let year = years.into_iter().find(|&year| self.weeks(year) <= day).unwrap_or(year);
        ((self.week_start(day) - self.weeks(year)) / 7 + 1, year)
    }

    pub fn week_of_month(&self, day: i64) -> i64 {
        (self.week_start(day) - self.first_week(day - dated(day).2 + 1)) / 7 + 1
    }

    // --- texts ---

    /// In the letters of Unicode's date formats.
    pub fn text(&self, when: f64, letters: &str) -> String {
        mac::moment(when, &self.zone, letters, false, self.at.locale)
    }

    /// Hours and minutes as the region writes them, with seconds when there are some.
    pub fn clock_text(&self, when: f64, seconds: bool) -> String {
        let letters = if seconds && self.clock(when).2 != 0 { "jmmss" } else { "jmm" };
        mac::moment(when, &self.zone, letters, true, self.at.locale)
    }

    pub fn is_this_year(&self, when: f64) -> bool {
        self.year(when) == self.year(self.now)
    }

    /// `Friday, 24 July`, with the year when it is another one.
    pub fn date_text(&self, when: f64) -> String {
        self.text(when, if self.is_this_year(when) { "EEEE, d MMMM" } else { "EEEE, d MMMM, yyyy" })
    }
}

/// The same day so many months later, or the last one of that month.
pub fn later(day: i64, months: i64) -> i64 {
    let (year, month, day) = dated(day);
    let months = year * 12 + month - 1 + months;
    let (year, month) = (months.div_euclid(12), months.rem_euclid(12) + 1);
    let last = numbered(year + month / 12, month % 12 + 1, 1) - numbered(year, month, 1);
    numbered(year, month, day.min(last))
}
