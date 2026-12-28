//! The menus that open over the palette, with a field to look for an item.

use std::borrow::Cow;

use cpui::Rect;

use crate::field::{Field, FieldView};
use crate::fuzzy::Fit;
use crate::glass::View;
use crate::ink::{self, Ink, Pic, Tone};
use crate::list::TOP;
use crate::mac::{self, Caret};
use crate::palette::SIZE;
use crate::parts::{self, MENU_SYMBOL, ROW, SECTION};
use crate::pen::{Back, Pen, contains, rect};
use crate::screen::{Act, Hover, Then};
use crate::words::t;

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Kind {
    /// What the selected row can do, over the bottom bar's button.
    Actions,
    /// About, settings and quit, over the round button.
    App,
    /// What a screen shows, below its button in the header.
    Filter,
}

#[derive(Clone, PartialEq, Eq)]
pub enum Pick {
    Act(Act),
    Then(Then),
    Filter(usize),
}

#[derive(Clone, PartialEq, Eq)]
pub enum Glyph {
    Symbol(&'static str),
    /// The icon of the app at this path.
    File(Box<str>),
}

#[derive(Clone, PartialEq, Eq)]
pub struct Item {
    title: Cow<'static, str>,
    glyph: Glyph,
    keys: &'static str,
    pick: Pick,
    /// It starts a section.
    section: bool,
    danger: bool,
    enabled: bool,
}

impl Item {
    pub fn new(pick: Pick, title: impl Into<Cow<'static, str>>, symbol: &'static str) -> Item {
        Item {
            title: title.into(),
            glyph: Glyph::Symbol(symbol),
            keys: "",
            pick,
            section: false,
            danger: false,
            enabled: true,
        }
    }

    pub fn act(act: Act, title: impl Into<Cow<'static, str>>, symbol: &'static str) -> Item {
        Item::new(Pick::Act(act), title, symbol)
    }

    pub fn keys(self, keys: &'static str) -> Item {
        Item { keys, ..self }
    }

    pub fn section(self) -> Item {
        Item {
            section: true,
            ..self
        }
    }

    pub fn danger(self) -> Item {
        Item {
            danger: true,
            ..self
        }
    }

    /// One that cannot be chosen now is paler.
    pub fn enabled(self, enabled: bool) -> Item {
        Item { enabled, ..self }
    }

    /// Shows the icon of the app at `path` in place of the symbol, if there is one.
    pub fn icon(self, path: Option<&str>) -> Item {
        match path {
            Some(path) => Item {
                glyph: Glyph::File(path.into()),
                ..self
            },
            None => self,
        }
    }
}

/// What there is to do with a favorite, or to make it one: `is` it, and can it go up or down.
pub fn favorite(is: bool, up: bool, down: bool) -> impl Iterator<Item = Item> {
    let (title, symbol) =
        if is { ("Remove from Favorites", "star.slash") } else { ("Add to Favorites", "star") };
    let turn = Item::act(Act::Favorite, t(title), symbol).keys("⇧⌘F").section();
    let up = up.then(|| Item::act(Act::Up, t("Move Favorite Up"), "arrow.up").keys("⌥⌘↑"));
    let down =
        down.then(|| Item::act(Act::Down, t("Move Favorite Down"), "arrow.down").keys("⌥⌘↓"));
    [Some(turn), up, down].into_iter().flatten()
}

const ROW_HEIGHT: f32 = 36.0;
const GAP: f32 = 1.0;
/// Between two sections: a hairline with 8 points on both sides.
const PART: f32 = 16.5;
const INSET: f32 = 8.0;
const HEADER: f32 = 23.0;
/// Five rows and a half; more of them scroll.
const MOST: f32 = 204.0;
const SEARCH: f32 = 38.5;
pub const RADIUS: f32 = 16.0;
/// How wide a menu of actions is.
pub const WIDTH: f32 = 320.0;

pub struct Menu {
    pub kind: Kind,
    header: String,
    items: Vec<Item>,
    width: f32,
    pub query: Field,
    /// Those that answer the query.
    shown: Vec<usize>,
    chosen: usize,
    scroll: f32,
}

impl Menu {
    pub fn new(kind: Kind, header: impl Into<String>, items: Vec<Item>, width: f32) -> Menu {
        Menu {
            kind,
            header: header.into(),
            shown: (0..items.len()).collect(),
            items,
            width,
            query: Field::of_menu(),
            chosen: 0,
            scroll: 0.0,
        }
    }

