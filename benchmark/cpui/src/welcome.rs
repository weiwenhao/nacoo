//! The guide a first launch opens with, a process of its own: the welcome, the permission to paste,
//! the launcher's shortcut.

use std::cell::Cell;
use std::fs;
use std::rc::Rc;
use std::time::{Duration, Instant};

use cpui::{App, AppControl, Color, Key, KeyCode, Options, Response, Shortcut, Ui, Waker, Window};

use crate::glass::{Glass, Pane, View};
use crate::inbox::Inbox;
use crate::ink::{self, Ink, Lines, Tone, half};
use crate::items::{self, Items, LAUNCHER_KEYS};
use crate::mac::{self, Event, Font, Holder};
use crate::motion;
use crate::own_text;
use crate::palette::SIZE;
use crate::parts::{ROW, caps_of};
use crate::pen::{Pen, rect};
use crate::store::Store;
use crate::words::{self, t, tf};

const TITLE: &str = "Nacoo";

/// The file that says the guide was there. It is made when its window closes: who ends the program
/// before sees it again.
pub const SEEN: &str = "onboarded";

/// Above the line over the buttons.
const PAGE: f32 = 398.0;
const MID: f32 = SIZE.0 / 2.0;

/// The color of the first part of the mark, and the same on its way to the color of text, as
/// SwiftUI mixes them.
const BRAND: Tone = Tone::one(0xffff_4a24); // nacoo's own
const EMBLEM: Tone = Tone::pair(0xf0ff_957c, 0xf08b_240f); // nacoo's own
const DOT: Tone = Tone::ink(0.18, 0.18);

const HEADING: Font = Font::new(34.0, 700);
const LETTERS: Font = Font::new(15.0, 400);

#[derive(Clone, Copy, PartialEq, Eq)]
enum Step {
    Welcome,
    Access,
    Ready,
}

impl Step {
    const ALL: [Step; 3] = [Step::Welcome, Step::Access, Step::Ready];

    fn beside(self, by: isize) -> Step {
        let at = (self as usize).saturating_add_signed(by);
        Step::ALL[at.min(Step::ALL.len() - 1)]
    }

    /// How much of it is there, `at` a place on the way from page to page.
    fn there(self, at: f32) -> f32 {
        (1.0 - (at - self as usize as f32).abs()).max(0.0)
    }
}

// --- the welcome ------------------------------------------------------------------------------

const MARK: f32 = 84.0;
const MARK_TOP: f32 = 51.0;

/// The rows with what nacoo has: how wide they are, a badge, and from one to the next.
const WIDE: f32 = 576.0;
const BADGE: f32 = 37.0;
const EACH: f32 = 45.0;
/// Points a second.
const SPEED: f32 = 13.0;

/// The symbols of the settings' pages, the commands and some of what the system can be asked to do.
const ROWS: [[&str; 13]; 2] = [
    [
        "list.clipboard.fill",
        "face.smiling.inverse",
        "doc.text.magnifyingglass",
        "plus.forwardslash.minus",
        "square.grid.2x2.fill",
        "gearshape.fill",
        "lock.fill",
        "moon.zzz.fill",
        "playpause.fill",
        "speaker.wave.2.fill",
        "mic.slash.fill",
        "circle.lefthalf.filled",
        "trash.fill",
    ],
    [
        "terminal.fill",
        "bolt.fill",
        "arrow.right.doc.on.clipboard",
        "macwindow.on.rectangle",
        "display",
        "squares.leading.rectangle.fill",
        "eye.circle.fill",
        "eject.fill",
        "bell.slash.fill",
        "arrow.turn.down.right",
        "keyboard",
        "lock.shield.fill",
        "power",
    ],
];

/// `began` is when the rows begin to move: when the window is there.
fn draw_welcome(pen: &mut Pen<'_, '_>, began: Option<Instant>) {
    const TITLE: Font = Font::new(42.0, 700);
    const HIGH: f32 = 80.0;
    let mark = pen.ink.picture(":mark", (MARK, MARK), true);
    pen.put(&mark, MID - MARK / 2.0, MARK_TOP);
    pen.center(MID, 162.5, t("Welcome to Nacoo"), TITLE, ink::LABEL);
    pen.center(MID, 220.0, t("Everything on your Mac, one keystroke away."), LETTERS, ink::LABEL_2);

    let now = Instant::now();
    let moves = pen.ink.moves;
    if let Some(began) = began.filter(|_| moves) {
        match began.checked_duration_since(now) {
            Some(left) => pen.ui.request_repaint_after(left),
            None => pen.ui.request_repaint(),
        }
    }
    let gone = began.map_or(0.0, |began| now.saturating_duration_since(began).as_secs_f32());
    pen.within(rect(MID - WIDE / 2.0, 267.0, WIDE, HIGH), 0.0, |pen| {
        let all = EACH * ROWS[0].len() as f32;
        let round = |speed: f32| if moves { gone * speed % all } else { 0.0 };
        draw_badges(pen, 0, -round(SPEED));
        // Without motion there is no second round to the left.
        let second = round(SPEED * 0.85) - if moves { all } else { 0.0 };
        draw_badges(pen, 1, second - EACH / 2.0);
        fade_ends(pen, HIGH);
    });
}

