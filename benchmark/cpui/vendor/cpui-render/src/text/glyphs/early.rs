//! Glyphs made on another thread before a frame asks for them.
//!
//! A program that shows nearly the same at every start notes the glyphs its first frames made and has
//! them made at the next start while the system makes its window.

use super::{FastMap, Glyph, GlyphCache, GlyphKey, Raster, Scalers, made_glyph};
use crate::text::font::Fonts;

/// The glyphs that wait, and those asked for so far.
#[derive(Default)]
pub(crate) struct EarlyGlyphs {
    made: FastMap<(GlyphKey, i16), Glyph>,
    noted: Vec<u8>,
}

/// The bytes of a noted glyph.
const NOTE: usize = 20;

impl EarlyGlyphs {
    /// Makes the glyphs that [`GlyphCache::noted`] gave, with `fonts`, set as the system sets text.
    pub(crate) fn make(fonts: &mut Fonts, noted: &[u8]) -> EarlyGlyphs {
        let mut early = EarlyGlyphs::default();
        if !fonts.native() {
            return early;
        }
        let mut scalers = Scalers::default();
        for note in noted.as_chunks::<NOTE>().0 {
            let (key, optical, size_px) = read(note);
            fonts.ensure_loaded(key.slot);
            if fonts.face(key.slot).is_some() {
                // Text set as the system does has no use for the mapping.
                let glyph = made_glyph(fonts, &mut scalers, (key, optical), size_px, &[0; 256]);
                early.made.insert((key, optical), glyph);
            }
        }
        early
    }

    /// The glyph if it was made, which is noted.
    pub(super) fn take(&mut self, key: GlyphKey, optical: i16, size_px: f32) -> Option<Glyph> {
        if key.raster == Raster::Grayscale && !key.hinted {
            self.noted.extend(write(key, optical, size_px));
        }
        self.made.remove(&(key, optical))
    }
}

impl GlyphCache {
    /// The glyphs asked for since the fonts were loaded early. Those that wait are dropped, and no
    /// more are noted.
    pub(crate) fn noted(&mut self) -> Vec<u8> {
        self.early.take().map_or(Vec::new(), |early| early.noted)
    }
}

fn write(key: GlyphKey, optical: i16, size_px: f32) -> [u8; NOTE] {
    let mut note = [0; NOTE];
    note[0] = key.slot;
    note[1..3].copy_from_slice(&key.glyph.to_le_bytes());
    note[3..7].copy_from_slice(&key.size.to_le_bytes());
    note[7] = key.subpixel;
    note[8] = u8::from(key.oblique);
    note[9] = key.widen;
    note[10] = key.squeeze;
    note[11..13].copy_from_slice(&key.fit.to_le_bytes());
    note[13] = u8::from(key.dark);
    note[14..16].copy_from_slice(&optical.to_le_bytes());
    note[16..20].copy_from_slice(&size_px.to_le_bytes());
    note
}

fn read(note: &[u8; NOTE]) -> (GlyphKey, i16, f32) {
    let two = |at: usize| [note[at], note[at + 1]];
    let four = |at: usize| [note[at], note[at + 1], note[at + 2], note[at + 3]];
    let key = GlyphKey {
        slot: note[0],
        glyph: u16::from_le_bytes(two(1)),
        size: u32::from_le_bytes(four(3)),
        subpixel: note[7],
        oblique: note[8] != 0,
        widen: note[9],
        squeeze: note[10],
        fit: u16::from_le_bytes(two(11)),
        dark: note[13] != 0,
        raster: Raster::Grayscale,
        hinted: false,
    };
    (key, i16::from_le_bytes(two(14)), f32::from_le_bytes(four(16)))
}
