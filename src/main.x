// main.x: nacoo, a launcher: the loop between the system's events and the palette
import allocator as ac
import cpui.src.core
import cpui.src.render
import libc
import nacoo.src.actions
import nacoo.src.card
import nacoo.src.clips
import nacoo.src.dialog
import nacoo.src.emoji
import nacoo.src.files
import nacoo.src.history
import nacoo.src.hud
import nacoo.src.ink
import nacoo.src.items
import nacoo.src.launcher
import nacoo.src.link
import nacoo.src.mac
import nacoo.src.menu
import nacoo.src.motion
import nacoo.src.pal
import nacoo.src.palette
import nacoo.src.panes
import nacoo.src.paths
import nacoo.src.rank
import nacoo.src.settings
import nacoo.src.store
import nacoo.src.str
import nacoo.src.welcome
import nacoo.src.words

pub type nacoo_t:core.app_t = struct {
    bool ready
}

pub fn nacoo_t.ui(*self, ptr<core.ui_core_t> ui) {
    str.next_frame()
    ink.next_frame()
    palette.ui(ui)
}

// --- the settings in force --------------------------------------------------------------------------------------------------

// The entry keys that have a shortcut: the shortcut `i + 1` is that of the i-th. 0 is the launcher's.
vec<string> bound = []
// What the list of items was made with.
string made = ''

fn hotkey(int id, string s, string key, string name) {
    var bar = str.find(s, '|', 0)
    if bar > 0 { mac.hotkey(id, str.number(s), str.number(str.sub(s, bar + 1, s.len())), key, name) } else { mac.hotkey(id, -1, 0, '', '') }
}

fn hotkeys() {
    // The names come with the apps.
    if mac.HOTKEY_NAMES && items.all.len() == 0 { return }
    var i = 0
    for i < bound.len() {
        mac.hotkey(i + 1, -1, 0, '', '')
        str.drop(&bound[i])
        i += 1
    }
    str.clear<string>(&bound)
    var keys = store.keys('hotkey.')
    var launcher_key = mac.USUAL
    i = 0
    for i < keys.len() {
        var s = store.get(keys[i])
        if keys[i] == 'hotkey.launcher' { launcher_key = s } else {
            var key = str.sub(keys[i], 7, keys[i].len())
            var at = items.by_key(key)
            bound.push(str.keep(key))
            if at >= 0 { hotkey(bound.len(), s, key, items.all[at].name) } else { hotkey(bound.len(), s, key, key) }
        }
        i += 1
    }
    keys.deinit()
    hotkey(0, launcher_key, 'launcher', words.t('Show Launcher'))
}

fn menu_bar() {
    if !store.on('menubar', true) {
        mac.no_menu_bar()
        return
    }
    var o = str.buf()
    o.add(words.tf('Open %@', 'Nacoo'))
    o.add('\t\tnacoo://command/launcher\n')
    if store.on('clipboard', true) {
        o.add(words.t('Clipboard History'))
        o.add('\t\tnacoo://command/clipboard-history\n')
    }
    o.add('-\n')
    o.add(words.t('Settings…'))
    o.add('\t,\tnacoo://command/settings\n-\n')
    o.add(words.tf('Quit %@', 'Nacoo'))
    o.add('\t\tnacoo://command/quit\n')
    mac.menu_bar(o.done())
}

// Where the user dragged the panel to, on each display: `x,y`, or `x,y,middle`.
fn places() {
    mac.panel_follow(store.on('cursor.screen', true))
    mac.panel_nowhere()
    var keys = store.keys('place.')
    var i = 0
    for i < keys.len() {
        var parts = str.split(store.get(keys[i]), 44)
        if parts.len() > 1 { mac.panel_at(str.sub(keys[i], 6, keys[i].len()), str.real(parts[0]), str.real(parts[1]), parts.len() > 2) }
        parts.deinit()
        i += 1
    }
    keys.deinit()
}

// `s`: the display and where on it; `how`: 0 there, 1 at its usual place, 2 in the middle.
fn moved(int how, string s) {
    var parts = str.split(s, 32)
    var at = str.cat3(parts[1], ',', parts[2])
    if how == 1 { at = '' } else if how == 2 { at = str.cat(at, ',middle') }
    store.put(str.cat('place.', parts[0]), at)
    parts.deinit()
}

fn look() {
    mac.look(store.num('look', 0) as i32)
    ink.look()
    pal.again = true
}

