//! The first screen: apps, panes, system actions and commands, found by what is typed.

use std::borrow::Cow;

use cpui::{DragEnd, DragOut, Rect};

use crate::disk::Hit;
use crate::hud::Mood;
use crate::{actions, files, finder, store};
use crate::ink::{self, half};
use crate::items::{Entry, Kind};
use crate::link::Link;
use crate::menu::{self, Item, Menu};
use crate::mac::{self, Font};
use crate::palette::SIZE;
use crate::parts::{self, ROW, SECTION, Slot, TRAILING};
use crate::pen::{Back, Pen, rect};
use crate::rank::{self, Answer, Named};
use crate::screen::{Act, Browse, Core, Mode, Screen, Then};
use crate::settings::Page;
use crate::words::{t, tf};

const HIGH: f32 = 38.0;
const INSET: f32 = 8.0;
const ICON: f32 = 26.0;
/// Where a row's content ends.
const RIGHT: f32 = SIZE.0 - 3.0 * INSET;
/// Above the first row or header, and below the last row.
const ABOVE: f32 = 4.0;
const BELOW: f32 = 8.0;

#[derive(Clone, Copy, PartialEq, Eq)]
enum What {
    Entry(u32),
    /// The how manyth of the files that are shown.
    File(u32),
    /// Looks for the query with another screen.
    Fallback,
    /// The calculator's.
    Card,
}

enum Row {
    Head(Cow<'static, str>),
    /// One that can be selected: the how manyth of them.
    Line(usize, What),
}

/// What the rows were worked out from.
#[derive(Default, PartialEq)]
struct Seen {
    query: String,
    items: u32,
    usage: u32,
    store: u32,
    files: u32,
    card: u32,
}

#[derive(Default)]
pub struct Launcher {
    rows: Vec<(f32, Row)>,
    /// The places in `rows` of those that can be selected.
    picks: Vec<usize>,
    /// So many of them, the first ones, are favorites.
    pinned: usize,
    files: Vec<Hit>,
    height: f32,
    answer: Answer,
    seen: Seen,
}

pub fn section_height(first: bool) -> f32 {
    if first { 22.0 } else { 30.0 }
}

/// The title over a section of rows.
pub fn section(pen: &mut Pen<'_, '_>, y: f32, title: &str) -> f32 {
    let down = if y <= ABOVE { 4.0 } else { 12.0 };
    pen.text(16.0, y + down, title, SECTION, ink::LABEL_2)
}

/// A query that is long shows its two ends.
fn elided(query: &str) -> Cow<'_, str> {
    const MOST: usize = 72;
    let count = query.chars().count();
    if count <= MOST {
        return query.into();
    }
    let byte = |at: usize| query.char_indices().nth(at).map_or(query.len(), |(at, _)| at);
    let (head, tail) = (byte(MOST / 2), byte(count - MOST / 2 + 1));
    format!("{}…{}", &query[..head], &query[tail..]).into()
}

impl Launcher {
    fn head(&mut self, title: impl Into<Cow<'static, str>>) {
        let first = self.rows.is_empty();
        self.rows.push((self.height, Row::Head(title.into())));
        self.height += section_height(first);
    }

    fn line(&mut self, what: What) {
        self.picks.push(self.rows.len());
        self.rows.push((self.height, Row::Line(self.picks.len() - 1, what)));
        self.height += HIGH;
    }

    fn file(&mut self, hit: Hit) {
        self.files.push(hit);
        self.line(What::File(self.files.len() as u32 - 1));
    }

    /// What the row is that can be selected as the `pick`th.
    fn what(&self, pick: usize) -> Option<What> {
        match self.rows[*self.picks.get(pick)?].1 {
            Row::Line(_, what) => Some(what),
            Row::Head(_) => None,
        }
    }

    fn selected(&self, browse: &Browse) -> Option<What> {
        self.what(browse.selection)
    }

