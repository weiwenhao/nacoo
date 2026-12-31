//! The page of the calculator: what was calculated before, below the answer to what is typed.

use std::borrow::Cow;

use cpui::Rect;

use crate::calc;
use crate::clipboard::Day;
use crate::dialog::{self, More, Question};
use crate::ink;
use crate::launcher::{back, section, section_height};
use crate::mac::{self, Font};
use crate::menu::{self, Item, Menu};
use crate::palette::SIZE;
use crate::parts::{self, ROW};
use crate::pen::{Pen, rect};
use crate::screen::{Act, Ask, Browse, Core, Screen, Then};
use crate::sums::Sum;
use crate::usage::now;
use crate::words::t;

const SYMBOL: &str = "plus.forwardslash.minus";
const HIGH: f32 = 38.0;
const INSET: f32 = 8.0;
const WIDE: f32 = SIZE.0 - 2.0 * INSET;

#[derive(Clone, Copy, PartialEq, Eq)]
enum What {
    Card,
    /// The how manyth of them.
    Sum(usize),
}

enum Row {
    Head(&'static str),
    /// One that can be selected: the how manyth of them.
    Line(usize, What),
}

/// What the rows were worked out from.
#[derive(Default, PartialEq)]
struct Seen {
    query: String,
    sums: u32,
    card: u32,
    today: Day,
}

#[derive(Default)]
pub struct Past {
    rows: Vec<(f32, Row)>,
    /// The places in `rows` of those that can be selected.
    picks: Vec<usize>,
    height: f32,
    seen: Option<Seen>,
}

pub fn question() -> Question {
    Question {
        symbol: SYMBOL,
        title: t("Clear calculation history?").into(),
        message: t("Every past calculation goes. This can't be undone.").into(),
        yes: t("Clear History"),
        no: t("Cancel"),
        style: dialog::Style::Grave,
        more: More::Nothing,
    }
}

impl Past {
    fn head(&mut self, title: &'static str) {
        let first = self.rows.is_empty();
        self.rows.push((self.height, Row::Head(title)));
        self.height += section_height(first);
    }

    fn line(&mut self, what: What, high: f32) {
        self.picks.push(self.rows.len());
        self.rows.push((self.height, Row::Line(self.picks.len() - 1, what)));
        self.height += high;
    }

    fn selected(&self, browse: &Browse) -> Option<What> {
        match self.rows[*self.picks.get(browse.selection)?].1 {
            Row::Line(_, what) => Some(what),
            Row::Head(_) => None,
        }
    }

    fn build(&mut self, core: &Core, query: &str, today: Day) {
        self.rows.clear();
        self.picks.clear();
        self.height = 4.0;
        if core.card.is_there() {
            self.head(t("Calculator"));
            self.line(What::Card, core.card.tall + 4.0);
        }
        // They are kept as in English, so they are looked for like that.
        let query = query.trim();
        let english = calc::canonical(query, core.card.format());
        let query = english.as_deref().unwrap_or(query).trim().to_lowercase();
        let holds = |text: &String| text.to_lowercase().contains(&query);
        let mut title = "";
        for (at, sum) in core.sums.all().iter().enumerate().rev() {
            if ![&sum.expression, &sum.shown, &sum.copied].into_iter().any(holds) {
                continue;
            }
            let of = Day::of(sum.at).title(today);
            if title != of {
                title = of;
                self.head(t(of));
            }
            self.line(What::Sum(at), HIGH);
        }
        self.height += 8.0;
    }
}

/// A row from its top left.
fn draw_row(pen: &mut Pen<'_, '_>, core: &Core, sum: &Sum) {
    const ROOM: f32 = 650.0;
    const SHOWN: Font = Font::new(13.0, 600);
    parts::plate(pen, INSET, 6.0, SYMBOL);
    let expression = calc::localized_expression(&sum.expression, core.card.format());
    let shown = calc::localized(&sum.shown, core.card.format());
    // The shorter one gets what it needs, up to a half.
    let (mut left, mut right) = (mac::text_width(&expression, ROW), mac::text_width(&shown, SHOWN));
    if left + right > ROOM {
        if left < ROOM / 2.0 {
            right = ROOM - left;
        } else {
            right = right.min(ROOM / 2.0);
            left = ROOM - right;
        }
    }
    pen.cut(44.0, 11.0, left + 1.0, &expression, ROW, ink::LABEL_2);
    let pic = pen.ink.text(&shown, SHOWN, right + 1.0, ink::LABEL);
    pen.put(&pic, WIDE - INSET - pic.width, 11.0);
}

impl Screen for Past {
    fn update(&mut self, core: &mut Core, browse: &mut Browse) {
        core.sums.load();
        core.ask(&browse.query);
        let seen = Seen {
            query: browse.query.text().to_owned(),
            sums: core.sums.version,
            card: core.card.version,
            today: Day::of(now()),
        };
        if self.seen.as_ref() == Some(&seen) {
            return;
        }
        self.build(core, &seen.query, seen.today);
        self.seen = Some(seen);
        browse.selection = browse.selection.min(self.picks.len().saturating_sub(1));
    }