fn apply() {
    words.choose(store.get('language'))
    motion.on = store.on('motion', true)
    mac.motion(motion.on)
    look()
    hotkeys()
    menu_bar()
    places()
    clips.watch()
    files.apply()
    // At the start they are made when the apps are known.
    if items.all.len() > 0 && made_with() != made { list_items() }
}

fn made_with():string { return str.cat3(store.get('language'), str.cat3(store.get('clipboard'), '|', store.get('emoji')), str.cat('|', store.get('files'))) }

fn list_items() {
    str.assign(&made, made_with())
    items.build()
}

// --- what a shortcut, the menu bar or a link asks for -----------------------------------------------------------------------

fn command(string id, bool only_show) {
    var mode = -1
    if id == 'launcher' { mode = pal.LAUNCHER } else if id == 'clipboard-history' { mode = pal.CLIPS } else if id == 'search-emoji' { mode = pal.EMOJI } else if id == 'search-files' { mode = pal.FILES } else if id == 'calculator-history' { mode = pal.SUMS }
    if mode >= 0 {
        if only_show && palette.shown && pal.mode == mode { return }
        palette.toggle(mode)
    } else if id == 'paste-sequentially' { clips.paste_next() } else if id == 'settings' { open_settings('general') } else if id == 'about' { open_settings('about') } else if id == 'quit' { palette.quit = true }
}

fn run(string key) {
    var at = items.by_key(key)
    if at < 0 || !rank.allowed(&items.all[at]) { return }
    var e = &items.all[at]
    if e.kind == items.COMMAND { command(str.sub(e.id, 8, e.id.len()), false) } else if e.kind == items.ACTION {
        palette.hide(0)
        actions.run(str.sub(e.id, 14, e.id.len()))
    } else if e.kind == items.APP { mac.toggle(e.id) } else { mac.open(str.cat(mac.PANES, e.key)) }
}

// One that came before the apps were known.
string early_toggle = ''

// What the program was started once more to toggle: a command of ours, or anything the launcher has, by its key.
fn toggle(string id) {
    if id == 'launcher' {
        command(id, false)
        return
    }
    if items.all.len() == 0 {
        str.assign(&early_toggle, id)
        return
    }
    var key = id
    if items.by_key(key) < 0 { key = str.cat('command:', id) }
    var at = items.by_key(key)
    var name = items.command_name(key)
    if at >= 0 { name = items.all[at].name }
    if name.len() == 0 { hud.say(words.tf('Nacoo knows no “%@”', id), hud.BAD) } else if at < 0 || !rank.allowed(&items.all[at]) { hud.say(words.tf('“%@” is turned off', name), hud.BAD) } else { run(key) }
}

// The entry a link from outside names, until the user says yes.
string linked = ''

fn run_linked() { run(linked) }

// Opening a screen of ours harms nobody. What acts outside asks first: any web page can have such a link. False when there is no
// such entry.
fn from_outside(int kind, string key):bool {
    var at = items.by_key(key)
    if at >= 0 && items.all[at].kind != kind { return false }
    var name = items.command_name(key)
    if at >= 0 { name = items.all[at].name }
    if name.len() == 0 { return false }
    if at < 0 || !rank.allowed(&items.all[at]) {
        hud.say(words.tf('“%@” is turned off', name), hud.BAD)
        return true
    }
    if kind == items.PANE { run(key) } else if kind == items.COMMAND && key != 'command:quit' && key != 'command:paste-sequentially' {
        command(str.sub(key, 8, key.len()), true)
    } else if !dialog.open {
        str.assign(&linked, key)
        dialog.ask(dialog.NO_MORE, 'link', words.tf('Run “%@” from a link?', name), words.t('An app or web page asked Nacoo to run this. Allow only links you trust.'), words.t('Run Once'), words.t('Cancel'), dialog.WARY, run_linked)
    }
    return true
}

const SHOW = 'nacoo://command/launcher'
// A link that came before the apps were known.
string early = ''