    fn entry<'a>(&self, core: &'a Core, browse: &Browse) -> Option<&'a Entry> {
        match self.selected(browse)? {
            What::Entry(at) => Some(&core.items.all[at as usize]),
            What::File(_) | What::Fallback | What::Card => None,
        }
    }

    /// What the list of favorites knows the `pick`th by.
    fn key(&self, core: &Core, pick: usize) -> Option<String> {
        match self.what(pick)? {
            What::Entry(at) => Some(core.items.all[at as usize].key.to_string()),
            What::File(at) => Some(self.files[at as usize].key()),
            What::Fallback | What::Card => None,
        }
    }

    /// Whether the selected row is a favorite that can go up or down.
    fn moves(&self, browse: &Browse) -> (bool, bool) {
        let at = browse.selection;
        (at > 0 && at < self.pinned, at + 1 < self.pinned)
    }

    /// Changes places with the next favorite that is shown; one that is hidden keeps its own.
    fn move_favorite(&self, core: &mut Core, browse: &mut Browse, down: bool) -> Option<Then> {
        let from = browse.selection;
        let to = if down { from + 1 } else { from.checked_sub(1)? };
        if from.max(to) >= self.pinned {
            return None;
        }
        let (one, other) = (self.key(core, from)?, self.key(core, to)?);
        let keys = core.store.list("favorites").map(|key| match key {
            key if key == one => &*other,
            key if key == other => &*one,
            key => key,
        });
        let keys = store::joined(keys);
        core.store.put("favorites", &keys);
        browse.selection = to;
        Some(Then::Stay)
    }

    /// Makes the selected row a favorite, or no longer one. The selection stays with them: at the
    /// top, or at the one above.
    fn turn_favorite(&self, core: &mut Core, browse: &mut Browse) -> Option<Then> {
        let key = self.key(core, browse.selection)?;
        let is = core.store.has("favorites", &key);
        if browse.query.blank() {
            let was = (0..self.pinned).find(|&pick| self.key(core, pick).as_ref() == Some(&key));
            browse.selection = was.map_or(0, |at| at.saturating_sub(1));
            browse.list.to_top();
        }
        core.store.list_set("favorites", &key, !is);
        Some(Then::Stay)
    }

    fn act_on(&mut self, core: &mut Core, browse: &mut Browse, act: Act) -> Option<Then> {
        match act {
            Act::Favorite => return self.turn_favorite(core, browse),
            Act::Up | Act::Down => return self.move_favorite(core, browse, act == Act::Down),
            _ => {}
        }
        if let What::File(at) = self.selected(browse)? {
            return files::perform(core, &self.files[at as usize], act);
        }
        let entry = self.entry(core, browse)?;
        let files = matches!(entry.kind, Kind::App | Kind::Pane);
        let runs = entry.kind == Kind::App && core.runs(&entry.id);
        match act {
            Act::Run => {
                let query = browse.query.text().trim().to_owned();
                // A query that names the kind was no search for this one.
                let search = rank::names_kind(entry.kind, &query) == Named::No;
                let at = self.selected(browse);
                let Some(What::Entry(at)) = at else {
                    return None;
                };
                return Some(run(core, at as usize, if search { &query } else { "" }));
            }
            Act::Second if files => mac::reveal(&entry.id),
            Act::Copy => {
                mac::clip_text(&Link::to(entry));
                core.say(t("Deeplink copied"), Mood::Good);
            }
            Act::Restart if runs => mac::restart(&entry.id),
            Act::Quit | Act::ForceQuit if runs => {
                mac::quit(&entry.id, act == Act::ForceQuit);
                // The app used before is active again, unless it is the one that quits.
                let before = mac::target().is_some_and(|(_, path)| *path == *entry.id);
                return Some(Then::Leave { back: !before });
            }
            Act::Reset => {
                let key = entry.key.clone();
                core.usage.forget(&key);
                return Some(Then::Stay);
            }
            Act::Hide => {
                let key = entry.key.clone();
                core.store.list_set("hidden", &key, true);
                return Some(Then::Stay);
            }
            _ => return None,
        }
        Some(Then::Leave { back: false })
    }

    fn draw_entry(&self, pen: &mut Pen<'_, '_>, core: &Core, entry: &Entry, number: Option<Slot>) {
        const LEFT: f32 = 44.0;
        let icon = pen.ink.entry(entry, ICON);
        pen.put(&icon, INSET, 6.0);
        if entry.kind == Kind::App && core.runs(&entry.id) {
            pen.fill(rect(19.5, 32.0, 3.0, 3.0), 1.5, ink::LABEL_2);
        }
        // A spacer stands before it, of 8 points at least.
        let end = RIGHT - parts::trailing(pen, RIGHT, entry.kind.label(), number) - 28.0;
        let mut x = LEFT;
        x += pen.cut(x, 11.0, end - x, &entry.name, ROW, ink::LABEL);
        if !entry.subtitle.is_empty() && end - x > 60.0 {
            x += 10.0 + pen.cut(x + 10.0, 11.5, end - x - 10.0, &entry.subtitle, TRAILING, ink::LABEL_2);
        }
        if let Some((alias, _)) = &entry.alias {
            let pic = pen.ink.text(alias, TRAILING, 0.0, ink::LABEL_2);
            pen.fill(rect(x + 10.0, 9.5, pic.width + 12.0, 19.0), 6.0, ink::SURFACE);
            pen.put(&pic, x + 16.0, 11.5);
            x += 22.0 + pic.width;
        }
        if let Some(keys) = &entry.hotkey {
            parts::caps(pen, x + 10.0, 10.0, keys);
        }
    }
}