fn draw_badges(pen: &mut Pen<'_, '_>, row: usize, from: f32) {
    const SYMBOL: Font = Font::new(14.0, 500);
    let y = (BADGE + 6.0) * row as f32;
    let symbols = ROWS[row].iter().cycle();
    for (at, symbol) in symbols.take(ROWS[row].len() * 2 + 1).enumerate() {
        let x = from + EACH * at as f32;
        if x > -BADGE && x < WIDE {
            let badge = pen.ink.picture(":badge", (BADGE, BADGE), true);
            pen.put(&badge, x, y);
            let pic = pen.ink.symbol(symbol, SYMBOL, BRAND);
            pen.put(&pic, x + (BADGE - pic.width) / 2.0, y + (BADGE - pic.height) / 2.0);
        }
    }
}

/// The rows come out of nothing at one end and go there at the other.
fn fade_ends(pen: &mut Pen<'_, '_>, high: f32) {
    const STRIP: f32 = 2.0;
    let wide = WIDE * 0.22;
    pen.paint(rect(0.0, 0.0, WIDE, high), |p| {
        let mut x = 0.0;
        while x < wide {
            let way = (x + STRIP / 2.0) / wide;
            let much = way * way * (3.0 - 2.0 * way);
            p.dissolve(rect(x, 0.0, STRIP, high), much, much);
            p.dissolve(rect(WIDE - x - STRIP, 0.0, STRIP, high), much, much);
            x += STRIP;
        }
    });
}

// --- the permission ---------------------------------------------------------------------------

fn draw_access(pen: &mut Pen<'_, '_>, granted: bool) {
    const EMBLEM_FONT: Font = Font::new(30.0, 600);
    const SMALL: Font = Font::new(12.0, 400);
    const WIDTH: f32 = 460.0;
    const GAP: f32 = 8.0;
    let shape = Lines {
        width: WIDTH,
        most: 0,
        leading: 20.0,
    };
    let more = t("Allow Nacoo to paste clipboard items and emoji in other apps.");
    let more = pen.ink.paragraph(more, LETTERS.with(mac::CENTER), shape, ink::LABEL_2);
    let tall = 133.0 + more.height - 2.0 + 20.0 + 27.0;
    let mut y = half((PAGE - tall) / 2.0);
    let circle = rect(MID - 30.0, y, 60.0, 60.0);
    pen.fill(circle, 30.0, BRAND.fade(0.14));
    pen.symbol(circle, "accessibility", EMBLEM_FONT, EMBLEM);
    y += 80.0;
    pen.center(MID, y, t("Paste in Active App"), HEADING, ink::LABEL);
    y += 53.0;
    pen.put(&more, MID - WIDTH / 2.0, y - 1.0);
    y += more.height - 2.0 + 20.0;

    let (symbol, says, tone) = match granted {
        true => ("checkmark.circle.fill", "Granted", ink::GREEN),
        false => ("circle.dashed", "Not granted", ink::LABEL_2),
    };
    let what = pen.ink.text(t("Accessibility"), Font::new(12.0, 500), 0.0, ink::LABEL);
    let dot = pen.ink.text("·", SMALL, 0.0, ink::LABEL);
    let sign = pen.ink.symbol(symbol, SMALL, tone);
    let state = pen.ink.text(t(says), SMALL, 0.0, tone);
    let parts = [(&what, 6.0), (&dot, 6.0), (&sign, half((27.0 - sign.height) / 2.0)), (&state, 6.0)];
    let wide = parts.iter().map(|(pic, _)| pic.width + GAP).sum::<f32>() - GAP + 24.0;
    let mut x = half(MID - wide / 2.0);
    pen.fill(rect(x, y, wide, 27.0), 13.5, ink::BOX);
    x += 12.0;
    for (pic, down) in parts {
        pen.put(pic, x, y + down);
        x += pic.width + GAP;
    }
}

// --- the shortcut -----------------------------------------------------------------------------

/// What the launcher gets if it has none.
const SUGGESTED: (i32, i32) = (49, mac::CMD);

/// A shortcut that was typed but belongs to somebody.
struct Refused {
    keys: (i32, i32),
    by: String,
    since: Instant,
}

/// How long it is told that something did not go.
const REFUSED: Duration = Duration::from_millis(1500);
const FAILED: Duration = Duration::from_secs(3);

/// The launcher's shortcut, as the last page shows and takes it.
#[derive(Default)]
struct Keys {
    /// It is listened for, which it is as long as its page is in front.
    listens: bool,
    /// The modifiers that are down.
    held: i32,
    /// Who has the shown shortcut. The launcher's own do not answer while it is listened for, so
    /// what is taken then is taken by somebody else.
    holder: Holder,
    refused: Option<Refused>,
    /// The launcher's shortcut before it got Spotlight's, if it did.
    replaced: Option<Option<(i32, i32)>>,
    /// When Spotlight's could not be changed.
    failed: Option<Instant>,
    /// When the launcher's own shortcut was pressed.
    confirmed: Option<Instant>,
}

/// What is to be known of the shortcut.
enum Note {
    Failed,
    Refused,
    Taken,
    Spotlight,
    Suggestion,
    Replaced,
}

/// What was clicked on the page of the shortcut.
enum Deed {
    Replace,
    Use,
    Undo,
    Login,
}

impl Keys {
    /// The launcher's shortcut, or the one it could have.
    fn shown(store: &Store) -> (i32, i32) {
        items::shortcut(store, LAUNCHER_KEYS).unwrap_or(SUGGESTED)
    }

