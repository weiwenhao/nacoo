//! What the search in the settings finds: every page, list and row, by its name, by where it is
//! and by other words for it.

use std::cmp::Reverse;

use super::Page;
use super::form::Goal;
use crate::fuzzy::Fit;
use crate::mac;
use crate::words::t;

/// The entries of a page: the title of the section, where the entry leads and what it is called,
/// which is the row's own name or stands for a whole section; and other words for it.
type Place = (&'static str, Goal, &'static str, &'static [&'static str]);

const fn row(section: &'static str, key: &'static str, words: &'static [&'static str]) -> Place {
    (section, Goal::Row(key), key, words)
}

const fn list(section: &'static str, name: &'static str, words: &'static [&'static str]) -> Place {
    (section, Goal::Section(section), name, words)
}

/// In the order of the model's: each page with words for it, and what is on it.
const PAGES: [(Page, &[&str], &[Place]); 11] = [
    (Page::General, &["preferences", "settings"], &[
        row("Global Shortcuts", "Show Launcher", &["hotkey", "shortcut", "summon", "palette"]),
        row("General", "Language", &["localization", "translation", "locale", "region"]),
        row("General", "Launch at login", &["startup", "login item", "start", "boot"]),
        row("General", "Show in menu bar", &["menubar", "status item", "icon", "hide"]),
        row("General", "Pop to Root Search", &["reset", "timeout", "back"]),
        row("General", "Escape Key Behavior", &["escape", "esc", "back", "close", "navigate"]),
        row("General", "Welcome guide", &["onboarding", "welcome", "setup", "first run", "intro", "tour"]),
        row("Appearance", "Appearance", &["dark", "light", "mode", "theme"]),
        row("Appearance", "Show animations", &["motion", "transitions", "reduce motion", "effects", "instant"]),
        row("Appearance", "Window mode", &["compact", "expanded", "slim", "search bar", "small"]),
        list("Compact Shortcuts", "Compact Shortcuts", &["slots", "buttons", "reorder", "clipboard", "emoji"]),
        row("Appearance", "Follow the cursor across displays", &["monitor", "screen", "pointer", "multi display"]),
        row("Appearance", "Drag to move the launcher", &["move", "position", "window"]),
        row("Calculator", "Number format", &["decimal", "comma", "separator", "locale", "region", "thousands"]),
        row("Search", "Show suggestions", &["frequent", "recent", "recommended", "empty", "root search"]),
        row("Search", "Search sensitivity", &["fuzzy", "strict", "loose", "matching", "typo", "root search"]),
        row("Search", "Learned ranking", &["reset", "history", "order", "privacy"]),
    ]),
    (Page::Applications, &["apps", "index", "launcher"], &[
        row("Applications", "Enable Applications", &["hide apps", "visibility"]),
        list("Search Scopes", "Search Scopes", &["folders", "indexed", "locations", "add folder"]),
        list("Applications", "Aliases and shortcuts", &["alias", "hotkey", "per app", "hide"]),
    ]),
    (Page::SystemSettings, &["panes", "preferences", "macos"], &[
        row("System Settings", "Enable System Settings", &["hide panes", "visibility"]),
    ]),
    (Page::SystemActions, &["sleep", "lock", "restart", "shut down", "empty trash"], &[
        row("System Actions", "Enable System Actions", &["hide", "visibility"]),
    ]),
    (Page::Commands, &["custom", "script", "shell", "terminal"], &[
        row("Commands", "Enable Commands", &["hide", "visibility"]),
    ]),
    (Page::Fallbacks, &["no results", "empty", "search web", "order"], &[]),
    (Page::Clipboard, &["paste", "history", "copy", "pasteboard"], &[
        row("Clipboard", "Enable Clipboard History", &["disable", "turn off", "monitor", "record", "privacy"]),
        list("Commands", "Clipboard commands", &["shortcut", "hotkey", "launcher", "paste", "browser"]),
        row("History", "Keep history for", &["retention", "delete", "privacy", "expire"]),
        row("History", "Default action", &["enter", "return", "paste", "copy", "primary"]),
        list("Excluded Applications", "Excluded Applications", &["exclude", "password manager", "ignore", "privacy"]),
        row("Excluded Applications", "Clear history", &["delete", "erase", "wipe"]),
    ]),
    (Page::Permissions, &["privacy", "tcc", "access", "grant"], &[
        row("Accessibility", "Accessibility", &["paste", "keystrokes", "privacy", "grant"]),
        row("Full Disk Access", "Full Disk Access", &["files", "folders", "uninstall", "leftovers"]),
    ]),
    (Page::FileSearch, &["files", "folders", "find", "disk"], &[
        row("File Search", "Enable File Search", &["index", "disk", "show in launcher", "root search"]),
        row("File Search", "Include file results in the launcher", &["show", "search", "results", "launcher"]),
        list("Full Disk Access", "Full Disk Access", &["permission", "privacy", "grant", "fda"]),
        list("Index", "File index", &["rebuild", "refresh", "reindex", "indexed files"]),
        list("Commands", "File search commands", &["shortcut", "launcher"]),
        list("Search Scopes", "Search Scopes", &["folders", "locations", "home", "whole disk", "add folder"]),
        row("Search Scopes", "Include hidden files", &["dotfiles", "dot folders", "invisible"]),
        list("Ignore Patterns", "Ignore Patterns", &["exclude", "glob", "node_modules", "skip", "ignore folder"]),
    ]),
    (Page::Emoji, &["picker", "character", "unicode", "smiley"], &[
        row("Emoji & Symbols", "Enable Emoji Search", &["disable", "turn off", "picker", "symbols"]),
        list("Commands", "Emoji commands", &["shortcut", "hotkey", "launcher", "picker"]),
        row("Appearance", "Emoji Skin Tone", &["colour", "color", "fitzpatrick", "default"]),
        row("Appearance", "Column Count", &["columns", "density", "zoom", "six", "eight", "ten"]),
    ]),
    (Page::About, &["version", "licence", "license", "credits"], &[
        list("Links", "Links", &["github", "source", "issues", "website"]),
    ]),
];

