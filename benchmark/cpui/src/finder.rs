//! File search as the screens see it: the index is kept as the settings want it, and asked.

use std::path::Path;
use std::rc::Rc;
use std::time::{Duration, Instant};

use crate::disk::{self, Hit, Index};
use crate::mac::{self, Held, Leave, Scope};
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

/// How often it is asked how far the first index has come.
pub const SEEN_EVERY: Duration = Duration::from_millis(100);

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
    /// There was an index at the last question.
    there: bool,
    failed: bool,
    /// How many files were seen, while all are read, and when that was asked.
    pub seen: usize,
    counted: Option<Instant>,
    /// The last question, with its filter, and what was found.
    asked: Option<(String, usize)>,
    found: Rc<[Hit]>,
    /// Went to the trash, which the index may not know yet.
    gone: Vec<Hit>,
    /// Counts the changes of the index: it may give other answers.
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
            // One may be left from when this program did not run.
            mac::no_index(&store.path("index"));
            if was.is_some() {
                self.there = false;
                self.renew();
            }
            return;
        };
        if was.as_ref() != Some(scope) {
            self.failed = false;
            mac::index(scope);
        }
    }

    /// The palette comes: the leave to read all files may have been given or taken.
    pub fn coming(&mut self, store: &Store) {
        if store.on("files", false) && mac::allowed(Leave::Files, false) != self.allowed {
            self.apply(store);
        }
    }

    /// Reads the whole disk again.
    pub fn rebuild(&mut self) {
        self.failed = false;
        if self.scope.is_some() {
            mac::index_anew();
        }
    }

    /// The disk was read, or that failed.
    pub fn indexed(&mut self, well: bool) {
        if self.scope.is_some() && (well || !self.failed) {
            self.failed = !well;
            self.seen = 0;
            self.renew();
        }
    }

    /// While the disk is read: has the system layer say how much of it was; `Event::Seen` has that.
    pub fn count_seen(&mut self) {
        let due = self.counted.is_none_or(|at| at.elapsed() >= SEEN_EVERY);
        if due && self.state() == State::Building {
            self.counted = Some(Instant::now());
            mac::index_count();
        }
    }

    /// Files came or went.
    pub fn changed(&mut self) {
        self.gone.retain(|hit| !Path::new(&*hit.path).exists());
        // What was found for words stays as it is until they change: a list does not move under
        // the pointer.
        let blank = self.asked.as_ref().is_none_or(|(query, _)| query.is_empty());
        if self.scope.is_some() && (blank || !self.there) {
            self.renew();
        }
    }

    fn renew(&mut self) {
        self.asked = None;
        self.version += 1;
    }

    pub fn state(&self) -> State {
        match self.there {
            _ if !self.allowed => State::Locked,
            false if self.failed => State::Failed,
            false if self.scope.is_some() => State::Building,
            _ => State::Ready,
        }
    }

    /// What answers the query, or the files that changed last when it is blank.
    pub fn ask(&mut self, query: &str, filter: usize) -> Rc<[Hit]> {
        let query = query.trim();
        if self.asked.as_ref().is_none_or(|(old, of)| old != query || *of != filter) {
            self.asked = Some((query.to_owned(), filter));
            let mut found = Vec::new();
            {
                let held = Held::new();
                let index = Index::of(held.parts());
                self.there = index.is_some() && self.scope.is_some();
                if let Some(index) = index.filter(|_| self.there) {
                    found = if query.is_empty() {
                        index.newest(filter)
                    } else {
                        index.search(query, filter)
                    };
                }
            }
            if let Some(place) = disk::place(query).filter(|_| self.scope.is_some()) {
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
            let name = mac::fold_name(paths::name(&hit.path));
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
