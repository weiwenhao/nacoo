//! nacoo, a launcher for macOS.

mod actions;
mod calc;
mod card;
mod clipboard;
mod clips;
mod color;
mod compact;
mod dialog;
mod disk;
mod emoji;
mod field;
mod files;
mod finder;
mod fuzzy;
mod glass;
mod glyphs;
mod history;
mod hud;
mod inbox;
mod ink;
mod items;
mod launcher;
mod link;
mod list;
mod menu;
mod motion;
mod mac;
mod own_text;
mod palette;
mod parts;
mod paths;
mod pen;
mod rank;
mod reader;
mod screen;
mod settings;
mod store;
mod sums;
mod usage;
mod welcome;
mod words;

use std::env;

use settings::Page;

fn main() -> Result<(), cpui::Error> {
    if mac::helper() {
        return Ok(());
    }
    mac::warm();
    let mut args = env::args().skip(1);
    match args.next().as_deref() {
        Some("--settings") => {
            let page = args.next().and_then(|id| Page::find(&id));
            settings::run(page.unwrap_or(Page::General))
        }
        Some("--welcome") => welcome::run(),
        first => palette::run(first == Some("--show")),
    }
}
