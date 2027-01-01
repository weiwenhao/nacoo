//! `native/mac.h` for Rust: what nacoo asks of macOS.
//!
//! Everything here is called from the main thread.

use std::ffi::{CStr, CString, c_char, c_void};
use std::ops::Deref;
use std::os::unix::ffi::OsStrExt;
use std::path::Path;
use std::sync::{Arc, LazyLock};
use std::time::{Duration, Instant};
use std::{ptr, slice};

use crate::own_text;

/// The declarations as they stand in the header.
mod ffi {
    use std::ffi::{c_char, c_void};

    #[repr(C)]
    pub struct Img {
        pub rgba: *mut u8,
        pub w: i32,
        pub h: i32,
        pub x: f32,
        pub y: f32,
        pub width: f32,
        pub height: f32,
    }

    /// What a picture is asked for by, beside its name or text; see `native/early.m`.
    #[repr(C)]
    #[derive(Default)]
    pub struct Ask {
        pub kind: i32,
        pub weight: i32,
        pub flags: i32,
        pub size: f32,
        pub more: f32,
        pub color: u32,
        pub other: u32,
    }

    unsafe extern "C" {
        pub fn mac_free(p: *mut c_void);
        pub fn mac_room_free(p: *mut c_void);
        pub fn mac_text(
            s: *const c_char,
            n: i32,
            size: f32,
            weight: i32,
            flags: i32,
            max: f32,
            color: u32,
            out: *mut Img,
        );
        pub fn mac_text_width(s: *const c_char, n: i32, size: f32, weight: i32, flags: i32) -> f32;
        pub fn mac_text_carets(
            s: *const c_char,
            n: i32,
            size: f32,
            weight: i32,
            flags: i32,
            out: *mut f32,
        );
        pub fn mac_paragraph(
            s: *const c_char,
            n: i32,
            size: f32,
            weight: i32,
            flags: i32,
            width: f32,
            lines: i32,
            leading: f32,
            color: u32,
            out: *mut Img,
        );
        /// Of `mac_in.h`.
        pub fn mac_early(a: *const Ask, s: *const c_char, n: i32, out: *mut Img) -> i32;
        pub fn mac_symbol(
            name: *const c_char,
            size: f32,
            weight: i32,
            flags: i32,
            fit: f32,
            color: u32,
            out: *mut Img,
        );
        pub fn mac_tile(
            symbol: *const c_char,
            top: u32,
            bottom: u32,
            side: f32,
            extent: f32,
            out: *mut Img,
        );
        pub fn mac_icon(path: *const c_char, side: f32, out: *mut Img);
        pub fn mac_file_icon(path: *const c_char, side: f32, out: *mut Img);
        pub fn mac_picture(path: *const c_char, w: f32, h: f32, out: *mut Img);

        pub fn mac_listen();
        pub fn mac_app(role: i32);
        pub fn mac_dark() -> i32;
        pub fn mac_look(look: i32);
        pub fn mac_color(name: *const c_char) -> u32;
        pub fn mac_motion(on: i32);
        pub fn mac_panel(title: *const c_char, w: f32, h: f32, radius: f32) -> i32;
        pub fn mac_panel_show();
        pub fn mac_flush();
        pub fn mac_together(later: i32);
        pub fn mac_panel_hide(give_back: i32);
        pub fn mac_panel_height(h: f32);
        pub fn mac_panel_drag() -> i32;
        pub fn mac_panel_follow(on: i32);
        pub fn mac_panel_at(display: *const c_char, x: f32, y: f32, middle: i32);
        pub fn mac_glass(slot: i32, shown: i32, x: f32, y: f32, w: f32, h: f32, radius: f32);
        pub fn mac_glass_pixels(slot: i32, px: *const u32, w: i32, h: i32);
        pub fn mac_glass_pop(slot: i32, scale: f32, opacity: f32, x: f32, y: f32);
        pub fn mac_caret(slot: i32, x: f32, y: f32, w: f32, h: f32, color: u32, since: f64, under: f32);
        pub fn mac_compact(shown: i32, buttons: i32, chosen: i32);
        pub fn mac_compact_shape(wide: f32, buttons: *const f32, n: i32, melt: f32);
        pub fn mac_float(which: i32, shown: i32, w: f32, h: f32, radius: f32);
        pub fn mac_float_pixels(which: i32, px: *const u32, w: i32, h: i32);
        pub fn mac_field(text: *const c_char, x: f32, y: f32, w: f32, h: f32, size: f32);
        pub fn mac_field_text() -> *mut c_char;
        pub fn mac_window(title: *const c_char, w: f32, h: f32, sidebar: f32) -> i32;
        pub fn mac_window_name(title: *const c_char);
        pub fn mac_guide(title: *const c_char, w: f32, h: f32) -> i32;
        pub fn mac_guide_open(opening: i32, x: f32, y: f32, side: f32) -> f32;
        pub fn mac_still() -> i32;
        pub fn mac_glass_tint(slot: i32, color: u32);
        pub fn mac_popup(items: *const c_char, chosen: i32, x: f32, y: f32) -> i32;
        pub fn mac_choose(kind: i32) -> *mut c_char;
        pub fn mac_menu_bar(items: *const c_char);

        pub fn mac_data(which: i32, n: *mut i64) -> *const c_char;
        pub fn mac_language(name: *const c_char);
        pub fn mac_languages() -> *mut c_char;
        pub fn mac_fold(s: *const c_char, n: i32) -> *mut c_char;
        pub fn mac_fold_name(s: *const c_char, n: i32) -> *mut c_char;
        pub fn mac_latin(s: *const c_char, n: i32) -> *mut c_char;
        pub fn mac_compare(a: *const c_char, na: i32, b: *const c_char, nb: i32) -> i32;
        pub fn mac_compare_plain(a: *const c_char, na: i32, b: *const c_char, nb: i32) -> i32;

        pub fn mac_next(value: *mut i32, text: *mut *mut c_char) -> i32;
        pub fn mac_tell(what: *const c_char);
        pub fn mac_tick(ms: i32);

        pub fn mac_scan(folders: *const c_char) -> i32;
        pub fn mac_apps() -> *mut c_char;
        pub fn mac_running() -> *mut c_char;
        pub fn mac_target() -> *mut c_char;
        pub fn mac_quits() -> i32;
        pub fn mac_open(what: *const c_char) -> i32;
        pub fn mac_toggle(path: *const c_char);
        pub fn mac_reveal(path: *const c_char);
        pub fn mac_quit(path: *const c_char, force: i32);
        pub fn mac_restart(path: *const c_char);
        pub fn mac_trash(path: *const c_char) -> i32;
        pub fn mac_why() -> *mut c_char;

        pub fn mac_helper(argc: i32, argv: *const *const c_char) -> i32;
        pub fn mac_warm();
        pub fn mac_index(
            roots: *const c_char,
            ignores: *const c_char,
            hidden: i32,
            out: *const c_char,
        );
        pub fn mac_index_anew();
        pub fn mac_index_count();
        pub fn mac_index_hold();
        pub fn mac_index_part(part: i32, n: *mut i64) -> *const u8;
        pub fn mac_index_release();
        pub fn mac_map(path: *const c_char, n: *mut i64) -> *const u8;
        pub fn mac_unmap(p: *const u8, n: i64);
        pub fn mac_facts(path: *const c_char) -> *mut c_char;
        pub fn mac_real(path: *const c_char) -> *mut c_char;
        pub fn mac_thumb(path: *const c_char, w: f32, h: f32, own: i32);
        pub fn mac_thumb_take(path: *const c_char, out: *mut Img) -> i32;
        pub fn mac_quick_look(path: *const c_char);
        pub fn mac_quick_looking() -> i32;
        pub fn mac_share(path: *const c_char, x: f32, y: f32, w: f32, h: f32);

        pub fn mac_clip_watch(on: i32, folder: *const c_char, except: *const c_char);
        pub fn mac_clip_text(s: *const c_char, n: i32);
        pub fn mac_clip_files(paths: *const c_char) -> i32;
        pub fn mac_clip_image(path: *const c_char) -> i32;
        pub fn mac_paste(delay: i32) -> i32;

        pub fn mac_hotkey(id: i32, code: i32, mods: i32) -> i32;
        pub fn mac_key_name(code: i32) -> *mut c_char;
        pub fn mac_record(on: i32);
        pub fn mac_key_taken(code: i32, mods: i32) -> i32;
        pub fn mac_spotlight(set: i32) -> i32;

        pub fn mac_action(what: *const c_char, value: f32);
        pub fn mac_volume(level: *mut f32) -> i32;
        pub fn mac_trash_asks() -> i32;
        pub fn mac_allowed(what: i32, ask: i32) -> i32;
        pub fn mac_login_item(set: i32) -> i32;

        pub fn mac_date(when: f64, style: i32) -> *mut c_char;
        pub fn mac_bytes(n: i64) -> *mut c_char;
        pub fn mac_region() -> *mut c_char;
        pub fn mac_ahead(zone: *const c_char, when: f64) -> i32;
        pub fn mac_moment(when: f64, zone: *const c_char, letters: *const c_char, fit: i32, locale: *const c_char) -> *mut c_char;
        pub fn mac_days_away(days: i32, locale: *const c_char) -> *mut c_char;
        pub fn mac_kind(path: *const c_char) -> *mut c_char;
        pub fn mac_app_named(bundle: *const c_char) -> *mut c_char;
        pub fn mac_folder(which: i32) -> *mut c_char;
    }

