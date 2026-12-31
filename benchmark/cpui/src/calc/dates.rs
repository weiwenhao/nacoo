//! Days and times in words: `days until christmas`, `today + 3 weeks`, `9am to 5pm`,
//! `monday in 3 weeks`.

use super::calendar::{self, Calendar, Step, dated, is_weekend, number};
use super::units::{Kind, Unit};
use super::{Answer, Value, holidays, write};
use crate::words;

/// A day, or a time when the clock was named.
#[derive(Clone, Copy)]
pub struct Moment {
    pub when: f64,
    pub timed: bool,
}

/// Which one is meant of those that come again.
#[derive(Clone, Copy, PartialEq)]
enum Near {
    Next,
    Last,
    Any,
}

pub fn month(name: &str) -> Option<i64> {
    Some(match name {
        "january" | "jan" => 1,
        "february" | "feb" => 2,
        "march" | "mar" => 3,
        "april" | "apr" => 4,
        "may" => 5,
        "june" | "jun" => 6,
        "july" | "jul" => 7,
        "august" | "aug" => 8,
        "september" | "sep" | "sept" => 9,
        "october" | "oct" => 10,
        "november" | "nov" => 11,
        "december" | "dec" => 12,
        _ => return None,
    })
}

fn day_of_week(name: &str) -> Option<i64> {
    Some(match name {
        "sunday" | "sun" => 1,
        "monday" | "mon" => 2,
        "tuesday" | "tue" | "tues" => 3,
        "wednesday" | "wed" => 4,
        "thursday" | "thu" | "thurs" => 5,
        "friday" | "fri" => 6,
        "saturday" | "sat" => 7,
        _ => return None,
    })
}

// --- what a query is about --------------------------------------------------------------------

#[derive(Default)]
struct Signals {
    digit: bool,
    until: bool,
    since: bool,
    arithmetic: bool,
    from: bool,
    within: bool,
    at: bool,
    next: bool,
    stamp: bool,
    moment: bool,
    day: bool,
    span: bool,
    synonym: bool,
}

/// One pass over the words, as every query pays for it.
fn signals(query: &str) -> Signals {
    let mut signals = Signals::default();
    let mut before = "";
    let mut words = query.split_whitespace().peekable();
    while let Some(word) = words.next() {
        let (first, last) = (before.is_empty(), words.peek().is_none());
        let inside = !first && !last;
        match word {
            "till" | "until" | "til" => signals.until |= inside,
            "since" => signals.since |= inside,
            "+" | "-" => signals.arithmetic |= inside,
            "from" | "after" | "before" => signals.from |= inside,
            "to" | "through" | "between" => signals.span |= !last,
            "ago" => signals.from |= !first,
            "in" => signals.within |= inside,
            "at" => signals.at |= inside,
            "new" => signals.moment |= words.peek().is_some_and(|next| next.starts_with("year")),
            "next" | "last" | "this" => signals.next |= first,
            "previous" => (signals.synonym, signals.next) = (true, signals.next | first),
            "midday" => (signals.synonym, signals.moment) = (true, true),
            "unix" | "timestamp" => (signals.stamp, signals.moment) = (true, true),
            "date" | "iso" | "iso8601" => signals.stamp |= last && before == "to",
            _ => {}
        }
        before = word;
        let count = |sign| word.bytes().filter(|&byte| byte == sign).count();
        signals.digit |= word.bytes().any(|byte| byte.is_ascii_digit());
        if count(b'.') >= 2 {
            (signals.day, signals.moment) = (true, true);
            signals.synonym |= word.ends_with(".m.");
        }
        signals.moment |= count(b'-') >= 2 || word.contains([':', '/']);
        for name in word.split(|c: char| !c.is_ascii_lowercase()) {
            if month(name).is_some() {
                (signals.day, signals.moment) = (true, true);
            }
            signals.moment |= day_of_week(name).is_some()
                || holidays::is_word(name)
                || matches!(
                    name,
                    "now" | "today" | "tomorrow" | "yesterday" | "noon" | "midnight" | "am" | "pm"
                );
        }
    }
    signals
}

pub fn evaluate(raw: &str, cal: &Calendar) -> Option<Answer> {
    let echo = raw.trim();
    let mut lower = without_apostrophes(&echo.to_lowercase());
    // `in 3 days`.
    if let Some(rest) = lower.strip_prefix("in ")
        && durations(rest).is_some()
    {
        lower = format!("{rest} from now");
    }
    let signals = signals(&lower);
    if signals.synonym {
        let same = |word| match word {
            "previous" => "last",
            "midday" => "noon",
            word => word,
        };
        let plain = lower.replace("a.m.", "am").replace("p.m.", "pm");
        lower = plain.split(' ').map(same).collect::<Vec<_>>().join(" ");
    }
    let arithmetic = signals.arithmetic && signals.moment;
    let span = signals.span && signals.moment;
    // A day alone, such as `monday`, is more often a search.
    let bare = signals.at
        || signals.next
        || signals.digit && signals.moment && holiday_of_year(&lower).is_some()
        || signals.digit && signals.day && names_day(&lower)
        || looks_like_iso(&lower)
        || edge(&lower).is_some();
    if !(signals.until || signals.since || arithmetic || signals.from || signals.within || bare)
        && !(signals.stamp || span)
    {
        return None;
    }

    let query = &*write::spaced(&lower);
    let ask = Ask { cal, query, echo };
    let stamp = signals.stamp || query.ends_with(" to date") && looks_like_iso(query);
    let answer = stamp.then(|| ask.stamp()).flatten();
    let until = &[" until ", " till ", " til "];
    answer
        .or_else(|| signals.until.then(|| ask.interval(until, Near::Next)).flatten())
        .or_else(|| signals.since.then(|| ask.interval(&[" since "], Near::Last)).flatten())
        .or_else(|| arithmetic.then(|| ask.arithmetic()).flatten())
        .or_else(|| span.then(|| ask.span()).flatten())
        .or_else(|| signals.from.then(|| ask.offset()).flatten())
        .or_else(|| signals.within.then(|| ask.weekday_in()).flatten())
        .or_else(|| bare.then(|| ask.moment(query)).flatten())
}

