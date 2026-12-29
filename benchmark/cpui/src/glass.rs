//! Pictures on glass: the parts of the palette that lie over it and the windows beside it. Each
//! is drawn off screen, when what it shows changes.

use cpui::{App, Context, Offscreen, Rect, Ui};

use crate::ink::Ink;
use crate::motion;
use crate::mac::{self, Float};
use crate::own_text;
use crate::pen::Pen;

/// What a part shows. Two that are equal look the same.
pub trait View: PartialEq + 'static {
    fn draw(&self, pen: &mut Pen<'_, '_>);
}

/// A view as the engine draws one: with the pictures, which it borrows for the time.
struct Sheet<V> {
    view: V,
    ink: Ink,
    /// How often it was taken away: when it comes again, nothing moves from where it was then.
    turn: u32,
}

impl<V: View> App for Sheet<V> {
    fn ui(&mut self, ui: &mut Ui<'_>) {
        let Sheet { view, ink, turn } = self;
        ui.key(*turn, |ui| view.draw(&mut Pen { ui, ink }));
    }
}

struct Drawn<V> {
    context: Context,
    target: Offscreen,
    size: (f32, f32),
    /// Of the pictures' looks, the one it was drawn in.
    look: u32,
    /// Something in it is on its way.
    moves: bool,
    sheet: Sheet<V>,
}

impl<V: View> Drawn<V> {
    fn draw(&mut self, ink: &mut Ink, pane: Pane) {
        if self.look != ink.looks {
            self.look = ink.looks;
            self.context.set_theme(motion::theme(ink.moves));
        }
        std::mem::swap(ink, &mut self.sheet.ink);
        self.moves = self.context.frame(&mut self.target, &mut self.sheet).repaint;
        std::mem::swap(ink, &mut self.sheet.ink);
        let picture = self.target.snapshot();
        match pane {
            Pane::Slot(slot) => mac::glass_pixels(slot, &picture.pixels, picture.width as usize),
            Pane::Window(which) => {
                mac::float_pixels(which, &picture.pixels, picture.width as usize);
            }
        }
    }
}

/// Where the glass is.
#[derive(Clone, Copy)]
pub enum Pane {
    /// Over the engine's picture.
    Slot(i32),
    /// In a window of its own, of whose place only the size counts.
    Window(Float),
}

pub struct Glass<V> {
    pane: Pane,
    place: Option<Rect>,
    /// Made when it is first shown.
    drawn: Option<Box<Drawn<V>>>,
}

impl<V: View> Glass<V> {
    pub fn new(pane: Pane) -> Glass<V> {
        Glass {
            pane,
            place: None,
            drawn: None,
        }
    }

    pub fn hide(&mut self) {
        if self.place.take().is_some() {
            match self.pane {
                Pane::Slot(slot) => mac::glass(slot, None, 0.0),
                Pane::Window(which) => mac::float(which, None, 0.0),
            }
            if let Some(drawn) = &mut self.drawn {
                drawn.sheet.turn += 1;
            }
        }
    }

    /// Whether there is a next picture to be drawn soon, with `go_on`.
    pub fn moves(&self) -> bool {
        self.place.is_some() && self.drawn.as_ref().is_some_and(|drawn| drawn.moves)
    }

    pub fn go_on(&mut self, ink: &mut Ink) {
        if self.moves() && let Some(drawn) = &mut self.drawn {
            drawn.draw(ink, self.pane);
        }
    }

    pub fn show(&mut self, ink: &mut Ink, place: Rect, radius: f32, view: V) {
        // Taken away on its way, it is not as the view says.
        let halfway = self.place.is_none() && self.drawn.as_ref().is_some_and(|drawn| drawn.moves);
        if self.place != Some(place) {
            self.place = Some(place);
            match self.pane {
                Pane::Slot(slot) => mac::glass(slot, Some(place), radius),
                Pane::Window(which) => mac::float(which, Some((place.w, place.h)), radius),
            }
        }
        let size = (place.w, place.h);
        let target = || Offscreen::sharing_fonts(size.0, size.1, mac::SCALE, &own_text::fonts());
        let drawn = match &mut self.drawn {
            Some(drawn) => {
                if drawn.size != size {
                    drawn.size = size;
                    drawn.target = target();
                } else if !halfway && drawn.look == ink.looks && drawn.sheet.view == view {
                    return;
                }
                drawn.sheet.view = view;
                drawn
            }
            None => self.drawn.insert(Box::new(Drawn {
                context: Context::new(motion::theme(true)),
                target: target(),
                size,
                look: 0,
                moves: false,
                sheet: Sheet {
                    view,
                    ink: Ink::default(),
                    turn: 0,
                },
            })),
        };
        drawn.draw(ink, self.pane);
    }
}
