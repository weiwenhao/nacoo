//! What was copied: the history, its file, and what a copied text looks like.

use std::cell::OnceCell;
use std::fmt::Write as _;
use std::fs;
use std::io::Write as _;
use std::path::{Path, PathBuf};

use crate::color::Color;
use crate::mac;
use crate::store::{Store, escaped, unescaped, write_file};
use crate::usage::now;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Text,
    File,
    Image,
}

impl Kind {
    fn of(letter: &str) -> Option<Kind> {
        match letter {
            "T" => Some(Kind::Text),
            "F" => Some(Kind::File),
            "I" => Some(Kind::Image),
            _ => None,
        }
    }

    fn letter(self) -> char {
        match self {
            Kind::Text => 'T',
            Kind::File => 'F',
            Kind::Image => 'I',
        }
    }
}

/// What a text is.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Form {
    Plain,
    Color(Color),
    Link,
    Email,
}

pub struct Clip {
    pub id: u32,
    /// When it was copied, in seconds since 1970.
    pub at: f64,
    pub kind: Kind,
    /// The bundle id of the app it was copied in.
    pub from: Box<str>,
    /// Its place among those that stay, 0 for none.
    pub pin: u32,
    /// The text, or where the file or picture is.
    pub text: Box<str>,
    form: OnceCell<Form>,
}

impl Clip {
    fn read(line: &str) -> Option<Clip> {
        let mut fields = line.split('\t');
        let mut next = || fields.next();
        Some(Clip {
            id: next()?.parse().ok()?,
            at: next()?.parse().ok()?,
            kind: Kind::of(next()?)?,
            from: next()?.into(),
            pin: next()?.parse().ok()?,
            text: unescaped(next()?).into(),
            form: OnceCell::new(),
        })
    }

    fn write(&self, out: &mut String) {
        let (at, letter) = (self.at as i64, self.kind.letter());
        let _ = write!(out, "{}\t{at}\t{letter}\t{}\t{}\t", self.id, self.from, self.pin);
        escaped(&self.text, out);
        out.push('\n');
    }

    /// `None` when it is no text.
    pub fn form(&self) -> Option<Form> {
        (self.kind == Kind::Text).then(|| *self.form.get_or_init(|| form(&self.text)))
    }

    pub fn color(&self) -> Option<Color> {
        match self.form() {
            Some(Form::Color(color)) => Some(color),
            _ => None,
        }
    }
}

// --- what a text is ---------------------------------------------------------------------------

/// A link or an address is short, so what is longer is prose.
const TOKEN: usize = 2048;

/// The apps nothing is recorded from, if the settings do not say.
pub const EXCEPT: [&str; 2] = ["com.apple.keychainaccess", "com.apple.Passwords"];

/// Ends of hosts people copy without a scheme; with others, each `report.pdf` would be a link.
const HOSTS: [&str; 50] = [
    "com", "org", "net", "edu", "gov", "io", "co", "ai", "app", "dev", "me", "info", "biz", "xyz", "tv",
    "ly", "gg", "to", "uk", "us", "eu", "de", "fr", "es", "it", "nl", "se", "no", "fi", "dk", "ch", "at",
    "be", "ie", "cz", "ru", "ua", "tr", "cn", "jp", "kr", "hk", "sg", "au", "nz", "ca", "mx", "br", "ar",
    "za",
];

fn starts_with(text: &str, small: &str) -> bool {
    text.get(..small.len()).is_some_and(|start| start.eq_ignore_ascii_case(small))
}

fn form(text: &str) -> Form {
    if text.len() > TOKEN {
        return Form::Plain;
    }
    let token = text.trim();
    if let Some(color) = Color::parse(token) {
        return Form::Color(color);
    }
    if token.is_empty() || token.contains(char::is_whitespace) {
        return Form::Plain;
    }
    if starts_with(token, "mailto:") {
        return Form::Email;
    }
    let scheme = |c: char| c.is_ascii_alphabetic() || matches!(c, '+' | '-' | '.');
    if token.split_once("://").is_some_and(|(s, _)| !s.is_empty() && s.chars().all(scheme)) {
        return Form::Link;
    }
    let address = token.split_once('@').is_some_and(|(name, host)| {
        !name.is_empty() && !host.contains('@') && top_level(host).is_some()
    });
    if address {
        return Form::Email;
    }
    let host = token.split(['/', '?', '#', ':']).next().unwrap_or(token);
    // Hosts are written small, which keeps `Safari.app` out.
    let small = !host.contains(char::is_uppercase);
    let known = || top_level(host).is_some_and(|end| HOSTS.contains(&end));
    if starts_with(host, "www.") || small && known() { Form::Link } else { Form::Plain }
}

/// The last part of a host's name, if it is one.
fn top_level(host: &str) -> Option<&str> {
    let label = |label: &str| {
        !label.is_empty() && label.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')
    };
    let (_, end) = host.rsplit_once('.')?;
    let letters = end.len() >= 2 && end.bytes().all(|b| b.is_ascii_alphabetic());
    (letters && host.split('.').all(label)).then_some(end)
}

// --- the history ------------------------------------------------------------------------------

/// A text edited to more characters is not kept.
pub const LONGEST: usize = 32_000;

pub struct History {
    path: PathBuf,
    pictures: PathBuf,
    /// The newest last. Read from the file when it is first needed.
    clips: Vec<Clip>,
    loaded: bool,
    last_id: u32,
    /// Counts changes.
    pub version: u32,
}

impl History {
    pub fn new(store: &Store) -> History {
        History {
            path: store.path("clips"),
            pictures: store.path("pictures"),
            clips: Vec::new(),
            loaded: false,
            last_id: 0,
            version: 0,
        }
    }

