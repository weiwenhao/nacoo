//! What the launcher finds: apps, panes of System Settings, system actions and nacoo's own
//! commands.

use crate::ink::Tint;
use crate::mac;
use crate::store::{PART, Store};
use crate::words::t;

/// In the order their sections come.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    App,
    Pane,
    Action,
    Command,
}

impl Kind {
    pub const ALL: [Kind; 4] = [Kind::App, Kind::Pane, Kind::Action, Kind::Command];

    /// What Tinycast's sources call one and all of them.
    pub fn names(self) -> (&'static str, &'static str) {
        match self {
            Kind::App => ("Application", "Applications"),
            Kind::Pane => ("System Setting", "System Settings"),
            Kind::Action => ("System Action", "System Actions"),
            Kind::Command => ("Command", "Commands"),
        }
    }

    pub fn label(self) -> &'static str {
        t(self.names().0)
    }

    pub fn section(self) -> &'static str {
        t(self.names().1)
    }

    pub fn verb(self) -> &'static str {
        t(match self {
            Kind::App => "Open Application",
            Kind::Pane => "Open System Setting",
            Kind::Action => "Run System Action",
            Kind::Command => "Run Command",
        })
    }

    /// The setting that shows them.
    pub fn switch(self) -> &'static str {
        match self {
            Kind::App => "show.apps",
            Kind::Pane => "show.panes",
            Kind::Action => "show.actions",
            Kind::Command => "show.commands",
        }
    }
}

/// A text to look in: folded, in UTF-16, with the places a word starts that no separator marks.
#[derive(Default)]
pub struct Text {
    pub units: Box<[u16]>,
    pub humps: u64,
}

impl Text {
    pub fn folded(folded: &str) -> Text {
        Text {
            units: folded.encode_utf16().collect(),
            humps: 0,
        }
    }

    /// As it is written.
    pub fn typed(s: &str) -> Text {
        Text {
            humps: humps(s),
            ..Text::folded(&mac::fold(s))
        }
    }

    /// As it is read in latin letters, 微信 as wei xin.
    pub fn read(s: &str) -> Text {
        mac::latin(s).map_or_else(|| Text::typed(s), |latin| Text::folded(&latin))
    }

    fn joined(a: &Text, b: &Text) -> Text {
        let mut units = Vec::with_capacity(a.units.len() + 1 + b.units.len());
        units.extend_from_slice(&a.units);
        units.push(u16::from(b' '));
        units.extend_from_slice(&b.units);
        let shift = u32::try_from(a.units.len() + 1).unwrap_or(u32::MAX);
        Text {
            units: units.into(),
            humps: a.humps | b.humps.checked_shl(shift).unwrap_or(0),
        }
    }
}

/// A bit for each of the first 64 letters that starts a word by its case or after a digit.
fn humps(s: &str) -> u64 {
    if !s.is_ascii() {
        return 0;
    }
    let mut out = 0;
    let (mut a, mut b) = (0u8, 0u8);
    for (i, &c) in s.as_bytes().iter().enumerate().take(64) {
        if b.is_ascii_lowercase() && c.is_ascii_uppercase()
            || b.is_ascii_digit() && c.is_ascii_alphabetic()
        {
            out |= 1 << i;
        }
        if a.is_ascii_uppercase() && b.is_ascii_uppercase() && c.is_ascii_lowercase() {
            out |= 1 << (i - 1);
        }
        (a, b) = (b, c);
    }
    out
}

pub enum Icon {
    /// Of the file at the entry's id.
    File,
    Tile(&'static str, Tint),
}

pub struct Entry {
    pub kind: Kind,
    /// A path, or `system-action:` or `command:` and a name.
    pub id: Box<str>,
    pub name: Box<str>,
    /// What favorites, aliases and the ranking know it by.
    pub key: Box<str>,
    pub icon: Icon,
    pub subtitle: Box<str>,
    /// Another app with the same bundle id was found before it.
    pub second: bool,
    /// When it was put on the disk, in seconds since 1970.
    pub put_at: f64,
    pub title: Text,
    /// Other names it has.
    pub also: Vec<Text>,
    /// Further words it is found by.
    pub words: Vec<Text>,
    pub sub: Option<Text>,
    /// Its place among all by name.
    pub place: u32,
    // From the settings:
    pub alias: Option<(Box<str>, Text)>,
    /// As it is written on keys.
    pub hotkey: Option<Box<str>>,
    pub hidden: bool,
}

/// A lone word in capitals with underscores stands for a name that was never given.
fn placeholder(s: &str) -> bool {
    s.contains('_') && !s.bytes().any(|c| c.is_ascii_lowercase() || c.is_ascii_whitespace())
}

fn bare(s: &str) -> String {
    mac::fold(s.strip_suffix(".app").unwrap_or(s))
}

impl Entry {
    fn new(kind: Kind, id: &str, name: &str, icon: Icon) -> Entry {
        Entry {
            kind,
            id: id.into(),
            name: name.into(),
            key: id.into(),
            icon,
            subtitle: "".into(),
            second: false,
            put_at: 0.0,
            title: Text::read(name),
            also: Vec::new(),
            words: Vec::new(),
            sub: None,
            place: 0,
            alias: None,
            hotkey: None,
            hidden: false,
        }
    }

