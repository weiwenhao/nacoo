//! A page of the settings as the system lays out its forms: cards of rows with a line between
//! them, under a title or none.
//!
//! What puts a page together goes through it twice for a frame: first to know where its cards
//! end, then to draw what shows of it.

use std::ops::Range;
use std::time::{Duration, Instant};

use cpui::{Color, Rect, Response};

use crate::ink::{self, Lines, Tint, Tone, half};
use crate::list::List;
use crate::motion;
use crate::mac::Font;
use crate::parts::ROW;
use crate::pen::{Pen, rect};
use crate::words::t;

/// How much of the window is the sidebar's; the page is beside it.
pub const SIDE: f32 = 240.0;
/// The title bar, under which the page passes.
pub const BAR: f32 = 52.0;
/// Where the rows' content begins, from the page's left; it ends as far from the right.
pub const IN: f32 = 30.0;
/// The same of the cards.
const MARGIN: f32 = 20.0;

const CARD: Tone = Tone::ink(0.031, 0.031); // drawn by the system: a section of a form
const LINE: Tone = Tone::ink(0.049, 0.049); // drawn by the system: the line between its rows
const TRACK: Tone = Tone::ink(0.09, 0.10); // drawn by the system: a switch that is off
const BUTTON: Tone = Tone::ink(0.075, 0.08); // drawn by the system: a button, and one of a menu
const PRESSED: Tone = Tone::ink(0.166, 0.166); // drawn by the system: a button that is pressed
pub const DEAD: Tone = Tone::ink(0.04, 0.04); // drawn by the system: a button that is off
const EMPTY: Tone = Tone::ink(0.05, 0.05); // drawn by the system: a box that is not checked
const EDGE: Tone = Tone::ink(0.12, 0.12); // drawn by the system: the line around it

pub const NOTE: Font = Font::new(11.0, 400);
pub const SMALL: Font = Font::new(10.0, 400);
pub const BOLD: Font = Font::new(13.0, 600);

// --- where the search over the settings leads -------------------------------------------------

