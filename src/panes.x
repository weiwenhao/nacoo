// panes.x: the pages of the settings and what stands on them
import allocator as ac
import cpui.src.core
import cpui.src.render
import libc
import nacoo.src.calc
import nacoo.src.card
import nacoo.src.dialog
import nacoo.src.drop
import nacoo.src.entries
import nacoo.src.form
import nacoo.src.ink
import nacoo.src.items
import nacoo.src.mac
import nacoo.src.pal
import nacoo.src.paths
import nacoo.src.rank
import nacoo.src.store
import nacoo.src.str
import nacoo.src.words

pub type page_t = struct {
    string id
    string title
    string symbol
    int tint
    // The part of the sidebar it is in.
    string group
}

pub vec<page_t> pages = []

fn page(string id, string title, string symbol, int tint, string group) { pages.push(page_t{id: id, title: title, symbol: symbol, tint: tint, group: group}) }

pub fn start() {
    pages = vec<page_t>.alloc(&ac.heap, page_t{}, 0)
    page('general', 'General', 'switch.2', ink.GRAY, 'General')
    if mac.can('permissions') { page('permissions', 'Permissions', 'lock.shield.fill', ink.BLUE, 'General') }
    page('applications', 'Applications', 'square.grid.2x2.fill', ink.CYAN, 'Launcher')
    if mac.can('panes') { page('system-settings', 'System Settings', 'gearshape.fill', ink.GRAY, 'Launcher') }
    page('system-actions', 'System Actions', 'bolt.fill', ink.ORANGE, 'Launcher')
    page('commands', 'Commands', 'terminal.fill', ink.GRAPHITE, 'Launcher')
    page('fallbacks', 'Fallbacks', 'arrow.turn.down.right', ink.GRAY, 'Launcher')
    page('clipboard', 'Clipboard', 'list.clipboard.fill', ink.INDIGO, 'Features')
    page('file-search', 'File Search', 'doc.text.magnifyingglass', ink.BLUE, 'Features')
    page('emoji', 'Emoji & Symbols', 'face.smiling.inverse', ink.ORANGE, 'Features')
    page('about', 'About', 'info.circle.fill', ink.GRAY, 'Advanced')
    pattern = pal.field(pal.IN_FORM)
}

pub fn find(string id):int {
    var i = 0
    for i < pages.len() {
        if pages[i].id == id { return i }
        i += 1
    }
    return -1
}

pub fn draw(ptr<core.ui_core_t> ui, string id) {
    if id == 'general' { general(ui) } else if id == 'permissions' { permissions(ui) } else if id == 'applications' { applications(ui) } else if id == 'system-settings' {
        kind(ui, items.PANE, 'show.panes', 'gearshape.fill', ink.GRAY, 'Enable System Settings', 'System Settings', 'Search System Settings…')
    } else if id == 'system-actions' {
        kind(ui, items.ACTION, 'show.actions', 'bolt.fill', ink.ORANGE, 'Enable System Actions', 'System Actions', 'Search system actions…')
    } else if id == 'commands' {
        kind(ui, items.COMMAND, 'show.commands', 'terminal.fill', ink.GRAPHITE, 'Enable Commands', 'Commands', 'Search commands…')
    } else if id == 'fallbacks' { fallbacks(ui) } else if id == 'clipboard' { clipboard(ui) } else if id == 'file-search' { file_search(ui) } else if id == 'emoji' { emoji(ui) } else { about(ui) }
}

// --- what the system says, asked when a page comes and, for the permissions, each second it is there -------------------------

bool login = false
// A number as the user's region writes it.
const SAMPLE = '1,234,567.89'
string sample = ''
[bool; 2] allowed = [false, false]

pub fn look(string id) {
    if id == 'general' {
        login = mac.login_item(-1)
        var r = str.split(mac.region(), 9)
        var f = card.region_format(r)
        str.assign(&sample, calc.localized(SAMPLE, &f))
        r.deinit()
        rank.read()
    }
    if id == 'file-search' { read_index() }
    if watches(id) { ask() }
}

pub fn watches(string id):bool { return id == 'permissions' || id == 'file-search' }

// Whether something may be done now that could not be before, or the other way round.
pub fn ask():bool {
    var changed = false
    var i = 0
    for i < 2 {
        var now = mac.allowed(i, false)
        if now != allowed[i] { changed = true }
        allowed[i] = now
        i += 1
    }
    return changed
}

// What a menu offers, one on a line.
fn also(string a, string b):string { return str.cat3(a, '\n', b) }

// --- general ----------------------------------------------------------------------------------------------------------------

