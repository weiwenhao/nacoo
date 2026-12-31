//! File search: a list of what was found, and beside it the selected file itself.

use std::borrow::Cow;
use std::fs::File;
use std::io::Read;
use std::os::macos::fs::MetadataExt;
use std::path::Path;
use std::rc::Rc;

use cpui::{DragEnd, DragOut, Rect};

use crate::dialog::{self, More, Question};
use crate::disk::Hit;
use crate::finder::{Finder, SEEN_EVERY, State};
use crate::hud::Mood;
use crate::ink::{self, half};
use crate::launcher::{back, section};
use crate::list::{BOTTOM, List, TOP};
use crate::menu::{self, Item, Menu};
use crate::mac::{self, Dated, Font, Leave};
use crate::own_text;
use crate::palette::SIZE;
use crate::parts::{self, LEFT, LIST, RIGHT, ROW, SECTION, Slot, TRAILING, WIDE};
use crate::paths;
use crate::pen::{Pen, rect};
use crate::reader::{Reader, Style};
use crate::screen::{Act, Browse, Core, Screen, Then};
use crate::words::{grouped, t, tf};

const HIGH: f32 = 38.0;
const INSET: f32 = 8.0;
const ROW_WIDTH: f32 = LIST - 2.0 * INSET;
/// Where the first row is, below the header, and what is below the last.
const FIRST: f32 = 26.0;
const BELOW: f32 = 8.0;
const ICON: f32 = 26.0;
const TEXT: f32 = INSET + ICON + 10.0;

const FILTERS: [(&str, &str); 7] = [
    ("All Types", "list.bullet"),
    ("Folders", "folder"),
    ("Documents", "doc.text"),
    ("Images", "photo"),
    ("Audio", "waveform"),
    ("Videos", "film"),
    ("Archives", "archivebox"),
];

const NONE: [&str; 7] = [
    "No files found",
    "No folders found",
    "No documents found",
    "No images found",
    "No audio found",
    "No videos found",
    "No archives found",
];

// --- a file, here and in the launcher ---------------------------------------------------------

pub fn verb(hit: &Hit) -> &'static str {
    t(if hit.folder { "Open Folder" } else { "Open File" })
}

fn symbol(folder: bool) -> &'static str {
    if folder { "folder" } else { "doc" }
}

fn can_look(hit: &Hit) -> bool {
    !hit.folder && paths::previews(&hit.path)
}

/// Whether the file is a favorite, and can go up or down among them.
pub fn menu(core: &Core, hit: &Hit, up: bool, down: bool) -> Menu {
    let mut items = vec![
        Item::act(Act::Run, verb(hit), symbol(hit.folder)).keys("↵"),
        Item::act(Act::Second, t("Show in Finder"), "folder").keys("⌘↵"),
    ];
    if can_look(hit) {
        items.push(Item::act(Act::Look, t("Quick Look"), "eye").keys("⌘Y"));
    }
    items.push(Item::act(Act::Share, t("Share…"), "square.and.arrow.up"));
    items.extend(menu::favorite(core.store.has("favorites", &hit.key()), up, down));
    let paste = match &core.target {
        Some((name, _)) => tf("Paste File to %@", &[name]).into(),
        None => Cow::from(t("Paste File")),
    };
    const CLIP: &str = "doc.on.clipboard";
    items.extend([
        Item::act(Act::Copy, t("Copy File"), CLIP).keys("⇧⌘C").section(),
        Item::act(Act::PasteFile, paste, CLIP).keys("⇧⌘V").icon(core.target_path()),
        Item::act(Act::CopyName, t("Copy Name"), CLIP).keys("⌥⌘C"),
        Item::act(Act::CopyPath, t("Copy Path"), CLIP).keys("⌃⌘C"),
        Item::act(Act::Delete, t("Move to Trash"), "trash").keys("⌃X").section().danger(),
    ]);
    Menu::new(menu::Kind::Actions, paths::name(&hit.path), items, menu::WIDTH)
}