    // Core Foundation, for the turns of the main thread's loop.
    pub type Observer = extern "C" fn(*mut c_void, usize, *mut c_void);

    unsafe extern "C" {
        pub static kCFRunLoopCommonModes: *const c_void;
        pub fn CFRunLoopGetMain() -> *mut c_void;
        pub fn CFRunLoopObserverCreate(
            allocator: *const c_void,
            activities: usize,
            repeats: u8,
            order: isize,
            callout: Observer,
            context: *const c_void,
        ) -> *mut c_void;
        pub fn CFRunLoopAddObserver(run_loop: *mut c_void, observer: *mut c_void, mode: *const c_void);
    }
}

/// `s` with the zero C wants at its end; what has one inside names nothing.
fn c(s: &str) -> CString {
    CString::new(s).unwrap_or_default()
}

fn len(s: &str) -> i32 {
    i32::try_from(s.len()).unwrap_or(i32::MAX)
}

/// Takes over a string of the library.
fn owned(s: *mut c_char) -> String {
    if s.is_null() {
        return String::new();
    }
    // SAFETY: the library gives strings that end with a zero and are the caller's to free.
    unsafe {
        let text = CStr::from_ptr(s).to_string_lossy().into_owned();
        ffi::mac_free(s.cast());
        text
    }
}

// --- text and pictures ------------------------------------------------------------------------

/// Pixels to a point, in every picture.
pub const SCALE: f32 = 2.0;

/// How a text is set: size in points, weight 100–900 and the flags below.
#[derive(Clone, Copy, Default, PartialEq)]
pub struct Font {
    pub size: f32,
    pub weight: i32,
    pub flags: i32,
}

impl Font {
    pub const fn new(size: f32, weight: i32) -> Font {
        Font {
            size,
            weight,
            flags: 0,
        }
    }

    pub const fn with(self, flags: i32) -> Font {
        Font { flags, ..self }
    }

    pub fn key(self) -> (u32, i32, i32) {
        (self.size.to_bits(), self.weight, self.flags)
    }
}

pub const MONO: i32 = 1;
pub const DIGITS: i32 = 4;
pub const MIDDLE: i32 = 8;
pub const CENTER: i32 = 16;
/// The user's font for plain text files.
pub const FIXED: i32 = 256;
/// The system draws it whatever it is.
pub const NATIVE: i32 = 512;
/// For symbols: the system's small ones of a font, and their lesser parts paler.
pub const SMALL: i32 = 1;
pub const LAYERS: i32 = 128;

/// A picture, not premultiplied, two pixels to a point.
#[derive(Default)]
pub struct Image {
    pub rgba: Option<Arc<[u8]>>,
    pub w: u32,
    pub h: u32,
    /// Where its top left goes from the place asked for, in points.
    pub x: f32,
    pub y: f32,
    /// The size of what is drawn in it.
    pub width: f32,
    pub height: f32,
}

fn image(make: impl FnOnce(*mut ffi::Img)) -> Image {
    let mut out = ffi::Img {
        rgba: ptr::null_mut(),
        w: 0,
        h: 0,
        x: 0.0,
        y: 0.0,
        width: 0.0,
        height: 0.0,
    };
    make(&raw mut out);
    let (w, h) = (out.w.max(0) as u32, out.h.max(0) as u32);
    let rgba = (!out.rgba.is_null()).then(|| {
        // SAFETY: the library gives w × h pixels of four bytes, the caller's to free.
        unsafe {
            let pixels = Arc::from(slice::from_raw_parts(out.rgba, w as usize * h as usize * 4));
            ffi::mac_room_free(out.rgba.cast());
            pixels
        }
    });
    Image {
        rgba,
        w,
        h,
        x: out.x,
        y: out.y,
        width: out.width,
        height: out.height,
    }
}

/// The form of what `note` writes, which changes with it.
const NOTE: u32 = 1;

/// Writes something down in the file of the first pictures, which the library writes once the panel is
/// there, under a `kind` that is none of its pictures.
pub fn note(kind: i32, what: &[u8]) {
    let ask = ffi::Ask {
        kind,
        other: NOTE,
        ..ffi::Ask::default()
    };
    // SAFETY: the bytes are given with their length; there is no picture of this kind.
    image(|out| unsafe {
        ffi::mac_early(&raw const ask, what.as_ptr().cast(), what.len() as i32, out);
    });
}

