// files.x: files by name, from the index on disk: the screen, and the hits among the launcher's rows
import allocator as ac
import cpui.src.core
import libc
import nacoo.src.dialog
import nacoo.src.disk
import nacoo.src.hud
import nacoo.src.ink
import nacoo.src.mac
import nacoo.src.menu
import nacoo.src.pal
import nacoo.src.paths
import nacoo.src.reader
import nacoo.src.store
import nacoo.src.str
import nacoo.src.words

// Counts changes of what was found.
pub int version = 1
pub vec<disk.hit_t> found = []
// The files among the favorites, in their order. A row of the launcher has one of `found`, or -1 - i for the i-th of these.
vec<disk.hit_t> favored = []
int favored_at = 0
// The launcher's rows for its query.
pub vec<int> near = []

pub fn start() {
    found = vec<disk.hit_t>.alloc(&ac.heap, disk.hit_t{}, 0)
    favored = vec<disk.hit_t>.alloc(&ac.heap, disk.hit_t{}, 0)
    near = vec<int>.alloc(&ac.heap, 0, 0)
    page = reader.reader()
}

// --- the index --------------------------------------------------------------------------------------------------------------

fn scopes():string { return store.list('files.scopes', store.FOLDERS) }
fn ignored():string { return store.list('files.ignores', mac.IGNORED) }

// Without leave to read all files nothing is looked for: the system would ask for one folder after the other.
bool allowed = false
bool failed = false
// What the index is made of, '' while there is none.
string made = ''

fn index():string { return store.path('index') }

// Has the index as the settings say now.
pub fn apply() {
    allowed = mac.allowed(1, false)
    if !store.on('files', false) || !allowed || scopes().len() == 0 {
        // One may be left from when this program did not run.
        mac.no_index(index())
        if made.len() == 0 { return }
        str.assign(&made, '')
        disk.there = false
        again()
        return
    }
    var now = str.cat3(scopes(), '\n', str.cat3(ignored(), '\n', store.get('files.hidden')))
    if now == made { return }
    str.assign(&made, now)
    failed = false
    mac.index(store.lines(scopes()), store.lines(ignored()), store.on('files.hidden', false), index())
}

// The palette comes: the leave to read all files may have been given or taken.
pub fn coming() { if store.on('files', false) && mac.allowed(1, false) != allowed { apply() } }

pub fn rebuild() {
    failed = false
    if made.len() > 0 { mac.index_anew() }
}

// How many files were seen, while all are read.
int so_far = 0
f64 counted_at = 0.0

pub fn seen(int n) { so_far = n }

// Has the system layer say how many: `seen` gets it.
fn count_seen() {
    const EVERY = 0.1
    if pal.now >= counted_at + EVERY - 0.01 {
        counted_at = pal.now
        mac.index_count()
    }
    pal.due(EVERY)
}

// All was read anew, or that failed.
pub fn indexed(int count) {
    if made.len() == 0 || (failed && count < 0) { return }
    failed = count < 0
    so_far = 0
    again()
}

// Something came or went. What was found for words stays as it is until they change: a list does not move under the pointer.
pub fn changed() { if made.len() > 0 && (asked.len() == 0 || !disk.there) { again() } }

// --- what is found ----------------------------------------------------------------------------------------------------------

string asked = ''
int asked_filter = -1

// What was found is of another index.
fn again() {
    asked_filter = -1
    version += 1
}

fn ask(string query, int filter) {
    var q = str.trim(query)
    if q == asked && filter == asked_filter { return }
    str.assign(&asked, q)
    asked_filter = filter
    version += 1
    if made.len() == 0 { disk.clear(&found) } else { disk.search(q, filter, &found) }
}

const FAVORITE = 'file:'

fn is_favorite(ptr<disk.hit_t> h):bool { return store.has('favorites', key(h)) }

// What the list of favorites knows a file by.
fn key(ptr<disk.hit_t> h):string {
    if h.folder { return str.cat3(FAVORITE, h.path, '/') }
    return str.cat(FAVORITE, h.path)
}

pub fn key_of(int at):string { return key(hit(at)) }

fn favorites() {
    if favored_at == store.version { return }
    favored_at = store.version
    disk.clear(&favored)
    if !store.on('files', false) { return }
    var keys = str.split(store.get('favorites'), 31)
    var i = 0
    for i < keys.len() {
        if str.starts(keys[i], FAVORITE) {
            var folder = str.ends(keys[i], '/')
            var end = keys[i].len()
            if folder { end -= 1 }
            favored.push(disk.hit(str.sub(keys[i], FAVORITE.len(), end), folder))
        }
        i += 1
    }
    keys.deinit()
}

