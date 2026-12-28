//! A question in a window of its own: what it is about, and two buttons at most.

use std::borrow::Cow;

use cpui::Rect;

use crate::glass::{Glass, Pane, View};
use crate::hud::{percent, speaker};
use crate::ink::{self, Ink, Lines, Tone, half};
use crate::motion;
use crate::mac::{self, Float, Font, Point, Press};
use crate::parts::{ROW, TRAILING};
use crate::pen::{Pen, contains, rect};
use crate::words;

/// What stands between the text and the buttons.
#[derive(Clone, Debug, PartialEq)]
pub enum More {
    Nothing,
    /// A field with this text.
    Text(String),
    /// A slider for the volume.
    Level(f32),
}

/// How a question looks, and what ↵ says to it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Style {
    Plain,
    /// Something is lost with a yes.
    Grave,
    /// It tells what did not work.
    Failed,
    /// Somebody else asks for it: ↵ alone is not to say yes.
    Wary,
}

pub struct Question {
    /// Empty for none.
    pub symbol: &'static str,
    pub title: Cow<'static, str>,
    pub message: Cow<'static, str>,
    pub yes: &'static str,
    /// Empty when there is nothing to choose.
    pub no: &'static str,
    pub style: Style,
    pub more: More,
}

/// What a dialog was closed with.
pub enum Answer {
    No,
    Yes(More),
}

const SIDE: f32 = 18.0;
const PAD: f32 = 22.0;
const TALL: f32 = 34.0;
const GAP: f32 = 8.0;
const RADIUS: f32 = 26.0;
const TILE: f32 = 52.0;
const FIELD: f32 = 180.0;
/// The thumb of the slider, and what the rail is shorter than the dialog.
const THUMB: f32 = 20.0;
const BESIDE: f32 = 122.0;
const TITLE_LINE: f32 = 16.0;

struct Open {
    question: Question,
    level: f32,
    /// The buttons' places: no and yes.
    buttons: [Rect; 2],
    height: f32,
    /// The window is of whole points, and what is less stands in its middle: so far from the top.
    top: f32,
    /// Where what stands between begins.
    middle: f32,
    over: Option<usize>,
    armed: Option<usize>,
    /// The slider follows the pointer.
    slides: bool,
}

pub struct Dialog {
    open: Option<Open>,
    glass: Glass<Sheet>,
}

impl Default for Dialog {
    fn default() -> Dialog {
        Dialog {
            open: None,
            glass: Glass::new(Pane::Window(Float::Dialog)),
        }
    }
}

fn width(question: &Question) -> f32 {
    if matches!(question.more, More::Text(_)) { 420.0 } else { 290.0 }
}

fn message(ink: &mut Ink, text: &str, width: f32) -> ink::Pic {
    let shape = Lines {
        width: width - 2.0 * PAD,
        most: 0,
        leading: TITLE_LINE + words::sinks(),
    };
    ink.paragraph(text, ROW, shape, ink::SECONDARY)
}

fn title_top(symbol: &str) -> f32 {
    if symbol.is_empty() { PAD } else { PAD + TILE + 20.0 }
}

impl Open {
    fn new(ink: &mut Ink, question: Question) -> Open {
        let wide = width(&question);
        let mut middle = title_top(question.symbol) + TITLE_LINE + 20.0;
        if !question.message.is_empty() {
            middle += 6.0 + message(ink, &question.message, wide).height - words::sinks();
        }
        let below = middle
            + match question.more {
                More::Nothing => 0.0,
                More::Level(_) => 36.0,
                More::Text(_) => FIELD + 20.0,
            };
        let whole = wide - 2.0 * SIDE;
        let part = (whole - GAP) / 2.0;
        let mut fits =
            |s: &str| ink.text(s, TRAILING, 0.0, ink::SECONDARY).width + 24.0 <= part;
        let stacked = !question.no.is_empty() && !(fits(question.yes) && fits(question.no));
        let tall = below + if stacked { 2.0 * TALL + GAP } else { TALL } + SIDE;
        let top = (tall.ceil() - tall) / 2.0;
        let y = half(below + top);
        let nowhere = rect(0.0, 0.0, 0.0, 0.0);
        let buttons = if question.no.is_empty() {
            [nowhere, rect(SIDE, y, whole, TALL)]
        } else if stacked {
            [rect(SIDE, y, whole, TALL), rect(SIDE, y + TALL + GAP, whole, TALL)]
        } else {
            [rect(SIDE, y, part, TALL), rect(SIDE + part + GAP, y, part, TALL)]
        };
        Open {
            level: if let More::Level(level) = question.more { level } else { 0.0 },
            height: tall.ceil(),
            question,
            buttons,
            top,
            middle: half(middle + top),
            over: None,
            armed: None,
            slides: false,
        }
    }

