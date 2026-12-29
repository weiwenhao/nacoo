#!target linux
mod mac

// linux_actions.x: the system's actions: over D-Bus to logind, the players and BlueZ, and with the programs that set the sound and the look

// Those that have no way common to Linux's desktops are not there: the screen saver, the desktop, the notifications and the like.
pub fn can(string id):bool {
    if id == 'lock-screen' || id == 'sleep' || id == 'restart' || id == 'shut-down' || id == 'log-out' || id == 'open-trash' || id == 'empty-trash' || id == 'play-pause' || id == 'next-track' || id == 'previous-track' { return true }
    if id == 'toggle-mute' || id == 'toggle-microphone-mute' || id == 'volume-up' || id == 'volume-down' || id == 'set-volume' || id == 'volume-0' || id == 'volume-25' || id == 'volume-50' || id == 'volume-75' || id == 'volume-100' { return true }
    if id == 'toggle-system-appearance' { return env('XDG_CURRENT_DESKTOP') != 'KDE' && program('gsettings').len() > 0 }
    if id == 'toggle-bluetooth' { return exists('/sys/class/bluetooth/hci0') }
    return false
}
