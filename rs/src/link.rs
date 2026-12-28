//! Links, `nacoo://<kind>/<id>`: what they name, and which of them ask before they run.

use crate::dialog::{More, Question, Style};
use crate::items::{Entry, Kind};
use crate::words::{t, tf};

const SCHEME: &str = "nacoo:";

#[derive(Debug, PartialEq)]
pub enum Link {
    Launcher,
    /// A page of the settings.
    Settings(String),
    /// The key of an entry of this kind.
    Entry(Kind, String),
}

/// What the kinds are called in links.
fn host(kind: Kind) -> &'static str {
    match kind {
        Kind::App => "app",
        Kind::Pane => "pane",
        Kind::Action => "system-action",
        Kind::Command => "command",
    }
}

impl Link {
    pub fn read(link: &str) -> Option<Link> {
        let rest = link.get(..SCHEME.len()).filter(|s| s.eq_ignore_ascii_case(SCHEME));
        let rest = rest.map(|_| link[SCHEME.len()..].trim_start_matches("//"))?;
        let (first, id) = rest.split_once('/').unwrap_or((rest, ""));
        let (first, id) = (first.to_ascii_lowercase(), decoded(id)?);
        match (&*first, &*id) {
            ("" | "search", "") | ("command", "launcher") => return Some(Link::Launcher),
            (_, "") => return None,
            ("settings", _) => return Some(Link::Settings(id.to_lowercase())),
            _ => {}
        }
        let kind = Kind::ALL.into_iter().find(|&kind| host(kind) == first)?;
        let key = match kind {
            Kind::App | Kind::Pane => id,
            Kind::Action | Kind::Command => format!("{first}:{id}"),
        };
        Some(Link::Entry(kind, key))
    }

    /// The link that does what the entry does.
    pub fn to(entry: &Entry) -> String {
        let host = host(entry.kind);
        let own = entry.key.strip_prefix(host).and_then(|rest| rest.strip_prefix(':'));
        format!("{SCHEME}//{host}/{}", encoded(own.unwrap_or(&entry.key)))
    }
}

/// Opening a screen of ours or a pane harms nobody. What acts outside asks first, as any web page
/// can have such a link.
pub fn asks(entry: &Entry) -> bool {
    match entry.kind {
        Kind::App | Kind::Action => true,
        Kind::Pane => false,
        Kind::Command => matches!(&*entry.id, "command:quit" | "command:paste-sequentially"),
    }
}

pub fn question(entry: &Entry) -> Question {
    let trust = "An app or web page asked nacoo to run this. Allow only links you trust.";
    Question {
        symbol: "link",
        title: tf("Run “%@” from a link?", &[&entry.name]).into(),
        message: t(trust).into(),
        yes: t("Run Once"),
        no: t("Cancel"),
        style: Style::Wary,
        more: More::Nothing,
    }
}

/// As the path of a link.
fn encoded(id: &str) -> String {
    let mut out = String::with_capacity(id.len());
    for byte in id.bytes() {
        if byte.is_ascii_alphanumeric() || b"-._~!$&'()*+,/:;=@".contains(&byte) {
            out.push(byte.into());
        } else {
            out.push_str(&format!("%{byte:02X}"));
        }
    }
    out
}

pub fn decoded(path: &str) -> Option<String> {
    let mut out = Vec::with_capacity(path.len());
    let mut rest = path.as_bytes();
    while let [byte, after @ ..] = rest {
        rest = after;
        if *byte == b'%' {
            let (digits, after) = rest.split_at_checked(2)?;
            out.push(u8::from_str_radix(str::from_utf8(digits).ok()?, 16).ok()?);
            rest = after;
        } else {
            out.push(*byte);
        }
    }
    String::from_utf8(out).ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn links_name_entries() {
        let entry = |kind, key: &str| Some(Link::Entry(kind, key.to_owned()));
        let app = "nacoo://app/com.apple.Safari";
        assert_eq!(Link::read(app), entry(Kind::App, "com.apple.Safari"));
        let path = "nacoo://app//Applications/My%20App.app";
        assert_eq!(Link::read(path), entry(Kind::App, "/Applications/My App.app"));
        let action = "NACOO://system-action/sleep";
        assert_eq!(Link::read(action), entry(Kind::Action, "system-action:sleep"));
        let command = "nacoo://command/quit";
        assert_eq!(Link::read(command), entry(Kind::Command, "command:quit"));
    }

    #[test]
    fn links_open_the_launcher_and_the_settings() {
        for link in ["nacoo:", "nacoo://", "nacoo://search", "nacoo://command/launcher"] {
            assert_eq!(Link::read(link), Some(Link::Launcher));
        }
        let page = Link::Settings("general".to_owned());
        assert_eq!(Link::read("nacoo://settings/general"), Some(page));
    }

    #[test]
    fn others_name_nothing() {
        for link in ["", "http://command/quit", "nacoo://app", "nacoo://note/x", "nacoo://app/%zz"] {
            assert_eq!(Link::read(link), None);
        }
    }
}
