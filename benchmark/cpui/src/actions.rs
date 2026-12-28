//! System actions: what is asked before one is done, and what is told when it has ended.

use crate::dialog::{More, Question, Style};
use crate::hud::Level;
use crate::items::{ACTIONS, Own};
use crate::mac;
use crate::screen::{Ask, Then};
use crate::words::{t, tf};

/// The action an entry's id names.
pub fn named(id: &str) -> Option<&'static Own> {
    let id = id.strip_prefix("system-action:")?;
    ACTIONS.iter().find(|action| action.0 == id)
}

/// Does the action, unless something is to be asked first.
pub fn run(action: &'static Own) -> Then {
    let asks = match action.0 {
        "restart" | "shut-down" | "log-out" | "set-volume" => true,
        "empty-trash" => mac::trash_asks(),
        "quit-all-apps" if mac::quits() == 0 => return Then::Stay,
        "quit-all-apps" => true,
        _ => false,
    };
    if asks {
        return Then::Ask(Ask::Action(action));
    }
    mac::action(action.0, 0.0);
    Then::Stay
}

pub fn question(&(id, name, symbol, _): &Own) -> Question {
    let saves = "Applications with unsaved changes may ask you to save.";
    let (title, message) = match id {
        "set-volume" => {
            return Question {
                symbol: "speaker.wave.2",
                title: t("Set Volume").into(),
                message: t("Choose the output volume.").into(),
                yes: t("Set Volume"),
                no: t("Cancel"),
                style: Style::Plain,
                // From where it is, so that opening it by mistake changes nothing.
                more: More::Level(mac::volume()),
            };
        }
        "quit-all-apps" => (
            tf("Quit %lld applications?", &[&mac::quits().to_string()]),
            "Applications with unsaved changes will ask you to save.",
        ),
        "restart" => (t("Restart your Mac?").into(), saves),
        "shut-down" => (t("Shut down your Mac?").into(), saves),
        "log-out" => (t("Log out now?").into(), saves),
        _ => (t("Empty Trash?").into(), "The items in the Trash will be permanently deleted."),
    };
    Question {
        symbol,
        title: title.into(),
        message: t(message).into(),
        yes: t(if id == "quit-all-apps" { "Quit All" } else { name }),
        no: t("Cancel"),
        style: Style::Grave,
        more: More::Nothing,
    }
}

/// Takes the answer yes.
pub fn answered(action: &Own, more: &More) {
    let value = if let More::Level(level) = *more { level } else { 0.0 };
    mac::action(action.0, value);
}

/// What the volume is now, as an event has it: percent, a tab, and 1 when it is muted.
pub fn volume(told: &str) -> Level {
    let (level, muted) = told.split_once('\t').unwrap_or((told, ""));
    Level::Volume {
        level: level.parse().unwrap_or(0.0) / 100.0,
        muted: muted == "1",
    }
}

/// A line of the words and, after a tab, what goes in it.
pub fn line(told: &str) -> String {
    let (line, part) = told.split_once('\t').unwrap_or((told, ""));
    tf(line, &[part])
}

/// Tells why an action failed, and leads to the switch in System Settings that would let it work.
pub fn failure(told: &str) -> Option<(Question, Option<Ask>)> {
    const PANES: [(&str, &str); 3] = [
        ("Accessibility settings", "Privacy_Accessibility"),
        ("Automation settings", "Privacy_Automation"),
        ("Bluetooth permission", "Privacy_Bluetooth"),
    ];
    let (id, why) = told.split_once('\t')?;
    let &(_, name, symbol, _) = ACTIONS.iter().find(|action| action.0 == id)?;
    let pane = PANES.iter().find(|(says, _)| why.contains(says)).map(|&(_, pane)| pane);
    let question = Question {
        symbol,
        title: tf("“%@” Failed", &[t(name)]).into(),
        message: line(why).into(),
        yes: t(if pane.is_some() { "Open System Settings…" } else { "OK" }),
        no: if pane.is_some() { t("OK") } else { "" },
        style: Style::Failed,
        more: More::Nothing,
    };
    Some((question, pane.map(Ask::Privacy)))
}

/// Opens a pane of the privacy settings.
pub fn open_privacy(pane: &str) {
    mac::open(&format!("x-apple.systempreferences:com.apple.preference.security?{pane}"));
}
