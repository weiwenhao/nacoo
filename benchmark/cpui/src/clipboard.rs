//! The clipboard history: a list of what was copied, and beside it the selected copy in full.

use std::borrow::Cow;
use std::mem;
use std::time::{Duration, Instant};

use cpui::{DragEnd, DragOut, Rect};

use crate::clips::{self, Clip, Form, History, Kind};
use crate::color::Color;
use crate::dialog::{self, More, Question};
use crate::hud::Mood;
use crate::ink::{self, Tone, half};
use crate::launcher::{back, section, section_height};
use crate::list::{BOTTOM, TOP};
use crate::menu::{self, Item, Menu};
use crate::mac::{self, Dated, Facts, Font};
use crate::palette::SIZE;
use crate::parts::{self, LEFT, LIST, RIGHT, ROW, SECTION, Slot, TRAILING, WIDE};
use crate::paths;
use crate::pen::{Pen, rect};
use crate::reader::{Reader, Style};
use crate::screen::{Act, Ask, Browse, Core, Screen, Then};
use crate::store::Store;
use crate::usage::now;
use crate::words::{self, chinese, grouped, t, tf};

const HIGH: f32 = 38.0;
const INSET: f32 = 8.0;
/// Above the first header, and below the last row.
const ABOVE: f32 = 4.0;
const BELOW: f32 = 8.0;
const ROW_WIDTH: f32 = LIST - 2.0 * INSET;
const MIDDLE: f32 = LEFT + WIDE / 2.0;
/// Up to where the facts go.
const END: f32 = SIZE.1 - BOTTOM;

const EMPTY: Font = Font::new(26.0, 400).with(mac::LAYERS);

const FILTERS: [(&str, &str); 7] = [
    ("All Types", "list.bullet"),
    ("Text Only", "textformat"),
    ("Images Only", "photo"),
    ("Files Only", "doc"),
    ("Colors Only", "eyedropper"),
    ("Links Only", "link"),
    ("Emails Only", "at"),
];

const NONE: [&str; 7] = [
    "Clipboard history is empty",
    "No text in clipboard history",
    "No images in clipboard history",
    "No files in clipboard history",
    "No colors in clipboard history",
    "No links in clipboard history",
    "No email addresses in clipboard history",
];

fn passes(clip: &Clip, filter: usize) -> bool {
    match filter {
        1 => clip.form() == Some(Form::Plain),
        2 => clip.kind == Kind::Image,
        3 => clip.kind == Kind::File,
        4 => clip.color().is_some(),
        5 => clip.form() == Some(Form::Link),
        6 => clip.form() == Some(Form::Email),
        _ => true,
    }
}

/// Whether a copy has the query, in small letters, in it.
fn answers(clip: &Clip, query: &str) -> bool {
    if query.is_empty() {
        return true;
    }
    if clip.kind == Kind::Image {
        return false;
    }
    if !query.is_ascii() {
        return clip.text.to_lowercase().contains(query);
    }
    let (text, query) = (clip.text.as_bytes(), query.as_bytes());
    text.windows(query.len()).any(|part| part.eq_ignore_ascii_case(query))
}

// --- days -------------------------------------------------------------------------------------

/// A day here, counted from 1970.
#[derive(Clone, Copy, Default, PartialEq, Eq)]
struct Day {
    day: i64,
    /// From Sunday on.
    weekday: i64,
    /// Counted through the years.
    month: i64,
}

impl Day {
    fn of(at: f64) -> Day {
        let at = at as libc::time_t;
        // SAFETY: a `tm` of zeros is one, and both places are there.
        let here = unsafe {
            let mut here: libc::tm = mem::zeroed();
            libc::localtime_r(&raw const at, &raw mut here);
            here
        };
        Day {
            day: (at + here.tm_gmtoff).div_euclid(86_400),
            weekday: here.tm_wday.into(),
            month: i64::from(here.tm_year) * 12 + i64::from(here.tm_mon),
        }
    }

    /// The section of what was copied then, seen from `now`.
    fn title(self, now: Day) -> &'static str {
        let first = if chinese() { 1 } else { 0 };
        let week = now.day - (now.weekday - first).rem_euclid(7);
        match self.day {
            day if day == now.day => "Today",
            day if day == now.day - 1 => "Yesterday",
            day if (week..now.day).contains(&day) => "This Week",
            _ if self.month == now.month => "This Month",
            _ => "Earlier",
        }
    }
}

