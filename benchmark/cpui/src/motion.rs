//! What takes time to change: as long, and along the curve, as `Theme.Duration` and the views of
//! Tinycast have it. The setting `motion` switches all of it off.

use std::f32::consts::TAU;
use std::time::Duration;

use cpui::{Easing, Motion, Theme};

/// Between two pictures of a window that the engine does not drive.
pub const FRAME: Duration = Duration::from_millis(16);

/// SwiftUI's `easeOut`; the engine's own is another curve.
pub const EASE_OUT: Easing = Easing::CubicBezier(0.0, 0.0, 0.58, 1.0);
const EASE_IN: Easing = Easing::CubicBezier(0.42, 0.0, 1.0, 1.0);

/// SwiftUI's `spring(response:dampingFraction:)`.
pub struct Spring {
    response: f32,
    damping: f32,
}

impl Spring {
    pub const fn new(response: f32, damping: f32) -> Spring {
        Spring { response, damping }
    }

    /// The share of the way after so many seconds; it goes past 1 before it rests there.
    pub fn at(&self, seconds: f32) -> f32 {
        if seconds <= 0.0 {
            return 0.0;
        }
        let pull = TAU / self.response;
        let fall = self.damping * pull;
        let turns = pull * (1.0 - self.damping * self.damping).sqrt();
        let (sin, cos) = (turns * seconds).sin_cos();
        1.0 - (-fall * seconds).exp() * (cos + fall / turns * sin)
    }
}

/// Nothing of the engine's own look, as all colors come from `ink`; and whether things take time.
pub fn theme(moves: bool) -> Theme {
    let mut theme = Theme::light();
    theme.background = theme.background.alpha(0.0);
    theme.ring = theme.background;
    if !moves {
        theme.motion = 0.0;
    }
    theme
}

fn ease_out(seconds: f32) -> Motion {
    Motion::new(seconds).easing(EASE_OUT)
}

/// `Duration.hover`: what lights up under the pointer.
pub fn hover() -> Motion {
    ease_out(0.12)
}

/// `Duration.dialogEnter` and `dialogExit`: the panel darkens as a dialog comes over it.
pub fn dim(comes: bool) -> Motion {
    ease_out(if comes { 0.12 } else { 0.10 })
}

/// `Duration.enter` and `exit`: the bubble of a shortcut that is recorded.
pub fn bubble(comes: bool) -> Motion {
    if comes { ease_out(0.18) } else { Motion::new(0.12).easing(EASE_IN) }
}

/// `Duration.exit`: the bar of the volume, over so much of its length.
pub fn level(way: f32) -> Motion {
    ease_out(0.12 / way)
}

/// `SlotChordMotion.reveal`: the numbers of the favorites come, but go at once.
pub fn numbers(come: bool) -> Motion {
    ease_out(if come { 0.15 } else { 0.0 })
}

/// `MenuMotion.chevronAnimation`: the arrow beside the name of a menu turns.
pub fn arrow() -> Motion {
    Motion::new(0.34).cubic_bezier(0.16, 1.0, 0.3, 1.0)
}

/// `.smooth(duration: 0.28)`, a spring that never goes past: from page to page of the guide. This
/// curve is within a hundredth of it.
pub fn page() -> Motion {
    Motion::new(0.30).cubic_bezier(0.234, 0.175, 0.155, 0.968)
}

/// `.easeOut(duration: 0.06)` and a spring with a response of 0.2 and a damping of 0.8, as near: a
/// key of the guide goes down and comes up.
pub fn key(down: bool) -> Motion {
    if down { ease_out(0.06) } else { Motion::new(0.22).cubic_bezier(0.253, 0.219, 0.149, 1.198) }
}

/// `ThinScrollbar.fadeCurve`.
pub fn thumb_fades() -> Motion {
    ease_out(0.18)
}

/// `ThinScrollbar.morphCurve`, a spring with a response of 0.28 and a damping of 0.85: this curve
/// is within a hundredth of it.
pub fn thumb_grows() -> Motion {
    Motion::new(0.26).cubic_bezier(0.222, 0.097, 0.241, 1.105)
}