    fn is_set(store: &Store) -> bool {
        items::shortcut(store, LAUNCHER_KEYS).is_some()
    }

    fn refresh(&mut self, store: &Store, items: &Items) {
        if self.confirmed.is_some() || !self.listens {
            return;
        }
        let keys = Keys::shown(store);
        self.holder = match items.owner(store, LAUNCHER_KEYS, keys) {
            Some(_) => Holder::Somebody,
            None => mac::holder(keys),
        };
    }

    fn assign(&mut self, store: &mut Store, items: &Items, keys: Option<(i32, i32)>) {
        items::put_shortcut(store, LAUNCHER_KEYS, keys);
        self.refresh(store, items);
    }

    fn listen(&mut self, on: bool) {
        self.listens = on;
        self.held = 0;
        self.refused = None;
        mac::record(on);
    }

    fn typed(&mut self, store: &mut Store, items: &Items, keys: (i32, i32)) {
        if Keys::is_set(store) && keys == Keys::shown(store) {
            if self.holder == Holder::Nobody {
                self.confirmed = Some(Instant::now());
            }
            return;
        }
        let by = items.owner(store, LAUNCHER_KEYS, keys);
        let other = || (mac::holder(keys) != Holder::Nobody).then(|| t("macOS or another app").to_owned());
        match by.or_else(other) {
            Some(by) => {
                self.refused = Some(Refused {
                    keys,
                    by,
                    since: Instant::now(),
                });
            }
            None => self.assign(store, items, Some(keys)),
        }
    }

    fn replace_spotlight(&mut self, store: &mut Store, items: &Items) {
        let keys = Keys::shown(store);
        if mac::spotlight(None) != Some(keys) {
            return self.refresh(store, items);
        }
        if mac::spotlight(Some(false)).is_some() {
            self.failed = Some(Instant::now());
        } else if mac::holder(keys) != Holder::Nobody {
            mac::spotlight(Some(true));
            self.holder = Holder::Somebody;
        } else {
            self.replaced = Some(items::shortcut(store, LAUNCHER_KEYS));
            self.assign(store, items, Some(keys));
        }
    }

    fn undo(&mut self, store: &mut Store, items: &Items) {
        if mac::spotlight(Some(true)).is_none() {
            self.failed = Some(Instant::now());
        } else if let Some(before) = self.replaced.take() {
            self.assign(store, items, before);
        }
    }

    /// Forgets what was told for long enough; gives when the next of it is.
    fn settle(&mut self) -> Option<Duration> {
        let left = |since: Instant, tells: Duration| tells.checked_sub(since.elapsed());
        let refused = self.refused.as_ref().and_then(|refused| left(refused.since, REFUSED));
        let failed = self.failed.and_then(|since| left(since, FAILED));
        if refused.is_none() {
            self.refused = None;
        }
        if failed.is_none() {
            self.failed = None;
        }
        refused.into_iter().chain(failed).min()
    }

    fn note(&self, store: &Store) -> Option<Note> {
        match self.holder {
            _ if self.failed.is_some() => Some(Note::Failed),
            _ if self.refused.is_some() => Some(Note::Refused),
            Holder::Somebody => Some(Note::Taken),
            Holder::Spotlight => Some(Note::Spotlight),
            Holder::Nobody if !Keys::is_set(store) => Some(Note::Suggestion),
            Holder::Nobody => self.replaced.map(|_| Note::Replaced),
        }
    }
}

/// The keys of a shortcut with a blank between them.
fn spelled((code, mods): (i32, i32)) -> String {
    let keys = items::key_words(code, mods);
    let keys: Vec<String> = caps_of(&keys).map(|cap| tf(cap, &[])).collect();
    keys.join(" ")
}

fn legend(cap: &str) -> Option<&'static str> {
    Some(match cap {
        "⌘" => "command",
        "⌥" => "option",
        "⌃" => "control",
        "⇧" => "shift",
        _ => return None,
    })
}

/// A row of keys, `unit` high.
struct Row<'k> {
    caps: Vec<&'k str>,
    unit: f32,
    /// A plus goes before the last.
    plus: bool,
}

const PLUS: &str = "plus";