fn hit(int at):ptr<disk.hit_t> {
    if at < 0 { return &favored[-1 - at] }
    return &found[at]
}

// The rows the launcher has for `query`, in `near`: the favorites with all its words, then the best of the index.
pub fn look_near(string query) {
    favorites()
    str.clear<int>(&near)
    var q = str.trim(query)
    if q.len() == 0 || !store.on('files', false) { return }
    var terms = disk.terms(q)
    var i = 0
    for i < favored.len() && terms.len() > 0 && near.len() < 5 {
        var name = mac.fold_name(paths.name(favored[i].path))
        var k = 0
        for k < terms.len() && str.has(name, terms[k]) {
            k += 1
        }
        if k == terms.len() { near.push(-1 - i) }
        i += 1
    }
    // Less than three letters are in too many names.
    if store.on('files.launcher', false) && (str.count(q) >= 3 || (terms.len() == 0 && disk.place(q).len() > 0)) {
        ask(q, 0)
        i = 0
        for i < found.len() && near.len() < 5 {
            if !is_favorite(&found[i]) { near.push(i) }
            i += 1
        }
    }
    terms.deinit()
}

// --- the screen's list ------------------------------------------------------------------------------------------------------

// How high the list is, with its margins.
pub f32 tall = 0.0

pub fn update() {
    ask(pal.query.text, pal.filter)
    tall = 34.0 + 38.0 * found.len() as f32
}

pub fn count():int { return found.len() }

pub fn verb():string {
    if !allowed { return words.t('Open Privacy Settings') }
    if found.len() == 0 { return '' }
    return verb_for(pal.selection)
}

pub fn verb_for(int at):string {
    if hit(at).folder { return words.t('Open Folder') }
    return words.t('Open File')
}

pub fn reveal() {
    var y = 26.0 + 38.0 * pal.selection as f32
    if pal.selection == 0 { pal.list.at = 0.0 } else { pal.list.reveal(y, y + 38.0) }
}

// What a letter has beyond its place still shows at the ends.
const OVER = 4.0

// A row at (x, y): in the launcher with where the file is and what.
pub fn row(ptr<core.ui_core_t> ui, int at, f32 x, f32 y, f32 w, bool launcher) {
    var h = hit(at)
    var name = paths.name(h.path)
    ink.put(ui, ink.fitted_pic(h.path, 26.0), x + 8.0, y + 6.0)
    if launcher {
        var what = words.t('File')
        if h.folder { what = words.t('Folder') }
        var end = ink.right(ui, x + w - 8.0, y + 11.5, what, 12.0, 400, ink.label2()) - 20.0
        var t = ink.text_pic(name, 13.0, 400, mac.MIDDLE, end - 44.0 - x, ink.label())
        ink.put(ui, t, x + 44.0, y + 11.0)
        var from = x + 54.0 + t.width
        if end - from > 20.0 { ink.put(ui, ink.text_pic(paths.home(paths.folder(h.path)), 12.0, 400, mac.MIDDLE, end - from, ink.label2()), from, y + 11.5) }
        return
    }
    f32 room = w - 72.0
    f32 left = x + 44.0
    // Half the folders found are some `src`: they are named with what they are in.
    var up = paths.folder(h.path)
    if !h.folder || up == paths.folder(up) {
        ink.put(ui, ink.text_pic(name, 13.0, 400, mac.MIDDLE, room, ink.label()), left, y + 11.0)
        return
    }
    // One line in two tones: it is set twice, and each shows on its side.
    up = str.cat(paths.name(up), mac.SLASH)
    var whole = str.cat(up, name)
    var side = ink.first_width(up, name, room)
    ink.within(ui, left - OVER, y, OVER + side, 38.0, fn(ptr<core.ui_core_t> ui) { ink.put(ui, ink.text_pic(whole, 13.0, 400, mac.MIDDLE, room, ink.label2()), OVER, 11.0) })
    ink.within(ui, left + side, y, room - side + OVER, 38.0, fn(ptr<core.ui_core_t> ui) { ink.put(ui, ink.text_pic(whole, 13.0, 400, mac.MIDDLE, room, ink.label()), 0.0 - side, 11.0) })
}

pub fn pull(int at) { mac.drag_out(hit(at).path) }