// --- the screen -------------------------------------------------------------------------------

enum Row {
    Head(&'static str),
    Line {
        id: u32,
        pick: usize,
        /// The how manyth of the pinned ones.
        slot: Option<usize>,
    },
}

/// What the rows were worked out from.
#[derive(Default, PartialEq)]
struct Seen {
    query: String,
    filter: usize,
    version: u32,
    today: Day,
}

#[derive(Default)]
pub struct Clipboard {
    rows: Vec<(f32, Row)>,
    /// The copies that can be selected, and where they are in `rows`.
    picks: Vec<(u32, usize)>,
    pinned: usize,
    height: f32,
    seen: Seen,
    /// The newest copy; the selection goes along when it is another one.
    newest: Option<u32>,
    /// To be selected wherever it is after the next change.
    follow: Option<u32>,
    preview: Preview,
}

impl Clipboard {
    fn build(&mut self, history: &History) {
        /// So many are listed at most, and so many for a query of some length.
        const MOST: usize = 1000;
        const MOST_FOUND: usize = 200;
        let query = self.seen.query.trim().to_lowercase();
        let filter = self.seen.filter;
        let most = if query.chars().count() >= 3 { MOST_FOUND } else { MOST };
        let shown = |clip: &&Clip| answers(clip, &query) && passes(clip, filter);
        let clips = history.clips();
        let mut pinned: Vec<&Clip> = clips.iter().filter(|clip| clip.pin > 0).filter(shown).collect();
        pinned.sort_by_key(|clip| clip.pin);
        let others = clips.iter().rev().filter(|clip| clip.pin == 0).filter(shown).take(most);

        self.rows.clear();
        self.picks.clear();
        self.pinned = pinned.len();
        self.height = ABOVE;
        let today = self.seen.today;
        let titled = others.map(|clip| (Day::of(clip.at).title(today), clip));
        let mut under = "";
        for (title, clip) in pinned.into_iter().map(|clip| ("Pinned", clip)).chain(titled) {
            if title != under {
                under = title;
                let first = self.rows.is_empty();
                self.rows.push((self.height, Row::Head(t(title))));
                self.height += section_height(first);
            }
            let pick = self.picks.len();
            let slot = (clip.pin > 0).then_some(pick);
            self.picks.push((clip.id, self.rows.len()));
            self.rows.push((self.height, Row::Line { id: clip.id, pick, slot }));
            self.height += HIGH;
        }
        self.height += BELOW;
    }

    fn selected<'a>(&self, core: &'a Core, browse: &Browse) -> Option<&'a Clip> {
        core.clips.get(self.picks.get(browse.selection)?.0)
    }

    /// Selects the copy with this number once the rows are up to date.
    pub fn follow(&mut self, id: u32) {
        self.follow = Some(id);
    }

    /// Pastes or copies it; what was used is the newest then.
    fn hand_over(&mut self, core: &mut Core, id: u32, usual: Usual) -> Option<Then> {
        let clip = core.clips.get(id)?;
        if clips::put(clip, usual == Usual::Plain) {
            if usual != Usual::Copy {
                mac::paste(80);
            }
            core.clips.promote(id);
        } else {
            let text = missing(clip.kind);
            core.say(text, Mood::Bad);
        }
        Some(Then::Leave { back: usual != Usual::Copy })
    }
}

fn missing(kind: Kind) -> &'static str {
    t(match kind {
        Kind::Image => "That image is no longer available.",
        _ => "That file has moved or been deleted.",
    })
}

/// The first line of what was copied.
fn first_line(clip: &Clip) -> Cow<'_, str> {
    /// More never fits.
    const MOST: usize = 200;
    match clip.kind {
        Kind::Image => t("Image").into(),
        Kind::File => paths::name(&clip.text).into(),
        Kind::Text => {
            let end = clip.text.char_indices().nth(MOST).map_or(clip.text.len(), |(at, _)| at);
            let text = clip.text[..end].trim();
            match text.split_once('\n') {
                Some((line, _)) => format!("{line}…").into(),
                None => text.into(),
            }
        }
    }
}