    /// Starts with the item at `at`, as a filter's menu does with the one in use.
    pub fn chosen(mut self, at: usize) -> Menu {
        self.chosen = at.min(self.items.len().saturating_sub(1));
        // As near to the middle as it goes.
        let middle = (self.extent().1 - ROW_HEIGHT) / 2.0;
        self.scroll = self.top(self.chosen) - middle;
        self.limit();
        self
    }

    /// Looks for the items again when the query is another one: the best is chosen.
    pub fn refine(&mut self) {
        self.chosen = self.find();
        self.scroll = 0.0;
        self.settle();
    }

    /// Takes over what the selected row can do now; what was chosen stays so if it can.
    pub fn renew(&mut self, fresh: Menu) {
        self.header = fresh.header;
        self.items = fresh.items;
        self.find();
        self.settle();
    }

    /// Sets which items answer the query; gives the place of the best.
    fn find(&mut self) -> usize {
        let query = mac::fold(self.query.text().trim());
        let scores: Vec<(usize, i32)> = (self.items.iter().enumerate())
            .filter_map(|(at, item)| {
                let title = mac::fold(&item.title);
                Some((at, Fit::of(&query, &title)?.score(&title)))
            })
            .collect();
        let best = scores.iter().map(|&(_, score)| score).max();
        let first = scores.iter().position(|&(_, score)| Some(score) == best).unwrap_or(0);
        self.shown = scores.into_iter().map(|(at, _)| at).collect();
        first
    }

    fn settle(&mut self) {
        self.chosen = self.chosen.min(self.shown.len().saturating_sub(1));
        if !self.enabled(self.chosen) {
            self.chosen = (0..self.shown.len()).find(|&i| self.enabled(i)).unwrap_or(0);
        }
        self.reveal();
    }

    /// Whether the shown item at `i` can be chosen.
    fn enabled(&self, i: usize) -> bool {
        self.shown.get(i).is_some_and(|&at| self.items[at].enabled)
    }

    pub fn step(&mut self, down: bool) {
        let next = if down {
            (self.chosen + 1..self.shown.len()).find(|&i| self.enabled(i))
        } else {
            (0..self.chosen).rfind(|&i| self.enabled(i))
        };
        if let Some(next) = next {
            self.chosen = next;
            self.reveal();
        }
    }

    pub fn pick(&self) -> Option<Pick> {
        let item = &self.items[*self.shown.get(self.chosen)?];
        item.enabled.then(|| item.pick.clone())
    }

    fn head(&self) -> f32 {
        if self.header.is_empty() { 0.0 } else { HEADER }
    }

    /// Where each shown item is in the content.
    fn tops(&self) -> impl Iterator<Item = f32> {
        let mut y = self.head() - ROW_HEIGHT;
        self.shown.iter().enumerate().map(move |(i, &at)| {
            y += ROW_HEIGHT;
            if i > 0 {
                y += if self.items[at].section { PART } else { GAP };
            }
            y
        })
    }

    fn top(&self, i: usize) -> f32 {
        self.tops().nth(i).unwrap_or(0.0)
    }

