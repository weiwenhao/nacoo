//! A long text in a box: it is laid out in blocks, and only as far as it shows.

use cpui::Rect;

use crate::ink::{Lines, Pic, Tone};
use crate::list::List;
use crate::mac::Font;
use crate::pen::Pen;

/// How the text is set in its box.
#[derive(Clone, Copy)]
pub struct Style {
    pub font: Font,
    pub tone: Tone,
    pub width: f32,
    pub leading: f32,
    /// Where it begins.
    pub inset: (f32, f32),
}

impl Style {
    fn set(self, pen: &mut Pen<'_, '_>, text: &str) -> Pic {
        let lines = Lines {
            width: self.width,
            most: 0,
            leading: self.leading,
        };
        pen.ink.paragraph(text, self.font, lines, self.tone)
    }
}

struct Block {
    start: usize,
    end: usize,
    y: f32,
}

pub struct Reader {
    style: Style,
    blocks: Vec<Block>,
    /// How far down the blocks go.
    height: f32,
    list: List,
}

impl Reader {
    pub fn new(style: Style) -> Reader {
        Reader {
            style,
            blocks: Vec::new(),
            height: 0.0,
            list: List::under((0.0, 0.0)),
        }
    }

    /// Shows `text`, which is the same each time, in `place`.
    pub fn show(&mut self, pen: &mut Pen<'_, '_>, text: &str, place: Rect, live: bool) {
        /// Blocks are laid out so far below what shows.
        const AHEAD: f32 = 200.0;
        while self.height < self.list.offset() + place.h + AHEAD
            && let Some(block) = self.next_block(text)
        {
            self.height += match &text[block.start..block.end] {
                "" => self.style.leading,
                block => self.style.set(pen, block).height,
            };
            self.blocks.push(block);
        }
        let whole = self.blocks.last().is_none_or(|block| block.end == text.len());
        let (left, top) = self.style.inset;
        let height = self.height + 2.0 * top + if whole { 0.0 } else { place.h };
        self.list.live = live;
        self.list.show(pen, place, height, |pen, shown| {
            let above = |block: &Block| top + block.y <= shown.start;
            let first = self.blocks.partition_point(above).saturating_sub(1);
            let below = |block: &&Block| top + block.y < shown.end;
            for block in self.blocks[first..].iter().take_while(below) {
                let pic = self.style.set(pen, &text[block.start..block.end]);
                pen.put(&pic, left, top + block.y);
            }
        });
    }

    /// The line after the last block, or a part of it if it is long.
    fn next_block(&self, text: &str) -> Option<Block> {
        const LONGEST: usize = 3000;
        let start = match self.blocks.last() {
            Some(last) if last.end == text.len() => return None,
            Some(last) => last.end + usize::from(text.as_bytes()[last.end] == b'\n'),
            None => 0,
        };
        let rest = &text[start..];
        let line = rest.find('\n').unwrap_or(rest.len());
        Some(Block {
            start,
            end: start + rest.floor_char_boundary(line.min(LONGEST)),
            y: self.height,
        })
    }
}
