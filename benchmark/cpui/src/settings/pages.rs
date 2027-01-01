//! The pages of the settings and what stands on them.

use std::borrow::Cow;
use std::path::Path;
use std::rc::Rc;
use std::time::{Duration, Instant};

use cpui::{Color, FillRule, Rect, Response};

use super::Page;
use super::entries::Listed;
use super::form::{BOLD, DEAD, Form, IN, Row, SMALL};
use super::recorder::{FIELD, Recorder};
use crate::calc;
use crate::card;
use crate::clips;
use crate::disk::Index;
use crate::field::Field;
use crate::finder;
use crate::inbox::Inbox;
use crate::ink::{self, Ink, Tint, Tone, half};
use crate::items::{self, Icon, Items, Kind};
use crate::mac::{self, Caret, Dated, Event, Files, Font, Leave, Mapped};
use crate::parts::ROW;
use crate::paths;
use crate::pen::{Pen, rect};
use crate::store::Store;
use crate::usage::{Usage, now};
use crate::words::{grouped, t, tf};

/// A field that can have the keyboard.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Place {
    Search,
    /// Over a long list, which it narrows.
    Filter,
    /// For the files to leave out.
    Pattern,
    /// For the alias of the entry with this key.
    Alias(Box<str>),
}

/// What is asked before it is done.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Ask {
    /// Whether the ranking is to be learned anew.
    Ranking,
    /// Whether the clipboard history is to be cleared.
    History,
}

/// What a menu or a window of the system is open for.
enum Wanted {
    Value(&'static Choice),
    /// A command for the folded launcher's button with this number, one for each line that is not a
    /// rule.
    Button(usize, Vec<Option<&'static str>>),
    /// More folders for this list.
    More(List),
    /// An app from which nothing is recorded.
    App,
}

/// What a setting can be, and what that is called.
pub struct Choice {
    key: &'static str,
    values: &'static [&'static str],
    usual: &'static str,
    name: fn(usize) -> Cow<'static, str>,
}

/// A list of the settings, and what is in it when it was never set.
#[derive(Clone, Copy)]
struct List {
    key: &'static str,
    usual: &'static [&'static str],
}

const SCOPES: List = List {
    key: "scopes",
    usual: &items::SCOPES,
};
const BUTTONS: List = List {
    key: "compact.keys",
    usual: &items::BUTTONS,
};
const EXCEPT: List = List {
    key: "clipboard.except",
    usual: &clips::EXCEPT,
};
const FILES: List = List {
    key: "files.scopes",
    usual: &finder::SCOPES,
};
const IGNORES: List = List {
    key: "files.ignores",
    usual: &finder::IGNORES,
};

/// What the pages show and change.
pub struct Desk {
    pub store: Store,
    pub usage: Usage,
    pub recorder: Recorder,
    pub listed: Listed,
    /// The field that has the keyboard, where its caret is, and whether the press in hand is on it.
    pub typing: Option<Place>,
    pub caret: Rect,
    pub struck: bool,
    pub search: Field,
    pub filter: Field,
    /// What is typed for an alias, until the field is left.
    pub draft: Field,
    pattern: Field,
    /// To be asked in a dialog.
    pub ask: Option<Ask>,
    wanted: Option<Wanted>,
    inbox: Rc<Inbox>,
    /// What the system says; asked when a page comes and, for what it allows, while it is there.
    login: bool,
    allowed: [bool; 2],
    /// How many files and folders the index has, and when it was made.
    index: Option<(usize, f64)>,
    /// The launcher makes it anew and has seen so many, or it could not.
    walking: bool,
    seen: usize,
    failed: bool,
    counted: Option<Instant>,
}

const LANGUAGE: Choice = Choice {
    key: "language",
    values: &["system", "en", "zh-Hans"],
    usual: "system",
    name: |i| [t("System"), "English", "简体中文"][i].into(),
};
const POP: Choice = Choice {
    key: "pop",
    values: &["0", "5", "15", "30", "60", "90"],
    usual: "0",
    name: |i| match i {
        0 => t("Immediately").into(),
        _ => tf("After %lld seconds", &[POP.values[i]]).into(),
    },
};
const ESCAPE: Choice = Choice {
    key: "escape",
    values: &["back", "close"],
    usual: "back",
    name: |i| [t("Navigate back or close window"), t("Close window and pop to root")][i].into(),
};
const LOOK: Choice = Choice {
    key: "look",
    values: &["0", "1", "2"],
    usual: "0",
    name: |i| [t("System"), t("Light"), t("Dark")][i].into(),
};
const FORMAT: Choice = Choice {
    key: "calculator.format",
    values: &["system", "english"],
    usual: "system",
    name: |i| {
        const SAMPLE: &str = "1,234,567.89";
        match i {
            0 => {
                let sample = calc::localized(SAMPLE, &card::region_format(&mac::region()));
                format!("{} ({sample})", t("System")).into()
            }
            _ => format!("{} ({SAMPLE})", t("English")).into(),
        }
    },
};
const SENSITIVITY: Choice = Choice {
    key: "sensitivity",
    values: &["0", "1", "2"],
    usual: "1",
    name: |i| [t("Low"), t("Medium"), t("High")][i].into(),
};
const DAYS: Choice = Choice {
    key: "clipboard.days",
    values: &["1", "7", "30", "90", "180", "365", "-1"],
    usual: "90",
    name: |i| {
        let names = ["1 Day", "1 Week", "1 Month", "3 Months", "6 Months", "1 Year", "Forever"];
        t(names[i]).into()
    },
};
const ACTION: Choice = Choice {
    key: "clipboard.action",
    values: &["paste", "copy", "plain"],
    usual: "paste",
    name: |i| t(["Paste", "Copy to Clipboard", "Paste as Plain Text"][i]).into(),
};

impl Choice {
    fn chosen(&self, store: &Store) -> usize {
        let value = match store.get(self.key) {
            "" => self.usual,
            value => value,
        };
        self.values.iter().position(|each| *each == value).unwrap_or(0)
    }
}

/// The text in the search field.
const TYPED: Tone = Tone::ink(0.85, 0.70); // drawn by the system: the search field of a sidebar