    fn width(&self) -> f32 {
        width(&self.question)
    }

    /// Puts the slider's thumb under the pointer.
    fn slide(&mut self, x: f32) {
        let rail = self.width() - BESIDE - THUMB;
        self.level = ((x - 52.0 - THUMB / 2.0) / rail).clamp(0.0, 1.0);
    }

    fn view(&self) -> Sheet {
        Sheet {
            width: self.width(),
            symbol: self.question.symbol,
            title: self.question.title.clone(),
            message: self.question.message.clone(),
            texts: [self.question.no, self.question.yes],
            style: self.question.style,
            field: matches!(self.question.more, More::Text(_)),
            level: matches!(self.question.more, More::Level(_)).then_some(self.level),
            buttons: self.buttons,
            top: self.top,
            middle: self.middle,
            over: self.over,
            armed: self.armed,
        }
    }
}

impl Dialog {
    pub fn is_open(&self) -> bool {
        self.open.is_some()
    }

    pub fn ask(&mut self, ink: &mut Ink, question: Question) {
        let open = Open::new(ink, question);
        self.show(ink, &open);
        if let More::Text(text) = &open.question.more {
            mac::field(text, rect(PAD, open.middle, open.width() - 2.0 * PAD, FIELD), ROW.size);
        }
        self.open = Some(open);
    }

    fn show(&mut self, ink: &mut Ink, open: &Open) {
        let place = rect(0.0, 0.0, open.width(), open.height);
        self.glass.show(ink, place, RADIUS, open.view());
    }

    /// Whether there is a next picture to be drawn soon, with `go_on`.
    pub fn moves(&self) -> bool {
        self.glass.moves()
    }

    pub fn go_on(&mut self, ink: &mut Ink) {
        self.glass.go_on(ink);
    }

    pub fn close(&mut self) {
        if let Some(open) = self.open.take() {
            if matches!(open.question.more, More::Text(_)) {
                mac::no_field();
            }
            self.glass.hide();
        }
    }

    fn answer(&mut self, yes: bool) -> Option<Answer> {
        let open = self.open.as_ref()?;
        let answer = match &open.question.more {
            _ if !yes => Answer::No,
            More::Nothing => Answer::Yes(More::Nothing),
            More::Text(_) => Answer::Yes(More::Text(mac::field_text())),
            More::Level(_) => Answer::Yes(More::Level(open.level)),
        };
        self.close();
        Some(answer)
    }

    pub fn press(&mut self, ink: &mut Ink, press: Press) -> Option<Answer> {
        const STEP: f32 = 0.05;
        let mut open = self.open.take()?;
        if matches!(open.question.more, More::Level(_)) {
            let by = match press {
                Press::Less => -STEP,
                Press::More => STEP,
                _ => 0.0,
            };
            open.level = (open.level + by).clamp(0.0, 1.0);
            self.show(ink, &open);
        }
        self.open = Some(open);
        match press {
            Press::Escape => self.answer(false),
            Press::Enter => {
                let wary = self.open.as_ref().is_some_and(|open| open.question.style == Style::Wary);
                self.answer(!wary)
            }
            Press::Less | Press::More => None,
        }
    }

    pub fn point(&mut self, ink: &mut Ink, what: Point, at: (f32, f32)) -> Option<Answer> {
        let mut open = self.open.take()?;
        let over = (0..2).find(|&i| what != Point::Left && contains(open.buttons[i], at));
        let slider = rect(0.0, open.middle - 4.0, open.width(), 24.0);
        let mut answer = None;
        match what {
            Point::Pressed if matches!(open.question.more, More::Level(_)) && contains(slider, at) => {
                open.slides = true;
                open.slide(at.0);
            }
            Point::Pressed => open.armed = over,
            Point::Dragged if open.slides => open.slide(at.0),
            Point::Released => {
                open.slides = false;
                answer = open.armed.take().filter(|&armed| over == Some(armed));
            }
            _ => {}
        }
        open.over = over;
        self.show(ink, &open);
        self.open = Some(open);
        answer.and_then(|button| self.answer(button == 1))
    }
}