impl Row<'_> {
    fn gap(&self) -> f32 {
        self.unit * 0.15
    }

    /// Of a key's own sign.
    fn font(&self, cap: &str) -> Font {
        Font::new(self.unit * if cap.chars().count() > 2 { 0.2 } else { 0.26 }, 400)
    }

    fn plus_font(&self) -> Font {
        Font::new(self.unit * 0.16, 500)
    }

    fn key_width(&self, ink: &mut Ink, cap: &str) -> f32 {
        if cap == "Space" {
            return self.unit * 3.0;
        }
        if legend(cap).is_some() {
            return self.unit * 1.22;
        }
        let sign = ink.text(&tf(cap, &[]), self.font(cap), 0.0, KEY).width;
        (sign + self.unit * 0.3).max(self.unit)
    }

    fn width(&self, ink: &mut Ink) -> f32 {
        let keys: f32 = self.caps.iter().map(|cap| self.key_width(ink, cap) + self.gap()).sum();
        let plus = match self.plus {
            true => ink.symbol(PLUS, self.plus_font(), ink::TERTIARY).width + self.gap(),
            false => 0.0,
        };
        keys - self.gap() + plus
    }

    /// Makes it smaller where it is too wide for the page.
    fn fit(&mut self, ink: &mut Ink, least: f32) {
        for by in [1.0, 0.72, 0.52] {
            self.unit = UNIT * by;
            if by <= least || self.width(ink) <= SIZE.0 - 72.0 {
                break;
            }
        }
    }

    /// `down` says of a key whether it is pressed, by its number.
    fn draw(&self, pen: &mut Pen<'_, '_>, y: f32, down: impl Fn(usize) -> bool) {
        let mut x = half(MID - self.width(pen.ink) / 2.0);
        for (at, cap) in self.caps.iter().enumerate() {
            if self.plus && at + 1 == self.caps.len() {
                let plus = pen.ink.symbol(PLUS, self.plus_font(), ink::TERTIARY);
                pen.put(&plus, x, half(y + (self.unit - plus.height) / 2.0));
                x += plus.width + self.gap();
            }
            let pressed = down(at);
            let share = pen.ui.animate_with(("key", at), f32::from(pressed), motion::key(pressed));
            let wide = self.key_width(pen.ink, cap);
            self.draw_key(pen, cap, (x, y + share), wide, share);
            x += wide + self.gap();
        }
    }

    fn draw_key(&self, pen: &mut Pen<'_, '_>, cap: &str, (x, y): (f32, f32), wide: f32, down: f32) {
        let unit = self.unit;
        for (picture, share) in [(":key", 1.0 - down), (":pressed", down)] {
            if share > 0.0 {
                let pic = pen.ink.picture(picture, (wide, unit), true);
                pen.faded(share.min(1.0), |pen| pen.put(&pic, x, y));
            }
        }
        let tone = if down > 0.5 { PRESSED } else { KEY };
        if let Some(legend) = legend(cap) {
            pen.text(x + unit * 0.15, y + unit * 0.14, cap, Font::new(unit * 0.21, 400), tone);
            let pic = pen.ink.text(legend, Font::new(unit * 0.17, 400), 0.0, tone);
            pen.put(&pic, x + unit * 0.15, half(y + unit * 0.86 - pic.height));
            return;
        }
        let pic = pen.ink.text(&tf(cap, &[]), self.font(cap), 0.0, tone);
        pen.put(&pic, half(x + (wide - pic.width) / 2.0), half(y + (unit - pic.height) / 2.0));
    }
}

const UNIT: f32 = 92.0;
/// What is on a key that rests, or is pressed.
const KEY: Tone = Tone::pair(0xffe0_e0e0, 0xff42_4242);
const PRESSED: Tone = Tone::pair(0xffff_ffff, 0xff1a_1a1a);

/// The page of the shortcut: what it shows, and what was clicked on it.
struct Ready<'s> {
    keys: &'s Keys,
    store: &'s Store,
    login: bool,
    struck: bool,
    deed: Option<Deed>,
}

