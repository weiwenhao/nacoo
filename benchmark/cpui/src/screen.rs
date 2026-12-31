//! What the palette asks of the screens it can show, and what they share.

use std::borrow::Cow;
use std::sync::LazyLock;

use cpui::{Bitmap, Rect};

use crate::card::Card;
use crate::clips::History;
use crate::dialog::Question;
use crate::field::Field;
use crate::finder::Finder;
use crate::hud::{Message, Mood};
use crate::items::{Items, Own};
use crate::list::List;
use crate::menu::Menu;
use crate::mac;
use crate::pen::{Pen, contains};
use crate::settings::Page;
use crate::store::Store;
use crate::sums::Sums;
use crate::usage::Usage;
use crate::words::{self, t, tf};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mode {
    Launcher,
    Clips,
    Emoji,
    Files,
    /// What was calculated before.
    Sums,
}

/// What a row can be asked to do, by keys or from its menu.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Act {
    Run,
    /// ⌘↵, ⌃⌘↵ and ⌥↵.
    Second,
    Third,
    /// ⇧⌘↵: a calculation with its answer.
    CopySum,
    Keep,
    /// Its menu.
    Menu,
    /// It was dropped on another program: the panel goes.
    Leave,
    Favorite,
    Up,
    Down,
    /// ⇧⌘C.
    Copy,
    Reset,
    Hide,
    Restart,
    Quit,
    ForceQuit,
    Configure,
    Edit,
    Pin,
    Show,
    Look,
    Open,
    CopyName,
    CopyPath,
    PasteFile,
    /// The system's menu to send it.
    Share,
    Delete,
    DeleteAll,
    /// Fewer and larger cells, more of them, and as many as usual.
    Bigger,
    Smaller,
    Actual,
    /// The favorite with this number, from 0.
    Slot(usize),
}

/// What is asked in a dialog.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Ask {
    /// The new text of the copy with this number.
    EditClip(u32),
    ClearClips,
    ClearSums,
    /// Whether to do a system action.
    Action(&'static Own),
    /// Whether to run the entry with this key, which a link names.
    Linked(Box<str>),
    /// Whether to open this pane of the privacy settings.
    Privacy(&'static str),
}

/// What the palette does after a row has done its part.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Then {
    Stay,
    Ask(Ask),
    /// Hides, and does a system action.
    Act(&'static Own),
    /// Hide, and make the app used before active again or not.
    Leave { back: bool },
    Enter(Mode),
    /// Another query, in the same screen.
    Put(String),
    /// Looks for the query with another screen.
    Search(Mode),
    /// The settings at a page.
    Settings(Page),
    /// Pastes the next copy of the history.
    PasteNext,
    Quit,
}

/// What the whole program knows.
pub struct Core {
    pub store: Store,
    pub items: Items,
    pub usage: Usage,
    pub clips: History,
    pub files: Finder,
    pub card: Card,
    pub sums: Sums,
    /// The paths of the apps that run.
    running: Vec<String>,
    /// The app a paste goes to: its name and path.
    pub target: Option<(String, String)>,
    /// To be shown as soon as it can.
    pub said: Option<Message>,
    /// The same, in a dialog.
    pub warned: Option<Question>,
}

impl Core {
    pub fn open() -> Core {
        let store = Store::open();
        words::set_language(store.get("language"));
        Core {
            items: Items::default(),
            usage: Usage::open(store.path("usage")),
            clips: History::new(&store),
            files: Finder::default(),
            card: Card::new(),
            sums: Sums::new(&store),
            running: Vec::new(),
            target: None,
            said: None,
            warned: None,
            store,
        }
    }

    /// Takes over what the other process wrote.
    pub fn reload(&mut self) {
        self.store.read();
        words::set_language(self.store.get("language"));
        self.items.build(&self.store);
        self.clips.watch(&self.store);
        self.files.apply(&self.store);
    }

    /// Has the calculator answer what is typed.
    pub fn ask(&mut self, query: &Field) {
        self.card.ask(&self.store, query.text());
    }

    /// Tells what did not work in a dialog, where nothing else is asked.
    pub fn warn(&mut self, question: Question) {
        self.warned = Some(question);
    }

    pub fn say(&mut self, text: impl Into<String>, mood: Mood) {
        self.said = Some(Message {
            text: text.into(),
            mood,
        });
    }

    /// "Paste to Safari", or only "Paste" when it goes to no app.
    pub fn paste_name(&self) -> Cow<'static, str> {
        match &self.target {
            Some((name, _)) => tf("Paste to %@", &[name]).into(),
            None => t("Paste").into(),
        }
    }

    /// The path of the app a paste goes to, for its icon.
    pub fn target_path(&self) -> Option<&str> {
        self.target.as_ref().map(|(_, path)| path.as_str())
    }

    pub fn look_running(&mut self) {
        self.running = mac::running().lines().map(str::to_owned).collect();
    }

    pub fn runs(&self, path: &str) -> bool {
        self.running.iter().any(|it| it == path)
    }
}

