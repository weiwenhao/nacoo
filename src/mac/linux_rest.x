#!target linux
mod mac

import nacoo.src.str

pub fn warm() {}
pub fn quick_look(string path) {}
pub fn no_quick_look() {}
pub fn quick_looking():bool { return false }
pub fn share(string path, f32 x, f32 y, f32 w, f32 h) {}
pub fn drag_out(string paths) {}
pub fn allowed(int what, bool ask):bool { return true }
pub fn field(string text, f32 x, f32 y, f32 w, f32 h, f32 size) {}
pub fn no_field() {}
pub fn field_text():string { return '' }
pub fn menu_bar(string items) {}
pub fn no_menu_bar() {}
pub fn glass_pop(i32 slot, f32 by, f32 opacity, f32 x, f32 y) {}
pub fn choose(int kind):string { return '' }
pub fn guide(string title, f32 w, f32 h):bool { return false }
pub fn guide_open(bool opening, f32 x, f32 y, f32 side):f32 { return 0.0 }
pub fn still():bool { return false }
pub fn glass_tint(i32 slot, u32 color) {}
pub fn key_taken(int code, int mods):int { return 0 }
pub fn spotlight(int set):int { return -1 }