/// The few words that answer alone, as each is one moment.
pub fn named(word: &str, cal: &Calendar) -> Option<Answer> {
    let lower = word.to_lowercase();
    match &*lower {
        "now" | "today" | "tomorrow" | "yesterday" => {
            Ask { cal, query: &lower, echo: word }.moment(&lower)
        }
        "time" => {
            let clock = Value::text(cal.clock_text(cal.now, false));
            Some(Answer::new(word, &cal.date_text(cal.now), &super::zones::label(&cal.zone), clock))
        }
        _ => None,
    }
}

fn without_apostrophes(text: &str) -> String {
    text.replace(['\'', '’'], "")
}

// --- the shapes of a query --------------------------------------------------------------------

struct Ask<'a> {
    cal: &'a Calendar<'a>,
    query: &'a str,
    /// As it was typed.
    echo: &'a str,
}

impl Ask<'_> {
    fn answer(&self, source: &str, target: &str, value: Value) -> Option<Answer> {
        Some(Answer::new(self.echo, source, target, value))
    }

    /// A moment as the answer, badged by its day of the week.
    fn told(&self, source: &str, moment: Moment) -> Option<Answer> {
        let cal = self.cal;
        let this_year = cal.is_this_year(moment.when);
        let day = cal.text(moment.when, if this_year { "d MMMM" } else { "d MMMM, yyyy" });
        let text = with_time(cal, day, moment);
        self.answer(source, &cal.text(moment.when, "EEEE"), Value::text(text))
    }

    /// `next monday`, `tomorrow at 9am`.
    fn moment(&self, phrase: &str) -> Option<Answer> {
        let moment = moment(phrase, self.cal, Near::Any)?;
        self.told(&self.cal.date_text(self.cal.now), moment)
    }

    /// `monday in 3 weeks`: that day of the week the time leads to.
    fn weekday_in(&self) -> Option<Answer> {
        let cal = self.cal;
        let (head, rest) = self.query.split_once(" in ")?;
        let weekday = day_of_week(head.trim())?;
        let [duration] = durations(rest)?[..] else { return None };
        if duration.step == Step::Second || duration.workdays {
            return None;
        }
        let landing = cal.add(cal.start(cal.today()), duration.step, duration.count);
        let week = cal.week_start(cal.day(landing));
        let day = week + (weekday - calendar::weekday(week)).rem_euclid(7);
        let moment = Moment { when: cal.start(day), timed: false };
        self.told(&cal.date_text(cal.now), moment)
    }

    /// `3 days from today`, `2 weeks ago`.
    fn offset(&self) -> Option<Answer> {
        let cal = self.cal;
        let mut found = [(" from ", '+'), (" after ", '+'), (" before ", '-')].into_iter();
        let split = found.find_map(|(word, sign)| Some((self.query.split_once(word)?, sign)));
        let ((length, anchor), sign) = match split {
            Some(split) => split,
            None => ((self.query.strip_suffix(" ago")?, ""), '-'),
        };
        let timed = durations(length)?.iter().any(|duration| duration.step == Step::Second);
        let anchor = match anchor {
            "" if timed => "now",
            "" => "today",
            anchor => anchor,
        };
        let from = moment(anchor, cal, Near::Next)?;
        let to = shift(from, length, sign, cal)?;
        let timed = to.timed && (timed || anchor != "now");
        self.told(&moment_text(cal, Moment { timed, ..from }), Moment { timed, ..to })
    }

    /// `days until christmas`, `weeks since 3 may`.
    fn interval(&self, words: &[&str], near: Near) -> Option<Answer> {
        let cal = self.cal;
        let word = words.iter().find(|&&word| self.query.contains(word))?;
        let (unit, phrase) = halves(self.query, word)?;
        let unit = Length::named(unit)?;
        let moment = moment(phrase, cal, near).or_else(|| day_and_month(phrase, cal, near))?;
        let (start, end) =
            if near == Near::Last { (moment.when, cal.now) } else { (cal.now, moment.when) };
        let text = |when| if unit.is_timed() { cal.clock_text(when, true) } else { cal.date_text(when) };
        self.answer(&text(start), &text(end), unit.value(unit.between(start, end, cal)))
    }

    /// A moment and a duration, or two moments: `today + 3 weeks`, `5pm - 9am`.
    fn arithmetic(&self) -> Option<Answer> {
        let cal = self.cal;
        let mut query = self.query;
        let target = [" to ", " in "].iter().find_map(|word| {
            let (before, name) = self.query.rsplit_once(word)?;
            let unit = Unit::named(name).filter(|unit| unit.kind == Kind::Time)?;
            query = before;
            Some(unit)
        });
        let (left, sign, right) = split_term(query);
        let sign = sign?;
        let (term, further, trailing) = split_term(right);
        let shifts = durations(term).is_some() || term.parse::<f64>().is_ok();
        let mut from = moment(left, cal, if shifts { Near::Any } else { Near::Next })?;
        if !shifts && from.timed {
            from = moment(left, cal, Near::Any)?;
        }
        if target.is_none()
            && let Some(to) = shifted(from, sign, right, cal)
        {
            return self.told(&moment_text(cal, from), to);
        }

        // `5/2 - 1/2` is arithmetic.
        let lettered = |text: &str| text.contains(char::is_alphabetic);
        let dates = target.is_some() || from.timed || lettered(left) || lettered(right);
        if sign != '-' || !(dates || left.contains('-') || is_dotted(&atoms(left))) {
            return None;
        }
        let other = moment(term, cal, if from.timed { Near::Any } else { Near::Next })?;
        let end = match further {
            Some(sign) => shifted(from, sign, trailing, cal)?,
            None => from,
        };
        let value = match &target {
            Some(unit) => Value::measure((end.when - other.when) / unit.factor, unit),
            None => difference(other, end, cal),
        };
        let badge = target.map_or_else(|| moment_text(cal, other), |unit| unit.name.to_owned());
        self.answer(&moment_text(cal, from), &badge, value)
    }

    /// `9am to 5pm`, `workdays between 3 may and today`, `halfway between today and christmas`.
    fn span(&self) -> Option<Answer> {
        let cal = self.cal;
        let mut phrase = self.query;
        let halfway = ["halfway ", "midpoint "].iter().find_map(|lead| phrase.strip_prefix(lead));
        phrase = halfway.unwrap_or(phrase);
        let whole = halfway.is_none() && phrase.starts_with("whole ");
        if whole {
            phrase = &phrase[6..];
        }
        let mut unit = None;
        let mut leads = false;
        if let Some((rest, name)) = phrase.rsplit_once(" in ")
            && let Some(named) = SpanUnit::named(name)
        {
            (unit, phrase) = (Some(named), rest);
        } else if let Some((name, rest)) = phrase.split_once(' ')
            && let Some(named) = SpanUnit::named(name)
        {
            (unit, phrase, leads) = (Some(named), rest, true);
        }
        let (first, last, inclusive) = ends(phrase, leads)?;
        let start = moment(first, cal, Near::Any)?;
        let end = moment(last, cal, Near::Any)?;
        let lettered =
            [first, last].iter().any(|text| text.contains(|c: char| c == '-' || c.is_alphabetic()));
        if unit.is_none() && !start.timed && !end.timed && !lettered && !is_dotted(&atoms(first)) {
            return None;
        }

        let (mut from, mut to) = (start, end);
        if is_clock(first) && is_clock(last) {
            // Both today, or the second tomorrow when it is the earlier one.
            let today = |moment: Moment| {
                let (hour, minute, _) = cal.clock(moment.when);
                Moment { when: cal.time(cal.today(), (hour, minute)), timed: true }
            };
            (from, to) = (today(start), today(end));
            if to.when <= from.when {
                to.when = cal.add(to.when, Step::Day, 1);
            }
        }
        let badges = (moment_text(cal, from), moment_text(cal, to));
        if halfway.is_some() {
            if unit.is_some() || inclusive {
                return None;
            }
            let timed = from.timed || to.timed;
            let when = if timed {
                from.when + (to.when - from.when) / 2.0
            } else {
                let days = cal.day(to.when) - cal.day(from.when);
                cal.add(from.when, Step::Day, (days as f64 / 2.0).round() as i64)
            };
            return self.told(words::t("Midpoint"), Moment { when, timed });
        }
        if inclusive && !start.timed && !end.timed {
            to.when = cal.add(end.when, Step::Day, 1);
        }
        let value = match unit {
            None if whole => return None,
            None => difference(from, to, cal),
            Some(SpanUnit::Workdays) => {
                let count = workdays(cal.day(from.when), cal.day(to.when))?;
                Value::number(count as f64, if count.abs() == 1 { " workday" } else { " workdays" })
            }
            Some(SpanUnit::Length(unit)) => {
                let length = unit.between(from.when, to.when, cal);
                unit.value(if whole { length.trunc() } else { length })
            }
        };
        self.answer(&badges.0, &badges.1, value)
    }

    /// `now to unix`, `unix 1700000000`, `2026-07-24T00:18:00Z to iso`.
    fn stamp(&self) -> Option<Answer> {
        let cal = self.cal;
        let query = match self.query {
            "current timestamp" | "current unix timestamp" | "new timestamp" => "now to unix",
            query => query,
        };
        let shift = |phrase| {
            let (term, sign, rest) = split_term(phrase);
            let moment = moment(term, cal, Near::Any)?;
            sign.map_or(Some(moment), |sign| shifted(moment, sign, rest, cal))
        };
        let date = words::t("Date");
        if let Some((phrase, target)) = query.rsplit_once(" to ") {
            let scale = match target {
                "iso" | "iso8601" => {
                    let text = cal.text(shift(phrase)?.when, "yyyy-MM-dd'T'HH:mm:ssxxx");
                    return self.answer(date, "ISO 8601", Value::text(text));
                }
                "unix" | "timestamp" | "unix timestamp" | "unix s" | "unix seconds" => 1.0,
                "unix ms" | "unix milliseconds" | "timestamp ms" | "timestamp milliseconds" => 1000.0,
                _ => 0.0,
            };
            if scale > 0.0 {
                // A little below a whole number is that number.
                let stamp = shift(phrase)?.when * scale;
                let whole = if (stamp - stamp.round()).abs() <= 2.4e-7 * scale {
                    stamp.round()
                } else {
                    stamp.floor()
                };
                let text = (whole as i64).to_string();
                let badge = words::t(if scale == 1.0 { "Unix Seconds" } else { "Unix Milliseconds" });
                return self.answer(date, badge, Value { shown: write::commas(&text), copied: text });
            }
        }
        let source = match query.strip_suffix(" to date") {
            // From the year 5138 on, a number is of milliseconds.
            Some(number) => match number.parse::<f64>() {
                Ok(n) => format!("unix {number}{}", if n.abs() >= 1e11 { " ms" } else { "" }),
                Err(_) => number.to_owned(),
            },
            None => query.to_owned(),
        };
        iso(&source).or_else(|| epoch(&source))?;
        self.moment(&source)
    }
}