fn general(ptr<core.ui_core_t> ui) {
    form.section(ui, 'Global Shortcuts')
    form.known('Show Launcher', 44.0)
    if form.row(44.0) {
        form.name(ui, form.IN, 'Show Launcher', '')
        entries.recorder(ui, 1, 'hotkey.launcher', form.end - mac.FIELD, form.y + 10.0)
    }
    if !mac.can('hotkeys') { form.footer(ui, words.t('Bind a key to this command in the settings of your desktop.')) }

    form.section(ui, 'General')
    form.pick(ui, 'language', 'system', 'system\nen\nzh-Hans', also(words.t('System'), 'English\n简体中文'), 'Language', '')
    form.known('Launch at login', 36.5)
    if form.row(36.5) {
        form.name(ui, form.IN, 'Launch at login', '')
        if form.toggle(ui, login, form.y + 10.5) {
            if login { login = mac.login_item(0) } else { login = mac.login_item(1) }
        }
    }
    if mac.can('menu-bar') { form.turn(ui, 'menubar', true, 'Show in menu bar', 'Shortcuts still work when the menu bar icon is hidden.') }
    form.pick(ui, 'pop', '0', '0\n5\n15\n30\n60\n90', delays(), 'Pop to Root Search', 'After the launcher closes.')
    form.pick(ui, 'escape', 'back', 'back\nclose', also(words.t('Navigate back or close window'), words.t('Close window and pop to root')), 'Escape Key Behavior', 'When the search field is empty.')
    if mac.can('guide') {
        form.known('Welcome guide', 52.0)
        if form.row(52.0) {
            form.name(ui, form.IN, 'Welcome guide', words.t('The steps Nacoo showed on first launch.'))
            if last_button(ui, words.t('Show Again'), 6.0, true) { mac.tell('welcome') }
        }
    }

    form.section(ui, 'Appearance')
    form.pick(ui, 'look', '0', '0\n1\n2', also(also(words.t('System'), words.t('Light')), words.t('Dark')), 'Appearance', '')
    form.turn(ui, 'motion', true, 'Show animations', '')
    window_mode(ui)
    if mac.can('displays') { form.turn(ui, 'cursor.screen', true, 'Follow the cursor across displays', '') }
    if mac.can('drag') { form.turn(ui, 'draggable', false, 'Drag to move the launcher', 'Move the launcher by dragging the search bar.') }

    if store.on('compact', true) { compact(ui) }

    form.section(ui, 'Calculator')
    form.pick(ui, 'calculator.format', 'system', 'system\nenglish', also(format_name('System', sample), format_name('English', SAMPLE)), 'Number format', 'With a decimal comma, use ; to separate arguments.')

    form.section(ui, 'Search')
    form.turn(ui, 'suggestions', true, 'Show suggestions', 'Shows your most-used items when the search field is empty.')
    form.pick(ui, 'sensitivity', '1', '0\n1\n2', also(also(words.t('Low'), words.t('Medium')), words.t('High')), 'Search sensitivity', 'A lower value allows less exact matches.')
    form.known('Learned ranking', 52.0)
    if form.row(52.0) {
        form.name(ui, form.IN, 'Learned ranking', words.t('Learned privately from the results you pick.'))
        if last_button(ui, words.t('Reset…'), 6.0, rank.used()) {
            dialog.ask(dialog.NO_MORE, 'arrow.counterclockwise', words.t('Reset learned launcher ranking?'), words.t('Nacoo will relearn your preferred results as you use the launcher.'), words.t('Reset Ranking'), words.t('Cancel'), dialog.GRAVE, forget)
        }
    }
}

fn forget() {
    rank.forget_all()
    mac.tell('forget')
}

fn delays():string {
    var s = words.t('Immediately')
    [string; 5] n = ['5', '15', '30', '60', '90']
    var i = 0
    for i < 5 {
        s = also(s, words.tf('After %lld seconds', n[i]))
        i += 1
    }
    return s
}

fn format_name(string key, string number):string { return str.cat(words.t(key), str.cat3(' (', number, ')')) }

// The button at the end of a row with two lines.
fn last_button(ptr<core.ui_core_t> ui, string s, f32 top, bool live):bool {
    return form.button(ui, 2, form.end - form.button_width(s), form.y + top, s, live)
}

fn window_mode(ptr<core.ui_core_t> ui) {
    form.known('Window mode', 117.0)
    if !form.row(117.0) { return }
    form.named(ui, form.IN, 'Window mode', 400, words.t('Choose how the launcher opens.'), 10.0)
    var compact = store.on('compact', true)
    mode(ui, 1, form.end - 278.0, ':compact', 'Compact', compact)
    mode(ui, 2, form.end - 135.0, ':expanded', 'Expanded', !compact)
}

fn mode(ptr<core.ui_core_t> ui, int part, f32 x, string picture, string label, bool chosen) {
    var p = ink.file_pic(picture, 135.0, 80.0)
    if !chosen { p = ink.gray_pic(picture, 135.0, 80.0) }
    f32 much = 1.0
    if form.over(x, form.y + 10.0, 135.0, 97.0) && form.holds(part) { much = 0.7 }
    ink.fill_faint(ui, p, x + (135.0 - p.w) / 2.0, form.y + 10.0, p.w, p.h, 8.0, much)
    if chosen { ink.center(ui, x + 67.5, form.y + 94.0, words.t(label), 10.0, 600, ink.label()) } else { ink.center(ui, x + 67.5, form.y + 94.0, words.t(label), 10.0, 400, ink.label2()) }
    if form.tapped(part, x, form.y + 10.0, 135.0, 97.0) { store.turn('compact', part == 1) }
}

// --- the compact bar's buttons ----------------------------------------------------------------------------------------------

const MOST = 4
// The button whose command is to be chosen; past the last for a new one.
int slot = 0
f32 slot_x = 0.0
f32 slot_y = 0.0

fn buttons():vec<string> { return str.split(store.list('compact.keys', store.COMPACT), 31) }

fn put_buttons(vec<string> keys) { store.put_list('compact.keys', store.joined(keys)) }

