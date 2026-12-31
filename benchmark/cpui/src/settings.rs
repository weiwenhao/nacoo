//! The window with the settings, which is a process of its own: the sidebar with its search, the
//! way back and forward, and a page.

mod catalog;
mod entries;
mod form;
mod pages;
mod recorder;

use std::rc::Rc;
use std::time::{Duration, Instant};

use cpui::{App, AppControl, Key, KeyCode, Options, Shortcut, Ui, Waker, Window};

use self::catalog::Entry;
use self::form::{BAR, CROSS, SIDE, Sheet};
use self::pages::{Ask, Desk, Place};
use crate::dialog::{Answer, Dialog, More, Question, Style};
use crate::field;
use crate::glass::{Glass, Pane, View};
use crate::inbox::Inbox;
use crate::ink::{self, Ink, Lines, Tint, Tone, half};
use crate::items::{self, Items};
use crate::list::List;
use crate::motion;
use crate::mac::{self, Event, Font};
use crate::own_text;
use crate::parts::ROW;
use crate::pen::{Pen, rect};
use crate::store::Store;
use crate::words::{self, t};

const TITLE: &str = "Nacoo";
const SIZE: (f32, f32) = (900.0, 700.0);

/// A page of the settings.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Page {
    General,
    Permissions,
    Applications,
    SystemSettings,
    SystemActions,
    Commands,
    Fallbacks,
    Clipboard,
    FileSearch,
    Emoji,
    About,
}

struct Known {
    /// What links and `--settings` call it.
    id: &'static str,
    name: &'static str,
    tile: (&'static str, Tint),
    /// The part of the sidebar it is in.
    group: &'static str,
}

const GENERAL: &str = "General";
const LAUNCHER: &str = "Launcher";
const FEATURES: &str = "Features";
const ADVANCED: &str = "Advanced";

impl Page {
    /// In the order of the sidebar.
    const ALL: [Page; 11] = [
        Page::General,
        Page::Permissions,
        Page::Applications,
        Page::SystemSettings,
        Page::SystemActions,
        Page::Commands,
        Page::Fallbacks,
        Page::Clipboard,
        Page::FileSearch,
        Page::Emoji,
        Page::About,
    ];

    fn known(self) -> Known {
        let (id, name, symbol, tint, group) = match self {
            Page::General => ("general", "General", "switch.2", Tint::Gray, GENERAL),
            Page::Permissions => {
                ("permissions", "Permissions", "lock.shield.fill", Tint::Blue, GENERAL)
            }
            Page::Applications => {
                ("applications", "Applications", "square.grid.2x2.fill", Tint::Cyan, LAUNCHER)
            }
            Page::SystemSettings => {
                ("system-settings", "System Settings", "gearshape.fill", Tint::Gray, LAUNCHER)
            }
            Page::SystemActions => {
                ("system-actions", "System Actions", "bolt.fill", Tint::Orange, LAUNCHER)
            }
            Page::Commands => {
                ("commands", "Commands", "terminal.fill", Tint::Graphite, LAUNCHER)
            }
            Page::Fallbacks => {
                ("fallbacks", "Fallbacks", "arrow.turn.down.right", Tint::Gray, LAUNCHER)
            }
            Page::Clipboard => {
                ("clipboard", "Clipboard", "list.clipboard.fill", Tint::Indigo, FEATURES)
            }
            Page::FileSearch => {
                ("file-search", "File Search", "doc.text.magnifyingglass", Tint::Blue, FEATURES)
            }
            Page::Emoji => {
                ("emoji", "Emoji & Symbols", "face.smiling.inverse", Tint::Orange, FEATURES)
            }
            Page::About => ("about", "About", "info.circle.fill", Tint::Gray, ADVANCED),
        };
        Known {
            id,
            name,
            tile: (symbol, tint),
            group,
        }
    }

    pub fn id(self) -> &'static str {
        self.known().id
    }

    pub fn find(id: &str) -> Option<Page> {
        Page::ALL.into_iter().find(|page| page.id() == id)
    }

    /// What tells the settings that are open already to show this page.
    pub fn call(self) -> String {
        format!("{CALL}{}", self.id())
    }

