#!target linux
mod mac

// linux_actions.x: the system's actions: over D-Bus to logind, the players and BlueZ, and with the programs that set the sound and the look.
// Those that have no way common to Linux's desktops are not there: the screen saver, the desktop, the notifications and the like.
import allocator as ac
import cpui.src.core
import nacoo.src.str

pub fn can(string id):bool {
    if id == 'lock-screen' || id == 'sleep' || id == 'restart' || id == 'shut-down' || id == 'log-out' || id == 'open-trash' || id == 'empty-trash' || id == 'play-pause' || id == 'next-track' || id == 'previous-track' { return true }
    if id == 'toggle-mute' || id == 'toggle-microphone-mute' || id == 'volume-up' || id == 'volume-down' || id == 'set-volume' || id == 'volume-0' || id == 'volume-25' || id == 'volume-50' || id == 'volume-75' || id == 'volume-100' { return program('wpctl').len() > 0 }
    // Plasma has its look elsewhere.
    if id == 'toggle-system-appearance' { return !desktop_is('KDE') && program('gsettings').len() > 0 }
    if id == 'quit-all-apps' { return !desktop_is('KDE') && !desktop_is('GNOME') }
    // GNOME and Plasma have a portal that binds keys to what a program offers; elsewhere the user binds them to nacoo's command.
    if id == 'hotkeys' { return desktop_is('KDE') || desktop_is('GNOME') }
    // Not every compositor lets a program press keys.
    if id == 'paste' { return core.platform_native_can_press_keys() }
    if id == 'toggle-bluetooth' { return exists('/sys/class/bluetooth/hci0') }
    return false
}

// The action under way, for the answer to it.
string acting = ''

fn not_done(string why) { post(ACTED, 2, str.cat3(acting, '\t', why)) }

fn nothing():vec<u8> { return vec<u8>.alloc(&ac.heap, 0, 0) }

// An answer that matters only when it is an error, whose text is the first of what it has.
fn answered(bool ok, ptr<core.dbus_message_t> m) { if !ok { not_done(text_of(&m.body)) } }

fn ask(ptr<wire_t> wire, string to, string path, string from, string member, string signature, vec<u8> body, fn(bool, ptr<core.dbus_message_t>):void then) {
    if !wire.call(to, path, from, member, signature, body, then) { not_done('D-Bus is not running.') }
}

const LOGIND = 'org.freedesktop.login1'
const LOGIND_SESSION = 'org.freedesktop.login1.Session'
// The one this program is of, or the user's on the screen.
const SESSION_PATH = '/org/freedesktop/login1/session/auto'

// `asks`: the system may ask for a password when it needs one.
fn power(string member) {
    var asks = nothing()
    core.dbus_put_word(&asks, 1)
    ask(&system, LOGIND, '/org/freedesktop/login1', 'org.freedesktop.login1.Manager', member, 'b', asks, answered)
}

fn log_out() {
    if desktop_is('GNOME') {
        // 1: without asking again.
        var how = nothing()
        core.dbus_put_word(&how, 1)
        ask(&session, 'org.gnome.SessionManager', '/org/gnome/SessionManager', 'org.gnome.SessionManager', 'Logout', 'u', how, answered)
    } else if desktop_is('KDE') { ask(&session, 'org.kde.Shutdown', '/Shutdown', 'org.kde.Shutdown', 'logout', '', nothing(), answered) } else { ask(&system, LOGIND, SESSION_PATH, LOGIND_SESSION, 'Terminate', '', nothing(), answered) }
}

pub fn action(string id, f32 value) {
    str.assign(&acting, id)
    if id == 'lock-screen' { ask(&system, LOGIND, SESSION_PATH, LOGIND_SESSION, 'Lock', '', nothing(), answered) } else if id == 'sleep' { power('Suspend') } else if id == 'restart' { power('Reboot') } else if id == 'shut-down' { power('PowerOff') } else if id == 'log-out' { log_out() } else if id == 'play-pause' { play('PlayPause') } else if id == 'next-track' { play('Next') } else if id == 'previous-track' { play('Previous') } else if id == 'toggle-mute' { sound('wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle') } else if id == 'toggle-microphone-mute' { microphone() } else if id == 'volume-up' { louder('-l 1 ', '5%+') } else if id == 'volume-down' { louder('', '5%-') } else if id == 'set-volume' { louder('', str.cat(str.of((value * 100.0 + 0.5) as int), '%')) } else if str.starts(id, 'volume-') { louder('', str.cat(str.sub(id, 7, id.len()), '%')) } else if id == 'toggle-system-appearance' { look_other() } else if id == 'open-trash' { show_folder('trash:///') } else if id == 'empty-trash' { empty_trash() } else if id == 'quit-all-apps' { quit('', false) } else if id == 'toggle-bluetooth' { ask(&system, 'org.bluez', BLUETOOTH, 'org.freedesktop.DBus.Properties', 'Get', 'ss', words_of('org.bluez.Adapter1', 'Powered'), got_bluetooth) }
}

// --- what plays -------------------------------------------------------------------------------------------------------------

const PLAYER = 'org.mpris.MediaPlayer2'

// The programs that play, as MPRIS has them, and which of them is asked whether it does now.
vec<string> players = []
int player = 0
string order = ''

