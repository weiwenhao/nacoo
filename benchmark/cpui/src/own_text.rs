//! Text drawn by the engine, with the system's fonts as the system sets them: San Francisco with the
//! weights and the tracking that its sizes have, `PingFang` behind it for Chinese. No picture is
//! kept of it; glyphs are the engine's to keep.
//!
//! What has emoji in it, and what is asked for with [`mac::NATIVE`], is left to the system.

use std::cell::RefCell;
use std::fs;
use std::ops::Range;
use std::path::Path;

use cpui::{
    EarlyFonts, Font as Face, FontKind, FontSet, FontSpec, FontStack, FontSystem, FontWeight,
    TextDirection, lines_of,
};

use crate::ink::Lines;
use crate::mac::{self, Font};

const SF: &str = "/System/Library/Fonts/SFNS.ttf";
/// Has ↵, which San Francisco has not.
const LUCIDA: &str = "/System/Library/Fonts/LucidaGrande.ttc";
const MENLO: &str = "/System/Library/Fonts/Menlo.ttc";

// The stacks of `font_set`: AppKit's medium and semibold are 510 and 590 on the font's axis.
const MEDIUM: FontKind = FontKind::Custom(0);
const SEMIBOLD: FontKind = FontKind::Custom(1);
const PLAIN: FontKind = FontKind::Custom(2);

/// The fonts a window is to have.
pub fn font_set() -> FontSet {
    let files = |paths: &[&str]| paths.iter().map(|path| FontSpec::Path(path.into())).collect();
    let stack = |mut stack: FontStack, weight| {
        stack.weight = Some(FontWeight(weight));
        stack
    };
    let mut set = FontSet::default();
    set.native = true;
    set.ui = files(&[SF, LUCIDA]);
    set.add(stack(FontStack::proportional(set.ui.clone()), 510));
    set.add(stack(FontStack::proportional(set.ui.clone()), 590));
    set.add(stack(FontStack::monospaced(files(&[MENLO])), 400));
    set
}

thread_local! {
    /// Those of the window, which all other pictures share.
    static ENGINE: RefCell<Option<FontSystem>> = const { RefCell::new(None) };
}

/// All that the engine draws has the fonts of the window, which `all` are.
pub fn share_fonts(all: &FontSystem) {
    ENGINE.with_borrow_mut(|fonts| {
        fonts.get_or_insert_with(|| all.clone());
    });
}

pub fn fonts() -> FontSystem {
    ENGINE.with_borrow_mut(|fonts| {
        let load = || FontSystem::new(&font_set()).expect("macOS has fonts");
        fonts.get_or_insert_with(load).clone()
    })
}

/// The kind of the glyphs in the file of the first pictures, none of `native/early.m`'s; the nax
/// version writes its own under another one.
const GLYPHS: i32 = 6;

/// The fonts, loaded on another thread while the system makes the window, and there the glyphs of the
/// first frame as the start before wrote them down in `file`, among the pictures the system makes
/// (`native/early.m`). What does not fit any more is made when it is asked for.
pub fn early(file: &Path) -> EarlyFonts {
    let glyphs = fs::read(file).ok().and_then(|file| mac::noted(&file, GLYPHS));
    EarlyFonts::load(font_set(), glyphs.unwrap_or_default())
}

/// The first frame is drawn, and the panel is about to come.
pub fn early_end() {
    let glyphs = fonts().noted_glyphs();
    if !glyphs.is_empty() {
        mac::note(GLYPHS, &glyphs);
    }
}

/// Lines are shaped again when they are drawn again.
pub fn forget_lines() {
    fonts().forget_lines();
}

fn face(font: Font) -> Face {
    let mut face = Face::ui(font.size);
    if font.flags & mac::MONO != 0 {
        face.kind = FontKind::Mono;
    } else if font.flags & mac::FIXED != 0 {
        face.kind = PLAIN;
    } else {
        match font.weight {
            500 => face.kind = MEDIUM,
            600 => face.kind = SEMIBOLD,
            weight => face.weight = FontWeight(weight as u16),
        }
    }
    face.tabular_nums = font.flags & mac::DIGITS != 0;
    face
}