    fn name(self) -> &'static str {
        self.known().name
    }

    fn title(self) -> &'static str {
        t(self.name())
    }

    fn tile(self) -> (&'static str, Tint) {
        self.known().tile
    }

    /// Whether it shows what the system allows, which can change while one looks at it.
    fn watches(self) -> bool {
        matches!(self, Page::Permissions | Page::FileSearch)
    }

    /// The one so many places further in the sidebar.
    fn beside(self, by: isize) -> Option<Page> {
        let at = Page::ALL.iter().position(|&page| page == self)?;
        Page::ALL.get(at.checked_add_signed(by)?).copied()
    }
}

const CALL: &str = "page:";

/// What was looked for in the search, and what it found.
struct Search {
    /// All there is to find, made when it is first looked for.
    all: Vec<Entry>,
    query: String,
    hits: Vec<usize>,
    /// The hit that was chosen.
    chosen: Option<usize>,
}

/// A window's title and the live arrows beside it, and one that leads nowhere.
const BRIGHT: Tone = Tone::ink(0.90, 0.70); // drawn by the system: what is in a toolbar
const DEAD: Tone = Tone::ink(0.29, 0.25); // drawn by the system: a button of a toolbar that is off
const RULE: Tone = Tone::ink(0.09, 0.05); // drawn by the system: the line in a group of such buttons
const WELL: Tone = Tone::ink(0.09, 0.07); // drawn by the system: the search field of a sidebar
const PROMPT: Tone = Tone::ink(0.50, 0.50); // drawn by the system: what an empty one says
const GROUP: Tone = Tone::ink(0.28, 0.31); // drawn by the system: a title in a sidebar
const NAME: Tone = Tone::ink(0.95, 1.0); // drawn by the system: a line of a sidebar
const PALE: Tone = Tone::one(0xbfff_ffff); // drawn by the system: secondary text on the chosen line

/// The rows of the sidebar and what stands over them.
const HEADER: f32 = 32.0;
const LINE: f32 = 32.0;
const HIT: f32 = 39.0;
/// The part of the sidebar in which they pass. The first header begins a little above it.
const LIST: (f32, f32) = (8.0, 89.0);
const CUT: f32 = 4.0;
/// Rows that pass under the bar dissolve over the 12 points above this.
const DISSOLVED: f32 = 50.0;

struct Settings {
    ink: Ink,
    items: Items,
    desk: Desk,
    sheet: Sheet,
    page: Page,
    back: Vec<Page>,
    forward: Vec<Page>,
    side: List,
    search: Option<Search>,
    nav: Glass<Nav>,
    dialog: Dialog,
    asking: Option<Ask>,
    inbox: Rc<Inbox>,
    /// The settings this window is made for: their version and their language.
    applied: (u32, String),
    /// The looks of `ink` the engine's theme was last set for.
    looks: u32,
    started: bool,
}

/// Shows the settings, `page` first, until the window is closed.
pub fn run(page: Page) -> Result<(), cpui::Error> {
    let options = Options::new(TITLE).size(SIZE.0, SIZE.1).transparent(true).visible(false);
    let options = options.fonts(own_text::font_set());
    let inbox = Rc::<Inbox>::default();
    let store = Store::open();
    words::set_language(store.get("language"));
    let mut items = Items::with_everything();
    // First of all, as in `palette::run`.
    if items::scan(&store) {
        items.build(&store);
    }
    let settings = Settings {
        ink: Ink::default(),
        items,
        applied: (store.version, store.get("language").to_owned()),
        looks: 0,
        desk: Desk::new(store, Rc::clone(&inbox)),
        sheet: Sheet::default(),
        page,
        back: Vec::new(),
        forward: Vec::new(),
        side: List::under((0.0, 0.0)),
        search: None,
        nav: Glass::new(Pane::Slot(0)),
        dialog: Dialog::default(),
        asking: None,
        inbox,
        started: false,
    };
    cpui::run(options.theme(motion::theme(true)), settings)
}