impl Ready<'_> {
    fn draw(&mut self, pen: &mut Pen<'_, '_>) {
        let (code, mods) = Keys::shown(self.store);
        let set = Keys::is_set(self.store);
        let held = self.keys.held;
        let note = self.keys.note(self.store);

        let words = items::key_words(code, mods);
        let mut row = Row {
            caps: caps_of(&words).collect(),
            unit: UNIT,
            plus: mods != 0,
        };
        row.fit(pen.ink, 0.72);
        // The page is as high as the shortcut's own keys.
        let tall = 99.0 + row.unit + 28.0 + 20.0 + if note.is_some() { CARD.1 + 28.0 } else { 0.0 };
        let mut y = half((PAGE - tall) / 2.0);
        if set && self.keys.holder == Holder::Nobody {
            pen.center(MID, y, t("Try Your Shortcut"), HEADING, ink::LABEL);
            draw_line(pen, y + 51.5, t("Press %@ to open Nacoo, or type a new shortcut."), (code, mods));
        } else {
            pen.center(MID, y, t("Set Up Your Launcher"), HEADING, ink::LABEL);
            let more = t("Type the shortcut you want to open Nacoo with.");
            pen.center(MID, y + 51.5, more, LETTERS, ink::LABEL_2);
        }
        y += 99.0;

        // Others that are held take the shortcut's place.
        let live = held & !mods != 0;
        let others = items::mod_words(held);
        if live {
            row.caps = caps_of(&others).collect();
            row.plus = false;
        }
        row.fit(pen.ink, 0.0);
        let last = row.caps.len() - 1;
        let confirmed = self.keys.confirmed.is_some();
        let down = |at: usize| confirmed || live || at < last && others.contains(row.caps[at]);
        pen.faded(if set || held != 0 { 1.0 } else { 0.55 }, |pen| row.draw(pen, y, down));
        y += row.unit + 28.0;

        if let Some(note) = note {
            self.draw_card(pen, y, &note);
            y += CARD.1 + 28.0;
        }
        self.draw_login(pen, y);
    }

    fn click(&mut self, pen: &Pen<'_, '_>, area: &Response, deed: Deed) {
        self.struck |= pen.struck(area);
        if area.clicked() && self.keys.confirmed.is_none() {
            self.deed = Some(deed);
        }
    }

    /// What is to be known, and what can be done about it.
    fn draw_card(&mut self, pen: &mut Pen<'_, '_>, y: f32, note: &Note) {
        const NAME: Font = Font::new(13.0, 600);
        const MORE: Font = Font::new(12.0, 400);
        const DOES: Font = Font::new(13.0, 500);
        const IN: f32 = 16.0;
        let keys = spelled(Keys::shown(self.store));
        let (title, more, does) = match note {
            Note::Failed => {
                (t("Couldn't change Spotlight's shortcut.").to_owned(), t("Press a different shortcut."), None)
            }
            Note::Refused => {
                let refused = self.keys.refused.as_ref();
                let (keys, by) = refused.map_or((String::new(), ""), |it| (spelled(it.keys), &it.by));
                (tf("%@ is used by %@", &[&keys, by]), t("Press a different shortcut."), None)
            }
            Note::Taken => {
                let more = t("Disable or change it where it’s assigned to use it in Nacoo.");
                (tf("%@ is already in use", &[&keys]), more, None)
            }
            Note::Spotlight => {
                let more = t("Turn off Spotlight’s shortcut and use it for Nacoo.");
                let does = t("Replace Spotlight").to_owned();
                (tf("Spotlight also uses %@", &[&keys]), more, Some((does, Deed::Replace)))
            }
            Note::Suggestion => {
                let more = t("It’s free on this Mac, and you can change it anytime.");
                let does = tf("Use %@", &[&keys]);
                (tf("Open Nacoo with %@?", &[&keys]), more, Some((does, Deed::Use)))
            }
            Note::Replaced => {
                let does = t("Undo").to_owned();
                let more = t("Spotlight’s shortcut is turned off.");
                (tf("%@ now opens Nacoo", &[&keys]), more, Some((does, Deed::Undo)))
            }
        };
        let does = does.map(|(does, deed)| (pen.ink.text(&does, DOES, 0.0, ink::LABEL), deed));
        let wide = does.as_ref().map(|(does, _)| does.width + 28.0);
        let room = CARD.0 - IN * 2.0 - wide.map_or(0.0, |wide| wide + 20.0);
        let shape = Lines {
            width: room,
            most: 0,
            leading: 15.0,
        };
        let more = pen.ink.paragraph(more, MORE, shape, ink::LABEL_2);
        let tall = 46.0 + more.height;
        let card = rect(MID - CARD.0 / 2.0, half(y + (CARD.1 - tall) / 2.0), CARD.0, tall);
        pen.fill(card, 12.0, NOTE);
        pen.border(card, 12.0, 0.5, EDGE);
        let mut x = card.x + IN;
        if matches!(note, Note::Failed | Note::Refused | Note::Taken) {
            let sign = pen.ink.symbol("exclamationmark.triangle.fill", NAME, ink::ORANGE);
            pen.put(&sign, x, half(card.y + 14.0 + (16.0 - sign.height) / 2.0));
            x += sign.width + 6.0;
        }
        pen.cut(x, card.y + 14.0, card.x + IN + room - x, &title, NAME, ink::LABEL);
        pen.put(&more, card.x + IN, card.y + 32.0);
        if let Some((does, deed)) = does {
            let wide = does.width + 28.0;
            let r = rect(card.right() - IN - wide, half(card.y + (tall - 28.0) / 2.0), wide, 28.0);
            let area = pen.cover("does", r);
            let light = pen.ui.animate_with("does", f32::from(area.hovered()), motion::hover());
            let tone = if area.pressed() { BUTTON[2] } else { BUTTON[0].mix(BUTTON[1], light) };
            pen.fill(r, 14.0, tone);
            pen.put(&does, r.x + 14.0, r.y + 6.0);
            self.click(pen, &area, deed);
        }
    }

    fn draw_login(&mut self, pen: &mut Pen<'_, '_>, y: f32) {
        const KNOB: Tone = Tone::pair(0xffe3_e3e3, 0xffff_ffff); // drawn by the system
        let label = pen.ink.text(t("Launch at login"), ROW, 0.0, ink::LABEL);
        let x = half(MID - (label.width + 8.0 + 44.0) / 2.0);
        pen.put(&label, x, y + 2.0);
        let r = rect(x + label.width + 8.0, y, 44.0, 20.0);
        pen.fill(r, 10.0, if self.login { BRAND } else { ink::TRACK });
        let knob = r.x + if self.login { 16.0 } else { 2.0 };
        let place = pen.ui.stack().absolute().left(knob).top(y + 2.0).w(26.0).h(16.0);
        let shadow = Color::hex(0).alpha(0.08);
        place.rounded(8.0).bg(ink::color(KNOB.of(pen.ink.dark))).shadow(8.0, 2.0, shadow);
        let area = pen.cover("login", r);
        self.click(pen, &area, Deed::Login);
    }
}

/// The card: how wide it is, and the room it has.
const CARD: (f32, f32) = (480.0, 72.0);
const NOTE: Tone = Tone::ink(0.05, 0.04);
const EDGE: Tone = Tone::ink(0.06, 0.06);
/// Its button as it rests, under the pointer and pressed.
const BUTTON: [Tone; 3] = [Tone::ink(0.12, 0.07), Tone::ink(0.16, 0.10), Tone::ink(0.20, 0.13)];