const PRIVACY: &str = "x-apple.systempreferences:com.apple.preference.security?";
const SOURCE: &str = "github.com/weiwenhao/nacoo";

impl Desk {
    pub fn new(store: Store, inbox: Rc<Inbox>) -> Desk {
        Desk {
            usage: Usage::open(store.path("usage")),
            recorder: Recorder::default(),
            listed: Listed::default(),
            typing: None,
            caret: rect(0.0, 0.0, 0.0, 0.0),
            struck: false,
            search: Field::of_system(TYPED),
            filter: Field::of_system(ink::LABEL),
            draft: Field::of_system(ink::LABEL),
            pattern: Field::of_system(ink::LABEL),
            ask: None,
            wanted: None,
            inbox,
            login: false,
            allowed: [false; 2],
            index: None,
            walking: false,
            seen: 0,
            failed: false,
            counted: None,
            store,
        }
    }

    // --- fields -------------------------------------------------------------------------------

    fn of(&mut self, place: &Place) -> &mut Field {
        match place {
            Place::Search => &mut self.search,
            Place::Filter => &mut self.filter,
            Place::Pattern => &mut self.pattern,
            Place::Alias(_) => &mut self.draft,
        }
    }

    /// The field that has the keyboard.
    pub fn typed(&mut self) -> Option<&mut Field> {
        let place = self.typing.clone()?;
        Some(self.of(&place))
    }

    /// Gives a field the keyboard.
    pub fn enter(&mut self, place: Place) {
        if self.typing.as_ref() == Some(&place) {
            return;
        }
        self.leave();
        self.recorder.stop();
        if let Place::Alias(key) = &place {
            self.draft.set(self.store.get(&format!("alias.{key}")));
        }
        self.typing = Some(place);
    }

    /// Takes the keyboard from the field that has it. An alias is kept then.
    pub fn leave(&mut self) {
        if let Some(Place::Alias(key)) = self.typing.take() {
            self.store.put(&format!("alias.{key}"), self.draft.text().trim());
        }
    }

    /// Shows a field with its text at `r`, which has the keyboard once it was pressed in `area`.
    /// Gives where its caret is if it has the keyboard.
    pub fn show_field(
        &mut self,
        pen: &mut Pen<'_, '_>,
        area: &Response,
        place: &Place,
        r: Rect,
        size: f32,
    ) -> Option<f32> {
        if pen.struck(area) {
            self.struck = true;
            self.enter(place.clone());
        }
        let on = self.typing.as_ref() == Some(place);
        let x = self.of(place).show_in(pen, area, r, "", on, size);
        on.then_some(x)
    }

    /// The bar at the caret of the field that has the keyboard, in the window.
    pub fn bar(&mut self, ink: &Ink) -> Option<Caret> {
        let caret = self.caret;
        self.typed()?.bar_at(ink, (caret.x, caret.y), caret.h)
    }

    /// The same for one on a page.
    pub fn field(
        &mut self,
        form: &mut Form<'_, '_, '_>,
        area: &Response,
        place: &Place,
        r: Rect,
        size: f32,
    ) {
        if let Some(x) = self.show_field(form.pen, area, place, r, size) {
            let (x, y) = form.in_window((x, r.y));
            self.caret = rect(x, y, 1.0, r.h);
        }
    }

    /// The row over a long list that narrows it.
    fn sieve(&mut self, form: &mut Form<'_, '_, '_>, prompt: &'static str) {
        let Some(row) = form.row(36.0) else {
            return;
        };
        let y = row.y + 9.75;
        let lens = rect(IN + 1.0, row.y + 10.0, 13.0, 16.0);
        form.pen.symbol(lens, "magnifyingglass", ROW, ink::LABEL_2);
        if self.filter.text().is_empty() {
            form.pen.text(IN + 21.5, y, t(prompt), ROW, ink::LABEL_2);
        }
        let whole = rect(IN, row.y, form.end - IN - 24.0, row.h);
        if let Some(area) = form.area(row, 1, whole) {
            let text = rect(IN + 21.5, y, form.end - IN - 48.0, 16.0);
            self.field(form, &area, &Place::Filter, text, ROW.size);
        }
        if !self.filter.text().is_empty() && form.cross(row, 2) {
            self.filter.set("");
            self.enter(Place::Filter);
        }
    }

    /// The field that shows the shortcut of the setting `key` and records another one.
    pub fn hotkey(&mut self, form: &mut Form<'_, '_, '_>, row: Row, key: &str, at: (f32, f32)) {
        self.recorder.field(form, row, &mut self.store, key, at);
        if self.recorder.records() {
            self.leave();
        }
    }

    /// ↵: a new pattern goes to the list; other fields only give the keyboard back.
    pub fn returned(&mut self) {
        if self.typing == Some(Place::Pattern) {
            self.add_pattern();
        } else {
            self.leave();
        }
    }

    // --- rows that go with a setting ----------------------------------------------------------

    /// A switch for the setting `key`.
    fn turn(
        &mut self,
        form: &mut Form<'_, '_, '_>,
        (key, usual): (&str, bool),
        label: &'static str,
        more: &'static str,
    ) {
        let on = self.store.on(key, usual);
        if form.toggle(label, more, on) {
            self.store.turn(key, !on);
        }
    }

