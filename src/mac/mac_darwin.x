#!target darwin
mod mac

// mac_darwin.x: the system layer of macOS (../../native/mac.h) as nax sees it
import cpui.src.core
import libc
import nacoo.src.str

// Whether the system lays glass and the caret over the engine's picture.
pub const GLASS = true
pub const NO_WINDOWS = 'Nacoo needs the window server'
// ⌘ as it is written in a sentence.
pub const COMMAND = '⌘'

// What lists of the settings have before they are changed: the folders apps are looked for in, the apps whose copies are not recorded,
// and the names and folders that file search leaves.
pub const SCOPES = '/Applications\x1f/Applications/Utilities\x1f/System/Applications\x1f/System/Applications/Utilities\x1f/System/Library/CoreServices/Applications\x1f/System/Volumes/Preboot/Cryptexes/App/System/Applications\x1f/System/Library/CoreServices/Finder.app\x1f~/Applications'
pub const EXCEPT = 'com.apple.keychainaccess\x1fcom.apple.Passwords'
pub const IGNORED = 'node_modules\x1f.git\x1f.build\x1fbuild\x1fdist\x1ftarget\x1fDerivedData\x1fPods\x1f.next\x1f.venv\x1f*.photoslibrary\x1f~/.Trash\x1f~/.cache\x1f~/.npm\x1f~/Library/Application Support\x1f~/Library/Caches\x1f~/Library/Containers\x1f~/Library/Developer\x1f~/Library/Group Containers\x1f~/Library/Mail\x1f/Library/Caches\x1f/private/var/folders\x1f**/.claude/worktrees\x1f**/.codex/worktrees\x1f**/.cursor/worktrees\x1f**/.gemini/worktrees\x1f**/.windsurf/worktrees\x1f**/.local/share/opencode/worktree\x1f**/conductor/workspaces'

// The keys as they are on this system's keyboards; those of nacoo are thought of as a Mac's.
pub fn shortcut(core.shortcut_t s, bool selected):core.shortcut_t { return s }
pub fn chord(string keys):string { return keys }
pub fn cap(string key):string { return key }
pub const SUPER = '⌘'
pub const PACED = false
pub const FIELD = 120.0
pub const CROSS = 0.0
pub const HOTKEY_NAMES = false

// What windows and what lies over them have for a background where there is no glass.
pub fn backing():u32 { return 0 }
pub fn ground(u32 usual):u32 { return usual }
pub fn layer(u32 usual):u32 { return usual }
pub fn corner(f32 r):f32 { return r }
pub const FRAMED = false
pub fn shade():u32 { return 0 }
pub fn raised():u32 { return 0 }

// What the system makes for a turn of the loop goes with it.
#linkid objc_autoreleasePoolPush
pub fn pool():anyptr

#linkid objc_autoreleasePoolPop
pub fn drain(anyptr p)

#linkid mac_free
pub fn free(anyptr p)

#linkid mac_room
pub fn room(u64 n):anyptr

#linkid mac_room_free
pub fn room_free(anyptr p)

#linkid mac_text
fn c_text(anyptr s, i32 n, f32 size, i32 weight, i32 flags, f32 max, u32 color, ptr<img_t> out)

#linkid mac_text_width
fn c_text_width(anyptr s, i32 n, f32 size, i32 weight, i32 flags):f32

#linkid mac_text_carets
fn c_text_carets(anyptr s, i32 n, f32 size, i32 weight, i32 flags, anyptr out)

#linkid mac_paragraph
fn c_paragraph(anyptr s, i32 n, f32 size, i32 weight, i32 flags, f32 width, i32 lines, f32 leading, u32 color, ptr<img_t> out)

#linkid mac_symbol
fn c_symbol(anyptr name, f32 size, i32 weight, i32 flags, f32 fit, u32 color, ptr<img_t> out)

#linkid mac_tile
fn c_tile(anyptr symbol, u32 top, u32 bottom, f32 side, f32 extent, ptr<img_t> out)

#linkid mac_icon
fn c_icon(anyptr path, f32 side, ptr<img_t> out)

#linkid mac_file_icon
fn c_file_icon(anyptr path, f32 side, ptr<img_t> out)

#linkid mac_picture
fn c_picture(anyptr path, f32 w, f32 h, ptr<img_t> out)

#linkid mac_app
pub fn app(i32 role)

