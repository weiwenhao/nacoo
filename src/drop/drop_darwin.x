#!target darwin
mod drop

// drop_darwin.x: the system's own menu, whose call waits for the choice
import cpui.src.core
import nacoo.src.mac

pub const open = false

pub fn ask(string lines, int own_line, f32 left, f32 top, f32 wide_most, f32 high_most, fn(int):void then) {
    var i = mac.popup(lines, own_line, left, top)
    if i >= 0 { then(i) }
}

pub fn close() {}
pub fn point(f32 wheel) {}
pub fn key(core.shortcut_t s):bool { return false }
pub fn show(ptr<core.ui_core_t> ui) {}