/// What the settings ask before they do it.
fn question(ask: Ask) -> Question {
    let (symbol, title, message, yes) = match ask {
        Ask::Ranking => (
            "arrow.counterclockwise",
            t("Reset learned launcher ranking?"),
            t("Nacoo will relearn your preferred results as you use the launcher."),
            t("Reset Ranking"),
        ),
        Ask::History => (
            "doc.on.doc",
            t("Clear clipboard history?"),
            t("This can't be undone."),
            t("Clear History"),
        ),
    };
    Question {
        symbol,
        title: title.into(),
        message: message.into(),
        yes,
        no: t("Cancel"),
        style: Style::Grave,
        more: More::Nothing,
    }
}

impl Settings {
    fn start(&mut self, waker: Waker) {
        mac::app(mac::Role::Settings);
        assert!(mac::window(TITLE, SIZE, SIDE - LIST.0), "the engine has opened its window");
        self.look();
        self.turn();
        self.inbox.listen(waker);
    }

    fn look(&mut self) {
        let store = &self.desk.store;
        mac::look(store.num("look", 0));
        let moves = store.on("motion", true);
        mac::motion(moves);
        self.ink.look(moves);
    }

    /// Goes by the settings as they are now, whichever process changed them.
    fn apply(&mut self) {
        let store = &self.desk.store;
        if self.applied.0 == store.version {
            return;
        }
        self.applied.0 = store.version;
        let language = store.get("language");
        if self.applied.1 != language {
            language.clone_into(&mut self.applied.1);
            words::set_language(language);
            self.items.build(store);
            self.search = None;
            mac::window_name(self.page.title());
        }
        self.items.settle(&self.desk.store);
        self.look();
    }

    fn event(&mut self, event: Event, app: &mut AppControl<'_>) {
        match event {
            Event::Apps => self.items.build(&self.desk.store),
            Event::Look => self.look(),
            Event::Key(code, mods) => {
                let desk = &mut self.desk;
                desk.recorder.press(&mut desk.store, &self.items, code, mods);
            }
            Event::Press(press) => {
                let answer = self.dialog.press(&mut self.ink, press);
                self.answered(answer);
            }
            Event::Point(what, at) => {
                let answer = self.dialog.point(&mut self.ink, what, at);
                self.answered(answer);
            }
            Event::Tick => self.dialog.go_on(&mut self.ink),
            Event::Chosen(line) => self.desk.chosen(line),
            Event::Files(paths) => self.desk.files(&paths, &self.items),
            Event::Told(what) => match &*what {
                "settings" => self.desk.store.read(),
                "indexed" => self.desk.walked(true),
                "unindexed" => self.desk.walked(false),
                "quit" => app.quit(),
                what => {
                    let number = |of: &str| what.strip_prefix(of)?.parse().ok();
                    if let Some(count) = number("items:") {
                        self.desk.counted(count);
                    } else if let Some(count) = number("seen:") {
                        self.desk.seen(count);
                    } else if let Some(page) = what.strip_prefix(CALL).and_then(Page::find) {
                        self.visit(page);
                        mac::panel_show();
                    }
                }
            },
            _ => {}
        }
    }

    // --- dialogs ------------------------------------------------------------------------------

    fn answered(&mut self, answer: Option<Answer>) {
        let Some(answer) = answer else {
            return;
        };
        match (self.asking.take(), answer) {
            (Some(Ask::Ranking), Answer::Yes(_)) => {
                self.desk.usage.forget_all();
                mac::tell("forget");
            }
            (Some(Ask::History), Answer::Yes(_)) => mac::tell("clear"),
            _ => {}
        }
    }

    // --- from page to page --------------------------------------------------------------------

    /// Shows what `page` is now.
    fn turn(&mut self) {
        self.sheet.turn();
        self.desk.leave();
        self.desk.recorder.stop();
        self.desk.filter.set("");
        self.desk.arrive(self.page);
        mac::window_name(self.page.title());
    }

    fn visit(&mut self, page: Page) {
        if page != self.page {
            self.back.push(std::mem::replace(&mut self.page, page));
            self.forward.clear();
            self.turn();
        }
    }

    fn go_back(&mut self) {
        if let Some(page) = self.back.pop() {
            self.forward.push(std::mem::replace(&mut self.page, page));
            self.turn();
        }
    }

    fn go_forward(&mut self) {
        if let Some(page) = self.forward.pop() {
            self.back.push(std::mem::replace(&mut self.page, page));
            self.turn();
        }
    }

