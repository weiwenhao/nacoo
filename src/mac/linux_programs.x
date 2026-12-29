#!target linux
mod mac

// linux_programs.x: the apps that run, as far as they have windows: which is in front, bringing one there, and ending it. The windows are
// told of from when they are asked for until the launcher goes, so that a window of another app never wakes the hidden program. GNOME
// and KDE tell no program of them.
import allocator as ac
import cpui.src.core
import nacoo.src.str

// What had the keyboard when the launcher came, as the window calls itself.
string front = ''
// The app that starts again when its last window is gone, '' for none.
string returning = ''

fn see_windows() {
    if core.platform_native_watch_toplevels(true) { post(RUNNING, 0, '') }
}

fn windows_changed() {
    if returning.len() > 0 && windows_of(returning) == 0 {
        var i = app_at(returning)
        str.assign(&returning, '')
        if i >= 0 { start_app(i, '') }
    }
    if launcher_shown { post(RUNNING, 0, '') } else if returning.len() == 0 { core.platform_native_watch_toplevels(false) }
}

fn same(string a, string b):bool { return a.len() == b.len() && str.lower(a) == str.lower(b) }

// The app a window is of: by the id of its entry, or by what the entry says its windows call themselves. -1 for none.
fn app_of(string name):int {
    if name.len() == 0 { return -1 }
    var second = -1
    var i = 0
    for i < apps_found.len() {
        var a = &apps_found[i]
        if a.id == name || a.class == name { return i }
        if second < 0 && (same(a.id, name) || same(a.class, name)) { second = i }
        i += 1
    }
    return second
}

fn front_window():string {
    see_windows()
    var all = core.platform_native_toplevels()
    var i = 0
    for i < all.len() {
        if all[i].active { return all[i].app_id }
        i += 1
    }
    return ''
}

// The id of the app in front, as it is kept with a copy.
fn front_id():string {
    var name = front
    if !launcher_shown { name = front_window() }
    var i = app_of(name)
    if i < 0 { return str.at(name.ref(), name.len()) }
    return apps_found[i].id
}

fn front_is_terminal():bool {
    var i = app_of(front)
    return i >= 0 && apps_found[i].emulator
}

pub fn target():string {
    if !launcher_shown { str.assign(&front, front_window()) }
    if front.len() == 0 { return '' }
    var i = app_of(front)
    if i < 0 { return str.cat(front, '\t') }
    return str.cat3(apps_found[i].name, '\t', apps_found[i].path)
}

pub fn running():string {
    var all = core.platform_native_toplevels()
    var o = str.buf()
    var i = 0
    for i < all.len() {
        var a = app_of(all[i].app_id)
        i += 1
        if a < 0 { continue }
        if o.len() > 0 { o.byte(10) }
        o.add(apps_found[a].path)
    }
    return o.done()
}

fn windows_of(string path):int {
    var all = core.platform_native_toplevels()
    var n = 0
    var i = 0
    for i < all.len() {
        var a = app_of(all[i].app_id)
        if a >= 0 && apps_found[a].path == path { n += 1 }
        i += 1
    }
    return n
}

pub fn toggle(string path) {
    see_windows()
    var all = core.platform_native_toplevels()
    var i = 0
    for i < all.len() {
        var a = app_of(all[i].app_id)
        if a >= 0 && apps_found[a].path == path {
            core.platform_native_toplevel_activate(all[i].id)
            return
        }
        i += 1
    }
    open(path)
}

// As a click on the window's own button: the app may still ask.
pub fn quit(string path, bool force) {
    see_windows()
    var all = core.platform_native_toplevels()
    var i = 0
    for i < all.len() {
        var a = app_of(all[i].app_id)
        if path.len() == 0 || (a >= 0 && apps_found[a].path == path) { core.platform_native_toplevel_close(all[i].id) }
        i += 1
    }
}

pub fn restart(string path) {
    str.assign(&returning, path)
    quit(path, false)
    after(10000, stays)
}

// It asked, and the user kept it.
fn stays() { str.assign(&returning, '') }

// How many apps have windows; what quit does without a path ends them all.
pub fn quits():int {
    see_windows()
    var all = core.platform_native_toplevels()
    var n = 0
    var i = 0
    for i < all.len() {
        var k = 0
        for k < i && all[k].app_id != all[i].app_id {
            k += 1
        }
        if k == i { n += 1 }
        i += 1
    }
    return n
}
