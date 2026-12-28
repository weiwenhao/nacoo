//! A line of text to type in.

use std::time::{Duration, Instant};

use cpui::{Key, KeyCode, Rect, Response, Shortcut};
use unicode_segmentation::UnicodeSegmentation;

use crate::ink::{self, Ink, Tone, half};
use crate::mac::{self, Caret, Font};
use crate::pen::{Pen, rect};

const MOST_UNDO: usize = 50;
/// The caret, as the system shows it.
const WIDE: f32 = 2.0;

pub struct Field {
    text: String,
    caret: usize,
    /// Where the selection began; at the caret when nothing is selected.
    anchor: usize,
    /// What an input method composes, and where its own caret is in it.
    preedit: String,
    preedit_at: usize,
    undo: Vec<String>,
    /// When it last changed: the caret blinks from then on.
    touched: Instant,
    /// How much of a long text is off to the left.
    scroll: f32,
    /// Places of the caret in the text as it was last shown.
    carets: Vec<f32>,
    /// Where it was then, from the field's left edge.
    at: f32,
    /// Whether a bar marks it.
    bar: bool,
    presses: Presses,
    look: Look,
}

#[derive(Clone, Copy, PartialEq)]
struct Look {
    text: Tone,
    /// `None` for the system's accent.
    caret: Option<Tone>,
    /// Nothing of the caret shows left of the field.
    cuts: bool,
}

impl Look {
    const PLAIN: Look = Look {
        text: ink::LABEL,
        caret: Some(ink::PRIMARY),
        cuts: false,
    };
}

/// Presses that follow close on each other in one place select more and more.
#[derive(Default)]
struct Presses {
    count: u32,
    last: Option<(Instant, f32)>,
    /// The last one is still held.
    held: bool,
}

impl Presses {
    fn press(&mut self, x: f32) -> u32 {
        const APART: Duration = Duration::from_millis(400);
        let follows = |&(then, at): &(Instant, f32)| then.elapsed() < APART && (x - at).abs() < 4.0;
        self.count = if self.last.as_ref().is_some_and(follows) { self.count + 1 } else { 1 };
        self.last = Some((Instant::now(), x));
        self.held = true;
        self.count
    }
}

impl Default for Field {
    fn default() -> Field {
        Field {
            text: String::new(),
            caret: 0,
            anchor: 0,
            preedit: String::new(),
            preedit_at: 0,
            undo: Vec::new(),
            touched: Instant::now(),
            scroll: 0.0,
            carets: Vec::new(),
            at: 0.0,
            bar: false,
            presses: Presses::default(),
            look: Look::PLAIN,
        }
    }
}

/// What was typed or pasted, as a line of text can have it.
pub fn clean(text: &str) -> String {
    text.chars()
        .map(|c| if c == '\n' || c == '\r' { ' ' } else { c })
        .filter(|c| !c.is_control())
        .collect()
}

/// Whether the key types something, which comes as text.
pub fn types(Shortcut { mods, key }: Shortcut) -> bool {
    let typed = key == KeyCode::Named(Key::Space) || matches!(key, KeyCode::Char(_));
    typed && !mods.cmd && !mods.ctrl
}

fn letter(c: char) -> bool {
    c.is_alphanumeric() || c == '_'
}

impl Field {
    /// One of a menu.
    pub fn of_menu() -> Field {
        Field {
            look: Look {
                text: ink::PRIMARY,
                cuts: true,
                ..Look::PLAIN
            },
            ..Field::default()
        }
    }

    /// One that looks like the system's own, with text in this tone.
    pub fn of_system(text: Tone) -> Field {
        Field {
            look: Look {
                text,
                caret: None,
                cuts: false,
            },
            ..Field::default()
        }
    }

    pub fn text(&self) -> &str {
        &self.text
    }

    /// Whether nothing but spaces is in it.
    pub fn blank(&self) -> bool {
        self.text.trim().is_empty()
    }

    /// Whether nothing is in it, nor being composed.
    pub fn vacant(&self) -> bool {
        self.text.is_empty() && self.preedit.is_empty()
    }

    /// Replaces it all, with the caret at the end.
    pub fn set(&mut self, text: &str) {
        text.clone_into(&mut self.text);
        self.jump(self.text.len(), false);
        self.preedit.clear();
    }

    pub fn select_all(&mut self) {
        self.anchor = 0;
        self.caret = self.text.len();
        self.touched = Instant::now();
    }

    fn selected(&self) -> std::ops::Range<usize> {
        self.anchor.min(self.caret)..self.anchor.max(self.caret)
    }

    fn jump(&mut self, to: usize, selecting: bool) {
        self.caret = to;
        if !selecting {
            self.anchor = to;
        }
        self.touched = Instant::now();
    }

    /// Puts `text` at the caret, in place of what is selected.
    pub fn insert(&mut self, text: &str) {
        if self.undo.last() != Some(&self.text) {
            if self.undo.len() == MOST_UNDO {
                self.undo.remove(0);
            }
            self.undo.push(self.text.clone());
        }
        let selected = self.selected();
        let at = selected.start + text.len();
        self.text.replace_range(selected, text);
        self.jump(at, false);
    }

