//! The field that records a shortcut, and the bubble beside it.

use std::time::{Duration, Instant};

use cpui::{FillRule, Path, Rect};

use super::form::{BAR, CROSS, Form, NOTE, Row, SMALL};
use crate::glass::{Glass, Pane, View};
use crate::ink::{self, Lines, Tone, half};
use crate::items::{self, Items};
use crate::motion;
use crate::mac::{self, Font};
use crate::parts::{ROW, caps_of};
use crate::pen::{Pen, contains, rect};
use crate::store::Store;
use crate::words::t;

/// The fields for an alias and for a shortcut.
pub const FIELD: (f32, f32) = (120.0, 24.0);
/// The launcher's own shortcut, which has a usual one: so that none is a value of its own.
pub const LAUNCHER: &str = "hotkey.launcher";
const USUAL: (i32, i32) = (49, mac::OPT);
const NONE: &str = "-";

/// Told while somebody else has the shortcut that was typed.
struct Taken {
    keys: String,
    by: String,
    since: Instant,
}

const TELLS: Duration = Duration::from_millis(1500);

/// A shortcut that is being recorded.
struct Take {
    /// The setting it is for.
    key: String,
    /// The modifiers that are down.
    held: i32,
    taken: Option<Taken>,
    /// Where its field is in the window, if it was drawn.
    field: Option<Rect>,
}

/// Where the bubble is.
#[derive(Clone, Copy)]
struct Stand {
    glass: Rect,
    /// The middle of the field its pointer points at.
    x: f32,
    /// It is above the field.
    above: bool,
}

impl Stand {
    /// Beside a field in a window so wide.
    fn at(field: Rect, window: f32) -> Stand {
        let (w, h) = Bubble::SIZE;
        const FAR: f32 = 6.0 + Bubble::TIP;
        let above = field.y - BAR >= h + FAR;
        let middle = field.x + field.w / 2.0;
        let x = (middle - w / 2.0).min(window - 4.0 - w);
        let y = if above { field.y - FAR - h } else { field.bottom() + FAR };
        Stand {
            glass: rect(x, y, w, h),
            x: middle,
            above,
        }
    }

    /// Its pointer's end, from which it grows.
    fn root(&self) -> (f32, f32) {
        let r = self.glass;
        let y = if self.above { r.bottom() + Bubble::TIP } else { r.y - Bubble::TIP };
        (r.x + r.w / 2.0, y)
    }
}

const SLOT: i32 = 1;

pub struct Recorder {
    take: Option<Take>,
    bubble: Glass<Bubble>,
    /// It stays a moment after the recording, on its way out.
    stand: Option<Stand>,
}

impl Default for Recorder {
    fn default() -> Recorder {
        Recorder {
            take: None,
            bubble: Glass::new(Pane::Slot(SLOT)),
            stand: None,
        }
    }
}

fn shortcut(store: &Store, key: &str) -> Option<(i32, i32)> {
    match store.get(key) {
        "" if key == LAUNCHER => Some(USUAL),
        value => items::keys_of(value),
    }
}

fn forget(store: &mut Store, key: &str) {
    store.put(key, if key == LAUNCHER { NONE } else { "" });
}

/// Who has this shortcut besides `own`.
fn owner(store: &Store, items: &Items, own: &str, keys: (i32, i32)) -> Option<String> {
    if own != LAUNCHER && shortcut(store, LAUNCHER) == Some(keys) {
        return Some(t("Show Launcher").to_owned());
    }
    let others = store.below("hotkey.").filter(|(key, value)| {
        own.strip_prefix("hotkey.") != Some(key) && items::keys_of(value) == Some(keys)
    });
    others.filter_map(|(key, _)| items.get(key)).map(|entry| entry.name.to_string()).next()
}

/// The look of a field that has no text of its own but `prompt`.
pub fn plain_field(pen: &mut Pen<'_, '_>, (x, y): (f32, f32), prompt: &str) {
    let r = rect(x, y, FIELD.0, FIELD.1);
    pen.fill(r, 6.0, ink::BOX);
    pen.outline(r, 6.0, ink::STROKE);
    pen.text(x + 7.0, y + 5.5, prompt, SMALL, ink::SECONDARY);
}

impl Recorder {
    pub fn records(&self) -> bool {
        self.take.is_some()
    }

    fn start(&mut self, key: &str) {
        self.take = Some(Take {
            key: key.to_owned(),
            held: 0,
            taken: None,
            field: None,
        });
        mac::record(true);
    }

    pub fn stop(&mut self) {
        if self.take.take().is_some() {
            mac::record(false);
        }
    }