fn open(string s, bool outside) {
    if items.all.len() == 0 {
        if s.len() == 0 { str.assign(&early, SHOW) } else { str.assign(&early, s) }
        return
    }
    if s.len() == 0 {
        if mac.is_there(mac.GUIDE) { open_guide() } else if !palette.shown { palette.show(pal.LAUNCHER) }
        return
    }
    var to = link.read(s)
    if to[0] == link.LAUNCHER || to[1] == 'command:launcher' { command('launcher', true) } else if to[0] == link.SETTINGS && panes.find(to[1]) >= 0 { open_settings(to[1]) } else if !outside {
        // From the menu in the menu bar, which has commands only.
        command(str.sub(to[1], 8, to[1].len()), true)
    } else if to[0] > items.COMMAND || to[0] < 0 || !from_outside(to[0], to[1]) { hud.say(words.t('Nacoo can’t open this link'), hud.BAD) }
}

// --- the windows that are other processes: the settings and the guide -------------------------------------------------------

fn open_settings(string page) {
    // It is there already: it turns to the page and comes to the front.
    if mac.is_there(mac.SETTINGS) { mac.tell(str.cat('page:', page)) } else { mac.again(mac.SETTINGS, '--settings', page) }
}

// The guide of the first launch. The launcher comes when it is gone.
fn open_guide() {
    if mac.is_there(mac.GUIDE) { mac.tell('guide') } else { mac.again(mac.GUIDE, '--welcome', '') }
}

// --- the loop ---------------------------------------------------------------------------------------------------------------

// What the system told since the last turn; false when it told nothing.
fn events():bool {
    var some = false
    for true {
        var e = mac.next()
        if e[0] == mac.NONE { return some }
        some = true
        pal.again = true
        if e[0] == mac.HOTKEY {
            if e[1] == 0 { palette.toggle(pal.LAUNCHER) } else if e[1] <= bound.len() { run(bound[e[1] - 1]) }
        } else if e[0] == mac.CLIP {
            clips.copied(e[2])
        } else if e[0] == mac.APPS {
            var first = items.all.len() == 0
            list_items()
            if first && mac.HOTKEY_NAMES { hotkeys() }
            if early.len() > 0 {
                // The guide of the first launch may be there.
                if early == SHOW { open('', true) } else { open(early, true) }
                str.assign(&early, '')
            }
            if early_toggle.len() > 0 {
                toggle(early_toggle)
                str.assign(&early_toggle, '')
            }
        } else if e[0] == mac.RUNNING {
            launcher.look_running()
        } else if e[0] == mac.RESIGN {
            // A dialog and the system's preview take the keyboard while they are open.
            if !mac.quick_looking() && !dialog.open { palette.hide(0) }
        } else if e[0] == mac.LOOK {
            look()
        } else if e[0] == mac.TOLD {
            if e[2] == 'settings' {
                store.read()
                apply()
            } else if e[2] == 'rebuild' { files.rebuild() } else if e[2] == 'count' { mac.index_count() } else if e[2] == 'allowed' { files.apply() } else if e[2] == 'clear' { clips.clear() } else if e[2] == 'forget' { rank.read() } else if e[2] == 'welcome' { open_guide() } else if e[2] == 'guided' {
                if !palette.shown { palette.show(pal.LAUNCHER) }
            } else if e[2] == 'end' { palette.quit = true }
        } else if e[0] == mac.TOGGLE {
            toggle(e[2])
        } else if e[0] == mac.UNBOUND {
            println('The shortcuts are not bound:', e[2])
            hud.say(words.t('The desktop did not bind the shortcuts'), hud.BAD)
        } else if e[0] == mac.OPEN {
            open(e[2], e[1] == 1)
        } else if e[0] == mac.ACTED {
            actions.ended(e[1], e[2])
        } else if e[0] == mac.INDEXED {
            files.indexed(e[1])
            if e[1] < 0 { mac.tell('unindexed') } else { mac.tell('indexed') }
        } else if e[0] == mac.CHANGED {
            files.changed()
        } else if e[0] == mac.COUNT {
            if e[1] < 0 {
                files.seen(-1 - e[1])
                mac.tell(str.cat('seen:', str.of(-1 - e[1])))
            } else { mac.tell(str.cat('items:', str.of(e[1]))) }
        } else if e[0] == mac.READY {
            ink.ready(e[2], e[1] != 0)
            // One that was asked for before the panel went.
            if !palette.shown { ink.drop_large() }
        } else if e[0] == mac.UNOPENED {
            files.unopened(e[2])
        } else if e[0] == mac.MOVED {
            moved(e[1], e[2])
        } else if e[0] == mac.PRESS {
            dialog.press(e[1])
        } else if e[0] == mac.POINT {
            var gap = str.find(e[2], ' ', 0)
            dialog.point(e[1], str.number(e[2]) as f32, str.number(str.sub(e[2], gap + 1, e[2].len())) as f32)
        }
    }
    return some
}