/// `text` split at `by`, which it has once.
fn halves<'t>(text: &'t str, by: &str) -> Option<(&'t str, &'t str)> {
    text.split_once(by).filter(|(_, rest)| !rest.contains(by))
}

/// Up to the next plus or minus with blanks around it; that sign; what follows.
fn split_term(text: &str) -> (&str, Option<char>, &str) {
    let signs = [" + ", " - "].into_iter().filter_map(|sign| Some((text.find(sign)?, sign)));
    match signs.min() {
        Some((at, sign)) => (&text[..at], sign.chars().nth(1), &text[at + 3..]),
        None => (text, None, ""),
    }
}

/// The two ends of a span, and whether the last day counts. After a unit it needs `between` or
/// `from`: `days march 5` is none.
fn ends(phrase: &str, leads: bool) -> Option<(&str, &str, bool)> {
    let to = |text, inclusive| {
        let by = if inclusive { " through " } else { " to " };
        halves(text, by).map(|(first, last)| (first, last, inclusive))
    };
    let between = phrase.strip_prefix("between ").and_then(|rest| halves(rest, " and "));
    if let Some((first, last)) = between {
        return Some((first, last, false));
    }
    if let Some(rest) = phrase.strip_prefix("from ")
        && let Some(found) = to(rest, false).or_else(|| to(rest, true))
    {
        return Some(found);
    }
    if leads { None } else { to(phrase, true).or_else(|| to(phrase, false)) }
}