    /// The same for a whole feature.
    fn feature(
        &mut self,
        form: &mut Form<'_, '_, '_>,
        (key, usual): (&str, bool),
        tile: (&'static str, Tint),
        label: &'static str,
        more: &'static str,
    ) {
        let on = self.store.on(key, usual);
        if form.feature(tile, label, more, on) {
            self.store.turn(key, !on);
        }
    }

    /// A menu for a setting.
    fn pick(
        &mut self,
        form: &mut Form<'_, '_, '_>,
        choice: &'static Choice,
        label: &'static str,
        more: &'static str,
    ) {
        let Some(row) = form.known(label, if more.is_empty() { 37.5 } else { 52.0 }) else {
            return;
        };
        form.name(row, label, more);
        let chosen = choice.chosen(&self.store);
        if let Some(at) = form.value(row, &(choice.name)(chosen)) {
            let names: Vec<_> = (0..choice.values.len()).map(choice.name).collect();
            self.menu(names.join("\n"), Some(chosen), at, Wanted::Value(choice));
        }
    }

    // --- menus and windows of the system ------------------------------------------------------

    fn menu(&mut self, items: String, chosen: Option<usize>, at: (f32, f32), wanted: Wanted) {
        self.wanted = Some(wanted);
        self.inbox.after(move || Event::Chosen(mac::popup(&items, chosen, at)));
    }

    fn choose(&mut self, what: Files, wanted: Wanted) {
        self.wanted = Some(wanted);
        self.inbox.after(move || Event::Files(mac::choose(what)));
    }

    /// A line of the menu was chosen, or none.
    pub fn chosen(&mut self, line: Option<usize>) {
        let (Some(wanted), Some(line)) = (self.wanted.take(), line) else {
            return;
        };
        match wanted {
            Wanted::Value(choice) => self.store.put(choice.key, choice.values[line]),
            Wanted::Button(at, lines) => {
                if let Some(id) = lines[line].map(str::to_owned) {
                    self.change(BUTTONS, |buttons| match buttons.get_mut(at) {
                        Some(button) => *button = id,
                        None => buttons.push(id),
                    });
                }
            }
            Wanted::More(_) | Wanted::App => {}
        }
    }

    /// Files were chosen; `paths` is empty when none were.
    pub fn files(&mut self, paths: &str, items: &Items) {
        match self.wanted.take() {
            Some(Wanted::More(list)) => self.add(list, paths),
            Some(Wanted::App) => {
                if let Some(app) = items.find(paths.trim_end()) {
                    self.add(EXCEPT, &items.all[app].key);
                }
            }
            _ => {}
        }
    }

    // --- lists in the settings ----------------------------------------------------------------

    fn change(&mut self, list: List, change: impl FnOnce(&mut Vec<String>)) {
        self.store.change_list(list.key, list.usual, change);
    }

    /// Adds what is not there yet: `paths` or names, one on a line.
    fn add(&mut self, list: List, paths: &str) {
        self.change(list, |items| {
            for path in paths.lines().map(paths::short) {
                if !path.is_empty() && !items.contains(&path) {
                    items.push(path);
                }
            }
        });
    }

    /// The rows of a list of folders, and the buttons below them.
    fn folders(&mut self, form: &mut Form<'_, '_, '_>, list: List) {
        let folders = self.store.list_or(list.key, list.usual);
        let mut out = None;
        for (i, path) in folders.iter().enumerate() {
            if form.row(45.0).is_some_and(|row| draw_folder(form, row, path)) {
                out = Some(i);
            }
        }
        let changed = folders != list.usual;
        if let Some(i) = out {
            self.change(list, |folders| drop(folders.remove(i)));
        }
        let Some(row) = form.row(44.0) else {
            return;
        };
        let (add, y) = (t("Add…"), row.y + 10.0);
        if form.button(row, 1, (IN, y), add, true) {
            self.choose(Files::Folders, Wanted::More(list));
        }
        let x = IN + form.button_width(add) + 10.0;
        if changed && form.button(row, 2, (x, y), t("Restore Defaults"), true) {
            self.store.put(list.key, "");
        }
    }

    // --- pages --------------------------------------------------------------------------------

    pub fn page(&mut self, form: &mut Form<'_, '_, '_>, items: &Items, page: Page) {
        match page {
            Page::General => self.general(form, items),
            Page::Permissions => self.permissions(form),
            Page::Applications => {
                self.show(form, page, Kind::App, "Enable Applications");
                form.section("Search Scopes");
                self.folders(form, SCOPES);
                self.entries(form, items, Kind::App, "Search applications…");
            }
            Page::SystemSettings => {
                self.show(form, page, Kind::Pane, "Enable System Settings");
                self.entries(form, items, Kind::Pane, "Search System Settings…");
            }
            Page::SystemActions => {
                self.show(form, page, Kind::Action, "Enable System Actions");
                self.entries(form, items, Kind::Action, "Search system actions…");
            }
            Page::Commands => {
                self.show(form, page, Kind::Command, "Enable Commands");
                self.entries(form, items, Kind::Command, "Search commands…");
            }
            Page::Fallbacks => self.fallbacks(form, items),
            Page::Clipboard => self.clipboard(form, items),
            Page::FileSearch => self.file_search(form, items),
            Page::Emoji => self.emoji(form, items),
            Page::About => about(form),
        }
    }

    /// Asks the system for what the page says of it.
    pub fn arrive(&mut self, page: Page) {
        match page {
            Page::General => {
                self.login = mac::login_item();
                self.usage.read();
            }
            Page::FileSearch => self.read_index(),
            _ => {}
        }
        if page.watches() {
            self.look();
        }
    }

    /// Whether the system allows something now that it did not, or the other way round.
    pub fn look(&mut self) -> bool {
        let now = [Leave::Paste, Leave::Files].map(|what| mac::allowed(what, false));
        std::mem::replace(&mut self.allowed, now) != now
    }

    // --- general ------------------------------------------------------------------------------

    fn general(&mut self, form: &mut Form<'_, '_, '_>, items: &Items) {
        form.section("Global Shortcuts");
        if let Some(row) = form.known("Show Launcher", 44.0) {
            form.name(row, "Show Launcher", "");
            self.hotkey(form, row, items::LAUNCHER_KEYS, (form.end - FIELD.0, row.y + 10.0));
        }

        form.section("General");
        self.pick(form, &LANGUAGE, "Language", "");
        if form.toggle("Launch at login", "", self.login) {
            self.login = mac::set_login_item(!self.login);
        }
        let more = t("Shortcuts still work when the menu bar icon is hidden.");
        self.turn(form, ("menubar", true), "Show in menu bar", more);
        self.pick(form, &POP, "Pop to Root Search", t("After the launcher closes."));
        self.pick(form, &ESCAPE, "Escape Key Behavior", t("When the search field is empty."));
        if let Some(row) = form.known("Welcome guide", 52.0) {
            form.name(row, "Welcome guide", t("The steps Nacoo showed on first launch."));
            if form.last_button(row, 6.0, t("Show Again"), true) {
                mac::tell("welcome");
            }
        }

        form.section("Appearance");
        self.pick(form, &LOOK, "Appearance", "");
        self.turn(form, ("motion", true), "Show animations", "");
        self.window_mode(form);
        self.turn(form, ("cursor.screen", true), "Follow the cursor across displays", "");
        let more = t("Move the launcher by dragging the search bar.");
        self.turn(form, ("draggable", false), "Drag to move the launcher", more);

        if self.store.on("compact", true) {
            self.buttons(form, items);
        }

        form.section("Calculator");
        let more = t("With a decimal comma, use ; to separate arguments.");
        self.pick(form, &FORMAT, "Number format", more);

        form.section("Search");
        let more = t("Shows your most-used items when the search field is empty.");
        self.turn(form, ("suggestions", true), "Show suggestions", more);
        let more = t("A lower value allows less exact matches.");
        self.pick(form, &SENSITIVITY, "Search sensitivity", more);
        if let Some(row) = form.known("Learned ranking", 52.0) {
            form.name(row, "Learned ranking", t("Learned privately from the results you pick."));
            if form.last_button(row, 6.0, t("Reset…"), !self.usage.is_empty()) {
                self.ask = Some(Ask::Ranking);
            }
        }
    }

    fn window_mode(&mut self, form: &mut Form<'_, '_, '_>) {
        const SIZE: (f32, f32) = (135.0, 80.0);
        const CHOSEN: Font = Font::new(10.0, 600);
        let Some(row) = form.known("Window mode", 117.0) else {
            return;
        };
        let more = (t("Choose how the launcher opens."), SMALL);
        form.named(row, IN, ("Window mode", ROW), more);
        let compact = self.store.on("compact", true);
        let modes = [
            (1, 278.0, ":compact", t("Compact"), compact),
            (2, 135.0, ":expanded", t("Expanded"), !compact),
        ];
        for (part, left, picture, name, chosen) in modes {
            let (x, y) = (form.end - left, row.y + 10.0);
            let Some(area) = form.area(row, part, rect(x, y, SIZE.0, 97.0)) else {
                continue;
            };
            let pic = form.pen.ink.picture(picture, SIZE, chosen);
            let share = if area.pressed() { 0.7 } else { 1.0 };
            form.pen.faded(share, |pen| {
                // It is a little narrower than the box, whose corners cut it.
                let (place, left) = (rect(x, y, SIZE.0, SIZE.1), (SIZE.0 - pic.w) / 2.0);
                pen.within(place, 8.0, |pen| pen.put(&pic, left, 0.0));
            });
            let (font, tone) =
                if chosen { (CHOSEN, ink::LABEL) } else { (SMALL, ink::LABEL_2) };
            form.pen.center(x + SIZE.0 / 2.0, y + 84.0, name, font, tone);
            if area.clicked() {
                self.store.turn("compact", part == 1);
            }
        }
    }

    /// The buttons of the folded launcher.
    fn buttons(&mut self, form: &mut Form<'_, '_, '_>, items: &Items) {
        const PLUS: Font = Font::new(13.0, 500);
        form.section("Compact Shortcuts");
        let buttons = self.store.list_or(BUTTONS.key, BUTTONS.usual);
        let mut done = None;
        for (at, id) in buttons.iter().enumerate() {
            if let Some(row) = form.row(44.0) {
                let works = items::works(&self.store, id);
                let last = at + 1 == buttons.len();
                done = draw_button(form, row, items, id, works, (at, last)).or(done);
            }
        }
        let count = buttons.len();
        if let Some(row) = form.row(44.0) {
            let live = count < BUTTONS.usual.len();
            let tone = if live { ink::LABEL } else { ink::LABEL_3 };
            let plus = rect(IN + 2.0, row.y + 14.0, 16.0, 16.0);
            form.pen.symbol(plus, "plus", PLUS, tone);
            let wide = form.pen.text(IN + 22.0, row.y + 13.75, t("Add Shortcut"), ROW, tone);
            let name = rect(IN, row.y + 10.0, wide + 22.0, 24.0);
            if live && form.opens(row, 1, name) {
                done = Some(Change::Menu(count, form.in_window((IN, row.y + 34.0))));
            }
        }
        match done {
            Some(Change::Menu(at, place)) => self.offer(items, at, place),
            Some(Change::Swap(a, b)) => self.change(BUTTONS, |buttons| buttons.swap(a, b)),
            Some(Change::Out(at)) => self.change(BUTTONS, |buttons| drop(buttons.remove(at))),
            None => {}
        }
    }

    /// Opens the menu with what the button `at` can be: what it is and what no other is. What is
    /// switched off comes last, after a rule.
    fn offer(&mut self, items: &Items, at: usize, place: (f32, f32)) {
        let buttons = self.store.list_or(BUTTONS.key, BUTTONS.usual);
        let own = buttons.get(at).copied();
        let free = |id: &&'static str| own == Some(*id) || !buttons.contains(id);
        let free = BUTTONS.usual.iter().copied().filter(free);
        let (works, off): (Vec<_>, Vec<_>) = free.partition(|id| items::works(&self.store, id));
        let rule = (!works.is_empty() && !off.is_empty()).then_some(None);
        let lines: Vec<Option<&'static str>> =
            works.into_iter().map(Some).chain(rule).chain(off.into_iter().map(Some)).collect();
        let name = |id: &'static str| items.find(id).map_or("", |at| &*items.all[at].name);
        let names: Vec<&str> = lines.iter().map(|line| line.map_or("-", name)).collect();
        let names = names.join("\n");
        let chosen = lines.iter().position(|line| line.is_some() && *line == own);
        self.menu(names, chosen, place, Wanted::Button(at, lines));
    }

    // --- permissions --------------------------------------------------------------------------

    fn permissions(&mut self, form: &mut Form<'_, '_, '_>) {
        form.section("Accessibility");
        let more = t("Allows pasting and window management.");
        let ask = (t("Not granted"), t("Grant Access…"));
        let tile = Some(("accessibility.fill", Tint::Blue));
        self.access(form, Leave::Paste, tile, "Accessibility", more, ask);
        form.section("Full Disk Access");
        let more = t("Allows File Search and finding protected app leftovers.");
        let ask = (t("Not granted"), t("Open Privacy Settings…"));
        let tile = Some(("internaldrive.fill", Tint::Gray));
        self.access(form, Leave::Files, tile, "Full Disk Access", more, ask);
    }

    /// Whether the system lets us do something, and the way to where it is asked.
    fn access(
        &self,
        form: &mut Form<'_, '_, '_>,
        what: Leave,
        tile: Option<(&'static str, Tint)>,
        key: &'static str,
        more: &str,
        (missing, way): (&str, &str),
    ) {
        let Some(row) = form.known(key, 54.0) else {
            return;
        };
        let mut x = IN;
        if let Some((symbol, tint)) = tile {
            form.tile(row, 12.0, symbol, tint);
            x += 40.0;
        }
        form.named(row, x, (key, ROW), (more, ROW));
        let (tone, sign, state, way) = if self.allowed[what as usize] {
            (ink::GREEN, "checkmark.circle.fill", t("Granted"), t("Open…"))
        } else {
            (ink::ORANGE, "exclamationmark.triangle.fill", missing, way)
        };
        let right = form.end - form.button_width(way) - 10.0;
        let left = right - form.pen.right(right, row.y + 10.5, state, ROW, tone);
        let pic = form.pen.ink.symbol(sign, ROW, tone);
        form.pen.put(&pic, left - 4.0 - pic.width, half(row.y + 18.5 - pic.height / 2.0));
        if form.last_button(row, 6.5, way, true) {
            mac::open(&format!("{PRIVACY}{}", match what {
                Leave::Paste => "Privacy_Accessibility",
                Leave::Files => "Privacy_AllFiles",
            }));
        }
    }

    // --- what the launcher finds --------------------------------------------------------------

    /// The switch for all of one kind.
    fn show(&mut self, form: &mut Form<'_, '_, '_>, page: Page, kind: Kind, label: &'static str) {
        let more = t("Disables the feature and its associated shortcuts.");
        form.card();
        self.feature(form, (kind.switch(), true), page.tile(), label, more);
    }

    fn entries(
        &mut self,
        form: &mut Form<'_, '_, '_>,
        items: &Items,
        kind: Kind,
        prompt: &'static str,
    ) {
        form.section(kind.names().1);
        self.sieve(form, prompt);
        self.of_kind(form, items, kind);
    }

    fn fallbacks(&mut self, form: &mut Form<'_, '_, '_>, items: &Items) {
        const ARROW: Font = Font::new(11.0, 500);
        form.section("Fallbacks");
        let files = items.find("command:search-files").map(|at| &items.all[at]);
        if let Some(files) = files.filter(|files| items::works(&self.store, &files.id)) {
            if let Some(row) = form.row(51.0) {
                let pic = form.pen.ink.entry(files, 25.0);
                form.pen.put(&pic, IN, row.y + 13.0);
                form.pen.text(IN + 35.0, row.y + 10.0, &files.name, ROW, ink::LABEL);
                let kind = files.kind.label();
                form.pen.text(IN + 35.0, row.y + 28.0, kind, SMALL, ink::LABEL_2);
                // It is the only one: there is nothing to move it past.
                for (left, symbol) in [(113.0, "chevron.up"), (64.5, "chevron.down")] {
                    let r = rect(form.end - left, row.y + 17.5, 38.5, 16.5);
                    form.pen.fill(r, 6.0, DEAD);
                    form.pen.symbol(r, symbol, ARROW, ink::LABEL.fade(0.3));
                }
                let on = self.store.on("fallback.files", true);
                if form.check(row, 1, on) {
                    self.store.turn("fallback.files", !on);
                }
            }
        } else {
            form.note(t("Nothing to offer — their features are off."));
        }
        let more = "Shown below every search as “Use … with”. Includes quicklinks with an {argument}.";
        form.footer(t(more));
    }

    // --- the clipboard ------------------------------------------------------------------------

    fn clipboard(&mut self, form: &mut Form<'_, '_, '_>, items: &Items) {
        form.card();
        let more = t("Keep copied items ready to reuse.");
        let feature = ("clipboard", true);
        self.feature(form, feature, Page::Clipboard.tile(), "Enable Clipboard History", more);
        let on = self.store.on(feature.0, feature.1);
        form.when(on, |form| {
            self.of_feature(form, items, feature.0);
            form.section("History");
            self.pick(form, &DAYS, "Keep history for", "");
            let more = t("↵ does this, and Paste takes its shortcut.");
            self.pick(form, &ACTION, "Default action", more);
            form.section("Excluded Applications");
            self.excluded(form, items);
        });
        form.card();
        if let Some(row) = form.known("Clear history", 52.0) {
            form.name(row, "Clear history", t("Removes every entry except pinned ones."));
            if form.last_button(row, 6.0, t("Clear…"), true) {
                self.ask = Some(Ask::History);
            }
        }
    }

    fn excluded(&mut self, form: &mut Form<'_, '_, '_>, items: &Items) {
        const UNKNOWN: &str = ":com.apple.application-bundle";
        let mut out = None;
        let apps = self.store.list_or(EXCEPT.key, EXCEPT.usual);
        for (i, bundle) in apps.into_iter().enumerate() {
            let Some(row) = form.row(45.0) else {
                continue;
            };
            let app = items.get(bundle);
            let icon = app.map_or(UNKNOWN, |app| &app.id);
            let pic = form.pen.ink.icon(icon, 25.0);
            form.pen.put(&pic, IN, row.y + 10.0);
            let name = app.map_or(bundle, |app| &app.name);
            form.title(row, IN + 35.0, name, form.end - IN - 80.0);
            if form.cross(row, 1) {
                out = Some(i);
            }
        }
        if let Some(i) = out {
            self.change(EXCEPT, |apps| drop(apps.remove(i)));
        }
        if let Some(row) = form.row(44.0) {
            let add = t("Add Application…");
            if form.button(row, 1, (IN, row.y + 10.0), add, true) {
                self.choose(Files::App, Wanted::App);
            }
        }
        form.footer(t("Copies from these apps aren't recorded."));
    }

    // --- files --------------------------------------------------------------------------------

    /// What the index on the disk says of itself; the launcher knows what came and went since.
    fn read_index(&mut self) {
        let file = Mapped::open(&self.store.path("index"));
        let index = file.as_ref().and_then(|file| Index::of([&**file].into_iter()));
        self.index = index.map(|index| (index.count(), index.made));
    }

    /// The launcher is through with the disk.
    pub fn walked(&mut self, well: bool) {
        self.walking = false;
        self.seen = 0;
        self.failed = !well;
        self.read_index();
    }

    pub fn counted(&mut self, count: usize) {
        if let Some(index) = self.index.as_mut().filter(|_| !self.walking) {
            index.0 = count;
        }
    }

    pub fn seen(&mut self, count: usize) {
        self.walking = true;
        self.failed = false;
        self.seen = count;
    }

    fn searches_files(&self) -> bool {
        self.store.on("files", false) && self.allowed[Leave::Files as usize]
    }

    fn has_scopes(&self) -> bool {
        !self.store.list_or(FILES.key, FILES.usual).is_empty()
    }

    /// The index is made now.
    fn reading(&self) -> bool {
        let made = self.walking || self.index.is_none();
        self.searches_files() && !self.failed && made && self.has_scopes()
    }

    /// Asks the launcher how many there are; it answers with one of the two above. Gives when to
    /// draw again if the index is made now.
    pub fn count(&mut self) -> Option<Duration> {
        const EVERY: Duration = Duration::from_secs(1);
        let reading = self.reading();
        let every = if reading { TURNS } else { EVERY };
        let due = self.counted.is_none_or(|at| at.elapsed() + Duration::from_millis(10) >= every);
        if due && self.searches_files() {
            self.counted = Some(Instant::now());
            mac::tell("count");
        }
        reading.then_some(TURNS)
    }

    fn index_state(&self) -> Cow<'static, str> {
        let reads = self.allowed[Leave::Files as usize];
        match self.index {
            _ if !self.store.on("files", false) => t("Not indexed").into(),
            _ if !reads => t("Waiting for Full Disk Access").into(),
            _ if !self.has_scopes() => built(0, now()),
            _ if self.failed => t("The last build failed").into(),
            Some((count, made)) if !self.walking => built(count, made),
            _ => tf("Indexing… %@ items", &[&grouped(self.seen)]).into(),
        }
    }

    fn file_search(&mut self, form: &mut Form<'_, '_, '_>, items: &Items) {
        form.card();
        let more = t("Indexes your disk for instant results. Needs Full Disk Access.");
        let feature = ("files", false);
        self.feature(form, feature, Page::FileSearch.tile(), "Enable File Search", more);
        let on = self.store.on(feature.0, feature.1);
        form.when(on, |form| {
            let label = "Include file results in the launcher";
            self.turn(form, ("files.launcher", false), label, "");
        });
        form.section("Full Disk Access");
        let reads = self.allowed[Leave::Files as usize];
        let more = if reads {
            t("Nacoo can index every folder.")
        } else {
            t("File Search can’t index without it.")
        };
        let ask = (t("Required"), t("Open Privacy Settings…"));
        self.access(form, Leave::Files, None, "Full Disk Access", more, ask);
        if !reads {
            form.footer(t("File Search builds a private index on this Mac. In System Settings, open Privacy & Security › Full Disk Access and select Nacoo. If Nacoo isn’t listed, click + and choose it from Applications."));
        }
        form.when(on, |form| {
            form.section("Index");
            if let Some(row) = form.row(54.0) {
                let (reading, state) = (self.reading(), self.index_state());
                form.titled(IN, row.y + 10.0, "Indexed Items", ROW);
                let mut x = IN;
                if reading {
                    spinner(form.pen, x, row.y + 30.5);
                    x += 14.0;
                }
                let font = ROW.with(mac::DIGITS);
                form.pen.cut(x, row.y + 28.0, form.end - x - 60.0, &state, font, ink::LABEL_2);
                if form.last_button(row, 6.0, t("Rebuild Index"), reads && !reading) {
                    self.seen(0);
                    mac::tell("rebuild");
                }
            }
            form.footer(t("Built once, then kept current as files change. Indexing uses extra memory only while it runs."));
            self.of_feature(form, items, feature.0);
            form.section("Search Scopes");
            self.folders(form, FILES);
            let more = t("Files and folders whose names start with a dot, like ~/.config.");
            self.turn(form, ("files.hidden", false), "Include hidden files", more);
            form.footer(t("Only these folders and their contents are indexed. Subfolders already included do not need to be added separately."));
            form.section("Ignore Patterns");
            self.patterns(form);
            form.footer(t("Matching folders are skipped while indexing. A name like node_modules or *.tmp matches anywhere; a path like ~/Movies skips that folder."));
        });
    }

    fn patterns(&mut self, form: &mut Form<'_, '_, '_>) {
        let mut out = None;
        let patterns = self.store.list_or(IGNORES.key, IGNORES.usual);
        for (i, pattern) in patterns.iter().enumerate() {
            if let Some(row) = form.row(36.0) {
                form.title(row, IN, pattern, form.end - IN - 60.0);
                if form.cross(row, 1) {
                    out = Some(i);
                }
            }
        }
        let changed = patterns != IGNORES.usual;
        if let Some(i) = out {
            self.change(IGNORES, |patterns| drop(patterns.remove(i)));
        }
        if let Some(row) = form.row(44.0) {
            self.new_pattern(form, row, changed);
        }
    }

    /// The field for another pattern, and the buttons beside it.
    fn new_pattern(&mut self, form: &mut Form<'_, '_, '_>, row: Row, changed: bool) {
        let y = row.y + 10.0;
        let mut x = form.end + 10.0;
        let mut button = |form: &mut Form<'_, '_, '_>, part, name, live| {
            x -= 10.0 + form.button_width(name);
            form.button(row, part, (x, y), name, live)
        };
        if changed && button(form, 1, t("Restore Defaults"), true) {
            self.store.put(IGNORES.key, "");
        }
        if button(form, 2, t("Add Folder…"), true) {
            self.choose(Files::Folders, Wanted::More(IGNORES));
        }
        if button(form, 3, t("Add"), !self.pattern.blank()) {
            self.add_pattern();
        }
        if self.pattern.text().is_empty() {
            let prompt = "node_modules, *.tmp or ~/Movies";
            form.pen.text(IN, row.y + 13.75, prompt, ROW, ink::LABEL_3);
        }
        let text = rect(IN, row.y + 14.0, x - IN - 14.0, 16.0);
        if let Some(area) = form.area(row, 4, text) {
            self.field(form, &area, &Place::Pattern, text, ROW.size);
        }
    }

