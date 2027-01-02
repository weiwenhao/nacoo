#!target linux, windows
mod mac

// own_keys.x: the keys. nacoo thinks of its shortcuts as a Mac's; here Ctrl does what ⌘ does there, as in every program of Linux and
// Windows: Super, the key with Windows' mark, belongs to the system. The few shortcuts with ⌃ beside ⌘ get Shift for it
import cpui.src.core
import nacoo.src.str

// ⌘ as it is written in a sentence.
pub const COMMAND = 'Ctrl+'

// CMD in a shortcut that works everywhere, which is no other key here.
pub const SUPER = '❖'
#target linux
const SUPER_CAP = 'Super'
#target windows
const SUPER_CAP = 'Win'

// The Mac's shortcut for what was pressed. `selected`: some of the field's text is, which Ctrl+X cuts then.
pub fn shortcut(core.shortcut_t pressed, bool selected):core.shortcut_t {
    var s = pressed
    if !s.mods.ctrl { return s }
    var shift = s.mods.shift
    var alt = s.mods.alt
    if s.key.kind != 0 {
        var k = s.key.named
        if k == core.KEY_ENTER && shift { s.mods.shift = false } else {
            s.mods.ctrl = false
            // By words in a text.
            if !alt && (k == core.KEY_LEFT || k == core.KEY_RIGHT || k == core.KEY_BACKSPACE || k == core.KEY_DELETE) {
                s.mods.alt = true
                return s
            }
        }
        s.mods.cmd = true
        return s
    }
    var c = s.key.ch as int | 32
    // Delete, delete all, quit and force to quit have ⌃ alone.
    if (c == 120 && (shift || !selected)) || (c == 113 && shift) { return s }
    s.mods.cmd = true
    if c == 99 && shift && alt {
        s.mods.shift = false
        s.mods.alt = false
    } else { s.mods.ctrl = false }
    return s
}

// The same way back: how a shortcut is shown, Ctrl first.
pub fn chord(string keys):string {
    if str.find(keys, '⌘', 0) < 0 { return keys }
    if keys == '⌃⌘↵' { return '⌃⇧↵' }
    if keys == '⌃⌘C' { return '⌃⌥⇧C' }
    var o = str.buf()
    o.add('⌃')
    var i = 0
    for i < keys.len() {
        var n = 1
        if keys[i] >= 128 { n = str.rune(keys, i)[1] }
        var one = str.sub(keys, i, i + n)
        if one != '⌘' { o.add(one) }
        i += n
    }
    return o.done()
}

pub fn cap(string key):string {
    if key == '⌃' { return 'Ctrl' }
    if key == '⌥' { return 'Alt' }
    if key == '⇧' { return 'Shift' }
    if key == SUPER { return SUPER_CAP }
    return key
}

// --- how a key is written in the settings ------------------------------------------------------------------------------------------

// Keys without a character have the code of the Mac's, which NAMED has with what is on their cap; the others their character, from here on.
const CHARACTERS = 0x400

// The word `give` of the line of `table` whose word `by` is `what`, '' when there is none.
fn looked_up(string table, int by, string what, int give):string {
    var lines = str.split(table, 124)
    var out = ''
    var i = 0
    for i < lines.len() && out.len() == 0 {
        var parts = str.split(lines[i], 32)
        if parts[by] == what { out = parts[give] }
        parts.deinit()
        i += 1
    }
    lines.deinit()
    return out
}

fn character(int code):string {
    var o = str.buf()
    core.text_edit_push_cp(&o.b, code - CHARACTERS)
    return o.done()
}

pub fn key_name(int code):string {
    if code < 0 { return '' }
    if code < CHARACTERS { return looked_up(NAMED, 1, str.of(code), 2) }
    return str.capital(character(code))
}