fn is_clock(phrase: &str) -> bool {
    match atoms(phrase)[..] {
        [one] => matches!(one, "noon" | "midnight") || one.contains(':') && clock(one).is_some(),
        [one, "am" | "pm"] => clock(one).is_some(),
        _ => false,
    }
}

/// Elapsed time when one of them has a clock, else days.
fn difference(from: Moment, to: Moment, cal: &Calendar) -> Value {
    if from.timed || to.timed {
        return Value::text(write::span(to.when - from.when));
    }
    let days = cal.day(to.when) - cal.day(from.when);
    Value::text(format!("{days} {}", if days.abs() == 1 { "day" } else { "days" }))
}

// --- durations --------------------------------------------------------------------------------

/// A unit that times are measured in.
#[derive(Clone, Copy)]
struct Length {
    seconds: f64,
    name: &'static str,
}

impl Length {
    /// By the last word of `phrase`.
    fn named(phrase: &str) -> Option<Length> {
        let (seconds, name) = match phrase.split(' ').rfind(|word| !word.is_empty())? {
            "s" | "sec" | "secs" | "second" | "seconds" => (1.0, "second"),
            "min" | "mins" | "minute" | "minutes" => (60.0, "minute"),
            "h" | "hr" | "hrs" | "hour" | "hours" => (3600.0, "hour"),
            "d" | "day" | "days" => (86400.0, "day"),
            "wk" | "week" | "weeks" => (604800.0, "week"),
            _ => return None,
        };
        Some(Length { seconds, name })
    }

    fn is_timed(self) -> bool {
        self.seconds < 86400.0
    }

    /// Days are counted, what is shorter is measured.
    fn between(self, start: f64, end: f64, cal: &Calendar) -> f64 {
        if self.is_timed() {
            return (end - start) / self.seconds;
        }
        (cal.day(end) - cal.day(start)) as f64 / (self.seconds / 86400.0)
    }

    fn value(self, n: f64) -> Value {
        Value::number(n, &format!(" {}{}", self.name, if n.abs() == 1.0 { "" } else { "s" }))
    }
}

enum SpanUnit {
    Length(Length),
    Workdays,
}

impl SpanUnit {
    fn named(name: &str) -> Option<SpanUnit> {
        if is_workdays(&name.replace(' ', "")) {
            return Some(SpanUnit::Workdays);
        }
        if name.contains(' ') { None } else { Length::named(name).map(SpanUnit::Length) }
    }
}