// Those that can be: the button's own and those on no other. What is switched off comes last.
fn choices(vec<string> keys, int own):vec<string> {
    var out = vec<string>.alloc(&ac.heap, '', 0)
    var all = str.split(store.COMPACT, 31)
    var pass = 0
    for pass < 2 {
        var i = 0
        for i < all.len() {
            var at = store.list_at(store.joined(keys), all[i])
            if (at < 0 || at == own) && works(all[i]) == (pass == 0) { out.push(all[i]) }
            i += 1
        }
        pass += 1
    }
    all.deinit()
    return out
}

fn works(string key):bool {
    var of = items.owner(key)
    return store.on(of, of != 'files')
}

fn name_of(string key):string {
    var i = items.find(key)
    if i < 0 { return '' }
    return items.all[i].name
}

fn choose_button() {
    var keys = buttons()
    var all = choices(keys, slot)
    var o = str.buf()
    var own = -1
    var i = 0
    for i < all.len() {
        // A rule parts what is switched off.
        if i > 0 && works(all[i - 1]) && !works(all[i]) { o.add('-\n') }
        if slot < keys.len() && all[i] == keys[slot] { own = i }
        o.add(name_of(all[i]))
        o.byte(10)
        i += 1
    }
    keys.deinit()
    all.deinit()
    drop.ask(o.done(), own, slot_x, slot_y, form.wide, form.high, chose_button)
}

fn chose_button(int line) {
    var keys = buttons()
    var all = choices(keys, slot)
    var to = line
    var i = 0
    for i < all.len() && to > i {
        if works(all[i]) && i + 1 < all.len() && !works(all[i + 1]) { to -= 1 }
        i += 1
    }
    if to < all.len() {
        if slot < keys.len() { keys[slot] = all[to] } else { keys.push(all[to]) }
        put_buttons(keys)
    }
    keys.deinit()
    all.deinit()
}

fn compact(ptr<core.ui_core_t> ui) {
    form.section(ui, 'Compact Shortcuts')
    var keys = buttons()
    var i = 0
    for i < keys.len() {
        if form.row(44.0) { compact_row(ui, keys, i) }
        i += 1
    }
    if form.row(44.0) {
        var live = keys.len() < MOST && keys.len() < 3
        var c = ink.label()
        if !live { c = ink.label3() }
        ink.symbol(ui, form.IN + 2.0, form.y + 14.0, 16.0, 16.0, 'plus', 13.0, 500, c)
        var w = ink.text(ui, form.IN + 22.0, form.y + 13.75, words.t('Add Shortcut'), 13.0, 400, c)
        if live { opens(keys.len(), w + 22.0) }
    }
    keys.deinit()
}

// A press on the row's name opens the menu for the button `i`.
fn opens(int i, f32 w) {
    if !pal.pressed || !form.over(form.IN, form.y + 10.0, w, 24.0) { return }
    slot = i
    slot_x = form.IN
    slot_y = form.y + 34.0
    form.after(choose_button)
}

fn compact_row(ptr<core.ui_core_t> ui, vec<string> keys, int i) {
    var at = items.find(keys[i])
    if at < 0 { return }
    var p = ink.symbol_pic(items.all[at].icon, 13.0, 400, 0, 0.0, ink.label())
    ink.put(ui, p, form.IN + 2.0, ink.half(form.y + 22.0 - p.height / 2.0))
    var x = form.IN + 7.0 + p.width
    x += ink.text(ui, x, form.y + 13.75, items.all[at].name, 13.0, 400, ink.label())
    ink.symbol(ui, x + 1.0, form.y + 14.0, 16.0, 16.0, 'chevron.down', 9.0, 700, ink.label())
    if !works(keys[i]) { ink.text(ui, x + 24.0, form.y + 13.75, words.t('Off'), 13.0, 400, ink.label2()) }
    opens(i, x + 14.0 - form.IN)
    var up = ink.label2()
    if i == 0 { up = ink.label3() }
    if form.mini(ui, 1, form.end - 92.0, form.y + 10.0, 'chevron.up', 13.0, 400, up) && i > 0 { swap(keys, i, i - 1) }
    var last = i == keys.len() - 1
    var down = ink.label2()
    if last { down = ink.label3() }
    if form.mini(ui, 2, form.end - 58.0, form.y + 10.0, 'chevron.down', 13.0, 400, down) && !last { swap(keys, i, i + 1) }
    if form.mini(ui, 3, form.end - 24.0, form.y + 10.0, 'minus.circle.fill', 13.0, 400, ink.danger()) { store.put_list('compact.keys', without(store.list('compact.keys', store.COMPACT), i)) }
}

fn swap(vec<string> keys, int a, int b) {
    var was = keys[a]
    keys[a] = keys[b]
    keys[b] = was
    put_buttons(keys)
}

// A list without its item `i`.
fn without(string all, int i):string {
    var list = str.split(all, 31)
    str.remove<string>(&list, i)
    var s = store.joined(list)
    list.deinit()
    return s
}

// --- permissions ------------------------------------------------------------------------------------------------------------

fn permissions(ptr<core.ui_core_t> ui) {
    form.section(ui, 'Accessibility')
    access(ui, 0, 'accessibility.fill', ink.BLUE, 'Accessibility', 'Allows pasting and window management.', 'Not granted', 'Grant Access…')
    form.section(ui, 'Full Disk Access')
    access(ui, 1, 'internaldrive.fill', ink.GRAY, 'Full Disk Access', 'Allows File Search and finding protected app leftovers.', 'Not granted', 'Open Privacy Settings…')
}