    fn add_pattern(&mut self) {
        let pattern = self.pattern.text().trim().to_owned();
        self.add(IGNORES, &pattern);
        self.pattern.set("");
    }

    // --- emoji --------------------------------------------------------------------------------

    fn emoji(&mut self, form: &mut Form<'_, '_, '_>, items: &Items) {
        form.card();
        let more = t("Find and insert emoji and symbols.");
        let feature = ("emoji", true);
        self.feature(form, feature, Page::Emoji.tile(), "Enable Emoji Search", more);
        let on = self.store.on(feature.0, feature.1);
        form.when(on, |form| {
            self.of_feature(form, items, feature.0);
            form.section("Appearance");
            self.columns(form);
            self.tones(form);
        });
    }

    /// How many emoji stand in a row.
    fn columns(&mut self, form: &mut Form<'_, '_, '_>) {
        const COUNTS: std::ops::RangeInclusive<u8> = 6..=10;
        const GAP: f32 = 12.0;
        const SIDE: f32 = 72.0;
        const COUNT: Font = Font::new(13.0, 400);
        let Some(row) = form.known("Column Count", 150.0) else {
            return;
        };
        form.titled(IN, row.y + 14.0, "Column Count", ROW);
        let wide = (form.end - IN - 4.0 * GAP) / 5.0;
        let now = self.store.num("emoji.columns", 8);
        for (i, n) in (0u8..).zip(COUNTS) {
            let left = IN + (wide + GAP) * f32::from(i);
            let place = rect(half(left + (wide - SIDE) / 2.0), row.y + 42.0, SIDE, SIDE);
            let chosen = now == i32::from(n);
            let (dots, line, font, tone) = if chosen {
                (ink::TERTIARY, ink::BORDER, BOLD, ink::LABEL)
            } else {
                (ink::BORDER, ink::STROKE, COUNT, ink::LABEL_2)
            };
            if chosen {
                form.pen.fill(place, 10.0, ink::SURFACE);
            }
            draw_grid(form.pen, place, n, dots);
            form.pen.outline(place, 10.0, line);
            let middle = place.x + SIDE / 2.0;
            form.pen.center(middle, place.bottom() + 6.0, &n.to_string(), font, tone);
            if form.tapped(row, n, rect(left, place.y, wide, 94.0)) {
                self.store.put("emoji.columns", &n.to_string());
            }
        }
    }

