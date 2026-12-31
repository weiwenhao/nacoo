//! Puts pictures and shapes at places, as Tinycast's layout has them: every part has its
//! measured place, so nothing is left to flow.

use std::hash::Hash;

use cpui::{Color, FillRule, Painter, Path, Rect, Response, StrokeStyle, Ui};

use crate::ink::{self, Ink, Pic, Tone, half};
use crate::mac::Font;
use crate::own_text::{self, Laid};

pub struct Pen<'p, 'a> {
    pub ui: &'p mut Ui<'a>,
    pub ink: &'p mut Ink,
}

pub const fn rect(x: f32, y: f32, w: f32, h: f32) -> Rect {
    Rect { x, y, w, h }
}

pub fn contains(r: Rect, (x, y): (f32, f32)) -> bool {
    x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h
}

/// The system's rounded rectangle, whose corners begin to bend before the arc does.
fn smooth(r: Rect, radius: f32) -> Path {
    // Points of a corner along its first side and its second, in radii; the corner takes the
    // first of them of each side, and is tightened toward a plain arc where there is less.
    const REACH: f32 = 1.528_665;
    let most = r.w.min(r.h) / 2.0;
    let t = ((most / radius).min(REACH) - 1.0).max(0.0) / (REACH - 1.0);
    let toward = |arc: f32, bent: f32| (arc + (bent - arc) * t) * radius;
    let (a, b, c) =
        (toward(1.0, REACH), toward(0.552_285, 1.088_493), toward(0.552_285, 0.868_407));
    let [d, e, f, g] = [0.631_494, 0.074_911, 0.372_824, 0.169_059].map(|part| part * radius);

    let mut path = Path::new();
    // Each corner with the directions in which its two sides leave it.
    let (x0, y0, x1, y1) = (r.x, r.y, r.x + r.w, r.y + r.h);
    let corners = [
        ((x1, y0), (-1.0, 0.0), (0.0, 1.0)),
        ((x1, y1), (0.0, -1.0), (-1.0, 0.0)),
        ((x0, y1), (1.0, 0.0), (0.0, -1.0)),
        ((x0, y0), (0.0, 1.0), (1.0, 0.0)),
    ];
    for (i, (corner, first, second)) in corners.into_iter().enumerate() {
        let at = |along: f32, across: f32| {
            let x = corner.0 + first.0 * along + second.0 * across;
            (x, corner.1 + first.1 * along + second.1 * across)
        };
        let start = at(a, 0.0);
        if i == 0 {
            path.move_to(start.0, start.1);
        } else {
            path.line_to(start.0, start.1);
        }
        let bends = [
            [at(b, 0.0), at(c, 0.0), at(d, e)],
            [at(f, g), at(g, f), at(e, d)],
            [at(0.0, c), at(0.0, b), at(0.0, a)],
        ];
        for [(x1, y1), (x2, y2), (x, y)] in bends {
            path.cubic_to(x1, y1, x2, y2, x, y);
        }
    }
    path.close();
    path
}

/// Whether nothing of the box's shorter sides is straight: then its corners are plain arcs.
fn is_round(r: Rect, radius: f32) -> bool {
    radius * 2.0 >= r.w.min(r.h)
}

/// Fills a box with rounded corners.
fn shape(p: &mut Painter<'_>, r: Rect, radius: f32, tone: u32) {
    let color = ink::color(tone);
    if radius <= 0.0 {
        p.rect(r, color);
    } else if is_round(r, radius) {
        p.rounded(r, radius, color);
    } else {
        p.fill_path(&smooth(r, radius), FillRule::NonZero, color);
    }
}

/// What lies under a part.
#[derive(Clone, Copy, Default)]
pub struct Back {
    pub radius: f32,
    pub tone: Option<Tone>,
    /// The tone while the pointer is over it.
    pub hover: Option<Tone>,
}