// Whether the system lets us do `what`, and the way to where it is asked.
fn access(ptr<core.ui_core_t> ui, int what, string symbol, int tint, string key, string more, string missing, string way) {
    form.known(key, 54.0)
    if !form.row(54.0) { return }
    f32 x = form.IN
    if symbol.len() > 0 {
        ink.put(ui, ink.tile_pic(symbol, tint, 30.0, 1.0), x, form.y + 12.0)
        x += 40.0
    }
    form.named(ui, x, key, 400, words.t(more), 13.0)
    var c = ink.green()
    var sign = 'checkmark.circle.fill'
    var s = words.t('Granted')
    var button = words.t('Open…')
    if !allowed[what] {
        c = ink.orange()
        sign = 'exclamationmark.triangle.fill'
        s = words.t(missing)
        button = words.t(way)
    }
    var left = ink.right(ui, form.end - form.button_width(button) - 10.0, form.y + 10.5, s, 13.0, 400, c)
    var p = ink.symbol_pic(sign, 13.0, 400, 0, 0.0, c)
    ink.put(ui, p, left - 4.0 - p.width, ink.half(form.y + 18.5 - p.height / 2.0))
    if last_button(ui, button, 6.5, true) {
        if what == 0 { mac.open('x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility') } else { mac.open('x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles') }
    }
}

// --- the kinds of things the launcher finds ---------------------------------------------------------------------------------

fn kind(ptr<core.ui_core_t> ui, int of, string key, string symbol, int tint, string label, string title, string prompt) {
    form.card()
    form.feature(ui, key, true, symbol, tint, label, 'Disables the feature and its associated shortcuts.')
    if of == items.APP { scopes(ui) }
    form.section(ui, title)
    form.sieve(ui, prompt)
    entries.of_kind(ui, of, 'Nothing here yet.')
}

fn applications(ptr<core.ui_core_t> ui) { kind(ui, items.APP, 'show.apps', 'square.grid.2x2.fill', ink.CYAN, 'Enable Applications', 'Applications', 'Search applications…') }

fn scopes(ptr<core.ui_core_t> ui) {
    form.section(ui, 'Search Scopes')
    folders(ui, 'scopes', mac.SCOPES)
}

// The list of folders `key`, and the buttons below it.
fn folders(ptr<core.ui_core_t> ui, string key, string usual) {
    var all = store.list(key, usual)
    var list = str.split(all, 31)
    var i = 0
    for i < list.len() && all.len() > 0 {
        if form.row(45.0) { folder(ui, key, all, list[i], i) }
        i += 1
    }
    list.deinit()
    if !form.row(44.0) { return }
    var add = words.t('Add…')
    if form.button(ui, 1, form.IN, form.y + 10.0, add, !form.off) {
        str.assign(&adding, key)
        str.assign(&adding_to, all)
        form.after(add_folders)
    }
    if all != usual && form.button(ui, 2, form.IN + form.button_width(add) + 10.0, form.y + 10.0, words.t('Restore Defaults'), !form.off) { store.put(key, '') }
}

fn folder(ptr<core.ui_core_t> ui, string key, string all, string path, int i) {
    var real = paths.real(path)
    // The model squeezes a folder to what an app's icon paints.
    var p = ink.icon_pic(real, 25.0)
    if str.ends(real, '.app') { ink.put(ui, p, form.IN, form.y + 10.0) } else if p.ok { ui.image(p.bitmap).size(core.sizing_fixed(22.0), core.sizing_fixed(24.0)).absolute().left(form.IN + 1.5).top(form.y + 10.5).show() }
    var there = paths.there(real)
    var name = path
    if path == '/' { name = mac.ROOT }
    var c = ink.label()
    if !there { c = ink.label3() }
    f32 x = form.IN + 33.0
    ink.cut(ui, x, form.y + 14.5, form.end - x - 60.0, name, 13.0, 400, c)
    if !there { ink.symbol(ui, form.end - 41.5, form.y + 10.5, 24.0, 24.0, 'exclamationmark.triangle.fill', 13.0, 400, ink.orange()) }
    if form.cross(ui, 1) { store.put_list(key, without(all, i)) }
}

// The list that gets what is chosen next, and what is in it.
string adding = ''
string adding_to = ''

fn add_folders() { if mac.POPUP { add_all(mac.choose(1)) } else { folder_asked = true } }

bool folder_asked = false

// Where the system's window to choose files answers later: asks for it, and takes what was chosen.
pub fn dialogs(ptr<core.ui_core_t> ui) {
    if folder_asked {
        folder_asked = false
        ui.show_file_dialog('folder', core.file_dialog_open_folder().with_title(words.t('Add Folder…')))
    }
    var got = ui.file_dialog_result('folder')
    if got[0] && got[1].len() > 0 { add_all(got[1][0]) }
}

// `chosen`: paths, one on a line.
fn add_all(string chosen) {
    var list = str.split(chosen, 10)
    var all = adding_to
    var i = 0
    for i < list.len() {
        var path = paths.home(list[i])
        i += 1
        if path.len() == 0 || store.list_at(all, path) >= 0 { continue }
        if all.len() > 0 { all = str.cat3(all, '\x1f', path) } else { all = path }
    }
    list.deinit()
    if all != adding_to { store.put_list(adding, all) }
}

