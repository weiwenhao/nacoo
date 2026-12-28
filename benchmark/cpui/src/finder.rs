//! File search as the screens see it: the index is kept as the settings want it, and asked.

use std::rc::Rc;
use std::{fs, path::Path};

use crate::disk::{self, Hit, Index};
use crate::mac::{self, Leave, Scope};
use crate::paths;
use crate::store::Store;

/// Where files are looked for, if the settings do not say.
pub const SCOPES: [&str; 1] = ["~"];

/// What is left out, if they do not: what programs keep for themselves, and copies of projects
/// that others work on.
pub const IGNORES: [&str; 29] = [
    "node_modules",
    ".git",
    ".build",
    "build",
    "dist",
    "target",
    "DerivedData",
    "Pods",
    ".next",
    ".venv",
    "*.photoslibrary",
    "~/.Trash",
    "~/.cache",
    "~/.npm",
    "~/Library/Application Support",
    "~/Library/Caches",
    "~/Library/Containers",
    "~/Library/Developer",
    "~/Library/Group Containers",
    "~/Library/Mail",
    "/Library/Caches",
    "/private/var/folders",
    "**/.claude/worktrees",
    "**/.codex/worktrees",
    "**/.cursor/worktrees",
    "**/.gemini/worktrees",
    "**/.windsurf/worktrees",
    "**/.local/share/opencode/worktree",
    "**/conductor/workspaces",
];

/// Why there may be nothing to find.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum State {
    /// The user has to let us read the disk first: else the system asks for one folder after the
    /// other.
    Locked,
    /// The first index is not there yet.
    Building,
    Failed,
    Ready,
}

#[derive(Default)]
pub struct Finder {
    allowed: bool,
    /// What the index is made of, while file search is on.
    scope: Option<Scope>,
    index: Option<Index>,
    failed: bool,
    /// Something came or went on the disk since it was read.
    stale: bool,
    /// The last question, with its filter, and what was found.
    asked: Option<(String, usize)>,
    found: Rc<[Hit]>,
    /// Went to the trash since the index was made.
    gone: Vec<Hit>,
    /// Counts the indexes: another one may give other answers.
    pub version: u32,
}

/// What the settings want of the index; `None` when they want none.
fn scope(store: &Store) -> Option<Scope> {
    let roots = store.list_or("files.scopes", &SCOPES).join("\n");
    (store.on("files", false) && !roots.is_empty()).then(|| Scope {
        roots,
        ignores: store.list_or("files.ignores", &IGNORES).join("\n"),
        hidden: store.on("files.hidden", false),
        index: store.path("index").to_string_lossy().into_owned(),
    })
}

/// The files among the favorites, in their order.
pub fn favorites(store: &Store) -> impl Iterator<Item = Hit> {
    let on = store.on("files", false);
    store.list("favorites").filter(move |_| on).filter_map(Hit::of_key)
}

impl Finder {
    /// Has the index as the settings are now.
    pub fn apply(&mut self, store: &Store) {
        self.allowed = store.on("files", false) && mac::allowed(Leave::Files, false);
        let was = self.scope.take();
        self.scope = scope(store).filter(|_| self.allowed);
        let Some(scope) = &self.scope else {
            if was.is_some() {
                mac::no_watch();
                self.index = None;
                self.renew();
            }
            // Maybe one is left from when this program did not run. Often there is none.
            let _ = fs::remove_file(store.path("index"));
            return;
        };
        if was.as_ref() == Some(scope) {
            return;
        }
        mac::watch(scope);
        if was.is_none() {
            // The one of last time will do until the palette comes.
            self.index = Index::open(Path::new(&scope.index));
            self.stale = self.index.is_some();
        }
        if !self.stale {
            self.walk();
        }
        self.renew();
    }

    /// The palette comes, so what has changed is read now.
    pub fn coming(&mut self, store: &Store) {
        if store.on("files", false) && mac::allowed(Leave::Files, false) != self.allowed {
            self.apply(store);
        }
        if self.stale {
            self.walk();
        }
    }

    /// Files came or went. Nobody needs to know before the palette is there.
    pub fn changed(&mut self, shown: bool) {
        self.stale = true;
        if shown {
            self.walk();
        }
    }

    /// Reads the whole disk again.
    pub fn rebuild(&mut self) {
        if let Some(scope) = &self.scope {
            let _ = fs::remove_file(&scope.index);
            self.walk();
        }
    }

    fn walk(&mut self) {
        (self.stale, self.failed) = (false, false);
        if let Some(scope) = &self.scope {
            mac::walk(scope);
        }
    }

    /// The disk was read, or that failed.
    pub fn indexed(&mut self, well: bool) {
        let Some(scope) = &self.scope else {
            return;
        };
        self.failed = !well;
        let first = self.index.is_none();
        if well {
            self.index = Index::open(Path::new(&scope.index));
            self.gone.clear();
        }
        // What was found for words stays as it is until they change: a list does not move under
        // the pointer.
        if first || self.asked.as_ref().is_none_or(|(query, _)| query.is_empty()) {
            self.renew();
        }
    }

    fn renew(&mut self) {
        self.asked = None;
        self.version += 1;
    }

    pub fn state(&self) -> State {
        match &self.index {
            _ if !self.allowed => State::Locked,
            None if self.failed => State::Failed,
            None if self.scope.is_some() => State::Building,
            _ => State::Ready,
        }
    }

    /// What answers the query, or the files that changed last when it is blank.
    pub fn ask(&mut self, query: &str, filter: usize) -> Rc<[Hit]> {
        let query = query.trim();
        if self.asked.as_ref().is_none_or(|(old, of)| old != query || *of != filter) {
            self.asked = Some((query.to_owned(), filter));
            let mut found = match &self.index {
                Some(index) if query.is_empty() => index.newest(filter),
                Some(index) => index.search(query, filter),
                None => Vec::new(),
            };
            if let Some(place) = disk::place(query).filter(|_| self.index.is_some()) {
                disk::put_place(&place, filter, &mut found);
            }
            found.retain(|hit| !self.gone.contains(hit));
            self.found = found.into();
        }
        Rc::clone(&self.found)
    }

    /// The files for the launcher's list: the favorites whose names have all the words of the
    /// query, then the best of the index.
    pub fn near(&mut self, store: &Store, query: &str) -> Vec<Hit> {
        const MOST: usize = 5;
        /// Less is in too many names.
        const LONG: usize = 3;
        let query = query.trim();
        let terms = disk::terms(query);
        let named = |hit: &Hit| {
            let name = mac::fold(paths::name(&hit.path));
            terms.iter().all(|term| name.contains(term))
        };
        let mut near = Vec::new();
        if !terms.is_empty() {
            near.extend(favorites(store).filter(named));
        }
        let asks = query.chars().count() >= LONG || terms.is_empty() && disk::place(query).is_some();
        if asks && store.on("files", false) && store.on("files.launcher", false) {
            let found = self.ask(query, 0);
            let others = found.iter().filter(|hit| !near.contains(hit)).take(MOST);
            let others: Vec<Hit> = others.cloned().collect();
            near.extend(others);
        }
        near.truncate(MOST);
        near
    }

    /// The file went to the trash.
    pub fn trashed(&mut self, hit: Hit) {
        self.gone.push(hit);
        self.renew();
    }
}