/// The title over its menu: a text on one line, each gap one space.
fn title(clip: &Clip) -> String {
    const MOST: usize = 40;
    if clip.kind != Kind::Text {
        return first_line(clip).into_owned();
    }
    let mut out = String::new();
    let mut left = MOST;
    for word in clip.text.split_whitespace() {
        if !out.is_empty() && left > 0 {
            out.push(' ');
            left -= 1;
        }
        let before = out.len();
        out.extend(word.chars().take(left));
        left -= out[before..].chars().count();
        if left == 0 {
            break;
        }
    }
    out
}

fn can_look(clip: &Clip) -> bool {
    clip.kind == Kind::Image || clip.kind == Kind::File && paths::previews(&clip.text)
}

// --- what ↵ does ------------------------------------------------------------------------------

/// What is done with a copy.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Usual {
    Paste,
    Copy,
    /// Only the text, or a file's path.
    Plain,
}

const CHORDS: [(Act, &str, Usual); 3] =
    [(Act::Run, "↵", Usual::Paste), (Act::Second, "⌘↵", Usual::Copy), (Act::Third, "⌃⌘↵", Usual::Plain)];

/// What a chord does: the action of the settings has ↵, and Paste then the chord of that one.
fn usual_of(store: &Store, clip: &Clip, act: Act) -> Option<Usual> {
    let text = clip.kind != Kind::Image;
    let first = match store.get("clipboard.action") {
        "copy" => Usual::Copy,
        "plain" if text => Usual::Plain,
        _ => Usual::Paste,
    };
    let own = CHORDS.iter().find(|chord| chord.0 == act)?.2;
    let usual = match act {
        Act::Run => first,
        _ if own == first => Usual::Paste,
        _ => own,
    };
    (usual != Usual::Plain || text).then_some(usual)
}

impl Usual {
    fn title(self, core: &Core) -> Cow<'static, str> {
        match (self, &core.target) {
            (Usual::Paste, _) => core.paste_name(),
            (Usual::Copy, _) => t("Copy to Clipboard").into(),
            (Usual::Plain, Some((name, _))) => tf("Paste as Plain Text to %@", &[name]).into(),
            (Usual::Plain, None) => t("Paste as Plain Text").into(),
        }
    }
}

// --- one after the other ----------------------------------------------------------------------

/// Pastes a copy each time it is asked, from the newest on, as the history was the first time.
#[derive(Default)]
pub struct Walk {
    /// Those still to come, the next one last.
    left: Vec<u32>,
    last_id: u32,
    at: Option<Instant>,
}

impl Walk {
    pub fn next(&mut self, core: &mut Core) {
        /// A press so soon after another is the same one.
        const SETTLES: Duration = Duration::from_millis(250);
        /// After so long it begins again.
        const LASTS: Duration = Duration::from_secs(60);
        let past = self.at.map(|at| at.elapsed());
        if past.is_some_and(|past| past < SETTLES) || mac::target().is_none() {
            return;
        }
        core.clips.load(&core.store);
        if past.is_none_or(|past| past >= LASTS) || self.last_id != core.clips.last_id() {
            self.left = core.clips.clips().iter().map(|clip| clip.id).collect();
            self.last_id = core.clips.last_id();
        }
        while let Some(id) = self.left.pop() {
            if core.clips.get(id).is_some_and(|clip| clips::put(clip, false)) {
                self.at = Some(Instant::now());
                if !mac::paste(50) {
                    core.say(t("Couldn’t paste. The item is on the clipboard."), Mood::Bad);
                }
                return;
            }
        }
        core.say(t("Nothing left to paste"), Mood::Plain);
    }
}

// --- dialogs ----------------------------------------------------------------------------------

pub fn question(core: &Core, ask: &Ask) -> Option<Question> {
    match *ask {
        Ask::EditClip(id) => Some(Question {
            symbol: "",
            title: t("Edit Entry").into(),
            message: t("⌘↵ saves.").into(),
            yes: t("Save"),
            no: t("Cancel"),
            style: dialog::Style::Plain,
            more: More::Text(core.clips.get(id)?.text.to_string()),
        }),
        Ask::ClearClips => Some(Question {
            symbol: "doc.on.doc",
            title: t("Delete All Entries").into(),
            message: t("Are you sure you want to delete all clipboard history entries? Pinned entries are kept.").into(),
            yes: t("Delete All"),
            no: t("Cancel"),
            style: dialog::Style::Grave,
            more: More::Nothing,
        }),
        // The others are not about copies.
        _ => None,
    }
}

