#!target linux
mod mac

import nacoo.src.str

pub fn reveal(string path) {}
pub fn trash(string path):bool { return false }
pub fn why():string { return '' }
pub fn walk(string roots, string ignores, bool hidden, string out) {}
pub fn watch(string roots, string ignores, bool hidden, string out) {}
pub fn no_watch() {}
pub fn quick_look(string path) {}
pub fn no_quick_look() {}
pub fn quick_looking():bool { return false }
pub fn share(string path, f32 x, f32 y, f32 w, f32 h) {}
pub fn drag_out(string paths) {}
pub fn hotkey(int id, int code, int mods):bool { return false }
pub fn key_name(int code):string { return '' }
pub fn record(i32 on) {}
pub fn action(string id, f32 value) {}
pub fn volume():(f32, bool) { return (0.5, false) }
pub fn trash_asks():bool { return true }
pub fn allowed(int what, bool ask):bool { return true }
pub fn login_item(int on):bool { return false }
pub fn window_name(string title) {}
pub fn field(string text, f32 x, f32 y, f32 w, f32 h, f32 size) {}
pub fn no_field() {}
pub fn field_text():string { return '' }
pub fn popup(string items, int chosen, f32 x, f32 y):int { return -1 }
pub fn choose(int kind):string { return '' }
pub fn menu_bar(string items) {}
pub fn no_menu_bar() {}
pub fn glass_pop(i32 slot, f32 by, f32 opacity, f32 x, f32 y) {}
