#!target windows
mod mac

// windows_hotkeys.x: shortcuts that work everywhere, and a shortcut that is recorded
import allocator as ac
import libc
import nacoo.src.str

pub const HOTKEY_NAMES = false
// ⌥Space, as PowerToys Run has it
pub const USUAL = '49|4'

// The named keys: the system's code, the one that stands for it in the settings (the Mac's), and what is on its cap.
const NAMED = '32 49 Space|13 36 ↵|9 48 ⇥|27 53 Esc|8 51 ⌫|46 117 ⌦|45 114 Ins|36 115 Home|35 119 End|33 116 PgUp|34 121 PgDn|37 123 ←|39 124 →|40 125 ↓|38 126 ↑|112 122 F1|113 120 F2|114 99 F3|115 118 F4|116 96 F5|117 97 F6|118 98 F7|119 100 F8|120 101 F9|121 109 F10|122 103 F11|123 111 F12|96 82 Num0|97 83 Num1|98 84 Num2|99 85 Num3|100 86 Num4|101 87 Num5|102 88 Num6|103 89 Num7|104 91 Num8|105 92 Num9'

#linkid RegisterHotKey
fn register_hotkey(anyptr window, i32 id, u32 mods, u32 key):i32

#linkid UnregisterHotKey
fn unregister_hotkey(anyptr window, i32 id):i32

#linkid VkKeyScanW
fn key_of_character(u16 c):i16

#linkid MapVirtualKeyW
fn map_key(u32 key, u32 how):u32

type hotkey_t = struct {
    int id
    int code
    int mods
}

vec<hotkey_t> hotkeys = []
// The process that records a shortcut, while it does: the shortcuts do not answer.
anyptr holder = null

// What the settings have as the system has it, 0 when there is no such key.
fn key_from(int code):u32 {
    if code < CHARACTERS { return str.number(looked_up(NAMED, 1, str.of(code), 0)) as u32 }
    var key = key_of_character((code - CHARACTERS) as u16) as int
    if key < 0 { return 0 }
    return (key & 255) as u32
}

// MOD_NOREPEAT with MOD_ALT, MOD_CONTROL, MOD_SHIFT and MOD_WIN.
fn bind_key(int id, int code, int mods):bool {
    u32 held = 0x4000
    if (mods & OPT) != 0 { held = held | 1 }
    if (mods & CTRL) != 0 { held = held | 2 }
    if (mods & SHIFT) != 0 { held = held | 4 }
    if (mods & CMD) != 0 { held = held | 8 }
    return register_hotkey(ear, id as i32, held, key_from(code)) != 0
}

pub fn hotkey(int id, int code, int mods, string key, string name):bool {
    if hotkeys.cap() == 0 { hotkeys = vec<hotkey_t>.alloc(&ac.heap, hotkey_t{}, 0) }
    var i = 0
    for i < hotkeys.len() {
        if hotkeys[i].id == id {
            unregister_hotkey(ear, id as i32)
            str.remove<hotkey_t>(&hotkeys, i)
        } else { i += 1 }
    }
    if code < 0 { return true }
    hotkeys.push(hotkey_t{id: id, code: code, mods: mods})
    return holder != null || bind_key(id, code, mods)
}

// Whether another program or the system has it. Only while the launcher's are held.
pub fn key_taken(int code, int mods):int {
    if bind_key(0xBFFF, code, mods) {
        unregister_hotkey(ear, 0xBFFF)
        return 0
    }
    return 1
}

// Windows keeps its own shortcuts.
pub fn spotlight(int set):int { return -1 }

const HOLD = 'hold'
const LET = 'let'

// The process of the window `by` records: until it says so, or ends, it is the only one to get the keys.
fn hold_keys(anyptr by) {
    for h in hotkeys { unregister_hotkey(ear, h.id as i32) }
    u32 process = 0
    process_of_window(by, &process)
    holder = open_process(0x100000, 0, process)
    work(holder, wait_forever, let_keys)
    tell('held')
}

// `of`: the process that has ended, null when it says so itself.
fn let_keys(anyptr of) {
    if of != null { close_handle(of) }
    if holder == null || (of != null && of != holder) { return }
    holder = null
    for h in hotkeys { bind_key(h.id, h.code, h.mods) }
}

// --- recording ------------------------------------------------------------------------------------------------------------------

#linkid SetWindowsHookExW
fn set_hook(i32 what, anyptr proc, anyptr module, u32 thread):anyptr

#linkid UnhookWindowsHookEx
fn end_hook(anyptr hook):i32

#linkid CallNextHookEx
fn next_hook(anyptr hook, i32 code, u64 w, i64 l):i64

#linkid GetForegroundWindow
fn front_window():anyptr

anyptr recording = null
// The modifiers that are down.
int recorded_mods = 0

// The keys of this window go to KEY and nowhere else. Shortcuts with the key that has Windows' mark come only to such a hook, so PowerToys
// records them in the same way.
pub fn record(i32 on) {
    if (on != 0) == (recording != null) { return }
    if on == 0 {
        end_hook(recording)
        recording = null
        tell(LET)
        return
    }
    recorded_mods = 0
    // WH_KEYBOARD_LL
    recording = set_hook(13, libc.to_cfn(key_recorded as anyptr), module_handle(null), 0)
    tell(HOLD)
}

fn mod_of(int key):int {
    if key == 0x5B || key == 0x5C { return CMD }
    if key == 0x10 || key == 0xA0 || key == 0xA1 { return SHIFT }
    if key == 0x12 || key == 0xA4 || key == 0xA5 { return OPT }
    if key == 0x11 || key == 0xA2 || key == 0xA3 { return CTRL }
    return 0
}

fn key_recorded(i32 code, u64 w, i64 l):i64 {
    if code != 0 || front_window() != (launcher.id as anyptr) {
        recorded_mods = 0
        return next_hook(null, code, w, l)
    }
    var key = *(l as anyptr as ptr<u32>) as int
    // WM_KEYDOWN, WM_SYSKEYDOWN
    var down = w == 0x0100 || w == 0x0104
    var mod = mod_of(key)
    if mod != 0 {
        if down { recorded_mods = recorded_mods | mod } else { recorded_mods = recorded_mods & ~mod }
        post(KEY, 0xffff | recorded_mods << 16, '')
        return 1
    }
    if !down { return 1 }
    var named = looked_up(NAMED, 0, str.of(key), 1)
    if named.len() > 0 { post(KEY, str.number(named) | recorded_mods << 16, '') } else {
        // MAPVK_VK_TO_CHAR, without the bit of a dead key.
        var c = map_key(key as u32, 2) as int & 0xFFFF
        if c >= 65 && c <= 90 { c += 32 }
        if c > 32 { post(KEY, (CHARACTERS + c) | recorded_mods << 16, '') }
    }
    return 1
}
