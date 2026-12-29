//! Emoji and symbols: a grid in sections, what was pinned and used last on top.

use std::borrow::Cow;
use std::ops::Range;

use cpui::{Bitmap, Rect};

use crate::glyphs::Glyphs;
use crate::ink::{self, Pic, half};
use crate::menu::{self, Item, Menu};
use crate::motion;
use crate::mac::{self, Font};
use crate::palette::SIZE;
use crate::parts::{self, SECTION};
use crate::pen::{Back, Pen, rect};
use crate::screen::{Act, Browse, Core, Screen, Then};
use crate::words::{grouped, t, tf};

/// What the grid can be narrowed to. A kind of glyphs is after the first ones.
const FILTERS: [(&str, &str); 17] = [
    ("All Categories", "square.grid.3x3.square"),
    ("Pinned", "pin"),
    ("Frequently Used", "clock"),
    ("Smileys & People", "face.smiling"),
    ("Animals & Nature", "pawprint"),
    ("Food & Drink", "pizza.slice"),
    ("Activity", "gamecontroller"),
    ("Travel & Places", "paperplane"),
    ("Objects", "lightbulb"),
    ("Symbols", "number.sign"),
    ("Flags", "flag"),
    ("Arrows", "arrow.up.right"),
    ("Currency", "dollarsign"),
    ("Math", "squareroot"),
    ("Shapes & Punctuation", "triangle"),
    ("CJK Symbols", "globe"),
    ("Keys & Technical", "command"),
];
const ALL: usize = 0;
const PINNED: usize = 1;
const OFTEN: usize = 2;
const KINDS: usize = 3;

const INSET: f32 = 16.0;
const GAP: f32 = 8.0;
const ABOVE: f32 = 4.0;
const BELOW: f32 = 8.0;
const RADIUS: f32 = 12.0;
/// So many rows of what was used last.
const OFTEN_ROWS: usize = 2;

struct Section {
    title: &'static str,
    /// Its cells among all.
    cells: Range<usize>,
    /// Where its first row is.
    top: f32,
}

/// The cells in their sections, one after the other.
#[derive(Default)]
struct Grid {
    columns: usize,
    sections: Vec<Section>,
    /// The glyph of each cell.
    cells: Vec<usize>,
    height: f32,
}

impl Grid {
    fn side(&self) -> f32 {
        let columns = self.columns as f32;
        (SIZE.0 - 2.0 * INSET - GAP * (columns - 1.0)) / columns
    }

    fn pitch(&self) -> f32 {
        self.side() + GAP
    }

    fn font(&self) -> Font {
        Font::new((self.side() * 0.48).clamp(30.0, 52.0), 400)
    }

    fn add(&mut self, title: &'static str, cells: impl IntoIterator<Item = usize>) {
        let start = self.cells.len();
        self.cells.extend(cells);
        let cells = start..self.cells.len();
        if !cells.is_empty() {
            let top = if self.sections.is_empty() { ABOVE + 26.0 } else { self.height + 36.0 };
            let rows = cells.len().div_ceil(self.columns);
            self.height = top + rows as f32 * self.pitch() - GAP;
            self.sections.push(Section { title: t(title), cells, top });
        }
    }

    fn lay_out(&mut self, glyphs: &Glyphs, seen: &Seen) {
        self.columns = seen.columns;
        self.sections.clear();
        self.cells.clear();
        self.height = 0.0;
        let filter = seen.filter;
        if seen.query.trim().is_empty() {
            if matches!(filter, ALL | PINNED) {
                self.add(FILTERS[PINNED].0, glyphs.pinned());
            }
            if matches!(filter, ALL | OFTEN) {
                self.add(FILTERS[OFTEN].0, often(glyphs, seen.columns));
            }
            for (i, (title, _)) in FILTERS.into_iter().enumerate().skip(KINDS) {
                if filter == ALL || filter == i {
                    let of_kind = |&at: &usize| glyphs.all[at].kind == i - KINDS;
                    self.add(title, (0..glyphs.all.len()).filter(of_kind));
                }
            }
        } else {
            let mut found = glyphs.search(&seen.query);
            match filter {
                ALL => {}
                PINNED | OFTEN => {
                    let these =
                        if filter == PINNED { glyphs.pinned() } else { often(glyphs, seen.columns) };
                    found.retain(|at| these.contains(at));
                }
                kind => found.retain(|&at| glyphs.all[at].kind == kind - KINDS),
            }
            self.add("Results", found);
        }
        self.height += BELOW;
    }