/// A line with the keys of a shortcut in it, which stand out.
fn draw_line(pen: &mut Pen<'_, '_>, y: f32, text: &str, keys: (i32, i32)) {
    let (before, after) = text.split_once("%@").unwrap_or((text, ""));
    let keys = spelled(keys);
    let strong = Font::new(LETTERS.size, 600);
    let parts = [
        pen.ink.text(before, LETTERS, 0.0, ink::LABEL_2),
        pen.ink.text(&keys, strong, 0.0, ink::LABEL),
        pen.ink.text(after, LETTERS, 0.0, ink::LABEL_2),
    ];
    let mut x = half(MID - parts.iter().map(|part| part.width).sum::<f32>() / 2.0);
    for part in parts {
        pen.put(&part, x, y);
        x += part.width;
    }
}

// --- the line of buttons ----------------------------------------------------------------------

const BUTTONS: f32 = 419.0;
const HIGH: f32 = 36.0;
const RETURN: f32 = 18.0;
/// The glass of the button ↵ presses.
const MAIN: i32 = 3;

/// What is on the glass of a button.
#[derive(PartialEq)]
struct Face {
    text: &'static str,
    /// What the text turns into, and how far it has come.
    next: Option<(&'static str, f32)>,
    /// An arrow back stands before it, or ↵ behind.
    back: bool,
    main: bool,
    wide: f32,
    /// How far the light under the pointer has come.
    light: f32,
}

/// What the last button says on a page.
fn main_title(step: Step, granted: bool) -> &'static str {
    match step {
        Step::Access if !granted => t("Grant Access"),
        Step::Ready => t("Get Started"),
        _ => t("Next"),
    }
}

impl Face {
    const FONT: Font = Font::new(12.0, 500);

    /// The last button's, which goes with the turn of the page.
    fn main(ink: &mut Ink, at: f32, granted: bool) -> Face {
        // The pages are few.
        let (page, far) = (at as usize, at.fract());
        let mut face = Face::new(ink, main_title(Step::ALL[page], granted));
        if let Some(next) = Step::ALL.get(page + 1).filter(|_| far > 0.0) {
            let next = Face::new(ink, main_title(*next, granted));
            face.wide += (next.wide - face.wide) * far;
            face.next = Some((next.text, far));
        }
        face.main = true;
        face.wide += 6.0 + RETURN;
        face
    }

    fn new(ink: &mut Ink, text: &'static str) -> Face {
        let wide = 24.0 + ink.text(text, Face::FONT, 0.0, ink::LABEL).width;
        Face {
            text,
            next: None,
            back: false,
            main: false,
            wide,
            light: 0.0,
        }
    }
}

const ARROW: &str = "chevron.left";

impl View for Face {
    fn draw(&self, pen: &mut Pen<'_, '_>) {
        const SIGN: Font = Font::new(10.0, 400);
        const RING: Tone = Tone::one(0x73ff_ffff);
        pen.fill(rect(4.0, 4.0, self.wide - 8.0, 28.0), 14.0, ink::ROW_HOVER.fade(self.light));
        let mut x = 12.0;
        if self.back {
            let arrow = pen.ink.symbol(ARROW, Face::FONT, ink::LABEL);
            pen.put(&arrow, x, half((HIGH - arrow.height) / 2.0));
            x += arrow.width + 6.0;
        }
        let tone = if self.main { ink::WHITE } else { ink::LABEL };
        if let Some((next, far)) = self.next.filter(|(next, _)| *next != self.text) {
            for (text, there) in [(self.text, 1.0 - far), (next, far)] {
                pen.faded(there, |pen| {
                    pen.text(x, 10.5, text, Face::FONT, tone);
                });
            }
        } else {
            pen.text(x, 10.5, self.text, Face::FONT, tone);
        }
        if self.main {
            let sign = rect(self.wide - 12.0 - RETURN, 9.0, RETURN, RETURN);
            pen.border(sign, 6.0, 1.0, RING);
            pen.center(sign.x + RETURN / 2.0, 12.5, "↵", SIGN, ink::WHITE);
        }
    }
}

/// The buttons, each on glass of its own, which comes and goes with its page.
struct Buttons {
    back: Glass<Face>,
    skip: Glass<Face>,
    main: Glass<Face>,
}

/// A button from `x` on, so much of which is `there`; gives what the pointer does with it.
fn draw_button(
    pen: &mut Pen<'_, '_>,
    glass: &mut Glass<Face>,
    slot: i32,
    (x, there): (f32, f32),
    mut face: Face,
) -> Option<Response> {
    if there == 0.0 {
        glass.hide();
        return None;
    }
    let r = rect(x, BUTTONS, face.wide, HIGH);
    let area = pen.cover(("button", slot), r);
    face.light = pen.ui.animate_with(("light", slot), f32::from(area.hovered()), motion::hover());
    glass.show(pen.ink, r, HIGH / 2.0, face);
    mac::glass_pop(slot, 1.0, there, (x, BUTTONS));
    Some(area)
}

/// Where one is: the page's mark is long and glows.
fn draw_dots(pen: &mut Pen<'_, '_>, at: f32) {
    let mut x = MID - 22.0;
    for step in Step::ALL {
        let there = step.there(at);
        let wide = 6.0 + 14.0 * there;
        let tone = DOT.mix(BRAND, there).of(pen.ink.dark);
        let glow = ink::color(BRAND.fade(0.22 + 0.5 * there).of(pen.ink.dark));
        let place = pen.ui.stack().absolute().left(x).top(435.0).w(wide).h(4.0);
        place.rounded(2.0).bg(ink::color(tone)).shadow(8.0 + 4.0 * there, 0.0, glow);
        x += wide + 6.0;
    }
}

// --- the window -------------------------------------------------------------------------------