/// What `note` wrote down in the file: after 4 bytes for its form each entry is an ask, a length, so
/// many bytes and a 0.
pub fn noted(file: &[u8], kind: i32) -> Option<Vec<u8>> {
    const ASK: usize = size_of::<ffi::Ask>();
    let mut rest = file.get(4..)?;
    loop {
        let number = |at: usize| Some(i32::from_ne_bytes(rest.get(at..at + 4)?.try_into().ok()?));
        let what = rest.get(ASK + 4..)?;
        let len = usize::try_from(number(ASK)?).ok()?;
        if number(0)? == kind && number(ASK - 4)? == NOTE as i32 {
            return what.get(..len).map(<[u8]>::to_vec);
        }
        rest = what.get(len + 1..)?;
    }
}

/// One line, cut with an ellipsis past `max` points unless that is 0.
pub fn text(s: &str, font: Font, max: f32, color: u32) -> Image {
    let Font {
        size,
        weight,
        flags,
    } = font;
    let flags = flags & !NATIVE;
    // SAFETY: the string is given with its length.
    image(|out| unsafe {
        ffi::mac_text(s.as_ptr().cast(), len(s), size, weight, flags, max, color, out);
    })
}

pub fn text_width(s: &str, font: Font) -> f32 {
    if own_text::ours(s, font) {
        return own_text::width(s, font);
    }
    let flags = font.flags & !NATIVE;
    // SAFETY: the string is given with its length.
    unsafe { ffi::mac_text_width(s.as_ptr().cast(), len(s), font.size, font.weight, flags) }
}

/// Where a caret stands before each byte of `s` and after the last.
pub fn text_carets(s: &str, font: Font, out: &mut Vec<f32>) {
    if own_text::ours(s, font) {
        return own_text::carets(s, font, out);
    }
    out.clear();
    out.resize(s.len() + 1, 0.0);
    // SAFETY: `out` has the n + 1 places that are written.
    unsafe {
        ffi::mac_text_carets(
            s.as_ptr().cast(),
            len(s),
            font.size,
            font.weight,
            font.flags,
            out.as_mut_ptr(),
        );
    }
}

/// Lines broken at `width`, at most `lines` unless that is 0, `leading` from one to the next.
pub fn paragraph(s: &str, font: Font, width: f32, lines: i32, leading: f32, color: u32) -> Image {
    let Font {
        size,
        weight,
        flags,
    } = font;
    let s_ptr = s.as_ptr().cast();
    // SAFETY: the string is given with its length.
    image(|out| unsafe {
        ffi::mac_paragraph(s_ptr, len(s), size, weight, flags, width, lines, leading, color, out);
    })
}

/// An SF Symbol; one of ours, which begins with a colon, fills a square of the font's size.
pub fn symbol(name: &str, font: Font, color: u32) -> Image {
    let fit = if name.starts_with(':') { font.size } else { 0.0 };
    let name = c(name);
    let Font {
        size,
        weight,
        flags,
    } = font;
    // SAFETY: the name ends with a zero.
    image(|out| unsafe { ffi::mac_symbol(name.as_ptr(), size, weight, flags, fit, color, out) })
}

/// A symbol on a rounded tile, like the icons of apps.
pub fn tile(symbol: &str, (top, bottom): (u32, u32), side: f32, extent: f32) -> Image {
    let symbol = c(symbol);
    // SAFETY: the name ends with a zero.
    image(|out| unsafe { ffi::mac_tile(symbol.as_ptr(), top, bottom, side, extent, out) })
}

/// The icon of an app or file, or of a type after a colon.
pub fn icon(path: &str, side: f32) -> Image {
    let path = c(path);
    // SAFETY: the path ends with a zero.
    image(|out| unsafe { ffi::mac_icon(path.as_ptr(), side, out) })
}

/// The icon of a file, as large as others whatever share of it is painted.
pub fn file_icon(path: &str, side: f32) -> Image {
    let path = c(path);
    // SAFETY: the path ends with a zero.
    image(|out| unsafe { ffi::mac_file_icon(path.as_ptr(), side, out) })
}

/// The picture in a file, scaled down to fit.
pub fn picture(path: &str, (w, h): (f32, f32)) -> Image {
    let path = c(path);
    // SAFETY: the path ends with a zero.
    image(|out| unsafe { ffi::mac_picture(path.as_ptr(), w, h, out) })
}

// --- windows ----------------------------------------------------------------------------------

pub enum Role {
    Launcher = 0,
    Settings = 1,
    Guide = 2,
}

/// Takes what the system tells from here on: the link the program was opened with comes while the
/// engine starts.
pub fn listen() {
    // SAFETY: no pointers.
    unsafe { ffi::mac_listen() }
}

pub fn app(role: Role) {
    // SAFETY: no pointers.
    unsafe { ffi::mac_app(role as i32) }
}

pub fn dark() -> bool {
    // SAFETY: no pointers.
    unsafe { ffi::mac_dark() != 0 }
}

/// 0 the system's, 1 light, 2 dark.
pub fn look(look: i32) {
    // SAFETY: no pointers.
    unsafe { ffi::mac_look(look) }
}

/// A color of the system by its name in AppKit, in the look of now: 0xAARRGGBB.
pub fn color(name: &CStr) -> u32 {
    // SAFETY: the name ends with a zero.
    unsafe { ffi::mac_color(name.as_ptr()) }
}

/// Whether windows come and go with an animation.
pub fn motion(on: bool) {
    // SAFETY: no pointers.
    unsafe { ffi::mac_motion(on.into()) }
}

/// The engine's window of this title becomes the launcher's panel; false when there is none.
pub fn panel(title: &str, (w, h): (f32, f32), radius: f32) -> bool {
    let title = c(title);
    // SAFETY: the title ends with a zero.
    unsafe { ffi::mac_panel(title.as_ptr(), w, h, radius) != 0 }
}

pub fn panel_show() {
    // SAFETY: no pointers.
    unsafe { ffi::mac_panel_show() }
}

/// Before a frame: all it changes, the engine's picture, the glass and what is on it, the caret,
/// comes on the screen in one piece, once the engine is done with it.
pub fn together() {
    // SAFETY: no pointers.
    unsafe { ffi::mac_together(1) }
}

/// Sends it there now: for a window that shows right after.
pub fn flush() {
    // SAFETY: no pointers.
    unsafe { ffi::mac_flush() }
}

pub fn panel_hide(give_back: bool) {
    // SAFETY: no pointers.
    unsafe { ffi::mac_panel_hide(give_back.into()) }
}

pub fn panel_height(h: f32) {
    // SAFETY: no pointers.
    unsafe { ffi::mac_panel_height(h) }
}

/// From a press: the panel follows the pointer until that is released. `Event::Moved` tells where
/// to.
pub fn panel_drag() {
    // SAFETY: no pointers.
    unsafe { ffi::mac_panel_drag() };
}