    fn count(&self) -> usize {
        self.picks.len()
    }

    fn acts(&self, core: &Core, browse: &Browse) -> bool {
        self.selected(browse).is_some_and(|what| what != What::Card || core.card.acts())
    }

    fn verb(&self, _: &Core, _: &Browse) -> Cow<'static, str> {
        t("Copy Answer").into()
    }

    fn menu(&self, core: &Core, browse: &Browse) -> Menu {
        let Some(What::Sum(at)) = self.selected(browse) else {
            return core.card.menu();
        };
        let name = calc::localized_expression(&core.sums.all()[at].expression, core.card.format());
        let items = vec![
            Item::act(Act::Run, t("Copy Answer"), "doc.on.doc").keys("↵"),
            Item::act(Act::Second, t("Copy Expression"), "doc.on.doc.fill").keys("⌘↵"),
            Item::act(Act::Delete, t("Delete Entry"), "trash").keys("⌃X").section().danger(),
            Item::act(Act::DeleteAll, t("Delete All Entries"), "trash").keys("⌃⇧X").danger(),
        ];
        Menu::new(menu::Kind::Actions, name, items, menu::WIDTH)
    }

    fn step(&self, browse: &mut Browse, down: bool) {
        let last = self.picks.len().saturating_sub(1);
        let at = browse.selection;
        browse.selection = if down { (at + 1).min(last) } else { at.saturating_sub(1) };
        self.reveal(browse);
    }

    fn reveal(&self, browse: &mut Browse) {
        if browse.selection == 0 {
            browse.list.to_top();
        } else if let Some(&at) = self.picks.get(browse.selection) {
            let top = self.rows[at].0;
            browse.list.reveal(top, top + HIGH);
        }
    }

    fn perform(&mut self, core: &mut Core, browse: &mut Browse, act: Act) -> Option<Then> {
        if act == Act::DeleteAll {
            return Some(Then::Ask(Ask::ClearSums));
        }
        let What::Sum(at) = self.selected(browse)? else {
            let then = core.card.perform(&mut core.sums, act);
            return then.or((act == Act::Delete).then_some(Then::Stay));
        };
        let sum = &core.sums.all()[at];
        match act {
            Act::Run => mac::clip_text(&calc::localized(&sum.copied, core.card.format())),
            Act::Second => {
                mac::clip_text(&calc::localized_expression(&sum.expression, core.card.format()));
            }
            Act::Delete => {
                core.sums.remove(at);
                self.update(core, browse);
                return Some(Then::Stay);
            }
            _ => return None,
        }
        Some(Then::Leave { back: false })
    }

    fn draw(&mut self, pen: &mut Pen<'_, '_>, core: &Core, browse: &mut Browse) -> Option<Act> {
        if self.picks.is_empty() {
            let blank = browse.query.blank();
            let none = if blank { t("No calculations yet") } else { t("No matching calculations") };
            parts::nothing(pen, (0.0, SIZE.0), "magnifyingglass", none, "");
            return None;
        }
        let mut asked = None;
        let Browse {
            list,
            hover,
            selection,
            ..
        } = browse;
        let high = |row: &Row| match row {
            Row::Line(_, What::Card) => core.card.tall,
            _ => HIGH,
        };
        list.show(pen, rect(0.0, 0.0, SIZE.0, SIZE.1), self.height, |pen, shown| {
            let first = self.rows.partition_point(|(y, row)| y + high(row) <= shown.start);
            for (y, row) in self.rows[first..].iter().take_while(|(y, _)| *y < shown.end) {
                let (pick, what) = match *row {
                    Row::Head(title) => {
                        section(pen, *y, title);
                        continue;
                    }
                    Row::Line(pick, what) => (pick, what),
                };
                let r = rect(INSET, *y, WIDE, high(row));
                let area = pen.part(("sum", pick), r, back(pick == *selection, hover.armed), |pen| {
                    hover.rest(pen, Rect { y: r.y - shown.start, ..r });
                    match what {
                        What::Card => core.card.draw(pen),
                        What::Sum(at) => draw_row(pen, core, &core.sums.all()[at]),
                    }
                });
                let card = what == What::Card;
                if pen.struck(&area) && !card || area.clicked() || area.secondary_clicked() {
                    *selection = pick;
                    pen.ui.request_repaint();
                }
                if area.secondary_clicked() {
                    asked = Some(Act::Menu);
                } else if if card { area.clicked() } else { area.double_clicked() } {
                    asked = Some(Act::Run);
                }
            }
        });
        asked
    }
}