    // --- the search ---------------------------------------------------------------------------

    fn searches(&self) -> bool {
        !self.desk.search.blank()
    }

    /// Looks for what is typed, unless it was the last that was looked for.
    fn find(&mut self) {
        if !self.searches() {
            return;
        }
        let search = self.search.get_or_insert_with(|| Search {
            all: catalog::all(),
            query: String::new(),
            hits: Vec::new(),
            chosen: None,
        });
        let query = self.desk.search.text();
        if search.query != query {
            query.clone_into(&mut search.query);
            search.hits = catalog::search(&search.all, query);
            search.chosen = None;
            self.side.to_top();
        }
    }

    /// Goes to where the hit `at` leads.
    fn choose(&mut self, at: usize) {
        let Some(search) = &mut self.search else {
            return;
        };
        let Some(entry) = search.hits.get(at).map(|&at| &search.all[at]) else {
            return;
        };
        let (page, goal) = (entry.page, entry.goal);
        search.chosen = Some(at);
        let top = HEADER - CUT + HIT * at as f32;
        self.side.reveal(top, top + HIT);
        self.visit(page);
        if let Some(goal) = goal {
            self.sheet.seek(goal);
        }
    }

    // --- keys ---------------------------------------------------------------------------------

    fn escape(&mut self) {
        match self.desk.typing {
            // Leaves the alias as it was.
            Some(Place::Alias(_)) => self.desk.typing = None,
            Some(Place::Search) | None => self.desk.search.set(""),
            Some(_) => {}
        }
        self.desk.leave();
    }

    /// ↑ and ↓ walk through the pages, or through what was found.
    fn step(&mut self, by: isize) {
        if self.searches() {
            self.desk.leave();
            let chosen = self.search.as_ref().and_then(|search| search.chosen);
            let next = chosen.map_or(Some(0), |at| at.checked_add_signed(by));
            if let Some(next) = next {
                self.choose(next);
            }
        } else if let Some(page) = self.page.beside(by) {
            self.visit(page);
        }
    }

    fn key(&mut self, ui: &mut Ui<'_>, shortcut: Shortcut) {
        let Shortcut { mods, key } = shortcut;
        let only_cmd = mods.cmd && !mods.ctrl && !mods.alt && !mods.shift;
        let free = matches!(self.desk.typing, None | Some(Place::Search));
        match key {
            KeyCode::Char('f') if only_cmd => {
                self.desk.enter(Place::Search);
                self.desk.search.select_all();
            }
            KeyCode::Char('w' | 'q') if only_cmd => ui.quit(),
            KeyCode::Named(Key::Escape) => self.escape(),
            KeyCode::Named(Key::Enter) => self.desk.returned(),
            KeyCode::Named(Key::Up) if free => self.step(-1),
            KeyCode::Named(Key::Down) if free => self.step(1),
            _ => {
                if let Some(field) = self.desk.typed() {
                    field.key(shortcut);
                }
            }
        }
    }

    /// Takes what the keyboard did.
    fn input(&mut self, ui: &mut Ui<'_>) {
        if self.dialog.is_open() || self.desk.recorder.records() {
            return;
        }
        let input = ui.input();
        let (text, shortcuts) = (field::clean(&input.text), input.shortcuts.clone());
        if let Some(field) = self.desk.typed() {
            if field.compose(&input.preedit, input.preedit_cursor) {
                return;
            }
            if !text.is_empty() {
                field.insert(&text);
            }
        }
        for shortcut in shortcuts {
            if !field::types(shortcut) {
                self.key(ui, shortcut);
            }
        }
    }

    // --- drawing ------------------------------------------------------------------------------

