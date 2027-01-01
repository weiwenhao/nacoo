//! The launcher's window: which screen is up, its search field and buttons, and what keys do.

use std::borrow::Cow;
use std::ops::Range;
use std::process::{Child, Command};
use std::rc::Rc;
use std::time::{Duration, Instant};

use cpui::{App, AppControl, Key, KeyCode, Options, Rect, Shortcut, Ui, Waker, Window};

use crate::actions;
use crate::clipboard::{self, Clipboard, Walk};
use crate::compact::{self, Compact};
use crate::dialog::{Answer, Dialog, Question};
use crate::emoji::Emoji;
use crate::field::{self, Field};
use crate::files::{self, Files};
use crate::glass::{Glass, Pane, View};
use crate::history::{self, Past};
use crate::hud::{Hud, Level, Mood};
use crate::inbox::Inbox;
use crate::ink::{self, Ink, half};
use crate::items;
use crate::launcher::{self, Launcher};
use crate::link::{self, Link};
use crate::list::TOP;
use crate::menu::{self, Item, Kind, Menu, MenuView, Pick};
use crate::motion;
use crate::mac::{self, Acted, Caret, Event, Font, Place};
use crate::own_text;
use crate::parts::{self, BAR};
use crate::pen::{Back, Pen, rect};
use crate::screen::{Act, Ask, Browse, Core, Mode, Screen, Then};
use crate::settings::Page;
use crate::welcome;
use crate::words::{t, tf};

pub const SIZE: (f32, f32) = (750.0, 475.0);
const RADIUS: f32 = 26.0;
/// Where the search field starts, and how high it is.
const FIELD: (f32, f32) = (50.0, 16.0);
const FIELD_HIGH: f32 = 24.0;
/// The menu's glass, which lies in a window of its own.
const SHEET: i32 = 2;
const TITLE: &str = "Nacoo";
/// ⌘ held for so long numbers the favorites.
const NUMBERS_AFTER: Duration = Duration::from_millis(400);

/// The number of the launcher's shortcut; those of entries follow it.
const LAUNCHER_KEY: i32 = 0;
/// The settings of where it stands on each display begin with this.
const PLACE: &str = "place.";

/// A screen left for another one, to come back to.
struct Left {
    mode: Mode,
    query: String,
    selection: usize,
    offset: f32,
}

/// How long ⌘ has been held.
enum Held {
    No,
    Since(Instant),
    /// It was used for a shortcut.
    Used,
}

#[derive(Default)]
struct Screens {
    launcher: Launcher,
    clipboard: Clipboard,
    emoji: Emoji,
    files: Files,
    past: Past,
}

impl Screens {
    fn get(&mut self, mode: Mode) -> &mut dyn Screen {
        match mode {
            Mode::Launcher => &mut self.launcher,
            Mode::Clips => &mut self.clipboard,
            Mode::Emoji => &mut self.emoji,
            Mode::Files => &mut self.files,
            Mode::Sums => &mut self.past,
        }
    }
}

/// What can hide the window: the engine gives another handle in a frame than between two.
trait Host {
    fn hide(&mut self);
    fn quit(&mut self);
}

impl Host for Ui<'_> {
    fn hide(&mut self) {
        self.hide_window();
    }

    fn quit(&mut self) {
        Ui::quit(self);
    }
}

impl Host for AppControl<'_> {
    fn hide(&mut self) {
        self.hide_window(Window::MAIN);
    }

    fn quit(&mut self) {
        AppControl::quit(self);
    }
}

pub struct Palette {
    ink: Ink,
    /// Those of `ink` the engine's theme was last set for.
    looks: u32,
    core: Core,
    browse: Browse,
    screens: Screens,
    mode: Mode,
    left: Vec<Left>,
    menu: Option<Menu>,
    /// Opened out of the search field it is folded to.
    unfolded: bool,
    /// The folded bar's button that ↵ runs.
    button: Option<usize>,
    compact: Compact,
    height: f32,
    circle: Glass<Circle>,
    capsule: Glass<Capsule>,
    sheet: Glass<MenuView>,
    dialog: Dialog,
    /// What the open dialog asks.
    asking: Option<Ask>,
    /// A link that came before the entries were known.
    early: Option<(String, bool)>,
    hud: Hud,
    walk: Walk,
    /// The entries whose shortcuts have the numbers from 1 on.
    keys: Vec<String>,
    settings: Option<Child>,
    guide: Option<Child>,
    inbox: Rc<Inbox>,
    started: bool,
    /// Whether to come up at once, for tests.
    show: bool,
    shown: bool,
    hidden_at: Option<Instant>,
    command: Held,
}

/// Runs the launcher until it is quit.
pub fn run(show: bool) -> Result<(), cpui::Error> {
    // The panel gets its name in `start`, for accessibility alone.
    let mut options = Options::new("")
        .size(SIZE.0, SIZE.1)
        .decorations(false)
        .transparent(true)
        .resizable(false)
        .visible(false)
        .skip_taskbar(true)
        .fonts(own_text::font_set());
    let mut core = Core::open();
    options.early = Some(own_text::early(&core.store.path("early")));
    // First of all: the apps are looked for while the window is made, unless they are as they were.
    // Then they are listed now: AppKit would wait for the window server.
    if items::scan(&core.store) {
        core.items.build(&core.store);
    }
    let palette = Palette {
        ink: Ink::default(),
        looks: 0,
        core,
        browse: Browse::default(),
        screens: Screens::default(),
        mode: Mode::Launcher,
        left: Vec::new(),
        menu: None,
        unfolded: false,
        button: None,
        compact: Compact::default(),
        height: SIZE.1,
        circle: Glass::new(Pane::Slot(0)),
        capsule: Glass::new(Pane::Slot(1)),
        sheet: Glass::new(Pane::Slot(SHEET)),
        dialog: Dialog::default(),
        asking: None,
        early: None,
        hud: Hud::default(),
        walk: Walk::default(),
        keys: Vec::new(),
        settings: None,
        guide: None,
        inbox: Rc::default(),
        started: false,
        show,
        shown: false,
        hidden_at: None,
        command: Held::No,
    };
    mac::listen();
    let ended = cpui::run(options.theme(motion::theme(true)), palette);
    // However it ended, the settings go with it.
    mac::tell("quit");
    ended
}

// --- coming and going -------------------------------------------------------------------------

impl Palette {
    fn start(&mut self, waker: Waker) {
        mac::app(mac::Role::Launcher);
        assert!(mac::panel(TITLE, SIZE, RADIUS), "the engine has opened its window");
        self.look();
        self.places();
        self.hotkeys();
        self.core.clips.watch(&self.core.store);
        self.core.files.apply(&self.core.store);
        self.menu_bar();
        self.inbox.listen(waker);
    }