impl Clipboard {
    /// Takes the answer yes to a question.
    pub fn answered(&mut self, core: &mut Core, browse: &mut Browse, ask: Ask, more: More) {
        mac::quick_look(None);
        match (ask, more) {
            (Ask::ClearClips, _) => {
                core.clips.load(&core.store);
                core.clips.clear();
            }
            (Ask::EditClip(id), More::Text(text)) if !text.is_empty() => {
                if text.chars().count() > clips::LONGEST {
                    let most = grouped(clips::LONGEST);
                    let told = tf("Too long to save. Keep it under %@ characters.", &[&most]);
                    core.say(told, Mood::Bad);
                    return;
                }
                mac::clip_text(&text);
                core.clips.edit(id, &text);
                // It is shown even when what it is now would be filtered out.
                if let Some(clip) = core.clips.get(id) {
                    if !passes(clip, browse.filter) {
                        browse.filter = 0;
                    }
                    if !answers(clip, &browse.query.text().trim().to_lowercase()) {
                        browse.query.set("");
                    }
                }
                self.follow(id);
            }
            _ => {}
        }
    }
}

impl Screen for Clipboard {
    fn update(&mut self, core: &mut Core, browse: &mut Browse) {
        core.clips.load(&core.store);
        let today = Day::of(now());
        let same = self.seen.query == browse.query.text()
            && self.seen.filter == browse.filter
            && self.seen.version == core.clips.version
            && self.seen.today == today;
        if same {
            return;
        }
        self.seen = Seen {
            query: browse.query.text().to_owned(),
            filter: browse.filter,
            version: core.clips.version,
            today,
        };
        self.build(&core.clips);
        let newest = core.clips.clips().last().map(|clip| clip.id);
        let another = newest.filter(|_| {
            self.newest.is_some() && self.newest != newest && browse.query.blank()
        });
        self.newest = newest;
        let follow = self.follow.take().or(another);
        let at = follow.and_then(|id| self.picks.iter().position(|&(each, _)| each == id));
        if let Some(at) = at.filter(|_| !browse.fresh) {
            browse.selection = at;
            self.reveal(browse);
        }
        browse.selection = browse.selection.min(self.picks.len().saturating_sub(1));
    }

    fn count(&self) -> usize {
        self.picks.len()
    }

    /// The first that is not pinned, unless something is looked for.
    fn landing(&self, browse: &Browse) -> usize {
        if browse.query.blank() && self.pinned < self.picks.len() { self.pinned } else { 0 }
    }

    fn filters(&self) -> (&'static [(&'static str, &'static str)], f32) {
        (&FILTERS, 200.0)
    }

