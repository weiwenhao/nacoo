//! A list that scrolls under the header and the bottom bar, with a thumb that comes and goes.

use std::ops::Range;
use std::time::{Duration, Instant};

use cpui::{Rect, Response, Scrollbar};

use crate::ink;
use crate::motion;
use crate::pen::{Pen, contains, rect};

/// What the header takes of the top, and the bottom bar of the bottom.
pub const TOP: f32 = 46.0;
pub const BOTTOM: f32 = 52.0;

/// How long the thumb stays when the list has come to rest, and wide when the pointer has left.
const STAYS: Duration = Duration::from_millis(800);
const WIDE: Duration = Duration::from_millis(200);
/// The zone in which the pointer makes the thumb wide.
const NEAR: f32 = 16.0;
const INSET: f32 = 3.0;
const SHORTEST: f32 = 28.0;

#[derive(Clone, Copy, PartialEq)]
enum Follow {
    /// Stay where it was scrolled to.
    No,
    Top,
    /// So far that this part of the content shows.
    Row(f32, f32),
    To(f32),
}

pub struct List {
    area: Option<Response>,
    follow: Follow,
    offset: f32,
    /// How far it can go.
    most: f32,
    /// When it last moved, and when the pointer was last near the thumb.
    moved: Option<Instant>,
    near: Option<Instant>,
    /// Where in the thumb the pointer holds it.
    grip: Option<f32>,
    /// What bars cover of its top and its bottom.
    bars: (f32, f32),
    /// Its rows fade under them.
    fades: bool,
    /// Nothing lies over it that takes the pointer.
    pub live: bool,
}

impl Default for List {
    /// One under the header and the bottom bar.
    fn default() -> List {
        List {
            fades: true,
            ..List::under((TOP, BOTTOM))
        }
    }
}

impl List {
    pub fn under(bars: (f32, f32)) -> List {
        List {
            area: None,
            follow: Follow::Top,
            offset: 0.0,
            most: 0.0,
            moved: None,
            near: None,
            grip: None,
            bars,
            fades: false,
            live: true,
        }
    }

    pub fn to_top(&mut self) {
        self.follow = Follow::Top;
    }

    /// Scrolls so far that `top` to `bottom` of the content shows.
    pub fn reveal(&mut self, top: f32, bottom: f32) {
        self.follow = Follow::Row(top, bottom);
    }

    pub fn offset(&self) -> f32 {
        self.offset
    }

    pub fn restore(&mut self, offset: f32) {
        self.follow = Follow::To(offset);
    }

    /// Shows `content` points of rows in `place`, whose top and bottom may lie under bars; `draw`
    /// gets the part of the content that shows and draws it at its place in the content.
    pub fn show(
        &mut self,
        pen: &mut Pen<'_, '_>,
        place: Rect,
        content: f32,
        draw: impl FnOnce(&mut Pen<'_, '_>, Range<f32>),
    ) {
        let (above, below) = self.bars;
        let view = place.h - above - below;
        self.most = (content - view).max(0.0);
        let was = self.offset;
        if let Some(area) = &self.area {
            self.offset = pen.ui.scroll_offset(area);
        }
        let zone = rect(place.x + place.w - NEAR, place.y + above, NEAR, view);
        self.point(pen, zone);
        let to = match self.follow {
            Follow::No => self.offset,
            Follow::Top => 0.0,
            Follow::To(offset) => offset,
            Follow::Row(top, _) if top < self.offset + 0.5 => top,
            Follow::Row(_, bottom) => self.offset.max(bottom - view),
        }
        .clamp(0.0, self.most);
        if self.offset != was && self.follow == Follow::No {
            self.moved = Some(Instant::now());
        }
        self.follow = Follow::No;
        if to != self.offset {
            self.offset = to;
            if let Some(area) = &self.area {
                pen.ui.set_scroll_offset(area, to);
            }
        }

        let shown = self.offset - above..self.offset + view + below;
        let ink = &mut *pen.ink;
        let area = pen.ui.scroll().scrollbar(Scrollbar::Never);
        let area = area.absolute().left(place.x).top(place.y).w(place.w).h(place.h);
        let ((), area) = area.children_with_response(|ui| {
            let whole = ui.stack().w(place.w).h((content + above + below).max(place.h));
            whole.children(|ui| {
                let rows = ui.stack().absolute().left(0).top(above).w(place.w).h(content);
                rows.children(|ui| draw(&mut Pen { ui, ink }, shown));
            });
        });
        self.area = Some(area);
        self.dissolve(pen, place);
        self.thumb(pen, zone);
    }