    fn look(&mut self) {
        let store = &self.core.store;
        mac::look(store.num("look", 0));
        let moves = store.on("motion", true);
        mac::motion(moves);
        self.ink.look(moves);
        // The folded bar's glass has the look's colors.
        self.compact.renew();
    }

    /// Where the panel comes: on which display, and where it was dragged to there.
    fn places(&self) {
        let store = &self.core.store;
        mac::panel_follow(store.on("cursor.screen", true));
        mac::panel_places(store.below(PLACE).filter_map(|(display, place)| {
            let mut fields = place.split(',');
            let mut number = || fields.next()?.parse().ok();
            let at = (number()?, number()?);
            let middle = fields.next() == Some("middle");
            Some((display, Place { at, middle }))
        }));
    }

    /// The panel was dragged to another place on this display, or back to its usual one.
    fn moved(&mut self, display: &str, place: Option<Place>) {
        let place = place.map(|Place { at: (x, y), middle }| {
            format!("{x},{y}{}", if middle { ",middle" } else { "" })
        });
        self.core.store.put(&format!("{PLACE}{display}"), &place.unwrap_or_default());
    }

    fn hotkeys(&mut self) {
        const LAUNCHER: &str = "launcher";
        let store = &self.core.store;
        mac::hotkey(LAUNCHER_KEY, items::shortcut(store, items::LAUNCHER_KEYS));
        let number = |i: usize| LAUNCHER_KEY + 1 + i as i32;
        for i in 0..self.keys.len() {
            mac::hotkey(number(i), None);
        }
        self.keys.clear();
        for (key, keys) in store.below("hotkey.").filter(|&(key, _)| key != LAUNCHER) {
            mac::hotkey(number(self.keys.len()), items::keys_of(keys));
            self.keys.push(key.to_owned());
        }
    }

    /// The icon in the system's menu bar, unless the settings do not want it.
    fn menu_bar(&self) {
        let store = &self.core.store;
        if !store.on("menubar", true) {
            return mac::menu_bar(None);
        }
        let mut lines = format!("{}\t\tnacoo://command/launcher\n", tf("Open %@", &["Nacoo"]));
        if store.on("clipboard", true) {
            let line = format!("{}\t\tnacoo://command/clipboard-history\n", t("Clipboard History"));
            lines.push_str(&line);
        }
        lines += &format!("-\n{}\t,\tnacoo://command/settings\n", t("Settings…"));
        lines += &format!("-\n{}\t\tnacoo://command/quit\n", t("Quit Nacoo"));
        mac::menu_bar(Some(&lines));
    }

    /// Runs the entry that has this shortcut.
    fn hotkey(&mut self, number: i32, app: &mut AppControl<'_>) {
        let key = usize::try_from(number - LAUNCHER_KEY - 1).ok().and_then(|i| self.keys.get(i));
        let entry = key.and_then(|key| self.core.items.get(key));
        let Some(entry) = entry.filter(|entry| self.core.store.on(entry.kind.switch(), true)) else {
            return;
        };
        match launcher::start(entry, true) {
            Then::Enter(mode) => self.toggle(mode, app),
            then => self.then(app, then),
        }
    }

    /// Does what a link asks for; whether it comes from outside, where it may be anybody's.
    fn link(&mut self, link: &str, outside: bool, app: &mut AppControl<'_>) {
        let known = match Link::read(link) {
            Some(Link::Launcher) => {
                self.bring(Mode::Launcher, app);
                true
            }
            Some(Link::Settings(page)) => match Page::find(&page) {
                Some(page) => {
                    self.then(app, Then::Settings(page));
                    true
                }
                None => false,
            },
            Some(Link::Entry(kind, key)) => self.link_entry(kind, &key, outside, app),
            None => false,
        };
        if !known {
            self.core.say(t("Nacoo can’t open this link"), Mood::Bad);
        }
    }

    /// Runs the entry a link names, after a question if it has to be; false when there is none.
    fn link_entry(&mut self, kind: items::Kind, key: &str, outside: bool, app: &mut AppControl<'_>) -> bool {
        let entry = self.core.items.get(key).filter(|entry| entry.kind == kind);
        // A command whose feature is switched off has no entry.
        let own = || items::COMMANDS.iter().find(|command| command.0 == key).map(|own| t(own.1));
        let Some(name) = entry.map(|entry| &*entry.name).or_else(own) else {
            return false;
        };
        // The links of our own menu do not run what is switched off, but what they say.
        let on = !outside || self.core.store.on(kind.switch(), true);
        match entry.filter(|_| on) {
            None => {
                let told = tf("“%@” is turned off", &[name]);
                self.core.say(told, Mood::Bad);
            }
            Some(entry) if outside && link::asks(entry) => {
                self.put(link::question(entry), Some(Ask::Linked(key.into())));
            }
            Some(_) => self.linked(key, app),
        }
        true
    }

    fn linked(&mut self, key: &str, app: &mut AppControl<'_>) {
        // It may have been switched off since it was asked for.
        let Some(entry) = self.core.items.get(key) else {
            return;
        };
        match launcher::start(entry, true) {
            Then::Enter(mode) => self.bring(mode, app),
            then => self.then(app, then),
        }
    }

    /// Takes one event of the system.
    fn event(&mut self, event: Event, app: &mut AppControl<'_>) {
        match event {
            Event::Hotkey(LAUNCHER_KEY) => self.toggle(Mode::Launcher, app),
            Event::Hotkey(number) => self.hotkey(number, app),
            Event::Clip(told) => self.core.clips.copied(&self.core.store, &told),
            Event::Apps => {
                self.core.items.build(&self.core.store);
                if let Some((link, outside)) = self.early.take() {
                    self.link(&link, outside, app);
                }
            }
            Event::Running => self.core.look_running(),
            // The system's preview and a dialog take the keyboard while they are open.
            Event::Resign if mac::quick_looking() || self.dialog.is_open() => {}
            Event::Resign => self.hide(app, false),
            Event::Look => self.look(),
            Event::Told(what) => self.told(&what, app),
            Event::Indexed(well) => {
                self.core.files.indexed(well);
                mac::tell(if well { "indexed" } else { "unindexed" });
            }
            Event::Changed => self.core.files.changed(),
            Event::Count(count) => mac::tell(&format!("items:{count}")),
            Event::Seen(count) => {
                self.core.files.seen = count;
                mac::tell(&format!("seen:{count}"));
            }
            // The program was opened again.
            Event::Open(link, _) if link.is_empty() => {
                if runs(&mut self.guide) { self.open_guide() } else { self.bring(Mode::Launcher, app) }
            }
            Event::Open(link, outside) if self.core.items.all.is_empty() => {
                self.early = Some((link, outside));
            }
            Event::Open(link, outside) => self.link(&link, outside, app),
            Event::Acted(how, text) => self.acted(how, &text),
            Event::Ready(path) => self.ink.ready(&path),
            Event::Press(press) => {
                let answer = self.dialog.press(&mut self.ink, press);
                self.answered(answer, app);
            }
            Event::Point(what, at) => {
                let answer = self.dialog.point(&mut self.ink, what, at);
                self.answered(answer, app);
            }
            Event::Unopened(path, why) => self.put(files::unopened(&path, why), None),
            Event::Moved(display, place) => self.moved(&display, place),
            Event::Dropped => self.browse.hover.disarm(None),
            Event::Tick => {
                self.dialog.go_on(&mut self.ink);
                self.hud.go_on(&mut self.ink);
            }
            // These come to the settings.
            Event::Key(..) | Event::Chosen(_) | Event::Files(_) => {}
        }
    }