    /// The section of a cell, and its place there.
    fn place(&self, cell: usize) -> Option<(usize, usize)> {
        let section = self.sections.iter().position(|section| section.cells.contains(&cell))?;
        Some((section, cell - self.sections[section].cells.start))
    }

    /// The cell a row below or above, in the same column where there is one.
    fn step(&self, cell: usize, down: bool) -> usize {
        let columns = self.columns;
        let Some((section, at)) = self.place(cell) else {
            return cell;
        };
        let Range { start, end } = self.sections[section].cells;
        if down {
            let last = end - start - 1;
            if at + columns <= last {
                cell + columns
            } else if at / columns < last / columns {
                end - 1
            } else {
                let next = self.sections.get(section + 1).map(|next| &next.cells);
                next.map_or(cell, |next| (next.start + at % columns).min(next.end - 1))
            }
        } else if at >= columns {
            cell - columns
        } else {
            let before = section.checked_sub(1).map(|before| &self.sections[before].cells);
            before.map_or(cell, |before| {
                let last_row = (before.len() - 1) / columns * columns;
                (before.start + last_row + at % columns).min(before.end - 1)
            })
        }
    }
}

/// The last used that are shown: as many as fill their rows.
fn often(glyphs: &Glyphs, columns: usize) -> Vec<usize> {
    glyphs.recent().take(OFTEN_ROWS * columns).collect()
}

/// What the grid was laid out from.
#[derive(Default, PartialEq)]
struct Seen {
    query: String,
    filter: usize,
    columns: usize,
    glyphs: u32,
}

/// The colors of the selected glyph, spread over its cell.
struct Halo {
    /// What it was made of.
    shape: Cow<'static, str>,
    size: (f32, f32),
    color: u32,
    wash: Pic,
    /// More of them, only along the cell's edge.
    edge: Pic,
}

#[derive(Default)]
pub struct Emoji {
    glyphs: Option<Glyphs>,
    grid: Grid,
    seen: Seen,
    /// ⌘+ and ⌘- change the columns only as long as the screen is up.
    zoomed: Option<usize>,
    halo: Option<Halo>,
}

const COLUMNS: Range<usize> = 6..11;

/// How many columns the settings ask for.
fn usual(core: &Core) -> usize {
    let columns = core.store.num("emoji.columns", 8);
    usize::try_from(columns).ok().filter(|columns| COLUMNS.contains(columns)).unwrap_or(8)
}

fn tone(core: &Core) -> i32 {
    core.store.num("emoji.tone", 0)
}

impl Emoji {
    fn selected(&self, browse: &Browse) -> Option<usize> {
        self.grid.cells.get(browse.selection).copied()
    }

    /// How many columns there would be after `act`, if that changes them.
    fn zoom(&self, core: &Core, act: Act) -> Option<usize> {
        let columns = match act {
            Act::Bigger => self.grid.columns - 1,
            Act::Smaller => self.grid.columns + 1,
            _ => usual(core),
        };
        (COLUMNS.contains(&columns) && columns != self.grid.columns).then_some(columns)
    }