    fn verb(&self, core: &Core, browse: &Browse) -> Cow<'static, str> {
        let clip = self.selected(core, browse);
        let usual = clip.and_then(|clip| usual_of(&core.store, clip, Act::Run));
        usual.map_or("".into(), |usual| usual.title(core))
    }

    fn menu(&self, core: &Core, browse: &Browse) -> Menu {
        let mut items = Vec::new();
        let Some(clip) = self.selected(core, browse) else {
            return Menu::new(menu::Kind::Actions, "", items, menu::WIDTH);
        };
        for (act, keys, _) in CHORDS {
            let Some(usual) = usual_of(&core.store, clip, act) else {
                continue;
            };
            let item = |symbol| Item::act(act, usual.title(core), symbol).keys(keys);
            items.push(match usual {
                Usual::Paste => item("doc.on.clipboard").icon(core.target_path()),
                Usual::Copy => item("doc.on.doc"),
                Usual::Plain => item("doc.plaintext").icon(core.target_path()),
            });
        }
        let keep = Item::act(Act::Keep, t("Paste and Keep Window Open"), "macwindow");
        items.push(keep.keys("⌥↵").icon(core.target_path()));
        let text = clip.kind == Kind::Text;
        if text {
            items.push(Item::act(Act::Edit, t("Edit Entry"), "pencil").keys("⌘E").section());
        }
        let pin = match clip.pin {
            0 => Item::act(Act::Pin, t("Pin Entry"), "pin"),
            _ => Item::act(Act::Pin, t("Unpin Entry"), "pin.slash"),
        };
        items.push(if text { pin.keys("⌘.") } else { pin.keys("⌘.").section() });
        if !text {
            items.push(Item::act(Act::Show, t("Show in Finder"), "folder").keys("⌘F"));
        }
        if can_look(clip) {
            items.push(Item::act(Act::Look, t("Quick Look"), "eye").keys("⌘Y"));
        }
        if clip.kind == Kind::File {
            items.push(Item::act(Act::Open, t("Open"), "arrow.up.forward.app"));
            items.push(Item::act(Act::CopyPath, t("Copy Path"), "doc.on.clipboard"));
        }
        items.extend([
            Item::act(Act::Delete, t("Delete Entry"), "trash").keys("⌃X").section().danger(),
            Item::act(Act::DeleteAll, t("Delete All Entries"), "trash").keys("⌃⇧X").danger(),
        ]);
        Menu::new(menu::Kind::Actions, title(clip), items, menu::WIDTH)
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
        } else if let Some(&(_, at)) = self.picks.get(browse.selection) {
            let top = self.rows[at].0;
            browse.list.reveal(top, top + HIGH);
        }
    }

    fn perform(&mut self, core: &mut Core, browse: &mut Browse, act: Act) -> Option<Then> {
        match act {
            Act::DeleteAll => return Some(Then::Ask(Ask::ClearClips)),
            Act::Slot(slot) => {
                let (id, _) = *self.picks[..self.pinned].get(slot)?;
                let usual = usual_of(&core.store, core.clips.get(id)?, Act::Run)?;
                return self.hand_over(core, id, usual);
            }
            // The key is this screen's even when nothing is selected.
            Act::Delete if self.picks.is_empty() => return Some(Then::Stay),
            _ => {}
        }
        let clip = self.selected(core, browse)?;
        let (id, kind) = (clip.id, clip.kind);
        // A file that is not there any more is told of in place of what was asked.
        let there = |core: &mut Core| {
            let there = core.clips.get(id).is_some_and(|clip| mac::facts(&clip.text).what.is_some());
            if !there {
                core.say(missing(kind), Mood::Bad);
            }
            there
        };
        match act {
            Act::Run | Act::Second | Act::Third => {
                let usual = usual_of(&core.store, clip, act)?;
                return self.hand_over(core, id, usual);
            }
            Act::Keep => {
                if clips::put(clip, false) {
                    mac::paste(50);
                } else {
                    core.say(missing(kind), Mood::Bad);
                }
            }
            Act::Pin => {
                core.clips.turn_pin(id);
                self.follow(id);
            }
            Act::Delete => {
                mac::quick_look(None);
                core.clips.delete(id);
            }
            Act::Edit if kind == Kind::Text => return Some(Then::Ask(Ask::EditClip(id))),
            Act::Show | Act::Open if kind != Kind::Text => {
                if !there(core) {
                    return Some(Then::Stay);
                }
                let path = &core.clips.get(id)?.text;
                if act == Act::Show {
                    mac::reveal(path);
                } else {
                    mac::open(path);
                }
                return Some(Then::Leave { back: false });
            }
            Act::Look if can_look(clip) => {
                if mac::quick_looking() {
                    mac::quick_look(None);
                } else if there(core) {
                    mac::quick_look(Some(&core.clips.get(id)?.text));
                }
            }
            Act::CopyPath if kind == Kind::File => {
                let path = clip.text.clone();
                mac::clip_text(&path);
                core.clips.add(&core.store, Kind::Text, "", &path);
                core.say(t("Copied path"), Mood::Good);
                return Some(Then::Leave { back: false });
            }
            _ => return None,
        }
        self.update(core, browse);
        Some(Then::Stay)
    }

    fn draw(&mut self, pen: &mut Pen<'_, '_>, core: &Core, browse: &mut Browse) -> Option<Act> {
        if self.picks.is_empty() {
            let none = t(NONE[browse.filter]);
            parts::nothing(pen, (0.0, SIZE.0), "magnifyingglass", none, "");
            return None;
        }
        let asked = self.draw_list(pen, core, browse);
        pen.fill(rect(LIST, TOP, 1.0, END - TOP), 0.0, ink::SEPARATOR);
        if let Some(clip) = self.selected(core, browse) {
            self.preview.look(clip, core.clips.version);
            self.preview.draw(pen, clip, browse.list.live);
        }
        asked
    }
}