    /// Takes a key while a shortcut is recorded; `code` is none when only the modifiers changed.
    pub fn press(&mut self, store: &mut Store, items: &Items, code: Option<i32>, mods: i32) {
        const ESCAPE: i32 = 53;
        const DELETE: [i32; 2] = [51, 117];
        let Some(take) = &mut self.take else {
            return;
        };
        let Some(code) = code else {
            take.held = mods;
            return;
        };
        match (mods, code) {
            (0, ESCAPE) => return self.stop(),
            (0, code) if DELETE.contains(&code) => {
                forget(store, &take.key);
                return self.stop();
            }
            _ => {}
        }
        // A letter alone, or with ⇧, is for typing. That holds for F too: F1 is the shortest name of a function key.
        let bare = mods & (mac::CMD | mac::OPT | mac::CTRL) == 0;
        let name = mac::key_name(code);
        if bare && (name.len() < 2 || !name.starts_with('F')) {
            return;
        }
        if let Some(by) = owner(store, items, &take.key, (code, mods)) {
            take.taken = Some(Taken {
                keys: items::key_words(code, mods),
                by,
                since: Instant::now(),
            });
        } else {
            store.put(&take.key, &format!("{code}|{mods}"));
            self.stop();
        }
    }

    /// The field that shows the shortcut of the setting `key` and records another one.
    pub fn field(&mut self, form: &mut Form<'_, '_, '_>, row: Row, store: &mut Store, key: &str, at: (f32, f32)) {
        const FIELD_PART: u8 = 11;
        const CROSS_PART: u8 = 12;
        let (x, y) = at;
        let r = rect(x, y, FIELD.0, FIELD.1);
        let on = self.take.as_ref().is_some_and(|take| take.key == key);
        let area = form.area(row, FIELD_PART, r);
        match shortcut(store, key) {
            None if on => plain_field(form.pen, at, t("Waiting for a shortcut…")),
            None => plain_field(form.pen, at, t("Record Hotkey")),
            Some((code, mods)) => {
                plain_field(form.pen, at, "");
                caps(form.pen, (x + r.w / 2.0, y + 4.0), &items::key_words(code, mods), CAPS);
                let over = form.pen.ui.pointer().is_some_and(|at| {
                    let (left, top) = form.in_window((x, y));
                    contains(rect(left, top, r.w, r.h), at) && at.1 >= BAR
                });
                let over = over && !form.off();
                let share = form.pen.ui.animate_with(("cross", key), f32::from(over), motion::hover());
                let cross = (CROSS, NOTE, ink::LABEL_3.fade(share));
                if share > 0.0 && form.mini(row, CROSS_PART, (x + r.w - 25.5, y), cross) && over {
                    forget(store, key);
                }
            }
        }
        if area.is_some_and(|area| area.clicked()) {
            if on { self.stop() } else { self.start(key) }
        }
        if let Some(take) = self.take.as_mut().filter(|take| take.key == key) {
            let (x, y) = form.in_window((x, y));
            take.field = Some(rect(x, y, r.w, r.h));
        }
    }

    /// After the page was drawn: shows the bubble at the field. One that is gone, or a press beside
    /// it, ends the recording.
    pub fn show(&mut self, pen: &mut Pen<'_, '_>) {
        let field = self.take.as_mut().and_then(|take| take.field.take());
        let beside = |field: &Rect| {
            let pressed = pen.ui.pointer().filter(|_| pen.ui.input().pressed);
            pressed.is_some_and(|at| !contains(*field, at))
        };
        if let Some((field, take)) = field.filter(|field| !beside(field)).zip(self.take.as_mut()) {
            if let Some(taken) = &take.taken {
                match TELLS.checked_sub(taken.since.elapsed()) {
                    Some(left) => pen.ui.request_repaint_after(left),
                    None => take.taken = None,
                }
            }
            let stand = Stand::at(field, pen.ui.window_size().0);
            self.stand = Some(stand);
            self.bubble.show(pen.ink, stand.glass, 16.0, Bubble::of(take));
        } else {
            self.stop();
        }
        let on = self.records();
        let share = pen.ui.animate_with("bubble", f32::from(on), motion::bubble(on));
        let Some(stand) = self.stand.filter(|_| on || share > 0.0) else {
            self.stand = None;
            return self.bubble.hide();
        };
        let scale = 0.5 + 0.5 * share;
        mac::glass_pop(SLOT, scale, share, stand.root());
        tip(pen, stand, scale, share);
    }
}

// --- caps -------------------------------------------------------------------------------------

/// How caps look: their letters, height, corners and gap, how far down the letters are, and the
/// tones of both.
struct Caps {
    font: Font,
    high: f32,
    radius: f32,
    gap: f32,
    down: f32,
    back: Tone,
    letters: Tone,
}

