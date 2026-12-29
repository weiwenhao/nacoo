// actions.x: the system's actions and the trash of the layer for Linux, against the stand-ins of tests/linux/test.sh; not to be run by itself
import libc
import nacoo.src.mac
import nacoo.src.str

// What the layer posts until there is an event of `kind`, for two seconds at most.
fn until(int kind):(int, string) {
    var i = 0
    for i < 200 {
        var e = mac.next()
        if e[0] == kind { return (e[1], e[2]) }
        if e[0] == 0 {
            libc.usleep(10000)
            i += 1
        }
    }
    return (-1, 'no answer')
}

fn act(string id, f32 value) {
    mac.action(id, value)
    var e = until(mac.ACTED)
    println(id, e[0], e[1])
}

// One that tells nothing when it went well.
fn quietly(string id) {
    mac.action(id, 0.0)
    var i = 0
    for i < 20 {
        var e = mac.next()
        if e[0] == mac.ACTED { println(id, e[1], e[2]) }
        libc.usleep(10000)
        i += 1
    }
}

// Shortcuts that the desktop binds. With GNOME's name, as it has them.
fn hotkeys() {
    mac.app(1)
    mac.hotkey(0, 49, mac.CMD, 'launcher', 'Show Launcher')
    mac.hotkey(1, 0x400 + 46, mac.CTRL | mac.SHIFT, 'command:search-emoji', 'Search Emoji')
    println('pressed', until(mac.HOTKEY)[0])
    // The same again binds nothing, and another set binds in a new session.
    mac.hotkey(1, 0x400 + 46, mac.CTRL | mac.SHIFT, 'command:search-emoji', 'Search Emoji')
    println('pressed', until(mac.HOTKEY)[0])
    mac.hotkey(1, -1, 0, '', '')
    mac.hotkey(0, 122, mac.OPT, 'launcher', 'Show Launcher')
    println('pressed', until(mac.HOTKEY)[0])
    println(mac.key_name(49), mac.key_name(122), mac.key_name(0x400 + 97), mac.key_name(0x400 + 46))
    mac.hotkey(0, 122, mac.OPT, 'taken', 'Show Launcher')
    println('not bound', until(mac.UNBOUND)[1])
}

fn main() {
    str.start()
    // The names of symbols: whether there is a picture of each.
    if mac.argument(1) == 'symbols' {
        var i = 2
        for mac.argument(i).len() > 0 {
            if !mac.has_symbol(mac.argument(i)) { println(mac.argument(i)) }
            i += 1
        }
        return
    }
    if mac.argument(1) == 'hotkeys' {
        hotkeys()
        return
    }
    quietly('lock-screen')
    quietly('sleep')
    act('restart', 0.0)
    quietly('shut-down')
    quietly('log-out')
    quietly('play-pause')
    quietly('next-track')
    quietly('previous-track')
    act('toggle-mute', 0.0)
    act('volume-up', 0.0)
    act('volume-0', 0.0)
    act('set-volume', 0.35)
    act('toggle-microphone-mute', 0.0)
    act('toggle-system-appearance', 0.0)
    act('toggle-bluetooth', 0.0)
    act('toggle-bluetooth', 0.0)
    quietly('open-trash')
    var home = mac.folder(1)
    mac.reveal(str.cat(home, '/a b.txt'))
    until(-2)
    println('trash', mac.trash(str.cat(home, '/a b.txt')), mac.trash(str.cat(home, '/sub/a b.txt')), mac.trash(str.cat(home, '/sub')))
    println('trash of what is not there', mac.trash(str.cat(home, '/none')), mac.why())
}