impl Clipboard {
    fn draw_list(&self, pen: &mut Pen<'_, '_>, core: &Core, browse: &mut Browse) -> Option<Act> {
        let mut asked = None;
        let Browse {
            list,
            hover,
            selection,
            numbers,
            ..
        } = browse;
        list.show(pen, rect(0.0, 0.0, LIST, SIZE.1), self.height, |pen, shown| {
            let first = self.rows.partition_point(|(y, _)| y + HIGH <= shown.start);
            for (y, row) in self.rows[first..].iter().take_while(|(y, _)| *y < shown.end) {
                let (id, pick, slot) = match *row {
                    Row::Head(title) => {
                        section(pen, *y, title);
                        continue;
                    }
                    Row::Line { id, pick, slot } => (id, pick, slot),
                };
                let Some(clip) = core.clips.get(id) else {
                    continue;
                };
                let r = rect(INSET, *y, ROW_WIDTH, HIGH);
                let area = pen.part(("clip", id), r, back(pick == *selection, hover.armed), |pen| {
                    hover.rest(pen, Rect { y: r.y - shown.start, ..r });
                    let number = slot.filter(|&slot| *numbers > 0.0 && slot < 10);
                    draw_row(pen, clip, number.map(|slot| (slot, *numbers)));
                });
                if pen.struck(&area) || area.secondary_clicked() {
                    *selection = pick;
                    pen.ui.request_repaint();
                }
                if area.secondary_clicked() {
                    asked = Some(Act::Menu);
                } else if area.double_clicked() {
                    asked = Some(Act::Run);
                }
                if pen.ui.drag_out(&area, || dragged(clip)) == Some(DragEnd::Dropped) {
                    asked = Some(Act::Leave);
                }
            }
        });
        asked
    }
}

fn dragged(clip: &Clip) -> DragOut {
    match clip.kind {
        Kind::Text => DragOut::text(&*clip.text),
        _ if mac::facts(&clip.text).what.is_some() => DragOut::files([&*clip.text]),
        _ => DragOut::default(),
    }
}

/// A row from its top left.
fn draw_row(pen: &mut Pen<'_, '_>, clip: &Clip, number: Option<Slot>) {
    const TEXT: f32 = 44.0;
    const THUMB: f32 = 32.0;
    const GAP: f32 = 12.0;
    draw_icon(pen, clip, THUMB);
    // Two gaps are kept free before the place of the number, there or not.
    let mut room = ROW_WIDTH - INSET - TEXT - 2.0 * GAP;
    if number.is_some() {
        room -= parts::trailing(pen, ROW_WIDTH - INSET, "", number);
    }
    let line = first_line(clip);
    let text = pen.ink.text(&line, ROW, room, ink::LABEL);
    let low = text.cut || line.ends_with('…');
    pen.put(&text, TEXT, 11.0 + if low { words::sinks() } else { 0.0 });
}

fn draw_icon(pen: &mut Pen<'_, '_>, clip: &Clip, side: f32) {
    const RADIUS: f32 = 6.0;
    if let Some(color) = clip.color() {
        swatch(pen, rect(INSET + 2.0, 8.0, 22.0, 22.0), RADIUS, color);
        return;
    }
    let symbol = match clip.kind {
        Kind::Text => "doc.text",
        Kind::Image => "photo",
        Kind::File => paths::sort(&clip.text).symbol(),
    };
    if clip.kind != Kind::Text {
        let thumb = pen.ink.thumb(&clip.text, (side, side), clip.kind == Kind::Image);
        if thumb.bitmap.is_some() {
            pen.framed(&thumb, rect(INSET + 2.5, 8.5, 21.0, 21.0), RADIUS);
            return;
        }
    }
    parts::plate(pen, INSET, 6.0, symbol);
}