fn play(string member) {
    str.assign(&order, member)
    ask(&session, 'org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'ListNames', '', nothing(), got_names)
}

fn got_names(bool ok, ptr<core.dbus_message_t> m) {
    if !ok {
        answered(ok, m)
        return
    }
    if players.cap() == 0 { players = vec<string>.alloc(&ac.heap, '', 0) }
    var i = 0
    for i < players.len() {
        str.drop(&players[i])
        i += 1
    }
    str.clear<string>(&players)
    var end = m.body.array(4)
    for m.body.at < end && !m.body.bad {
        var name = text_of(&m.body)
        if str.starts(name, str.cat(PLAYER, '.')) { players.push(str.keep(name)) }
    }
    player = 0
    ask_player()
}

fn ask_player() {
    if players.len() == 0 {
        post(ACTED, 1, 'Nothing Is Playing')
        return
    }
    // When none plays it is the first that goes on.
    if player == players.len() {
        player = 0
        tell_player()
        return
    }
    ask(&session, players[player], '/org/mpris/MediaPlayer2', 'org.freedesktop.DBus.Properties', 'Get', 'ss', words_of(str.cat(PLAYER, '.Player'), 'PlaybackStatus'), got_status)
}

fn got_status(bool ok, ptr<core.dbus_message_t> m) {
    if ok && unpacked(&m.body) == 's' && text_of(&m.body) == 'Playing' { tell_player() } else {
        player += 1
        ask_player()
    }
}

fn tell_player() { ask(&session, players[player], '/org/mpris/MediaPlayer2', str.cat(PLAYER, '.Player'), order, '', nothing(), answered) }

// --- the sound, with WirePlumber's wpctl -------------------------------------------------------------------------------------

// The first number of "Volume: 0.45 [MUTED]" and whether the rest is there. False when there is no such line.
fn heard_volume(string s):(bool, f32, bool) {
    if !str.starts(s, 'Volume: ') { return (false, 0.0, false) }
    return (true, str.real(str.sub(s, 8, s.len())), str.has(s, '[MUTED]'))
}

pub fn volume():(f32, bool) {
    var v = heard_volume(said_by('wpctl get-volume @DEFAULT_AUDIO_SINK@'))
    return (v[1], v[2])
}

fn sound(string command) {
    var v = heard_volume(said_by(str.cat(command, '; wpctl get-volume @DEFAULT_AUDIO_SINK@')))
    if !v[0] {
        not_done('No audio output device is available.')
        return
    }
    var off = 0
    if v[2] { off = 1 }
    post(ACTED, 3, str.cat3(str.of((v[1] * 100.0 + 0.5) as int), '\t', str.of(off)))
}

// What sets the volume makes it heard too.
fn louder(string how, string to) {
    var command = str.cat(str.cat3('wpctl set-volume ', how, '@DEFAULT_AUDIO_SINK@ '), to)
    if to != '0%' { command = str.cat(command, '; wpctl set-mute @DEFAULT_AUDIO_SINK@ 0') }
    sound(command)
}

fn microphone() {
    var v = heard_volume(said_by('wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle; wpctl get-volume @DEFAULT_AUDIO_SOURCE@'))
    if !v[0] { not_done('No audio input device is available.') } else if v[2] { post(ACTED, 4, '1') } else { post(ACTED, 4, '0') }
}

// --- the look, Bluetooth ----------------------------------------------------------------------------------------------------

fn look_other() {
    var words = str.words('gsettings set org.gnome.desktop.interface color-scheme')
    var said = 'Dark Appearance'
    if system_dark != 1 { words.push('prefer-dark') } else {
        words.push('default')
        said = 'Light Appearance'
    }
    if !run(words, '', said, look_saved) { look_saved('', 127) }
    words.deinit()
}

fn look_saved(string said, int status) { if status == 0 { post(ACTED, 0, said) } else { not_done('macOS did not save the requested setting.') } }

const BLUETOOTH = '/org/bluez/hci0'
bool bluetooth_on = false

fn got_bluetooth(bool ok, ptr<core.dbus_message_t> m) {
    if !ok || unpacked(&m.body) != 'b' {
        not_done('No Bluetooth controller is available.')
        return
    }
    bluetooth_on = m.body.word() == 0
    var body = words_of('org.bluez.Adapter1', 'Powered')
    core.dbus_put_signature(&body, 'b')
    var to = 0
    if bluetooth_on { to = 1 }
    core.dbus_put_word(&body, to)
    ask(&system, 'org.bluez', BLUETOOTH, 'org.freedesktop.DBus.Properties', 'Set', 'ssv', body, set_bluetooth)
}

fn set_bluetooth(bool ok, ptr<core.dbus_message_t> m) { if !ok { answered(ok, m) } else if bluetooth_on { post(ACTED, 0, 'Bluetooth On') } else { post(ACTED, 0, 'Bluetooth Off') } }

// --- the trash, and showing files --------------------------------------------------------------------------------------------

pub fn trash_asks():bool { return true }

fn empty_trash() {
    var full = full_trashes()
    if full.len() == 0 { post(ACTED, 1, 'Trash Is Already Empty') } else { empty_trashes(full, emptied) }
    full.deinit()
}

fn emptied(string what, int status) { if status == 0 { post(ACTED, 0, 'Trash Emptied') } else { not_done('Some items could not be deleted.') } }

// What is opened when no file manager answers.
string instead = ''

fn file_manager(string member, string uri) {
    var body = nothing()
    var at = core.dbus_array_begin(&body, 4)
    core.dbus_put_text(&body, uri)
    core.dbus_array_end(&body, at, 4)
    // A token for the focus, which there is none of.
    core.dbus_put_text(&body, '')
    if !session.call('org.freedesktop.FileManager1', '/org/freedesktop/FileManager1', 'org.freedesktop.FileManager1', member, 'ass', body, shown) { open(instead) }
}

fn shown(bool ok, ptr<core.dbus_message_t> m) { if !ok { open(instead) } }

fn show_folder(string uri) {
    str.assign(&instead, uri)
    file_manager('ShowFolders', uri)
}

// The file in the window of its folder.
pub fn reveal(string path) {
    str.assign(&instead, folder_of(path))
    file_manager('ShowItems', uri_of(path))
}