const CAPS: Caps = Caps {
    font: SMALL,
    high: 16.0,
    radius: 4.0,
    gap: 4.0,
    down: 1.5,
    back: ink::LABEL.fade(0.08),
    letters: ink::LABEL_2,
};

/// The large ones in the bubble.
const LARGE: Caps = Caps {
    font: ROW,
    high: 22.0,
    radius: 6.0,
    gap: 6.0,
    down: 3.0,
    back: ink::SURFACE,
    letters: ink::SECONDARY,
};

/// Draws caps with their middle at `x`.
fn caps(pen: &mut Pen<'_, '_>, (x, y): (f32, f32), keys: &str, look: Caps) {
    let mut wide =
        |cap| (pen.ink.text(cap, look.font, 0.0, look.letters).width + 8.0).max(look.high);
    let all: f32 = caps_of(keys).map(|cap| wide(cap) + look.gap).sum();
    let mut x = half(x - (all - look.gap) / 2.0);
    for cap in caps_of(keys) {
        let letters = pen.ink.text(cap, look.font, 0.0, look.letters);
        let w = (letters.width + 8.0).max(look.high);
        pen.fill(rect(x, y, w, look.high), look.radius, look.back);
        pen.put(&letters, half(x + (w - letters.width) / 2.0), y + look.down);
        x += w + look.gap;
    }
}

// --- the bubble -------------------------------------------------------------------------------

#[derive(PartialEq)]
struct Bubble {
    keys: String,
    text: String,
    /// Somebody else has the shortcut.
    taken: bool,
    /// The keys are only an example.
    hint: bool,
}

impl Bubble {
    const SIZE: (f32, f32) = (176.0, 89.0);
    /// How far its pointer reaches.
    const TIP: f32 = 7.0;

    fn of(take: &Take) -> Bubble {
        let (keys, text) = match &take.taken {
            Some(taken) => (taken.keys.clone(), taken.by.clone()),
            None if take.held != 0 => (items::mod_words(take.held), t("Press another key").to_owned()),
            None => ("⌥A".to_owned(), t("Type a shortcut").to_owned()),
        };
        Bubble {
            keys,
            text,
            taken: take.taken.is_some(),
            hint: take.taken.is_none() && take.held == 0,
        }
    }
}

impl View for Bubble {
    fn draw(&self, pen: &mut Pen<'_, '_>) {
        const ESC: Font = Font::new(10.0, 500);
        let (w, _) = Bubble::SIZE;
        pen.faded(if self.hint { 0.5 } else { 1.0 }, |pen| {
            caps(pen, (w / 2.0, 23.5), &self.keys, LARGE);
        });
        let shape = Lines {
            width: w - 16.0,
            most: 2,
            leading: 13.0,
        };
        let tone = if self.taken { ink::ORANGE } else { ink::SECONDARY };
        let text = pen.ink.paragraph(&self.text, SMALL.with(mac::CENTER), shape, tone);
        pen.put(&text, 8.0, half(51.5 + (28.0 - text.height) / 2.0));
        pen.faded(0.7, |pen| {
            let esc = pen.ink.text(t("esc"), ESC, 0.0, ink::SECONDARY);
            pen.fill(rect(8.0, 6.0, esc.width + 8.0, 15.0), 6.0, ink::SURFACE);
            pen.put(&esc, 12.0, 7.0);
        });
    }
}

/// The glass has round corners only, so its pointer is drawn below it, in its color.
fn tip(pen: &mut Pen<'_, '_>, stand: Stand, scale: f32, share: f32) {
    const GLASS: Tone = Tone::pair(0xff2a_2a2c, 0xffff_ffff); // drawn by the system: glass over the page
    let color = ink::color(GLASS.fade(share).of(pen.ink.dark));
    let (root, r) = (stand.root(), stand.glass);
    let from = if stand.above { r.bottom() - 0.5 } else { r.y + 0.5 };
    let near = root.1 + (from - root.1) * 0.17;
    let at = |x: f32, y: f32| {
        (root.0 + (stand.x + x - root.0) * scale, root.1 + (y - root.1) * scale)
    };
    let (w, h) = pen.ui.window_size();
    pen.paint(rect(0.0, 0.0, w, h), |p| {
        let [a, b, c, d, e] =
            [at(-7.5, from), at(-1.5, near), at(0.0, root.1), at(1.5, near), at(7.5, from)];
        let mut path = Path::new();
        path.move_to(a.0, a.1);
        path.line_to(b.0, b.1).quad_to(c.0, c.1, d.0, d.1).line_to(e.0, e.1).close();
        p.fill_path(&path, FillRule::NonZero, color);
    });
}