    /// What the settings say.
    fn told(&mut self, what: &str, app: &mut AppControl<'_>) {
        match what {
            "settings" => {
                self.core.reload();
                self.look();
                self.places();
                self.hotkeys();
                self.menu_bar();
                items::scan(&self.core.store);
            }
            "allowed" => self.core.files.apply(&self.core.store),
            "rebuild" => self.core.files.rebuild(),
            "count" => mac::index_count(),
            "clear" => {
                self.core.clips.load(&self.core.store);
                self.core.clips.clear();
            }
            "forget" => self.core.usage.read(),
            "welcome" => self.open_guide(),
            "guided" => {
                if !self.shown {
                    self.come(Mode::Launcher, app);
                }
            }
            "end" => app.quit(),
            _ => {}
        }
    }

    /// Shows what there is to say, and takes away what was long enough there.
    fn tell(&mut self) {
        if let Some(message) = self.core.said.take() {
            self.hud.say(&mut self.ink, message);
        }
        if let Some(question) = self.core.warned.take() {
            self.put(question, None);
        }
        let moves = self.dialog.moves() || self.hud.moves();
        let frame = moves.then(|| Instant::now() + motion::FRAME);
        if let Some(due) = self.hud.settle().into_iter().chain(frame).min() {
            self.inbox.tick(due);
        }
    }

    /// Tells how a system action ended.
    fn acted(&mut self, how: Acted, told: &str) {
        match how {
            Acted::Well => self.core.say(actions::line(told), Mood::Good),
            Acted::Idle => self.core.say(actions::line(told), Mood::Plain),
            Acted::Volume => self.hud.level(&mut self.ink, actions::volume(told)),
            Acted::Microphone => {
                self.hud.level(&mut self.ink, Level::Microphone { muted: told == "1" });
            }
            Acted::Failed => {
                if let Some((question, ask)) = actions::failure(told) {
                    self.put(question, ask);
                }
            }
        }
    }

    // --- dialogs ------------------------------------------------------------------------------

    fn ask_about(&mut self, ask: Ask) {
        let question = match ask {
            Ask::Action(action) => Some(actions::question(action)),
            Ask::ClearSums => Some(history::question()),
            _ => clipboard::question(&self.core, &ask),
        };
        if let Some(question) = question {
            self.put(question, Some(ask));
        }
    }

    /// Opens a dialog, unless there is one: the first has to be answered.
    fn put(&mut self, question: Question, ask: Option<Ask>) {
        if !self.dialog.is_open() {
            self.close_menu();
            self.dialog.ask(&mut self.ink, question);
            self.asking = ask;
        }
    }

    fn answered(&mut self, answer: Option<Answer>, app: &mut AppControl<'_>) {
        let Some(answer) = answer else {
            return;
        };
        let (Answer::Yes(more), Some(ask)) = (answer, self.asking.take()) else {
            return;
        };
        match ask {
            Ask::Action(action) => actions::answered(action, &more),
            Ask::Linked(key) => self.linked(&key, app),
            Ask::Privacy(pane) => actions::open_privacy(pane),
            Ask::ClearSums => self.core.sums.clear(),
            ask => self.screens.clipboard.answered(&mut self.core, &mut self.browse, ask, more),
        }
    }

    /// Shows the panel: the screen anew, or as it was if that was a moment ago.
    fn come(&mut self, mode: Mode, app: &mut AppControl<'_>) {
        let keep = match self.core.store.num("pop", 0) {
            ..0 => Duration::MAX,
            seconds => Duration::from_secs(seconds as u64),
        };
        let away = self.hidden_at.map_or(Duration::MAX, |then| then.elapsed());
        self.compact.come(away);
        if away < keep && (mode == Mode::Launcher || mode == self.mode) {
            self.browse.query.select_all();
            self.unfolded &= !self.browse.query.blank();
        } else {
            self.root(mode);
        }
        self.core.files.coming(&self.core.store);
        self.core.card.coming();
        self.core.target = mac::target();
        self.browse.hover.disarm(None);
        self.command = Held::No;
        self.shown = true;
        app.show_window(Window::MAIN);
    }

    fn gone(&mut self, back: bool) {
        self.shown = false;
        self.hidden_at = Some(Instant::now());
        self.menu = None;
        self.ink.drop_large();
        own_text::forget_lines();
        mac::quick_look(None);
        mac::panel_hide(back);
    }

    fn hide(&mut self, host: &mut dyn Host, back: bool) {
        if self.shown {
            self.gone(back);
            host.hide();
        }
    }

    /// A shortcut for a screen shows it, or hides it when it is up.
    fn toggle(&mut self, mode: Mode, app: &mut AppControl<'_>) {
        if self.shown && mode == self.mode {
            self.hide(app, true);
        } else {
            self.bring(mode, app);
        }
    }

    /// Shows a screen if it is not up.
    fn bring(&mut self, mode: Mode, app: &mut AppControl<'_>) {
        if !self.shown {
            self.come(mode, app);
        } else if mode != self.mode {
            // From the launcher there is nothing to go back to.
            if mode == Mode::Launcher { self.root(mode) } else { self.enter(mode, "") }
        }
    }

    // --- which screen is up -------------------------------------------------------------------

    fn turn_to(&mut self, mode: Mode, query: &str) {
        self.menu = None;
        self.mode = mode;
        self.button = None;
        self.browse.filter = 0;
        self.screens.get(mode).opened();
        self.ask(query);
    }

    /// A screen as the first one, with nothing to go back to.
    fn root(&mut self, mode: Mode) {
        self.left.clear();
        self.unfolded = false;
        self.turn_to(mode, "");
    }