#linkid mac_dark
fn c_dark():i32

#linkid mac_look
pub fn look(i32 look)

#linkid mac_panel
fn c_panel(anyptr title, f32 w, f32 h, f32 radius):i32

#linkid mac_panel_show
pub fn panel_show()

#linkid mac_flush
pub fn flush()

#linkid mac_together
pub fn together(i32 later)

#linkid mac_panel_hide
pub fn panel_hide(i32 give_back)

#linkid mac_panel_visible
fn c_panel_visible():i32

#linkid mac_panel_height
pub fn panel_height(f32 h)

#linkid mac_panel_drag
fn c_panel_drag():i32

#linkid mac_panel_follow
fn c_panel_follow(i32 on)

#linkid mac_panel_at
fn c_panel_at(anyptr display, f32 x, f32 y, i32 middle)

#linkid mac_glass
pub fn glass(i32 slot, i32 shown, f32 x, f32 y, f32 w, f32 h, f32 radius)

#linkid mac_glass_pixels
pub fn glass_pixels(i32 slot, anyptr px, i32 w, i32 h)

#linkid mac_glass_pop
pub fn glass_pop(i32 slot, f32 scale, f32 opacity, f32 x, f32 y)

#linkid mac_caret
pub fn caret(i32 slot, f32 x, f32 y, f32 w, f32 h, u32 color, f64 since, f32 under)

#linkid mac_compact
pub fn compact(i32 shown, i32 buttons, i32 chosen)

#linkid mac_next_picture
pub fn next_picture()

#linkid mac_compact_shape
pub fn compact_shape(f32 wide, anyptr buttons, i32 n, f32 melt)

#linkid mac_window
fn c_window(anyptr title, f32 w, f32 h, f32 sidebar):i32

#linkid mac_window_name
fn c_window_name(anyptr title)

#linkid mac_guide
fn c_guide(anyptr title, f32 w, f32 h):i32

#linkid mac_guide_open
fn c_guide_open(i32 opening, f32 x, f32 y, f32 side):f32

#linkid mac_still
fn c_still():i32

#linkid mac_glass_tint
pub fn glass_tint(i32 slot, u32 color)

#linkid mac_float
pub fn floater(i32 which, i32 shown, f32 w, f32 h, f32 radius)

#linkid mac_float_pixels
pub fn float_pixels(i32 which, anyptr px, i32 w, i32 h)

#linkid mac_field
fn c_field(anyptr text, f32 x, f32 y, f32 w, f32 h, f32 size)

#linkid mac_field_text
fn c_field_text():anyptr

#linkid mac_popup
fn c_popup(anyptr items, i32 chosen, f32 x, f32 y):i32

#linkid mac_choose
fn c_choose(i32 kind):anyptr

#linkid mac_menu_bar
fn c_menu_bar(anyptr items)

#linkid mac_color
fn c_color(anyptr name):u32

#linkid mac_motion
fn c_motion(i32 on)

pub fn dark():bool { return c_dark() != 0 }

// A color of the system by its name, as the user has set it, in the look of now.
pub fn color(string name):u32 { return c_color(name.to_cstr() as anyptr) }

fn one(bool b):i32 {
    if b { return 1 }
    return 0
}

pub fn motion(bool on) { c_motion(one(on)) }

pub fn panel_visible():bool { return c_panel_visible() != 0 }
pub fn panel_drag():bool { return c_panel_drag() != 0 }
pub fn panel_follow(bool on) { c_panel_follow(one(on)) }
pub fn panel_at(string display, f32 x, f32 y, bool middle) { c_panel_at(z(display), x, y, one(middle)) }
pub fn panel_nowhere() { c_panel_at(null, 0.0, 0.0, 0) }

fn z(string s):anyptr { return s.to_cstr() as anyptr }

pub fn text(string s, f32 size, int weight, int flags, f32 max, u32 color):img_t {
    var o = img_t{}
    c_text(s.ref(), s.len() as i32, size, weight as i32, (flags & ~NATIVE) as i32, max, color, &o)
    return o
}

pub fn text_width(string s, f32 size, int weight, int flags):f32 {
    if s.len() == 0 { return 0.0 }
    if ours(s, flags) { return own_width(s, size, weight, flags) }
    return c_text_width(s.ref(), s.len() as i32, size, weight as i32, flags as i32)
}