fn empty(ptr<core.ui_core_t> ui, string symbol, string text, string more) { pal.nothing(ui, 0.0, pal.W, pal.TOP, pal.BOTTOM, symbol, text, more) }

pub fn draw(ptr<core.ui_core_t> ui) {
    if found.len() == 0 {
        if !allowed {
            empty(ui, 'lock.shield', words.t('Full Disk Access required'), words.t('Press ↵ to open Privacy & Security, then select Nacoo under Full Disk Access.'))
        } else if made.len() > 0 && !disk.there && failed {
            empty(ui, 'exclamationmark.triangle', words.t('Couldn’t build the file index'), words.t('Try Rebuild Index in Settings ▸ File Search.'))
        } else if made.len() > 0 && !disk.there {
            empty(ui, 'externaldrive', words.t('Indexing your disk…'), words.tf('%@ items so far. Results appear when it finishes.', pal.grouped(so_far)))
            count_seen()
        } else if asked.len() == 0 { empty(ui, 'magnifyingglass', words.t('Type to search files and folders'), '') } else { empty(ui, 'magnifyingglass', none(pal.filter), '') }
        return
    }
    var title = words.t('Results')
    if asked.len() == 0 { title = words.t('Recent') }
    var y = pal.TOP + 4.0 - pal.list.at
    if y > pal.TOP - 30.0 { pal.section(ui, 16.0, y, title, true) }
    y += 22.0
    var i = 0
    if y < -38.0 { i = ((-38.0 - y) / 38.0) as int }
    for i < found.len() {
        var top = y + 38.0 * i as f32
        if top > pal.H { break }
        pal.row_back(ui, 8.0, top, 274.0, 38.0, i == pal.selection)
        row(ui, i, 8.0, top, 274.0, false)
        if pal.over_row(8.0, top, 274.0, 38.0) {
            if pal.pressed || pal.right { pal.selection = i }
            if pal.right { pal.wish = pal.TO_ACTIONS }
            if pal.pressed && pal.clicks == 2 { perform(pal.RUN) }
        }
        if pal.pulled(1000 + i, pal.over_row(8.0, top, 274.0, 38.0)) { pull(i) }
        i += 1
    }
}

// --- the preview ------------------------------------------------------------------------------------------------------------

// What is known of the file that is shown.
string shown = ''
int shown_version = 0
bool folder = false
string sort = ''
string size = ''
string created = ''
string modified = ''
// What stands in it, if it is a text.
string head = ''
bool is_text = false
reader.reader_t page = reader.reader_t{}
pal.list_t about = pal.list_t{}

// As much of a text as is read of it.
const HEAD = 262144

fn look(ptr<disk.hit_t> h) {
    if shown == h.path && shown_version == version { return }
    shown_version = version
    if shown == h.path { return }
    str.assign(&shown, h.path)
    folder = h.folder
    about.at = 0.0
    page.begin()
    str.assign(&size, '')
    str.assign(&created, '')
    str.assign(&modified, '')
    var f = str.split(mac.facts(h.path), 9)
    if f.len() >= 5 && f[0] != '-' {
        if f[0] == 'f' { str.assign(&size, mac.bytes(str.number(f[1]))) }
        str.assign(&created, mac.date(str.number(f[2]) as f64, 1))
        str.assign(&modified, mac.date(str.number(f[3]) as f64, 1))
    }
    str.assign(&sort, str.capital(mac.kind(h.path)))
    if sort.len() == 0 { if folder { str.assign(&sort, words.t('Folder')) } else { str.assign(&sort, words.t('File')) } }
    str.assign(&head, '')
    // There is nothing to read in an empty one.
    is_text = !folder && paths.may_be_text(h.path) && f.len() > 1 && f[0] == 'f' && f[1] == '0'
    f.deinit()
    if folder || is_text || !paths.may_be_text(h.path) { return }
    var m = mac.mapped(h.path)
    if m[0] == null { return }
    var n = m[1]
    if n > HEAD { n = HEAD }
    var good = str.utf8(m[0], n)
    // A character may be cut where the reading ends.
    if good == n || (n < m[1] && n - good < 4) {
        is_text = true
        str.assign(&head, str.at(m[0], good))
    }
    mac.unmap(m[0], m[1])
}

const STAGE = 244.6875 // 435 wide, 16 to 9

f32 fact_y = 0.0