impl Launcher {
    /// The favorites as they are ordered: entries, by their places, among files.
    fn pin(&mut self, core: &Core, entries: &[u32], mut files: Vec<Hit>) {
        self.pinned = entries.len() + files.len();
        if self.pinned == 0 {
            return;
        }
        self.head(t("Favorites"));
        files.reverse();
        let mut entries = entries.iter().copied().peekable();
        for key in core.store.list("favorites") {
            if let Some(hit) = files.pop_if(|hit| hit.key() == key) {
                self.file(hit);
            } else if let Some(at) = entries.next_if(|&at| *core.items.all[at as usize].key == *key) {
                self.line(What::Entry(at));
            }
        }
    }

    /// Apps and files can be dragged to other programs.
    fn dragged(&self, core: &Core, what: What) -> DragOut {
        match what {
            What::File(at) => files::dragged(&self.files[at as usize]),
            What::Entry(at) if core.items.all[at as usize].kind == Kind::App => {
                DragOut::files([&*core.items.all[at as usize].id])
            }
            _ => DragOut::default(),
        }
    }
}

/// What one of the program's own commands asks for.
fn command(id: &str) -> Then {
    match id {
        "command:calculator-history" => Then::Enter(Mode::Sums),
        "command:clipboard-history" => Then::Enter(Mode::Clips),
        "command:search-emoji" => Then::Enter(Mode::Emoji),
        "command:search-files" => Then::Enter(Mode::Files),
        "command:paste-sequentially" => Then::PasteNext,
        "command:settings" => Then::Settings(Page::General),
        "command:about" => Then::Settings(Page::About),
        "command:quit" => Then::Quit,
        _ => Then::Stay,
    }
}

/// Does what the entry stands for. A shortcut or a link hides an app that is in front already.
pub fn start(entry: &Entry, toggles: bool) -> Then {
    match entry.kind {
        Kind::App if toggles => mac::toggle(&entry.id),
        Kind::App => {
            mac::open(&entry.id);
        }
        Kind::Pane => {
            mac::open(&format!("x-apple.systempreferences:{}", entry.key));
        }
        Kind::Action => return actions::named(&entry.id).map_or(Then::Stay, Then::Act),
        Kind::Command => return command(&entry.id),
    }
    Then::Leave { back: false }
}

/// Runs an entry of the list, found by `query`.
pub fn run(core: &mut Core, at: usize, query: &str) -> Then {
    let entry = &core.items.all[at];
    core.usage.visit(&entry.key, query);
    start(entry, false)
}

impl Screen for Launcher {
    fn update(&mut self, core: &mut Core, browse: &mut Browse) {
        core.items.settle(&core.store);
        core.ask(&browse.query);
        let same = self.seen.query == browse.query.text()
            && self.seen.items == core.items.version
            && self.seen.usage == core.usage.version
            && self.seen.store == core.store.version
            && self.seen.files == core.files.version
            && self.seen.card == core.card.version;
        if same {
            return;
        }
        self.seen = Seen {
            query: browse.query.text().to_owned(),
            items: core.items.version,
            usage: core.usage.version,
            store: core.store.version,
            files: core.files.version,
            card: core.card.version,
        };
        self.rows.clear();
        self.picks.clear();
        self.files.clear();
        self.height = ABOVE;
        if core.card.is_there() {
            self.head(t("Calculator"));
            self.line(What::Card);
            self.height += core.card.tall + 4.0 - HIGH;
        }
        self.answer = rank::answer(&core.items, &core.store, &core.usage, browse.query.text());
        let Answer {
            favorites,
            suggested,
            matched,
            ..
        } = self.answer;
        let found = std::mem::take(&mut self.answer.found);
        let blank = browse.query.blank();
        let (pinned, rest) = found.split_at(favorites);
        let pins = finder::favorites(&core.store).filter(|_| blank);
        self.pin(core, pinned, pins.collect());
        let mut rest = rest.iter().copied();
        let titled = [("Suggestions", suggested), ("Results", matched)];
        for (title, count) in titled.into_iter().filter(|&(_, count)| count > 0) {
            self.head(t(title));
            rest.by_ref().take(count).for_each(|at| self.line(What::Entry(at)));
        }
        let mut kind = None;
        for at in rest {
            let of = core.items.all[at as usize].kind;
            if kind != Some(of) {
                kind = Some(of);
                self.head(of.section());
            }
            self.line(What::Entry(at));
        }
        self.answer.found = found;
        let near = core.files.near(&core.store, browse.query.text());
        if !near.is_empty() {
            self.head(t("Files"));
            near.into_iter().for_each(|hit| self.file(hit));
        }
        let fallback = core.store.on("files", false) && core.store.on("fallback.files", true);
        if fallback && !blank {
            self.head(tf("Use “%@” with…", &[&elided(browse.query.text().trim())]));
            self.line(What::Fallback);
        }
        self.height += BELOW;
        browse.selection = browse.selection.min(self.picks.len().saturating_sub(1));
    }