fn is_workdays(name: &str) -> bool {
    let day = name.strip_suffix('s').unwrap_or(name);
    matches!(day, "businessday" | "workday" | "workingday" | "weekday")
}

#[derive(Clone, Copy)]
struct Duration {
    count: i64,
    step: Step,
    /// Without the weekends.
    workdays: bool,
}

/// `2 weeks 3 days`.
fn durations(phrase: &str) -> Option<Vec<Duration>> {
    let atoms = atoms(phrase);
    let mut found = Vec::new();
    let mut rest = &atoms[..];
    while let [n, name, after @ ..] = rest {
        let n: f64 = n.parse().ok()?;
        rest = after;
        let mut workdays = is_workdays(name);
        if let [second, after @ ..] = rest
            && is_workdays(&format!("{name}{second}"))
        {
            (workdays, rest) = (true, after);
        }
        let (step, count) = match *name {
            _ if workdays => (Step::Day, n),
            "mo" | "month" | "months" => (Step::Month, n),
            "yr" | "year" | "years" => (Step::Year, n),
            name => {
                let unit = Length::named(name)?;
                if unit.is_timed() {
                    (Step::Second, n * unit.seconds)
                } else if n.round() == n {
                    (Step::Day, n * (unit.seconds / 86400.0))
                } else {
                    return None;
                }
            }
        };
        if count.round() != count || count.abs() > 9.2e18 {
            return None;
        }
        // Before the first day that systems can tell all are the same.
        found.push(Duration { count: count.clamp(-1e15, 1e15) as i64, step, workdays });
    }
    (rest.is_empty() && !found.is_empty()).then_some(found)
}

/// `moment` and all the terms of `tail`; `None` when one of them is no duration.
fn shifted(mut moment: Moment, mut sign: char, tail: &str, cal: &Calendar) -> Option<Moment> {
    let mut rest = tail;
    loop {
        let (term, next, after) = split_term(rest);
        moment = shift(moment, term, sign, cal)?;
        let Some(next) = next else { return Some(moment) };
        (sign, rest) = (next, after);
    }
}

/// One term; a number alone is of hours or of days.
fn shift(mut moment: Moment, term: &str, sign: char, cal: &Calendar) -> Option<Moment> {
    let term = term.trim();
    let durations = if term.parse::<f64>().is_ok() {
        durations(&format!("{term} {}", if moment.timed { "hours" } else { "days" }))
    } else {
        durations(term)
    };
    for duration in durations? {
        let count = if sign == '-' { -duration.count } else { duration.count };
        moment.when = if duration.workdays {
            let day = cal.day(moment.when);
            cal.add(moment.when, Step::Day, add_workdays(day, count)? - day)
        } else {
            cal.add(moment.when, duration.step, count)
        };
        moment.timed |= duration.step == Step::Second;
        if cal.year(moment.when) > 9999 {
            return None;
        }
    }
    Some(moment)
}

/// Whole weeks at once; from a weekend on, the next day of work is the first.
fn add_workdays(mut day: i64, count: i64) -> Option<i64> {
    let (step, mut rest) = (count.signum(), count.abs());
    if rest > 10_000 {
        return None;
    }
    let work = |day: &mut i64, rest: &mut i64| {
        *day += step;
        *rest -= i64::from(!is_weekend(*day));
    };
    while rest > 0 && is_weekend(day) {
        work(&mut day, &mut rest);
    }
    day += rest / 5 * 7 * step;
    rest %= 5;
    while rest > 0 {
        work(&mut day, &mut rest);
    }
    Some(day)
}

/// Of the days from `start` to before `end`.
pub fn workdays(start: i64, end: i64) -> Option<i64> {
    let (first, length) = (start.min(end), (end - start).abs());
    if length > 10_000 {
        return None;
    }
    let rest = first + length / 7 * 7;
    let days = length / 7 * 5 + (rest..first + length).filter(|&day| !is_weekend(day)).count() as i64;
    Some(if start <= end { days } else { -days })
}

// --- moments ----------------------------------------------------------------------------------

/// The day a phrase names, the nearest one.
pub fn day(phrase: &str, cal: &Calendar) -> Option<f64> {
    moment(phrase, cal, Near::Any).map(|moment| moment.when)
}

/// A day with a clock.
pub fn time(phrase: &str, cal: &Calendar) -> Option<f64> {
    moment(phrase, cal, Near::Any).filter(|moment| moment.timed).map(|moment| moment.when)
}