    /// Takes what an input method composes; true while it does.
    pub fn compose(&mut self, preedit: &str, cursor: Option<(usize, usize)>) -> bool {
        if self.preedit != preedit {
            preedit.clone_into(&mut self.preedit);
            self.touched = Instant::now();
        }
        self.preedit_at = cursor.map_or(preedit.len(), |(_, end)| end.min(preedit.len()));
        !preedit.is_empty()
    }

    fn before(&self) -> usize {
        self.text[..self.caret].grapheme_indices(true).next_back().map_or(0, |(at, _)| at)
    }

    fn after(&self) -> usize {
        let next = self.text[self.caret..].graphemes(true).next();
        self.caret + next.map_or(0, str::len)
    }

    fn word_before(&self, at: usize) -> usize {
        let head = self.text[..at].trim_end_matches(|c| !letter(c));
        head.trim_end_matches(letter).len()
    }

    fn word_after(&self, at: usize) -> usize {
        let tail = self.text[at..].trim_start_matches(|c| !letter(c));
        self.text.len() - tail.trim_start_matches(letter).len()
    }

    /// Takes out what is selected or, when nothing is, what lies between the caret and `to`.
    fn erase(&mut self, to: usize) {
        if self.selected().is_empty() {
            self.anchor = to;
        }
        if !self.selected().is_empty() {
            self.insert("");
        }
    }

    /// Does what a key does to a text; false when it is none of those.
    pub fn key(&mut self, Shortcut { mods, key }: Shortcut) -> bool {
        let selected = self.selected();
        let end = self.text.len();
        match key {
            KeyCode::Named(Key::Left) => {
                let to = match () {
                    () if mods.cmd => 0,
                    () if mods.alt => self.word_before(self.caret),
                    () if !selected.is_empty() && !mods.shift => selected.start,
                    () => self.before(),
                };
                self.jump(to, mods.shift);
            }
            KeyCode::Named(Key::Right) => {
                let to = match () {
                    () if mods.cmd => end,
                    () if mods.alt => self.word_after(self.caret),
                    () if !selected.is_empty() && !mods.shift => selected.end,
                    () => self.after(),
                };
                self.jump(to, mods.shift);
            }
            KeyCode::Named(Key::Home) => self.jump(0, mods.shift),
            KeyCode::Named(Key::End) => self.jump(end, mods.shift),
            KeyCode::Named(Key::Backspace) => self.erase(match () {
                () if mods.cmd => 0,
                () if mods.alt => self.word_before(self.caret),
                () => self.before(),
            }),
            KeyCode::Named(Key::Delete) => self.erase(match () {
                () if mods.alt => self.word_after(self.caret),
                () => self.after(),
            }),
            // The keys of old terminals, which the system's fields know.
            KeyCode::Char(c) if mods.ctrl && !mods.cmd && !mods.alt => match c {
                'a' => self.jump(0, mods.shift),
                'e' => self.jump(end, mods.shift),
                'k' => {
                    self.jump(self.caret, false);
                    self.erase(end);
                }
                _ => return false,
            },
            KeyCode::Char(c) if mods.cmd && !mods.ctrl && !mods.alt && !mods.shift => match c {
                'a' => self.select_all(),
                'c' if !selected.is_empty() => mac::clip_text(&self.text[selected]),
                'x' if !selected.is_empty() => {
                    mac::clip_text(&self.text[selected]);
                    self.insert("");
                }
                'z' => {
                    if let Some(text) = self.undo.pop() {
                        self.set(&text);
                    }
                }
                _ => return false,
            },
            _ => return false,
        }
        true
    }

    /// The caret's place nearest to `x` from the text's start.
    fn near(&self, x: f32) -> usize {
        let places = self.text.grapheme_indices(true).map(|(at, _)| at);
        places
            .chain([self.text.len()])
            .min_by(|&a, &b| {
                let far = |at: usize| (self.carets.get(at).unwrap_or(&0.0) - x).abs();
                far(a).total_cmp(&far(b))
            })
            .unwrap_or(0)
    }

    /// The bar at its caret, as the field was last shown with its left upper corner at (x, y), `h`
    /// high.
    pub fn bar(&self, ink: &Ink, (x, y): (f32, f32), h: f32) -> Option<Caret> {
        let left = x + self.at - WIDE / 2.0;
        // The menu's field cuts off what is left of it.
        let cut = if self.look.cuts { (x - left).max(0.0) } else { 0.0 };
        let place = rect(left + cut, half(y), WIDE - cut, h);
        let color = self.look.caret.unwrap_or(ink.accents.accent).of(ink.dark);
        self.bar.then_some(Caret { place, color, since: self.touched })
    }

    /// The same for one that is known by where its caret is: at (x, y).
    pub fn bar_at(&self, ink: &Ink, (x, y): (f32, f32), h: f32) -> Option<Caret> {
        self.bar(ink, (x - self.at, y), h)
    }