/// A field of a color, over squares where one sees through it.
fn swatch(pen: &mut Pen<'_, '_>, r: Rect, radius: f32, color: Color) {
    const SQUARE: f32 = 5.0;
    pen.fill(r, radius, ink::SURFACE);
    let color = color.argb();
    if color >> 24 < 0xff {
        let frame = pen.ui.stack().absolute().left(r.x).top(r.y).w(r.w).h(r.h);
        frame.rounded(radius).overflow_hidden().children(|ui| {
            ui.canvas(r.w, r.h).pointer_events_none().paint(|p| {
                let (light, dark) = (ink::color(0x38ff_ffff), ink::color(0x3800_0000));
                p.rect(rect(0.0, 0.0, r.w, r.h), light);
                for row in 0..(r.h / SQUARE).ceil() as i32 {
                    for column in (row % 2..(r.w / SQUARE).ceil() as i32).step_by(2) {
                        let (x, y) = (column as f32 * SQUARE, row as f32 * SQUARE);
                        p.rect(rect(x, y, SQUARE, SQUARE), dark);
                    }
                }
            });
        });
    }
    pen.fill(r, radius, Tone::one(color));
    pen.outline(r, radius, ink::STROKE);
}

// --- the selected copy in full ----------------------------------------------------------------

struct Preview {
    /// The copy, and the version of the history, it knows.
    of: Option<(u32, u32)>,
    /// The app it was copied in: name and path.
    source: Option<(String, String)>,
    letters: usize,
    words: usize,
    /// Of a picture, in pixels.
    size: Option<(u32, u32)>,
    facts: Facts,
    reader: Reader,
}

impl Default for Preview {
    fn default() -> Preview {
        Preview {
            of: None,
            source: None,
            letters: 0,
            words: 0,
            size: None,
            facts: Facts::default(),
            reader: Reader::new(Style {
                font: MONO,
                tone: ink::LABEL,
                width: WIDE,
                leading: 14.0,
                inset: (LEFT - LIST - 1.0, 0.0),
            }),
        }
    }
}

const MONO: Font = Font::new(11.0, 400).with(mac::MONO);

impl Preview {
    /// Finds out what is to be told of a copy when it is another one.
    fn look(&mut self, clip: &Clip, version: u32) {
        if self.of == Some((clip.id, version)) {
            return;
        }
        *self = Preview {
            of: Some((clip.id, version)),
            source: mac::app_named(&clip.from),
            ..Preview::default()
        };
        if clip.kind == Kind::Text {
            self.letters = clip.text.chars().count();
            self.words = clip.text.split_whitespace().count();
            return;
        }
        self.facts = mac::facts(&clip.text);
        if clip.kind == Kind::Image {
            self.size = png_size(&clip.text);
        }
    }

    fn draw(&mut self, pen: &mut Pen<'_, '_>, clip: &Clip, live: bool) {
        let end = self.draw_facts(pen, clip);
        if let Some(color) = clip.color() {
            const SWATCH: (f32, f32) = (220.0, 130.0);
            let r = rect(MIDDLE - SWATCH.0 / 2.0, TOP + 20.0, SWATCH.0, SWATCH.1);
            swatch(pen, r, 10.0, color);
            let text = pen.ink.text(&clip.text, MONO.with(mac::MONO | mac::MIDDLE), WIDE, ink::LABEL);
            pen.put(&text, half(MIDDLE - text.width / 2.0), r.bottom() + 10.0);
        } else if clip.kind == Kind::Text {
            let place = rect(LIST + 1.0, TOP, SIZE.0 - LIST - 1.0, end - TOP);
            self.reader.show(pen, &clip.text, place, live);
        } else if clip.kind == Kind::File && self.facts.what.is_none() {
            let icon = pen.ink.symbol("doc.badge.exclamationmark", EMPTY, ink::TERTIARY);
            pen.put(&icon, half(MIDDLE - icon.width / 2.0), TOP);
            let y = TOP + icon.height + 6.0;
            pen.center(MIDDLE, y, t("File is no longer available"), TRAILING, ink::TERTIARY);
        } else {
            let symbol = match clip.kind {
                Kind::Image => "photo",
                _ if self.facts.what == Some('d') => "folder",
                _ => paths::sort(&clip.text).symbol(),
            };
            let room = rect(LEFT, TOP, WIDE, end - TOP);
            picture(pen, &clip.text, symbol, room, clip.kind == Kind::Image);
        }
    }