fn main() {
    str.start()
    if mac.helper() { return }
    mac.warm()
    ink.start()
    store.start()
    words.start()
    items.start()
    rank.start()
    pal.start()
    dialog.start()
    panes.start()
    if mac.argument(1) == '--settings' {
        settings.run(mac.argument(2))
        return
    }
    if mac.argument(1) == '--welcome' {
        welcome.run()
        return
    }
    menu.start()
    launcher.start()
    card.start()
    history.start()
    clips.start()
    emoji.start()
    files.start()
    hud.start()
    palette.start()
    bound = vec<string>.alloc(&ac.heap, '', 0)
    words.choose(store.get('language'))
    var early_fonts = mac.fonts_early(store.path('early'))
    // It looks for the apps by itself while the window is made, unless they are as they were. Then they are listed now: AppKit would wait for
    // the window server.
    if mac.scan(store.lines(store.list('scopes', mac.SCOPES))) {
        // What that takes for a moment is not kept with what the start has made so far.
        str.next_frame()
        var p = mac.pool()
        list_items()
        mac.drain(p)
        str.next_frame()
    }
    mac.app(0)
    // The end of the launch is told before there is a window: AppKit would ask the window server for all of them.
    core.platform_native_pump()
    var s = nacoo_t{}
    var nat = pal.window(core.app_runner_app_for(&s), pal.W, pal.H, false, early_fonts)
    if !nat.has_window || !mac.panel(nat.handle, 'Nacoo', pal.W, pal.H, 26.0) {
        println(mac.NO_WINDOWS)
        return
    }
    apply()
    nat.runner.start()
    if mac.can('guide') && !paths.there(store.path(welcome.SEEN)) { open_guide() } else if mac.argument(1) == '--show' { open(SHOW, true) }
    f64 wake = 0.0
    for true {
        var p = mac.pool()
        pal.now = pal.seconds()
        var due = pal.again || (wake > 0.0 && pal.now >= wake)
        if mac.pump(nat) > 0 { due = true }
        // Keys on their way when the panel went are not for the next time it shows.
        if !palette.shown { nat.runner.ui.ctx.input.end_frame() }
        var told = events()
        due = due || pal.again
        if palette.shown && !mac.panel_visible() {
            // An app that came or went since the last time shows up in a moment.
            mac.scan(store.lines(store.list('scopes', mac.SCOPES)))
            nat.view_unhide()
            nat.window_visible = true
            if mac.panel_open(nat) { look() }
        }
        if palette.shown && due {
            mac.together(0)
            nat.runner.ui.ctx.repaint = true
            var out = nat.frame_step(pal.now)
            nat.apply_frame_output(&out)
            mac.flush()
            wake = pal.next_due
            if wake == 0.0 || (out.has_wake && out.wake < wake) { wake = out.wake }
            if out.repaint { pal.again = true }
            if pal.moving { if mac.PACED { pal.again = true } else { mac.next_picture() } }
            if palette.settings.len() > 0 {
                open_settings(palette.settings)
                str.assign(&palette.settings, '')
            }
            if palette.shown && !mac.panel_visible() {
                mac.fonts_early_end()
                mac.panel_show()
                mac.flush()
            }
        } else if told { str.next_frame() }
        if !palette.shown && nat.window_visible {
            nat.view_hide()
            nat.window_visible = false
            ink.drop_large()
            // Lines are shaped again when they are drawn again.
            if mac.OWN { render.text_layout_cache_clear() }
            wake = 0.0
            pal.again = false
        }
        if palette.quit { break }
        // How long nothing is due.
        var until = pal.now + 3600.0
        if palette.shown {
            if pal.again { until = pal.now } else if wake > 0.0 { until = wake }
        }
        [f64; 2] ticks = [hud.tick(), dialog.tick()]
        var i = 0
        for i < 2 {
            if ticks[i] > 0.0 && ticks[i] < until { until = ticks[i] }
            i += 1
        }
        var at = nat.poll(pal.now)
        if at[0] && at[1] < until { until = at[1] }
        var ms = (until - pal.seconds()) * 1000.0 + 1.0
        if ms < 0.0 || until <= pal.now { ms = 0.0 }
        nat.wait_native_events(ms as i32)
        mac.drain(p)
    }
    mac.tell('quit')
}