// --- fallbacks --------------------------------------------------------------------------------------------------------------

fn fallbacks(ptr<core.ui_core_t> ui) {
    form.section(ui, 'Fallbacks')
    if !store.on('files', false) { form.note(ui, words.t('Nothing to offer — their features are off.')) } else if form.row(51.0) {
        var e = &items.all[items.find('command:search-files')]
        ink.put(ui, items.icon(e, 25.0), form.IN, form.y + 13.0)
        ink.text(ui, form.IN + 35.0, form.y + 10.0, e.name, 13.0, 400, ink.label())
        ink.text(ui, form.IN + 35.0, form.y + 28.0, items.label(e.kind), 10.0, 400, ink.label2())
        // It is the only one: there is nothing to move it past.
        arrow(ui, form.end - 113.0, 'chevron.up')
        arrow(ui, form.end - 64.5, 'chevron.down')
        var on = store.on('fallback.files', true)
        if form.check(ui, 1, form.end - 16.0, on) { store.turn('fallback.files', !on) }
    }
    form.footer(ui, words.t('Shown below every search as “Use … with”. Includes quicklinks with an {argument}.'))
}

fn arrow(ptr<core.ui_core_t> ui, f32 x, string symbol) {
    form.plate(ui, 2, x, form.y + 17.5, 38.5, 16.5, false)
    ink.symbol(ui, x, form.y + 17.5, 38.5, 16.5, symbol, 11.0, 500, ink.fade(ink.label(), 0.3))
}

// --- the clipboard ----------------------------------------------------------------------------------------------------------

fn clipboard(ptr<core.ui_core_t> ui) {
    form.card()
    form.feature(ui, 'clipboard', true, 'list.clipboard.fill', ink.INDIGO, 'Enable Clipboard History', 'Keep copied items ready to reuse.')
    form.when(ui, store.on('clipboard', true), clipboard_rows)
    form.card()
    form.known('Clear history', 52.0)
    if form.row(52.0) {
        form.name(ui, form.IN, 'Clear history', words.t('Removes every entry except pinned ones.'))
        if last_button(ui, words.t('Clear…'), 6.0, true) {
            dialog.ask(dialog.NO_MORE, 'doc.on.doc', words.t('Clear clipboard history?'), words.t('This can\'t be undone.'), words.t('Clear History'), words.t('Cancel'), dialog.GRAVE, clear)
        }
    }
}

fn clear() { mac.tell('clear') }

fn clipboard_rows(ptr<core.ui_core_t> ui) {
    entries.of_feature(ui, 'clipboard')
    form.section(ui, 'History')
    form.pick(ui, 'clipboard.days', '90', '1\n7\n30\n90\n180\n365\n-1', times(), 'Keep history for', '')
    if mac.can('paste') { form.pick(ui, 'clipboard.action', 'paste', 'paste\ncopy\nplain', also(also(words.t('Paste'), words.t('Copy to Clipboard')), words.t('Paste as Plain Text')), 'Default action', '↵ does this, and Paste takes its shortcut.') }
    form.section(ui, 'Excluded Applications')
    var all = store.list('clipboard.except', mac.EXCEPT)
    var list = str.split(all, 31)
    var i = 0
    for i < list.len() && all.len() > 0 {
        // The usual ones are of many desktops: here only those that are installed show.
        if (mac.POPUP || items.by_key(list[i]) >= 0) && form.row(45.0) { excluded(ui, all, list[i], i) }
        i += 1
    }
    list.deinit()
    if form.row(44.0) && form.button(ui, 1, form.IN, form.y + 10.0, words.t('Add Application…'), !form.off) {
        str.assign(&adding_to, all)
        app_y = form.y + 38.0
        form.after(add_app)
    }
    form.footer(ui, words.t('Copies from these apps aren\'t recorded.'))
}

fn times():string {
    var s = also(also(words.t('1 Day'), words.t('1 Week')), also(words.t('1 Month'), words.t('3 Months')))
    return also(also(s, words.t('6 Months')), also(words.t('1 Year'), words.t('Forever')))
}

fn excluded(ptr<core.ui_core_t> ui, string all, string bundle, int i) {
    var name = bundle
    var icon = ':com.apple.application-bundle'
    var app = items.by_key(bundle)
    if app >= 0 {
        name = items.all[app].name
        icon = items.all[app].icon
    } else {
        // One outside the folders that are searched has the name of its file.
        var there = mac.app_named(bundle)
        var tab = str.find(there, '\t', 0)
        if tab > 0 {
            name = str.sub(there, 0, tab)
            icon = str.sub(there, tab + 1, there.len())
        }
    }
    ink.put(ui, ink.icon_pic(icon, 25.0), form.IN, form.y + 10.0)
    form.title(ui, form.IN + 35.0, name, form.end - form.IN - 80.0)
    if form.cross(ui, 1) { store.put_list('clipboard.except', without(all, i)) }
}