    /// Another screen, from which this one can be come back to.
    fn enter(&mut self, mode: Mode, query: &str) {
        if mode != self.mode {
            self.left.push(Left {
                mode: self.mode,
                query: self.browse.query.text().to_owned(),
                selection: self.browse.selection,
                offset: self.browse.list.offset(),
            });
            self.turn_to(mode, query);
        }
    }

    fn go_back(&mut self) -> bool {
        let Some(left) = self.left.pop() else {
            return false;
        };
        self.turn_to(left.mode, &left.query);
        self.browse.fresh = false;
        self.browse.selection = left.selection;
        self.browse.list.restore(left.offset);
        true
    }

    /// Puts another query in the field.
    fn ask(&mut self, query: &str) {
        self.browse.query.set(query);
        self.asked();
    }

    /// The query is another one: the list begins at its top.
    fn asked(&mut self) {
        self.browse.selection = 0;
        self.browse.fresh = true;
        self.browse.list.to_top();
        self.button = None;
    }

    fn folded(&self) -> bool {
        let folds = self.mode == Mode::Launcher && self.core.store.on("compact", true);
        folds && !self.unfolded && self.browse.query.blank()
    }

    // --- what is asked of it ------------------------------------------------------------------

    fn screen(&mut self) -> (&mut dyn Screen, &mut Core, &mut Browse) {
        (self.screens.get(self.mode), &mut self.core, &mut self.browse)
    }

    /// The same with its rows as they are now.
    fn fresh_screen(&mut self) -> (&mut dyn Screen, &mut Core, &mut Browse) {
        let (screen, core, browse) = self.screen();
        screen.update(core, browse);
        if std::mem::take(&mut browse.fresh) {
            browse.selection = screen.landing(browse);
            if browse.selection > 0 {
                screen.reveal(browse);
            }
        }
        (screen, core, browse)
    }

    /// Asks the selected row for `act`; false when it knows nothing of it.
    fn perform(&mut self, ui: &mut Ui<'_>, act: Act) -> bool {
        match act {
            Act::Menu => {
                self.open_actions();
                return true;
            }
            Act::Leave => {
                self.hide(ui, false);
                return true;
            }
            _ => {}
        }
        let (screen, core, browse) = self.fresh_screen();
        let Some(then) = screen.perform(core, browse, act) else {
            return false;
        };
        self.then(ui, then);
        self.renew_menu();
        true
    }

    /// The menu that stays open says what the row can do now.
    fn renew_menu(&mut self) {
        let menu = self.menu.take_if(|menu| menu.kind == Kind::Actions);
        let (screen, core, browse) = self.fresh_screen();
        if let Some(mut menu) = menu.filter(|_| screen.has_menu(core, browse)) {
            menu.renew(screen.menu(core, browse));
            self.menu = Some(menu);
        }
    }

    fn then(&mut self, host: &mut dyn Host, then: Then) {
        match then {
            Then::Stay => {}
            Then::Ask(ask) => self.ask_about(ask),
            Then::Act(action) => {
                self.hide(host, false);
                self.then(host, actions::run(action));
            }
            Then::Leave { back } => self.hide(host, back),
            Then::PasteNext => {
                self.hide(host, true);
                self.walk.next(&mut self.core);
            }
            Then::Enter(mode) => self.enter(mode, ""),
            Then::Put(query) => {
                self.close_menu();
                self.ask(&query);
            }
            Then::Search(mode) => {
                let query = self.browse.query.text().trim().to_owned();
                self.enter(mode, &query);
            }
            Then::Settings(page) => {
                self.open_settings(page);
                self.hide(host, false);
            }
            Then::Quit => host.quit(),
        }
    }

    /// The settings are a process of its own, so that this one stays as small as it is.
    fn open_settings(&mut self, page: Page) {
        if runs(&mut self.settings) {
            mac::tell(&page.call());
        } else {
            self.settings = again(&["--settings", page.id()]);
        }
    }

    /// So is the guide of the first launch. The launcher comes when it is gone.
    fn open_guide(&mut self) {
        if runs(&mut self.guide) {
            mac::tell("guide");
        } else {
            self.guide = again(&["--welcome"]);
        }
    }

    fn run_button(&mut self, ui: &mut Ui<'_>, at: usize) {
        let id = self.buttons().nth(at).and_then(|id| self.core.items.find(id));
        if let Some(at) = id {
            let then = launcher::run(&mut self.core, at, "");
            self.then(ui, then);
        }
    }

    // --- menus --------------------------------------------------------------------------------

    fn close_menu(&mut self) {
        self.menu = None;
    }

    fn open_actions(&mut self) {
        if self.menu.take().is_some_and(|menu| menu.kind == Kind::Actions) {
            return;
        }
        let (screen, core, browse) = self.fresh_screen();
        if screen.has_menu(core, browse) {
            self.menu = Some(screen.menu(core, browse));
        }
    }

    fn open_filter(&mut self) {
        if self.menu.take().is_some_and(|menu| menu.kind == Kind::Filter) {
            return;
        }
        let (filters, width) = self.screens.get(self.mode).filters();
        // Only among the files does no line set the first apart.
        let parted = self.mode != Mode::Files;
        let items = filters.iter().enumerate().map(|(i, &(name, symbol))| {
            let item = Item::new(Pick::Filter(i), t(name), symbol);
            if parted && i == 1 { item.section() } else { item }
        });
        if !filters.is_empty() {
            let menu = Menu::new(Kind::Filter, "", items.collect(), width);
            self.menu = Some(menu.chosen(self.browse.filter));
        }
    }

    fn open_app(&mut self) {
        if self.menu.take().is_some_and(|menu| menu.kind == Kind::App) {
            return;
        }
        let version = concat!("Nacoo v", env!("CARGO_PKG_VERSION"));
        let then = |then| Pick::Then(then);
        let quit = "rectangle.portrait.and.arrow.right";
        let items = vec![
            Item::new(then(Then::Settings(Page::About)), t("About Nacoo"), "info.circle"),
            Item::new(then(Then::Settings(Page::General)), t("Settings"), "gearshape").keys("⌘,"),
            Item::new(then(Then::Quit), t("Quit Nacoo"), quit).section().danger(),
        ];
        self.menu = Some(Menu::new(Kind::App, version, items, menu::WIDTH));
    }

    fn picked(&mut self, ui: &mut Ui<'_>, pick: Pick) {
        self.close_menu();
        match pick {
            Pick::Act(act) => {
                self.perform(ui, act);
            }
            Pick::Then(then) => self.then(ui, then),
            Pick::Filter(filter) => {
                self.browse.filter = filter;
                self.asked();
            }
        }
    }