/// `None` when files know nothing of `act`.
pub fn perform(core: &mut Core, hit: &Hit, act: Act) -> Option<Then> {
    let path = &*hit.path;
    let name = paths::name(path);
    match act {
        Act::Run => {
            mac::open(path);
            return Some(Then::Leave { back: false });
        }
        Act::Second => {
            mac::reveal(path);
            return Some(Then::Leave { back: false });
        }
        Act::Look if can_look(hit) => {
            mac::quick_look((!mac::quick_looking()).then_some(path));
        }
        Act::Share => {
            // At the middle of the panel's right edge, so that the row stays beside it.
            mac::share(path, (SIZE.0, SIZE.1 / 2.0));
        }
        Act::Favorite => {
            let key = hit.key();
            let on = !core.store.has("favorites", &key);
            core.store.list_set("favorites", &key, on);
        }
        Act::Copy => {
            mac::clip_file(path);
            core.say(t("Copied file"), Mood::Good);
        }
        Act::PasteFile => {
            if mac::clip_file(path) {
                mac::paste(80);
            }
            return Some(Then::Leave { back: true });
        }
        Act::CopyName => {
            mac::clip_text(name);
            core.say(t("Copied name"), Mood::Good);
        }
        Act::CopyPath => {
            mac::clip_text(path);
            core.say(t("Copied path"), Mood::Good);
        }
        Act::Delete => {
            mac::quick_look(None);
            match mac::trash(path) {
                Ok(()) => {
                    core.say(t("Moved to Trash"), Mood::Good);
                    core.files.trashed(hit.clone());
                }
                Err(why) => {
                    core.warn(failed("trash", tf("Couldn’t Move %@ to Trash", &[name]), why));
                }
            }
        }
        _ => return None,
    }
    Some(Then::Stay)
}

fn failed(symbol: &'static str, title: String, why: String) -> Question {
    Question {
        symbol,
        title: title.into(),
        message: why.into(),
        yes: t("OK"),
        no: "",
        style: dialog::Style::Failed,
        more: More::Nothing,
    }
}

/// What tells that a file did not open.
pub fn unopened(path: &str, why: String) -> Question {
    let folder = Path::new(path).is_dir();
    failed(symbol(folder), tf("Couldn’t Open %@", &[paths::name(path)]), why)
}

pub fn dragged(hit: &Hit) -> DragOut {
    DragOut::files([&*hit.path])
}

/// A row of the launcher from its top left, with where the file is and, up to `end`, what it is
/// or its number among the favorites.
pub fn draw_near(pen: &mut Pen<'_, '_>, hit: &Hit, end: f32, number: Option<Slot>) {
    let icon = pen.ink.file_icon(&hit.path, ICON);
    pen.put(&icon, INSET, 6.0);
    let what = t(if hit.folder { "Folder" } else { "File" });
    let end = end - parts::trailing(pen, end, what, number) - 20.0;
    let name = paths::name(&hit.path);
    let wide = put_cut(pen, TEXT, 11.0, end - TEXT, name, ROW, ink::LABEL);
    let x = TEXT + wide + 10.0;
    if end - x > 20.0 {
        let place = paths::short(paths::folder(&hit.path));
        put_cut(pen, x, 11.5, end - x, &place, TRAILING, ink::LABEL_2);
    }
}

/// Text cut in its middle; gives how wide it is.
fn put_cut(
    pen: &mut Pen<'_, '_>,
    x: f32,
    y: f32,
    max: f32,
    s: &str,
    font: Font,
    tone: ink::Tone,
) -> f32 {
    let pic = pen.ink.text(s, font.with(mac::MIDDLE), max, tone);
    pen.put(&pic, x, y);
    pic.width
}

// --- the screen -------------------------------------------------------------------------------

#[derive(Default)]
pub struct Files {
    hits: Rc<[Hit]>,
    preview: Preview,
}

impl Screen for Files {
    fn opened(&mut self) {
        // What it knows of a file may be old.
        self.preview = Preview::default();
    }

    fn update(&mut self, core: &mut Core, browse: &mut Browse) {
        self.hits = core.files.ask(browse.query.text(), browse.filter);
        browse.selection = browse.selection.min(self.hits.len().saturating_sub(1));
        core.files.count_seen();
    }

    fn count(&self) -> usize {
        self.hits.len()
    }

    /// ↵ also leads to where the user can let us read the disk.
    fn acts(&self, core: &Core, _: &Browse) -> bool {
        self.count() > 0 || core.files.state() == State::Locked
    }