    /// It has no bar until it is shown again.
    pub fn out_of_sight(&mut self) {
        self.bar = false;
    }

    /// Follows a press at `x` from the field's left edge while the pointer is down.
    fn point(&mut self, x: f32, clicks: u32) {
        let at = self.near(x + self.scroll);
        match clicks {
            0 => self.caret = at,
            1 => self.jump(at, false),
            2 => {
                self.anchor = self.word_before(self.word_after(at));
                self.caret = self.word_after(self.anchor);
            }
            _ => self.select_all(),
        }
    }

    /// What of the field a picture shows; for a part on glass, that is drawn only when it
    /// changes.
    pub fn view(&mut self, size: f32, width: f32, prompt: &'static str, active: bool) -> FieldView {
        let font = Font::new(size, 400);
        let mut text = self.text.clone();
        let selected = self.selected();
        let mut caret = self.caret;
        let mut composed = None;
        if !self.preedit.is_empty() {
            text.replace_range(selected.clone(), &self.preedit);
            caret = selected.start + self.preedit_at;
            composed = Some(selected.start..selected.start + self.preedit.len());
        }
        if text.is_empty() {
            self.carets.clear();
            self.carets.push(0.0);
        } else {
            mac::text_carets(&text, font, &mut self.carets);
        }
        let place = |at: usize| self.carets[at];
        let (x, wide, room) = (place(caret), place(text.len()), width - WIDE);
        self.scroll = if wide <= room {
            0.0
        } else {
            self.scroll.max(x - room).min(x).min(wide - room)
        };
        let off = half(self.scroll);
        let span = |r: std::ops::Range<usize>| (place(r.start) - off, place(r.end) - off);
        // Of a long text, only what shows becomes a picture.
        let mut start = 0.0;
        let mut shown = 0..text.len();
        if wide > room {
            let ends = || text.char_indices().map(|(at, _)| at);
            shown.start = ends().take_while(|&at| place(at) <= off).last().unwrap_or(0);
            shown.end = ends().find(|&at| place(at) > off + width).unwrap_or(text.len());
            start = place(shown.start);
        }
        self.at = x - off;
        self.bar = active && selected.is_empty();
        FieldView {
            selected: (active && composed.is_none() && !selected.is_empty())
                .then(|| span(selected.clone())),
            composed: composed.map(span),
            at: x - off,
            x: start - off,
            text: text[shown].to_owned(),
            font,
            width,
            prompt,
            look: self.look,
        }
    }

    /// The field in the window: shows it and lets the pointer select. Gives where the caret is.
    pub fn show(&mut self, pen: &mut Pen<'_, '_>, r: Rect, prompt: &'static str, active: bool, size: f32) -> f32 {
        let area = pen.cover("field", rect(r.x - 4.0, r.y, r.w + 4.0, r.h));
        self.show_in(pen, &area, r, prompt, active, size)
    }

    /// The same for one that is pressed in `area`.
    pub fn show_in(
        &mut self,
        pen: &mut Pen<'_, '_>,
        area: &Response,
        r: Rect,
        prompt: &'static str,
        active: bool,
        size: f32,
    ) -> f32 {
        let view = self.view(size, r.w, prompt, active);
        let down = pen.ui.input().down;
        if let Some((x, _)) = pen.ui.pointer() {
            if pen.struck(area) {
                let count = self.presses.press(x);
                self.point(x - r.x, count);
            } else if self.presses.held && down && self.presses.count == 1 {
                self.point(x - r.x, 0);
            }
        }
        self.presses.held &= down;
        view.draw(pen, r.x, r.y, r.h);
        r.x + view.at
    }
}

#[derive(Clone, PartialEq)]
pub struct FieldView {
    text: String,
    prompt: &'static str,
    font: Font,
    look: Look,
    width: f32,
    /// Where the text starts.
    x: f32,
    selected: Option<(f32, f32)>,
    composed: Option<(f32, f32)>,
    /// Where the caret is, which is no part of the picture.
    pub at: f32,
}

impl FieldView {
    pub fn draw(&self, pen: &mut Pen<'_, '_>, x: f32, y: f32, h: f32) {
        // A letter reaches over the edge a little.
        const EDGE: f32 = 2.0;
        pen.within(rect(x - EDGE, y, self.width + 2.0 * EDGE, h), 0.0, |pen| {
            if self.text.is_empty() {
                pen.text(EDGE, 0.0, self.prompt, self.font, ink::TERTIARY);
            } else {
                if let Some((a, b)) = self.selected {
                    pen.fill(rect(EDGE + a, 0.0, b - a, h), 0.0, pen.ink.accents.picked);
                }
                pen.text(EDGE + self.x, 0.0, &self.text, self.font, self.look.text);
                if let Some((a, b)) = self.composed {
                    pen.fill(rect(EDGE + a, h - 2.0, b - a, 1.0), 0.0, ink::PRIMARY);
                }
            }
        });
    }
}