fn moment(phrase: &str, cal: &Calendar, near: Near) -> Option<Moment> {
    if let Some(when) = iso(phrase).or_else(|| epoch(phrase)) {
        // Foundation counts from 2001, which leaves a fraction fewer digits.
        const YEAR_2001: f64 = 978_307_200.0;
        return Some(Moment { when: when - YEAR_2001 + YEAR_2001, timed: true });
    }
    let on = |day: i64| Moment { when: cal.start(day), timed: false };
    if let Some((year, months, after)) = edge(phrase) {
        let (this, month, _) = dated(cal.today());
        let first = number(this, if year { 1 } else { month }, 1)?;
        return Some(on(calendar::later(first, months) - i64::from(after)));
    }
    let name = without_apostrophes(phrase);
    if holidays::is_holiday(&name) {
        let year = dated(cal.today()).0;
        let day = holidays::date(&name, year)?;
        return Some(on(match near {
            Near::Next if day < cal.today() => holidays::date(&name, year + 1)?,
            Near::Last if day > cal.today() => holidays::date(&name, year - 1)?,
            _ => day,
        }));
    }
    if let Some((holiday, year)) = holiday_of_year(&name) {
        return holidays::date(holiday, year).map(on);
    }
    if let Some((day, time)) = phrase.split_once(" at ") {
        return at_time(day, time, cal, near);
    }
    match atoms(phrase)[..] {
        [one] => single(one, cal, near),
        [a, b] => pair(a, b, cal, near),
        [a, b, year] => {
            let (month, day) = month_and_day(a, b)?;
            number(full_year(year.parse().ok()?), month, day).map(on)
        }
        _ => None,
    }
}

/// `monday at 9am`: the next one that is still to come.
fn at_time(phrase: &str, time: &str, cal: &Calendar, near: Near) -> Option<Moment> {
    let atoms = atoms(phrase);
    let recurs = day_of_week(phrase).is_some()
        || month(phrase).is_some()
        || holidays::is_holiday(&without_apostrophes(phrase))
        || atoms.len() == 2 && names_day(phrase)
        || atoms.len() == 1 && phrase.split('/').filter(|part| !part.is_empty()).count() == 2;
    let recurs = recurs && near != Near::Any;
    let time = clock_with_meridiem(time)?;
    let day = moment(phrase, cal, if recurs { Near::Next } else { near })?;
    let mut day = cal.day(day.when);
    if recurs {
        let when = cal.time(day, time);
        let next = near == Near::Next;
        if if next { when <= cal.now } else { when > cal.now } {
            let now = cal.add(cal.now, Step::Day, if next { 1 } else { -1 });
            day = cal.day(moment(phrase, &Calendar { now, ..cal.clone() }, near)?.when);
        }
    }
    let when = cal.time(day, time);
    let (hour, minute, _) = cal.clock(when);
    // Before there were zones, clocks went by the sun, and not in whole minutes. The system then
    // finds the hours only.
    let found = minute == 0 || cal.ahead(when) % 60.0 == 0.0;
    (cal.day(when) == day && (hour, minute) == time && found).then_some(Moment { when, timed: true })
}

fn single(atom: &str, cal: &Calendar, near: Near) -> Option<Moment> {
    let on = |day: i64| Some(Moment { when: cal.start(day), timed: false });
    match atom {
        "now" => return Some(Moment { when: cal.now, timed: true }),
        "today" => return on(cal.today()),
        "tomorrow" => return on(cal.today() + 1),
        "yesterday" => return on(cal.today() - 1),
        "noon" => return time_near((12, 0), cal, near),
        "midnight" => return time_near((0, 0), cal, near),
        _ => {}
    }
    if let Some(weekday) = day_of_week(atom) {
        return on(if near == Near::Last { last(weekday, cal) } else { this(weekday, cal) });
    }
    if let Some(month) = month(atom) {
        return month_day(month, 1, cal, near);
    }
    if atom.contains(':') {
        return time_near(clock(atom)?, cal, near);
    }
    let by = ['-', '/'].into_iter().find(|&by| atom.contains(by)).unwrap_or('.');
    let parts: Vec<&str> = atom.split(by).filter(|part| !part.is_empty()).collect();
    let numbers = parts.iter().map(|part| part.parse().ok()).collect::<Option<Vec<i64>>>()?;
    let day = match (by, &numbers[..]) {
        ('/', &[month, day]) => return month_day(month, day, cal, near),
        ('/', &[month, day, year]) => number(full_year(year), month, day),
        ('-', &[year, month, day]) if year > 31 => number(year, month, day),
        ('.', &[day, month, year]) if matches!(parts[2].len(), 2 | 4) => {
            number(full_year(year), month, day)
        }
        _ => None,
    };
    on(day?)
}

fn pair(a: &str, b: &str, cal: &Calendar, near: Near) -> Option<Moment> {
    if let Some((month, day)) = month_and_day(a, b) {
        return month_day(month, day, cal, near);
    }
    if let Some(pm) = afternoon(b)
        && let Some(time) = clock(a)
    {
        return time_near(of_half_day(time, pm)?, cal, near);
    }
    let on = |day: i64| Some(Moment { when: cal.start(day), timed: false });
    let sign = match a {
        "this" => 0,
        "next" => 1,
        "last" => -1,
        _ => return None,
    };
    if let Some(weekday) = day_of_week(b) {
        let day = this(weekday, cal);
        return on(match sign {
            1 if day == cal.today() => day + 7,
            -1 => last(weekday, cal),
            _ => day,
        });
    }
    if let Some(month) = month(b) {
        return month_day(month, 1, cal, [Near::Last, Near::Any, Near::Next][(sign + 1) as usize]);
    }
    let today = cal.today();
    match b {
        _ if sign == 0 => None,
        "week" => on(today + 7 * sign),
        "month" => on(calendar::later(today, sign)),
        "year" => on(calendar::later(today, 12 * sign)),
        _ => None,
    }
}

/// The next such day of the week, today included.
fn this(weekday: i64, cal: &Calendar) -> i64 {
    let today = cal.today();
    today + (weekday - calendar::weekday(today)).rem_euclid(7)
}