    /// Lets the rows fade where they pass under the bars, the more the further there is to go.
    fn dissolve(&self, pen: &mut Pen<'_, '_>, place: Rect) {
        const UPPER: f32 = 78.0;
        const LOWER: f32 = 80.0;
        if self.most <= 0.0 || !self.fades {
            return;
        }
        let above = 1.0 - 0.85 * (self.offset / UPPER).min(1.0);
        let below = 1.0 - 0.75 * ((self.most - self.offset) / LOWER).min(1.0);
        let (w, h) = (place.w, place.h);
        let over = pen.ui.stack().absolute().left(place.x).top(place.y);
        over.children(|ui| {
            ui.canvas(w, h).pointer_events_none().paint(|p| {
                p.dissolve(rect(0.0, 0.0, w, UPPER / 2.0), 0.0, above);
                p.dissolve(rect(0.0, UPPER / 2.0, w, UPPER / 2.0), above, 1.0);
                p.dissolve(rect(0.0, h - LOWER, w, LOWER / 2.0), 1.0, below);
                p.dissolve(rect(0.0, h - LOWER / 2.0, w, LOWER / 2.0), below, 0.0);
            });
        });
    }

    /// How long the thumb is, and how far it can go in the zone.
    fn rail(&self, zone: Rect) -> (f32, f32) {
        let rail = zone.h - 2.0 * INSET;
        let long = (rail * zone.h / (zone.h + self.most)).max(SHORTEST);
        (long, rail - long)
    }

    fn thumb_top(&self, zone: Rect) -> f32 {
        zone.y + INSET + self.rail(zone).1 * self.offset / self.most
    }

    /// Follows the pointer that holds the thumb, which comes to it for a press beside it.
    fn point(&mut self, pen: &Pen<'_, '_>, zone: Rect) {
        let input = pen.ui.input();
        if !input.down || self.most <= 0.5 {
            self.grip = None;
        }
        let Some(at) = pen.ui.pointer().filter(|_| self.live && self.most > 0.5) else {
            return;
        };
        let (long, way) = self.rail(zone);
        if input.pressed && contains(zone, at) {
            let past = at.1 - self.thumb_top(zone);
            self.grip = Some(if (0.0..=long).contains(&past) { past } else { long / 2.0 });
        }
        if let Some(grip) = self.grip {
            self.follow = Follow::To((at.1 - grip - zone.y - INSET) * self.most / way);
        }
    }

    /// The thumb in its zone at the right edge: seen while the list moves or the pointer is near,
    /// and then wide, on a rail.
    fn thumb(&mut self, pen: &mut Pen<'_, '_>, zone: Rect) {
        if self.most <= 1.0 {
            return;
        }
        // Takes the presses from the rows below it, and tells when the pointer comes and goes.
        pen.cover("thumb", zone);
        let held = self.grip.is_some();
        let pointer = pen.ui.pointer().filter(|_| self.live);
        let near = held || pointer.is_some_and(|at| contains(zone, at));
        // Whether it is so now, or was not so long ago.
        let mut stays = |now: bool, since: &mut Option<Instant>, long: Duration| {
            if now {
                *since = Some(Instant::now());
                return true;
            }
            let left = since.and_then(|since| long.checked_sub(since.elapsed()));
            match left {
                Some(left) => pen.ui.request_repaint_after(left),
                None => *since = None,
            }
            left.is_some()
        };
        let wide = stays(near, &mut self.near, WIDE);
        let shown = stays(held, &mut self.moved, STAYS) || wide;
        let mut on_its_way =
            |key, on, motion| pen.ui.animate_with(("thumb", key), f32::from(on), motion);
        let shown = on_its_way(0, shown, motion::thumb_fades());
        let wide = on_its_way(1, wide, motion::thumb_grows());
        let held = on_its_way(2, held, motion::thumb_grows());
        if shown <= 0.0 {
            return;
        }
        const MOST: f32 = 10.0;
        let x = zone.x + zone.w - INSET - MOST;
        if wide > 0.0 {
            let rail = rect(x, zone.y + INSET, MOST, zone.h - 2.0 * INSET);
            pen.fill(rail, MOST / 2.0, ink::LABEL.fade(0.10 * wide.min(1.0)));
        }
        let (w, share) = (6.0 + (MOST - 6.0) * wide, 0.30 + 0.12 * wide + 0.08 * held);
        let thumb = rect(x + (MOST - w) / 2.0, self.thumb_top(zone), w, self.rail(zone).0);
        pen.fill(thumb, w / 2.0, ink::LABEL.fade(share * shown));
    }
}
