//! Colors, and pictures of texts, symbols and icons, kept while they are shown.

use std::collections::HashMap;
use std::hash::{DefaultHasher, Hash, Hasher};
use std::rc::Rc;
use std::sync::Arc;

use cpui::{Bitmap, Color};

use crate::items::{Entry, Icon};
use crate::mac::{self, Font};
use crate::own_text::{self, Laid};

// --- colors -----------------------------------------------------------------------------------

/// A color in the dark and in the light look, 0xAARRGGBB.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Tone {
    dark: u32,
    light: u32,
}

const fn alpha(share: f32) -> u32 {
    ((share * 255.0 + 0.5) as u32) << 24
}

impl Tone {
    /// So much of white in dark and of black in light.
    pub const fn ink(dark: f32, light: f32) -> Tone {
        Tone::pair(alpha(dark) | 0x00ff_ffff, alpha(light))
    }

    pub const fn pair(dark: u32, light: u32) -> Tone {
        Tone { dark, light }
    }

    pub const fn one(color: u32) -> Tone {
        Tone::pair(color, color)
    }

    pub const fn fade(self, by: f32) -> Tone {
        const fn fade(c: u32, by: f32) -> u32 {
            ((c >> 24) as f32 * by + 0.5) as u32 * 0x100_0000 | c & 0x00ff_ffff
        }
        Tone::pair(fade(self.dark, by), fade(self.light, by))
    }

    pub fn of(self, dark: bool) -> u32 {
        if dark { self.dark } else { self.light }
    }

    /// The tone on the way to another, of which it has this share.
    pub fn mix(self, to: Tone, share: f32) -> Tone {
        let mix = |from: u32, to: u32| {
            let part = |shift: u32| {
                let [from, to] = [from, to].map(|c| (c >> shift & 0xff) as f32);
                ((from + (to - from) * share + 0.5) as u32) << shift
            };
            part(24) | part(16) | part(8) | part(0)
        };
        Tone::pair(mix(self.dark, to.dark), mix(self.light, to.light))
    }
}

/// A color with `DIM` over it, as far as that has come.
pub fn dimmed(color: u32, dim: f32) -> u32 {
    let share = (DIM.dark >> 24) as f32 / 255.0 * dim;
    Tone::one(color).mix(Tone::one(color & 0xff00_0000), share).dark
}

pub fn color(argb: u32) -> Color {
    Color::hex(argb & 0x00ff_ffff).alpha((argb >> 24) as f32 / 255.0)
}

// Tinycast's own, by their names in `Theme.Colors`.

/// `textPrimary`, `textSecondary` and `textTertiary`.
pub const PRIMARY: Tone = Tone::ink(1.0, 1.0);
pub const SECONDARY: Tone = Tone::ink(0.60, 0.60);
pub const TERTIARY: Tone = Tone::ink(0.40, 0.42);
pub const SELECTION: Tone = Tone::ink(0.10, 0.09);
pub const ROW_HOVER: Tone = Tone::ink(0.05, 0.045);
pub const SEPARATOR: Tone = Tone::ink(0.10, 0.12);
/// `controlSurface`: buttons, caps and the like, then one under the pointer and one pressed.
pub const SURFACE: Tone = Tone::ink(0.10, 0.08);
pub const CONTROL_HOVER: Tone = Tone::ink(0.16, 0.14);
pub const CONTROL_PRESSED: Tone = Tone::ink(0.24, 0.20);
/// Around the caps.
pub const BORDER: Tone = Tone::ink(0.20, 0.18);
/// `cardFill` and `cardStroke`: a field of the settings; the line around it and around pictures.
pub const BOX: Tone = Tone::ink(0.05, 0.04);
pub const STROKE: Tone = Tone::ink(0.10, 0.10);
pub const MENU_SYMBOL: Tone = Tone::ink(0.70, 0.70);
pub const MENU_HOVER: Tone = Tone::ink(0.10, 0.09);
/// A cell of a grid, and the lines around one that is chosen or under the pointer.
pub const CELL: Tone = Tone::ink(0.045, 0.04);
pub const CELL_CHOSEN: Tone = Tone::ink(0.92, 0.72);
pub const CELL_HOVER: Tone = Tone::ink(0.42, 0.34);
pub const CELL_INSIDE: Tone = Tone::pair(0xb800_0000, 0xb8ff_ffff);
/// `dialogDimming`, over the panel while a dialog is open.
pub const DIM: Tone = Tone::one(0x5700_0000);
/// `compactShortcutSelectedInk`, and `whiteInk` on tiles.
pub const WHITE: Tone = Tone::one(0xffff_ffff);