    /// Takes the names of `also` and `words`, each once.
    fn named<'a>(
        mut self,
        also: impl Iterator<Item = &'a str>,
        words: impl Iterator<Item = &'a str>,
    ) -> Entry {
        let mut seen = vec![bare(&self.name)];
        let mut fresh = |s: &str| {
            let bare = bare(s);
            let fresh = !s.is_empty() && !placeholder(s) && !seen.contains(&bare);
            if fresh {
                seen.push(bare);
            }
            fresh
        };
        self.also = also.map(str::trim).filter(|s| fresh(s)).map(Text::typed).collect();
        self.words = words.map(str::trim).filter(|s| fresh(s)).map(Text::read).collect();
        self
    }

    /// Takes a subtitle, which is found alone and before or after the name.
    fn with_subtitle(mut self, subtitle: &str) -> Entry {
        if !subtitle.is_empty() {
            let sub = Text::read(subtitle);
            self.words.push(Text::joined(&self.title, &sub));
            self.words.push(Text::joined(&sub, &self.title));
            self.sub = Some(sub);
            self.subtitle = subtitle.into();
        }
        self
    }

    /// What `mac::apps` has in a line.
    fn found(line: &str) -> Option<Entry> {
        let mut fields = line.split('\t');
        let mut field = || fields.next();
        let kind = if field()? == "p" { Kind::Pane } else { Kind::App };
        let (path, name, key, subtitle) = (field()?, field()?, field()?, field()?);
        let (also, words) = (field()?, field()?);
        let (put_at, first) = (field()?.parse().unwrap_or(0.0), field()?);
        let mut entry = Entry::new(kind, path, name, Icon::File)
            .named(also.split(PART), words.split(PART))
            .with_subtitle(subtitle);
        if !key.is_empty() {
            entry.key = key.into();
        }
        entry.second = !first.is_empty() && first != path;
        entry.put_at = put_at;
        Some(entry)
    }

    /// One of the program's own, which is also found by its English name.
    fn own(kind: Kind, id: &str, name: &'static str, symbol: &'static str, tint: Tint) -> Entry {
        Entry::new(kind, id, t(name), Icon::Tile(symbol, tint))
            .named([name].into_iter(), [].into_iter())
    }
}

#[derive(Default)]
pub struct Items {
    pub all: Vec<Entry>,
    /// The commands of what is switched off too, as the settings list them.
    everything: bool,
    /// Counts changes.
    pub version: u32,
    settled: u32,
}

impl Items {
    /// With the commands of features that are off too, as the settings list them.
    pub fn with_everything() -> Items {
        Items {
            everything: true,
            ..Items::default()
        }
    }

    /// Everything again, from what the system layer has found and what is switched on.
    pub fn build(&mut self, store: &Store) {
        self.all = mac::apps().lines().filter_map(Entry::found).collect();

        let by_name = |a: &Entry, b: &Entry| mac::compare_plain(&a.name, &b.name);
        let mut actions: Vec<Entry> = ACTIONS
            .iter()
            .map(|&(id, name, symbol, tint)| {
                Entry::own(Kind::Action, &format!("system-action:{id}"), name, symbol, tint)
            })
            .collect();
        actions.sort_by(by_name);
        self.all.append(&mut actions);

        let mut commands: Vec<Entry> = COMMANDS
            .iter()
            .filter(|(id, ..)| self.everything || works(store, id))
            .map(|&(id, name, symbol, tint)| Entry::own(Kind::Command, id, name, symbol, tint))
            .collect();
        commands.sort_by(by_name);
        self.all.append(&mut commands);

        // Those that a search finds equally good are in another order.
        let mut order: Vec<u32> = (0..self.all.len() as u32).collect();
        order.sort_by(|&a, &b| mac::compare(&self.all[a as usize].name, &self.all[b as usize].name));
        for (place, &at) in order.iter().enumerate() {
            self.all[at as usize].place = place as u32;
        }
        self.settled = 0;
        self.settle(store);
    }