    // --- keys ---------------------------------------------------------------------------------

    fn escape(&mut self, ui: &mut Ui<'_>) {
        if let Some(menu) = &mut self.menu {
            if menu.query.text().is_empty() {
                self.close_menu();
            } else {
                menu.query.set("");
                menu.refine();
            }
        } else if self.unfolds() {
            self.unfolded = false;
            self.ask("");
        } else if !self.browse.query.text().is_empty() {
            self.ask("");
        } else if self.core.store.get("escape") == "close" {
            self.then(ui, Then::Leave { back: true });
            self.root(Mode::Launcher);
        } else if !self.go_back() {
            self.then(ui, Then::Leave { back: true });
        }
    }

    /// Whether it is the launcher, unfolded from its search field.
    fn unfolds(&self) -> bool {
        let folds = self.mode == Mode::Launcher && self.core.store.on("compact", true);
        folds && !self.folded()
    }

    fn enter_key(&mut self, ui: &mut Ui<'_>, shortcut: Shortcut) {
        let mods = shortcut.mods;
        if mods.cmd {
            let third = mods.ctrl && self.perform(ui, Act::Third);
            if !third && !(mods.shift && self.perform(ui, Act::CopySum)) {
                self.perform(ui, Act::Second);
            }
        } else if mods.alt {
            self.perform(ui, Act::Keep);
        } else if let Some(menu) = &self.menu {
            if let Some(pick) = menu.pick() {
                self.picked(ui, pick);
            }
        } else if self.folded() {
            if let Some(at) = self.button {
                self.run_button(ui, at);
            }
        } else {
            self.perform(ui, Act::Run);
        }
    }

    fn key(&mut self, ui: &mut Ui<'_>, mut shortcut: Shortcut) {
        let mods = shortcut.mods;
        if mods.ctrl && !mods.cmd && !mods.alt && !mods.shift {
            // The arrows, as in a terminal.
            let arrow = match shortcut.key {
                KeyCode::Char('n') => Some(Key::Down),
                KeyCode::Char('p') => Some(Key::Up),
                KeyCode::Char('f') => Some(Key::Right),
                KeyCode::Char('b') => Some(Key::Left),
                _ => None,
            };
            if let Some(arrow) = arrow {
                shortcut = Shortcut::new(arrow);
            }
        }
        let mods = shortcut.mods;
        let plain = !(mods.cmd || mods.ctrl || mods.alt || mods.shift);
        let only_cmd = mods.cmd && !(mods.ctrl || mods.alt || mods.shift);
        let folded = self.folded();
        self.browse.hover.disarm(ui.pointer());
        match shortcut.key {
            KeyCode::Named(Key::Escape) if mods.cmd => return self.root(Mode::Launcher),
            KeyCode::Named(Key::Escape) => return self.escape(ui),
            KeyCode::Named(Key::Enter) => return self.enter_key(ui, shortcut),
            KeyCode::Char('w') if only_cmd => return self.then(ui, Then::Leave { back: true }),
            KeyCode::Char('k') if only_cmd && !folded => return self.open_actions(),
            KeyCode::Char('k') if only_cmd => return,
            KeyCode::Char('p') if only_cmd => return self.open_filter(),
            KeyCode::Char(',') if only_cmd => return self.then(ui, Then::Settings(Page::General)),
            _ => {}
        }
        let act = act_of(shortcut, self.mode).filter(|&(act, _)| {
            // An open menu has these keys for its field.
            let edits = matches!(act, Act::Up | Act::Down) || shortcut.key == Key::Backspace.into();
            !folded && !(edits && self.menu.is_some())
        });
        if let Some((act, closes)) = act
            && self.perform(ui, act)
        {
            if closes {
                self.close_menu();
            }
            return;
        }
        if let Some(menu) = &mut self.menu {
            match shortcut.key {
                KeyCode::Named(Key::Down) if plain => menu.step(true),
                KeyCode::Named(Key::Up) if plain => menu.step(false),
                _ if edit(&mut menu.query, shortcut) => menu.refine(),
                _ => {}
            }
            return;
        }
        match shortcut.key {
            KeyCode::Named(Key::Tab) => self.tab(),
            KeyCode::Named(Key::Down) if folded => match self.button {
                Some(at) => self.run_button(ui, at),
                None => self.unfolded = true,
            },
            KeyCode::Named(Key::Up) if folded => {}
            KeyCode::Named(key @ (Key::Down | Key::Up)) => {
                let (screen, _, browse) = self.fresh_screen();
                screen.step(browse, key == Key::Down);
            }
            KeyCode::Named(key @ (Key::Left | Key::Right)) if !folded && plain && {
                let (screen, _, browse) = self.fresh_screen();
                screen.step_across(browse, key == Key::Right)
            } => {}
            KeyCode::Named(Key::Right) if folded && plain && self.empty() => {
                let last = self.buttons().count().checked_sub(1);
                self.button = last.map(|last| self.button.map_or(0, |at| (at + 1).min(last)));
            }
            KeyCode::Named(Key::Left) if folded && plain && self.empty() => {
                self.button = self.button.and_then(|at| at.checked_sub(1));
            }
            KeyCode::Named(Key::Backspace) if plain && self.empty() => {
                if !self.go_back() && self.mode != Mode::Launcher {
                    self.root(Mode::Launcher);
                }
            }
            _ => {
                if edit(&mut self.browse.query, shortcut) {
                    self.asked();
                }
            }
        }
    }

    fn empty(&self) -> bool {
        self.browse.query.text().is_empty()
    }

    /// Takes the query to the clipboard history, or from any screen to the launcher.
    fn tab(&mut self) {
        let query = self.browse.query.text().to_owned();
        if self.mode != Mode::Launcher {
            self.left.clear();
            self.turn_to(Mode::Launcher, &query);
        } else if self.core.store.on("clipboard", true) {
            self.enter(Mode::Clips, &query);
        }
    }

    fn typed(&mut self, text: &str) {
        let text = field::clean(text);
        if text.is_empty() {
            return;
        }
        if let Some(menu) = &mut self.menu {
            menu.query.insert(&text);
            menu.refine();
        } else {
            self.browse.query.insert(&text);
            self.asked();
        }
    }