// The system's, by their names in AppKit.

/// `labelColor`, `secondaryLabelColor` and `tertiaryLabelColor`, which SwiftUI calls primary,
/// secondary and tertiary.
pub const LABEL: Tone = Tone::pair(0xd8ff_ffff, 0xd800_0000);
pub const LABEL_2: Tone = Tone::pair(0x8cff_ffff, 0x7f00_0000);
pub const LABEL_3: Tone = Tone::pair(0x3fff_ffff, 0x4200_0000);
/// A switch that is off.
pub const TRACK: Tone = Tone::ink(0.09, 0.10); // drawn by the system
/// `separatorColor`: the line between facts.
pub const DIVIDER: Tone = Tone::pair(0x19ff_ffff, 0x1900_0000);
/// `systemRedColor`, `systemBlueColor`, `systemGreenColor` and `systemOrangeColor`.
pub const DANGER: Tone = Tone::pair(0xffff_4245, 0xffff_383c);
pub const BLUE: Tone = Tone::pair(0xff00_91ff, 0xff00_88ff);
pub const GREEN: Tone = Tone::pair(0xff30_d158, 0xff34_c759);
pub const ORANGE: Tone = Tone::pair(0xffff_9230, 0xffff_8d28);
/// `textBackgroundColor`: under the text of a file.
pub const PAPER: Tone = Tone::pair(0xff1e_1e1e, 0xffff_ffff);

/// Those that go with the accent the user has chosen, as they are in the look of now.
#[derive(Clone, Copy, Default)]
pub struct Accents {
    pub accent: Tone,
    /// Behind the chosen line of a list: of one that has the keyboard, and of another.
    pub chosen: Tone,
    pub resting: Tone,
    /// Around the field that has the keyboard.
    pub focus: Tone,
    /// Behind selected text.
    pub picked: Tone,
}

impl Accents {
    fn now() -> Accents {
        let of = |name| Tone::one(mac::color(name));
        Accents {
            accent: of(c"controlAccentColor"),
            chosen: of(c"selectedContentBackgroundColor"),
            resting: of(c"unemphasizedSelectedContentBackgroundColor"),
            focus: of(c"keyboardFocusIndicatorColor"),
            picked: of(c"selectedTextBackgroundColor"),
        }
    }
}

/// The tiles under the symbols of actions and commands.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Tint {
    Gray,
    Graphite,
    Blue,
    Cyan,
    Green,
    Orange,
    Red,
    Pink,
    Indigo,
}

impl Tint {
    /// The upper and the lower end of its gradient.
    fn colors(self) -> (u32, u32) {
        match self {
            Tint::Gray => (0xffa9_a9af, 0xff77_777d),
            Tint::Graphite => (0xff55_555b, 0xff1f_1f22),
            Tint::Blue => (0xff4a_a3ff, 0xff0b_6bf5),
            Tint::Cyan => (0xff5c_c8f7, 0xff1b_9be0),
            Tint::Green => (0xff5f_dd70, 0xff2d_bb49),
            Tint::Orange => (0xffff_ad42, 0xffff_8600),
            Tint::Red => (0xffff_6a60, 0xffee_3b31),
            Tint::Pink => (0xffff_6b87, 0xfff5_2e57),
            Tint::Indigo => (0xff85_83ff, 0xff54_51e0),
        }
    }
}

// --- pictures ---------------------------------------------------------------------------------

/// A picture as the engine takes it. Sizes and places are in points.
#[derive(Clone, Default)]
pub struct Pic {
    pub bitmap: Option<Bitmap>,
    /// Where it goes from the place asked for.
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
    /// The size of what is drawn in it: a text's width, a symbol's own size.
    pub width: f32,
    pub height: f32,
    /// It is a text that ends with an ellipsis for want of room.
    pub cut: bool,
    /// Text the engine draws, in place of a picture, and its color.
    pub said: Option<Rc<Laid>>,
    pub color: u32,
}

impl From<mac::Image> for Pic {
    fn from(image: mac::Image) -> Pic {
        let mac::Image { w, h, .. } = image;
        Pic {
            bitmap: image.rgba.and_then(|rgba| Bitmap::from_rgba(w, h, rgba)),
            x: image.x,
            y: image.y,
            w: w as f32 / mac::SCALE,
            h: h as f32 / mac::SCALE,
            width: image.width,
            height: image.height,
            ..Pic::default()
        }
    }
}