    /// How high the content is, and what shows of it: a menu that scrolls ends amid a row.
    fn extent(&self) -> (f32, f32) {
        if self.shown.is_empty() {
            let one = self.head() + ROW_HEIGHT;
            return (one, one);
        }
        let most = MOST + self.head();
        let content = self.tops().last().unwrap_or(0.0) + ROW_HEIGHT;
        let folds = self.tops().map(|top| (top + ROW_HEIGHT / 2.0).floor());
        let fold = folds.take_while(|&fold| fold <= most).last().unwrap_or(most);
        (content, if content > most { fold } else { content })
    }

    fn limit(&mut self) {
        let (content, view) = self.extent();
        self.scroll = self.scroll.min(content - view).max(0.0);
    }

    fn reveal(&mut self) {
        // The first row brings the header with it.
        let top = if self.chosen == 0 { 0.0 } else { self.top(self.chosen) };
        let bottom = self.top(self.chosen) + ROW_HEIGHT;
        self.scroll = self.scroll.min(top).max(bottom - self.extent().1);
        self.limit();
    }

    pub fn place(&self) -> Rect {
        let (w, h) = (self.width, self.extent().1 + 2.0 * INSET + SEARCH);
        let bottom = SIZE.1 - INSET - h;
        match self.kind {
            Kind::Actions => rect(SIZE.0 - INSET - w, bottom, w, h),
            Kind::App => rect(INSET, bottom, w, h),
            Kind::Filter => rect(SIZE.0 - 2.0 * INSET - w, TOP, w, h),
        }
    }

    /// The part between the edge and the field, in the menu.
    fn rows(&self) -> Rect {
        let y = if self.kind == Kind::Filter { SEARCH } else { 0.0 };
        rect(0.0, y, self.width, self.extent().1 + 2.0 * INSET)
    }

    /// Where the line of its field begins, in the menu.
    fn field(&self) -> (f32, f32) {
        let y = if self.kind == Kind::Filter { 11.0 } else { self.rows().h + 10.5 };
        (18.0, y)
    }

    /// Where the caret is in the panel, for an input method.
    pub fn caret(&mut self) -> Rect {
        let (place, (x, y)) = (self.place(), self.field());
        let at = self.query.view(ROW.size, self.width - 36.0, "", true).at;
        rect(place.x + x + at, place.y + y, 2.0, 16.0)
    }

    /// The bar at the caret, on the menu's own glass.
    pub fn bar(&self, ink: &Ink) -> Option<Caret> {
        self.query.bar(ink, self.field(), 16.0)
    }

    /// Takes the pointer in the panel; gives what was clicked.
    pub fn point(&mut self, pen: &mut Pen<'_, '_>, hover: &Hover) -> Option<Pick> {
        let (place, rows) = (self.place(), self.rows());
        let mut picked = None;
        pen.cover("menu", place);
        let over = pen.ui.pointer().is_some_and(|at| contains(place, at));
        let scroll = pen.ui.input().scroll;
        if over && scroll != 0.0 {
            self.scroll -= scroll;
            self.limit();
        }
        let mut chosen = self.chosen;
        pen.within(rect(place.x, place.y + rows.y, rows.w, rows.h), 0.0, |pen| {
            for (i, top) in self.tops().enumerate() {
                let y = INSET + top - self.scroll;
                if y + ROW_HEIGHT <= 0.0 || y >= rows.h {
                    continue;
                }
                let row = rect(INSET, y, self.width - 2.0 * INSET, ROW_HEIGHT);
                let area = pen.part(("item", i), row, Back::default(), |pen| {
                    hover.rest(pen, rect(row.x + place.x, row.y + place.y + rows.y, row.w, row.h));
                });
                if !self.enabled(i) {
                    continue;
                }
                if hover.armed && area.hovered() {
                    chosen = i;
                }
                if area.clicked() {
                    picked = Some(self.items[self.shown[i]].pick.clone());
                }
            }
        });
        if chosen != self.chosen {
            self.chosen = chosen;
            pen.ui.request_repaint();
        }
        picked
    }

