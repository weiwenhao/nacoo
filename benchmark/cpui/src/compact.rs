//! The launcher folded to its search field, and the round buttons that come out of that, as
//! `CompactBar.swift` has them.

use std::time::{Duration, Instant};

use crate::ink;
use crate::motion::{EASE_OUT, Spring};
use crate::nk::{self, Font};
use crate::palette::SIZE;
use crate::pen::{Pen, rect};

pub const HIGH: f32 = 56.0;
const SIDE: f32 = 54.0;
const PITCH: f32 = 64.0;

// `Theme.CompactBarMotion`.

/// So large is a button while it is inside the end of the search field.
const PARKED: f32 = 0.36;
/// The first button starts, and each other one so long after the one before it.
const DELAY: f32 = 0.12;
const STAGGER: f32 = 0.055;
/// A symbol gets clear and sharp so long after its button has started.
const GLYPH_DELAY: f32 = 0.24;
const GLYPH_FADE: f32 = 0.16;
const GLYPH_BLUR: f32 = 4.0;
/// Then all of it rests.
const SETTLE: f32 = 0.9;
const FIELD: Spring = Spring::new(0.44, 0.62);
const BUTTON: Spring = Spring::new(0.44, 0.86);
/// So long after the window is gone nobody sees the buttons go back.
const PARK_AFTER: Duration = Duration::from_millis(300);

#[derive(Default)]
pub struct Compact {
    /// How many buttons the glass was last made for, and which was chosen; none when it is not there.
    made: Option<(usize, Option<usize>)>,
    /// The buttons are out, or on their way since then.
    out: bool,
    since: Option<Instant>,
}

impl Compact {
    /// The glass is to be made again, for another look.
    pub fn renew(&mut self) {
        self.made = None;
    }

    /// The window comes again after so long.
    pub fn come(&mut self, away: Duration) {
        self.out &= away < PARK_AFTER;
    }

    pub fn hide(&mut self) {
        if self.made.take().is_some() {
            self.settle(0);
            nk::compact(None, None);
        }
        self.out = false;
    }

    fn settle(&mut self, buttons: usize) {
        if self.since.take().is_some() {
            nk::compact_shape(width(buttons), None);
        }
    }

    /// Gives how wide the search field is, and which button was clicked.
    pub fn show(
        &mut self,
        pen: &mut Pen<'_, '_>,
        symbols: &[&'static str],
        chosen: Option<usize>,
    ) -> (f32, Option<usize>) {
        const GLYPH: Font = Font::new(18.0, 500);
        let made = Some((symbols.len(), chosen));
        if self.made != made {
            self.made = made;
            nk::compact(Some(symbols.len()), chosen);
        }
        if !self.out {
            self.out = true;
            self.since = pen.ink.moves.then(Instant::now);
        }
        let wide = width(symbols.len());
        let gone = self.since.map(|since| since.elapsed().as_secs_f32() - DELAY);
        let gone = gone.filter(|&t| t < STAGGER * symbols.len() as f32 + SETTLE);
        let mut clicked = None;
        let mut shape = Vec::new();
        for (i, symbol) in symbols.iter().enumerate() {
            let r = rect(wide + PITCH - SIDE + PITCH * i as f32, 1.0, SIDE, SIDE);
            let (font, tone) = if chosen == Some(i) {
                (GLYPH, ink::WHITE)
            } else {
                (GLYPH.with(nk::LAYERS), ink::SECONDARY)
            };
            if let Some(gone) = gone {
                let t = gone - STAGGER * i as f32;
                let way = BUTTON.at(t);
                let scale = PARKED + (1.0 - PARKED) * way;
                let (from, to) = (wide - SIDE / 2.0, r.x + SIDE / 2.0);
                shape.push([from + (to - from) * way, scale]);
                let clear = EASE_OUT.at((t - GLYPH_DELAY) / GLYPH_FADE);
                if clear > 0.0 {
                    let pic = pen.ink.symbol(symbol, font, tone).blurred(GLYPH_BLUR * (1.0 - clear));
                    pen.faded(clear, |pen| pen.scaled(&pic, r, scale));
                }
            } else {
                pen.symbol(r, symbol, font, tone);
            }
            if pen.cover(("bead", i), r).clicked() {
                clicked = Some(i);
            }
        }
        if let Some(gone) = gone {
            nk::compact_shape(SIZE.0 - (SIZE.0 - wide) * FIELD.at(gone), Some(&shape));
            pen.ui.request_repaint();
        } else {
            self.settle(symbols.len());
        }
        (wide, clicked)
    }
}

/// How wide the search field is beside so many buttons.
fn width(buttons: usize) -> f32 {
    SIZE.0 - PITCH * buttons as f32
}
