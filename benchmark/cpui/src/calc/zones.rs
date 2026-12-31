//! Clocks elsewhere: `time in tokyo`, `5pm london in sf`, `9am-5pm et in cet`, `diff paris`.

use super::calendar::{Calendar, Step};
use super::table::PLACES;
use super::{Answer, Value, dates};
use crate::{mac, words};

/// Enough for a sentence.
const LONGEST: usize = 128;

pub fn evaluate(raw: &str, cal: &Calendar) -> Option<Answer> {
    if raw.chars().count() > LONGEST || !raw.contains(char::is_whitespace) {
        return None;
    }
    let lower = raw.to_lowercase();
    let words: Vec<&str> = lower.split_whitespace().collect();
    let filled = without_fillers(&words);
    if filled.len() != words.len() {
        return evaluate(&filled.join(" "), cal);
    }
    if let Some(query) = when_query(&words).or_else(|| time_query(&words)) {
        return evaluate(&query, cal);
    }
    if let Some(answer) = date(&words, cal) {
        return Some(answer);
    }
    if lower.contains(',')
        && let Some(answer) = several(&lower, cal)
    {
        return Some(answer);
    }
    if hints_at_clock(&lower)
        && let Some(answer) = range(&words, cal).or_else(|| dated(&lower, cal))
    {
        return Some(answer);
    }
    let joins = |word: &&str| matches!(*word, "in" | "to" | "at" | "diff" | "difference");
    if words.len() < 2
        || !words.iter().any(joins) && clock(words[0]).is_none() && clock(&words[..2].concat()).is_none()
        // The last word tells it from `10 km to mi`.
        || !ends_query(words[words.len() - 1])
    {
        return None;
    }
    difference(&words, cal).or_else(|| elsewhere(&lower, cal))
}

/// A time in one zone as it is in another; `+ 2h` at the end is later.
fn elsewhere(query: &str, cal: &Calendar) -> Option<Answer> {
    let (query, offset) = split_offset(query);
    let mut words: Vec<&str> = query.split_whitespace().collect();
    if words.len() < 2 {
        return None;
    }
    let home = cal.zone.to_string();
    let (source, target, ahead) =
        match words.iter().rposition(|word| matches!(*word, "in" | "to" | "at")) {
            Some(at) => {
                let place = &words[at + 1..];
                // `time in 4 hours` is here.
                let (target, ahead) = match zone(place) {
                    Some(zone) => (zone, None),
                    None => (home, Some(duration(&place.concat(), false)?)),
                };
                (moment(&words[..at], ahead.is_none(), cal)?, target, ahead)
            }
            None => {
                let first = [words[0], words[1]].concat();
                if matches!(words[1], "am" | "pm") {
                    words.remove(1);
                    words[0] = &first;
                }
                clock(words[0])?;
                zone(&words[1..])?;
                (moment(&words, true, cal)?, home, None)
            }
        };
    let (when, zone) = source;
    let when = when + ahead.unwrap_or_default() + offset.unwrap_or_default();
    let (here, there) = (cal.over(&zone), cal.over(&target));
    let time = there.clock_text(when, false);
    let shown = time.clone() + &day_note(when, &here, &there);
    let value = Value { shown, copied: time };
    Some(Answer::new(here.clock_text(when, false), &label(&zone), &label(&target), value))
}

/// `now`, or a clock, and the zone it is in, which is here when none is named.
fn moment(words: &[&str], joined: bool, cal: &Calendar) -> Option<(f64, String)> {
    let says = |word: &&str| !matches!(*word, "what" | "whats" | "the" | "is" | "it" | "current");
    let mut words: Vec<&str> = words.iter().copied().filter(says).collect();
    // `time in 4 hours in sf`.
    let mut ahead = 0.0;
    if let Some(at) = words.iter().rposition(|word| matches!(*word, "in" | "at"))
        && let Some(seconds) = duration(&words[at + 1..].concat(), false)
    {
        ahead = seconds;
        words.truncate(at);
    }
    let (head, mut rest) = words.split_first()?;
    let mut head = (*head).to_owned();
    if let Some((half @ (&"am" | &"pm"), after)) = rest.split_first() {
        if head.ends_with("am") || head.ends_with("pm") {
            return None;
        }
        head += half;
        rest = after;
    }
    let time = match &*head {
        "time" | "now" | "clock" => None,
        head => Some(clock(head)?),
    };
    if joined && let Some((&("in" | "at"), after)) = rest.split_first() {
        if after.is_empty() {
            return None;
        }
        rest = after;
    }
    let zone = if rest.is_empty() { cal.zone.to_string() } else { zone(rest)? };
    let when = match time {
        None => cal.now,
        Some(time) => {
            let there = cal.over(&zone);
            let when = there.time(there.today(), time);
            shows(&there, when, time).then_some(when)?
        }
    };
    Some((when + ahead, zone))
}