// `out` gets s.len() + 1 numbers.
pub fn text_carets(string s, f32 size, int weight, int flags, ptr<vec<f32>> out) {
    str.clear<f32>(out)
    var i = 0
    for i <= s.len() {
        out.push(0.0)
        i += 1
    }
    if s.len() > 0 && ours(s, flags) {
        carets_of(s, font_of(size, weight, flags), out)
        return
    }
    if s.len() > 0 { c_text_carets(s.ref(), s.len() as i32, size, weight as i32, flags as i32, &(*out)[0] as anyptr) }
}

pub fn paragraph(string s, f32 size, int weight, int flags, f32 width, int lines, f32 leading, u32 color):img_t {
    var o = img_t{}
    c_paragraph(s.ref(), s.len() as i32, size, weight as i32, flags as i32, width, lines as i32, leading, color, &o)
    return o
}

pub fn symbol(string name, f32 size, int weight, int flags, f32 fit, u32 color):img_t {
    var o = img_t{}
    c_symbol(z(name), size, weight as i32, flags as i32, fit, color, &o)
    return o
}

pub fn tile(string name, u32 top, u32 bottom, f32 side, f32 extent):img_t {
    var o = img_t{}
    c_tile(z(name), top, bottom, side, extent, &o)
    return o
}

pub fn icon(string path, f32 side):img_t {
    var o = img_t{}
    c_icon(z(path), side, &o)
    return o
}

// So large that what is painted of it is as large as an app's.
pub fn file_icon(string path, f32 side):img_t {
    var o = img_t{}
    c_file_icon(z(path), side, &o)
    return o
}

pub fn picture(string path, f32 w, f32 h):img_t {
    var o = img_t{}
    c_picture(z(path), w, h, &o)
    return o
}

pub fn panel(core.platform_native_handle_t window, string title, f32 w, f32 h, f32 radius):bool { return c_panel(z(title), w, h, radius) != 0 }

// Before a frame is drawn for the panel that comes. True when it has another scale than the last one: the pictures have to be made again.
pub fn panel_open(ptr<core.app_runner_native_t> nat):bool { return false }

// Hands the launcher its events; how many changed something.
pub fn pump(ptr<core.app_runner_native_t> nat):int { return nat.pump_events() }
pub fn window(core.platform_native_handle_t window, string title, f32 w, f32 h, f32 sidebar):bool { return c_window(z(title), w, h, sidebar) != 0 }
pub fn guide(core.platform_native_handle_t window, string title, f32 w, f32 h):bool { return c_guide(z(title), w, h) != 0 }
pub fn guide_open(bool opening, f32 x, f32 y, f32 side):f32 { return c_guide_open(one(opening), x, y, side) }
pub fn still():bool { return c_still() != 0 }
pub fn window_name(string title) { c_window_name(z(title)) }
pub fn field(string text, f32 x, f32 y, f32 w, f32 h, f32 size) { c_field(z(text), x, y, w, h, size) }
pub fn no_field() { c_field(null, 0.0, 0.0, 0.0, 0.0, 0.0) }
pub fn field_text():string { return took(c_field_text()) }
pub fn popup(string items, int chosen, f32 x, f32 y):int { return c_popup(z(items), chosen as i32, x, y) as int }
pub fn choose(int kind):string { return took(c_choose(kind as i32)) }
pub fn menu_bar(string items) { c_menu_bar(z(items)) }
pub fn no_menu_bar() { c_menu_bar(null) }

// --- words ------------------------------------------------------------------------------------------------------------------

#linkid mac_data
fn c_data(i32 which, ptr<i64> n):anyptr

#linkid mac_language
fn c_language(anyptr name)

#linkid mac_languages
fn c_languages():anyptr

#linkid mac_fold
fn c_fold(anyptr s, i32 n):anyptr

#linkid mac_fold_name
fn c_fold_name(anyptr s, i32 n):anyptr

#linkid mac_latin
fn c_latin(anyptr s, i32 n):anyptr

#linkid mac_compare
fn c_compare(anyptr a, i32 na, anyptr b, i32 nb):i32

#linkid mac_compare_plain
fn c_compare_plain(anyptr a, i32 na, anyptr b, i32 nb):i32

// What came from C, for the frame.
fn took(anyptr p):string {
    if p == null { return '' }
    var s = str.at(p, libc.strlen(p as libc.cstr) as int)
    free(p)
    return s
}