/// The last one before today.
fn last(weekday: i64, cal: &Calendar) -> i64 {
    this(weekday, cal) - 7
}

fn time_near((hour, minute): (i64, i64), cal: &Calendar, near: Near) -> Option<Moment> {
    if !(0..24).contains(&hour) || !(0..60).contains(&minute) {
        return None;
    }
    let when = cal.time(cal.today(), (hour, minute));
    let days = match near {
        Near::Next if when <= cal.now => 1,
        Near::Last if when > cal.now => -1,
        _ => 0,
    };
    let when = if days == 0 { when } else { cal.add(when, Step::Day, days) };
    Some(Moment { when, timed: true })
}

/// That day this year; a year off when `near` asks for one on the other side of today.
fn month_day(month: i64, day: i64, cal: &Calendar, near: Near) -> Option<Moment> {
    let today = cal.today();
    let year = dated(today).0;
    let this = number(year, month, day)?;
    let day = match near {
        Near::Next if this < today => number(year + 1, month, day)?,
        Near::Last if this > today => number(year - 1, month, day)?,
        _ => this,
    };
    Some(Moment { when: cal.start(day), timed: false })
}

/// `29.10` and `29/10` after `until`, where no number has decimals.
fn day_and_month(phrase: &str, cal: &Calendar, near: Near) -> Option<Moment> {
    let text = phrase.strip_suffix('.').unwrap_or(phrase);
    let (day, month) = halves(text, if text.contains('/') { "/" } else { "." })?;
    if !(1..=2).contains(&day.len()) || !(1..=2).contains(&month.len()) {
        return None;
    }
    month_day(month.parse().ok()?, day.parse().ok()?, cal, near)
}

/// `end of month`, `start of next year`: whether it is of a year, how many months later that starts
/// than this one, and whether the day before is meant.
fn edge(phrase: &str) -> Option<(bool, i64, bool)> {
    let end = phrase.starts_with("end ");
    if !end && !phrase.starts_with("start ") && !phrase.starts_with("beginning ") {
        return None;
    }
    let words: Vec<&str> = phrase.split(' ').filter(|word| !matches!(*word, "" | "the")).collect();
    let (which, period) = match words[..] {
        [_, "of", period] => ("this", period),
        [_, "of", which, period] => (which, period),
        _ => return None,
    };
    let after = match which {
        "next" => 1,
        "last" => -1,
        "this" => 0,
        _ => return None,
    };
    let months = match period {
        "month" => 1,
        "year" => 12,
        _ => return None,
    };
    Some((months == 12, (after + i64::from(end)) * months, end))
}

/// `easter 2027`.
fn holiday_of_year(phrase: &str) -> Option<(&str, i64)> {
    let (name, year) = phrase.rsplit_once(' ')?;
    let year = year.parse().ok().filter(|year| (1000..=9999).contains(year))?;
    holidays::is_holiday(name).then_some((name, year))
}

// --- parts of a phrase ------------------------------------------------------------------------

/// Runs of letters and of digits; `:`, `/`, `-` and `.` go with digits. `the 29th of october` is
/// `29 october`.
fn atoms(text: &str) -> Vec<&str> {
    let mut atoms = Vec::new();
    for word in text.split(' ') {
        let mut start = 0;
        let mut digits = false;
        for (at, c) in word.char_indices() {
            let number = !c.is_alphabetic() && (c.is_numeric() || matches!(c, ':' | '/' | '-' | '.'));
            if at == start {
                digits = number;
            } else if if digits { c.is_alphabetic() } else { number } {
                atoms.push(&word[start..at]);
                (start, digits) = (at, number);
            }
        }
        if start < word.len() {
            atoms.push(&word[start..]);
        }
    }
    let mut kept: Vec<&str> = Vec::with_capacity(atoms.len());
    for (at, &atom) in atoms.iter().enumerate() {
        let next = atoms.get(at + 1);
        let after_day = kept.last().is_some_and(|last| last.chars().all(char::is_numeric));
        let says_nothing = after_day && matches!(atom, "st" | "nd" | "rd" | "th")
            || after_day && atom == "of" && next.is_some_and(|next| month(next).is_some())
            || atom == "the" && next.is_some_and(|next| next.starts_with(char::is_numeric));
        if !says_nothing {
            kept.push(atom);
        }
    }
    kept
}

/// With the dot that some write: `28. aug`.
fn ordinal(atom: &str) -> Option<i64> {
    atom.strip_suffix('.').unwrap_or(atom).parse().ok()
}

fn month_and_day(a: &str, b: &str) -> Option<(i64, i64)> {
    let of = |name, day| Some((month(name)?, ordinal(day)?));
    of(b, a).or_else(|| of(a, b))
}

/// Whether it is a day of a month, which no search looks like.
fn names_day(phrase: &str) -> bool {
    let atoms = atoms(phrase);
    if !matches!(atoms.len(), 2 | 3) {
        return is_dotted(&atoms);
    }
    let months = atoms.iter().filter(|atom| month(atom).is_some()).count();
    let days = atoms.iter().filter(|atom| ordinal(atom).is_some()).count();
    months == 1 && days == atoms.len() - 1
}

