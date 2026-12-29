// glass.x: what lies on glass over the palette or in a window of its own: it has a picture, drawn when what it shows changes
import allocator as ac
import cpui.src.core
import cpui.src.render
import nacoo.src.ink
import nacoo.src.mac
import nacoo.src.pal

// The slot of the menus.
const MENU = 2

pub type draw_t = fn(ptr<core.ui_core_t>):void

fn nothing(ptr<core.ui_core_t> ui) {}

pub type part_t:core.app_t = struct {
    int slot
    bool window // `slot` is one of mac's floating windows, which has its own place
    draw_t draw = nothing
    bool shown
    u64 key
    f32 scale
    f32 x
    f32 y
    f32 w
    f32 h
    f32 radius
    // Made when it is first shown.
    ptr<core.app_runner_t> runner
    ptr<core.offscreen_t> target
}

pub fn part_t.ui(*self, ptr<core.ui_core_t> ui) { self.draw(ui) }

pub fn part_t.hide(*self) {
    if !self.shown { return }
    self.shown = false
    // Until it is drawn anew the system may have its pixels: the window has a copy.
    if self.target != null { self.target.target.rest() }
    if self.window { mac.floater(self.slot as i32, 0, 0.0, 0.0, 0.0) } else if mac.GLASS { mac.glass(self.slot as i32, 0, 0.0, 0.0, 0.0, 0.0, 0.0) }
}

// `key` says what the picture shows: as long as it stays, so does the picture.
pub fn part_t.show(*self, u64 key, f32 x, f32 y, f32 w, f32 h, f32 radius) {
    if !mac.GLASS && !self.window {
        self.shown = true
        self.x = x
        self.y = y
        self.w = w
        self.h = h
        self.radius = radius
        return
    }
    var sized = w == self.w && h == self.h
    if !self.shown || !sized || x != self.x || y != self.y {
        if self.window { mac.floater(self.slot as i32, 1, w, h, radius) } else { mac.glass(self.slot as i32, 1, x, y, w, h, radius) }
    }
    self.shown = true
    self.x = x
    self.y = y
    sized = sized && self.scale == mac.scale
    if self.runner != null && sized && key == self.key { return }
    self.key = key
    self.scale = mac.scale
    self.w = w
    self.h = h
    if self.runner == null {
        var clear = render.color_hex(0xffffff).alpha(0.0)
        var theme = core.theme_light(true)
        theme.background = clear
        self.runner = ac.new(core.app_runner_new_theme(core.app_runner_app_for(self), w, h, theme))
        // All its text comes as pictures, so it is given no fonts.
        self.target = ac.new(core.offscreen_with_preload(w, h, mac.scale, clear, core.font_preload_t{}).transparent(true))
        self.runner.start()
    } else if !sized {
        self.runner.width = w
        self.runner.height = h
        self.target.target.resize_surface((w * mac.scale + 0.5) as i32, (h * mac.scale + 0.5) as i32, mac.scale)
    }
    self.target.frame(self.runner, pal.now)
    var s = self.target.snapshot()
    var px = &s.pixels[0] as anyptr
    if self.window { mac.float_pixels(self.slot as i32, px, s.width as i32, s.height as i32) } else { mac.glass_pixels(self.slot as i32, px, s.width as i32, s.height as i32) }
}

// --- where the system has no glass ------------------------------------------------------------------------------------------
//
// What would lie on it is part of the engine's picture there, on a background that lets a little through, or nothing.

// A background with its edge.
pub fn sheet(ptr<core.ui_core_t> ui, f32 x, f32 y, f32 w, f32 h, f32 radius, u32 color) {
    var edge = render.color_hex(0x000000).alpha(0.14)
    if ink.dark { edge = render.color_hex(0xffffff).alpha(0.16) }
    ui.stack().absolute().left(x).top(y).w_px(w).h_px(h).rounded(radius).bg(ink.color(color)).border(1.0 / mac.scale, edge).show()
}

// The part as it was shown, over what is drawn so far. The menu has a shadow, as it lies highest.
pub fn part_t.over(*self, ptr<core.ui_core_t> ui) {
    if mac.GLASS || !self.shown { return }
    if self.slot == MENU {
        ui.stack().absolute().left(0.0).top(0.0).w_px(pal.W).h_px(pal.H).rounded(26.0).overflow_hidden().children(fn(ptr<core.ui_core_t> ui) {
            ui.stack().absolute().left(self.x).top(self.y).w_px(self.w).h_px(self.h).rounded(self.radius).shadow(28.0, 8.0, render.color_hex(0x000000).alpha(0.28)).show()
        })
    }
    sheet(ui, self.x, self.y, self.w, self.h, self.radius, mac.raised())
    ui.stack().absolute().left(self.x).top(self.y).w_px(self.w).h_px(self.h).rounded(self.radius).overflow_hidden().children(fn(ptr<core.ui_core_t> ui) { self.draw(ui) })
}