struct Guide {
    ink: Ink,
    store: Store,
    items: Items,
    inbox: Rc<Inbox>,
    step: Step,
    /// When the rows of the welcome begin to move.
    began: Option<Instant>,
    granted: bool,
    keys: Keys,
    login: bool,
    buttons: Buttons,
    /// The settings this window is made for.
    applied: u32,
    /// The looks of `ink` the engine's theme was last set for.
    looks: u32,
    started: bool,
    over: bool,
    /// The program ended before the guide did.
    ended: Rc<Cell<bool>>,
}

/// Shows the guide until its window is closed.
pub fn run() -> Result<(), cpui::Error> {
    let options = Options::new(TITLE).size(SIZE.0, SIZE.1).transparent(true).visible(false);
    let options = options.fonts(own_text::font_set());
    let store = Store::open();
    words::set_language(store.get("language"));
    let mut items = Items::with_everything();
    if items::scan(&store) {
        items.build(&store);
    }
    let seen = store.path(SEEN);
    let ended = Rc::<Cell<bool>>::default();
    let guide = Guide {
        ink: Ink::default(),
        applied: store.version,
        store,
        items,
        inbox: Rc::default(),
        step: Step::Welcome,
        began: None,
        granted: false,
        keys: Keys::default(),
        login: false,
        buttons: Buttons {
            back: Glass::new(Pane::Slot(0)),
            skip: Glass::new(Pane::Slot(1)),
            main: Glass::new(Pane::Slot(MAIN)),
        },
        looks: 0,
        started: false,
        over: false,
        ended: Rc::clone(&ended),
    };
    cpui::run(options.theme(motion::theme(true)), guide)?;
    if !ended.get() {
        // Without the file it only comes again.
        let _ = fs::write(seen, "");
        mac::tell("guided");
    }
    Ok(())
}

fn may_paste() -> bool {
    mac::allowed(mac::Leave::Paste, false)
}

impl Guide {
    fn start(&mut self, waker: Waker) {
        mac::app(mac::Role::Guide);
        assert!(mac::guide(TITLE, SIZE), "the engine has opened its window");
        self.look();
        self.granted = may_paste();
        self.login = mac::login_item();
        self.inbox.listen(waker);
    }

    fn look(&mut self) {
        let store = &self.store;
        mac::look(store.num("look", 0));
        mac::panel_follow(store.on("cursor.screen", true));
        mac::window_name(t("Welcome to Nacoo"));
        self.ink.look(store.on("motion", true) && !mac::still());
    }

    /// Goes by the settings as they are now, whichever process changed them.
    fn apply(&mut self) {
        if self.applied != self.store.version {
            self.applied = self.store.version;
            words::set_language(self.store.get("language"));
            self.look();
        }
    }

    fn event(&mut self, event: Event) {
        match event {
            Event::Apps => self.items.build(&self.store),
            Event::Look => self.look(),
            Event::Key(None, mods) => self.keys.held = mods,
            Event::Key(Some(code), mods) => {
                const ENTER: [i32; 2] = [36, 76];
                // The keys of a window still do what they do there.
                if mods == 0 && ENTER.contains(&code) {
                    self.go_on();
                }
                if items::binds(code, mods) {
                    self.keys.typed(&mut self.store, &self.items, (code, mods));
                }
            }
            Event::Told(what) => match &*what {
                "settings" => {
                    self.store.read();
                    self.keys.refresh(&self.store, &self.items);
                }
                "held" => self.keys.refresh(&self.store, &self.items),
                "guide" if self.began.is_some() => mac::panel_show(),
                "quit" => {
                    self.ended.set(true);
                    self.over = true;
                }
                _ => {}
            },
            _ => {}
        }
    }

    /// The shortcut is listened for as long as its page is in front; whether that has changed.
    fn listen(&mut self, front: bool) -> bool {
        let on = self.step == Step::Ready && front && self.keys.confirmed.is_none() && !self.over;
        let changed = on != self.keys.listens;
        if changed {
            self.keys.listen(on);
        }
        changed
    }

    /// What the last button does, and ↵.
    fn go_on(&mut self) {
        const PRIVACY: &str = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility";
        match self.step {
            _ if self.keys.confirmed.is_some() => {}
            Step::Access if !self.granted => mac::open(PRIVACY),
            Step::Ready => self.over = true,
            step => self.step = step.beside(1),
        }
    }

    fn key(&mut self, Shortcut { mods, key }: Shortcut) {
        let only_cmd = mods.cmd && !mods.ctrl && !mods.alt && !mods.shift;
        match key {
            KeyCode::Named(Key::Enter) => self.go_on(),
            KeyCode::Char('w') if only_cmd => self.over = true,
            KeyCode::Char('q') if only_cmd => mac::tell("end"),
            _ => {}
        }
    }

    fn act(&mut self, deed: &Deed) {
        let (store, items) = (&mut self.store, &self.items);
        match deed {
            Deed::Replace => self.keys.replace_spotlight(store, items),
            Deed::Use => self.keys.assign(store, items, Some(Keys::shown(store))),
            Deed::Undo => self.keys.undo(store, items),
            Deed::Login => self.login = mac::set_login_item(!self.login),
        }
    }

    // --- drawing ------------------------------------------------------------------------------

