//! The windows that only tell something and go by themselves: a line of text, and the volume.

use std::time::{Duration, Instant};

use cpui::{ColorStop, FillRule, GradientShape, Path};

use crate::glass::{Glass, Pane, View};
use crate::ink::{self, Ink, Tone, half};
use crate::motion;
use crate::mac::{self, Float, Font};
use crate::parts::{BAR, TRAILING};
use crate::pen::{Pen, rect};
use crate::words::t;

/// What a message is about.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mood {
    Plain,
    Good,
    Bad,
}

pub struct Message {
    pub text: String,
    pub mood: Mood,
}

struct Shown<V> {
    glass: Glass<V>,
    until: Option<Instant>,
}

impl<V: View> Shown<V> {
    fn new(which: Float) -> Shown<V> {
        Shown {
            glass: Glass::new(Pane::Window(which)),
            until: None,
        }
    }

    fn show(&mut self, ink: &mut Ink, (w, h): (f32, f32), stays: Duration, view: V) {
        self.glass.show(ink, rect(0.0, 0.0, w, h), RADIUS, view);
        self.until = Some(Instant::now() + stays);
    }

    fn settle(&mut self) -> Option<Instant> {
        if self.until.is_some_and(|until| until <= Instant::now()) {
            self.until = None;
            self.glass.hide();
        }
        self.until
    }
}

const RADIUS: f32 = 20.0;

pub struct Hud {
    note: Shown<Note>,
    level: Shown<Level>,
}

impl Default for Hud {
    fn default() -> Hud {
        Hud {
            note: Shown::new(Float::Note),
            level: Shown::new(Float::Level),
        }
    }
}

impl Hud {
    pub fn say(&mut self, ink: &mut Ink, message: Message) {
        const WIDEST: f32 = 420.0;
        const STAYS: Duration = Duration::from_millis(2400);
        let width = ink.text(&message.text, BAR, 0.0, ink::PRIMARY).width + 52.0;
        let note = Note {
            text: message.text,
            mood: message.mood,
            width: width.min(WIDEST),
        };
        self.note.show(ink, (note.width, Note::HIGH), STAYS, note);
    }

    pub fn level(&mut self, ink: &mut Ink, level: Level) {
        const STAYS: Duration = Duration::from_millis(1600);
        self.level.show(ink, Level::SIZE, STAYS, level);
    }

    /// Whether there is a next picture to be drawn soon, with `go_on`.
    pub fn moves(&self) -> bool {
        self.level.glass.moves()
    }

    pub fn go_on(&mut self, ink: &mut Ink) {
        self.level.glass.go_on(ink);
    }

    /// Takes away what has been there long enough; gives when to do it again.
    pub fn settle(&mut self) -> Option<Instant> {
        let (note, level) = (self.note.settle(), self.level.settle());
        note.into_iter().chain(level).min()
    }
}

#[derive(PartialEq)]
struct Note {
    text: String,
    mood: Mood,
    width: f32,
}

impl Note {
    const HIGH: f32 = 40.0;
}

impl View for Note {
    fn draw(&self, pen: &mut Pen<'_, '_>) {
        const MARK: Font = Font::new(13.0, 400);
        /// How far the glow around the mark reaches.
        const GLOW: f32 = 150.0;
        let (tone, mark) = match self.mood {
            Mood::Plain => (ink::LABEL_2, "info"),
            Mood::Good => (ink::GREEN, "checkmark"),
            Mood::Bad => (ink::DANGER, "exclamationmark"),
        };
        let whole = rect(0.0, 0.0, self.width, Note::HIGH);
        let color = ink::color(tone.of(pen.ink.dark));
        let stops = |shares: [f32; 3], end: f32| {
            let alpha = color.a;
            let stop = |i: usize| {
                ColorStop::new(color.alpha(alpha * shares[i]), end * i as f32 / 2.0)
            };
            [stop(0), stop(1), stop(2)]
        };
        pen.paint(whole, |p| {
            let (x, y) = (22.0, 20.0);
            let glow = rect(x - GLOW, y - GLOW, 2.0 * GLOW, 2.0 * GLOW);
            // The engine's gradient ends at the corners.
            let end = std::f32::consts::FRAC_1_SQRT_2;
            p.fill_gradient(glow, 0.0, GradientShape::Radial, &stops([0.14, 0.03, 0.0], end));
            let mut rim = Path::new();
            rim.rounded_rect(whole, RADIUS);
            rim.rounded_rect(whole.inset(1.0, 1.0), RADIUS - 1.0);
            let fades = stops([0.25, 0.06, 0.0], 1.0);
            p.fill_path_gradient(&rim, FillRule::EvenOdd, GradientShape::Linear(90.0), &fades, whole);
        });
        pen.symbol(rect(12.0, 10.0, 20.0, 20.0), mark, MARK, tone);
        pen.cut(40.0, 12.5, self.width - 52.0, &self.text, BAR, ink::LABEL);
    }
}

/// What the window with the volume shows.
#[derive(Clone, Copy, PartialEq)]
pub enum Level {
    Volume { level: f32, muted: bool },
    Microphone { muted: bool },
}

/// The symbol for a volume.
pub fn speaker(level: f32, muted: bool) -> &'static str {
    match level {
        _ if muted => "speaker.slash.fill",
        ..=0.0 => "speaker.slash.fill",
        ..0.5 => "speaker.wave.1.fill",
        _ => "speaker.wave.2.fill",
    }
}

pub fn percent(level: f32) -> String {
    format!("{}%", (level * 100.0).round() as i32)
}

impl Level {
    const SIZE: (f32, f32) = (200.0, 100.0);
}

impl View for Level {
    fn draw(&self, pen: &mut Pen<'_, '_>) {
        const SYMBOL: Font = Font::new(32.0, 400).with(mac::LAYERS);
        const RAIL: f32 = 130.0;
        let (w, h) = Level::SIZE;
        let (symbol, tone) = match *self {
            Level::Volume { level, muted } => (speaker(level, muted), ink::LABEL),
            Level::Microphone { muted: true } => ("mic.slash.fill", ink::DANGER),
            Level::Microphone { muted: false } => ("mic.fill", ink::LABEL),
        };
        let icon = pen.ink.symbol(symbol, SYMBOL, tone);
        let y = half((h - icon.height - 25.0) / 2.0);
        pen.put(&icon, half((w - icon.width) / 2.0), y);
        let y = y + icon.height + 10.0;
        match *self {
            Level::Microphone { muted } => {
                let text = if muted { "Microphone Muted" } else { "Microphone Unmuted" };
                pen.center(w / 2.0, y, t(text), TRAILING, ink::SECONDARY);
            }
            Level::Volume { level, muted } => {
                let rail = rect(12.0, y + 4.5, RAIL, 6.0);
                pen.fill(rail, 3.0, ink::SURFACE);
                let filled = if muted { 0.0 } else { level };
                // The engine takes less time for a shorter way.
                let way = pen.ui.local_mut("way", || (filled, 1.0), |(last, way)| {
                    if *last != filled {
                        *way = (filled - *last).abs();
                        *last = filled;
                    }
                    *way
                });
                let filled = pen.ui.animate_with("level", filled, motion::level(way));
                if filled > 0.0 {
                    pen.fill(rect(rail.x, rail.y, RAIL * filled, rail.h), 3.0, FILLED);
                }
                let text = if muted { t("Muted").to_owned() } else { percent(level) };
                pen.right(w - 12.0, y, &text, TRAILING.with(mac::DIGITS), ink::SECONDARY);
            }
        }
    }
}

/// What of the volume is on.
const FILLED: Tone = ink::PRIMARY.fade(0.85);