    /// Takes what the keyboard did.
    fn input(&mut self, ui: &mut Ui<'_>) {
        let input = ui.input();
        let (text, shortcuts) = (input.text.clone(), input.shortcuts.clone());
        self.hold(ui, !shortcuts.is_empty());
        let input = ui.input();
        let field = match &mut self.menu {
            Some(menu) => &mut menu.query,
            None => &mut self.browse.query,
        };
        if field.compose(&input.preedit, input.preedit_cursor) {
            return;
        }
        if !text.is_empty() {
            self.browse.hover.disarm(ui.pointer());
            self.typed(&text);
        }
        for shortcut in shortcuts {
            if !field::types(shortcut) {
                self.key(ui, shortcut);
            }
        }
    }

    /// Notes how long ⌘ is held; a shortcut in between is what it was held for.
    fn hold(&mut self, ui: &mut Ui<'_>, chord: bool) {
        self.command = match self.command {
            _ if !ui.input().command => Held::No,
            _ if chord => Held::Used,
            Held::No => Held::Since(Instant::now()),
            Held::Since(then) => Held::Since(then),
            Held::Used => Held::Used,
        };
        let mut shown = false;
        if let Held::Since(then) = self.command {
            match NUMBERS_AFTER.checked_sub(then.elapsed()) {
                Some(left) if !left.is_zero() => ui.request_repaint_after(left),
                _ => shown = true,
            }
        }
        let numbers = ui.animate_with("numbers", f32::from(shown), motion::numbers(shown));
        self.browse.numbers = numbers;
    }
}

/// Gives a field a key; true when its text is another one then.
fn edit(field: &mut Field, shortcut: Shortcut) -> bool {
    let before = field.text().to_owned();
    field.key(shortcut) && field.text() != before
}

/// A shortcut as menus write it, `⇧⌘F`.
fn written(Shortcut { mods, key }: Shortcut) -> Option<String> {
    let key = match key {
        KeyCode::Char(c) => c.to_ascii_uppercase(),
        KeyCode::Named(Key::Up) => '↑',
        KeyCode::Named(Key::Down) => '↓',
        KeyCode::Named(Key::Backspace | Key::Delete) => '⌫',
        KeyCode::Named(_) => return None,
    };
    let marks = [(mods.ctrl, '⌃'), (mods.alt, '⌥'), (mods.shift, '⇧'), (mods.cmd, '⌘')];
    let held = marks.iter().filter(|(on, _)| *on).map(|&(_, mark)| mark);
    Some(held.chain([key]).collect())
}

/// What a shortcut asks of the selected row, and whether an open menu closes with it.
fn act_of(shortcut: Shortcut, mode: Mode) -> Option<(Act, bool)> {
    let written = written(shortcut)?;
    if mode == Mode::Emoji {
        match &*written {
            "⌘0" => return Some((Act::Actual, false)),
            "⌘=" | "⌘+" | "⇧⌘=" | "⇧⌘+" => return Some((Act::Bigger, false)),
            "⌘-" => return Some((Act::Smaller, false)),
            _ => {}
        }
    }
    if let Some(digit) = written.strip_prefix('⌘').and_then(|key| key.parse::<usize>().ok()) {
        return Some((Act::Slot((digit + 9) % 10), false));
    }
    Some(match &*written {
        "⇧⌘F" => (Act::Favorite, true),
        "⇧⌘H" => (Act::Hide, true),
        "⇧⌘C" => (Act::Copy, true),
        "⇧⌘V" => (Act::PasteFile, false),
        "⌥⌘C" => (Act::CopyName, true),
        "⌃⌘C" if mode != Mode::Clips => (Act::CopyPath, true),
        "⌥⌘↑" => (Act::Up, false),
        "⌥⌘↓" => (Act::Down, false),
        "⌘R" => (Act::Restart, false),
        "⌃⇧Q" => (Act::Quit, false),
        "⌃⌥⇧Q" => (Act::ForceQuit, false),
        "⌘E" => (Act::Edit, true),
        "⌘." => (Act::Pin, false),
        "⌘F" => (Act::Show, true),
        "⌘Y" => (Act::Look, true),
        // Elsewhere this key is for the search field, and a file is not lost by mistake.
        "⌘⌫" if matches!(mode, Mode::Clips | Mode::Sums) => (Act::Delete, false),
        "⌃X" => (Act::Delete, true),
        "⌃⇧X" => (Act::DeleteAll, true),
        _ => return None,
    })
}

// --- drawing ----------------------------------------------------------------------------------

/// The round button at the lower left.
#[derive(PartialEq)]
struct Circle {
    hovered: bool,
    /// So far the panel is darkened, under a dialog.
    dim: f32,
}

impl View for Circle {
    fn draw(&self, pen: &mut Pen<'_, '_>) {
        if self.hovered {
            pen.fill(rect(0.0, 0.0, BUTTON, BUTTON), BUTTON / 2.0, ink::ROW_HOVER);
        }
        pen.fill(rect(11.0, 15.0, 14.0, 1.5), 0.75, ink::SECONDARY);
        pen.fill(rect(11.0, 19.5, 8.0, 1.5), 0.75, ink::SECONDARY);
        if self.dim > 0.0 {
            pen.fill(rect(0.0, 0.0, BUTTON, BUTTON), BUTTON / 2.0, ink::DIM.fade(self.dim));
        }
    }
}

/// What ↵ does and the actions' button, at the lower right.
#[derive(PartialEq)]
struct Capsule {
    verb: Cow<'static, str>,
    /// How wide the first button is.
    width: f32,
    whole: f32,
    /// There is the second one, for the menu.
    menu: bool,
    hovered: [bool; 2],
    dim: f32,
}

const BUTTON: f32 = 36.0;
/// Around the buttons of the capsule, and between them.
const PAD: f32 = 4.0;
const BETWEEN: f32 = 2.0;
const PILL: f32 = 28.0;

impl View for Capsule {
    fn draw(&self, pen: &mut Pen<'_, '_>) {
        let hover = |pen: &mut Pen<'_, '_>, r: Rect, on| {
            if on {
                pen.fill(r, PILL / 2.0, ink::ROW_HOVER);
            }
        };
        hover(pen, rect(PAD, PAD, self.width, PILL), self.hovered[0]);
        // `.primary`: on glass it has all of the ink, drawn by the system.
        let wide = pen.text(PAD + 8.0, 10.5, &self.verb, BAR, ink::PRIMARY);
        parts::caps(pen, PAD + 14.0 + wide, 9.0, "↵");
        if self.menu {
            let x = PAD + self.width + BETWEEN;
            let more = pen.ink.text(t("Actions"), BAR, 0.0, ink::SECONDARY);
            hover(pen, rect(x, PAD, more.width + ACTIONS, PILL), self.hovered[1]);
            pen.put(&more, x + 8.0, 10.5);
            parts::caps(pen, x + 14.0 + more.width, 9.0, "⌘K");
        }
        if self.dim > 0.0 {
            pen.fill(rect(0.0, 0.0, self.whole, BUTTON), BUTTON / 2.0, ink::DIM.fade(self.dim));
        }
    }
}