    /// The bar over the page: the way back and forward, and the page's title. Rows fade where they
    /// pass under it.
    fn draw_bar(&mut self, ui: &mut Ui<'_>) {
        const TITLE: Font = Font::new(15.0, 700);
        const FROM: f32 = SIDE + 10.0;
        let (w, _) = ui.window_size();
        let ink = &mut self.ink;
        let pen = &mut Pen { ui, ink };
        if self.sheet.offset() > 0.0 {
            pen.paint(rect(FROM, 0.0, w - FROM, BAR), |p| {
                p.dissolve(rect(0.0, 0.0, w - FROM, DISSOLVED - 12.0), 0.0, 0.0);
                p.dissolve(rect(0.0, DISSOLVED - 12.0, w - FROM, 12.0), 0.0, 1.0);
            });
        }
        // Keeps the rows that pass below from feeling the pointer.
        pen.cover("bar", rect(SIDE, 0.0, w - SIDE, BAR));
        pen.cut(333.0, 16.5, w - 353.0, self.page.title(), TITLE, BRIGHT);
        let place = rect(248.0, 8.0, 73.0, 36.0);
        let nav = Nav {
            back: !self.back.is_empty(),
            forward: !self.forward.is_empty(),
        };
        self.nav.show(pen.ink, place, 18.0, nav);
        let part = |left: f32| rect(left, place.y, place.w / 2.0, place.h);
        let back = pen.cover("back", part(place.x)).clicked();
        let forward = pen.cover("forward", part(place.x + place.w / 2.0)).clicked();
        if back {
            self.go_back();
        }
        if forward {
            self.go_forward();
        }
    }

    fn draw_search(&mut self, ui: &mut Ui<'_>) {
        const FIELD: (f32, f32) = (18.0, 61.0);
        let (x, y) = FIELD;
        let ink = &mut self.ink;
        let pen = &mut Pen { ui, ink };
        let field = rect(x, y, 212.0, 28.0);
        pen.fill(field, 14.0, WELL);
        let desk = &mut self.desk;
        if desk.typing == Some(Place::Search) {
            pen.border(field.inset(-3.0, -3.0), 17.0, 3.5, pen.ink.accents.focus);
        }
        pen.symbol(rect(x + 5.5, y + 4.0, 20.0, 20.0), "magnifyingglass", ROW, ink::LABEL_2);
        let text = rect(x + 28.0, y + 6.0, 160.0, 16.0);
        if desk.search.text().is_empty() {
            pen.text(text.x, text.y, t("Search"), ROW, PROMPT);
        }
        let area = pen.cover("search", rect(x, y, 188.0, 28.0));
        if let Some(caret) = desk.show_field(pen, &area, &Place::Search, text, ROW.size) {
            desk.caret = rect(caret, text.y, 1.0, text.h);
        }
        if !desk.search.text().is_empty() {
            let cross = rect(x + 188.5, y + 4.5, 20.0, 20.0);
            pen.symbol(cross, CROSS, ROW, ink::LABEL_2);
            if pen.cover("clear", cross).clicked() {
                desk.search.set("");
                desk.enter(Place::Search);
                desk.struck = true;
            }
        }
    }

    fn draw_pages(&mut self, ui: &mut Ui<'_>) {
        let mut chosen = None;
        let keys = self.desk.typing.is_none() && ui.window_focused();
        let (now, ink) = (self.page, &mut self.ink);
        let pen = &mut Pen { ui, ink };
        let (_, h) = pen.ui.window_size();
        let groups = 1 + Page::ALL.windows(2).filter(|two| group(two[0]) != group(two[1])).count();
        let content = HEADER * groups as f32 + LINE * Page::ALL.len() as f32 + 8.0 - CUT;
        self.side.show(pen, place(h), content, |pen, _| {
            let mut y = -CUT;
            let mut last = "";
            for page in Page::ALL {
                if group(page) != last {
                    last = group(page);
                    draw_header(pen, y, t(last));
                    y += HEADER;
                }
                let line = Line {
                    y,
                    h: LINE,
                    chosen: page == now,
                    keys,
                    tile: page.tile(),
                };
                if line.draw(pen, page.title(), "") {
                    chosen = Some(page);
                }
                y += LINE;
            }
        });
        if let Some(page) = chosen {
            self.visit(page);
        }
    }

