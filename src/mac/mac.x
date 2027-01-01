mod mac

// mac.x: what nacoo asks of the system it runs on, the same on macOS (mac_darwin.x, over ../../native) and Linux (linux_*.x): text and
// pictures, windows, words, apps, files, the clipboard, keys. What each function does is told in ../../native/mac.h.

pub type img_t = struct {
    anyptr rgba
    i32 w
    i32 h
    f32 x
    f32 y
    f32 width
    f32 height
}

// How a text is written and a symbol drawn.
pub const MONO = 1
pub const ROUNDED = 2
pub const DIGITS = 4
pub const MIDDLE = 8
pub const CENTER = 16
pub const SERIF = 32
pub const PLAIN_BREAK = 64
pub const LAYERS = 128
pub const FIXED = 256
// Drawn by the system also where other text is not.
pub const NATIVE = 512

// The windows that are not the engine's.
pub const DIALOG = 0
pub const NOTE = 1
pub const LEVEL = 2

// The windows that are processes of their own, for `again`.
pub const SETTINGS = 0
pub const GUIDE = 1

// What `ahead` gives for a zone that is not there.
pub const NO_ZONE = -2147483648

// What `next` tells, numbered as in native/mac.h.
pub const NONE = 0
pub const HOTKEY = 1
pub const CLIP = 2
pub const APPS = 3
pub const RUNNING = 4
pub const RESIGN = 5
pub const LOOK = 6
pub const TOLD = 7
pub const OPEN = 8
pub const ACTED = 9
pub const KEY = 10
pub const INDEXED = 11
pub const READY = 12
pub const CHANGED = 13
pub const PRESS = 14
pub const POINT = 15
pub const UNOPENED = 16
pub const MOVED = 17
// Only on macOS: the display begins the picture that `next_picture` asked for.
pub const PICTURE = 18
// Only on Linux, where the program is started once more for it: what `--toggle` names.
pub const TOGGLE = 19
// The desktop did not bind the shortcuts, and why.
pub const UNBOUND = 20
// What index_count asked for: how many files and folders the index has, or while all is read -1 - how many were seen.
pub const COUNT = 21

// The keys held with a shortcut.
pub const CMD = 1
pub const SHIFT = 2
pub const OPT = 4
pub const CTRL = 8

// How many pixels a point has in the pictures; on Linux that of the screen the window is on.
pub f32 scale = 2.0
