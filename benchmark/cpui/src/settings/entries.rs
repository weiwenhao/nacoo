//! The settings' lists of what the launcher finds, each with its alias, its shortcut and whether
//! it shows.

use super::form::{CROSS, Form, IN, NOTE, Row, SMALL};
use super::pages::{Desk, Place};
use super::recorder::{FIELD, plain_field};
use crate::ink::{self, half};
use crate::items::{self, Entry, Items, Kind};
use crate::parts::ROW;
use crate::pen::rect;
use crate::rank;
use crate::store::Store;
use crate::words::{t, tf};

/// A list as it was narrowed last.
#[derive(Default)]
pub struct Listed {
    of: Option<Asked>,
    found: Vec<u32>,
}

/// What a list comes from: other values may give another one.
#[derive(PartialEq)]
struct Asked {
    kind: Kind,
    filter: String,
    items: u32,
}

/// What to say of a command that has a shortcut but does not show.
fn status(store: &Store, entry: &Entry) -> Option<&'static str> {
    if entry.kind != Kind::Command || entry.hotkey.is_none() {
        return None;
    }
    let shown = match items::feature(&entry.id) {
        Some((key, usual)) => store.on(key, usual),
        None => store.on(Kind::Command.switch(), true),
    };
    if !shown {
        Some(t("Shortcut saved while this feature is off."))
    } else if store.has("hidden", &entry.key) {
        Some(t("Hidden from search · Shortcut still works"))
    } else {
        None
    }
}

impl Desk {
    /// The rows of one kind; the commands of a feature are on that feature's page.
    pub fn of_kind(&mut self, form: &mut Form<'_, '_, '_>, items: &Items, kind: Kind) {
        let filter = self.filter.text();
        let asked = |of: &Asked| of.kind == kind && of.items == items.version && of.filter == filter;
        if !self.listed.of.as_ref().is_some_and(asked) {
            self.listed = Listed {
                found: rank::filter(items, &self.store, &self.usage, filter, kind),
                of: Some(Asked {
                    kind,
                    filter: filter.to_owned(),
                    items: items.version,
                }),
            };
            self.listed.found.retain(|&at| items::feature(&items.all[at as usize].id).is_none());
        }
        for i in 0..self.listed.found.len() {
            self.entry(form, &items.all[self.listed.found[i] as usize]);
        }
        if self.listed.found.is_empty() {
            let filter = self.filter.text();
            if filter.is_empty() {
                form.note(t("Nothing here yet."));
            } else {
                form.note(&tf("No matches for “%@”.", &[filter]));
            }
        }
    }

    /// The commands of the feature that this setting switches on.
    pub fn of_feature(&mut self, form: &mut Form<'_, '_, '_>, items: &Items, key: &str) {
        form.section("Commands");
        for entry in &items.all {
            if items::feature(&entry.id).is_some_and(|(of, _)| of == key) {
                self.entry(form, entry);
            }
        }
    }

    fn entry(&mut self, form: &mut Form<'_, '_, '_>, entry: &Entry) {
        const PIC: f32 = 25.0;
        const GAP: f32 = 10.0;
        let more = status(&self.store, entry);
        let Some(row) = form.row(if more.is_some() { 51.0 } else { 45.0 }) else {
            return;
        };
        let pic = form.pen.ink.entry(entry, PIC);
        form.pen.put(&pic, IN, half(row.y + (row.h - PIC) / 2.0));
        let hidden = self.store.has("hidden", &entry.key);
        if form.check(row, 1, !hidden) {
            self.store.list_set("hidden", &entry.key, !hidden);
        }
        let y = half(row.y + (row.h - FIELD.1) / 2.0);
        let mut x = form.end - 16.0;
        // The model has none for it: the key would quit the program wherever it is pressed.
        if &*entry.id != "command:quit" {
            x -= GAP + FIELD.0;
            self.hotkey(form, row, &format!("hotkey.{}", entry.key), (x, y));
        }
        x -= GAP + FIELD.0;
        if hidden {
            form.pen.faded(0.45, |pen| plain_field(pen, (x, y), t("Add Alias")));
        } else {
            self.alias(form, row, entry, (x, y));
        }
        let left = IN + PIC + GAP;
        let max = x - left - GAP;
        if let Some(more) = more {
            form.pen.cut(left, row.y + 10.5, max, &entry.name, ROW, ink::LABEL);
            form.pen.cut(left, row.y + 28.0, max, more, SMALL, ink::LABEL_2);
        } else {
            form.title(row, left, &entry.name, max);
        }
    }

    /// The field for an entry's alias.
    fn alias(&mut self, form: &mut Form<'_, '_, '_>, row: Row, entry: &Entry, at: (f32, f32)) {
        const FIELD_PART: u8 = 21;
        const CROSS_PART: u8 = 22;
        let (x, y) = at;
        let own = |place: &mut Place| matches!(place, Place::Alias(key) if *key == entry.key);
        let set = entry.alias.as_ref().map_or("", |(alias, _)| alias);
        let area = form.area(row, FIELD_PART, rect(x, y, FIELD.0, FIELD.1));
        let typing = self.typing.as_mut().is_some_and(own);
        let empty = if typing { self.draft.text().is_empty() } else { set.is_empty() };
        plain_field(form.pen, at, if empty { t("Add Alias") } else { "" });
        let text = rect(x + 7.0, y + 5.0, FIELD.0 - if empty { 14.0 } else { 29.0 }, 14.0);
        match area.filter(|area| typing || form.pen.struck(area)) {
            Some(area) => self.field(form, &area, &Place::Alias(entry.key.clone()), text, NOTE.size),
            None => {
                form.pen.cut(text.x, text.y, text.w, set, NOTE, ink::LABEL);
            }
        }
        let cross = (CROSS, NOTE, ink::LABEL_3);
        if !empty && form.mini(row, CROSS_PART, (x + FIELD.0 - 24.5, y), cross) {
            self.typing.take_if(own);
            self.store.put(&format!("alias.{}", entry.key), "");
        }
    }
}