    /// Pins the glyph or lets it go. The selection stays on what it was on; a pin that goes
    /// leaves its place to the next.
    fn turn_pin(&mut self, browse: &mut Browse, glyph: usize) -> Option<()> {
        let glyphs = self.glyphs.as_mut()?;
        let was = glyphs.pinned().iter().position(|&pinned| pinned == glyph);
        glyphs.turn_pin(glyph);
        let blank = browse.query.blank();
        let at = &mut browse.selection;
        match (browse.filter, was) {
            (ALL | PINNED, Some(was)) if blank && *at == was => {
                *at = was.min(glyphs.pinned().len().saturating_sub(1));
            }
            (ALL, Some(_)) if blank => *at = at.saturating_sub(1),
            (ALL, None) if blank => *at += 1,
            _ => {}
        }
        Some(())
    }

    fn move_pin(&mut self, browse: &mut Browse, glyph: usize, down: bool) -> Option<()> {
        let glyphs = self.glyphs.as_mut()?;
        let pinned = glyphs.pinned();
        let from = pinned.iter().position(|&pinned| pinned == glyph)?;
        let to = if down { from + 1 } else { from.checked_sub(1)? };
        glyphs.swap_pins(glyph, *pinned.get(to)?);
        let leads = browse.query.blank() && matches!(browse.filter, ALL | PINNED);
        if leads && browse.selection == from {
            browse.selection = to;
        }
        Some(())
    }

    /// Counts a use while the screen stays up: what was used last moves, and the selection
    /// follows what it was on.
    fn use_here(&mut self, browse: &mut Browse, glyph: usize) -> Option<()> {
        let columns = self.grid.columns;
        let glyphs = self.glyphs.as_mut()?;
        let before = often(glyphs, columns);
        glyphs.count_use(glyph);
        let after = often(glyphs, columns);
        let start = match browse.filter {
            ALL if browse.query.blank() => glyphs.pinned().len(),
            OFTEN if browse.query.blank() => 0,
            _ => return Some(()),
        };
        if let Some(at) = browse.selection.checked_sub(start) {
            browse.selection = match before.get(at) {
                Some(on) => {
                    let to = after.iter().position(|now| now == on);
                    start + to.unwrap_or(at.min(after.len().saturating_sub(1)))
                }
                None => browse.selection + after.len() - before.len(),
            };
        }
        Some(())
    }
}

impl Screen for Emoji {
    fn opened(&mut self) {
        self.zoomed = None;
    }

    fn update(&mut self, core: &mut Core, browse: &mut Browse) {
        let glyphs = self.glyphs.get_or_insert_with(|| Glyphs::open(core.store.path("emoji")));
        let seen = Seen {
            query: browse.query.text().to_owned(),
            filter: browse.filter,
            columns: self.zoomed.unwrap_or_else(|| usual(core)),
            glyphs: glyphs.version,
        };
        if self.seen != seen {
            self.grid.lay_out(glyphs, &seen);
            self.seen = seen;
            browse.selection = browse.selection.min(self.count().saturating_sub(1));
        }
    }

    fn count(&self) -> usize {
        self.grid.cells.len()
    }

    fn filters(&self) -> (&'static [(&'static str, &'static str)], f32) {
        (&FILTERS, 220.0)
    }