#[derive(PartialEq)]
struct Sheet {
    width: f32,
    symbol: &'static str,
    title: Cow<'static, str>,
    message: Cow<'static, str>,
    texts: [&'static str; 2],
    style: Style,
    field: bool,
    level: Option<f32>,
    buttons: [Rect; 2],
    top: f32,
    middle: f32,
    over: Option<usize>,
    armed: Option<usize>,
}

impl Sheet {
    fn draw_button(&self, pen: &mut Pen<'_, '_>, i: usize) {
        let (r, text) = (self.buttons[i], self.texts[i]);
        if text.is_empty() {
            return;
        }
        let armed = self.armed == Some(i);
        let over = f32::from(self.over == Some(i));
        let over = pen.ui.animate_with(("over", i), over, motion::hover());
        let (yes, only) = (i == 1, self.texts[0].is_empty());
        let (tone, back) = if yes && !only && self.style != Style::Wary {
            let tone = if self.style == Style::Grave { ink::DANGER } else { ink::BLUE };
            (tone, tone.fade(if armed { 0.36 } else { 0.20 + 0.08 * over }))
        } else {
            let back = if armed {
                ink::CONTROL_PRESSED
            } else {
                ink::SURFACE.mix(ink::CONTROL_HOVER, over)
            };
            (if yes && !only { ink::LABEL } else { ink::SECONDARY }, back)
        };
        pen.fill(r, TALL / 2.0, back);
        pen.center(r.x + r.w / 2.0, r.y + 9.5, text, TRAILING, tone);
    }

    fn draw_level(&self, pen: &mut Pen<'_, '_>, level: f32) {
        const SYMBOL: Font = Font::new(13.0, 400).with(mac::LAYERS);
        const THICK: f32 = 6.0;
        let y = self.middle - 2.0;
        pen.symbol(rect(PAD, y, 20.0, 20.0), speaker(level, false), SYMBOL, ink::SECONDARY);
        let rail = rect(52.0, y + 7.0, self.width - BESIDE, THICK);
        let at = (rail.w - THUMB) * level;
        pen.fill(rail, THICK / 2.0, ink::SURFACE);
        pen.fill(Rect { w: at + THUMB / 2.0, ..rail }, THICK / 2.0, ink::PRIMARY);
        pen.thumb(rect(rail.x + at, y + 2.0, THUMB, 16.0));
        let digits = TRAILING.with(mac::DIGITS);
        pen.right(self.width - PAD, y + 2.5, &percent(level), digits, ink::SECONDARY);
    }
}

impl View for Sheet {
    fn draw(&self, pen: &mut Pen<'_, '_>) {
        const TITLE: Font = Font::new(13.0, 700);
        const SYMBOL: Font = Font::new(28.0, 400);
        const TILE_TONE: Tone = ink::LABEL_2;
        if !self.symbol.is_empty() {
            let (tone, back) = if matches!(self.style, Style::Grave | Style::Failed) {
                (ink::DANGER, ink::DANGER.fade(0.18))
            } else {
                (ink::SECONDARY, TILE_TONE.fade(0.12))
            };
            let tile = rect(PAD, PAD + self.top, TILE, TILE);
            pen.fill(Rect { y: half(tile.y), ..tile }, 16.0, back);
            pen.symbol(Rect { y: PAD, ..tile }, self.symbol, SYMBOL, tone);
        }
        let y = half(title_top(self.symbol) + self.top);
        pen.cut(PAD, y, self.width - 2.0 * PAD, &self.title, TITLE, ink::LABEL);
        let text = message(pen.ink, &self.message, self.width);
        pen.put(&text, PAD, y + TITLE_LINE + 6.0);
        if self.field {
            let field = rect(PAD, self.middle, self.width - 2.0 * PAD, FIELD);
            pen.fill(field, 10.0, ink::SURFACE);
        }
        if let Some(level) = self.level {
            self.draw_level(pen, level);
        }
        self.draw_button(pen, 0);
        self.draw_button(pen, 1);
    }
}