/// Whether it is that time then: some are skipped when clocks are put forward.
fn shows(cal: &Calendar, when: f64, time: (i64, i64)) -> bool {
    let (hour, minute, _) = cal.clock(when);
    (hour, minute) == time
}

// --- questions --------------------------------------------------------------------------------

/// `local time now in tokyo` is `time in tokyo`.
fn without_fillers<'w>(words: &[&'w str]) -> Vec<&'w str> {
    let mut words = words.to_vec();
    if words.len() > 2 {
        if words.starts_with(&["local", "time"]) {
            words.remove(0);
        } else if words.ends_with(&["local", "time"]) {
            words.remove(words.len() - 2);
        }
    }
    if words.len() > 2 && words[0] == "time" {
        if words[1] == "now" {
            words.remove(1);
        } else if words.ends_with(&["now"]) {
            words.pop();
        }
    }
    words
}

/// `time in tokyo when it's 5pm in london` is `5pm london in tokyo`.
fn when_query(words: &[&str]) -> Option<String> {
    let when = words.iter().position(|&word| word == "when")?;
    let says = |word: &&str| !matches!(*word, "what" | "whats" | "is" | "it" | "its" | "it's" | "it’s");
    let asked: Vec<&str> = words[..when].iter().copied().filter(says).collect();
    let place = asked.strip_prefix(&["time"])?;
    let place = place.strip_prefix(&["in"]).or_else(|| place.strip_prefix(&["at"])).unwrap_or(place);
    let given = words[when + 1..].iter().copied().filter(says);
    let given: Vec<&str> = given.filter(|word| !matches!(*word, "in" | "at")).collect();
    (given.len() >= 2 && zone(place).is_some())
        .then(|| format!("{} in {}", given.join(" "), place.join(" ")))
}

/// `tokyo time`, `timezone in tokyo`, `tokyo time to paris`, in the words of the others.
fn time_query(words: &[&str]) -> Option<String> {
    let place = match words {
        ["timezone", "in", place @ ..] | ["time" | "timezone", place @ ..] => place,
        _ => &[],
    };
    if zone(place).is_some() {
        return Some(format!("time in {}", place.join(" ")));
    }
    let to = words.iter().position(|&word| word == "to");
    let (place, target) = to.map_or((words, None), |to| (&words[..to], Some(&words[to + 1..])));
    let ([place @ .., "time", "zone"] | [place @ .., "time" | "timezone"]) = place else { return None };
    zone(place)?;
    let place = place.join(" ");
    let Some(target) = target else { return Some(format!("time in {place}")) };
    zone(target)?;
    Some(format!("time {place} to {}", target.join(" ")))
}

/// `date in tokyo`.
fn date(words: &[&str], cal: &Calendar) -> Option<Answer> {
    let (["date", "in" | "at", place @ ..] | ["date", place @ ..] | [place @ .., "date"]) = words else {
        return None;
    };
    let zone = zone(place)?;
    let text = cal.over(&zone).text(cal.now, "EEEE, d MMMM");
    Some(Answer::new(words.join(" "), words::t("Date"), &label(&zone), Value::text(text)))
}