fn add_app() {
    if mac.POPUP {
        except(str.trim(mac.choose(0)))
        return
    }
    var o = str.buf()
    var i = 0
    for i < items.all.len() {
        if items.all[i].kind == items.APP {
            o.add(items.all[i].name)
            o.byte(9)
            o.add(items.all[i].icon)
            o.byte(10)
        }
        i += 1
    }
    drop.ask(o.done(), -1, form.IN, app_y, form.wide, form.high, chose_app)
}

f32 app_y = 0.0

fn chose_app(int line) {
    var i = 0
    var k = line
    for items.all[i].kind != items.APP || k > 0 {
        if items.all[i].kind == items.APP { k -= 1 }
        i += 1
    }
    except(items.all[i].id)
}

fn except(string path) {
    if path.len() == 0 { return }
    var i = 0
    for i < items.all.len() {
        if items.all[i].id == path {
            var key = items.all[i].key
            if store.list_at(adding_to, key) >= 0 { return }
            if adding_to.len() > 0 { key = str.cat3(adding_to, '\x1f', key) }
            store.put_list('clipboard.except', key)
            return
        }
        i += 1
    }
}

// --- file search ------------------------------------------------------------------------------------------------------------

// How many files and folders the index has, -1 while there is none, and when it was made.
int indexed = -1
f64 indexed_at = 0.0
// The launcher makes it anew and has seen so many, or it could not.
bool walking = false
int walked_by = 0
bool failed = false
f64 counted_at = 0.0

// What the file says of itself; the launcher knows what came and went since.
fn read_index() {
    var m = mac.mapped(store.path('index'))
    indexed = -1
    if m[0] == null { return }
    var at = m[0] as int
    if m[1] >= 32 {
        var names = *((at + 4) as anyptr as ptr<u32>) as int
        var n = *((at + 8) as anyptr as ptr<u32>) as int
        // The first are the scopes themselves, each its own parent.
        var parent = at + 32 + 8 * (names + 1) + 8 * names + 4 * n
        var roots = 0
        for roots < n && parent + 4 * n <= at + m[1] && *((parent + 4 * roots) as anyptr as ptr<u32>) as int == roots {
            roots += 1
        }
        indexed = n - roots
        indexed_at = *((at + 24) as anyptr as ptr<f64>)
    }
    mac.unmap(m[0], m[1])
}

// The launcher is through with the disk.
pub fn walked(bool well) {
    walking = false
    walked_by = 0
    failed = !well
    read_index()
}

pub fn counted(int n) { if !walking && indexed >= 0 { indexed = n } }

pub fn seen(int n) {
    walking = true
    failed = false
    walked_by = n
}

// The index is made now.
fn reading():bool { return store.on('files', false) && allowed[1] && !failed && (walking || indexed < 0) && scoped() }

fn scoped():bool { return store.list('files.scopes', store.FOLDERS).len() > 0 }

// Asks the launcher how many there are; it answers with one of the two above.
pub fn count() {
    var each = 1.0
    if reading() { each = TURNS }
    if !store.on('files', false) || !allowed[1] || pal.now < counted_at + each - 0.01 { return }
    counted_at = pal.now
    mac.tell('count')
}

fn index_state():string {
    if !store.on('files', false) { return words.t('Not indexed') }
    if !allowed[1] { return words.t('Waiting for Full Disk Access') }
    if !scoped() { return str.trim(words.fill2(words.t('%@ items · Built %@'), '0', mac.date(pal.clock(), 2))) }
    if failed { return words.t('The last build failed') }
    if reading() { return words.fill(words.t('Indexing… %@ items'), pal.grouped(walked_by)) }
    return str.trim(words.fill2(words.t('%@ items · Built %@'), pal.grouped(indexed), mac.date(indexed_at, 2)))
}

const TURNS = 0.1

// The system's small one: a step to the right each time, and each part paler than the one it follows.
fn spinner(ptr<core.ui_core_t> ui, f32 x, f32 y) {
    var step = (pal.now / TURNS) as int
    ink.paint(ui, x, y, 10.0, 10.0, fn(ptr<core.painter_t> p) {
        [f32; 8] tones = [0.51, 0.44, 0.37, 0.335, 0.305, 0.235, 0.17, 0.10]
        [f32; 8] across = [0.0, 0.7071, 1.0, 0.7071, 0.0, -0.7071, -1.0, -0.7071]
        var i = 0
        for i < 8 {
            var a = across[i]
            var b = across[(i + 6) % 8]
            p.line(5.0 + a * 2.0, 5.0 + b * 2.0, 5.0 + a * 5.0, 5.0 + b * 5.0, 1.0, ink.color(ink.shade(tones[(step - i) & 7])))
            i += 1
        }
    })
    pal.due(TURNS)
}

// What is typed for the list of what to leave out.
pal.field_t pattern = pal.field_t{}

fn file_search(ptr<core.ui_core_t> ui) {
    form.card()
    form.feature(ui, 'files', false, 'doc.text.magnifyingglass', ink.BLUE, 'Enable File Search', 'Indexes your disk for instant results. Needs Full Disk Access.')
    var on = store.on('files', false)
    form.when(ui, on, fn(ptr<core.ui_core_t> ui) { form.turn(ui, 'files.launcher', false, 'Include file results in the launcher', '') })
    if mac.can('permissions') { disk_access(ui) }
    form.when(ui, on, file_rows)
}