    fn draw_hits(&mut self, ui: &mut Ui<'_>) {
        let Some(search) = &self.search else {
            return;
        };
        let keys = self.desk.typing.is_none() && ui.window_focused();
        let ink = &mut self.ink;
        let pen = &mut Pen { ui, ink };
        let (_, h) = pen.ui.window_size();
        if search.hits.is_empty() {
            return draw_nothing(pen, h, search.query.trim());
        }
        let mut chosen = None;
        let content = HEADER + HIT * search.hits.len() as f32 + 8.0 - CUT;
        self.side.show(pen, place(h), content, |pen, shown| {
            draw_header(pen, -CUT, t("Results"));
            for (at, &hit) in search.hits.iter().enumerate() {
                let line = Line {
                    y: HEADER - CUT + HIT * at as f32,
                    h: HIT,
                    chosen: search.chosen == Some(at),
                    keys,
                    tile: search.all[hit].page.tile(),
                };
                if line.y < shown.end && line.y + HIT > shown.start {
                    let entry = &search.all[hit];
                    if line.draw(pen, entry.title, &entry.crumb) {
                        chosen = Some(at);
                    }
                }
            }
        });
        if let Some(at) = chosen {
            self.desk.leave();
            self.choose(at);
        }
    }

    /// Takes the keyboard for the field that is typed in, and tells the input method where to open.
    fn listen(&mut self, ui: &mut Ui<'_>) {
        let caret = self.desk.caret;
        if self.desk.typed().is_none() {
            return;
        }
        let (w, h) = ui.window_size();
        let keys = ui.stack().absolute().left(0).top(0).children(|ui| {
            ui.canvas(w, h).ime().pointer_events_none().paint(|p| p.ime_caret(caret))
        });
        if !keys.focused() {
            ui.focus(&keys);
            // It takes text from the next frame on.
            ui.request_repaint();
        }
    }
}

/// Where the lines of the sidebar are.
fn place(h: f32) -> cpui::Rect {
    rect(LIST.0, LIST.1, SIDE - LIST.0, h - LIST.0 - LIST.1)
}

fn group(page: Page) -> &'static str {
    page.known().group
}

fn draw_header(pen: &mut Pen<'_, '_>, y: f32, name: &str) {
    const FONT: Font = Font::new(11.0, 600);
    pen.text(22.0 - LIST.0, y + 15.5, name, FONT, GROUP);
}

/// A line of the sidebar.
struct Line {
    y: f32,
    h: f32,
    chosen: bool,
    /// The sidebar has the keyboard.
    keys: bool,
    tile: (&'static str, Tint),
}

impl Line {
    /// Draws it with its name, over `more` if there is any; gives whether it was pressed.
    fn draw(&self, pen: &mut Pen<'_, '_>, name: &str, more: &str) -> bool {
        const CRUMB: Font = Font::new(10.0, 400).with(mac::MIDDLE);
        const TILE: f32 = 20.0;
        const WIDE: f32 = 172.0;
        let Line { y, h, chosen, keys, tile } = *self;
        let r = rect(18.0 - LIST.0, y, 212.0, h);
        let area = pen.cover((y as i32, "line"), r);
        if chosen {
            let accents = pen.ink.accents;
            pen.fill(r, 8.0, if keys { accents.chosen } else { accents.resting });
        }
        let (tone, second) = if chosen && keys {
            (ink::WHITE, PALE)
        } else {
            (NAME, ink::LABEL_2)
        };
        let pic = pen.ink.square(tile.0, tile.1, TILE);
        pen.put(&pic, 24.0 - LIST.0, half(y + (h - TILE) / 2.0));
        let x = 52.0 - LIST.0;
        if more.is_empty() {
            pen.cut(x, y + 7.5, WIDE, name, ROW, tone);
        } else {
            pen.cut(x, y + 4.0, WIDE, name, ROW, tone);
            pen.cut(x, y + 22.0, WIDE, more, CRUMB, second);
        }
        pen.struck(&area)
    }
}

/// What the system says when a search found nothing, in English and in Chinese.
const NOTHING: [(&str, &str); 2] = [
    ("No Results for “%@”", "未找到“%@”的相关结果"),
    ("Check the spelling or try a new search.", "检查拼写或尝试新搜索词。"),
];

/// `ContentUnavailableView.search`, whose places and sizes are the system's.
fn draw_nothing(pen: &mut Pen<'_, '_>, h: f32, query: &str) {
    const LENS: Font = Font::new(36.0, 400);
    const TITLE: Font = Font::new(26.0, 700).with(mac::CENTER);
    const LEFT: f32 = LIST.0 + 32.0;
    let [title, more] = NOTHING.map(|(en, zh)| if words::chinese() { zh } else { en });
    let shape = |leading| Lines {
        width: SIDE - 32.0 - LEFT,
        most: 0,
        leading,
    };
    let title = words::fill(title, &[query]);
    let title = pen.ink.paragraph(&title, TITLE, shape(32.0), ink::LABEL_2);
    let more = pen.ink.paragraph(more, ROW.with(mac::CENTER), shape(16.0), ink::LABEL_2);
    let y = half((h + 2.0 - title.height - more.height) / 2.0);
    pen.symbol(rect(LEFT, y, shape(0.0).width, 43.0), "magnifyingglass", LENS, ink::LABEL_3);
    pen.put(&title, LEFT, y + 63.5);
    pen.put(&more, LEFT, y + 74.5 + title.height);
}

/// The two buttons on glass over the page.
#[derive(PartialEq)]
struct Nav {
    back: bool,
    forward: bool,
}

impl View for Nav {
    fn draw(&self, pen: &mut Pen<'_, '_>) {
        const ARROW: Font = Font::new(17.0, 400);
        let tone = |live| if live { BRIGHT } else { DEAD };
        let part = |left: f32| rect(left, 5.5, 24.0, 24.0);
        pen.symbol(part(7.5), "chevron.backward", ARROW, tone(self.back));
        pen.symbol(part(41.5), "chevron.forward", ARROW, tone(self.forward));
        pen.fill(rect(36.0, 8.0, 1.0, 20.0), 0.0, RULE);
    }
}

impl App for Settings {
    fn update(&mut self, app: &mut AppControl<'_>) {
        if !self.started {
            self.started = true;
            self.start(app.waker());
            app.show_window(Window::MAIN);
        }
        while let Some(event) = self.inbox.next() {
            self.event(event, app);
        }
        if self.dialog.moves() {
            self.inbox.tick(Instant::now() + motion::FRAME);
        }
        self.apply();
    }