    fn filters(&self) -> (&'static [(&'static str, &'static str)], f32) {
        (&FILTERS, 200.0)
    }

    fn verb(&self, _: &Core, browse: &Browse) -> Cow<'static, str> {
        self.hits.get(browse.selection).map_or(t("Open Privacy Settings"), verb).into()
    }

    fn menu(&self, core: &Core, browse: &Browse) -> Menu {
        menu(core, &self.hits[browse.selection], false, false)
    }

    fn step(&self, browse: &mut Browse, down: bool) {
        let last = self.hits.len().saturating_sub(1);
        let at = browse.selection;
        browse.selection = if down { (at + 1).min(last) } else { at.saturating_sub(1) };
        self.reveal(browse);
    }

    fn reveal(&self, browse: &mut Browse) {
        if browse.selection == 0 {
            browse.list.to_top();
        } else {
            let top = FIRST + HIGH * browse.selection as f32;
            browse.list.reveal(top, top + HIGH);
        }
    }

    fn perform(&mut self, core: &mut Core, browse: &mut Browse, act: Act) -> Option<Then> {
        let Some(hit) = self.hits.get(browse.selection).cloned() else {
            let asks = act == Act::Run && self.acts(core, browse);
            return asks.then(|| {
                mac::allowed(Leave::Files, true);
                Then::Leave { back: false }
            });
        };
        let then = perform(core, &hit, act);
        self.update(core, browse);
        then
    }

    fn draw(&mut self, pen: &mut Pen<'_, '_>, core: &Core, browse: &mut Browse) -> Option<Act> {
        if self.hits.is_empty() {
            draw_nothing(pen, &core.files, browse);
            return None;
        }
        let asked = self.draw_list(pen, browse);
        pen.fill(rect(LIST, TOP, 1.0, SIZE.1 - BOTTOM - TOP), 0.0, ink::SEPARATOR);
        let hit = &self.hits[browse.selection];
        self.preview.look(hit);
        self.preview.draw(pen, hit, browse.list.live);
        asked
    }
}

fn draw_nothing(pen: &mut Pen<'_, '_>, files: &Finder, browse: &Browse) {
    let (symbol, line, more) = match files.state() {
        State::Locked => (
            "lock.shield",
            "Full Disk Access required",
            "Press ↵ to open Privacy & Security, then select Nacoo under Full Disk Access.",
        ),
        State::Building => {
            pen.ui.request_repaint_after(SEEN_EVERY);
            let more = "%@ items so far. Results appear when it finishes.";
            let more = tf(more, &[&grouped(files.seen)]);
            parts::nothing(pen, (0.0, SIZE.0), "externaldrive", t("Indexing your disk…"), &more);
            return;
        }
        State::Failed => (
            "exclamationmark.triangle",
            "Couldn’t build the file index",
            "Try Rebuild Index in Settings ▸ File Search.",
        ),
        State::Ready if browse.query.blank() => {
            ("magnifyingglass", "Type to search files and folders", "")
        }
        State::Ready => ("magnifyingglass", NONE[browse.filter], ""),
    };
    parts::nothing(pen, (0.0, SIZE.0), symbol, t(line), t(more));
}

impl Files {
    fn draw_list(&self, pen: &mut Pen<'_, '_>, browse: &mut Browse) -> Option<Act> {
        let mut asked = None;
        let title = t(if browse.query.blank() { "Recent" } else { "Results" });
        let Browse {
            list,
            hover,
            selection,
            ..
        } = browse;
        let content = FIRST + HIGH * self.hits.len() as f32 + BELOW;
        list.show(pen, rect(0.0, 0.0, LIST, SIZE.1), content, |pen, shown| {
            if shown.start < FIRST {
                section(pen, FIRST - 22.0, title);
            }
            let first = ((shown.start - FIRST) / HIGH).max(0.0) as usize;
            for (i, hit) in self.hits.iter().enumerate().skip(first) {
                let r = rect(INSET, FIRST + HIGH * i as f32, ROW_WIDTH, HIGH);
                if r.y >= shown.end {
                    break;
                }
                let area = pen.part(("file", i), r, back(i == *selection, hover.armed), |pen| {
                    hover.rest(pen, Rect { y: r.y - shown.start, ..r });
                    draw_row(pen, hit);
                });
                if pen.struck(&area) || area.secondary_clicked() {
                    *selection = i;
                    pen.ui.request_repaint();
                }
                if area.secondary_clicked() {
                    asked = Some(Act::Menu);
                } else if area.double_clicked() {
                    asked = Some(Act::Run);
                }
                if pen.ui.drag_out(&area, || dragged(hit)) == Some(DragEnd::Dropped) {
                    asked = Some(Act::Leave);
                }
            }
        });
        asked
    }
}