impl<'a> Pen<'_, 'a> {
    pub fn put(&mut self, pic: &Pic, x: f32, y: f32) {
        if let Some(bitmap) = &pic.bitmap {
            let image = self.ui.image(bitmap).size(pic.w, pic.h).pointer_events_none();
            image.absolute().left(x + pic.x).top(y + pic.y);
        } else if let Some(said) = &pic.said {
            self.say(said, ink::color(pic.color), x, y);
        }
    }

    /// Text of the engine's: its first baseline goes `said.base` below y.
    fn say(&mut self, said: &Laid, color: Color, x: f32, y: f32) {
        let (font, fonts) = (said.font, own_text::fonts());
        let m = fonts.metrics(font);
        // The engine has capitals in the middle of a line.
        let above = |line: f32| said.base - (line + m.cap_height) / 2.0;
        if said.count == 1 && said.middle == 0.0 {
            let text = self.ui.text(&*said.lines).font(font.kind).font_weight(font.weight);
            let text = text.text_size(font.size).tabular_nums(font.tabular_nums).text_color(color);
            let text = text.no_wrap().line_height(said.height);
            // Of a width of its own: else the engine cuts it to the room in what it stands in.
            text.w(said.width + 0.5).absolute().left(x).top(y + above(said.height));
            return;
        }
        // The painter's line is as high as its font.
        let above = above(m.ascent + m.descent);
        self.paint(rect(x, y, said.middle.max(said.width) + 1.0, said.height), |p| {
            for (i, line) in said.lines.split('\n').enumerate() {
                let left = match said.middle > 0.0 {
                    true => half((said.middle - fonts.measure(font, line)) / 2.0),
                    false => 0.0,
                };
                p.text(font, (left, above + said.step * i as f32), line, color);
            }
        });
    }

    /// A picture that fills a box with rounded corners, cut where it is wider or higher.
    pub fn framed(&mut self, pic: &Pic, r: Rect, radius: f32) {
        let Some(bitmap) = &pic.bitmap else {
            return;
        };
        let by = (r.w / pic.w).max(r.h / pic.h);
        let (w, h) = (pic.w * by, pic.h * by);
        self.within(r, radius, |pen| {
            let image = pen.ui.image(bitmap).size(w, h).pointer_events_none();
            image.absolute().left((r.w - w) / 2.0).top((r.h - h) / 2.0);
        });
    }

    /// Gives how wide the text is.
    pub fn text(&mut self, x: f32, y: f32, s: &str, font: Font, tone: Tone) -> f32 {
        self.cut(x, y, 0.0, s, font, tone)
    }

    /// Text that ends with an ellipsis past `max` points.
    pub fn cut(&mut self, x: f32, y: f32, max: f32, s: &str, font: Font, tone: Tone) -> f32 {
        let pic = self.ink.text(s, font, max, tone);
        self.put(&pic, x, y);
        pic.width
    }

    /// Text that ends at `x`; gives how wide it is.
    pub fn right(&mut self, x: f32, y: f32, s: &str, font: Font, tone: Tone) -> f32 {
        let pic = self.ink.text(s, font, 0.0, tone);
        self.put(&pic, x - pic.width, y);
        pic.width
    }

    /// Text with its middle at `x`.
    pub fn center(&mut self, x: f32, y: f32, s: &str, font: Font, tone: Tone) {
        let pic = self.ink.text(s, font, 0.0, tone);
        self.put(&pic, half(x - pic.width / 2.0), y);
    }

    /// A symbol in the middle of a box.
    pub fn symbol(&mut self, r: Rect, name: &str, font: Font, tone: Tone) {
        let pic = self.ink.symbol(name, font, tone);
        self.put(&pic, half(r.x + (r.w - pic.width) / 2.0), half(r.y + (r.h - pic.height) / 2.0));
    }

    /// A picture `aside` of the middle of a box, so much larger than it is.
    pub fn scaled(&mut self, pic: &Pic, r: Rect, aside: f32, by: f32) {
        if let Some(bitmap) = &pic.bitmap {
            // Its middle is where it rests at its own size.
            let at = |start: f32, side: f32, size: f32, part: f32| {
                half(start + (side - size) / 2.0) + size / 2.0 + (part - size / 2.0) * by
            };
            let (left, top) = (at(r.x, r.w, pic.width, pic.x), at(r.y, r.h, pic.height, pic.y));
            let image = self.ui.image(bitmap).size(pic.w * by, pic.h * by).pointer_events_none();
            image.absolute().left(left + aside).top(top);
        }
    }

    pub fn fill(&mut self, r: Rect, radius: f32, tone: Tone) {
        let tone = tone.of(self.ink.dark);
        self.paint(r, |p| shape(p, rect(0.0, 0.0, r.w, r.h), radius, tone));
    }

    /// The thumb of a slider or a switch, with the shadow it throws.
    pub fn thumb(&mut self, r: Rect) {
        let place = self.ui.stack().absolute().left(r.x).top(r.y).w(r.w).h(r.h);
        place.rounded(r.h / 2.0).bg(Color::hex(0xFFFFFF)).shadow(5.5, 1.0, Color::hex(0).alpha(0.12));
    }

    /// A line of one point along the inside of a box.
    pub fn outline(&mut self, r: Rect, radius: f32, tone: Tone) {
        self.border(r, radius, 1.0, tone);
    }

    pub fn border(&mut self, r: Rect, radius: f32, wide: f32, tone: Tone) {
        let color = ink::color(tone.of(self.ink.dark));
        self.paint(r, |p| {
            let middle = rect(wide / 2.0, wide / 2.0, r.w - wide, r.h - wide);
            let radius = radius - wide / 2.0;
            let path = if is_round(middle, radius) {
                let mut path = Path::new();
                path.rounded_rect(middle, radius);
                path
            } else {
                smooth(middle, radius)
            };
            p.stroke_path(&path, StrokeStyle::new(wide), color);
        });
    }

    /// Paints in a box, from its top left, what does not feel the pointer.
    pub fn paint(&mut self, r: Rect, draw: impl FnOnce(&mut Painter<'_>)) {
        self.ui.stack().absolute().left(r.x).top(r.y).children(|ui| {
            ui.canvas(r.w, r.h).pointer_events_none().paint(draw);
        });
    }

    /// Draws in a box, from its top left and cut at its edges and round corners.
    pub fn within(&mut self, r: Rect, radius: f32, draw: impl FnOnce(&mut Pen<'_, 'a>)) {
        let ink = &mut *self.ink;
        let area = self.ui.stack().absolute().left(r.x).top(r.y).w(r.w).h(r.h);
        area.rounded(radius).overflow_hidden().children(|ui| draw(&mut Pen { ui, ink }));
    }

    /// Draws what is so much paler than it is.
    pub fn faded(&mut self, share: f32, draw: impl FnOnce(&mut Pen<'_, 'a>)) {
        let ink = &mut *self.ink;
        let area = self.ui.stack().absolute().left(0).top(0).opacity(share);
        area.children(|ui| draw(&mut Pen { ui, ink }));
    }

    /// A part that can be pressed, drawn from its top left on `back`.
    pub fn part(
        &mut self,
        id: impl Hash,
        r: Rect,
        back: Back,
        draw: impl FnOnce(&mut Pen<'_, 'a>),
    ) -> Response {
        let ink = &mut *self.ink;
        self.ui.key(id, |ui| {
            ui.stack().absolute().left(r.x).top(r.y).w(r.w).h(r.h).children(|ui| {
                let area = ui.canvas(r.w, r.h).paint(|p| {
                    let hover = back.hover.filter(|_| p.response().hovered());
                    if let Some(tone) = hover.or(back.tone) {
                        shape(p, rect(0.0, 0.0, r.w, r.h), back.radius, tone.of(ink.dark));
                    }
                });
                draw(&mut Pen { ui, ink });
                area
            })
        })
    }

    /// Whether the pointer was pressed in `area` just now; a quick click is over already.
    pub fn struck(&self, area: &Response) -> bool {
        self.ui.input().pressed && (area.pressed() || area.clicked())
    }

    /// A part without a look of its own, over others that then do not feel the pointer.
    pub fn cover(&mut self, id: impl Hash, r: Rect) -> Response {
        self.part(id, r, Back::default(), |_| {})
    }
}