pub struct Entry {
    pub page: Page,
    /// Where on the page; none for the page itself.
    pub goal: Option<Goal>,
    pub title: &'static str,
    /// The page and the section it is in.
    pub crumb: String,
    words: &'static [&'static str],
    /// Folded: the title, its English name and the crumb.
    low: [String; 3],
}

/// All entries in the user's language.
pub fn all() -> Vec<Entry> {
    let entry = |page: Page, goal, name: &'static str, section: &'static str, words| {
        let title = t(name);
        let crumb = match (goal, t(section)) {
            (Some(_), section) if section != page.title() => format!("{} › {section}", page.title()),
            _ => page.title().to_owned(),
        };
        Entry {
            low: [mac::fold(title), mac::fold(name), mac::fold(&crumb)],
            page,
            goal,
            title,
            crumb,
            words,
        }
    };
    let mut all = Vec::new();
    for (page, words, places) in PAGES {
        all.push(entry(page, None, page.name(), "", words));
        let on = places.iter();
        all.extend(on.map(|&(section, goal, name, words)| entry(page, Some(goal), name, section, words)));
    }
    all
}

impl Entry {
    /// How well the terms answer for it: each must be somewhere, and best in the title.
    fn score(&self, terms: &[&str]) -> Option<i32> {
        let [title, name, crumb] = &self.low;
        let (mut score, mut titles) = (0, 0);
        for term in terms {
            if let Some(fit) = Fit::of(term, title) {
                titles += 1;
                score += fit.score(title);
            } else {
                let others = self.words.iter().copied().chain([&**name, crumb]);
                others.into_iter().find(|other| Fit::of(term, other).is_some())?;
            }
        }
        score += match titles {
            0 => 0,
            _ if titles == terms.len() => 2_000_000,
            _ => 1_000_000,
        };
        // A page goes before its own rows.
        let page = if self.goal.is_none() { 500_000 } else { 0 };
        Some(score + page)
    }
}

/// The places in `all` of what answers the query, the best first.
pub fn search(all: &[Entry], query: &str) -> Vec<usize> {
    const MOST: usize = 50;
    let query = mac::fold(query);
    let terms: Vec<&str> = query.split_whitespace().collect();
    let scored = all.iter().enumerate().filter_map(|(at, entry)| Some((entry.score(&terms)?, at)));
    let mut found: Vec<(i32, usize)> = scored.collect();
    found.sort_by_key(|&(score, _)| Reverse(score));
    found.truncate(MOST);
    found.into_iter().map(|(_, at)| at).collect()
}