impl From<Laid> for Pic {
    fn from(laid: Laid) -> Pic {
        Pic {
            width: laid.width,
            height: laid.height,
            cut: laid.cut,
            said: Some(Rc::new(laid)),
            ..Pic::default()
        }
    }
}

impl Pic {
    /// The same turned about its middle by a part of a whole turn. It has to be of one color.
    pub fn turned(&self, by: f32) -> Pic {
        let Some(bitmap) = &self.bitmap else {
            return self.clone();
        };
        let (w, h, rgba) = (bitmap.size().0 as i32, bitmap.size().1 as i32, bitmap.rgba());
        let color = rgba.chunks_exact(4).max_by_key(|pixel| pixel[3]).unwrap_or(&[0; 4]);
        let covers = |x: i32, y: i32| {
            let inside = (0..w).contains(&x) && (0..h).contains(&y);
            if inside { f32::from(rgba[(y * w + x) as usize * 4 + 3]) } else { 0.0 }
        };
        let middle = |at: f32, size: f32| (size / 2.0 - at) * mac::SCALE;
        let (x, y) = (middle(self.x, self.width), middle(self.y, self.height));
        let side = (w as f32).hypot(h as f32).ceil() as u32 + 2;
        let (sin, cos) = (by * std::f32::consts::TAU).sin_cos();
        let mut turned = Vec::with_capacity((side * side) as usize * 4);
        for i in 0..side * side {
            let far = |at: u32| at as f32 + 0.5 - side as f32 / 2.0;
            let (dx, dy) = (far(i % side), far(i / side));
            let (x, y) = (x + dx * cos + dy * sin - 0.5, y + dy * cos - dx * sin - 0.5);
            let (left, top) = (x.floor() as i32, y.floor() as i32);
            let across = |y| {
                let (from, to) = (covers(left, y), covers(left + 1, y));
                from + (to - from) * x.rem_euclid(1.0)
            };
            let (from, to) = (across(top), across(top + 1));
            let covers = from + (to - from) * y.rem_euclid(1.0);
            turned.extend([color[0], color[1], color[2], (covers + 0.5) as u8]);
        }
        let points = side as f32 / mac::SCALE;
        Pic {
            bitmap: Bitmap::from_rgba(side, side, turned),
            x: (self.width - points) / 2.0,
            y: (self.height - points) / 2.0,
            w: points,
            h: points,
            ..self.clone()
        }
    }

    /// The same out of focus, as SwiftUI's `blur` has it. It has to be of one color.
    pub fn blurred(&self, radius: f32) -> Pic {
        let Some(bitmap) = self.bitmap.as_ref().filter(|_| radius > 0.0) else {
            return self.clone();
        };
        let sigma = radius * mac::SCALE;
        let reach = (sigma * 2.5).ceil() as usize;
        let bell = |i| (-(i as f32 - reach as f32).powi(2) / (2.0 * sigma * sigma)).exp();
        let whole: f32 = (0..=2 * reach).map(bell).sum();
        let parts: Vec<f32> = (0..=2 * reach).map(|i| bell(i) / whole).collect();
        let (w, h) = (bitmap.size().0 as usize, bitmap.size().1 as usize);
        let rgba = bitmap.rgba().as_chunks::<4>().0;
        let color = rgba.iter().max_by_key(|pixel| pixel[3]).unwrap_or(&[0; 4]);
        let covers: Vec<f32> = rgba.iter().map(|pixel| f32::from(pixel[3])).collect();
        // Along the rows, then the same along the columns: each time with the axes changed.
        let spread = |from: &[f32], w: usize| {
            let h = from.len() / w;
            let wide = w + 2 * reach;
            let mut to = vec![0.0; wide * h];
            for (i, &cover) in from.iter().enumerate().filter(|&(_, &cover)| cover > 0.0) {
                for (j, part) in parts.iter().enumerate() {
                    to[(i % w + j) * h + i / w] += cover * part;
                }
            }
            to
        };
        let across = spread(&covers, w);
        let all = spread(&across, h);
        let blurred =
            all.iter().flat_map(|&cover| [color[0], color[1], color[2], (cover + 0.5) as u8]);
        let (w, h) = ((w + 2 * reach) as u32, (h + 2 * reach) as u32);
        let points = reach as f32 / mac::SCALE;
        Pic {
            bitmap: Bitmap::from_rgba(w, h, blurred.collect::<Vec<u8>>()),
            x: self.x - points,
            y: self.y - points,
            w: w as f32 / mac::SCALE,
            h: h as f32 / mac::SCALE,
            ..self.clone()
        }
    }

