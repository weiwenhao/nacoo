//! The launcher folded to its search field, and the round buttons that come out of that.

use std::time::{Duration, Instant};

use crate::ink;
use crate::motion::Spring;
use crate::mac::{self, Font};
use crate::palette::SIZE;
use crate::pen::{Pen, rect};

pub const HIGH: f32 = 56.0;
const SIDE: f32 = 54.0;
const PITCH: f32 = 64.0;

// The buttons come out of the search field as Spotlight's do, measured in a film of it: all start at
// once inside its end and are one drop with it, those further right slower, and what holds them
// together gets thinner until it breaks.

/// The window takes so long to be on the screen.
const UNSEEN: f32 = 0.05;
/// Then all of it rests.
const COMING: f32 = 1.0;
const FIELD: Spring = Spring::new(0.38, 0.62);
/// Each button starts so far inside the resting field's end, and so large.
const INSIDE: f32 = 6.0;
const SMALL: f32 = 8.0;
/// A symbol gets clear and sharp from then on, and takes so long.
const GLYPH_DELAY: f32 = 0.2;
const GLYPH_FADE: f32 = 0.32;
const GLYPH_BLUR: f32 = 5.0;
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
            mac::compact(None, None);
        }
        self.out = false;
    }

    fn settle(&mut self, buttons: usize) {
        if self.since.take().is_some() {
            mac::compact_shape(width(buttons), None, 0.0);
        }
    }

    /// Gives how wide the search field is, and which button was clicked.
    pub fn show(
        &mut self,
        pen: &mut Pen<'_, '_>,
        symbols: &[&'static str],
        chosen: Option<usize>,
    ) -> (f32, Option<usize>) {
        const GLYPH: Font = Font::new(22.0, 400);
        if !self.out {
            self.out = true;
            self.since = pen.ink.moves.then(Instant::now);
        }
        let wide = width(symbols.len());
        let since = self.since.map(|since| since.elapsed().as_secs_f32() - UNSEEN);
        let since = since.filter(|&t| t < COMING && chosen.is_none());
        let mut clicked = None;
        let mut shape = Vec::new();
        for (i, symbol) in symbols.iter().enumerate() {
            let r = rect(wide + PITCH - SIDE + PITCH * i as f32, 1.0, SIDE, SIDE);
            let tone = if chosen == Some(i) { ink::WHITE } else { ink::SECONDARY };
            if let Some(t) = since {
                // The last one rests at the window's edge, which would cut it if it went further,
                // and they are as high as the window at most.
                let (slow, calm) = if i + 1 == symbols.len() { (0.88, 0.92) } else { (1.0, 0.65) };
                let spring = |first: f32, more: f32| Spring::new((first + more * i as f32) * slow, calm);
                let (from, to) = (wide - INSIDE, r.x + SIDE / 2.0);
                let middle = from + (to - from) * spring(0.36, 0.09).at(t);
                let size = (SMALL + (SIDE - SMALL) * spring(0.42, 0.13).at(t)).min(HIGH);
                shape.push([middle, size / SIDE]);
                let left = 1.0 - ((t - GLYPH_DELAY) / GLYPH_FADE).clamp(0.0, 1.0);
                let left = left * left;
                if left < 1.0 {
                    let pic = pen.ink.symbol(symbol, GLYPH, tone).blurred(GLYPH_BLUR * left);
                    pen.faded(1.0 - left, |pen| pen.scaled(&pic, r, middle - to, size / SIDE));
                }
            } else {
                pen.symbol(r, symbol, GLYPH, tone);
            }
            if pen.cover(("bead", i), r).clicked() {
                clicked = Some(i);
            }
        }
        if let Some(t) = since {
            let melt = (72.0 - 156.0 * t).max(8.0);
            mac::compact_shape(SIZE.0 - (SIZE.0 - wide) * FIELD.at(t), Some(&shape), melt);
            pen.ui.request_repaint();
        } else {
            self.settle(symbols.len());
        }
        let made = Some((symbols.len(), chosen));
        if self.made != made {
            self.made = made;
            mac::compact(Some(symbols.len()), chosen);
        }
        (wide, clicked)
    }
}

/// How wide the search field is beside so many buttons.
fn width(buttons: usize) -> f32 {
    SIZE.0 - PITCH * buttons as f32
}