    fn tones(&mut self, form: &mut Form<'_, '_, '_>) {
        const HANDS: [&str; 6] = ["👋", "👋🏻", "👋🏼", "👋🏽", "👋🏾", "👋🏿"];
        let Some(row) = form.known("Emoji Skin Tone", 48.0) else {
            return;
        };
        form.name(row, "Emoji Skin Tone", "");
        let now = self.store.num("emoji.tone", 0);
        for (i, hand) in (0u8..).zip(HANDS) {
            let r = rect(form.end - 188.0 + 32.0 * f32::from(i), row.y + 10.0, 28.0, 28.0);
            if now == i32::from(i) {
                form.pen.fill(r, 8.0, ink::SURFACE);
            }
            form.pen.center(r.x + 14.0, r.y + 6.5, hand, ROW, ink::PRIMARY);
            if form.tapped(row, i, r) {
                self.store.put("emoji.tone", &i.to_string());
            }
        }
    }
}

/// What was asked of the folded launcher's buttons.
enum Change {
    /// The menu for this one, at a place of the window.
    Menu(usize, (f32, f32)),
    Swap(usize, usize),
    Out(usize),
}

/// The row of the button `at`, which is the last one or not.
fn draw_button(
    form: &mut Form<'_, '_, '_>,
    row: Row,
    items: &Items,
    id: &str,
    works: bool,
    (at, last): (usize, bool),
) -> Option<Change> {
    const ARROW: Font = Font::new(9.0, 700);
    let entry = &items.all[items.find(id)?];
    let y = row.y + 13.75;
    let mut x = IN + 7.0;
    if let Icon::Tile(symbol, _) = entry.icon {
        let pic = form.pen.ink.symbol(symbol, ROW, ink::LABEL);
        form.pen.put(&pic, IN + 2.0, half(row.y + 22.0 - pic.height / 2.0));
        x += pic.width;
    }
    x += form.pen.text(x, y, &entry.name, ROW, ink::LABEL);
    let arrow = rect(x + 1.0, row.y + 14.0, 16.0, 16.0);
    form.pen.symbol(arrow, "chevron.down", ARROW, ink::LABEL);
    if !works {
        form.pen.text(x + 24.0, y, t("Off"), ROW, ink::LABEL_2);
    }
    let y = row.y + 10.0;
    let mut done = None;
    if form.opens(row, 1, rect(IN, y, x + 14.0 - IN, 24.0)) {
        done = Some(Change::Menu(at, form.in_window((IN, row.y + 34.0))));
    }
    let tone = |live| if live { ink::LABEL_2 } else { ink::LABEL_3 };
    let up = ("chevron.up", ROW, tone(at > 0));
    if form.mini(row, 2, (form.end - 92.0, y), up) && at > 0 {
        done = Some(Change::Swap(at, at - 1));
    }
    let down = ("chevron.down", ROW, tone(!last));
    if form.mini(row, 3, (form.end - 58.0, y), down) && !last {
        done = Some(Change::Swap(at, at + 1));
    }
    if form.mini(row, 4, (form.end - 24.0, y), ("minus.circle.fill", ROW, ink::DANGER)) {
        done = Some(Change::Out(at));
    }
    done
}

