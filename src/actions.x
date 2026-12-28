// actions.x: running a system action: what is asked before, and what is told after
import nacoo.src.dialog
import nacoo.src.hud
import nacoo.src.items
import nacoo.src.mac
import nacoo.src.pal
import nacoo.src.str
import nacoo.src.words

// The action a dialog asks about, as a place among items.actions.
int asked = 0

fn find(string id):int {
    var i = 0
    for i < items.actions.len() && items.actions[i].id != id {
        i += 1
    }
    return i
}

fn run_it() { mac.action(items.actions[asked].id, 0.0) }
fn run_volume() { mac.action('set-volume', dialog.level) }

fn confirm(string title, string message, string yes) {
    dialog.ask(dialog.NO_MORE, items.actions[asked].symbol, words.t(title), words.t(message), yes, words.t('Cancel'), dialog.GRAVE, run_it)
}

pub fn run(string id) {
    asked = find(id)
    if asked == items.actions.len() { return }
    var name = words.t(items.actions[asked].name)
    var saves = 'Applications with unsaved changes may ask you to save.'
    if id == 'restart' { confirm('Restart your Mac?', saves, name) } else if id == 'shut-down' { confirm('Shut down your Mac?', saves, name) } else if id == 'log-out' { confirm('Log out now?', saves, name) } else if id == 'empty-trash' && mac.trash_asks() {
        confirm('Empty Trash?', 'The items in the Trash will be permanently deleted.', name)
    } else if id == 'quit-all-apps' {
        var n = mac.quits()
        if n == 0 { return }
        var title = words.tf('Quit %lld applications?', str.of(n))
        dialog.ask(dialog.NO_MORE, items.actions[asked].symbol, title, words.t('Applications with unsaved changes will ask you to save.'), words.t('Quit All'), words.t('Cancel'), dialog.GRAVE, run_it)
    } else if id == 'set-volume' {
        // From where it is, so that opening it by mistake changes nothing.
        dialog.level = mac.volume()[0]
        dialog.ask(dialog.VOLUME, 'speaker.wave.2', words.t('Set Volume'), words.t('Choose the output volume.'), words.t('Set Volume'), words.t('Cancel'), dialog.PLAIN, run_volume)
    } else { run_it() }
}

string settings = ''

fn open_settings() { mac.open(settings) }

// How an action ended, as MAC_ACTED tells it.
pub fn ended(int how, string text) {
    var p = str.split(text, 9)
    if how == 3 { hud.volume(str.number(p[0]) as f32 / 100.0, p[1] == '1') } else if how == 4 { hud.heard(p[0] == '1') } else {
        var at = 0
        if how == 2 { at = 1 }
        var what = ''
        if p.len() > at + 1 { what = p[at + 1] }
        var said = words.tf(p[at], what)
        if how == 0 { hud.say(said, hud.GOOD) } else if how == 1 { hud.say(said, hud.PLAIN) } else { failed(p[0], p[1], said) }
    }
    p.deinit()
}

fn failed(string id, string why, string said) {
    asked = find(id)
    if asked == items.actions.len() { return }
    // The switch in System Settings that would let it work.
    var pane = ''
    if str.has(why, 'Accessibility settings') { pane = 'Privacy_Accessibility' } else if str.has(why, 'Automation settings') { pane = 'Privacy_Automation' } else if str.has(why, 'Bluetooth permission') { pane = 'Privacy_Bluetooth' }
    var a = &items.actions[asked]
    var title = words.tf('“%@” Failed', words.t(a.name))
    if pane.len() == 0 {
        dialog.ask(dialog.NO_MORE, a.symbol, title, said, words.t('OK'), '', dialog.FAILED, dialog.nothing)
        return
    }
    str.assign(&settings, str.cat('x-apple.systempreferences:com.apple.preference.security?', pane))
    dialog.ask(dialog.NO_MORE, a.symbol, title, said, words.t('Open System Settings…'), words.t('OK'), dialog.FAILED, open_settings)
}