    fn verb(&self, core: &Core, _: &Browse) -> Cow<'static, str> {
        core.paste_name()
    }

    fn menu(&self, core: &Core, browse: &Browse) -> Menu {
        let glyphs = self.glyphs.as_ref();
        let Some((glyphs, at)) = glyphs.zip(self.selected(browse)) else {
            return Menu::new(menu::Kind::Actions, "", Vec::new(), menu::WIDTH);
        };
        let glyph = &glyphs.all[at];
        let noun = t(if glyph.is_symbol() { "Symbol" } else { "Emoji" });
        let paste = |act, title, symbol| Item::act(act, title, symbol).icon(core.target_path());
        let mut items = vec![
            paste(Act::Run, core.paste_name(), "doc.on.clipboard").keys("↵"),
            Item::act(Act::Second, t("Copy to Clipboard"), "doc.on.doc").keys("⌘↵"),
            paste(Act::Keep, t("Paste and Keep Window Open").into(), "macwindow").keys("⌥↵"),
        ];
        let pinned = glyphs.pinned();
        match pinned.iter().position(|&pinned| pinned == at) {
            None => {
                let pin = Item::act(Act::Pin, tf("Pin %@", &[noun]), "pin");
                items.push(pin.keys("⌘.").section());
            }
            Some(place) => items.extend([
                Item::act(Act::Pin, tf("Unpin %@", &[noun]), "pin.slash").keys("⌘.").section(),
                Item::act(Act::Up, t("Move Up in Pinned"), "arrow.up")
                    .keys("⌥⌘↑")
                    .enabled(place > 0),
                Item::act(Act::Down, t("Move Down in Pinned"), "arrow.down")
                    .keys("⌥⌘↓")
                    .enabled(place + 1 < pinned.len()),
            ]),
        }
        let zoom = |act, title, symbol| {
            Item::act(act, t(title), symbol).enabled(self.zoom(core, act).is_some())
        };
        items.extend([
            zoom(Act::Actual, "Actual Size", "magnifyingglass").keys("⌘0").section(),
            zoom(Act::Bigger, "Zoom In", "plus.magnifyingglass").keys("⌘+"),
            zoom(Act::Smaller, "Zoom Out", "minus.magnifyingglass").keys("⌘-"),
        ]);
        Menu::new(menu::Kind::Actions, capitals(glyph.name), items, menu::WIDTH)
    }

    fn step(&self, browse: &mut Browse, down: bool) {
        browse.selection = self.grid.step(browse.selection, down);
        self.reveal(browse);
    }

    /// With one cell or none, the caret keeps these arrows.
    fn step_across(&self, browse: &mut Browse, right: bool) -> bool {
        let last = self.count().saturating_sub(1);
        if last > 0 {
            let at = browse.selection;
            browse.selection = if right { (at + 1).min(last) } else { at.saturating_sub(1) };
            self.reveal(browse);
        }
        last > 0
    }

    fn reveal(&self, browse: &mut Browse) {
        let Some((section, at)) = self.grid.place(browse.selection) else {
            return;
        };
        let row = at / self.grid.columns;
        if section == 0 && row == 0 {
            // The title over it shows too.
            return browse.list.to_top();
        }
        let Section { cells, top, .. } = &self.grid.sections[section];
        let top = top + row as f32 * self.grid.pitch();
        let last = row == (cells.len() - 1) / self.grid.columns;
        browse.list.reveal(top, top + if last { self.grid.side() } else { self.grid.pitch() });
    }

    fn perform(&mut self, core: &mut Core, browse: &mut Browse, act: Act) -> Option<Then> {
        let glyph = self.selected(browse)?;
        match act {
            Act::Run | Act::Second | Act::Keep => {
                let glyphs = self.glyphs.as_mut()?;
                mac::clip_text(&glyphs.all[glyph].shape(tone(core)));
                match act {
                    Act::Run => {
                        mac::paste(80);
                    }
                    Act::Keep => {
                        mac::paste(50);
                        self.use_here(browse, glyph)?;
                        self.update(core, browse);
                        self.reveal(browse);
                        return Some(Then::Stay);
                    }
                    _ => {}
                }
                glyphs.count_use(glyph);
                return Some(Then::Leave { back: act == Act::Run });
            }
            Act::Pin => self.turn_pin(browse, glyph)?,
            Act::Up | Act::Down => {
                // At an end the key is still this screen's.
                if self.move_pin(browse, glyph, act == Act::Down).is_none() {
                    return Some(Then::Stay);
                }
            }
            Act::Actual | Act::Bigger | Act::Smaller => match self.zoom(core, act) {
                Some(columns) => self.zoomed = Some(columns).filter(|&to| to != usual(core)),
                None => return Some(Then::Stay),
            },
            _ => return None,
        }
        self.update(core, browse);
        self.reveal(browse);
        Some(Then::Stay)
    }

    fn draw(&mut self, pen: &mut Pen<'_, '_>, core: &Core, browse: &mut Browse) -> Option<Act> {
        if self.grid.cells.is_empty() {
            let none = t("No emoji found");
            parts::nothing(pen, (0.0, SIZE.0), "magnifyingglass", none, "");
            return None;
        }
        let Emoji { glyphs, grid, halo, .. } = self;
        let (glyphs, tone) = (glyphs.as_ref()?, tone(core));
        let (columns, font, side, pitch) = (grid.columns, grid.font(), grid.side(), grid.pitch());
        let mut asked = None;
        let Browse { list, hover, selection, .. } = browse;
        list.show(pen, rect(0.0, 0.0, SIZE.0, SIZE.1), grid.height, |pen, shown| {
            for Section { title, cells, top } in &grid.sections {
                let title_y = top - 22.0;
                let rows = cells.len().div_ceil(columns);
                if title_y >= shown.end || top + rows as f32 * pitch <= shown.start {
                    continue;
                }
                let wide = pen.text(INSET, title_y, title, SECTION, ink::SECONDARY);
                let count = grouped(cells.len());
                let digits = SECTION.with(mac::DIGITS);
                pen.text(INSET + wide + 6.0, title_y, &count, digits, ink::TERTIARY);
                // A cast of less than nothing is nothing.
                let first = ((shown.start - top) / pitch) as usize * columns;
                let end = ((shown.end - top) / pitch).ceil() as usize * columns;
                for at in first..end.min(cells.len()) {
                    let cell = cells.start + at;
                    let x = INSET + (at % columns) as f32 * pitch;
                    let y = top + (at / columns) as f32 * pitch;
                    let r = rect(half(x), half(y), half(x + side) - half(x), half(y + side) - half(y));
                    let chosen = cell == *selection;
                    let back = Back {
                        radius: RADIUS,
                        tone: Some(if chosen { ink::SELECTION } else { ink::CELL }),
                        hover: (hover.armed && !chosen).then_some(ink::ROW_HOVER),
                    };
                    let area = pen.part(("cell", cell), r, back, |pen| {
                        hover.rest(pen, Rect { y: r.y - shown.start, ..r });
                        let whole = rect(0.0, 0.0, r.w, r.h);
                        let glyph = &glyphs.all[grid.cells[cell]];
                        let shape = glyph.shape(tone);
                        let tone = if glyph.is_letter() { ink::LABEL } else { ink::PRIMARY };
                        if chosen {
                            let (size, color) = ((r.w, r.h), tone.of(pen.ink.dark));
                            halo.take_if(|halo| {
                                (&halo.shape, halo.size, halo.color) != (&shape, size, color)
                            });
                            let make = || Halo::of(shape.clone(), side, size, color);
                            pen.framed(&halo.get_or_insert_with(make).wash, whole, RADIUS);
                        }
                        let pic = pen.ink.text(&shape, font.with(mac::NATIVE), 0.0, tone);
                        let (dx, dy) = ((side - pic.width) / 2.0, (side - pic.height) / 2.0 + 0.5);
                        pen.put(&pic, half(x + dx) - r.x, half(y + dy) - r.y);
                        if let Some(halo) = halo.as_ref().filter(|_| chosen) {
                            pen.border(whole, RADIUS, 2.0, ink::CELL_CHOSEN);
                            pen.framed(&halo.edge, whole, RADIUS);
                            inner_line(pen, whole, 1.0);
                        }
                    });
                    let over = f32::from(hover.armed && area.hovered());
                    let over = pen.ui.animate_with(("over", cell), over, motion::hover());
                    if over > 0.0 && !chosen {
                        pen.border(r, RADIUS, 2.0, ink::CELL_HOVER.fade(over));
                        inner_line(pen, r, over);
                    }
                    if area.clicked() || area.secondary_clicked() {
                        *selection = cell;
                        pen.ui.request_repaint();
                    }
                    if area.secondary_clicked() {
                        asked = Some(Act::Menu);
                    } else if area.double_clicked() {
                        asked = Some(Act::Run);
                    }
                }
            }
        });
        asked
    }
}