// Where the words (0), the emoji (1) and the tables of the calculator (2) lie, and how many bytes.
pub fn data(int which):(anyptr, int) {
    i64 n = 0
    var p = c_data(which as i32, &n)
    return (p, n as int)
}

pub fn languages():string { return took(c_languages()) }

// The one the settings ask for, which the system's dates come in as well.
pub fn language(string name) { c_language(z(name)) }

fn is_ascii(string s):bool {
    var i = 0
    for i < s.len() && s[i] < 128 {
        i += 1
    }
    return i == s.len()
}

pub fn fold(string s):string {
    if is_ascii(s) { return str.lower(s) }
    return took(c_fold(s.ref(), s.len() as i32))
}

// The same for the names of files, which keep their width.
pub fn fold_name(string s):string {
    if is_ascii(s) { return str.lower(s) }
    return took(c_fold_name(s.ref(), s.len() as i32))
}

pub fn latin(string s):string {
    if is_ascii(s) { return '' }
    return took(c_latin(s.ref(), s.len() as i32))
}

pub fn compare(string a, string b):int { return c_compare(a.ref(), a.len() as i32, b.ref(), b.len() as i32) as int }
pub fn compare_plain(string a, string b):int { return c_compare_plain(a.ref(), a.len() as i32, b.ref(), b.len() as i32) as int }

// --- events -----------------------------------------------------------------------------------------------------------------

#linkid mac_next
fn c_next(ptr<i32> value, ptr<anyptr> text):i32

#linkid mac_tell
fn c_tell(anyptr what)

#linkid mac_tick
pub fn tick(i32 ms)

pub fn next():(int, int, string) {
    i32 value = 0
    anyptr text = null
    var kind = c_next(&value, &text) as int
    if kind == 0 { return (0, 0, '') }
    return (kind, value as int, took(text))
}

pub fn tell(string what) { c_tell(z(what)) }

// --- apps -------------------------------------------------------------------------------------------------------------------

#linkid mac_scan
fn c_scan(anyptr folders):i32

#linkid mac_apps
fn c_apps():anyptr

#linkid mac_running
fn c_running():anyptr

#linkid mac_target
fn c_target():anyptr

#linkid mac_open
fn c_open(anyptr what):i32

#linkid mac_toggle
fn c_toggle(anyptr path)

#linkid mac_quits
fn c_quits():i32

#linkid mac_reveal
fn c_reveal(anyptr path)

#linkid mac_quit
fn c_quit(anyptr path, i32 force)

#linkid mac_restart
fn c_restart(anyptr path)

#linkid mac_trash
fn c_trash(anyptr path):i32

#linkid mac_why
fn c_why():anyptr

pub fn scan(string folders):bool { return c_scan(z(folders)) != 0 }
pub fn apps():string { return took(c_apps()) }
pub fn running():string { return took(c_running()) }
pub fn target():string { return took(c_target()) }
pub fn open(string what):bool { return c_open(z(what)) != 0 }
pub fn toggle(string path) { c_toggle(z(path)) }
pub fn quits():int { return c_quits() as int }
pub fn reveal(string path) { c_reveal(z(path)) }
pub fn quit(string path, bool force) {
    if force { c_quit(z(path), 1) } else { c_quit(z(path), 0) }
}
pub fn restart(string path) { c_restart(z(path)) }
pub fn trash(string path):bool { return c_trash(z(path)) != 0 }
pub fn why():string { return took(c_why()) }

// --- this program, once more -------------------------------------------------------------------------------------------------

#linkid posix_spawn
fn spawn(ptr<i32> pid, libc.cstr path, anyptr files, anyptr how, anyptr args, anyptr env):i32

#linkid waitpid
fn wait(i32 pid, anyptr status, i32 how):i32

#linkid _NSGetEnviron
fn environment():ptr<anyptr>

[i32; 2] others = [0, 0]

// Starts it as `nacoo option page`, as the `which`-th of those it can be.
pub fn again(int which, string option, string page) {
    var path = argument(0)
    [anyptr; 4] args = [z(path), z(option), z(page), null]
    if spawn(&others[which], path.to_cstr(), null, null, &args[0] as anyptr, *environment()) != 0 { others[which] = 0 }
}