/// How far the baseline is below the top of a line, and how high the line is: as `AppKit` has them of
/// San Francisco and of Menlo.
fn ascent(font: Font) -> f32 {
    (font.size * if font.flags & mac::FIXED != 0 { 0.9282 } else { 0.9668 }).round()
}

pub fn line_height(font: Font) -> f32 {
    ascent(font) + (font.size * if font.flags & mac::FIXED != 0 { 0.2358 } else { 0.2109 }).ceil()
}

/// Up to a whole pixel.
fn up(v: f32) -> f32 {
    (v * mac::SCALE - 0.001).ceil() / mac::SCALE
}

/// Whether the engine draws it.
pub fn ours(s: &str, font: Font) -> bool {
    let emoji = |c: char| {
        matches!(
            u32::from(c),
            0x10000.. | 0x200d | 0x2600..0x27c0 | 0x2b00..0x2c00 | 0x231a | 0x231b | 0xfe0f
        )
    };
    font.flags & mac::NATIVE == 0 && (s.is_ascii() || !s.chars().any(emoji))
}

/// A text as it is drawn.
pub struct Laid {
    /// Its lines, each up to a line end.
    pub lines: Box<str>,
    pub count: usize,
    pub font: Face,
    /// Of the first baseline below the top, and from one to the next.
    pub base: f32,
    pub step: f32,
    /// The lines stand in the middle of so many points; 0: they start at the left.
    pub middle: f32,
    pub width: f32,
    pub height: f32,
    /// It ends with an ellipsis for want of room.
    pub cut: bool,
}

impl Laid {
    /// What it takes, about.
    pub fn bytes(&self) -> usize {
        256 + self.lines.len()
    }
}

pub fn width(s: &str, font: Font) -> f32 {
    up(fonts().measure(face(font), s))
}

/// As much of `s` as fits into `max` points with an ellipsis, which stands at its end or in its
/// middle. There, as in SwiftUI, what is before it takes half of the width at most, what is after it
/// all that is left, and no space is beside it.
fn shortened(fonts: &FontSystem, s: &str, face: Face, max: f32, middle: bool) -> String {
    // Where each character starts, to count with: what is left out of a text is not shaped again
    // and again to find that out.
    let mut at = Vec::new();
    place_carets(fonts, s, face, &mut at);
    let ends: Vec<usize> = s.char_indices().map(|(i, _)| i).chain([s.len()]).collect();
    let start = |i: usize| at[ends[i]];
    let n = ends.len() - 1;
    let share = if middle { 0.5 } else { 1.0 };
    let before = |head: usize| s[..ends[head]].trim_end_matches(blank);
    let room = |before: &str| max - fonts.measure(face, dots_after(before));
    let most = room("") * share;
    let mut head = (1..n).take_while(|&k| start(k) <= most).count();
    // The ellipsis is wider after some characters.
    while head > 0 && start(head) > room(before(head)) * share {
        head -= 1;
    }
    head = before(head).chars().count();
    // What is left out goes up to the end, or up to the first character that is shown again.
    let mut tail = n;
    if middle {
        let left = room(before(head)) - start(head);
        tail -= (head + 1..n).rev().take_while(|&k| start(n) - start(k) <= left).count();
    }
    let elided = |head: usize, tail: usize| {
        let (before, after) = (before(head), s[ends[tail]..].trim_matches(blank));
        format!("{before}{}{after}", dots_after(before))
    };
    let mut out = elided(head, tail);
    // Side by side with the ellipsis they may be a little wider.
    while (tail < n || head > 0) && up(fonts.measure(face, &out)) > max {
        if tail < n {
            tail += 1;
        } else {
            head -= 1;
        }
        out = elided(head, tail);
    }
    out
}