    /// What its picture shows now.
    pub fn view(&mut self) -> MenuView {
        let bottom = self.kind != Kind::Filter;
        let prompt = t(if bottom { "Search for actions…" } else { "Search…" });
        MenuView {
            header: self.header.clone(),
            rows: self.rows(),
            items: self
                .tops()
                .zip(&self.shown)
                .enumerate()
                .map(|(i, (top, &at))| (top - self.scroll, i == self.chosen, self.items[at].clone()))
                .collect(),
            scroll: self.scroll,
            field: self.field(),
            query: self.query.view(ROW.size, self.width - 36.0, prompt, true),
        }
    }
}

#[derive(PartialEq)]
pub struct MenuView {
    header: String,
    rows: Rect,
    /// Where each is, whether it is the chosen one, and what it says.
    items: Vec<(f32, bool, Item)>,
    scroll: f32,
    field: (f32, f32),
    query: FieldView,
}

impl View for MenuView {
    fn draw(&self, pen: &mut Pen<'_, '_>) {
        const HAIR: f32 = 0.5;
        let Rect { y, w, h, .. } = self.rows;
        // The hairline is on the side of the rows where the field is.
        let line = if y > 0.0 { y - HAIR } else { h };
        pen.fill(rect(0.0, line, w, HAIR), 0.0, ink::SEPARATOR);
        pen.within(self.rows, 0.0, |pen| {
            let top = INSET - self.scroll;
            pen.cut(18.0, top + 5.0, w - 36.0, &self.header, SECTION, ink::LABEL_2);
            for (i, (y, chosen, item)) in self.items.iter().enumerate() {
                let y = INSET + y;
                if y + ROW_HEIGHT <= 0.0 || y - PART >= h {
                    continue;
                }
                if i > 0 && item.section {
                    pen.fill(rect(16.0, y - INSET - HAIR, w - 32.0, HAIR), 0.0, ink::SEPARATOR);
                }
                item.draw(pen, y, w, *chosen);
            }
            if self.items.is_empty() {
                let y = h - INSET - ROW_HEIGHT + 10.0;
                pen.center(w / 2.0, y, t("No Results"), ROW, ink::TERTIARY);
            }
        });
        let (x, y) = self.field;
        self.query.draw(pen, x, y, 16.0);
    }
}

impl Item {
    fn draw(&self, pen: &mut Pen<'_, '_>, y: f32, width: f32, chosen: bool) {
        const RED: Tone = ink::DANGER;
        // Tinycast's own share, and the system's half for a button that is off.
        let fade = |tone: Tone| if self.enabled { tone } else { tone.fade(0.45 * 0.5) };
        if chosen && self.enabled {
            pen.fill(rect(INSET, y, width - 2.0 * INSET, ROW_HEIGHT), 10.0, ink::MENU_HOVER);
        }
        let slot = rect(16.0, y + 8.0, 20.0, 20.0);
        // `Color.primary`: on glass it has all of the ink, drawn by the system.
        let (text, symbol) =
            if self.danger { (RED, RED) } else { (ink::PRIMARY, ink::MENU_SYMBOL) };
        match &self.glyph {
            Glyph::Symbol(name) => pen.symbol(slot, name, MENU_SYMBOL, fade(symbol)),
            Glyph::File(path) => {
                let icon: Pic = pen.ink.icon(path, slot.w);
                pen.put(&icon, slot.x, slot.y);
            }
        }
        const TITLE: f32 = 44.0;
        let mut room = width - 16.0 - TITLE;
        if !self.keys.is_empty() {
            let wide = parts::caps_width(pen, self.keys);
            let tones = (fade(ink::SECONDARY), fade(ink::BORDER));
            parts::caps_in(pen, width - 16.0 - wide, y + 9.0, self.keys, tones);
            room -= wide + 22.0;
        }
        pen.cut(TITLE, y + 10.0, room, &self.title, ROW, fade(text));
    }
}