/// `diff paris` from here, `time difference between london and tokyo`.
fn difference(words: &[&str], cal: &Calendar) -> Option<Answer> {
    let words = words.strip_prefix(&["time"]).unwrap_or(words);
    let (["diff" | "difference", "between", places @ ..] | ["diff" | "difference", places @ ..]) = words
    else {
        return None;
    };
    let (home, target) = pair(places).or_else(|| Some((cal.zone.to_string(), zone(places)?)))?;
    let (here, there) = (cal.over(&home), cal.over(&target));
    let minutes = (there.ahead(cal.now) - here.ahead(cal.now)) as i64 / 60;
    let sign = if minutes < 0 { '-' } else { '+' };
    let mut text = format!("{sign}{}h", minutes.abs() / 60);
    if minutes % 60 != 0 {
        text += &format!(" {}m", minutes.abs() % 60);
    }
    let shown = format!("{} ({text})", there.clock_text(cal.now, false));
    let value = Value { shown, copied: text };
    let expression = here.clock_text(cal.now, false);
    Some(Answer::new(expression, &label(&home), &label(&target), value))
}

/// Two places with `and` between them, or nothing.
fn pair(words: &[&str]) -> Option<(String, String)> {
    if let Some(at) = words.iter().position(|word| matches!(*word, "and" | "&")) {
        return Some((zone(&words[..at])?, zone(&words[at + 1..])?));
    }
    (1..words.len()).find_map(|at| Some((zone(&words[..at])?, zone(&words[at..])?)))
}

/// `1pm et in london, tokyo, sydney`.
fn several(query: &str, cal: &Calendar) -> Option<Answer> {
    let at = query.rfind(" in ").max(query.rfind(" to "))?;
    let places = query[at + 4..].replace(" and ", ",");
    let places: Vec<&str> = places.split(',').filter(|place| !place.is_empty()).map(str::trim).collect();
    if !(2..=6).contains(&places.len()) || places.contains(&"") {
        return None;
    }
    let one = |place: &&str| evaluate(&format!("{} in {place}", &query[..at]), cal);
    let answers = places.iter().map(one).collect::<Option<Vec<Answer>>>()?;
    let mut value = Value::default();
    let mut target = String::new();
    for answer in &answers {
        let one = answer.value.as_ref().ok()?;
        let (dot, comma) = if target.is_empty() { ("", "") } else { (" · ", ", ") };
        value.shown += &format!("{dot}{}", one.shown);
        value.copied += &format!("{comma}{} {}", answer.target, one.copied);
        target += &format!("{dot}{}", answer.target);
    }
    Some(Answer { target, value: Ok(value), ..answers.into_iter().next()? })
}

// --- days and spans ---------------------------------------------------------------------------

/// Whether there is a colon, or `am` or `pm` after a digit or a blank.
fn hints_at_clock(text: &str) -> bool {
    let bytes = text.as_bytes();
    bytes.contains(&b':')
        || bytes
            .windows(3)
            .any(|w| (w[0].is_ascii_digit() || w[0] == b' ') && matches!(&w[1..], b"am" | b"pm"))
}

/// `oct 28 at 1pm et`, `tomorrow 3pm pst in tokyo`: a day and a clock in one zone.
fn dated(query: &str, cal: &Calendar) -> Option<Answer> {
    let (query, offset) = split_offset(query);
    let words: Vec<&str> = query.split_whitespace().collect();
    if words.len() < 3 {
        return None;
    }
    let (head, target) = split_target(&words, cal);
    let words = joined_clocks(head);
    if words.len() < 3 || !words.iter().any(|word| clock(word).is_some()) {
        return None;
    }
    let there = cal.over(&target);
    without_zone(&words, 2, |zone, rest| {
        // The clock is last or first.
        let (time, day) = match rest {
            [day @ .., time] if clock(time).is_some() => (time, day),
            [time, day @ ..] if clock(time).is_some() => (time, day),
            _ => return None,
        };
        let here = cal.over(zone);
        let when =
            dates::time(&format!("{} at {time}", day.join(" ")), &here)? + offset.unwrap_or_default();
        let text = |cal: &Calendar| {
            words::tf("%@ at %@", &[&cal.date_text(when), &cal.clock_text(when, false)])
        };
        let value = Value::text(text(&there));
        Some(Answer::new(text(&here), &label(zone), &label(&target), value))
    })
}