    fn bytes(&self) -> usize {
        let said = self.said.as_ref().map_or(0, |said| said.bytes());
        self.bitmap.as_ref().map_or(said, |bitmap| bitmap.rgba().len())
    }
}

struct Slot {
    pic: Pic,
    used: u32,
}

/// So many bytes of pictures stay, which only icons, symbols and emoji are; with more, those of the
/// last frames up to half of that.
const KEPT: usize = 2 << 20;

/// A picture of a file that is being made away from the main thread.
struct Asked {
    path: Box<str>,
    size: (f32, f32),
    own: bool,
}

#[derive(Default)]
pub struct Ink {
    pub dark: bool,
    /// Whether what changes takes time to.
    pub moves: bool,
    pub accents: Accents,
    /// How often the look has changed: what was drawn in another one is to be drawn again.
    pub looks: u32,
    pictures: HashMap<u64, Slot>,
    bytes: usize,
    frame: u32,
    asked: Vec<Asked>,
}

impl Ink {
    /// The look, the colors of the system or whether things move have changed: every picture is
    /// made again.
    pub fn look(&mut self, moves: bool) {
        self.moves = moves;
        self.dark = mac::dark();
        self.accents = Accents::now();
        self.looks += 1;
        self.pictures.clear();
        self.bytes = 0;
    }

    /// Call before a frame.
    pub fn next_frame(&mut self) {
        if self.bytes > KEPT {
            let mut back = 0;
            while self.seen(self.frame.saturating_sub(back * 2 + 1)) < KEPT / 2 {
                back = back * 2 + 1;
            }
            let since = self.frame.saturating_sub(back);
            self.pictures.retain(|_, slot| slot.used >= since);
            self.bytes = self.seen(0);
        }
        self.frame += 1;
    }

    /// How many bytes the pictures used since frame `since` have.
    fn seen(&self, since: u32) -> usize {
        self.pictures.values().filter(|slot| slot.used >= since).map(|slot| slot.pic.bytes()).sum()
    }

    /// Lets go of the large pictures, which only the preview of a file has.
    pub fn drop_large(&mut self) {
        const LARGE: usize = 1 << 18;
        self.pictures.retain(|_, slot| slot.pic.bytes() < LARGE);
        self.bytes = self.seen(0);
    }

    fn get<P: Into<Pic>>(&mut self, key: impl Hash, make: impl FnOnce() -> P) -> Pic {
        let slot = self.pictures.entry(hashed(key)).or_insert_with(|| {
            let pic = make().into();
            self.bytes += pic.bytes();
            Slot { pic, used: 0 }
        });
        slot.used = self.frame;
        slot.pic.clone()
    }

    /// A line of text, cut at `max` points unless that is 0.
    pub fn text(&mut self, s: &str, font: Font, max: f32, tone: Tone) -> Pic {
        if s.is_empty() {
            return Pic::default();
        }
        let color = tone.of(self.dark);
        if own_text::ours(s, font) {
            let key = (8, s, font.key(), max.to_bits());
            let pic = self.get(key, || own_text::said(s, font, max));
            return Pic { color, ..pic };
        }
        self.get((0, s, font.key(), max.to_bits(), color), || Pic {
            cut: max > 0.0 && mac::text_width(s, font) > max,
            ..mac::text(s, font, max, color).into()
        })
    }

    pub fn paragraph(&mut self, s: &str, font: Font, shape: Lines, tone: Tone) -> Pic {
        if s.is_empty() {
            return Pic::default();
        }
        let color = tone.of(self.dark);
        if own_text::ours(s, font) {
            let key = (9, s, font.key(), shape.width.to_bits(), shape.most, shape.leading.to_bits());
            let pic = self.get(key, || own_text::said_lines(s, font, shape));
            return Pic { color, ..pic };
        }
        let Lines {
            width,
            most,
            leading,
        } = shape;
        let key = (1, s, font.key(), width.to_bits(), most, leading.to_bits(), color);
        self.get(key, || mac::paragraph(s, font, width, most, leading, color))
    }

    pub fn symbol(&mut self, name: &str, font: Font, tone: Tone) -> Pic {
        let color = tone.of(self.dark);
        self.get((2, name, font.key(), color), || mac::symbol(name, font, color))
    }