/// A row from its top left. A folder is named with the one it is in: half of those that are found
/// are some `src`.
fn draw_row(pen: &mut Pen<'_, '_>, hit: &Hit) {
    const ROOM: f32 = ROW_WIDTH - TEXT - 28.0;
    let icon = pen.ink.file_icon(&hit.path, ICON);
    pen.put(&icon, INSET, 6.0);
    let name = paths::name(&hit.path);
    let above = paths::name(paths::folder(&hit.path));
    if !hit.folder || above.is_empty() {
        put_cut(pen, TEXT, 11.0, ROOM, name, ROW, ink::LABEL);
        return;
    }
    // One line in two tones: it is set twice, and each shows on its side.
    let font = ROW.with(mac::MIDDLE);
    let above = format!("{above}/");
    let whole = format!("{above}{name}");
    let pale = pen.ink.text(&whole, font, ROOM, ink::LABEL_2);
    let dark = pen.ink.text(&whole, font, ROOM, ink::LABEL);
    let side = match &pale.said {
        Some(said) if pale.cut => first_width(&said.lines, &above, name),
        _ if pale.cut => first_width(&own_text::said(&whole, font, ROOM).lines, &above, name),
        _ => mac::text_width(&above, ROW),
    };
    // What a letter has beyond its place still shows at the ends.
    const OVER: f32 = 4.0;
    let first = rect(TEXT - OVER, 0.0, OVER + side, HIGH);
    pen.within(first, 0.0, |pen| pen.put(&pale, OVER, 11.0));
    let rest = rect(TEXT + side, 0.0, pale.width - side + OVER, HIGH);
    pen.within(rest, 0.0, |pen| pen.put(&dark, -side, 11.0));
}

/// How wide the part of `above` is in `shown`, which is it and `name` cut in the middle. The ellipsis
/// goes with what is before it.
fn first_width(shown: &str, above: &str, name: &str) -> f32 {
    let same = shown.chars().zip(above.chars()).take_while(|(a, b)| a == b);
    let mut end: usize = same.map(|(c, _)| c.len_utf8()).sum();
    if end < above.len() {
        // What follows may begin before the name does.
        let dots = own_text::dots_after(&shown[..end]);
        end = (end + dots.len()).max(shown.len().saturating_sub(name.len()));
    }
    mac::text_width(&shown[..end], ROW)
}

// --- the selected file ------------------------------------------------------------------------

/// Where the file itself is shown: 16 to 9 with the 12 points above it. What is known of it follows.
const STAGE: Rect = rect(LEFT, TOP + 12.0, WIDE, 232.5);
const RADIUS: f32 = 10.0;

struct Preview {
    of: Option<Hit>,
    /// Names and values.
    facts: Vec<(&'static str, String)>,
    /// The start of the file, if it is a text.
    text: Option<String>,
    reader: Reader,
    list: List,
}

impl Default for Preview {
    fn default() -> Preview {
        Preview {
            of: None,
            facts: Vec::new(),
            text: None,
            reader: Reader::new(Style {
                font: Font::new(11.0, 400).with(mac::FIXED),
                tone: ink::PRIMARY,
                width: WIDE - 16.0,
                leading: 13.0,
                inset: (8.0, 2.5),
            }),
            // The bottom bar lies over the last of the facts.
            list: List::under((0.0, BOTTOM)),
        }
    }
}

impl Preview {
    fn look(&mut self, hit: &Hit) {
        if self.of.as_ref() == Some(hit) {
            return;
        }
        let path = &*hit.path;
        let known = mac::facts(path);
        let kind = match mac::kind(path) {
            kind if kind.is_empty() => t(if hit.folder { "Folder" } else { "File" }).to_owned(),
            kind => kind,
        };
        let mut facts = vec![
            (t("Name"), paths::name(path).to_owned()),
            (t("Where"), paths::short(paths::folder(path))),
            (t("Type"), kind),
        ];
        if known.what == Some('f') {
            facts.push((t("Size"), mac::bytes(known.bytes)));
        }
        if known.what.is_some() {
            facts.push((t("Created"), mac::date(known.made, Dated::Minutes)));
            facts.push((t("Modified"), mac::date(known.changed, Dated::Minutes)));
        }
        let reads = known.what == Some('f') && paths::may_be_text(path);
        *self = Preview {
            of: Some(hit.clone()),
            facts,
            text: if reads { head(path) } else { None },
            ..Preview::default()
        };
    }