    /// Draws a page `x` from its place; gives whether something on it took the press.
    fn draw_page(&mut self, ui: &mut Ui<'_>, step: Step, x: f32, there: f32) -> bool {
        let mut ready = Ready {
            keys: &self.keys,
            store: &self.store,
            login: self.login,
            struck: false,
            deed: None,
        };
        let (ink, began, granted) = (&mut self.ink, self.began, self.granted);
        let page = ui.stack().absolute().left(x).top(0).w(SIZE.0).h(PAGE).opacity(there);
        page.children(|ui| {
            let pen = &mut Pen { ui, ink };
            match step {
                Step::Welcome => draw_welcome(pen, began),
                Step::Access => draw_access(pen, granted),
                Step::Ready => ready.draw(pen),
            }
        });
        let Ready { struck, deed, .. } = ready;
        if let Some(deed) = deed {
            self.act(&deed);
            ui.request_repaint();
        }
        struck
    }

    /// Gives whether one of them took the press.
    fn draw_buttons(&mut self, ui: &mut Ui<'_>, at: f32) -> bool {
        let ink = &mut self.ink;
        let pen = &mut Pen { ui, ink };
        let Buttons { back, skip, main } = &mut self.buttons;
        pen.fill(rect(0.0, PAGE, SIZE.0, 0.5), 0.0, ink::DIVIDER);
        draw_dots(pen, at);

        let mut face = Face::new(pen.ink, t("Back"));
        face.back = true;
        face.wide += pen.ink.symbol(ARROW, Face::FONT, ink::LABEL).width + 6.0;
        let back = draw_button(pen, back, 0, (20.0, 1.0 - Step::Welcome.there(at)), face);

        let face = Face::main(pen.ink, at, self.granted);
        let main = draw_button(pen, main, MAIN, (SIZE.0 - 20.0 - face.wide, 1.0), face);
        mac::glass_tint(MAIN, BRAND.of(pen.ink.dark));

        let there = if self.granted { 0.0 } else { Step::Access.there(at) };
        let face = Face::new(pen.ink, t("Skip"));
        // It stays where its own page has it.
        let beside = Face::main(pen.ink, Step::Access as usize as f32, self.granted).wide;
        let x = SIZE.0 - 20.0 - beside - 12.0 - face.wide;
        let skip = draw_button(pen, skip, 1, (x, there), face);

        let clicked = |area: &Option<Response>| area.as_ref().is_some_and(Response::clicked);
        if self.keys.confirmed.is_none() {
            if clicked(&back) {
                self.step = self.step.beside(-1);
            } else if clicked(&skip) {
                self.step = self.step.beside(1);
            } else if clicked(&main) {
                self.go_on();
            }
        }
        let pen = &Pen { ui, ink: &mut self.ink };
        [back, skip, main].iter().flatten().any(|area| pen.struck(area))
    }
}

impl App for Guide {
    fn update(&mut self, app: &mut AppControl<'_>) {
        if !self.started {
            self.started = true;
            self.start(app.waker());
            app.show_window(Window::MAIN);
        }
        while let Some(event) = self.inbox.next() {
            self.event(event);
        }
        self.apply();
        if self.over {
            self.listen(false);
            app.quit();
        }
    }

    fn shows(&mut self, _: Window) -> bool {
        mac::flush();
        let opening = self.store.on("motion", true);
        let wait = mac::guide_open(opening, (MID, MARK_TOP + MARK / 2.0), MARK);
        let began = Instant::now() + wait;
        self.began = Some(began);
        self.inbox.tick(began);
        true
    }

    fn ui(&mut self, ui: &mut Ui<'_>) {
        const LOOKS_EVERY: Duration = Duration::from_secs(1);
        /// How long the keys of the shortcut stay down before the launcher comes.
        const CONFIRMS: Duration = Duration::from_millis(440);
        const APART: f32 = 48.0;
        mac::together();
        self.ink.next_frame();
        own_text::share_fonts(ui.font_system());
        if self.looks != self.ink.looks {
            self.looks = self.ink.looks;
            ui.set_theme(motion::theme(self.ink.moves));
        }
        for shortcut in ui.input().shortcuts.clone() {
            self.key(shortcut);
        }
        if self.step == Step::Access {
            self.granted = may_paste();
            ui.request_repaint_after(LOOKS_EVERY);
        }
        if let Some(left) = self.keys.settle() {
            ui.request_repaint_after(left);
        }
        if let Some(since) = self.keys.confirmed {
            let whole = if self.ink.moves { CONFIRMS } else { Duration::ZERO };
            match whole.checked_sub(since.elapsed()) {
                Some(left) if !left.is_zero() => ui.request_repaint_after(left),
                _ => self.over = true,
            }
        }

        // The pages stand beside each other. The welcome is drawn first: what dissolves the ends of
        // its rows would do that to others too.
        let step = self.step;
        let at = ui.animate_with("page", step as usize as f32, motion::page());
        let mut struck = false;
        for page in Step::ALL {
            let there = page.there(at);
            if there > 0.0 {
                struck |= self.draw_page(ui, page, APART * (page as usize as f32 - at), there);
            }
        }
        struck |= self.draw_buttons(ui, at);
        if ui.input().pressed && !struck {
            self.inbox.after(|| {
                mac::panel_drag();
                Event::Dropped
            });
        }
        let front = ui.window_focused();
        if self.listen(front) || self.step != step {
            ui.request_repaint();
        }
        if self.over {
            self.listen(false);
            ui.quit();
        }
    }
}