    /// Takes over what the settings say of the entries, if they have changed.
    pub fn settle(&mut self, store: &Store) {
        if self.settled == store.version {
            return;
        }
        self.settled = store.version;
        self.version += 1;
        for entry in &mut self.all {
            entry.hidden = !store.on(entry.kind.switch(), true);
            entry.alias = None;
            entry.hotkey = None;
        }
        let mut each = |key: &str, f: &dyn Fn(&mut Entry)| {
            self.all.iter_mut().filter(|e| &*e.key == key).for_each(f);
        };
        for key in store.list("hidden") {
            each(key, &|entry| entry.hidden = true);
        }
        for (key, alias) in store.below("alias.") {
            each(key, &|entry| entry.alias = Some((alias.into(), Text::typed(alias))));
        }
        for (key, keys) in store.below("hotkey.") {
            let keys = keys_of(keys).map(|(code, mods)| key_words(code, mods).into_boxed_str());
            each(key, &|entry| entry.hotkey = keys.clone());
        }
    }

    pub fn find(&self, id: &str) -> Option<usize> {
        self.all.iter().position(|entry| &*entry.id == id)
    }

    /// The first app with this key, or what else has it.
    pub fn by_key(&self, key: &str) -> Option<usize> {
        self.all.iter().position(|entry| &*entry.key == key && !entry.second)
    }

    pub fn get(&self, key: &str) -> Option<&Entry> {
        self.by_key(key).map(|at| &self.all[at])
    }

    /// Who has this shortcut besides the setting `own`.
    pub fn owner(&self, store: &Store, own: &str, keys: (i32, i32)) -> Option<String> {
        if own != LAUNCHER_KEYS && shortcut(store, LAUNCHER_KEYS) == Some(keys) {
            return Some(t("Show Launcher").to_owned());
        }
        let others = store.below("hotkey.").filter(|(key, value)| {
            own.strip_prefix("hotkey.") != Some(key) && keys_of(value) == Some(keys)
        });
        others.filter_map(|(key, _)| self.get(key)).map(|entry| entry.name.to_string()).next()
    }
}

/// The launcher's own shortcut, which has a usual one: so that none is a value of its own.
pub const LAUNCHER_KEYS: &str = "hotkey.launcher";
const USUAL: (i32, i32) = (49, mac::OPT);
const NONE: &str = "-";

/// The shortcut in the setting `key`.
pub fn shortcut(store: &Store, key: &str) -> Option<(i32, i32)> {
    match store.get(key) {
        "" if key == LAUNCHER_KEYS => Some(USUAL),
        value => keys_of(value),
    }
}

pub fn put_shortcut(store: &mut Store, key: &str, keys: Option<(i32, i32)>) {
    match keys {
        Some((code, mods)) => store.put(key, &format!("{code}|{mods}")),
        None => store.put(key, if key == LAUNCHER_KEYS { NONE } else { "" }),
    }
}

/// Whether these keys can be a shortcut: a letter alone, or with ⇧, is for typing. That holds for F
/// too: F1 is the shortest name of a function key.
pub fn binds(code: i32, mods: i32) -> bool {
    let name = mac::key_name(code);
    mods & (mac::CMD | mac::OPT | mac::CTRL) != 0 || name.len() > 1 && name.starts_with('F')
}

/// A shortcut of the settings: a key's code and `mac::CMD` and the like.
pub fn keys_of(value: &str) -> Option<(i32, i32)> {
    let (code, mods) = value.split_once('|')?;
    Some((code.parse().ok()?, mods.parse().ok()?))
}

/// Modifiers as they are written on keys.
pub fn mod_words(mods: i32) -> String {
    let marks = [(mac::CTRL, '⌃'), (mac::OPT, '⌥'), (mac::SHIFT, '⇧'), (mac::CMD, '⌘')];
    marks.iter().filter(|(m, _)| mods & m != 0).map(|(_, c)| c).collect()
}

/// The same of a shortcut.
pub fn key_words(code: i32, mods: i32) -> String {
    mod_words(mods) + &mac::key_name(code)
}