    fn shows(&mut self, _: Window) -> bool {
        mac::flush();
        false
    }

    fn ui(&mut self, ui: &mut Ui<'_>) {
        const LOOKS_EVERY: Duration = Duration::from_secs(1);
        mac::together();
        self.ink.next_frame();
        own_text::share_fonts(ui.font_system());
        if self.looks != self.ink.looks {
            self.looks = self.ink.looks;
            ui.set_theme(motion::theme(self.ink.moves));
        }
        self.input(ui);
        self.find();
        if !ui.window_focused() {
            self.desk.recorder.stop();
        }
        if self.page.watches() {
            if self.desk.look() {
                mac::tell("allowed");
            }
            ui.request_repaint_after(LOOKS_EVERY);
        }
        if self.page == Page::FileSearch
            && let Some(soon) = self.desk.count()
        {
            ui.request_repaint_after(soon);
        }

        self.desk.struck = false;
        if let Some(field) = self.desk.typed() {
            field.out_of_sight(); // of the page, maybe
        }
        let was = self.sheet.offset();
        let (desk, items, page) = (&mut self.desk, &self.items, self.page);
        let ink = &mut self.ink;
        self.sheet.show(&mut Pen { ui, ink }, |form| desk.page(form, items, page));
        if self.sheet.offset() != was {
            self.desk.recorder.stop();
        }
        if self.searches() { self.draw_hits(ui) } else { self.draw_pages(ui) }
        self.draw_search(ui);
        self.draw_bar(ui);
        if ui.input().pressed && !self.desk.struck {
            self.desk.leave();
        }
        let ink = &mut self.ink;
        self.desk.recorder.show(&mut Pen { ui, ink });
        self.listen(ui);

        if let Some(ask) = self.desk.ask.take() {
            self.dialog.ask(&mut self.ink, question(ask));
            self.asking = Some(ask);
        }
        if self.dialog.is_open() {
            let (w, h) = ui.window_size();
            let ink = &mut self.ink;
            Pen { ui, ink }.cover("dialog", rect(0.0, 0.0, w, h));
            mac::caret(0, None, 0.0);
        } else {
            mac::caret(0, self.desk.bar(&self.ink), DISSOLVED);
        }
        if self.applied.0 != self.desk.store.version {
            self.apply();
            ui.request_repaint();
        }
    }
}