fn runs(other: &mut Option<Child>) -> bool {
    other.as_mut().is_some_and(|other| matches!(other.try_wait(), Ok(None)))
}

/// Starts this program once more, for another part of it.
fn again(args: &[&str]) -> Option<Child> {
    Command::new(std::env::current_exe().ok()?).args(args).spawn().ok()
}

/// The buttons at the lower edge.
enum Clicked {
    App,
    Run,
    Actions,
}

/// What the buttons have besides their words: 8 at the ends, 6 before the caps, and these.
const VERB: f32 = 40.0;
const ACTIONS: f32 = 60.0;

impl Palette {
    fn prompt(&self) -> &'static str {
        t(match self.mode {
            Mode::Launcher => "Search for apps and commands…",
            Mode::Clips => "Type to filter entries…",
            Mode::Emoji => "Search emoji and symbols…",
            Mode::Files => "Search files and folders…",
            Mode::Sums => "Do math, convert units, or search your past calculations…",
        })
    }

    /// The entries of the folded bar's buttons.
    fn buttons(&self) -> impl Iterator<Item = &str> {
        let buttons = self.core.store.list_or("compact.keys", &items::BUTTONS);
        // One that is switched off has no entry.
        buttons.into_iter().filter(|id| self.core.items.find(id).is_some())
    }

    /// The folded bar; gives how wide its field is, and which button was clicked.
    fn draw_folded(&mut self, ui: &mut Ui<'_>) -> (f32, Option<usize>) {
        // The line symbols that Spotlight has on its buttons for the same things.
        let line = |id| match id {
            "command:clipboard-history" => "doc.on.doc",
            "command:search-emoji" => "face.smiling",
            _ => "folder",
        };
        let symbols: Vec<&'static str> = self.buttons().map(line).collect();
        let ink = &mut self.ink;
        self.compact.show(&mut Pen { ui, ink }, &symbols, self.button)
    }

    /// The button at the right that says what the list is narrowed to, if the screen has some;
    /// gives where it begins, and whether it was clicked.
    fn draw_filter(&mut self, ui: &mut Ui<'_>) -> Option<(f32, bool)> {
        const Y: f32 = 14.0;
        const ARROW: Font = Font::new(10.0, 600);
        let &(name, symbol) = self.screens.get(self.mode).filters().0.get(self.browse.filter)?;
        let open = self.menu.as_ref().is_some_and(|menu| menu.kind == Kind::Filter);
        let turn = ui.animate_with("arrow", f32::from(open), motion::arrow());
        let ink = &mut self.ink;
        let icon = ink.symbol(symbol, parts::MENU_SYMBOL, ink::SECONDARY);
        let name = ink.text(t(name), BAR, 0.0, ink::SECONDARY);
        let arrow = ink.symbol("chevron.down", ARROW, ink::SECONDARY);
        let arrow = if turn > 0.0 { arrow.turned(turn / 2.0) } else { arrow };
        // The symbol has a place of 14 points, whatever its own width.
        let wide = 42.0 + name.width + arrow.width;
        let r = rect(SIZE.0 - 16.0 - wide, Y, wide, PILL);
        let back = Back {
            radius: 8.0,
            tone: None,
            hover: Some(ink::ROW_HOVER),
        };
        let area = Pen { ui, ink }.part("filter", r, back, |pen| {
            let middle = |high: f32| half(PILL / 2.0 - high / 2.0);
            // A quarter of a point goes to the left here.
            pen.put(&icon, half(14.99 - icon.width / 2.0), middle(icon.height));
            pen.put(&name, 28.0, 6.5);
            pen.put(&arrow, 34.0 + name.width, middle(arrow.height));
        });
        Some((r.x, area.clicked()))
    }

    /// The search field and what is beside it, `wide` points from the left; true when the arrow
    /// back was clicked.
    fn draw_header(&mut self, ui: &mut Ui<'_>, wide: f32) -> bool {
        const ICON: Font = Font::new(18.0, 500);
        let prompt = self.prompt();
        let active = self.menu.is_none();
        let pen = &mut Pen {
            ui,
            ink: &mut self.ink,
        };
        // Keeps the rows that pass below from feeling the pointer.
        pen.cover("header", rect(0.0, 0.0, wide, TOP));
        let slot = rect(16.0, 10.0, 22.0, 36.0);
        let mut back = false;
        if self.mode == Mode::Launcher {
            pen.symbol(slot, "magnifyingglass", ICON, ink::LABEL_2);
        } else {
            let area = pen.cover("back", slot);
            let over = f32::from(area.hovered());
            let over = pen.ui.animate_with("over back", over, motion::hover());
            let tone = ink::SECONDARY.mix(ink::PRIMARY, over);
            pen.symbol(slot, "chevron.left", ICON, tone);
            back = area.clicked();
        }
        let filter = self.draw_filter(ui);
        let end = filter.map_or(wide - 16.0, |(x, _)| x - 8.0);
        let pen = &mut Pen {
            ui,
            ink: &mut self.ink,
        };
        let (x, y) = FIELD;
        let field = rect(x, y, end - x, FIELD_HIGH);
        let caret = self.browse.query.show(pen, field, prompt, active, 20.0);
        let caret = match &mut self.menu {
            Some(menu) => menu.caret(),
            None => rect(caret, field.y, 2.0, field.h),
        };
        // What takes the keyboard, and tells an input method where to open.
        let keys = pen.ui.stack().absolute().left(0).top(0).children(|ui| {
            let keys = ui.canvas(SIZE.0, TOP).ime().pointer_events_none();
            keys.paint(|p| p.ime_caret(caret))
        });
        if !keys.focused() {
            pen.ui.focus(&keys);
        }
        let pressed = pen.ui.pointer().filter(|_| active && pen.ui.input().pressed);
        let button = filter.map_or(wide - 16.0, |(x, _)| x);
        if pressed.is_some_and(|at| self.holds(at, end..button, wide)) {
            self.inbox.after(|| {
                mac::panel_drag();
                Event::Dropped
            });
        }
        if filter.is_some_and(|(_, clicked)| clicked) {
            self.open_filter();
        }
        back
    }

    /// Whether a press there takes hold of the window: beside what the header has, or on it where
    /// that is not to be pressed. `gap` is between the field and the button of the filter.
    fn holds(&self, (x, y): (f32, f32), gap: Range<f32>, wide: f32) -> bool {
        let header = match x {
            16.0..38.0 => self.mode == Mode::Launcher,
            50.0.. if x < gap.start => self.browse.query.vacant(),
            _ => x < gap.end || x >= wide - 16.0,
        };
        let free = y < 10.0 || y < 46.0 && header;
        free && x < wide && self.core.store.on("draggable", false)
    }

    /// The buttons on glass at the lower edge; gives what was clicked.
    fn draw_bar(&mut self, ui: &mut Ui<'_>, dim: f32) -> Option<Clicked> {
        const Y: f32 = SIZE.1 - 8.0 - BUTTON;
        let (screen, core, browse) = self.screen();
        let verb = screen.acts(core, browse).then(|| screen.verb(core, browse));
        let menu = screen.has_menu(core, browse);
        let pen = &mut Pen {
            ui,
            ink: &mut self.ink,
        };
        let mut clicked = None;
        let place = rect(8.0, Y, BUTTON, BUTTON);
        let area = pen.cover("app", place);
        if area.clicked() {
            clicked = Some(Clicked::App);
        }
        let hovered = area.hovered();
        self.circle.show(pen.ink, place, BUTTON / 2.0, Circle { hovered, dim });

        let Some(verb) = verb else {
            self.capsule.hide();
            return clicked;
        };
        let width = VERB + pen.ink.text(&verb, BAR, 0.0, ink::PRIMARY).width;
        let more = ACTIONS + pen.ink.text(t("Actions"), BAR, 0.0, ink::SECONDARY).width;
        let more = if menu { more } else { -BETWEEN };
        let whole = PAD + width + BETWEEN + more + PAD;
        let place = rect(SIZE.0 - 8.0 - whole, Y, whole, BUTTON);
        pen.cover("capsule", place);
        let run = pen.cover("run", rect(place.x + PAD, Y + PAD, width, PILL));
        let x = place.x + PAD + width + BETWEEN;
        let actions = menu.then(|| pen.cover("actions", rect(x, Y + PAD, more, PILL)));
        let hovered = [run.hovered(), actions.is_some_and(|actions| actions.hovered())];
        let view = Capsule {
            verb,
            width,
            whole,
            menu,
            hovered,
            dim,
        };
        self.capsule.show(pen.ink, place, BUTTON / 2.0, view);
        if run.clicked() {
            clicked = Some(Clicked::Run);
        } else if actions.is_some_and(|actions| actions.clicked()) {
            clicked = Some(Clicked::Actions);
        }
        clicked
    }

    /// The menu over it all: a press beside it closes it and does nothing else.
    fn draw_menu(&mut self, ui: &mut Ui<'_>) {
        let Some(menu) = &mut self.menu else {
            self.sheet.hide();
            return;
        };
        let pen = &mut Pen {
            ui,
            ink: &mut self.ink,
        };
        let beside = pen.cover("beside", rect(0.0, 0.0, SIZE.0, SIZE.1));
        let picked = menu.point(pen, &self.browse.hover);
        if pen.struck(&beside) || beside.secondary_clicked() {
            self.sheet.hide();
            self.close_menu();
            ui.request_repaint();
            return;
        }
        self.sheet.show(pen.ink, menu.place(), menu::RADIUS, menu.view());
        if let Some(pick) = picked {
            self.picked(ui, pick);
            ui.request_repaint();
        }
    }

    /// Shows the caret of the field that has the keyboard: the menu's, else the search field's, which
    /// is dim with the rest once a dialog is over it.
    fn show_caret(&self, asks: bool, dim: f32) {
        let ink = &self.ink;
        match &self.menu {
            _ if asks => mac::caret(0, None, 0.0),
            Some(menu) => mac::caret(SHEET, menu.bar(ink), 0.0),
            None => {
                let mut caret = self.browse.query.bar(ink, FIELD, FIELD_HIGH);
                if let Some(Caret { color, .. }) = &mut caret {
                    *color = ink::dimmed(*color, dim);
                }
                mac::caret(0, caret, 0.0);
            }
        }
    }
}