/// `9am-5pm et in cet`, `9am to 5pm london in tokyo`, on a day that is named or today.
fn range(words: &[&str], cal: &Calendar) -> Option<Answer> {
    let words: Vec<&str> = words.iter().flat_map(|word| split_hyphen(word)).collect();
    if words.len() < 3 {
        return None;
    }
    let (head, target) = split_target(&words, cal);
    let mut words = joined_clocks(head);
    let is_span = |three: &[String]| {
        clock(&three[0]).is_some()
            && matches!(&*three[1], "-" | "to" | "until")
            && clock(&three[2]).is_some()
    };
    let start = words.windows(3).position(is_span)?;
    let span: Vec<String> = words.drain(start..start + 3).collect();
    let there = cal.over(&target);

    let answer = |zone: &str, day: &[String]| {
        if zone == target {
            return None;
        }
        let here = cal.over(zone);
        let on = if day.is_empty() { "today".to_owned() } else { day.join(" ") };
        let time = |clock: &str| dates::time(&format!("{on} at {clock}"), &here);
        let (from, mut to) = (time(&span[0])?, time(&span[2])?);
        if to <= from {
            to = here.add(to, Step::Day, 1);
            shows(&here, to, clock(&span[2])?).then_some(())?;
        }
        let text = |cal: &Calendar| {
            let lead = if day.is_empty() { String::new() } else { cal.date_text(from) + ", " };
            format!("{lead}{} – {}", cal.clock_text(from, false), cal.clock_text(to, false))
        };
        let copied = text(&there);
        let note = if day.is_empty() { day_note(from, &here, &there) } else { String::new() };
        let value = Value { shown: copied.clone() + &note, copied };
        Some(Answer::new(text(&here), &label(zone), &label(&target), value))
    };
    without_zone(&words, 0, answer).or_else(|| answer(&cal.zone, &words))
}

/// What is before `in tokyo` or `to tokyo`, and that zone; or all of it and the zone here.
fn split_target<'w, 't>(words: &'w [&'t str], cal: &Calendar) -> (&'w [&'t str], String) {
    let at = words.iter().rposition(|word| matches!(*word, "in" | "to")).filter(|&at| at > 0);
    match at.and_then(|at| Some((&words[..at], zone(&words[at + 1..])?))) {
        Some(found) => found,
        None => (words, cal.zone.to_string()),
    }
}

/// `1 pm` as one word, and without the `at` and `on` between a day and a clock.
fn joined_clocks(words: &[&str]) -> Vec<String> {
    let mut out: Vec<String> = Vec::with_capacity(words.len());
    for &word in words {
        if matches!(word, "am" | "pm")
            && let Some(last) = out.last_mut()
            && clock(last).is_some()
            && clock(&format!("{last}{word}")).is_some()
        {
            last.push_str(word);
        } else if !matches!(word, "at" | "on") {
            out.push(word.to_owned());
        }
    }
    out
}

/// `9am-5pm` in three; `2026-10-28` is one word.
fn split_hyphen(word: &str) -> Vec<&str> {
    let parts: Vec<&str> = word.split(['-', '–']).filter(|part| !part.is_empty()).collect();
    match parts[..] {
        [from, to] if clock(from).is_some() && clock(to).is_some() => vec![from, "-", to],
        _ => vec![word],
    }
}

/// The first answer to one of the zones in `words` and the words without it, of which `least` must
/// stay. Long names first, and the last ones.
fn without_zone(
    words: &[String],
    least: usize,
    answer: impl Fn(&str, &[String]) -> Option<Answer>,
) -> Option<Answer> {
    let most = words.len().saturating_sub(least).min(3);
    (1..=most).rev().find_map(|length| {
        (0..=words.len() - length).rev().find_map(|start| {
            let zone = zone(&words[start..start + length])?;
            answer(&zone, &[&words[..start], &words[start + length..]].concat())
        })
    })
}

// --- parts ------------------------------------------------------------------------------------

/// Splits `+ 2h` off the end.
fn split_offset(query: &str) -> (&str, Option<f64>) {
    let split = |sign, by| {
        let (rest, length) = query.rsplit_once(sign)?;
        Some((rest, Some(by * duration(length, true)?)))
    };
    split(" + ", 1.0).or_else(|| split(" - ", -1.0)).unwrap_or((query, None))
}

fn unit(name: &str) -> Option<f64> {
    Some(match name {
        "h" | "hr" | "hrs" | "hour" | "hours" => 3600.0,
        "m" | "min" | "mins" | "minute" | "minutes" => 60.0,
        "s" | "sec" | "secs" | "second" | "seconds" => 1.0,
        _ => return None,
    })
}