    fn count(&self) -> usize {
        self.picks.len()
    }

    fn acts(&self, core: &Core, browse: &Browse) -> bool {
        self.selected(browse).is_some_and(|what| what != What::Card || core.card.acts())
    }

    fn verb(&self, core: &Core, browse: &Browse) -> Cow<'static, str> {
        let verb = match self.selected(browse) {
            Some(What::Entry(at)) => core.items.all[at as usize].kind.verb(),
            Some(What::File(at)) => files::verb(&self.files[at as usize]),
            Some(What::Card) => t("Copy Answer"),
            Some(What::Fallback) | None => t("Search Files"),
        };
        verb.into()
    }

    fn menu(&self, core: &Core, browse: &Browse) -> Menu {
        let (up, down) = self.moves(browse);
        match self.selected(browse) {
            Some(What::File(at)) => return files::menu(core, &self.files[at as usize], up, down),
            Some(What::Card) => return core.card.menu(),
            _ => {}
        }
        let Some(entry) = self.entry(core, browse) else {
            let name = t("Search Files");
            let items = vec![
                Item::act(Act::Run, name, "list.bullet.rectangle").keys("↵"),
                Item::act(Act::Configure, t("Configure Fallbacks…"), "slider.horizontal.3")
                    .section(),
            ];
            return Menu::new(menu::Kind::Actions, name, items, menu::WIDTH);
        };
        let kind = entry.kind;
        let symbol = match kind {
            Kind::App | Kind::Command => "list.dash.header.rectangle",
            Kind::Pane | Kind::Action => "list.bullet.rectangle",
        };
        let mut items = vec![Item::act(Act::Run, kind.verb(), symbol).keys("↵")];
        if matches!(kind, Kind::App | Kind::Pane) {
            items.push(Item::act(Act::Second, t("Show in Finder"), "folder").keys("⌘↵"));
        }
        items.extend(menu::favorite(core.store.has("favorites", &entry.key), up, down));
        items.push(Item::act(Act::Copy, t("Copy Deeplink"), "link").keys("⇧⌘C"));
        if core.usage.known(&entry.key) {
            items.push(Item::act(Act::Reset, t("Reset Ranking"), "arrow.counterclockwise"));
        }
        items.push(Item::act(Act::Hide, t("Hide from Search"), "eye.slash").keys("⇧⌘H"));
        if kind == Kind::App && core.runs(&entry.id) {
            items.extend([
                Item::act(Act::Restart, t("Restart Application"), "arrow.clockwise")
                    .keys("⌘R")
                    .section(),
                Item::act(Act::Quit, t("Quit Application"), "power").keys("⌃⇧Q"),
                Item::act(Act::ForceQuit, t("Force Quit Application"), "xmark.circle")
                    .keys("⌃⌥⇧Q"),
            ]);
        }
        Menu::new(menu::Kind::Actions, &*entry.name, items, menu::WIDTH)
    }

    fn step(&self, browse: &mut Browse, down: bool) {
        let last = self.picks.len().saturating_sub(1);
        let at = browse.selection;
        browse.selection = if down { (at + 1).min(last) } else { at.saturating_sub(1) };
        self.reveal(browse);
    }

    fn reveal(&self, browse: &mut Browse) {
        if browse.selection == 0 {
            browse.list.to_top();
        } else if let Some(&at) = self.picks.get(browse.selection) {
            let top = self.rows[at].0;
            browse.list.reveal(top, top + HIGH);
        }
    }

    fn perform(&mut self, core: &mut Core, browse: &mut Browse, act: Act) -> Option<Then> {
        if act == Act::Configure {
            return Some(Then::Settings(Page::Fallbacks));
        }
        if let Act::Slot(slot) = act {
            return match self.what(slot).filter(|_| slot < self.pinned)? {
                What::Entry(at) => Some(run(core, at as usize, "")),
                What::File(at) => files::perform(core, &self.files[at as usize], Act::Run),
                What::Fallback | What::Card => None,
            };
        }
        match self.selected(browse)? {
            What::Fallback => return (act == Act::Run).then_some(Then::Search(Mode::Files)),
            What::Card => return core.card.perform(&mut core.sums, act),
            What::Entry(_) | What::File(_) => {}
        }
        let then = self.act_on(core, browse, act);
        if then == Some(Then::Stay) {
            // The rows may be others now.
            self.update(core, browse);
            self.reveal(browse);
        }
        then
    }

    fn draw(&mut self, pen: &mut Pen<'_, '_>, core: &Core, browse: &mut Browse) -> Option<Act> {
        if self.rows.is_empty() {
            parts::nothing(pen, (0.0, SIZE.0), "magnifyingglass", t("No apps found"), "");
            return None;
        }
        let mut asked = None;
        let Browse {
            list,
            hover,
            selection,
            numbers,
            ..
        } = browse;
        let place = rect(0.0, 0.0, SIZE.0, SIZE.1);
        list.show(pen, place, self.height, |pen, shown| {
            let high = |row: &Row| match row {
                Row::Line(_, What::Card) => core.card.tall,
                _ => HIGH,
            };
            let first = self.rows.partition_point(|(y, row)| y + high(row) <= shown.start);
            let rows = self.rows[first..].iter().take_while(|(y, _)| *y < shown.end);
            for (i, (y, row)) in rows.enumerate() {
                let (pick, what) = match row {
                    Row::Head(title) => {
                        let wide = section(pen, *y, title);
                        let next = self.rows.get(first + i + 1);
                        if let Some((_, Row::Line(_, What::Fallback))) = next
                            && configure(pen, 16.0 + wide + 6.0, *y)
                        {
                            asked = Some(Act::Configure);
                        }
                        continue;
                    }
                    Row::Line(pick, what) => (*pick, *what),
                };
                let r = rect(INSET, *y, SIZE.0 - 2.0 * INSET, high(row));
                let back = back(pick == *selection, hover.armed);
                let area = pen.part(("row", pick), r, back, |pen| {
                    hover.rest(pen, Rect { y: r.y - shown.start, ..r });
                    let number = (*numbers > 0.0 && pick < self.pinned.min(10)).then_some((pick, *numbers));
                    let entry = match what {
                        What::Entry(at) => Some(at as usize),
                        What::File(at) => {
                            files::draw_near(pen, &self.files[at as usize], RIGHT, number);
                            None
                        }
                        What::Fallback => core.items.find("command:search-files"),
                        What::Card => {
                            core.card.draw(pen);
                            None
                        }
                    };
                    if let Some(at) = entry {
                        self.draw_entry(pen, core, &core.items.all[at], number);
                    }
                });
                if area.clicked() || area.secondary_clicked() {
                    *selection = pick;
                    asked = Some(if area.clicked() { Act::Run } else { Act::Menu });
                }
                if pen.ui.drag_out(&area, || self.dragged(core, what)) == Some(DragEnd::Dropped) {
                    asked = Some(Act::Leave);
                }
            }
        });
        asked
    }
}

/// The small button after the title over the fallbacks.
fn configure(pen: &mut Pen<'_, '_>, x: f32, y: f32) -> bool {
    const GEAR: Font = SECTION.with(mac::SMALL);
    let y = y + if y <= ABOVE { 4.0 } else { 12.0 };
    let gear = pen.ink.symbol("gearshape", GEAR, ink::LABEL_2);
    pen.put(&gear, half(x), half(y + 7.0 - gear.height / 2.0));
    pen.cover("configure", rect(x - 2.0, y - 2.0, 16.0, 18.0)).clicked()
}

/// What lies under a row.
pub fn back(chosen: bool, armed: bool) -> Back {
    Back {
        radius: 10.0,
        tone: chosen.then_some(ink::SELECTION),
        hover: (armed && !chosen).then_some(ink::ROW_HOVER),
    }
}