/// A folder in a list; gives whether it is to go from there.
fn built(count: usize, made: f64) -> Cow<'static, str> {
    let made = mac::date(made, Dated::Ago);
    tf("%@ items · Built %@", &[&grouped(count), &made]).trim().to_owned().into()
}

/// How long the spinner stays as it is.
const TURNS: Duration = Duration::from_millis(100);

/// The system's small one: a step to the right each time, and each part paler than the one it
/// follows.
fn spinner(pen: &mut Pen<'_, '_>, x: f32, y: f32) {
    const TONES: [f32; 8] = [0.51, 0.44, 0.37, 0.335, 0.305, 0.235, 0.17, 0.10];
    const HALF: f32 = std::f32::consts::FRAC_1_SQRT_2;
    const ACROSS: [f32; 8] = [0.0, HALF, 1.0, HALF, 0.0, -HALF, -1.0, -HALF];
    let step = (now() / TURNS.as_secs_f64()) as usize;
    let tones = TONES.map(|share| ink::color(ink::PRIMARY.fade(share).of(pen.ink.dark)));
    pen.paint(rect(x, y, 10.0, 10.0), |p| {
        for (i, across) in ACROSS.into_iter().enumerate() {
            let down = ACROSS[(i + 6) % 8];
            let at = |far: f32| (5.0 + across * far, 5.0 + down * far);
            p.line(at(2.0), at(5.0), 1.0, tones[(step + 8 - i) % 8]);
        }
    });
}