/// Whether the panel comes on the display the pointer is on, or on that of the menu bar.
pub fn panel_follow(pointer: bool) {
    // SAFETY: no pointers.
    unsafe { ffi::mac_panel_follow(pointer.into()) }
}

/// Where the panel was put on a display.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Place {
    /// Right of the display's left edge and down from its top.
    pub at: (f32, f32),
    /// Open, it stands in the display's middle, whatever `at` is.
    pub middle: bool,
}

/// The places where the panel comes, of the displays that have one of their own.
pub fn panel_places<'a>(places: impl IntoIterator<Item = (&'a str, Place)>) {
    // SAFETY: null forgets all.
    unsafe { ffi::mac_panel_at(ptr::null(), 0.0, 0.0, 0) };
    for (display, Place { at, middle }) in places {
        let display = c(display);
        // SAFETY: the name ends with a zero.
        unsafe { ffi::mac_panel_at(display.as_ptr(), at.0, at.1, middle.into()) };
    }
}

/// Glass over the engine's picture; `None` takes it away.
pub fn glass(slot: i32, place: Option<cpui::Rect>, radius: f32) {
    let r = place.unwrap_or(cpui::Rect::new(0.0, 0.0, 0.0, 0.0));
    // SAFETY: no pointers.
    unsafe { ffi::mac_glass(slot, place.is_some().into(), r.x, r.y, r.w, r.h, radius) }
}

/// What lies on a piece of glass: 0xAARRGGBB, premultiplied.
pub fn glass_pixels(slot: i32, pixels: &[u32], width: usize) {
    if pixels.is_empty() {
        return;
    }
    // SAFETY: as many pixels as width × height says.
    unsafe {
        ffi::mac_glass_pixels(slot, pixels.as_ptr(), width as i32, (pixels.len() / width) as i32);
    }
}

/// How large and how strong a piece of glass is with what lies on it, while it comes and goes;
/// `around` is the place of the window that stays.
pub fn glass_pop(slot: i32, scale: f32, opacity: f32, around: (f32, f32)) {
    // SAFETY: no pointers.
    unsafe { ffi::mac_glass_pop(slot, scale, opacity, around.0, around.1) }
}

/// Where the next letter goes.
pub struct Caret {
    pub place: cpui::Rect,
    /// 0xAARRGGBB.
    pub color: u32,
    /// When it was last typed at or moved: from then on it blinks.
    pub since: Instant,
}

/// Shows the caret over the engine's picture, or on the menu's glass if that is the slot, and of no
/// other field. The window server blinks it, so no frame is due for it. It dissolves above `under`.
pub fn caret(slot: i32, caret: Option<Caret>, under: f32) {
    static START: LazyLock<Instant> = LazyLock::new(Instant::now);
    // SAFETY: no pointers.
    unsafe {
        match caret {
            Some(Caret { place: r, color, since }) => {
                let since = since.saturating_duration_since(*START).as_secs_f64();
                ffi::mac_caret(slot, r.x, r.y, r.w, r.h, color, since, under);
            }
            None => ffi::mac_caret(0, 0.0, 0.0, 0.0, 0.0, 0, 0.0, 0.0),
        }
    }
}

/// The launcher folded to its search field beside so many round buttons, one of them tinted.
pub fn compact(buttons: Option<usize>, chosen: Option<usize>) {
    let chosen = chosen.map_or(-1, |i| i as i32);
    // SAFETY: no pointers.
    unsafe { ffi::mac_compact(buttons.is_some().into(), buttons.unwrap_or(0) as i32, chosen) }
}

/// The same while the buttons come out: how wide the search field is, and of each button the middle
/// and the scale; neighbors nearer than half of `melt` are one drop. `None` is how they rest.
pub fn compact_shape(wide: f32, buttons: Option<&[[f32; 2]]>, melt: f32) {
    let (start, n) = buttons.map_or((ptr::null(), 0), |all| (all.as_ptr(), all.len()));
    // SAFETY: as many pairs of numbers as `n` says.
    unsafe { ffi::mac_compact_shape(wide, start.cast(), n as i32, melt) }
}

/// The windows of their own, over all others.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Float {
    /// In the middle of the screen; takes the keyboard.
    Dialog = 0,
    /// A line of text over the lower edge.
    Note = 1,
    /// The volume.
    Level = 2,
}

/// Shows such a window at this size, or takes it away.
pub fn float(which: Float, size: Option<(f32, f32)>, radius: f32) {
    let (w, h) = size.unwrap_or_default();
    // SAFETY: no pointers.
    unsafe { ffi::mac_float(which as i32, size.is_some().into(), w, h, radius) }
}

/// What lies on it: 0xAARRGGBB, premultiplied.
pub fn float_pixels(which: Float, pixels: &[u32], width: usize) {
    if pixels.is_empty() {
        return;
    }
    // SAFETY: as many pixels as width × height says.
    unsafe {
        let height = (pixels.len() / width) as i32;
        ffi::mac_float_pixels(which as i32, pixels.as_ptr(), width as i32, height);
    }
}

/// The system's field for text of many lines, in the dialog.
pub fn field(text: &str, r: cpui::Rect, size: f32) {
    let text = c(text);
    // SAFETY: the text ends with a zero.
    unsafe { ffi::mac_field(text.as_ptr(), r.x, r.y, r.w, r.h, size) }
}

pub fn no_field() {
    // SAFETY: null takes it away.
    unsafe { ffi::mac_field(ptr::null(), 0.0, 0.0, 0.0, 0.0, 0.0) }
}

/// What stands in it.
pub fn field_text() -> String {
    // SAFETY: no pointers.
    owned(unsafe { ffi::mac_field_text() })
}

/// The engine's window of this title becomes that of the settings, with a sidebar of glass so many
/// points wide; false when there is none.
pub fn window(title: &str, (w, h): (f32, f32), sidebar: f32) -> bool {
    let title = c(title);
    // SAFETY: the title ends with a zero.
    unsafe { ffi::mac_window(title.as_ptr(), w, h, sidebar) != 0 }
}

/// What the system calls the window of the settings.
pub fn window_name(name: &str) {
    let name = c(name);
    // SAFETY: the name ends with a zero.
    unsafe { ffi::mac_window_name(name.as_ptr()) }
}

/// The engine's window of this title becomes that of the guide, where the launcher comes; false when
/// there is none. It stays away until `guide_open`.
pub fn guide(title: &str, (w, h): (f32, f32)) -> bool {
    let title = c(title);
    // SAFETY: the title ends with a zero.
    unsafe { ffi::mac_guide(title.as_ptr(), w, h) != 0 }
}

/// Shows it once its first page is drawn: with `opening` out of a dark screen and the mark, which
/// then stands so high around this place of the page. Gives how long that takes.
pub fn guide_open(opening: bool, (x, y): (f32, f32), side: f32) -> Duration {
    // SAFETY: no pointers.
    Duration::from_secs_f32(unsafe { ffi::mac_guide_open(opening.into(), x, y, side) })
}