    /// A symbol on a tile that takes as much of its square as the icons of apps.
    pub fn tile(&mut self, symbol: &str, tint: Tint, side: f32) -> Pic {
        const EXTENT: f32 = 0.804_687_5;
        self.on_tile(symbol, tint, side, EXTENT)
    }

    /// One that fills its square.
    pub fn square(&mut self, symbol: &str, tint: Tint, side: f32) -> Pic {
        self.on_tile(symbol, tint, side, 1.0)
    }

    fn on_tile(&mut self, symbol: &str, tint: Tint, side: f32, extent: f32) -> Pic {
        self.get((3, symbol, tint, side.to_bits(), extent.to_bits()), || {
            mac::tile(symbol, tint.colors(), side, extent)
        })
    }

    /// The icon of the file at `path`, or of a type after a colon.
    pub fn icon(&mut self, path: &str, side: f32) -> Pic {
        self.get((4, path, side.to_bits()), || mac::icon(path, side))
    }

    /// The same, as large for a sheet of paper, which has less of its square painted, as for others.
    pub fn file_icon(&mut self, path: &str, side: f32) -> Pic {
        self.get((6, path, side.to_bits()), || mac::file_icon(path, side))
    }

    /// What the file at `path` looks like, at most so wide and high; empty while it is made, or
    /// when there is no such picture. A file of `own` is a picture that nacoo wrote.
    pub fn thumb(&mut self, path: &str, size: (f32, f32), own: bool) -> Pic {
        let mut ask = false;
        let pic = self.get(thumb_key(path, size), || {
            ask = true;
            mac::Image::default()
        });
        if ask {
            // The library knows them by their paths only, so one of each is made at a time.
            if !self.awaits(path) {
                mac::thumb(path, size, own);
            }
            let path = path.into();
            self.asked.push(Asked { path, size, own });
        }
        pic
    }

    /// Whether a picture of that file is still being made.
    pub fn awaits(&self, path: &str) -> bool {
        self.asked.iter().any(|asked| *asked.path == *path)
    }

    /// Takes over the picture of the file at `path`, which is there now.
    pub fn ready(&mut self, path: &str) {
        let Some(at) = self.asked.iter().position(|asked| *asked.path == *path) else {
            return;
        };
        let size = self.asked.remove(at).size;
        let pic = Pic::from(mac::thumb_take(path));
        self.bytes += pic.bytes();
        let used = self.frame;
        self.pictures.insert(hashed(thumb_key(path, size)), Slot { pic, used });
        if let Some(next) = self.asked.iter().find(|asked| *asked.path == *path) {
            mac::thumb(path, next.size, next.own);
        }
    }

    /// The picture in a file or one of the library's own, at most so wide and high; or that
    /// without its colors.
    pub fn picture(&mut self, path: &str, size: (f32, f32), colors: bool) -> Pic {
        self.get((7, path, size.0.to_bits(), size.1.to_bits(), colors), || {
            let mut image = mac::picture(path, size);
            if !colors {
                image.rgba = image.rgba.map(|rgba| gray(&rgba));
            }
            image
        })
    }

    pub fn entry(&mut self, entry: &Entry, side: f32) -> Pic {
        match entry.icon {
            Icon::File => self.icon(&entry.id, side),
            Icon::Tile(symbol, tint) => self.tile(symbol, tint, side),
        }
    }
}

fn thumb_key(path: &str, (w, h): (f32, f32)) -> impl Hash {
    (5, path, w.to_bits(), h.to_bits())
}

/// As the system takes the colors out of a picture.
fn gray(rgba: &[u8]) -> Arc<[u8]> {
    let pixels = rgba.as_chunks::<4>().0.iter();
    pixels
        .flat_map(|&[r, g, b, a]| {
            let light = 0.213 * f32::from(r) + 0.715 * f32::from(g) + 0.072 * f32::from(b);
            [light as u8, light as u8, light as u8, a]
        })
        .collect()
}

fn hashed(key: impl Hash) -> u64 {
    let mut hasher = DefaultHasher::new();
    key.hash(&mut hasher);
    hasher.finish()
}

/// How a text of many lines is broken.
#[derive(Clone, Copy)]
pub struct Lines {
    pub width: f32,
    /// 0 for all.
    pub most: i32,
    /// From one baseline to the next.
    pub leading: f32,
}

/// To the next half point, which is a pixel.
pub fn half(v: f32) -> f32 {
    (v * 2.0).round() / 2.0
}