impl App for Palette {
    fn update(&mut self, app: &mut AppControl<'_>) {
        if !self.started {
            self.started = true;
            self.start(app.waker());
            if !self.core.store.path(welcome::SEEN).exists() {
                self.open_guide();
            } else if self.show {
                self.come(Mode::Launcher, app);
            }
        }
        while let Some(event) = self.inbox.next() {
            self.event(event, app);
        }
        self.tell();
    }

    fn shows(&mut self, _: Window) -> bool {
        own_text::early_end();
        mac::flush();
        mac::panel_show();
        // An app that is new since the last time tells of itself in a moment.
        if self.mode == Mode::Launcher {
            items::scan(&self.core.store);
        }
        true
    }

    fn ui(&mut self, ui: &mut Ui<'_>) {
        mac::together();
        self.ink.next_frame();
        own_text::share_fonts(ui.font_system());
        self.browse.hover.moved(ui.pointer());
        if self.looks != self.ink.looks {
            self.looks = self.ink.looks;
            ui.set_theme(motion::theme(self.ink.moves));
        }
        self.input(ui);
        self.fresh_screen();

        let asks = self.dialog.is_open();
        let dim = ui.animate_with("dim", f32::from(asks), motion::dim(asks));
        let folded = self.folded();
        let height = if folded { compact::HIGH } else { SIZE.1 };
        if self.height != height {
            self.height = height;
            mac::panel_height(height);
        }
        if folded {
            self.circle.hide();
            self.capsule.hide();
            let (wide, clicked) = self.draw_folded(ui);
            self.draw_header(ui, wide);
            if let Some(at) = clicked {
                self.run_button(ui, at);
            }
        } else {
            self.compact.hide();
            let (screen, core, browse) =
                (self.screens.get(self.mode), &mut self.core, &mut self.browse);
            browse.list.live = self.menu.is_none();
            let pen = &mut Pen {
                ui,
                ink: &mut self.ink,
            };
            let asked = screen.draw(pen, core, browse);
            if let Some(act) = asked {
                self.perform(ui, act);
            }
            if self.draw_header(ui, SIZE.0) && !self.go_back() {
                self.hide(ui, true);
            }
            match self.draw_bar(ui, dim) {
                Some(Clicked::App) => self.open_app(),
                Some(Clicked::Actions) => self.open_actions(),
                Some(Clicked::Run) => {
                    self.perform(ui, Act::Run);
                }
                None => {}
            }
        }
        self.draw_menu(ui);
        if dim > 0.0 {
            let ink = &mut self.ink;
            Pen { ui, ink }.fill(rect(0.0, 0.0, SIZE.0, self.height), 0.0, ink::DIM.fade(dim));
        }
        self.show_caret(asks, dim);
        self.tell();
    }
}
