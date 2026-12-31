//! What there is to know of a date: `week number`, `day of year`, `age 1990-05-03`,
//! `workdays left in this month`.

use super::calendar::{Calendar, Step, dated, number};
use super::{Answer, Value, dates, write};
use crate::words;

#[derive(Clone, Copy, PartialEq)]
enum Fact {
    Week,
    WeekOfMonth,
    Day,
    DayOfMonth,
    Weekday,
    Age,
}

/// Long ones before those they begin with.
const PHRASES: [(&str, Fact); 22] = [
    ("what day of the year is it", Fact::Day),
    ("what day of year is it", Fact::Day),
    ("what week number is it", Fact::Week),
    ("what week of the year is it", Fact::Week),
    ("what week is it", Fact::Week),
    ("current week number", Fact::Week),
    ("week of the year", Fact::Week),
    ("week of year", Fact::Week),
    ("week of the month", Fact::WeekOfMonth),
    ("week of month", Fact::WeekOfMonth),
    ("day of the month", Fact::DayOfMonth),
    ("day of month", Fact::DayOfMonth),
    ("day of the year", Fact::Day),
    ("day of the week", Fact::Weekday),
    ("week number", Fact::Week),
    ("day of year", Fact::Day),
    ("day number", Fact::Day),
    ("weekday", Fact::Weekday),
    ("born on", Fact::Age),
    ("born", Fact::Age),
    ("age of", Fact::Age),
    ("age", Fact::Age),
];

pub fn evaluate(raw: &str, cal: &Calendar) -> Option<Answer> {
    // All of them have two words, and begin with one of these letters.
    let first = raw.as_bytes().first()?.to_ascii_lowercase();
    if raw.len() > 64 || !b"wdabchms".contains(&first) || !raw.contains(' ') {
        return None;
    }
    let query = &*write::spaced(&raw.to_lowercase());
    period_count(query, cal).or_else(|| week_span(query, cal)).or_else(|| fact(query, cal))
}

fn fact(query: &str, cal: &Calendar) -> Option<Answer> {
    let (rest, fact) = PHRASES.iter().find_map(|&(phrase, fact)| {
        let rest = query.strip_prefix(phrase)?;
        (rest.is_empty() || rest.starts_with(' ')).then_some((rest.trim(), fact))
    })?;
    let mut rest = rest;
    if fact != Fact::Age {
        for lead in ["of ", "for ", "on "] {
            rest = rest.strip_prefix(lead).unwrap_or(rest);
        }
    }
    let when = match rest {
        "" if fact == Fact::Age => return None,
        "" => cal.start(cal.today()),
        rest => dates::day(rest, cal)?,
    };
    let day = cal.day(when);
    let date = cal.text(when, "EEEE, d MMMM, yyyy");
    let (badge, n) = match fact {
        Fact::Week => ("Week of the Year", cal.week(day).0),
        Fact::WeekOfMonth => ("Week of the Month", cal.week_of_month(day)),
        Fact::Day => ("Day of the Year", day - number(dated(day).0, 1, 1)? + 1),
        Fact::DayOfMonth => ("Day of the Month", dated(day).2),
        Fact::Weekday => {
            let (date, name) = (cal.text(when, "d MMMM, yyyy"), cal.text(when, "EEEE"));
            return Some(Answer::new(query, &date, words::t("Day of the Week"), Value::text(name)));
        }
        Fact::Age => {
            // `3 may` can be of any year.
            let written = rest.split(|c: char| !c.is_ascii_digit()).any(|digits| digits.len() >= 4);
            if !written || when > cal.now {
                return None;
            }
            let years = cal.year(cal.now) - cal.year(when);
            let years = years - i64::from(cal.add(when, Step::Year, years) > cal.now);
            let value = Value::number(years as f64, if years == 1 { " year" } else { " years" });
            return Some(Answer::new(query, &date, words::t("Age"), value));
        }
    };
    Some(Answer::new(query, &date, words::t(badge), Value::number(n as f64, "")))
}