/// The seconds of `2h` or `90 min`; with `hours`, a number alone is of them.
fn duration(text: &str, hours: bool) -> Option<f64> {
    let text = text.replace(' ', "");
    let (count, name) = text.split_at(text.find(|c: char| !c.is_ascii_digit()).unwrap_or(text.len()));
    let count = count.parse::<u32>().ok().filter(|&count| count < 100_000)?;
    let seconds = if hours && name.is_empty() { 3600.0 } else { unit(name)? };
    Some(f64::from(count) * seconds)
}

/// Whether a query about zones may end so.
fn ends_query(word: &str) -> bool {
    let word = &*mac::fold(word);
    PLACES.ends(word) || offset(word).is_some() || unit(word).is_some() || duration(word, true).is_some()
}

/// `5pm`, `5:30am`, `17:30`. A number alone is a search.
fn clock(word: &str) -> Option<(i64, i64)> {
    // Of `5pmam`, which one gets on the way to `5pm`, it is the first.
    let morning = word.strip_suffix("am");
    let text = morning.unwrap_or(word);
    let afternoon = text.strip_suffix("pm");
    let text = afternoon.unwrap_or(text);
    // `5:` and `:5` are 5:00.
    let (hour, minute) =
        text.trim_start_matches(':').split_once(':').unwrap_or((text.trim_matches(':'), "0"));
    let minute = if minute.is_empty() { "0" } else { minute };
    let minute = minute.parse().ok().filter(|minute| (0..60).contains(minute))?;
    let hour = hour.parse().ok()?;
    if morning.or(afternoon).is_some() {
        return dates::of_half_day((hour, minute), afternoon.is_some());
    }
    (text.contains(':') && (0..24).contains(&hour)).then_some((hour, minute))
}

fn zone(words: &[impl AsRef<str>]) -> Option<String> {
    let name = match words {
        [] => return None,
        [one] => mac::fold(one.as_ref()),
        words => mac::fold(&words.iter().map(AsRef::as_ref).collect::<Vec<_>>().join(" ")),
    };
    let zone = match PLACES.find(&name) {
        Some(row) => PLACES.row(row).split('\t').next()?.to_owned(),
        None => offset(&name)?,
    };
    mac::ahead(&zone, 0.0).map(|_| zone)
}

/// `utc+5` and `gmt-5:30` as systems name them.
fn offset(name: &str) -> Option<String> {
    let rest = name.strip_prefix("utc").or_else(|| name.strip_prefix("gmt"))?;
    let sign = rest.chars().next().filter(|sign| matches!(sign, '+' | '-'))?;
    let (hours, minutes) = rest[1..].split_once(':').unwrap_or((&rest[1..], "00"));
    let number = |text: &str, most| {
        let digits = !text.is_empty() && text.bytes().all(|byte| byte.is_ascii_digit());
        text.parse::<u32>().ok().filter(|&n| digits && n <= most)
    };
    let (short, hours, minutes) =
        (hours.len() <= 2 && minutes.len() == 2, number(hours, 14)?, number(minutes, 59)?);
    short.then(|| match (hours, minutes) {
        (0, 0) => "GMT".to_owned(),
        _ => format!("GMT{sign}{hours:02}{minutes:02}"),
    })
}

/// What a zone is called under a clock: its city, or `UTC+5:30`.
pub fn label(zone: &str) -> String {
    if zone == "GMT" || zone == "UTC" {
        return "UTC".to_owned();
    }
    if zone.starts_with("GMT+") || zone.starts_with("GMT-") {
        let ahead = mac::ahead(zone, 0.0).unwrap_or_default();
        let sign = if ahead < 0 { '-' } else { '+' };
        let (hours, minutes) = (ahead.abs() / 3600, ahead.abs() / 60 % 60);
        let minutes = if minutes == 0 { String::new() } else { format!(":{minutes:02}") };
        return format!("UTC{sign}{hours}{minutes}");
    }
    zone.rsplit('/').next().unwrap_or(zone).replace('_', " ")
}

/// ` (tomorrow)`, when it is another day there.
fn day_note(when: f64, here: &Calendar, there: &Calendar) -> String {
    match there.day(when) - here.day(when) {
        0 => String::new(),
        days => format!(" ({})", mac::days_away(days as i32, here.at.locale)),
    }
}
