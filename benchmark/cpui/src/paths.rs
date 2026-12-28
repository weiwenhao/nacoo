//! What a file's path says of it.

use std::sync::LazyLock;

use crate::mac;
use crate::words::t;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Sort {
    Image,
    Movie,
    Audio,
    Pdf,
    Other,
}

pub fn name(path: &str) -> &str {
    path.rsplit('/').next().unwrap_or(path)
}

pub fn folder(path: &str) -> &str {
    match path.rsplit_once('/') {
        Some(("", _)) | None => "/",
        Some((folder, _)) => folder,
    }
}

fn home() -> &'static str {
    static HOME: LazyLock<String> = LazyLock::new(|| mac::folder(mac::Folder::Home));
    &HOME
}

/// With `~` for the user's folder.
pub fn short(path: &str) -> String {
    match path.strip_prefix(home()) {
        Some(rest) if rest.is_empty() || rest.starts_with('/') => format!("~{rest}"),
        _ => path.to_owned(),
    }
}

/// The other way round.
pub fn full(path: &str) -> String {
    match path.strip_prefix('~') {
        Some(rest) => format!("{}{rest}", home()),
        None => path.to_owned(),
    }
}

/// The app this program is in, or the program itself.
pub fn own() -> &'static str {
    static OWN: LazyLock<String> = LazyLock::new(|| {
        let own = std::env::current_exe().unwrap_or_default();
        let app = own.ancestors().find(|path| path.extension().is_some_and(|end| end == "app"));
        app.unwrap_or(&own).to_string_lossy().into_owned()
    });
    &OWN
}

/// The part of a name after its last point, in small letters.
fn ending(path: &str) -> String {
    name(path).rsplit_once('.').map_or(String::new(), |(_, end)| end.to_ascii_lowercase())
}

pub fn sort(path: &str) -> Sort {
    match ending(path).as_str() {
        "png" | "jpg" | "jpeg" | "gif" | "heic" | "heif" | "tiff" | "tif" | "bmp" | "webp" | "icns"
        | "ico" | "svg" | "psd" | "raw" | "cr2" | "nef" | "dng" | "avif" | "jp2" => Sort::Image,
        "mov" | "mp4" | "m4v" | "avi" | "mkv" | "mpg" | "mpeg" | "webm" | "wmv" | "flv" | "3gp" => {
            Sort::Movie
        }
        "mp3" | "m4a" | "wav" | "aif" | "aiff" | "aac" | "flac" | "ogg" | "caf" | "mid" | "midi" => {
            Sort::Audio
        }
        "pdf" => Sort::Pdf,
        _ => Sort::Other,
    }
}

/// Whether the system's preview shows more of it than an icon.
pub fn previews(path: &str) -> bool {
    const ENDINGS: &str = " txt text md markdown json rtf html htm xhtml plist csv tsv log xml yaml yml \
        toml ini conf sh py js css c h m mm cpp hpp cc swift go rs java kt rb php pl lua sql strings \
        ttf otf ttc woff webarchive usd usda usdc usdz reality scn ply stl dae ics eml emlx odt cer \
        crt p12 pfx doc dot xls xlt ppt pot pps docx docm dotx dotm xlsx xlsm xltx xltm pptx pptm \
        ppsx ppsm potx potm pages numbers key ";
    let ending = ending(path);
    let known = || ENDINGS.split_ascii_whitespace().any(|known| known == ending);
    sort(path) != Sort::Other || known()
}

/// Whether it is to be read to tell if it is a text: no other program shows it, and it is not one
/// of those in which the text stands between marks.
pub fn may_be_text(path: &str) -> bool {
    const MARKED: [&str; 13] = [
        "rtf", "rtfd", "html", "htm", "xhtml", "webarchive", "ics", "eml", "emlx", "vcf", "doc", "xls",
        "ppt",
    ];
    sort(path) == Sort::Other && !MARKED.contains(&&*ending(path))
}

impl Sort {
    pub fn symbol(self) -> &'static str {
        match self {
            Sort::Image => "photo",
            Sort::Movie => "film",
            Sort::Audio => "waveform",
            Sort::Pdf => "doc.richtext",
            Sort::Other => "doc",
        }
    }

    pub fn title(self) -> &'static str {
        match self {
            Sort::Image => t("Image"),
            Sort::Movie => t("Movie"),
            Sort::Audio => t("Audio"),
            Sort::Pdf => "PDF",
            Sort::Other => t("File"),
        }
    }
}