fn fact(ptr<core.ui_core_t> ui, string label, string value) {
    if value.len() == 0 { return }
    if fact_y > 30.0 {
        ink.round(ui, 0.0, ink.half(fact_y), 435.0, 1.0, 0.0, ink.divider())
        fact_y += 1.0
    }
    var y = ink.half(fact_y + 4.0)
    var w = ink.text(ui, 0.0, y, label, 10.0, 400, ink.label2())
    var v = ink.text_pic(value, 10.0, 400, mac.MIDDLE, 413.0 - w, ink.label())
    ink.put(ui, v, 435.0 - v.width, y)
    fact_y += 21.0
}

fn stage(ptr<core.ui_core_t> ui, string path) {
    f32 y = pal.TOP + 12.0
    f32 h = STAGE - 12.0
    if folder {
        ink.layers(ui, 303.0, y, 435.0, h - 1.0, 'folder', 26.0, 400, ink.label3())
        return
    }
    if is_text {
        ink.round(ui, 303.0, y, 435.0, h, 10.0, ink.paper())
        if pal.over(303.0, y, 435.0, h) && ui.ctx.input.scroll != 0.0 { page.pane.scroll(ui.ctx.input.scroll) }
        page.show(ui, head, 311.0, y + 2.5, 419.0, h - 2.5, mac.FIXED, 13.0, ink.primary())
        page.pane.bar(ui, 71, 738.0, y)
    } else {
        var p = ink.thumb_pic(path, 435.0, h, false)
        f32 up = 0.0
        if !p.ok && ink.is_bare(path) {
            p = ink.icon_pic(path, h - 28.0)
            up = 5.0
        }
        if p.ok { ink.fill(ui, p, 520.5 - p.w / 2.0, y + (h - p.h) / 2.0 - up, p.w, p.h, 0.0) }
    }
    pal.outline(ui, 303.0, y, 435.0, h, 10.0, ink.stroke())
}

// The right side: the file itself, and below it what is known of it.
pub fn draw_side(ptr<core.ui_core_t> ui) {
    if found.len() == 0 { return }
    var h = &found[pal.selection]
    look(h)
    ink.round(ui, 290.0, pal.TOP, 1.0, pal.BOTTOM - pal.TOP, 0.0, ink.separator())
    stage(ui, h.path)
    f32 top = pal.TOP + STAGE
    about.view = pal.BOTTOM - top
    if pal.over(291.0, top, 459.0, about.view) && ui.ctx.input.scroll != 0.0 { about.scroll(ui.ctx.input.scroll) }
    about.limit()
    ui.stack().absolute().left(303.0).top(ink.half(top)).w_px(435.0).h_px(pal.H - ink.half(top)).overflow_hidden().children(fn(ptr<core.ui_core_t> ui) {
        fact_y = 28.0 - about.at
        ink.text(ui, 0.0, fact_y - 20.0, words.t('Information'), 11.0, 500, ink.label2())
        fact(ui, words.t('Name'), paths.name(h.path))
        fact(ui, words.t('Where'), paths.home(paths.folder(h.path)))
        fact(ui, words.t('Type'), sort)
        fact(ui, words.t('Size'), size)
        fact(ui, words.t('Created'), created)
        fact(ui, words.t('Modified'), modified)
        about.content = fact_y + about.at + 8.0
    })
}

// --- the kinds --------------------------------------------------------------------------------------------------------------

const FILTERS = 7

pub fn filter_name(int f):string {
    if f == 1 { return words.t('Folders') }
    if f == 2 { return words.t('Documents') }
    if f == 3 { return words.t('Images') }
    if f == 4 { return words.t('Audio') }
    if f == 5 { return words.t('Videos') }
    if f == 6 { return words.t('Archives') }
    return words.t('All Types')
}

pub fn filter_symbol(int f):string {
    if f == 1 { return 'folder' }
    if f == 2 { return 'doc.text' }
    if f == 3 { return 'photo' }
    if f == 4 { return 'waveform' }
    if f == 5 { return 'film' }
    if f == 6 { return 'archivebox' }
    return 'list.bullet'
}

fn none(int f):string {
    if f == 1 { return words.t('No folders found') }
    if f == 2 { return words.t('No documents found') }
    if f == 3 { return words.t('No images found') }
    if f == 4 { return words.t('No audio found') }
    if f == 5 { return words.t('No videos found') }
    if f == 6 { return words.t('No archives found') }
    return words.t('No files found')
}

pub fn filters() {
    menu.begin('')
    var f = 0
    for f < FILTERS {
        menu.add(f + 1, filter_name(f), filter_symbol(f), '')
        f += 1
    }
    menu.show(menu.FILTER, pal.filter, 200.0)
}