/// `week 12`, `week 1 2027`.
fn week_span(query: &str, cal: &Calendar) -> Option<Answer> {
    let mut words = query.strip_prefix("week ")?.split(' ');
    let week: i64 = words.next()?.parse().ok()?;
    let year = match words.next() {
        Some(year) => year.parse().ok()?,
        None => cal.week(cal.today()).1,
    };
    if words.next().is_some() || !(1..=53).contains(&week) || !(1..=9999).contains(&year) {
        return None;
    }
    let start = cal.weeks(year) + 7 * (week - 1);
    if cal.week(start).0 != week {
        return None;
    }
    let (from, to) = (cal.start(start), cal.start(start + 6));
    let text = format!("{} – {}", cal.text(from, "EEE, d MMM"), cal.text(to, "EEE, d MMM, yyyy"));
    Some(Answer::new(query, &year.to_string(), words::t("Week of the Year"), Value::text(text)))
}

// --- how many of them there are ---------------------------------------------------------------

/// `days in february`, `hours left in this year`.
fn period_count(query: &str, cal: &Calendar) -> Option<Answer> {
    let (name, rest) = query.split_once(' ')?;
    let (seconds, name) = match name {
        "second" | "seconds" => (1.0, "second"),
        "minute" | "minutes" | "mins" => (60.0, "minute"),
        "hour" | "hours" | "hrs" => (3600.0, "hour"),
        "day" | "days" => (1.0, "day"),
        "week" | "weeks" => (7.0, "week"),
        "workday" | "workdays" | "weekdays" | "businessdays" => (0.0, "workday"),
        _ => return None,
    };
    let left = rest.strip_prefix("left ").or_else(|| rest.strip_prefix("remaining "));
    let (mut start, end, label) = period(left.unwrap_or(rest).strip_prefix("in ")?, cal)?;
    // What is left of today is no day.
    let days = matches!(name, "day" | "week" | "workday");
    if left.is_some() && start < cal.now {
        if cal.now >= end {
            return None;
        }
        start = if days { cal.start(cal.today() + 1) } else { cal.now };
    }
    let count = match name {
        _ if start > end => 0.0,
        "workday" => dates::workdays(cal.day(start), cal.day(end))? as f64,
        _ if days => (cal.day(end) - cal.day(start)) as f64 / seconds,
        _ => (end - start) / seconds,
    };
    let value = Value::number(count, &format!(" {name}{}", if count == 1.0 { "" } else { "s" }));
    let badge = words::t(if left.is_some() { "Remaining" } else { "Total" });
    Some(Answer::new(query, &label, badge, value))
}

/// Where a period starts and ends, and what it is called.
fn period(phrase: &str, cal: &Calendar) -> Option<(f64, f64, String)> {
    let (year, month, _) = dated(cal.today());
    let year_of = |year| Some((number(year, 1, 1)?, number(year + 1, 1, 1)?, "yyyy"));
    let month_of = |year, month| {
        let next = if month == 12 { (year + 1, 1) } else { (year, month + 1) };
        Some((number(year, month, 1)?, number(next.0, next.1, 1)?, "MMMM yyyy"))
    };
    let (start, end, letters) = match phrase {
        "the year" | "this year" | "year" => year_of(year)?,
        "the month" | "this month" | "month" => month_of(year, month)?,
        "today" | "the day" => (cal.today(), cal.today() + 1, "EEEE, d MMMM"),
        _ => match phrase.parse() {
            Ok(year) if phrase.len() == 4 => year_of(year)?,
            _ => {
                let (year, month, _) = dated(cal.day(dates::day(&format!("1 {phrase}"), cal)?));
                month_of(year, month)?
            }
        },
    };
    let start = cal.start(start);
    Some((start, cal.start(end), cal.text(start, letters)))
}