fn draw_folder(form: &mut Form<'_, '_, '_>, row: Row, path: &str) -> bool {
    let full = paths::full(path);
    let pic = form.pen.ink.icon(&full, 25.0);
    if full.ends_with(".app") {
        form.pen.put(&pic, IN, row.y + 10.0);
    } else if let Some(bitmap) = &pic.bitmap {
        // The model squeezes a folder into what the icon of an app has of its square.
        let image = form.pen.ui.image(bitmap).size(22.0, 24.0).pointer_events_none();
        image.absolute().left(IN + 1.5).top(row.y + 10.5);
    }
    let there = Path::new(&full).exists();
    let name = if path == "/" { "Macintosh HD" } else { path };
    let tone = if there { ink::LABEL } else { ink::LABEL_3 };
    let x = IN + 33.0;
    form.pen.cut(x, row.y + 14.5, form.end - x - 60.0, name, ROW, tone);
    if !there {
        let sign = rect(form.end - 41.5, row.y + 10.5, 24.0, 24.0);
        form.pen.symbol(sign, "exclamationmark.triangle.fill", ROW, ink::ORANGE);
    }
    form.cross(row, 1)
}

/// A small grid of `n` to a row, with dotted lines between its cells: four dots to a cell.
fn draw_grid(pen: &mut Pen<'_, '_>, r: Rect, n: u8, tone: Tone) {
    const DOT: f32 = 0.5;
    let color = ink::color(tone.of(pen.ink.dark));
    pen.within(r, 10.0, |pen| {
        pen.paint(rect(0.0, 0.0, r.w, r.h), |p| {
            let last = n * 4;
            let step = r.w / f32::from(last);
            let line = |i: u8| i > 0 && i < last && i.is_multiple_of(4);
            let mut path = cpui::Path::new();
            for i in 0..=last {
                for k in (0..=last).filter(|&k| line(k) || line(i)) {
                    let (x, y) = (f32::from(k) * step, f32::from(i) * step);
                    let dot = rect(x - DOT, y - DOT, 2.0 * DOT, 2.0 * DOT);
                    path.rounded_rect(dot, DOT);
                }
            }
            p.fill_path(&path, FillRule::NonZero, color);
        });
    });
}