/// The line between the edge of a cell and what is in it.
fn inner_line(pen: &mut Pen<'_, '_>, cell: Rect, share: f32) {
    let inside = rect(cell.x + 2.0, cell.y + 2.0, cell.w - 4.0, cell.h - 4.0);
    pen.border(inside, RADIUS - 2.0, 1.0, ink::CELL_INSIDE.fade(share));
}

/// The first letter of each word large, as Foundation does it.
fn capitals(name: &str) -> String {
    let mut before = ' ';
    let mut out = String::with_capacity(name.len());
    for c in name.chars() {
        let inside = before.is_alphabetic() || matches!(before, '\'' | '’');
        if inside {
            out.push(c);
        } else {
            out.extend(c.to_uppercase());
        }
        before = c;
    }
    out
}

/// Points in a cell for which the halo is worked out, along each side; it has no edges.
const NODES: usize = 24;

impl Halo {
    /// As Tinycast has it: the glyph, larger than the cell, blurred and twice as rich in color.
    /// `size` is that of the cell in whole pixels, `side` what it would be.
    fn of(shape: Cow<'static, str>, side: f32, size: (f32, f32), color: u32) -> Halo {
        const LARGER: f32 = 1.6;
        /// SwiftUI blurs so much further than a bell curve of the radius.
        const WIDER: f32 = 1.036;
        const OPACITY: f32 = 0.76;
        const WASH: f32 = 0.25;
        const EDGE: f32 = 0.30;
        /// So many pixels of the glyph are taken as one.
        const BLOCK: usize = 4;
        let image = mac::text(&shape, Font::new(side, 400), 0.0, color);
        let (across, down) =
            ((image.w as usize).div_ceil(BLOCK), (image.h as usize).div_ceil(BLOCK));
        // The colors, times how much is covered there.
        let mut blocks = vec![[0.0_f32; 4]; across * down];
        for (i, pixel) in image.rgba.iter().flat_map(|rgba| rgba.chunks_exact(4)).enumerate() {
            let (x, y) = (i % image.w as usize, i / image.w as usize);
            let covers = f32::from(pixel[3]) / 255.0 / (BLOCK * BLOCK) as f32;
            let block = &mut blocks[y / BLOCK * across + x / BLOCK];
            for (sum, value) in block.iter_mut().zip([pixel[0], pixel[1], pixel[2], 255]) {
                *sum += covers * f32::from(value) / 255.0;
            }
        }
        // What each block along a line gives to each point; `start` is where the first begins.
        let weights = |blocks: usize, start: f32| -> Vec<f32> {
            let sigma = (0.28 * side).max(16.0) * WIDER;
            let step = BLOCK as f32 / mac::SCALE * LARGER;
            let share = step / (sigma * std::f32::consts::TAU.sqrt());
            let weight = |node: usize, block: usize| {
                let at = start + (block as f32 + 0.5) * step;
                let far = (at - node as f32 * side / (NODES - 1) as f32) / sigma;
                (far * far / -2.0).exp() * share
            };
            (0..NODES * blocks).map(|i| weight(i / blocks, i % blocks)).collect()
        };
        // A glyph wider than the cell begins at its left edge before it is made larger.
        let left = image.x - image.width.min(side) / 2.0;
        let columns = weights(across, side / 2.0 + left * LARGER);
        let rows = weights(down, side / 2.0 + (image.y - image.height / 2.0) * LARGER);
        let blend = |weights: &[f32], values: &mut dyn Iterator<Item = [f32; 4]>| {
            let mut sums = [0.0_f32; 4];
            for (weight, value) in weights.iter().zip(values) {
                for (sum, value) in sums.iter_mut().zip(value) {
                    *sum += weight * value;
                }
            }
            sums
        };
        let lines: Vec<[f32; 4]> = (0..NODES * down)
            .map(|i| {
                let (node, line) = (i % NODES, i / NODES);
                let line = &blocks[line * across..][..across];
                blend(&columns[node * across..][..across], &mut line.iter().copied())
            })
            .collect();
        let nodes: Vec<[f32; 4]> = (0..NODES * NODES)
            .map(|i| {
                let column = &mut lines[i % NODES..].iter().step_by(NODES).copied();
                let [r, g, b, covers] = blend(&rows[i / NODES * down..][..down], column);
                let gray = 0.213 * r + 0.715 * g + 0.072 * b;
                let rich = |c: f32| ((2.0 * c - gray) / covers.max(1e-6)).clamp(0.0, 1.0);
                [rich(r), rich(g), rich(b), covers * OPACITY]
            })
            .collect();
        let whole = |_, _| WASH;
        // The outer edge is that of the frame it is shown in.
        let ring = |x: f32, y: f32| {
            let inner = RADIUS - 2.0;
            let far = |at: f32, size: f32| (at - size / 2.0).abs() - (size / 2.0 - RADIUS);
            let (x, y) = (far(x, size.0), far(y, size.1));
            let past = x.max(0.0).hypot(y.max(0.0)) + x.max(y).min(0.0) - inner;
            (past * mac::SCALE + 0.5).clamp(0.0, 1.0) * EDGE
        };
        let wash = spread(&nodes, size, whole);
        let edge = spread(&nodes, size, ring);
        Halo { shape, size, color, wash, edge }
    }
}