    fn draw(&mut self, pen: &mut Pen<'_, '_>, hit: &Hit, live: bool) {
        if hit.folder {
            const SYMBOL: Font = Font::new(26.0, 400).with(mac::LAYERS);
            pen.symbol(rect(STAGE.x, STAGE.y, STAGE.w, STAGE.h - 1.0), "folder", SYMBOL, ink::LABEL_3);
        } else {
            if let Some(text) = &self.text {
                pen.fill(STAGE, RADIUS, ink::PAPER);
                self.reader.show(pen, text, STAGE, live);
            } else {
                draw_picture(pen, &hit.path);
            }
            pen.outline(STAGE, RADIUS, ink::STROKE);
        }
        self.draw_facts(pen, live);
    }

    fn draw_facts(&mut self, pen: &mut Pen<'_, '_>, live: bool) {
        const HEAD: f32 = 28.0;
        const FACT: f32 = 21.0;
        const FONT: Font = Font::new(10.0, 400);
        let y = STAGE.bottom();
        let place = rect(LIST + 1.0, y, SIZE.0 - LIST - 1.0, SIZE.1 - y);
        let content = HEAD + (FACT + 1.0) * self.facts.len() as f32 - 1.0 + BELOW;
        self.list.live = live;
        self.list.show(pen, place, content, |pen, _| {
            let (left, right) = (LEFT - place.x, RIGHT - place.x);
            pen.text(left, 8.0, t("Information"), SECTION, ink::LABEL_2);
            for (i, (label, value)) in self.facts.iter().enumerate() {
                let y = HEAD + (FACT + 1.0) * i as f32;
                if i > 0 {
                    pen.fill(rect(left, y - 1.0, WIDE, 1.0), 0.0, ink::DIVIDER);
                }
                let wide = pen.text(left, y + 4.0, label, FONT, ink::LABEL_2);
                let room = WIDE - 22.0 - wide;
                let value = pen.ink.text(value, FONT.with(mac::MIDDLE), room, ink::LABEL);
                pen.put(&value, right - value.width, y + 4.0);
            }
        });
    }
}

/// The start of a file, if it is a text; a character that is cut at the end is left out.
fn head(path: &str) -> Option<String> {
    const MOST: u64 = 256 * 1024;
    /// It is only in the cloud, and to read it would wait for it.
    const AWAY: u32 = 0x4000_0000;
    let file = File::open(path).ok()?;
    if file.metadata().ok()?.st_flags() & AWAY != 0 {
        return None;
    }
    let mut bytes = Vec::new();
    file.take(MOST).read_to_end(&mut bytes).ok()?;
    if bytes.contains(&0) {
        return None;
    }
    if let Err(error) = str::from_utf8(&bytes) {
        if error.error_len().is_some() || (bytes.len() as u64) < MOST {
            return None;
        }
        bytes.truncate(error.valid_up_to());
    }
    String::from_utf8(bytes).ok()
}

/// The picture the system has of the file, or else its icon.
fn draw_picture(pen: &mut Pen<'_, '_>, path: &str) {
    let mut pic = pen.ink.thumb(path, (STAGE.w, STAGE.h), false);
    let mut up = 0.0;
    if pic.bitmap.is_none() && !pen.ink.awaits(path) {
        pic = pen.ink.icon(path, STAGE.h - 28.0);
        up = 5.0;
    }
    let y = ((STAGE.h - pic.h - 2.0 * up).floor()) / 2.0;
    pen.within(STAGE, RADIUS, |pen| pen.put(&pic, half((STAGE.w - pic.w) / 2.0), y));
}