/// One of the program's own entries: its id, name, symbol and color.
pub type Own = (&'static str, &'static str, &'static str, Tint);

/// The setting of the feature a command belongs to, and whether that is usually on.
pub fn feature(id: &str) -> Option<(&'static str, bool)> {
    match id {
        "command:clipboard-history" | "command:paste-sequentially" => Some(("clipboard", true)),
        "command:search-emoji" => Some(("emoji", true)),
        "command:search-files" => Some(("files", false)),
        _ => None,
    }
}

/// Whether what a command belongs to is switched on.
pub fn works(store: &Store, id: &str) -> bool {
    feature(id).is_none_or(|(key, usual)| store.on(key, usual))
}

/// Where apps are looked for, if the settings do not say.
pub const SCOPES: [&str; 8] = [
    "/Applications",
    "/Applications/Utilities",
    "/System/Applications",
    "/System/Applications/Utilities",
    "/System/Library/CoreServices/Applications",
    "/System/Volumes/Preboot/Cryptexes/App/System/Applications",
    "/System/Library/CoreServices/Finder.app",
    "~/Applications",
];

/// Has the apps looked for where the settings say; see `mac::scan`.
pub fn scan(store: &Store) -> bool {
    mac::scan(&store.list_or("scopes", &SCOPES).join("\n"))
}

/// The buttons of the folded launcher, if the settings do not say.
pub const BUTTONS: [&str; 3] =
    ["command:clipboard-history", "command:search-emoji", "command:search-files"];

pub const COMMANDS: [Own; 8] = [
    ("command:calculator-history", "Calculator History", "plus.forwardslash.minus", Tint::Green),
    ("command:clipboard-history", "Clipboard History", "list.clipboard.fill", Tint::Indigo),
    (
        "command:paste-sequentially",
        "Paste Sequentially",
        "arrow.right.doc.on.clipboard",
        Tint::Indigo,
    ),
    ("command:search-emoji", "Search Emoji & Symbols", "face.smiling.inverse", Tint::Orange),
    ("command:search-files", "Search Files", "doc.text.magnifyingglass", Tint::Blue),
    ("command:settings", "Nacoo Settings", "gearshape.fill", Tint::Gray),
    ("command:about", "About Nacoo", "info.circle.fill", Tint::Gray),
    ("command:quit", "Quit Nacoo", "power", Tint::Red),
];

pub const ACTIONS: [Own; 32] = [
    ("lock-screen", "Lock Screen", "lock.fill", Tint::Graphite),
    ("sleep", "Sleep", "moon.zzz.fill", Tint::Indigo),
    ("sleep-displays", "Sleep Displays", "display", Tint::Indigo),
    ("restart", "Restart", "arrow.clockwise", Tint::Orange),
    ("shut-down", "Shut Down", "power", Tint::Red),
    ("log-out", "Log Out", "rectangle.portrait.and.arrow.right.fill", Tint::Gray),
    ("show-screen-saver", "Show Screen Saver", "rectangle.inset.filled", Tint::Cyan),
    ("play-pause", "Play / Pause", "playpause.fill", Tint::Pink),
    ("next-track", "Next Track", "forward.end.fill", Tint::Pink),
    ("previous-track", "Previous Track", "backward.end.fill", Tint::Pink),
    ("toggle-mute", "Toggle Mute", "speaker.slash.fill", Tint::Red),
    ("toggle-microphone-mute", "Toggle Microphone Mute", "mic.slash.fill", Tint::Red),
    ("volume-up", "Turn Volume Up", "speaker.plus.fill", Tint::Red),
    ("volume-down", "Turn Volume Down", "speaker.minus.fill", Tint::Red),
    ("set-volume", "Set Volume…", "speaker.wave.2.fill", Tint::Red),
    ("volume-0", "Set Volume to 0%", "speaker.fill", Tint::Red),
    ("volume-25", "Set Volume to 25%", "speaker.wave.1.fill", Tint::Red),
    ("volume-50", "Set Volume to 50%", "speaker.wave.2.fill", Tint::Red),
    ("volume-75", "Set Volume to 75%", "speaker.wave.3.fill", Tint::Red),
    ("volume-100", "Set Volume to 100%", "speaker.wave.3.fill", Tint::Red),
    ("show-desktop", "Show Desktop", "macwindow.on.rectangle", Tint::Blue),
    (
        "toggle-system-appearance",
        "Toggle System Appearance",
        "circle.lefthalf.filled",
        Tint::Graphite,
    ),
    (
        "toggle-stage-manager",
        "Toggle Stage Manager",
        "squares.leading.rectangle.fill",
        Tint::Blue,
    ),
    ("open-trash", "Open Trash", "trash.fill", Tint::Gray),
    ("empty-trash", "Empty Trash", "trash.slash.fill", Tint::Red),
    ("eject-all-disks", "Eject All Disks", "eject.fill", Tint::Gray),
    ("toggle-hidden-files", "Toggle Hidden Files", "eye.slash.fill", Tint::Blue),
    (
        "hide-all-apps-except-frontmost",
        "Hide All Apps Except Frontmost",
        "eye.slash.circle.fill",
        Tint::Blue,
    ),
    ("unhide-all-hidden-apps", "Unhide All Hidden Apps", "eye.circle.fill", Tint::Blue),
    ("quit-all-apps", "Quit All Applications", "xmark.circle.fill", Tint::Red),
    ("dismiss-notifications", "Dismiss Notifications", "bell.slash.fill", Tint::Red),
    ("toggle-bluetooth", "Toggle Bluetooth", "bluetooth", Tint::Blue),
];