/// A picture of `size` points with the colors of the nodes, so much of them as `share` says.
fn spread(nodes: &[[f32; 4]], size: (f32, f32), share: impl Fn(f32, f32) -> f32) -> Pic {
    let (w, h) = ((size.0 * mac::SCALE) as usize, (size.1 * mac::SCALE) as usize);
    let mix = |a: [f32; 4], b: [f32; 4], t: f32| -> [f32; 4] {
        std::array::from_fn(|i| a[i] + (b[i] - a[i]) * t)
    };
    // The node before a pixel, and how far it is on the way to the next.
    let place = |pixel: usize, pixels: usize| {
        let at = (pixel as f32 + 0.5) / pixels as f32 * (NODES - 1) as f32;
        (at as usize, at.fract())
    };
    let mut rgba = Vec::with_capacity(w * h * 4);
    for y in 0..h {
        let (row, t) = place(y, h);
        let (above, below) = (&nodes[row * NODES..][..NODES], &nodes[(row + 1) * NODES..][..NODES]);
        let line: [[f32; 4]; NODES] = std::array::from_fn(|i| mix(above[i], below[i], t));
        for x in 0..w {
            let (column, t) = place(x, w);
            let [r, g, b, covers] = mix(line[column], line[column + 1], t);
            let share = share((x as f32 + 0.5) / mac::SCALE, (y as f32 + 0.5) / mac::SCALE);
            rgba.extend([r, g, b, covers * share].map(|part| (part * 255.0 + 0.5) as u8));
        }
    }
    Pic {
        bitmap: Bitmap::from_rgba(w as u32, h as u32, rgba),
        w: size.0,
        h: size.1,
        ..Pic::default()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn grid(counts: &[usize]) -> Grid {
        let mut grid = Grid { columns: 8, ..Grid::default() };
        for &count in counts {
            grid.add("Results", 0..count);
        }
        grid
    }

    #[test]
    fn rows_keep_the_column() {
        let grid = grid(&[3, 20]);
        assert_eq!(grid.step(1, true), 4);
        // From the second row to the last, which is shorter.
        assert_eq!(grid.step(3 + 15, true), 3 + 19);
        assert_eq!(grid.step(3 + 19, true), 3 + 19);
        assert_eq!(grid.step(3 + 7, false), 2);
        assert_eq!(grid.step(2, false), 2);
    }

    #[test]
    fn capitals_are_foundations() {
        assert_eq!(capitals("1st place medal"), "1St Place Medal");
        assert_eq!(capitals("woman’s hat"), "Woman’s Hat");
        assert_eq!(capitals("upside-down face"), "Upside-Down Face");
    }
}