/// Whether the system is to move little.
pub fn still() -> bool {
    // SAFETY: no pointers.
    unsafe { ffi::mac_still() != 0 }
}

/// Glass in a color, 0xAARRGGBB.
pub fn glass_tint(slot: i32, color: u32) {
    // SAFETY: no pointers.
    unsafe { ffi::mac_glass_tint(slot, color) }
}

/// A menu of the system over the window that has the keyboard: `items` one on a line, `-` for a
/// rule. Gives the line that was chosen, once it is closed.
pub fn popup(items: &str, chosen: Option<usize>, (x, y): (f32, f32)) -> Option<usize> {
    let items = c(items);
    let chosen = chosen.map_or(-1, |line| line as i32);
    // SAFETY: the text ends with a zero.
    usize::try_from(unsafe { ffi::mac_popup(items.as_ptr(), chosen, x, y) }).ok()
}

/// What the system's window to choose files offers.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Files {
    App = 0,
    Folders = 1,
}

/// Lets the user choose; gives the paths, one on a line.
pub fn choose(what: Files) -> String {
    // SAFETY: no pointers.
    owned(unsafe { ffi::mac_choose(what as i32) })
}

/// The program's icon in the menu bar, with a menu of a title, a key and a link on each line; or
/// none.
pub fn menu_bar(items: Option<&str>) {
    let items = items.map(c);
    // SAFETY: the text ends with a zero; null takes the icon away.
    unsafe { ffi::mac_menu_bar(items.as_ref().map_or(ptr::null(), |items| items.as_ptr())) }
}

// --- words ------------------------------------------------------------------------------------

pub enum Data {
    Words = 0,
    Emoji = 1,
    /// The tables of the calculator.
    Calculator = 2,
}

/// What is built into the library.
pub fn data(which: Data) -> &'static str {
    let mut n = 0;
    // SAFETY: the library gives n bytes that are always there.
    let bytes = unsafe {
        let start = ffi::mac_data(which as i32, &raw mut n);
        slice::from_raw_parts(start.cast::<u8>(), n as usize)
    };
    str::from_utf8(bytes).unwrap_or_default()
}

/// The user's languages, the preferred first, one on a line.
pub fn languages() -> String {
    // SAFETY: no pointers.
    owned(unsafe { ffi::mac_languages() })
}

/// The one the settings ask for, which the system's dates come in as well.
pub fn language(name: &str) {
    let name = c(name);
    // SAFETY: the string ends with a zero.
    unsafe { ffi::mac_language(name.as_ptr()) }
}

/// Without case, accents and width, for comparing.
pub fn fold(s: &str) -> String {
    if s.is_ascii() {
        return s.to_ascii_lowercase();
    }
    // SAFETY: the string is given with its length.
    owned(unsafe { ffi::mac_fold(s.as_ptr().cast(), len(s)) })
}

/// The same for the names of files, which keep their width.
pub fn fold_name(s: &str) -> String {
    if s.is_ascii() {
        return s.to_ascii_lowercase();
    }
    // SAFETY: the string is given with its length.
    owned(unsafe { ffi::mac_fold_name(s.as_ptr().cast(), len(s)) })
}

/// How it reads in latin letters, folded; `None` when it is in them already.
pub fn latin(s: &str) -> Option<String> {
    if s.is_ascii() {
        return None;
    }
    // SAFETY: the string is given with its length.
    let read = owned(unsafe { ffi::mac_latin(s.as_ptr().cast(), len(s)) });
    (!read.is_empty()).then_some(read)
}

/// The order Finder lists names in.
pub fn compare(a: &str, b: &str) -> std::cmp::Ordering {
    // SAFETY: the strings are given with their lengths.
    let order =
        unsafe { ffi::mac_compare(a.as_ptr().cast(), len(a), b.as_ptr().cast(), len(b)) };
    order.cmp(&0)
}

/// The same without reading numbers, as Tinycast lists entries.
pub fn compare_plain(a: &str, b: &str) -> std::cmp::Ordering {
    // SAFETY: the strings are given with their lengths.
    let order =
        unsafe { ffi::mac_compare_plain(a.as_ptr().cast(), len(a), b.as_ptr().cast(), len(b)) };
    order.cmp(&0)
}

// --- events -----------------------------------------------------------------------------------