// --- what can be done -------------------------------------------------------------------------------------------------------

pub fn actions() { menu_for(pal.selection, false, false) }

// `up` and `down`: it is a favorite in the launcher that can go there.
pub fn menu_for(int at, bool up, bool down) {
    var h = hit(at)
    var symbol = 'doc'
    if h.folder { symbol = 'folder' }
    menu.begin(paths.name(h.path))
    menu.add(pal.RUN, verb_for(at), symbol, '↵')
    menu.add(pal.SECOND, words.t('Show in Finder'), 'folder', '⌘↵')
    if !h.folder && paths.previews(h.path) && mac.can('quick-look') { menu.add(pal.LOOK, words.t('Quick Look'), 'eye', '⌘Y') }
    if mac.can('share') { menu.add(pal.SHARE, words.t('Share…'), 'square.and.arrow.up', '') }
    menu.favorite(is_favorite(h), up, down)
    menu.add(pal.COPY_ONE, words.t('Copy File'), 'doc.on.clipboard', '⇧⌘C')
    menu.part()
    var to = pal.target_name()
    if to.len() == 0 { to = words.t('Paste File') } else { to = words.tf('Paste File to %@', to) }
    if mac.can('paste') { menu.add(pal.PASTE_FILE, to, pal.paste_symbol('doc.on.clipboard'), '⇧⌘V') }
    menu.add(pal.COPY_NAME, words.t('Copy Name'), 'doc.on.clipboard', '⌥⌘C')
    menu.add(pal.COPY_PATH, words.t('Copy Path'), 'doc.on.clipboard', '⌃⌘C')
    menu.add(pal.DELETE, words.t('Move to Trash'), 'trash', '⌃X')
    menu.part()
    menu.danger()
}

pub fn perform(int what):bool {
    if !allowed && what == pal.RUN {
        pal.leave = 2
        mac.allowed(1, true)
        return true
    }
    if found.len() == 0 { return false }
    return act(pal.selection, what)
}

fn trash(ptr<disk.hit_t> h) {
    var name = paths.name(h.path)
    if !mac.trash(h.path) {
        dialog.ask(dialog.NO_MORE, 'trash', words.tf('Couldn’t Move %@ to Trash', name), mac.why(), words.t('OK'), '', dialog.FAILED, dialog.nothing)
        return
    }
    hud.say(words.t('Moved to Trash'), hud.GOOD)
    var i = 0
    for i < found.len() {
        if found[i].path == h.path {
            str.drop(&found[i].path)
            str.remove<disk.hit_t>(&found, i)
            version += 1
            return
        }
        i += 1
    }
}

// The system could not open a file: its path, a tab, and why.
pub fn unopened(string text) {
    var tab = str.find(text, '\t', 0)
    var path = str.sub(text, 0, tab)
    var symbol = 'doc'
    if str.starts(mac.facts(path), 'd') { symbol = 'folder' }
    dialog.ask(dialog.NO_MORE, symbol, words.tf('Couldn’t Open %@', paths.name(path)), words.t(str.sub(text, tab + 1, text.len())), words.t('OK'), '', dialog.FAILED, dialog.nothing)
}

pub fn act(int at, int what):bool {
    var h = hit(at)
    if what == pal.RUN {
        pal.leave = 2
        mac.open(h.path)
    } else if what == pal.SECOND {
        pal.leave = 2
        mac.reveal(h.path)
    } else if what == pal.LOOK {
        if h.folder || !paths.previews(h.path) { return false }
        if mac.quick_looking() { mac.no_quick_look() } else { mac.quick_look(h.path) }
    } else if what == pal.SHARE {
        mac.share(h.path, pal.W, pal.H / 2.0, 0.0, 0.0)
    } else if what == pal.FAVORITE {
        store.list_set('favorites', key(h), !is_favorite(h))
    } else if what == pal.COPY_ONE {
        mac.clip_files(h.path)
        hud.say(words.t('Copied file'), hud.GOOD)
    } else if what == pal.PASTE_FILE && mac.can('paste') {
        pal.leave = 1
        if mac.clip_files(h.path) { mac.paste(80) }
    } else if what == pal.COPY_NAME {
        mac.clip_text(paths.name(h.path))
        hud.say(words.t('Copied name'), hud.GOOD)
    } else if what == pal.COPY_PATH {
        mac.clip_text(h.path)
        hud.say(words.t('Copied path'), hud.GOOD)
    } else if what == pal.DELETE { trash(h) } else { return false }
    return true
}
