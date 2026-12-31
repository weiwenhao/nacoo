//! The calculator's card: what comes of the query, above the rows of the launcher and of the
//! calculator's history.

use std::ops::Range;

use crate::calc::{self, Answer, Format, Value};
use crate::ink::{self, half};
use crate::mac::{self, Font};
use crate::menu::{self, Item, Menu};
use crate::own_text;
use crate::palette::SIZE;
use crate::pen::{Pen, rect};
use crate::screen::{Act, Then};
use crate::store::Store;
use crate::sums::Sums;
use crate::usage::now;
use crate::words::t;

const LARGE: f32 = 22.0;
/// A longer text gets smaller, up to this.
const SMALLEST: f32 = 13.2;
const WIDE: f32 = SIZE.0 - 16.0;
const ARROW: f32 = 17.0;
/// How far from the card's edge a side begins, how wide it is, and what its text has of that.
const IN: f32 = 12.0;
const SIDE: f32 = 346.5;
const ROOM: f32 = 330.5;
const UNDER: Font = Font::new(10.0, 400);
const MESSAGE: Font = Font::new(13.0, 400);

/// Where the user is, and how numbers are written there.
#[derive(Default)]
struct Region {
    zone: String,
    first_day: i32,
    min_days: i32,
    format: Format,
}

/// How a region writes numbers, as `mac::region` tells it.
pub fn region_format(region: &str) -> Format {
    let mut fields = region.split('\t');
    let mut next = || fields.next().unwrap_or_default();
    let (decimal, group) = (next(), next());
    let mut digits = || next().parse().unwrap_or(3);
    let (first, other) = (digits(), digits());
    Format::new(decimal, group, first, other)
}

impl Region {
    fn look(store: &Store) -> Region {
        let region = mac::region();
        let fields: Vec<&str> = region.split('\t').collect();
        let field = |at: usize| fields.get(at).copied().unwrap_or_default();
        Region {
            zone: field(4).to_owned(),
            first_day: field(5).parse().unwrap_or(1),
            min_days: field(6).parse().unwrap_or(1),
            format: match store.get("calculator.format") {
                "english" => Format::default(),
                _ => region_format(&region),
            },
        }
    }

    fn answer(&self, query: &str) -> Option<Answer> {
        let place = calc::Place {
            now: now(),
            zone: &self.zone,
            locale: "",
            first_day: self.first_day,
            min_days: self.min_days,
            format: &self.format,
        };
        calc::answer(query, &place)
    }
}

/// A part of a text in one tone, and where it begins.
struct Run {
    part: Range<usize>,
    x: f32,
    dim: bool,
}

/// What is asked, at the left, or what it comes to, at the right.
#[derive(Default)]
struct Side {
    text: String,
    font: Font,
    wide: f32,
    /// Of the text, and with what is under it.
    high: f32,
    tall: f32,
    runs: Vec<Run>,
}

/// Whether the word only joins the values around it. `in` joins two units and follows one: in
/// `10 in in cm` only the second does.
fn joins(word: &str, before: bool, after: Option<&str>) -> bool {
    const JOINS: [&str; 30] = [
        "to", "of", "off", "on", "as", "from", "ago", "at", "tip", "ratio", "average", "avg", "mean", "sum",
        "total", "round", "nearest", "and", "is", "what", "the", "next", "last", "+", "-", "×", "÷", "^", "→",
        "->",
    ];
    let word = word.to_ascii_lowercase();
    JOINS.contains(&&*word)
        || word == "mod"
        || word == "in" && before && after.is_some_and(|after| !after.eq_ignore_ascii_case("in"))
}

impl Side {
    fn mark(&mut self, carets: &[f32], part: Range<usize>, dim: bool) {
        if part.is_empty() {
            return;
        }
        match self.runs.last_mut() {
            Some(last) if last.dim == dim => last.part.end = part.end,
            _ => self.runs.push(Run {
                x: carets[part.start],
                part,
                dim,
            }),
        }
    }