    /// Tells the system what of the pasteboard to record, as the settings say now.
    pub fn watch(&mut self, store: &Store) {
        if store.on("clipboard", true) {
            let except = store.list_or("clipboard.except", &EXCEPT);
            mac::clip_watch(Some((&self.pictures.to_string_lossy(), &except.join("\n"))));
        } else {
            mac::clip_watch(None);
        }
        if self.loaded && self.prune(store) {
            self.save();
        }
    }

    pub fn load(&mut self, store: &Store) {
        if self.loaded {
            return;
        }
        self.loaded = true;
        let text = fs::read_to_string(&self.path).unwrap_or_default();
        self.clips = text.lines().filter_map(Clip::read).collect();
        self.last_id = self.clips.iter().map(|clip| clip.id).max().unwrap_or(0);
        self.version += 1;
        if self.prune(store) {
            self.save();
        }
    }

    /// The oldest first.
    pub fn clips(&self) -> &[Clip] {
        &self.clips
    }

    /// The number of the last copy; another one when something was copied since.
    pub fn last_id(&self) -> u32 {
        self.last_id
    }

    fn save(&mut self) {
        self.version += 1;
        let mut text = String::new();
        for clip in &self.clips {
            clip.write(&mut text);
        }
        // As with the settings: what a full disk does not take holds while the program runs.
        let _ = write_file(&self.path, text.as_bytes());
    }

    /// Takes out what `gone` says, and deletes the pictures that were made for them.
    fn remove(&mut self, gone: impl Fn(&Clip) -> bool) -> bool {
        let before = self.clips.len();
        for clip in self.clips.extract_if(.., |clip| gone(clip)) {
            if clip.kind == Kind::Image && Path::new(&*clip.text).starts_with(&self.pictures) {
                let _ = fs::remove_file(&*clip.text);
            }
        }
        self.clips.len() < before
    }

    /// Forgets what is older than the settings want; what is pinned stays.
    fn prune(&mut self, store: &Store) -> bool {
        let days = store.num("clipboard.days", 90);
        let oldest = now() - f64::from(days) * 86_400.0;
        days >= 0 && self.remove(|clip| clip.pin == 0 && clip.at < oldest)
    }

    /// Takes over what the system told of a copy: a letter for what, the app, a line end, and it.
    pub fn copied(&mut self, store: &Store, told: &str) {
        let Some((head, content)) = told.split_once('\n') else {
            return;
        };
        let Some((letter, from)) = head.split_at_checked(1) else {
            return;
        };
        match Kind::of(letter) {
            // Each file is a copy of its own.
            Some(Kind::File) => content.lines().for_each(|path| {
                self.add(store, Kind::File, from, path);
            }),
            Some(kind) => self.add(store, kind, from, content),
            None => {}
        }
    }

    pub fn add(&mut self, store: &Store, kind: Kind, from: &str, text: &str) {
        self.load(store);
        let same = |last: &Clip| last.kind == kind && kind != Kind::Image && *last.text == *text;
        if self.clips.last().is_some_and(same) {
            return;
        }
        self.last_id += 1;
        let clip = Clip {
            id: self.last_id,
            at: now(),
            kind,
            from: from.into(),
            pin: 0,
            text: text.into(),
            form: OnceCell::new(),
        };
        let mut line = String::new();
        clip.write(&mut line);
        self.clips.push(clip);
        if self.prune(store) {
            self.save();
            return;
        }
        self.version += 1;
        let file = fs::OpenOptions::new().create(true).append(true).open(&self.path);
        let _ = file.and_then(|mut file| file.write_all(line.as_bytes()));
    }

    fn place(&self, id: u32) -> Option<usize> {
        self.clips.iter().rposition(|clip| clip.id == id)
    }

    pub fn get(&self, id: u32) -> Option<&Clip> {
        self.place(id).map(|at| &self.clips[at])
    }

    fn to_newest(&mut self, at: usize) {
        let mut clip = self.clips.remove(at);
        clip.at = now();
        self.clips.push(clip);
    }

    /// What was used is the newest again, unless it is pinned.
    pub fn promote(&mut self, id: u32) {
        let last = self.clips.len().saturating_sub(1);
        if let Some(at) = self.place(id).filter(|&at| at < last && self.clips[at].pin == 0) {
            self.to_newest(at);
            self.save();
        }
    }

    /// Puts it behind those that stay, or back among the others as the newest.
    pub fn turn_pin(&mut self, id: u32) {
        let last = self.clips.iter().map(|clip| clip.pin).max().unwrap_or(0);
        if let Some(at) = self.place(id) {
            if self.clips[at].pin > 0 {
                self.clips[at].pin = 0;
                self.to_newest(at);
            } else {
                self.clips[at].pin = last + 1;
            }
            self.save();
        }
    }

    pub fn delete(&mut self, id: u32) {
        self.remove(|clip| clip.id == id);
        self.save();
    }

    /// Deletes all but the pinned ones.
    pub fn clear(&mut self) {
        self.remove(|clip| clip.pin == 0);
        self.save();
    }

    pub fn edit(&mut self, id: u32, text: &str) {
        if let Some(at) = self.place(id) {
            self.clips[at].text = text.into();
            self.clips[at].form = OnceCell::new();
            if self.clips[at].pin == 0 {
                self.to_newest(at);
            }
            self.save();
        }
    }
}

/// Puts a copy back on the pasteboard, or only its text or path; false when its file is gone.
pub fn put(clip: &Clip, plain: bool) -> bool {
    match clip.kind {
        Kind::File if !plain => mac::clip_file(&clip.text),
        Kind::Image => mac::clip_image(&clip.text),
        _ => {
            mac::clip_text(&clip.text);
            true
        }
    }
}