// Whether that one still runs.
pub fn is_there(int which):bool {
    if others[which] > 0 && wait(others[which], null, 1) == 0 { return true }
    others[which] = 0
    return false
}

// --- files ------------------------------------------------------------------------------------------------------------------

#linkid mac_warm
pub fn warm()

#linkid mac_helper
fn c_helper(i32 argc, anyptr argv):i32

#linkid _NSGetArgc
fn c_argc():ptr<i32>

#linkid _NSGetArgv
fn c_argv():ptr<anyptr>

// First thing in main: true when this process has done what it was started for: to list the files, or to have the nacoo that runs show itself.
pub fn helper():bool { return c_helper(*c_argc(), *c_argv()) != 0 }

pub fn argument(int i):string {
    if i >= (*c_argc() as int) { return '' }
    var p = *((*c_argv() as int + i * 8) as anyptr as ptr<anyptr>)
    return str.at(p, libc.strlen(p as libc.cstr) as int)
}

#linkid mac_index
fn c_index(anyptr roots, anyptr ignores, i32 hidden, anyptr out)

#linkid mac_index_anew
pub fn index_anew()

#linkid mac_index_count
pub fn index_count()

#linkid mac_index_hold
pub fn index_hold()

#linkid mac_index_part
fn c_index_part(i32 part, ptr<i64> n):anyptr

#linkid mac_index_release
pub fn index_release()

#linkid mac_map
fn c_map(anyptr path, ptr<i64> n):anyptr

#linkid mac_unmap
fn c_unmap(anyptr p, i64 n)

#linkid mac_facts
fn c_facts(anyptr path):anyptr

#linkid mac_thumb
fn c_thumb(anyptr path, f32 w, f32 h, i32 own)

#linkid mac_thumb_take
fn c_thumb_take(anyptr path, ptr<img_t> out):i32

#linkid mac_quick_look
fn c_quick_look(anyptr path)

#linkid mac_quick_looking
fn c_quick_looking():i32

#linkid mac_share
fn c_share(anyptr path, f32 x, f32 y, f32 w, f32 h)

#linkid mac_drag_out
fn c_drag_out(anyptr paths)

pub fn index(string roots, string ignores, bool hidden, string out) { c_index(z(roots), z(ignores), one(hidden), z(out)) }
pub fn no_index(string out) { c_index(null, null, 0, z(out)) }
pub fn index_part(int part):anyptr {
    i64 n = 0
    return c_index_part(part as i32, &n)
}
pub fn mapped(string path):(anyptr, int) {
    i64 n = 0
    var p = c_map(z(path), &n)
    return (p, n as int)
}
pub fn unmap(anyptr p, int n) { c_unmap(p, n as i64) }

#linkid mac_real
fn c_real(anyptr path):anyptr

// The path as the disk has it, '' when nothing is there.
pub fn real(string path):string { return took(c_real(z(path))) }

pub fn facts(string path):string { return took(c_facts(z(path))) }
pub fn thumb(string path, f32 w, f32 h, bool own) { c_thumb(z(path), w, h, one(own)) }
pub fn thumb_take(string path):(bool, img_t) {
    var o = img_t{}
    var ok = c_thumb_take(z(path), &o) != 0
    return (ok, o)
}
pub fn quick_look(string path) { c_quick_look(z(path)) }
pub fn no_quick_look() { c_quick_look(null) }
pub fn quick_looking():bool { return c_quick_looking() != 0 }
pub fn share(string path, f32 x, f32 y, f32 w, f32 h) { c_share(z(path), x, y, w, h) }
pub fn drag_out(string paths) { c_drag_out(z(paths)) }

// --- the pasteboard ---------------------------------------------------------------------------------------------------------

#linkid mac_clip_watch
fn c_clip_watch(i32 on, anyptr folder, anyptr except)

#linkid mac_clip_text
fn c_clip_text(anyptr s, i32 n)

#linkid mac_clip_files
fn c_clip_files(anyptr paths):i32

#linkid mac_clip_image
fn c_clip_image(anyptr path):i32

#linkid mac_paste
fn c_paste(i32 delay):i32