    fn new(text: &str, under: &str, weight: i32) -> Side {
        let mut font = Font::new(LARGE, weight);
        let mut wide = mac::text_width(text, font);
        while wide > ROOM && font.size > SMALLEST {
            let near = font.size * (ROOM / wide + 0.02);
            font.size = near.min(font.size - 0.25).max(SMALLEST);
            wide = mac::text_width(text, font);
        }
        let text = match wide > ROOM {
            true => own_text::said(text, font, ROOM).lines.into(),
            false => text.to_owned(),
        };
        let mut carets = Vec::new();
        mac::text_carets(&text, font, &mut carets);
        let high = own_text::line_height(font);
        let mut side = Side {
            wide: mac::text_width(&text, font),
            high,
            tall: if under.is_empty() { high } else { high + 25.0 },
            font,
            ..Side::default()
        };
        let mut at = 0;
        let mut words = text.split(' ').peekable();
        while let Some(word) = words.next() {
            let end = at + word.len();
            if joins(word, at > 0, words.peek().copied()) {
                side.mark(&carets, at..end, true);
            } else {
                let mut from = at;
                for (bracket, c) in word.match_indices(['(', ')']) {
                    side.mark(&carets, from..at + bracket, false);
                    from = at + bracket + c.len();
                    side.mark(&carets, at + bracket..from, true);
                }
                side.mark(&carets, from..end, false);
            }
            at = end + 1;
        }
        side.text = text;
        side
    }

    fn draw(&self, pen: &mut Pen<'_, '_>, under: &str, middle: f32, y: f32) {
        let x = half(middle - self.wide / 2.0);
        let top = half(y - self.tall / 2.0);
        for run in &self.runs {
            let tone = if run.dim { ink::TERTIARY } else { ink::LABEL };
            pen.text(half(x + run.x), top, &self.text[run.part.clone()], self.font, tone);
        }
        if under.is_empty() {
            return;
        }
        let mut font = UNDER;
        while mac::text_width(under, font) > ROOM - 12.0 && font.size > 6.0 {
            font.size -= 0.25;
        }
        let pic = pen.ink.text(under, font, ROOM - 12.0, ink::LABEL_2);
        let x = half(middle - pic.width / 2.0);
        let top = top + self.high + 8.0;
        pen.fill(rect(x - 6.0, top, pic.width + 12.0, 17.0), 6.0, ink::SURFACE);
        pen.put(&pic, x, top + 2.0);
    }
}

/// Why there is no answer.
fn draw_message(pen: &mut Pen<'_, '_>, message: &str) {
    const WARNING: Font = MESSAGE.with(mac::LAYERS);
    let text = pen.ink.text(message, MESSAGE, WIDE - 60.0, ink::LABEL_2);
    let icon = pen.ink.symbol("exclamationmark.triangle", WARNING, ink::LABEL_2);
    // The empty half of a full stop at the end does not count.
    let hangs = if message.ends_with('。') { 6.5 } else { 0.0 };
    let x = half((WIDE - icon.width - 8.0 - text.width + hangs) / 2.0);
    pen.put(&icon, x, half(36.0 - icon.height / 2.0));
    pen.put(&text, x + icon.width + 8.0, 28.0);
}

pub struct Card {
    /// What the query comes to; none: it is no calculation, and there is no card.
    now: Option<Answer>,
    asked: String,
    asked_at: i64,
    seen_place: u32,
    /// Counts changes.
    pub version: u32,
    region: Region,
    /// Counts changes; 0: it has to be asked for.
    placed: u32,
    /// The version of the settings it was made with, if it holds.
    seen_store: Option<u32>,
    left: Side,
    right: Side,
    /// How high it is.
    pub tall: f32,
}

impl Card {
    pub fn new() -> Card {
        Card {
            now: None,
            asked: String::new(),
            asked_at: 0,
            seen_place: 0,
            version: 0,
            region: Region::default(),
            placed: 0,
            seen_store: None,
            left: Side::default(),
            right: Side::default(),
            tall: 0.0,
        }
    }

    // --- the answer ---------------------------------------------------------------------------

    /// The panel comes: the user may be somewhere else since.
    pub fn coming(&mut self) {
        self.seen_store = None;
    }

    fn look(&mut self, store: &Store) {
        if self.seen_store != Some(store.version) {
            self.seen_store = Some(store.version);
            self.placed += 1;
            self.region = Region::look(store);
        }
    }

    pub fn format(&self) -> &Format {
        &self.region.format
    }

    pub fn is_there(&self) -> bool {
        self.now.is_some()
    }

    fn value(&self) -> Option<(&Answer, &Value)> {
        let answer = self.now.as_ref()?;
        Some((answer, answer.value.as_ref().ok()?))
    }