/// What every screen has.
#[derive(Default)]
pub struct Browse {
    pub query: Field,
    pub selection: usize,
    /// The query or the filter is another one, so the selection goes where the screen begins.
    pub fresh: bool,
    pub filter: usize,
    pub list: List,
    pub hover: Hover,
    /// How far the numbers of the favorites have come in, which they show while ⌘ is held.
    pub numbers: f32,
}

/// Rows light up under the pointer only once it has moved: not when they come to it as the
/// window opens, a key is pressed or the list scrolls.
#[derive(Default)]
pub struct Hover {
    pub armed: bool,
    rest: Option<(f32, f32)>,
}

impl Hover {
    /// So far it must move.
    const FAR: f32 = 3.0;

    pub fn disarm(&mut self, at: Option<(f32, f32)>) {
        self.armed = false;
        self.rest = at;
    }

    pub fn moved(&mut self, at: Option<(f32, f32)>) {
        let far = |((x, y), (rx, ry)): ((f32, f32), (f32, f32))| (x - rx).hypot(y - ry) > Self::FAR;
        self.armed |= at.zip(self.rest).is_none_or(far);
    }

    /// For a row at `r` of the window: has the engine tell when the pointer that rests in it
    /// moves far enough, as it otherwise tells only when it leaves the row.
    pub fn rest(&self, pen: &mut Pen<'_, '_>, r: Rect) {
        static CLEAR: LazyLock<Bitmap> =
            LazyLock::new(|| Bitmap::from_rgba(1, 1, vec![0; 4]).expect("one pixel"));
        if let Some((x, y)) = self.rest.filter(|&at| !self.armed && contains(r, at)) {
            let side = 2.0 * Self::FAR;
            let spot = pen.ui.image(&CLEAR).size(side, side).absolute();
            spot.left(x - r.x - Self::FAR).top(y - r.y - Self::FAR);
        }
    }
}

pub trait Screen {
    /// It comes up anew.
    fn opened(&mut self) {}

    /// Works its rows out again when something they come from has changed.
    fn update(&mut self, core: &mut Core, browse: &mut Browse);

    /// How many rows can be selected.
    fn count(&self) -> usize;

    /// Whether ↵ does something: with a row, or also without one.
    fn acts(&self, _: &Core, _: &Browse) -> bool {
        self.count() > 0
    }

    /// Whether the selected row has a menu.
    fn has_menu(&self, core: &Core, browse: &Browse) -> bool {
        self.count() > 0 && self.acts(core, browse)
    }

    /// The row that is selected when the rows are others.
    fn landing(&self, _: &Browse) -> usize {
        0
    }

    /// What its list can be narrowed to, all first: names and symbols; and how wide their menu is.
    fn filters(&self) -> (&'static [(&'static str, &'static str)], f32) {
        (&[], 0.0)
    }

    /// What ↵ does with the selected row.
    fn verb(&self, core: &Core, browse: &Browse) -> Cow<'static, str>;

    /// What else can be done with it.
    fn menu(&self, core: &Core, browse: &Browse) -> Menu;

    /// Moves the selection to the next row.
    fn step(&self, browse: &mut Browse, down: bool);

    /// Moves it within a row; false when these arrows are the search field's.
    fn step_across(&self, _: &mut Browse, _right: bool) -> bool {
        false
    }

    /// Scrolls so far that the selected row shows.
    fn reveal(&self, browse: &mut Browse);

    /// `None` when the selected row knows nothing of `act`.
    fn perform(&mut self, core: &mut Core, browse: &mut Browse, act: Act) -> Option<Then>;

    /// Draws what is between the header and the bottom bar, and gives what was asked of a row by
    /// the pointer, which is then the selected one.
    fn draw(&mut self, pen: &mut Pen<'_, '_>, core: &Core, browse: &mut Browse) -> Option<Act>;
}