pub fn clip_watch(bool on, string folder, string except) {
    var v = 0 as i32
    if on { v = 1 }
    c_clip_watch(v, z(folder), z(except))
}
pub fn clip_text(string s) { c_clip_text(s.ref(), s.len() as i32) }
pub fn clip_files(string paths):bool { return c_clip_files(z(paths)) != 0 }
pub fn clip_image(string path):bool { return c_clip_image(z(path)) != 0 }
pub fn paste(int delay):bool { return c_paste(delay as i32) != 0 }

// --- keys -------------------------------------------------------------------------------------------------------------------

#linkid mac_hotkey
fn c_hotkey(i32 id, i32 code, i32 mods):i32

#linkid mac_key_name
fn c_key_name(i32 code):anyptr

#linkid mac_record
pub fn record(i32 on)

#linkid mac_key_taken
fn c_key_taken(i32 code, i32 mods):i32

#linkid mac_spotlight
fn c_spotlight(i32 set):i32

pub fn key_taken(int code, int mods):int { return c_key_taken(code as i32, mods as i32) as int }
pub fn spotlight(int set):int { return c_spotlight(set as i32) as int }

pub fn hotkey(int id, int code, int mods, string key, string name):bool { return c_hotkey(id as i32, code as i32, mods as i32) != 0 }
pub fn key_name(int code):string { return took(c_key_name(code as i32)) }

// --- the system -------------------------------------------------------------------------------------------------------------

#linkid mac_action
fn c_action(anyptr id, f32 value)

#linkid mac_volume
fn c_volume(ptr<f32> level):i32

#linkid mac_trash_asks
fn c_trash_asks():i32

#linkid mac_allowed
fn c_allowed(i32 what, i32 ask):i32

#linkid mac_login_item
fn c_login_item(i32 on):i32

#linkid mac_date
fn c_date(f64 when, i32 style):anyptr

#linkid mac_bytes
fn c_bytes(i64 n):anyptr

#linkid mac_kind
fn c_kind(anyptr path):anyptr

#linkid mac_app_named
fn c_app_named(anyptr bundle):anyptr

#linkid mac_folder
fn c_folder(i32 which):anyptr

// Whether there is such a system action, entry of a menu or row of the settings here.
pub fn can(string id):bool { return true }
// The system has menus and a window to choose files that a call waits for.
pub const POPUP = true
// How much higher the settings' sidebar begins than under a window's three buttons.
pub const SIDEBAR = 0.0
// What the whole disk is called.
pub const ROOT = 'Macintosh HD'
// How many pixels `v` points have.
pub fn pixels(f32 v):i32 { return (v * 2.0) as i32 }
// The launcher's shortcut until another is chosen: ⌥ and space.
pub const USUAL = '49|4'
pub fn action(string id, f32 value) { c_action(z(id), value) }
pub fn volume():(f32, bool) {
    f32 level = 0.0
    var muted = c_volume(&level)
    return (level, muted == 1)
}
pub fn trash_asks():bool { return c_trash_asks() != 0 }
pub fn allowed(int what, bool ask):bool {
    if ask { return c_allowed(what as i32, 1) != 0 }
    return c_allowed(what as i32, 0) != 0
}
pub fn login_item(int on):bool { return c_login_item(on as i32) != 0 }
pub fn date(f64 when, int style):string { return took(c_date(when, style as i32)) }
pub fn bytes(int n):string { return took(c_bytes(n as i64)) }
pub fn kind(string path):string { return took(c_kind(z(path))) }
pub fn app_named(string bundle):string { return took(c_app_named(z(bundle))) }
pub fn folder(int which):string { return took(c_folder(which as i32)) }

// --- the calculator ---------------------------------------------------------------------------------------------------------

#linkid mac_region
fn c_region():anyptr

#linkid mac_ahead
fn c_ahead(anyptr zone, f64 when):i32

#linkid mac_moment
fn c_moment(f64 when, anyptr zone, anyptr letters, i32 fit, anyptr locale):anyptr

#linkid mac_days_away
fn c_days_away(i32 days, anyptr locale):anyptr

pub fn region():string { return took(c_region()) }
// NO_ZONE when there is no such zone.
pub fn ahead(string zone, f64 when):int { return c_ahead(z(zone), when) as int }
// `locale` is for tests; empty: the user's.
pub fn moment(f64 when, string zone, string letters, bool fit, string locale):string { return took(c_moment(when, z(zone), z(letters), one(fit), z(locale))) }
pub fn days_away(int days, string locale):string { return took(c_days_away(days as i32, z(locale))) }