    /// Whether something can be done with it.
    pub fn acts(&self) -> bool {
        self.value().is_some()
    }

    /// Answers the query, or does so again when what the answer depends on is another.
    pub fn ask(&mut self, store: &Store, query: &str) {
        if query.is_empty() && self.now.is_none() {
            self.asked.clear();
            return;
        }
        self.look(store);
        let second = now() as i64;
        let timed = self.now.as_ref().is_some_and(|answer| answer.timed);
        if self.asked == query
            && self.seen_place == self.placed
            && (!timed || self.asked_at == second)
        {
            return;
        }
        let answer = self.region.answer(query);
        query.clone_into(&mut self.asked);
        self.asked_at = second;
        let same = self.seen_place == self.placed && self.now == answer;
        self.seen_place = self.placed;
        if !same {
            self.now = answer;
            self.version += 1;
            self.lay_out();
        }
    }

    fn lay_out(&mut self) {
        let Some((answer, value)) = self.value() else {
            self.tall = 72.0;
            return;
        };
        let format = &self.region.format;
        let expression = calc::localized_expression(&answer.expression, format);
        let left = Side::new(&expression, &answer.source, 500);
        let right = Side::new(&calc::localized(&value.shown, format), &answer.target, 600);
        self.tall = 56.0 + left.tall.max(right.tall).ceil();
        (self.left, self.right) = (left, right);
    }

    // --- drawing ------------------------------------------------------------------------------

    /// Draws it from its top left on what lies under the row.
    pub fn draw(&self, pen: &mut Pen<'_, '_>) {
        let Some(answer) = &self.now else { return };
        pen.fill(rect(0.0, 0.0, WIDE, self.tall), 10.0, ink::BOX);
        if let Err(message) = &answer.value {
            draw_message(pen, message);
        } else {
            let line = self.tall / 2.0;
            self.left.draw(pen, &answer.source, IN + SIDE / 2.0, line);
            let arrow = rect(IN + SIDE, line - 10.0, ARROW, 20.0);
            pen.symbol(arrow, "arrow.right", Font::new(15.0, 600), ink::LABEL_3);
            self.right.draw(pen, &answer.target, WIDE - IN - SIDE / 2.0, line);
        }
    }

    // --- what can be done ---------------------------------------------------------------------

    pub fn menu(&self) -> Menu {
        let answer = self.now.as_ref();
        let name = answer.map(|answer| calc::localized_expression(&answer.expression, self.format()));
        let mut items = vec![Item::act(Act::Run, t("Copy Answer"), "doc.on.doc").keys("↵")];
        if answer.is_some_and(|answer| answer.chains) {
            items.push(Item::act(Act::Second, t("Put Answer in Search Bar"), "text.cursor").keys("⌘↵"));
        }
        items.push(Item::act(Act::CopySum, t("Copy Calculation"), "doc.on.doc.fill").keys("⇧⌘↵"));
        Menu::new(menu::Kind::Actions, name.unwrap_or_default(), items, menu::WIDTH)
    }

    pub fn perform(&self, sums: &mut Sums, act: Act) -> Option<Then> {
        let (answer, value) = self.value()?;
        let asked = act == Act::Second && answer.chains;
        if !asked && !matches!(act, Act::Run | Act::CopySum) {
            return None;
        }
        sums.record(&answer.expression, &value.shown, &value.copied);
        let copied = calc::localized(&value.copied, self.format());
        if asked {
            return Some(Then::Put(copied));
        }
        if act == Act::CopySum {
            let expression = calc::localized_expression(&answer.expression, self.format());
            mac::clip_text(&format!("{expression} = {copied}"));
        } else {
            mac::clip_text(&copied);
        }
        Some(Then::Leave { back: false })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn words_between_values_are_dim() {
        assert!(joins("in", true, Some("cm")));
        assert!(!joins("in", true, Some("in")));
        assert!(!joins("in", true, None));
        assert!(joins("Of", true, Some("5")));
        assert!(!joins("sqrt", false, None));
    }

    #[test]
    fn a_long_text_is_smaller_and_then_cut() {
        let side = Side::new("1 + 2", "", 500);
        assert_eq!((side.font.size, side.runs.len()), (LARGE, 3));
        let side = Side::new(&"123456789 + ".repeat(9), "", 500);
        assert_eq!(side.font.size, SMALLEST);
        assert!(side.wide <= ROOM && side.text.ends_with('…'));
    }
}