/// A row by its name, or a section by its title.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Goal {
    Row(&'static str),
    Section(&'static str),
}

/// The page scrolls to what was looked for, and its name is lit for a while.
struct Lit {
    goal: Goal,
    since: Instant,
    from: f32,
    to: f32,
}

const GLIDES: Duration = Duration::from_millis(280);
const SHINES: Duration = Duration::from_secs(2);
const FADES: Duration = Duration::from_millis(600);

/// How far it has come after `past` of a time, all the way when nothing `moves`.
fn eased(moves: bool, past: Duration, whole: Duration) -> f32 {
    let share = if moves { past.as_secs_f32() / whole.as_secs_f32() } else { 1.0 };
    motion::EASE_OUT.at(share)
}

// --- a page -----------------------------------------------------------------------------------

/// How far down a page it has come, and what was found on the way.
#[derive(Default)]
struct Flow {
    /// Where each card begins and how high it is; the lines between rows.
    cards: Vec<(f32, f32)>,
    lines: Vec<f32>,
    /// What shows of the page; `None` while it is only measured.
    shown: Option<Range<f32>>,
    at: f32,
    /// A card is open; it has a row already.
    open: bool,
    filled: bool,
    /// Something was said below the last card.
    footed: bool,
    rows: u32,
    /// The rows in hand are of a feature that is switched off.
    off: bool,
    sought: Option<Goal>,
    /// The same with its middle.
    found: Option<(Goal, f32)>,
}

const FIRST: f32 = 10.0;

impl Flow {
    fn begin(&mut self, shown: Option<Range<f32>>) {
        self.shown = shown;
        self.at = FIRST;
        self.footed = false;
        self.rows = 0;
    }

    fn close(&mut self) {
        let open = std::mem::take(&mut self.open);
        if let Some((y, h)) = self.cards.last_mut().filter(|_| open && self.shown.is_none()) {
            *h = self.at - *y;
        }
    }

    /// Notes the middle of `goal` if it is what is sought.
    fn mark(&mut self, goal: Goal, middle: f32) {
        if self.shown.is_none() && self.sought == Some(goal) {
            self.sought = None;
            self.found = Some((goal, middle));
        }
    }

    fn shows(&self, y: f32, h: f32) -> bool {
        self.shown.as_ref().is_some_and(|shown| y < shown.end && y + h > shown.start)
    }
}

pub struct Sheet {
    list: List,
    flow: Flow,
    lit: Option<Lit>,
}

impl Default for Sheet {
    fn default() -> Sheet {
        Sheet {
            list: List::under((BAR, 0.0)),
            flow: Flow::default(),
            lit: None,
        }
    }
}

impl Sheet {
    /// Another page is to be shown.
    pub fn turn(&mut self) {
        self.list.to_top();
        self.flow.sought = None;
        self.lit = None;
    }

    pub fn seek(&mut self, goal: Goal) {
        self.flow.sought = Some(goal);
        self.lit = None;
    }

    pub fn offset(&self) -> f32 {
        self.list.offset()
    }

    /// Shows the page that `rows` puts together.
    pub fn show(&mut self, pen: &mut Pen<'_, '_>, mut rows: impl FnMut(&mut Form<'_, '_, '_>)) {
        let (w, h) = pen.ui.window_size();
        let place = rect(SIDE, 0.0, w - SIDE, h);
        let end = place.w - IN;
        self.flow.cards.clear();
        self.flow.lines.clear();
        self.flow.begin(None);
        rows(&mut Form {
            pen,
            flow: &mut self.flow,
            lit: None,
            end,
        });
        self.flow.close();
        self.glide(pen, h);

        let Sheet { list, flow, lit } = self;
        list.show(pen, place, flow.at + MARGIN, |pen, shown| {
            flow.begin(Some(shown));
            for &(y, h) in flow.cards.iter().filter(|(y, h)| flow.shows(*y, *h)) {
                pen.fill(rect(MARGIN, y, place.w - 2.0 * MARGIN, h), 12.0, CARD);
            }
            for &y in flow.lines.iter().filter(|y| flow.shows(**y, 1.0)) {
                pen.fill(rect(IN, y, end - IN, 1.0), 0.0, LINE);
            }
            let lit = lit.as_ref();
            rows(&mut Form {
                pen,
                flow: &mut *flow,
                lit,
                end,
            });
            flow.close();
        });
    }

    /// Moves toward what was sought, to have it in the middle of a window `h` high.
    fn glide(&mut self, pen: &mut Pen<'_, '_>, h: f32) {
        if let Some((goal, middle)) = self.flow.found.take() {
            self.lit = Some(Lit {
                goal,
                since: Instant::now(),
                from: self.list.offset(),
                to: BAR + middle - h / 2.0,
            });
        }
        let Some(lit) = &mut self.lit else {
            return;
        };
        let past = lit.since.elapsed();
        if lit.from != lit.to {
            let t = eased(pen.ink.moves, past, GLIDES);
            self.list.restore(lit.from + (lit.to - lit.from) * t);
            if t >= 1.0 {
                lit.from = lit.to;
            }
            pen.ui.request_repaint();
        } else if past < SHINES {
            pen.ui.request_repaint_after(SHINES - past);
        } else if pen.ink.moves && past < SHINES + FADES {
            pen.ui.request_repaint();
        } else {
            self.lit = None;
        }
    }
}

/// Where a row is on the page.
#[derive(Clone, Copy)]
pub struct Row {
    pub y: f32,
    pub h: f32,
    id: u32,
}

/// A page while it is put together.
pub struct Form<'f, 'p, 'a> {
    pub pen: &'f mut Pen<'p, 'a>,
    flow: &'f mut Flow,
    lit: Option<&'f Lit>,
    /// Where the rows' content ends.
    pub end: f32,
}

impl<'a> Form<'_, '_, 'a> {
    /// The rows to come stand on another card.
    pub fn card(&mut self) {
        let flow = &mut *self.flow;
        flow.close();
        flow.at += if std::mem::take(&mut flow.footed) { 30.0 } else { 10.0 };
        (flow.open, flow.filled) = (true, false);
        if flow.shown.is_none() {
            flow.cards.push((flow.at, 0.0));
        }
    }

    /// The same with a title over it.
    pub fn section(&mut self, key: &'static str) {
        self.flow.close();
        // The first is as near to the bar as a card without one.
        self.flow.at += if self.flow.at > FIRST { 30.0 } else { 10.0 };
        let y = self.flow.at;
        let goal = Goal::Section(key);
        self.flow.mark(goal, y + 9.0);
        if self.flow.shows(y, 26.0) {
            self.lit_name(IN, y, goal, BOLD);
        }
        self.flow.at += 16.0;
        self.flow.footed = false;
        self.card();
    }

    /// The next row, `h` high; none when nothing of it is to be drawn.
    pub fn row(&mut self, h: f32) -> Option<Row> {
        let flow = &mut *self.flow;
        if std::mem::replace(&mut flow.filled, true) {
            if flow.shown.is_none() {
                flow.lines.push(flow.at);
            }
            flow.at += 1.0;
        }
        let y = flow.at;
        flow.at += h;
        flow.rows += 1;
        let id = flow.rows;
        flow.shows(y, h).then_some(Row { y, h, id })
    }

    /// The same for one that the search leads to by its name.
    pub fn known(&mut self, key: &'static str, h: f32) -> Option<Row> {
        let line = if self.flow.filled { 1.0 } else { 0.0 };
        self.flow.mark(Goal::Row(key), self.flow.at + line + h / 2.0);
        self.row(h)
    }

    /// A note under the card.
    pub fn footer(&mut self, text: &str) {
        self.flow.close();
        let shape = Lines {
            width: self.end - IN,
            most: 0,
            leading: 13.0,
        };
        let pic = self.pen.ink.paragraph(text, SMALL, shape, ink::LABEL_2);
        let y = self.flow.at + 10.0;
        if self.flow.shows(y, pic.height) {
            self.pen.put(&pic, IN, y);
        }
        self.flow.at = y + pic.height;
        self.flow.footed = true;
    }

    /// A line in the middle of the page, so far over the window's lower edge wherever the page is
    /// scrolled to.
    pub fn foot(&mut self, up: f32, s: &str, font: Font, tone: Tone) {
        if let Some(shown) = self.flow.shown.clone() {
            self.pen.center((IN + self.end) / 2.0, shown.end - up, s, font, tone);
        }
    }

    /// The rows of a feature: pale and without life while it is off.
    pub fn when(&mut self, on: bool, rows: impl FnOnce(&mut Form<'_, '_, 'a>)) {
        let (lit, end) = (self.lit, self.end);
        let flow = &mut *self.flow;
        if on || flow.shown.is_none() {
            let pen = &mut *self.pen;
            return rows(&mut Form { pen, flow, lit, end });
        }
        flow.off = true;
        self.pen.faded(0.45, |pen| rows(&mut Form { pen, flow, lit, end }));
        self.flow.off = false;
    }

    pub fn off(&self) -> bool {
        self.flow.off
    }

    // --- the pointer --------------------------------------------------------------------------

    /// A part of a row that feels the pointer, unless the row is switched off.
    pub fn area(&mut self, row: Row, part: u8, r: Rect) -> Option<Response> {
        (!self.flow.off).then(|| self.pen.cover((row.id, part), r))
    }

    pub fn tapped(&mut self, row: Row, part: u8, r: Rect) -> bool {
        self.area(row, part, r).is_some_and(|area| area.clicked())
    }

    /// Whether a press asks for the menu of this part. The release then goes to the menu.
    pub fn opens(&mut self, row: Row, part: u8, r: Rect) -> bool {
        let area = self.area(row, part, r);
        let opens = area.is_some_and(|area| self.pen.struck(&area));
        if opens {
            self.pen.ui.release_pointer();
        }
        opens
    }

    /// A place of the page as one of the window.
    pub fn in_window(&self, (x, y): (f32, f32)) -> (f32, f32) {
        let from = self.flow.shown.as_ref().map_or(0.0, |shown| shown.start);
        (SIDE + x, y - from)
    }

    // --- what stands in a row -----------------------------------------------------------------

    /// A name the search can lead to, on a pale light when it has.
    fn lit_name(&mut self, x: f32, y: f32, goal: Goal, font: Font) {
        let (Goal::Row(key) | Goal::Section(key)) = goal;
        let name = t(key);
        if let Some(lit) = self.lit.filter(|lit| lit.goal == goal) {
            let past = lit.since.elapsed().checked_sub(SHINES);
            let gone = past.map_or(0.0, |past| eased(self.pen.ink.moves, past, FADES));
            let share = 0.35 * (1.0 - gone);
            let wide = self.pen.ink.text(name, ROW, 0.0, ink::LABEL).width + 12.0;
            self.pen.fill(rect(x - 6.0, y - 2.0, wide, 20.0), 10.0, self.pen.ink.accents.accent.fade(share));
        }
        self.pen.text(x, y, name, font, ink::LABEL);
    }

    pub fn titled(&mut self, x: f32, y: f32, key: &'static str, font: Font) {
        self.lit_name(x, y, Goal::Row(key), font);
    }

    /// The name of a row, and what is said below it.
    pub fn name(&mut self, row: Row, key: &'static str, more: &str) {
        self.named(row, IN, (key, ROW), (more, NOTE));
    }

    pub fn named(
        &mut self,
        row: Row,
        x: f32,
        (key, font): (&'static str, Font),
        (more, small): (&str, Font),
    ) {
        let lone = more.is_empty() && row.h > 40.0;
        let y = if lone { half(row.y + row.h / 2.0 - 8.0) } else { row.y + 10.0 };
        self.titled(x, y, key, font);
        self.pen.cut(x, y + 18.0, self.end - x - 60.0, more, small, ink::LABEL_2);
    }

    /// A text in the middle of the row's height, at most `max` points wide.
    pub fn title(&mut self, row: Row, x: f32, s: &str, max: f32) {
        self.pen.cut(x, half(row.y + (row.h - 16.5) / 2.0), max, s, ROW, ink::LABEL);
    }

    /// A sentence in a row of its own.
    pub fn note(&mut self, s: &str) {
        if let Some(row) = self.row(36.0) {
            self.pen.center((IN + self.end) / 2.0, row.y + 10.0, s, ROW, ink::LABEL_2);
        }
    }

    /// The switch at the end of a row; gives whether it was clicked.
    pub fn switch(&mut self, row: Row, on: bool) -> bool {
        const PART: u8 = 255;
        let r = rect(self.end - 36.0, row.y + 10.5, 36.0, 16.0);
        let track = if on { self.accent() } else { TRACK };
        self.pen.fill(r, 8.0, track);
        let knob = match (self.pen.ink.dark, on) {
            (false, _) => 0xffffff,
            (true, true) => 0xdaecff,
            (true, false) => 0xe3e3e3,
        };
        let x = r.x + if on { 13.5 } else { 1.5 };
        let place = self.pen.ui.stack().absolute().left(x).top(r.y + 1.5).w(21.0).h(13.0);
        let shadow = Color::hex(0).alpha(0.08);
        place.rounded(6.5).bg(Color::hex(knob)).shadow(8.0, 2.0, shadow);
        self.tapped(row, PART, r)
    }

    /// A row with a switch, `more` said below its name.
    pub fn toggle(&mut self, key: &'static str, more: &str, on: bool) -> bool {
        let Some(row) = self.known(key, if more.is_empty() { 36.5 } else { 52.0 }) else {
            return false;
        };
        self.name(row, key, more);
        self.switch(row, on)
    }

    /// The switch of a whole feature, with its tile.
    pub fn feature(
        &mut self,
        (symbol, tint): (&'static str, Tint),
        key: &'static str,
        more: &str,
        on: bool,
    ) -> bool {
        let Some(row) = self.known(key, 52.0) else {
            return false;
        };
        self.tile(row, 11.0, symbol, tint);
        self.named(row, IN + 40.0, (key, BOLD), (more, NOTE));
        self.switch(row, on)
    }

    /// A symbol on its tile at the beginning of a row, so far below its top.
    pub fn tile(&mut self, row: Row, down: f32, symbol: &'static str, tint: Tint) {
        let pic = self.pen.ink.square(symbol, tint, 30.0);
        self.pen.put(&pic, IN, row.y + down);
    }

    /// A value at the end of a row, which a menu changes. Gives where in the window the menu goes
    /// when it is asked for: the name of the value then stays where it is.
    pub fn value(&mut self, row: Row, name: &str) -> Option<(f32, f32)> {
        const ARROWS: Font = Font::new(10.0, 700);
        let y = row.y + if row.h > 40.0 { 8.0 } else { 8.5 };
        let wide = self.pen.ink.text(name, ROW, 0.0, ink::LABEL).width;
        let x = self.end - 35.5 - wide;
        self.pen.text(x, y + 2.0, name, ROW, ink::LABEL);
        let button = rect(self.end - 23.5, y, 20.0, 20.0);
        self.pen.fill(button, 10.0, BUTTON);
        let arrows = Rect { x: button.x - 0.5, ..button };
        self.pen.symbol(arrows, "chevron.up.chevron.down", ARROWS, ink::LABEL);
        let opens = self.opens(row, 1, rect(x - 8.0, y, self.end - x + 8.0, 20.0));
        opens.then(|| self.in_window((x - 23.0, y - 1.0)))
    }

    pub fn button_width(&mut self, s: &str) -> f32 {
        self.pen.ink.text(s, ROW, 0.0, ink::LABEL).width + 24.0
    }

    /// A button; one that is not `live` cannot be pressed.
    pub fn button(&mut self, row: Row, part: u8, (x, y): (f32, f32), s: &str, live: bool) -> bool {
        let live = live && !self.flow.off;
        let r = rect(x, y, self.button_width(s), 24.0);
        let area = live.then(|| self.pen.cover((row.id, part), r));
        let (back, tone) = match &area {
            None => (DEAD, ink::LABEL.fade(0.3)),
            Some(area) if area.pressed() => (PRESSED, ink::LABEL),
            Some(_) => (BUTTON, ink::LABEL),
        };
        self.pen.fill(r, 6.0, back);
        self.pen.text(x + 12.0, y + 4.0, s, ROW, tone);
        area.is_some_and(|area| area.clicked())
    }

    /// One that ends where the row does, `down` from its top.
    pub fn last_button(&mut self, row: Row, down: f32, s: &str, live: bool) -> bool {
        let x = self.end - self.button_width(s);
        self.button(row, 2, (x, row.y + down), s, live)
    }

    /// The accent of a switch and of a box that is checked, a little nearer to the ink; drawn by
    /// the system.
    fn accent(&self) -> Tone {
        self.pen.ink.accents.accent.mix(ink::PRIMARY, 0.028)
    }

    /// The system draws symbols and marks in a row that is off twice as pale.
    fn paler(&self, tone: Tone) -> Tone {
        if self.flow.off { tone.fade(0.5) } else { tone }
    }

    /// A button that is only a symbol, in a box of 24 points.
    pub fn mini(
        &mut self,
        row: Row,
        part: u8,
        (x, y): (f32, f32),
        (symbol, font, tone): (&str, Font, Tone),
    ) -> bool {
        let r = rect(x, y, 24.0, 24.0);
        let tone = self.paler(tone);
        self.pen.symbol(r, symbol, font, tone);
        self.tapped(row, part, r)
    }

    /// What takes a line out of a list, at the end of its row.
    pub fn cross(&mut self, row: Row, part: u8) -> bool {
        let at = (self.end - 19.5, half(row.y + row.h / 2.0 - 11.5));
        self.mini(row, part, at, (CROSS, ROW, ink::LABEL_3))
    }

    /// A box that is checked or not, at the end of a row.
    pub fn check(&mut self, row: Row, part: u8, on: bool) -> bool {
        const MARK: Font = Font::new(10.5, 800);
        let r = rect(self.end - 16.0, half(row.y + row.h / 2.0 - 8.0), 16.0, 16.0);
        if on {
            let (back, mark) = (self.paler(self.accent()), self.paler(ink::WHITE));
            self.pen.fill(r, 5.5, back);
            self.pen.symbol(r, "checkmark", MARK, mark);
        } else {
            self.pen.fill(r, 5.5, EMPTY);
            self.pen.outline(r, 5.5, EDGE);
        }
        self.tapped(row, part, r.inset(-2.0, -2.0))
    }
}

pub const CROSS: &str = "xmark.circle.fill";