fn disk_access(ptr<core.ui_core_t> ui) {
    form.section(ui, 'Full Disk Access')
    var more = 'Nacoo can index every folder.'
    if !allowed[1] { more = 'File Search can’t index without it.' }
    access(ui, 1, '', 0, 'Full Disk Access', more, 'Required', 'Open Privacy Settings…')
    if !allowed[1] { form.footer(ui, words.t('File Search builds a private index on this Mac. In System Settings, open Privacy & Security › Full Disk Access and select Nacoo. If Nacoo isn’t listed, click + and choose it from Applications.')) }
}

fn file_rows(ptr<core.ui_core_t> ui) {
    form.section(ui, 'Index')
    if form.row(54.0) {
        form.titled(ui, form.IN, 'Indexed Items', 400, form.y + 10.0)
        f32 x = form.IN
        if reading() {
            spinner(ui, x, form.y + 30.5)
            x += 14.0
        }
        ink.put(ui, ink.text_pic(index_state(), 13.0, 400, mac.DIGITS, form.end - x - 60.0, ink.label2()), x, form.y + 28.0)
        if last_button(ui, words.t('Rebuild Index'), 6.0, !form.off && allowed[1] && !reading()) {
            walking = true
            walked_by = 0
            failed = false
            mac.tell('rebuild')
        }
    }
    form.footer(ui, words.t('Built once, then kept current as files change. Indexing uses extra memory only while it runs.'))
    entries.of_feature(ui, 'files')
    form.section(ui, 'Search Scopes')
    folders(ui, 'files.scopes', store.FOLDERS)
    form.turn(ui, 'files.hidden', false, 'Include hidden files', 'Files and folders whose names start with a dot, like ~/.config.')
    form.footer(ui, words.t('Only these folders and their contents are indexed. Subfolders already included do not need to be added separately.'))
    form.section(ui, 'Ignore Patterns')
    var all = store.list('files.ignores', mac.IGNORED)
    var list = str.split(all, 31)
    var i = 0
    for i < list.len() && all.len() > 0 {
        if form.row(36.0) {
            form.title(ui, form.IN, list[i], form.end - form.IN - 60.0)
            if form.cross(ui, 1) { store.put_list('files.ignores', without(all, i)) }
        }
        i += 1
    }
    list.deinit()
    if form.row(44.0) { new_pattern(ui, all) }
    form.footer(ui, words.t('Matching folders are skipped while indexing. A name like node_modules or *.tmp matches anywhere; a path like ~/Movies skips that folder.'))
}

fn stay() {}

fn add_pattern() {
    str.assign(&adding, 'files.ignores')
    str.assign(&adding_to, store.list('files.ignores', mac.IGNORED))
    add_all(str.trim(pattern.text))
    pattern.write('')
}

fn add_ignored_folders() {
    str.assign(&adding, 'files.ignores')
    str.assign(&adding_to, store.list('files.ignores', mac.IGNORED))
    add_folders()
}

fn new_pattern(ptr<core.ui_core_t> ui, string all) {
    var x = form.end
    var top = form.y + 10.0
    if all != mac.IGNORED {
        x -= form.button_width(words.t('Restore Defaults'))
        if form.button(ui, 1, x, top, words.t('Restore Defaults'), !form.off) { store.put('files.ignores', '') }
        x -= 10.0
    }
    x -= form.button_width(words.t('Add Folder…'))
    if form.button(ui, 2, x, top, words.t('Add Folder…'), !form.off) { form.after(add_ignored_folders) }
    x -= 10.0 + form.button_width(words.t('Add'))
    if form.button(ui, 3, x, top, words.t('Add'), !form.off && str.trim(pattern.text).len() > 0) { add_pattern() }
    if pattern.text.len() == 0 { ink.text(ui, form.IN, form.y + 13.75, 'node_modules, *.tmp or ~/Movies', 13.0, 400, ink.label3()) }
    form.text(ui, 4, 'pattern', &pattern, form.IN, form.y + 14.0, x - form.IN - 14.0, 13.0, stay)
}

// ↵ in a field: the new pattern goes to the list. Others give the keyboard back.
pub fn returned() {
    if form.typing == 'pattern' { add_pattern() } else { form.left() }
}

// --- emoji ------------------------------------------------------------------------------------------------------------------

fn emoji(ptr<core.ui_core_t> ui) {
    form.card()
    form.feature(ui, 'emoji', true, 'face.smiling.inverse', ink.ORANGE, 'Enable Emoji Search', 'Find and insert emoji and symbols.')
    form.when(ui, store.on('emoji', true), emoji_rows)
}

fn emoji_rows(ptr<core.ui_core_t> ui) {
    entries.of_feature(ui, 'emoji')
    form.section(ui, 'Appearance')
    form.known('Column Count', 150.0)
    if form.row(150.0) {
        form.titled(ui, form.IN, 'Column Count', 400, form.y + 14.0)
        var wide = (form.end - form.IN - 48.0) / 5.0
        var i = 0
        for i < 5 {
            columns(ui, i + 6, wide, form.IN + (wide + 12.0) * i as f32)
            i += 1
        }
    }
    form.known('Emoji Skin Tone', 48.0)
    if form.row(48.0) {
        form.name(ui, form.IN, 'Emoji Skin Tone', '')
        [string; 6] tones = ['👋', '👋🏻', '👋🏼', '👋🏽', '👋🏾', '👋🏿']
        var i = 0
        for i < 6 {
            var x = form.end - 188.0 + 32.0 * i as f32
            if store.num('emoji.tone', 0) == i { ink.round(ui, x, form.y + 10.0, 28.0, 28.0, 8.0, ink.surface()) }
            ink.center(ui, x + 14.0, form.y + 16.5, tones[i], 13.0, 400, ink.primary())
            if form.tapped(i + 1, x, form.y + 10.0, 28.0, 28.0) { store.put_num('emoji.tone', i) }
            i += 1
        }
    }
}