/// The ellipsis for what is left out after `before`. The system takes it from the font of the
/// character before it. That of `PingFang` is wider than San Francisco's, with the same dots, so
/// after Chinese it is made of dots with hair spaces between them.
pub fn dots_after(before: &str) -> &'static str {
    match before.chars().next_back() {
        Some('\u{3000}'..) => ".\u{200a}.\u{200a}.",
        _ => "…",
    }
}

fn blank(c: char) -> bool {
    matches!(c, ' ' | '\t'..='\r')
}

/// A line of text, cut at `max` points unless that is 0. Line ends are spaces in it.
pub fn said(s: &str, font: Font, max: f32) -> Laid {
    let (fonts, face) = (fonts(), face(font));
    let mut shown = s.replace('\n', " ");
    let mut wide = up(fonts.measure(face, &shown));
    let cut = max > 0.0 && wide > max;
    if cut {
        shown = shortened(&fonts, &shown, face, max, font.flags & mac::MIDDLE != 0);
        wide = up(fonts.measure(face, &shown));
    }
    Laid {
        lines: shown.into(),
        count: 1,
        font: face,
        base: ascent(font),
        step: 0.0,
        middle: 0.0,
        width: wide,
        height: line_height(font),
        cut,
    }
}

/// Where a caret stands before each byte of `s` and after the last.
pub fn carets(s: &str, font: Font, out: &mut Vec<f32>) {
    place_carets(&fonts(), s, face(font), out);
}

fn place_carets(fonts: &FontSystem, s: &str, face: Face, out: &mut Vec<f32>) {
    out.clear();
    out.resize(s.len() + 1, 0.0);
    let mut end = 0.0_f32;
    fonts.clusters(face, s, TextDirection::of(s), |cluster| {
        // The characters that are drawn as one share its width.
        let part = &s[cluster.range.clone()];
        let share = cluster.width / part.chars().count() as f32;
        for (i, (at, c)) in part.char_indices().enumerate() {
            let past = share * i as f32;
            let x = if cluster.rtl { cluster.x + cluster.width - past } else { cluster.x + past };
            let at = cluster.range.start + at;
            out[at..at + c.len_utf8()].fill(x);
        }
        end = end.max(cluster.x + cluster.width);
    });
    out[s.len()] = end;
}

/// Lines broken as `shape` has it.
pub fn said_lines(s: &str, font: Font, shape: Lines) -> Laid {
    let (fonts, face, width) = (fonts(), face(font), shape.width);
    let mut ranges: Vec<Range<usize>> = lines_of(&fonts, face, s, width);
    let most = shape.most as usize;
    let mut last = None;
    if most > 0 && ranges.len() > most {
        ranges.truncate(most);
        // What is left goes on one line, up to its first break, and is cut there.
        let rest = &s[ranges[most - 1].start..];
        let mut line = match rest.split_once('\n') {
            Some((line, _)) => format!("{line}{}", dots_after(line)),
            None => rest.to_owned(),
        };
        if fonts.measure(face, &line) > width {
            line = shortened(&fonts, &line, face, width, font.flags & mac::MIDDLE != 0);
        }
        ranges.pop();
        last = Some(line);
    }
    let mut lines = String::new();
    let mut widest = 0.0_f32;
    let count = ranges.len() + usize::from(last.is_some());
    let whole = ranges.into_iter().map(|range| s[range].trim_end_matches(blank));
    for (i, line) in whole.chain(last.as_deref()).enumerate() {
        widest = widest.max(fonts.measure(face, line));
        if i > 0 {
            lines.push('\n');
        }
        lines.push_str(line);
    }
    let step = if shape.leading > 0.0 { shape.leading } else { line_height(font) };
    Laid {
        lines: lines.into(),
        count,
        font: face,
        base: ascent(font),
        step,
        middle: if font.flags & mac::CENTER != 0 { width } else { 0.0 },
        width: up(widest),
        height: step * count.max(1) as f32,
        cut: last.is_some(),
    }
}