    /// Lines of what is known of the copy, from the bottom up; gives where they begin.
    fn draw_facts(&self, pen: &mut Pen<'_, '_>, clip: &Clip) -> f32 {
        let mut rows: Vec<(&str, Cow<'_, str>)> = Vec::with_capacity(4);
        let kind = |title| (t("Type"), Cow::Borrowed(title));
        let bytes = || (t("Size"), mac::bytes(self.facts.bytes).into());
        match clip.kind {
            Kind::Text if clip.color().is_some() => rows.push(kind(t("Color"))),
            Kind::Text => rows.extend([
                kind(t("Text")),
                (t("Characters"), grouped(self.letters).into()),
                (t("Words"), grouped(self.words).into()),
            ]),
            Kind::Image => {
                rows.push(kind(t("Image")));
                if let Some((w, h)) = self.size {
                    rows.push((t("Dimensions"), format!("{w}×{h}").into()));
                }
            }
            Kind::File => {
                let title = match &*self.facts.kind {
                    "" => paths::sort(&clip.text).title(),
                    kind => kind,
                };
                rows.push(kind(title));
                rows.push((t("Path"), paths::short(&clip.text).into()));
            }
        }
        if clip.kind != Kind::Text && self.facts.what.is_some() {
            rows.push(bytes());
        }
        rows.push((t("Copied"), mac::date(clip.at, Dated::Seconds).into()));

        let mut y = END;
        for (i, (label, value)) in rows.iter().enumerate().rev() {
            y -= PLAIN_FACT;
            fact(pen, y, PLAIN_FACT, label, value, None);
            if i > 0 || self.source.is_some() {
                y -= 1.0;
                pen.fill(rect(LEFT, y, WIDE, 1.0), 0.0, ink::DIVIDER);
            }
        }
        if let Some((name, path)) = &self.source {
            y -= SOURCE_FACT;
            fact(pen, y, SOURCE_FACT, t("Source"), name, Some(path));
        }
        pen.text(LEFT, y - 20.0, t("Information"), SECTION, ink::LABEL_2);
        y - 32.0
    }
}

const PLAIN_FACT: f32 = 27.0;
/// One with an icon.
const SOURCE_FACT: f32 = 32.0;

/// A name at the left and its value at the right, maybe with the icon of a file.
pub fn fact(pen: &mut Pen<'_, '_>, y: f32, high: f32, label: &str, value: &str, icon: Option<&str>) {
    const ICON: f32 = 20.0;
    const GAP: f32 = 6.0;
    let text = y + (high - 15.0) / 2.0;
    let wide = pen.text(LEFT, text, label, TRAILING, ink::LABEL_2);
    let icon = icon.map(|path| pen.ink.icon(path, ICON));
    let taken = wide + 22.0 + if icon.is_some() { ICON + GAP } else { 0.0 };
    let value = pen.ink.text(value, TRAILING.with(mac::MIDDLE), WIDE - taken, ink::LABEL);
    pen.put(&value, RIGHT - value.width, text);
    if let Some(icon) = icon {
        pen.put(&icon, RIGHT - value.width - GAP - ICON, y + (high - ICON) / 2.0);
    }
}

/// The picture of a file, as large as it fits at the top of `room`, or a symbol until it is made.
pub fn picture(pen: &mut Pen<'_, '_>, path: &str, symbol: &str, room: Rect, own: bool) {
    const SIDE: f32 = 450.0;
    const RADIUS: f32 = 10.0;
    let middle = room.x + room.w / 2.0;
    let pic = pen.ink.thumb(path, (SIDE, SIDE), own);
    if pic.bitmap.is_none() {
        let icon = pen.ink.symbol(symbol, EMPTY, ink::TERTIARY);
        pen.put(&icon, half(middle - icon.width / 2.0), room.y);
        return;
    }
    let by = (room.w / pic.w).min(room.h / pic.h);
    let (w, h) = (pic.w * by, pic.h * by);
    let r = rect(middle - w / 2.0, room.y, w, h);
    pen.framed(&pic, r, RADIUS);
    pen.outline(r, RADIUS, ink::STROKE);
}

/// The size is at the start of a PNG.
fn png_size(path: &str) -> Option<(u32, u32)> {
    use std::io::Read;
    let mut head = [0; 24];
    std::fs::File::open(path).ok()?.read_exact(&mut head).ok()?;
    let number = |at: usize| u32::from_be_bytes(head[at..at + 4].try_into().expect("four bytes"));
    head.starts_with(b"\x89PNG").then(|| (number(16), number(20)))
}