// The grid of emoji with `n` in a row, small: dotted lines between its cells.
fn columns(ptr<core.ui_core_t> ui, int n, f32 wide, f32 left) {
    var chosen = store.num('emoji.columns', 8) == n
    var x = ink.half(left + (wide - 72.0) / 2.0)
    var top = form.y + 42.0
    var dot = ink.border()
    var line = ink.stroke()
    if chosen {
        ink.round(ui, x, top, 72.0, 72.0, 10.0, ink.surface())
        dot = ink.tertiary()
        line = ink.border()
    }
    ui.stack().absolute().left(x).top(top).w_px(72.0).h_px(72.0).rounded(10.0).overflow_hidden().children(fn(ptr<core.ui_core_t> ui) {
        ui.canvas(core.sizing_fixed(72.0), core.sizing_fixed(72.0)).pointer_events_none().paint(fn(ptr<core.painter_t> p) { dots(p, n, ink.color(dot)) })
    })
    pal.outline(ui, x, top, 72.0, 72.0, 10.0, line)
    if chosen { ink.center(ui, x + 36.0, top + 78.0, str.of(n), 13.0, 600, ink.label()) } else { ink.center(ui, x + 36.0, top + 78.0, str.of(n), 13.0, 400, ink.label2()) }
    if form.tapped(n, left, top, wide, 94.0) { store.put_num('emoji.columns', n) }
}

// Four to a cell, on the lines inside the grid.
fn dots(ptr<core.painter_t> p, int n, render.color_t c) {
    var path = render.path_new()
    var step = 72.0 / (n * 4) as f32
    var i = 0
    for i <= n * 4 {
        var k = 0
        for k <= n * 4 {
            if (k % 4 == 0 && k > 0 && k < n * 4) || (i % 4 == 0 && i > 0 && i < n * 4) {
                var x = k as f32 * step
                var y = i as f32 * step
                path.move_to(x + 0.5, y)
                path.arc(x, y, 0.5, 0.0, 6.2831853)
                path.close()
            }
            k += 1
        }
        i += 1
    }
    p.fill_path(path, render.FILL_RULE_NON_ZERO, c)
}

// --- about ------------------------------------------------------------------------------------------------------------------

// As in tools/app/Info.plist.
const VERSION = '0.1.0'
const BUILD = '1'
const SOURCE = 'github.com/weiwenhao/nacoo'

fn about(ptr<core.ui_core_t> ui) {
    form.card()
    if form.row(223.0) {
        var mid = (form.IN + form.end) / 2.0
        var app = ink.icon_pic(paths.bundle(), 88.0)
        // The tile casts the shadow, not the box it stands in.
        ui.stack().absolute().left(mid - 35.5).top(form.y + 28.5).w_px(71.0).h_px(71.0).rounded(16.0).box_shadow(core.box_shadow_new(24.0, ink.color(0x59000000)).with_offset(0.0, 6.0)).show()
        ink.put(ui, app, mid - 44.0, form.y + 20.0)
        ink.center(ui, mid, form.y + 120.0, 'Nacoo', 22.0, 700, ink.label())
        var v = ink.text_pic(words.fill2(words.t('Version %@ (%@)'), VERSION, BUILD), 12.0, 400, mac.DIGITS, 0.0, ink.label2())
        var w = v.width + 20.0
        var x = ink.half(mid - w / 2.0)
        ink.round(ui, x, form.y + 152.5, w, 22.5, 11.25, ink.box())
        pal.outline(ui, x, form.y + 152.5, w, 22.5, 11.25, ink.stroke())
        ink.put(ui, v, x + 10.0, form.y + 156.5)
        ink.center(ui, mid + 1.0, form.y + 187.0, words.t('A native macOS launcher built for productivity. Fast, lightweight, and open source.'), 13.0, 400, ink.label2())
    }
    form.section(ui, 'Links')
    if form.row(37.5) {
        ink.put(ui, ink.symbol_pic(':github', 14.0, 400, 0, 14.0, ink.label()), form.IN + 1.0, form.y + 11.5)
        form.title(ui, form.IN + 26.0, 'GitHub', 200.0)
        var c = ink.label3()
        if form.over(form.IN, form.y, form.end - form.IN, form.h) { c = ink.label2() }
        ink.symbol(ui, form.end - 10.0, form.y + 11.0, 10.0, 16.0, 'arrow.up.right', 10.0, 600, c)
        ink.right(ui, form.end - 16.5, form.y + 11.5, SOURCE, 13.0, 400, ink.label3())
        if form.tapped(1, form.IN, form.y, form.end - form.IN, form.h) { mac.open(str.cat('https://', SOURCE)) }
    }
    if form.drawing() { ink.center(ui, (form.IN + form.end) / 2.0, form.high - 33.0, words.t('© 2026 weiwenhao · Released under Apache-2.0'), 10.0, 500, ink.label3()) }
}