fn about(form: &mut Form<'_, '_, '_>) {
    const NAME: Font = Font::new(22.0, 700);
    const NUMBER: Font = Font::new(12.0, 400).with(mac::DIGITS);
    const SMALL: Font = Font::new(10.0, 500);
    const MARK: Font = Font::new(14.0, 400);
    const ARROW: Font = Font::new(10.0, 600);
    /// As in tools/app/Info.plist.
    const BUILD: &str = "1";
    let middle = (IN + form.end) / 2.0;
    form.card();
    if let Some(Row { y, .. }) = form.row(223.0) {
        let pen = &mut *form.pen;
        // The tile casts the shadow, not the box it stands in.
        let tile = pen.ui.stack().absolute().left(middle - 35.5).top(y + 28.5).w(71.0).h(71.0);
        tile.rounded(16.0).shadow(24.0, 6.0, Color::hex(0).alpha(0.35));
        let icon = pen.ink.icon(paths::own(), 88.0);
        pen.put(&icon, middle - 44.0, y + 20.0);
        pen.center(middle, y + 120.0, "Nacoo", NAME, ink::LABEL);
        let version = tf("Version %@ (%@)", &[env!("CARGO_PKG_VERSION"), BUILD]);
        let version = pen.ink.text(&version, NUMBER, 0.0, ink::LABEL_2);
        let wide = version.width + 20.0;
        let pill = rect(half(middle - wide / 2.0), y + 152.5, wide, 22.5);
        pen.fill(pill, 11.25, ink::BOX);
        pen.outline(pill, 11.25, ink::STROKE);
        pen.put(&version, pill.x + 10.0, y + 156.5);
        let line = t("A native macOS launcher built for productivity. Fast, lightweight, and open source.");
        pen.center(middle + 1.0, y + 187.0, line, ROW, ink::LABEL_2);
    }
    form.section("Links");
    if let Some(row) = form.row(37.5) {
        let mark = form.pen.ink.symbol(":github", MARK, ink::LABEL);
        form.pen.put(&mark, IN + 1.0, row.y + 11.5);
        form.title(row, IN + 26.0, "GitHub", 200.0);
        let arrow = rect(form.end - 10.0, row.y + 11.0, 10.0, 16.0);
        form.pen.symbol(arrow, "arrow.up.right", ARROW, ink::LABEL_3);
        form.pen.right(form.end - 16.5, row.y + 11.5, SOURCE, ROW, ink::LABEL_3);
        if form.tapped(row, 1, rect(IN, row.y, form.end - IN, row.h)) {
            mac::open(&format!("https://{SOURCE}"));
        }
    }
    let line = t("© 2026 weiwenhao · Released under Apache-2.0");
    form.foot(33.0, line, SMALL, ink::LABEL_3);
}
