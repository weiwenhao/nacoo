//! Parts that look the same wherever they are.

use crate::ink::{self, Lines, Tone, half};
use crate::mac::{self, Font};
use crate::palette::SIZE;
use crate::pen::{Pen, rect};

pub const ROW: Font = Font::new(13.0, 400);
pub const TRAILING: Font = Font::new(12.0, 400);
pub const SECTION: Font = Font::new(11.0, 500);
pub const BAR: Font = Font::new(12.0, 500);
pub const CAP: Font = Font::new(10.0, 400);
pub const MENU_SYMBOL: Font = Font::new(14.0, 500);

/// How wide a list is that has the selected row in full beside it, and where that begins and ends.
pub const LIST: f32 = 290.0;
pub const LEFT: f32 = LIST + 13.0;
pub const RIGHT: f32 = SIZE.0 - 12.0;
pub const WIDE: f32 = RIGHT - LEFT;

const CAP_SIDE: f32 = 18.0;
const CAP_GAP: f32 = 2.0;

/// The caps of a shortcut: a letter or a mark each, but words such as "F5" and "Space" are one.
pub fn caps_of(keys: &str) -> impl Iterator<Item = &str> {
    let mut rest = keys;
    std::iter::from_fn(move || {
        let first = rest.chars().next()?;
        let len = if first.is_ascii_uppercase() {
            rest.find(|c: char| !c.is_ascii_alphanumeric()).unwrap_or(rest.len())
        } else {
            first.len_utf8()
        };
        let (cap, after) = rest.split_at(len);
        rest = after;
        Some(cap)
    })
}

fn cap_width(pen: &mut Pen<'_, '_>, cap: &str) -> f32 {
    (pen.ink.text(cap, CAP, 0.0, ink::SECONDARY).width + 8.0).max(CAP_SIDE)
}

pub fn caps_width(pen: &mut Pen<'_, '_>, keys: &str) -> f32 {
    caps_of(keys).map(|cap| cap_width(pen, cap) + CAP_GAP).sum::<f32>() - CAP_GAP
}

/// Draws the caps from `x` on; gives how wide they are.
pub fn caps(pen: &mut Pen<'_, '_>, x: f32, y: f32, keys: &str) -> f32 {
    caps_in(pen, x, y, keys, (ink::SECONDARY, ink::BORDER))
}

/// The same in other tones: of the letters and of the lines around them.
pub fn caps_in(
    pen: &mut Pen<'_, '_>,
    x: f32,
    y: f32,
    keys: &str,
    (letters, lines): (Tone, Tone),
) -> f32 {
    let mut at = x;
    for cap in caps_of(keys) {
        let wide = cap_width(pen, cap);
        pen.outline(rect(at, y, wide, CAP_SIDE), 6.0, lines);
        // Its glyph sits higher in its line than letters do.
        let down = if cap == "↵" { 1.1 } else { 0.0 };
        pen.center(at + wide / 2.0, y + 2.5 + down, cap, CAP, letters);
        at += wide + CAP_GAP;
    }
    at - CAP_GAP - x
}

/// The number of a favorite, from 0, and how far it has come in.
pub type Slot = (usize, f32);

/// What stands at the end of a row, up to `end`: the caps of its number come in over its label.
/// Gives how wide it is.
pub fn trailing(pen: &mut Pen<'_, '_>, end: f32, label: &str, slot: Option<Slot>) -> f32 {
    let label = |pen: &mut Pen<'_, '_>| pen.right(end, 11.5, label, TRAILING, ink::LABEL_2);
    let Some((number, share)) = slot else {
        return label(pen);
    };
    let keys = format!("⌘{}", (number + 1) % 10);
    let wide = caps_width(pen, &keys);
    let x = end - wide * share;
    if share < 1.0 {
        pen.faded(1.0 - share, |pen| _ = label(pen));
        pen.faded(share, |pen| _ = caps(pen, x, 10.0, &keys));
    } else {
        caps(pen, x, 10.0, &keys);
    }
    wide
}

/// A symbol on a pale tile, for what has no icon of its own: 26 points with the edge around it.
pub fn plate(pen: &mut Pen<'_, '_>, x: f32, y: f32, symbol: &str) {
    // `IconCache.symbolIcon` paints both; the alpha of a symbol's palette counts twice.
    const INK: Tone = ink::PRIMARY.fade(0.85).fade(0.85);
    const TILE: Tone = ink::PRIMARY.fade(0.09);
    // The symbol is set for an icon of 48 points and scaled down with it.
    const SYMBOL: Font = Font::new(21.0, 500);
    const BY: f32 = 26.0 / 48.0;
    pen.fill(rect(x + 2.5, y + 2.5, 21.0, 21.0), 5.4, TILE);
    let pic = pen.ink.symbol(symbol, SYMBOL, INK);
    if let Some(bitmap) = &pic.bitmap {
        let image = pen.ui.image(bitmap).size(pic.w * BY, pic.h * BY).pointer_events_none();
        let left = x + 13.0 + (pic.x - pic.width / 2.0) * BY;
        image.absolute().left(left).top(y + 13.0 + (pic.y - pic.height / 2.0) * BY);
    }
}

/// What stands where there are no rows: a symbol, a line and maybe more below, in the middle of
/// `x` to `x + w` between the bars.
pub fn nothing(pen: &mut Pen<'_, '_>, (x, w): (f32, f32), symbol: &str, line: &str, more: &str) {
    use crate::list::{BOTTOM, TOP};
    const WIDTH: f32 = 360.0;
    const SYMBOL: Font = Font::new(26.0, 400).with(mac::LAYERS);
    let icon = pen.ink.symbol(symbol, SYMBOL, ink::TERTIARY);
    let shape = Lines {
        width: WIDTH,
        most: 0,
        leading: 15.0,
    };
    let more = pen.ink.paragraph(more, TRAILING.with(mac::CENTER), shape, ink::TERTIARY);
    let below = if more.bitmap.is_some() { 8.0 + more.height } else { 0.0 };
    let tall = icon.height + 8.0 + 16.0 + below;
    let room = SIZE.1 - TOP - BOTTOM;
    let y = half(TOP + (room - tall) / 2.0);
    let middle = x + w / 2.0;
    pen.put(&icon, half(middle - icon.width / 2.0), y);
    pen.center(middle, y + icon.height + 8.0, line, ROW, ink::SECONDARY);
    pen.put(&more, half(middle - WIDTH / 2.0), y + icon.height + 32.0);
}