/// `25.8.27`.
fn is_dotted(atoms: &[&str]) -> bool {
    let [atom] = atoms else { return false };
    let parts: Vec<&str> = atom.split('.').collect();
    parts.len() == 3
        && matches!(parts[2].len(), 2 | 4)
        && parts.iter().all(|part| part.parse::<i64>().is_ok())
}

/// `14:30` or `14`.
fn clock(atom: &str) -> Option<(i64, i64)> {
    let Some((hour, minute)) = atom.split_once(':') else { return Some((atom.parse().ok()?, 0)) };
    let minute = minute.parse().ok().filter(|minute| (0..60).contains(minute))?;
    Some((hour.parse().ok()?, minute))
}

fn afternoon(word: &str) -> Option<bool> {
    match word {
        "am" => Some(false),
        "pm" => Some(true),
        _ => None,
    }
}

/// The hour of a day of 24.
pub fn of_half_day((hour, minute): (i64, i64), afternoon: bool) -> Option<(i64, i64)> {
    (1..=12).contains(&hour).then_some((hour % 12 + if afternoon { 12 } else { 0 }, minute))
}

/// `9am`, `5:30pm`, `14:00`, `noon`.
fn clock_with_meridiem(text: &str) -> Option<(i64, i64)> {
    match text {
        "noon" => return Some((12, 0)),
        "midnight" => return Some((0, 0)),
        _ => {}
    }
    let half = text.len().checked_sub(2).and_then(|at| Some((text.get(..at)?, afternoon(&text[at..])?)));
    match half {
        Some((time, pm)) => of_half_day(clock(time.trim())?, pm),
        None => clock(text.trim()).filter(|time| (0..24).contains(&time.0)),
    }
}

/// As date pickers read two digits.
fn full_year(year: i64) -> i64 {
    match year {
        100.. => year,
        ..=68 => 2000 + year,
        _ => 1900 + year,
    }
}

// --- stamps -----------------------------------------------------------------------------------

fn looks_like_iso(text: &str) -> bool {
    text.len() >= 20 && matches!(text.as_bytes()[10], b'T' | b't')
}

/// `2026-07-24T00:18:00Z`, `2026-07-24t00:18:00.5+02:00`.
fn iso(text: &str) -> Option<f64> {
    if !looks_like_iso(text) || !text.is_ascii() {
        return None;
    }
    // Digits at their places, with the signs between.
    let read = |from: usize, shape: &str| -> Option<Vec<i64>> {
        let part = text.get(from..from + shape.len())?;
        let fits =
            |(a, b): (u8, u8)| if b == b'0' { a.is_ascii_digit() } else { a.eq_ignore_ascii_case(&b) };
        part.bytes().zip(shape.bytes()).all(fits).then_some(())?;
        part.split(|c: char| !c.is_ascii_digit()).map(|n| n.parse().ok()).collect()
    };
    let [year, month, day, hour, minute, second] = read(0, "0000-00-00t00:00:00")?[..] else {
        return None;
    };
    if !(1..=9999).contains(&year) || hour > 23 || minute > 59 || second > 59 {
        return None;
    }
    let rest = &text[19..];
    let digits =
        rest.strip_prefix('.').map_or(0, |rest| rest.bytes().take_while(u8::is_ascii_digit).count());
    let (fraction, zone) = rest.split_at(if digits > 0 { digits + 1 } else { 0 });
    if digits > 9 {
        return None;
    }
    let ahead = match zone.as_bytes()[..] {
        [b'z' | b'Z'] => 0,
        [sign @ (b'+' | b'-'), ..] if zone.len() == 6 => {
            let [hours, minutes] = read(text.len() - 5, "00:00")?[..] else { return None };
            if hours > 23 || minutes > 59 {
                return None;
            }
            (hours * 3600 + minutes * 60) * if sign == b'-' { -1 } else { 1 }
        }
        _ => return None,
    };
    let seconds = number(year, month, day)? * 86400 + hour * 3600 + minute * 60 + second - ahead;
    Some(seconds as f64 + fraction.parse().unwrap_or(0.0))
}

/// `unix 1700000000`, `1700000000000 timestamp ms`.
fn epoch(text: &str) -> Option<f64> {
    if !text.contains("unix") && !text.contains("timestamp") {
        return None;
    }
    let words: Vec<&str> = text.split(' ').filter(|word| !word.is_empty()).collect();
    let (number, scale) = match words[..] {
        ["unix" | "timestamp", n] | [n, "unix" | "timestamp"] => (n, 1.0),
        ["unix" | "timestamp", n, unit] | [n, "unix" | "timestamp", unit] => match unit {
            "ms" | "milliseconds" => (n, 1000.0),
            "s" | "seconds" => (n, 1.0),
            _ => return None,
        },
        _ => return None,
    };
    let seconds = number.parse::<f64>().ok()? / scale;
    // The years 1 to 9999.
    (-62_135_596_800.0..253_402_300_800.0).contains(&seconds).then_some(seconds)
}

// --- texts ------------------------------------------------------------------------------------

fn with_time(cal: &Calendar, day: String, moment: Moment) -> String {
    if moment.timed { words::tf("%@ at %@", &[&day, &cal.clock_text(moment.when, true)]) } else { day }
}

fn moment_text(cal: &Calendar, moment: Moment) -> String {
    with_time(cal, cal.date_text(moment.when), moment)
}