#[derive(Debug)]
pub enum Event {
    /// A shortcut was pressed: its number.
    Hotkey(i32),
    /// Something was copied: a letter for what, the app it was copied in, a line end, and it.
    Clip(String),
    /// `apps` has something new.
    Apps,
    /// An app was opened or quit.
    Running,
    /// The panel lost the keyboard to another window.
    Resign,
    /// Light or dark.
    Look,
    /// The program's other process said something with `tell`.
    Told(String),
    /// The program was opened again, or with a link; whether that comes from outside.
    Open(String, bool),
    /// How a system action ended, and what there is to tell.
    Acted(Acted, String),
    /// A key while `record` is on: its code, or that of no key when only the modifiers changed.
    Key(Option<i32>, i32),
    /// The index of the files was made anew, or that failed.
    Indexed(bool),
    /// The index has something new since it was last held.
    Changed,
    /// How many files and folders the index has.
    Count(usize),
    /// The disk is being read: how many were seen so far.
    Seen(usize),
    /// The picture of the file at this path is there, or there is none.
    Ready(String),
    /// A key in the dialog.
    Press(Press),
    /// The pointer in the dialog.
    Point(Point, (f32, f32)),
    /// The file at this path did not open; the system's words for why.
    Unopened(String, String),
    /// The panel was dragged on this display, to a place or back to its usual one.
    Moved(String, Option<Place>),
    /// The time of `tick` has come.
    Tick,
    /// The menu `popup` opened is closed: the line that was chosen.
    Chosen(Option<usize>),
    /// The pointer let go of the panel.
    Dropped,
    /// So is the window of `choose`: the paths, one on a line.
    Files(String),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Acted {
    Well,
    /// There was nothing to do.
    Idle,
    /// The text has the action, a line that says why, and what goes in it.
    Failed,
    /// The volume in percent, and 1 when it is muted.
    Volume,
    /// 1 when it is muted.
    Microphone,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Press {
    Escape,
    Enter,
    Less,
    More,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Point {
    Moved,
    Pressed,
    Dragged,
    Released,
    Left,
}

/// The next event of those this program listens to.
pub fn next() -> Option<Event> {
    loop {
        let (mut value, mut text) = (0, ptr::null_mut());
        // SAFETY: both places are there to be written.
        let kind = unsafe { ffi::mac_next(&raw mut value, &raw mut text) };
        let text = owned(text);
        return Some(match kind {
            0 => return None,
            1 => Event::Hotkey(value),
            2 => Event::Clip(text),
            3 => Event::Apps,
            4 => Event::Running,
            5 => Event::Resign,
            6 => Event::Look,
            7 => Event::Told(text),
            8 => Event::Open(text, value != 0),
            9 => {
                let how = match value {
                    0 => Acted::Well,
                    1 => Acted::Idle,
                    2 => Acted::Failed,
                    3 => Acted::Volume,
                    _ => Acted::Microphone,
                };
                Event::Acted(how, text)
            }
            10 => {
                const NONE: i32 = 0xffff;
                Event::Key(Some(value & NONE).filter(|&code| code != NONE), value >> 16)
            }
            11 => Event::Indexed(value >= 0),
            12 => Event::Ready(text),
            13 => Event::Changed,
            14 => Event::Press(match value {
                0 => Press::Escape,
                1 => Press::Enter,
                4 => Press::Less,
                5 => Press::More,
                _ => continue,
            }),
            15 => {
                let what = match value {
                    0 => Point::Moved,
                    1 => Point::Pressed,
                    2 => Point::Dragged,
                    3 => Point::Released,
                    _ => Point::Left,
                };
                let at = text.split_once(' ').and_then(|(x, y)| Some((x.parse().ok()?, y.parse().ok()?)));
                Event::Point(what, at.unwrap_or_default())
            }
            16 => {
                let (path, why) = text.split_once('\t').unwrap_or((&text, ""));
                Event::Unopened(path.to_owned(), why.to_owned())
            }
            17 => {
                let mut fields = text.split(' ');
                let display = fields.next().unwrap_or_default().to_owned();
                let mut number = || fields.next().and_then(|field| field.parse().ok()).unwrap_or(0.0);
                let place = Place {
                    at: (number(), number()),
                    middle: value == 2,
                };
                Event::Moved(display, (value != 1).then_some(place))
            }
            21 => match usize::try_from(value) {
                Ok(count) => Event::Count(count),
                Err(_) => Event::Seen(value.unsigned_abs() as usize - 1),
            },
            _ => continue,
        });
    }
}

/// Calls `f` each time before the main thread's loop goes to sleep, and at no other time: events
/// of the library wake the loop, so they are seen without asking in between.
pub fn before_sleep(f: impl Fn() + 'static) {
    const BEFORE_WAITING: usize = 1 << 5;

    extern "C" fn call(_: *mut c_void, _: usize, f: *mut c_void) {
        // SAFETY: the box below, which stays for good.
        unsafe { (*f.cast::<Box<dyn Fn()>>())() }
    }

    /// `CFRunLoopObserverContext`.
    #[repr(C)]
    struct Context {
        version: isize,
        info: *mut c_void,
        unused: [*const c_void; 3],
    }

    let f: Box<dyn Fn()> = Box::new(f);
    let context = Context {
        version: 0,
        info: Box::into_raw(Box::new(f)).cast(),
        unused: [ptr::null(); 3],
    };
    // SAFETY: as Core Foundation documents it; the observer is copied from the context at once.
    // Order 0 is before the engine's own, which then sees what `f` asked for in the same turn.
    unsafe {
        let observer = ffi::CFRunLoopObserverCreate(
            ptr::null(),
            BEFORE_WAITING,
            1,
            0,
            call,
            (&raw const context).cast(),
        );
        ffi::CFRunLoopAddObserver(ffi::CFRunLoopGetMain(), observer, ffi::kCFRunLoopCommonModes);
    }
}

pub fn tell(what: &str) {
    let what = c(what);
    // SAFETY: the string ends with a zero.
    unsafe { ffi::mac_tell(what.as_ptr()) }
}

/// Wakes the main thread's loop once, `ms` from now.
pub fn tick(ms: i32) {
    // SAFETY: no pointers.
    unsafe { ffi::mac_tick(ms) }
}

// --- apps and files ---------------------------------------------------------------------------

/// Looks for the apps below `folders`, one on a line; `Event::Apps` tells when. True when it is the
/// first time and they are as the program found them when it ran before: `apps` has them already.
pub fn scan(folders: &str) -> bool {
    let folders = c(folders);
    // SAFETY: the string ends with a zero.
    unsafe { ffi::mac_scan(folders.as_ptr()) != 0 }
}

pub fn apps() -> String {
    // SAFETY: no pointers.
    owned(unsafe { ffi::mac_apps() })
}

/// The paths of the apps that run, one on a line.
pub fn running() -> String {
    // SAFETY: no pointers.
    owned(unsafe { ffi::mac_running() })
}

/// The app a paste goes to: name and path.
pub fn target() -> Option<(String, String)> {
    // SAFETY: no pointers.
    let target = owned(unsafe { ffi::mac_target() });
    let (name, path) = target.split_once('\t')?;
    Some((name.to_owned(), path.to_owned()))
}

/// Opens a file, an app, a folder or a link. `Event::Unopened` tells of a file that does not open.
pub fn open(what: &str) {
    let what = c(what);
    // SAFETY: the string ends with a zero.
    unsafe { ffi::mac_open(what.as_ptr()) };
}

/// Opens an app, or hides it when it is in front.
pub fn toggle(path: &str) {
    let path = c(path);
    // SAFETY: the string ends with a zero.
    unsafe { ffi::mac_toggle(path.as_ptr()) }
}

pub fn reveal(path: &str) {
    let path = c(path);
    // SAFETY: the string ends with a zero.
    unsafe { ffi::mac_reveal(path.as_ptr()) }
}

pub fn quit(path: &str, force: bool) {
    let path = c(path);
    // SAFETY: the string ends with a zero.
    unsafe { ffi::mac_quit(path.as_ptr(), force.into()) }
}

/// Moves a file to the trash; gives the system's words for why it did not go.
pub fn trash(path: &str) -> Result<(), String> {
    let path = c(path);
    // SAFETY: the string ends with a zero.
    if unsafe { ffi::mac_trash(path.as_ptr()) } != 0 {
        return Ok(());
    }
    // SAFETY: no pointers.
    Err(owned(unsafe { ffi::mac_why() }))
}

pub fn restart(path: &str) {
    let path = c(path);
    // SAFETY: the string ends with a zero.
    unsafe { ffi::mac_restart(path.as_ptr()) }
}

/// First thing in main: true when this process has done what it was started for: to read the disk,
/// or to have the launcher that runs show itself.
pub fn helper() -> bool {
    let args: Vec<CString> = std::env::args().map(|arg| c(&arg)).collect();
    let mut argv: Vec<*const c_char> = args.iter().map(|arg| arg.as_ptr()).collect();
    argv.push(ptr::null());
    // SAFETY: as main gets them.
    unsafe { ffi::mac_helper(args.len() as i32, argv.as_ptr()) != 0 }
}

/// Next in main: asks on other threads what the system takes long to answer the first time.
pub fn warm() {
    // SAFETY: nothing is given.
    unsafe { ffi::mac_warm() }
}

/// Which files the index is to have, and where it goes.
#[derive(PartialEq, Eq)]
pub struct Scope {
    /// Folders, one on a line.
    pub roots: String,
    /// Names, `*.ext` or paths, one on a line.
    pub ignores: String,
    /// With hidden files.
    pub hidden: bool,
    pub index: String,
}

/// Keeps the index as `scope` says, from now on. When all has to be read another process does
/// that, and `Event::Indexed` tells; `Event::Changed` tells what came or went since.
pub fn index(scope: &Scope) {
    let (roots, ignores, index) = (c(&scope.roots), c(&scope.ignores), c(&scope.index));
    let hidden = scope.hidden.into();
    // SAFETY: the strings end with a zero.
    unsafe { ffi::mac_index(roots.as_ptr(), ignores.as_ptr(), hidden, index.as_ptr()) }
}

/// No index any more, and not the file either.
pub fn no_index(index: &Path) {
    let index = c(&index.to_string_lossy());
    // SAFETY: the string ends with a zero; null ends it.
    unsafe { ffi::mac_index(ptr::null(), ptr::null(), 0, index.as_ptr()) }
}

/// Reads all again.
pub fn index_anew() {
    // SAFETY: nothing is given.
    unsafe { ffi::mac_index_anew() }
}

/// `Event::Count` tells how many there are, if there is an index or one is made.
pub fn index_count() {
    // SAFETY: nothing is given.
    unsafe { ffi::mac_index_count() }
}

/// The index, which stays as it is while this is there.
pub struct Held(());

impl Held {
    /// Only one at a time.
    pub fn new() -> Held {
        // SAFETY: nothing is given, and it is released when this is dropped.
        unsafe { ffi::mac_index_hold() }
        Held(())
    }

    /// The file and what came since; no file, no index.
    pub fn parts(&self) -> impl Iterator<Item = &[u8]> {
        (0..2).filter_map(|part| {
            let mut n = 0;
            // SAFETY: the place is there to be written.
            let start = unsafe { ffi::mac_index_part(part, &raw mut n) };
            // SAFETY: so many bytes are there, and nobody writes to them until it is released.
            (!start.is_null()).then(|| unsafe { slice::from_raw_parts(start, n as usize) })
        })
    }
}

impl Drop for Held {
    fn drop(&mut self) {
        // SAFETY: held by `new`, and nobody has the bytes any more.
        unsafe { ffi::mac_index_release() }
    }
}

/// The bytes of a file, which are read only where they are looked at.
pub struct Mapped {
    start: *const u8,
    n: i64,
}

impl Mapped {
    /// `None` when there is no such file, or nothing in it.
    pub fn open(path: &Path) -> Option<Mapped> {
        let path = CString::new(path.as_os_str().as_bytes()).ok()?;
        let mut n = 0;
        // SAFETY: the path ends with a zero, and the place is there to be written.
        let start = unsafe { ffi::mac_map(path.as_ptr(), &raw mut n) };
        (!start.is_null()).then_some(Mapped { start, n })
    }
}

impl Deref for Mapped {
    type Target = [u8];

    fn deref(&self) -> &[u8] {
        // SAFETY: so many bytes are mapped until this is dropped. Our own index is never written
        // to but replaced; of another program's file only a copy is made of what is shown.
        unsafe { slice::from_raw_parts(self.start, self.n as usize) }
    }
}

impl Drop for Mapped {
    fn drop(&mut self) {
        // SAFETY: mapped by `open`, and nobody has the bytes any more.
        unsafe { ffi::mac_unmap(self.start, self.n) }
    }
}

/// What is known of a file.
#[derive(Default)]
pub struct Facts {
    /// `d` a folder, `f` a file; none when nothing is there.
    pub what: Option<char>,
    pub bytes: i64,
    /// Seconds since 1970.
    pub made: f64,
    pub changed: f64,
    /// In the user's language.
    pub kind: String,
    /// As the index has them, but for how likely it is.
    pub flags: u8,
}

pub fn facts(path: &str) -> Facts {
    let path = c(path);
    // SAFETY: the path ends with a zero.
    let facts = owned(unsafe { ffi::mac_facts(path.as_ptr()) });
    let mut fields = facts.split('\t');
    let mut next = || fields.next().unwrap_or_default();
    Facts {
        what: next().chars().next().filter(|&what| what != '-'),
        bytes: next().parse().unwrap_or(0),
        made: next().parse().unwrap_or(0.0),
        changed: next().parse().unwrap_or(0.0),
        kind: next().to_owned(),
        flags: next().parse().unwrap_or(0),
    }
}

/// The path as the disk has it; a link in the end of it stays what it is.
pub fn real(path: &str) -> Option<String> {
    let path = c(path);
    // SAFETY: the path ends with a zero.
    Some(owned(unsafe { ffi::mac_real(path.as_ptr()) })).filter(|path| !path.is_empty())
}

/// What kind of file it is, as the user's language names its type.
pub fn kind(path: &str) -> String {
    let path = c(path);
    // SAFETY: the path ends with a zero.
    owned(unsafe { ffi::mac_kind(path.as_ptr()) })
}

/// Asks for the picture of a file, at most so large, or with `own` for the one that the file is;
/// `Event::Ready` tells when it is there.
pub fn thumb(path: &str, (w, h): (f32, f32), own: bool) {
    let path = c(path);
    // SAFETY: the path ends with a zero.
    unsafe { ffi::mac_thumb(path.as_ptr(), w, h, own.into()) }
}

pub fn thumb_take(path: &str) -> Image {
    let path = c(path);
    // SAFETY: the path ends with a zero.
    image(|out| unsafe {
        ffi::mac_thumb_take(path.as_ptr(), out);
    })
}

/// The system's preview of a file, or none.
pub fn quick_look(path: Option<&str>) {
    let path = path.map(c);
    // SAFETY: the path ends with a zero; null closes it.
    unsafe { ffi::mac_quick_look(path.as_ref().map_or(ptr::null(), |path| path.as_ptr())) }
}

/// Whether the system's preview is open, which takes the keyboard from the panel.
pub fn quick_looking() -> bool {
    // SAFETY: no pointers.
    unsafe { ffi::mac_quick_looking() != 0 }
}

/// The system's menu to share a file, beside a place of the panel.
pub fn share(path: &str, (x, y): (f32, f32)) {
    let path = c(path);
    // SAFETY: the path ends with a zero.
    unsafe { ffi::mac_share(path.as_ptr(), x, y, 0.0, 0.0) }
}

// --- the system -------------------------------------------------------------------------------

#[derive(Clone, Copy)]
pub enum Leave {
    /// To paste in other programs.
    Paste = 0,
    /// To read all files.
    Files = 1,
}

/// Whether the system lets us; `ask` opens the place where the user can allow it.
pub fn allowed(what: Leave, ask: bool) -> bool {
    // SAFETY: no pointers.
    unsafe { ffi::mac_allowed(what as i32, ask.into()) != 0 }
}

/// Whether the program is opened when the user logs in.
pub fn login_item() -> bool {
    // SAFETY: no pointers.
    unsafe { ffi::mac_login_item(-1) != 0 }
}

/// Changes that; gives how it is then.
pub fn set_login_item(on: bool) -> bool {
    // SAFETY: no pointers.
    unsafe { ffi::mac_login_item(on.into()) != 0 }
}

/// Does one of the system actions; `Event::Acted` tells how it ended.
pub fn action(what: &str, value: f32) {
    let what = c(what);
    // SAFETY: the string ends with a zero.
    unsafe { ffi::mac_action(what.as_ptr(), value) }
}

/// The volume, from 0 to 1.
pub fn volume() -> f32 {
    let mut level = 0.0;
    // SAFETY: the place is there to be written.
    unsafe { ffi::mac_volume(&raw mut level) };
    level
}

/// Whether Finder asks before it empties the trash.
pub fn trash_asks() -> bool {
    // SAFETY: no pointers.
    unsafe { ffi::mac_trash_asks() != 0 }
}

/// How many apps the action "quit-all-apps" would quit.
pub fn quits() -> usize {
    // SAFETY: no pointers.
    unsafe { ffi::mac_quits() }.max(0) as usize
}

pub enum Folder {
    /// Where the program keeps its files; made if it is not there.
    Own = 0,
    Home = 1,
}

/// How a date is written.
#[derive(Clone, Copy)]
pub enum Dated {
    /// A day as a word if it is near, and the time to a second.
    Seconds = 0,
    /// The same to a minute.
    Minutes = 1,
    /// How long ago it was.
    Ago = 2,
}

pub fn date(when: f64, how: Dated) -> String {
    // SAFETY: no pointers.
    owned(unsafe { ffi::mac_date(when, how as i32) })
}

/// How the user's region writes and pays; the fields are told in mac.h.
pub fn region() -> String {
    // SAFETY: no pointers.
    owned(unsafe { ffi::mac_region() })
}

/// How many seconds the clocks of a zone are ahead of UTC at a time; none when there is no such zone.
pub fn ahead(zone: &str, when: f64) -> Option<i32> {
    let zone = c(zone);
    // SAFETY: the string ends with a zero.
    let seconds = unsafe { ffi::mac_ahead(zone.as_ptr(), when) };
    (seconds != i32::MIN).then_some(seconds)
}

/// A time in a zone, in the letters of Unicode's date formats; with `fit` they only say what is shown, and the region how.
/// `locale` is for tests; empty: the user's.
pub fn moment(when: f64, zone: &str, letters: &str, fit: bool, locale: &str) -> String {
    let (zone, letters, locale) = (c(zone), c(letters), c(locale));
    // SAFETY: the strings end with a zero.
    owned(unsafe { ffi::mac_moment(when, zone.as_ptr(), letters.as_ptr(), fit.into(), locale.as_ptr()) })
}

/// "tomorrow", "in 2 days", "2 days ago".
pub fn days_away(days: i32, locale: &str) -> String {
    let locale = c(locale);
    // SAFETY: the string ends with a zero.
    owned(unsafe { ffi::mac_days_away(days, locale.as_ptr()) })
}

/// So many bytes as the system writes them.
pub fn bytes(n: i64) -> String {
    // SAFETY: no pointers.
    owned(unsafe { ffi::mac_bytes(n) })
}

/// The name and the path of the app with this bundle id.
pub fn app_named(bundle: &str) -> Option<(String, String)> {
    let bundle = c(bundle);
    // SAFETY: the string ends with a zero.
    let app = owned(unsafe { ffi::mac_app_named(bundle.as_ptr()) });
    let (name, path) = app.split_once('\t')?;
    Some((name.to_owned(), path.to_owned()))
}

pub fn folder(which: Folder) -> String {
    // SAFETY: no pointers.
    owned(unsafe { ffi::mac_folder(which as i32) })
}

// --- the pasteboard and keys ------------------------------------------------------------------

/// Tells of what is copied, but not in the apps `except`; pictures go to files in a folder.
pub fn clip_watch(watch: Option<(&str, &str)>) {
    let (folder, except) = watch.unwrap_or_default();
    let (folder, except) = (c(folder), c(except));
    // SAFETY: the strings end with a zero.
    unsafe { ffi::mac_clip_watch(watch.is_some().into(), folder.as_ptr(), except.as_ptr()) }
}

/// False when there is no such file.
pub fn clip_file(path: &str) -> bool {
    let path = c(path);
    // SAFETY: the path ends with a zero.
    unsafe { ffi::mac_clip_files(path.as_ptr()) != 0 }
}

/// False when there is no such picture.
pub fn clip_image(path: &str) -> bool {
    let path = c(path);
    // SAFETY: the path ends with a zero.
    unsafe { ffi::mac_clip_image(path.as_ptr()) != 0 }
}

/// Pastes in the app `target` names; false when the system does not let us.
pub fn paste(delay_ms: i32) -> bool {
    // SAFETY: no pointers.
    unsafe { ffi::mac_paste(delay_ms) != 0 }
}

pub fn clip_text(s: &str) {
    // SAFETY: the string is given with its length.
    unsafe { ffi::mac_clip_text(s.as_ptr().cast(), len(s)) }
}

pub const CMD: i32 = 1;
pub const SHIFT: i32 = 2;
pub const OPT: i32 = 4;
pub const CTRL: i32 = 8;

/// A shortcut for the whole system, or none; false when it belongs to another program.
pub fn hotkey(id: i32, keys: Option<(i32, i32)>) -> bool {
    let (code, mods) = keys.unwrap_or((-1, 0));
    // SAFETY: no pointers.
    unsafe { ffi::mac_hotkey(id, code, mods) != 0 }
}

pub fn key_name(code: i32) -> String {
    // SAFETY: no pointers.
    owned(unsafe { ffi::mac_key_name(code) })
}

/// While it is on, the keys come as `Event::Key` and go nowhere else, and the launcher's shortcuts
/// do not answer: it tells `held` when they have stopped.
pub fn record(on: bool) {
    // SAFETY: no pointers.
    unsafe { ffi::mac_record(on.into()) }
}

/// Who has a shortcut, apart from the launcher.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Holder {
    #[default]
    Nobody,
    /// The system or another program.
    Somebody,
    Spotlight,
}

/// Right only while the launcher's own shortcuts are held back.
pub fn holder((code, mods): (i32, i32)) -> Holder {
    // SAFETY: no pointers.
    match unsafe { ffi::mac_key_taken(code, mods) } {
        0 => Holder::Nobody,
        1 => Holder::Somebody,
        _ => Holder::Spotlight,
    }
}

/// What opens Spotlight, unless that is turned off. Turns it on or off before, if told to.
pub fn spotlight(turn: Option<bool>) -> Option<(i32, i32)> {
    // SAFETY: no pointers.
    let keys = unsafe { ffi::mac_spotlight(turn.map_or(-1, i32::from)) };
    (keys >= 0).then_some((keys & 0xffff, keys >> 16))
}
