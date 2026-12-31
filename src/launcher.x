// launcher.x: the first screen: apps, panes, system actions and commands, found by what is typed
import allocator as ac
import cpui.src.core
import nacoo.src.card
import nacoo.src.files
import nacoo.src.hud
import nacoo.src.ink
import nacoo.src.items
import nacoo.src.link
import nacoo.src.mac
import nacoo.src.menu
import nacoo.src.pal
import nacoo.src.rank
import nacoo.src.store
import nacoo.src.str
import nacoo.src.words

const HEAD = 0
const ENTRY = 1
const FILE = 2
const FALLBACK = 3
const CARD = 4

type row_t = struct {
    int kind
    int at // which entry or file, or which of `heads`
    f32 y
    int slot // among the favorites, from 0, or -1
}

vec<row_t> rows = []
vec<string> heads = []
// The rows that can be selected, as places in `rows`.
vec<int> picks = []
string asked = ''
int seen_items = 0
int seen_rank = 0
int seen_store = 0
int seen_files = 0
int seen_card = 0
// The apps that run, by the hashes of their paths.
core.id_index_t running = core.id_index_t{}

pub fn start() {
    rows = vec<row_t>.alloc(&ac.heap, row_t{}, 0)
    heads = vec<string>.alloc(&ac.heap, '', 0)
    picks = vec<int>.alloc(&ac.heap, 0, 0)
    running = core.id_index_new()
}

pub fn look_running() {
    running.clear()
    var paths = str.split(mac.running(), 10)
    var i = 0
    for i < paths.len() {
        running.insert(str.hash(paths[i]), i)
        i += 1
    }
    paths.deinit()
}

fn runs(string path):bool { return running.find(str.hash(path)) >= 0 }

f32 at_y = 0.0

fn head(string title) {
    var first = rows.len() == 0
    rows.push(row_t{kind: HEAD, at: heads.len(), y: at_y, slot: -1})
    heads.push(str.keep(title))
    at_y += pal.section_height(first)
}

fn line(int kind, int at, int slot) {
    picks.push(rows.len())
    rows.push(row_t{kind: kind, at: at, y: at_y, slot: slot})
    at_y += 38.0
    if kind == CARD { at_y += card.tall - 34.0 }
}

fn blank():bool { return str.trim(pal.query.text).len() == 0 }

fn elided(string q):string {
    var n = 0
    var i = 0
    for i < q.len() {
        i += str.rune(q, i)[1]
        n += 1
    }
    if n <= 72 { return q }
    var a = 0
    var k = 0
    for k < 36 {
        a += str.rune(q, a)[1]
        k += 1
    }
    var b = a
    for k < n - 35 {
        b += str.rune(q, b)[1]
        k += 1
    }
    return str.cat3(str.sub(q, 0, a), '…', str.sub(q, b, q.len()))
}

// How high the list is, with its margins.
pub f32 tall = 0.0

// Works the rows out again when something they come from has changed.
pub fn update() {
    files.look_near(pal.query.text)
    card.ask(pal.query.text)
    if asked == pal.query.text && seen_card == card.version && seen_items == items.version && seen_rank == rank.version && seen_store == store.version && seen_files == files.version { return }
    str.assign(&asked, pal.query.text)
    seen_items = items.version
    seen_rank = rank.version
    seen_store = store.version
    seen_files = files.version
    seen_card = card.version
    var i = 0
    for i < heads.len() {
        str.drop(&heads[i])
        i += 1
    }
    str.clear<string>(&heads)
    str.clear<row_t>(&rows)
    str.clear<int>(&picks)
    at_y = 4.0
    if card.there() {
        head(words.t('Calculator'))
        line(CARD, 0, -1)
    }
    rank.answer(pal.query.text)
    i = 0
    if rank.favorites > 0 {
        head(words.t('Favorites'))
        for i < rank.favorites {
            if rank.found[i] < 0 { line(FILE, rank.found[i], i) } else { line(ENTRY, rank.found[i], i) }
            i += 1
        }
    }
    if rank.suggested > 0 {
        head(words.t('Suggestions'))
        var end = i + rank.suggested
        for i < end {
            line(ENTRY, rank.found[i], -1)
            i += 1
        }
    }
    if rank.matched > 0 {
        head(words.t('Results'))
        var end = i + rank.matched
        for i < end {
            line(ENTRY, rank.found[i], -1)
            i += 1
        }
    }
    var kind = -1
    for i < rank.found.len() {
        var k = items.all[rank.found[i]].kind
        if k != kind {
            head(items.section(k))
            kind = k
        }
        line(ENTRY, rank.found[i], -1)
        i += 1
    }
    if files.near.len() > 0 {
        head(words.t('Files'))
        i = 0
        for i < files.near.len() {
            line(FILE, files.near[i], -1)
            i += 1
        }
    }
    if !blank() && store.on('files', false) && store.on('fallback.files', true) {
        head(words.tf('Use “%@” with…', elided(str.trim(pal.query.text))))
        line(FALLBACK, 0, -1)
    }
    if rows.len() == 0 { at_y = 0.0 }
    tall = at_y + 8.0
}

pub fn count():int { return picks.len() }

fn row():ptr<row_t> {
    var s = pal.selection
    if s >= picks.len() { s = picks.len() - 1 }
    return &rows[picks[s]]
}

fn entry():ptr<items.entry_t> { return &items.all[row().at] }

// Whether the selected row can do something: an error of the calculator cannot.
pub fn acts():bool { return picks.len() > 0 && (row().kind != CARD || card.acts()) }

pub fn verb():string {
    if !acts() { return '' }
    var r = row()
    if r.kind == CARD { return words.t('Copy Answer') }
    if r.kind == FILE { return files.verb_for(r.at) }
    if r.kind == FALLBACK { return words.t('Search Files') }
    return items.verb(entry().kind)
}

// The box of the selected row in the content, for following it.
pub fn reveal() {
    if picks.len() == 0 { return }
    if pal.selection == 0 {
        pal.list.at = 0.0
        return
    }
    var r = row()
    pal.list.reveal(r.y, r.y + 38.0)
}

// --- drawing ----------------------------------------------------------------------------------------------------------------

fn entry_row(ptr<core.ui_core_t> ui, ptr<items.entry_t> e, f32 y, int slot) {
    ink.put(ui, items.icon(e, 26.0), 16.0, y + 6.0)
    if e.kind == items.APP && runs(e.id) { ink.round(ui, 27.5, y + 32.0, 3.0, 3.0, 1.5, ink.label2()) }
    f32 end = 734.0
    if slot >= 0 && pal.held { end -= pal.chord(ui, end, y + 10.0, slot) }
    if end == 734.0 || pal.chords.now < 1.0 {
        var x = ink.right(ui, 734.0, y + 11.5, items.label(e.kind), 12.0, 400, ink.fade(ink.label2(), 1.0 - pal.chords.now))
        if end == 734.0 { end = x }
    }
    var alias = e.alias
    var alias_w = ink.width(alias, 12.0, 400) + 12.0
    var keys = ''
    if e.has_hotkey { keys = keys_of(store.get(str.cat('hotkey.', e.key))) }
    // Ten between all, and eight more that never close before the end.
    end -= 28.0
    if alias.len() > 0 { end -= 10.0 + alias_w }
    if keys.len() > 0 { end -= 10.0 + pal.caps_width(keys) }
    f32 x = 52.0
    x += ink.cut(ui, x, y + 11.0, end - x, e.name, 13.0, 400, ink.label())
    if e.subtitle.len() > 0 && end - x > 40.0 { x += 10.0 + ink.cut(ui, x + 10.0, y + 11.5, end - 10.0 - x, e.subtitle, 12.0, 400, ink.label2()) }
    if alias.len() > 0 {
        ink.round(ui, x + 10.0, y + 9.5, alias_w, 19.0, 6.0, ink.surface())
        ink.text(ui, x + 16.0, y + 11.5, alias, 12.0, 400, ink.label2())
        x += 10.0 + alias_w
    }
    if keys.len() > 0 { pal.caps(ui, x + 10.0, y + 10.0, keys) }
}

// "code|mods" as it is written on keys.
pub fn keys_of(string s):string {
    var bar = str.find(s, '|', 0)
    if bar < 0 { return '' }
    return pal.key_words(str.number(s), str.number(str.sub(s, bar + 1, s.len())))
}

pub fn draw(ptr<core.ui_core_t> ui) {
    if rows.len() == 0 {
        pal.nothing(ui, 0.0, pal.W, pal.TOP, pal.BOTTOM, 'magnifyingglass', words.t('No apps found'), '')
        return
    }
    var i = 0
    for i < rows.len() {
        var r = &rows[i]
        var y = pal.TOP + r.y - pal.list.at
        f32 above = -40.0
        if r.kind == CARD { above = 0.0 - card.tall }
        if y < above || y > pal.H {
            i += 1
            continue
        }
        if r.kind == HEAD {
            pal.section(ui, 16.0, y, heads[r.at], i == 0)
            if i + 1 < rows.len() && rows[i + 1].kind == FALLBACK {
                var x = 16.0 + ink.width(heads[r.at], 11.0, 500) + 6.0
                var top = y + 12.0
                if i == 0 { top = y + 4.0 }
                ink.symbol(ui, x, top, 12.0, 14.0, 'gearshape', 9.0, 500, ink.label2()) // 11 points at imageScale(.small), drawn by the system
                if pal.tapped(60, x - 2.0, top - 2.0, 16.0, 18.0) { pal.wish = pal.TO_FALLBACKS }
            }
            i += 1
            continue
        }
        var n = pick_of(i)
        if r.kind == CARD {
            card.draw(ui, y)
            i += 1
            continue
        }
        pal.row_back(ui, 8.0, y, 734.0, 38.0, n == pal.selection)
        if r.kind == FILE {
            files.row(ui, r.at, 8.0, y, 734.0, true)
            if pal.pulled(1000 + n, pal.over_row(8.0, y, 734.0, 38.0)) { files.pull(r.at) }
        } else if r.kind == FALLBACK {
            var at = items.find('command:search-files')
            if at >= 0 { entry_row(ui, &items.all[at], y, -1) }
        } else {
            entry_row(ui, &items.all[r.at], y, r.slot)
        }
        if pal.tapped_row(1000 + n, 8.0, y, 734.0, 38.0) {
            pal.selection = n
            perform(pal.RUN)
        } else if pal.right && pal.over_row(8.0, y, 734.0, 38.0) {
            pal.selection = n
            pal.wish = pal.TO_ACTIONS
        }
        i += 1
    }
}

fn pick_of(int at):int {
    var a = 0
    var b = picks.len()
    for a < b {
        var m = (a + b) / 2
        if picks[m] < at { a = m + 1 } else { b = m }
    }
    return a
}

// --- what a row can do ------------------------------------------------------------------------------------------------------

// The key of the selected row, '' when it cannot be a favorite.
fn key():string {
    var r = row()
    if r.kind == FILE { return files.key_of(r.at) }
    if r.kind == ENTRY { return items.all[r.at].key }
    return ''
}

fn favorite():bool { return store.has('favorites', key()) }

// Its place among those that show, -1 for none. While something is asked they have none.
fn slot():int {
    if blank() && pal.selection < rank.favorites { return pal.selection }
    return -1
}

pub fn actions() {
    if picks.len() == 0 { return }
    var r = row()
    var f = slot()
    var up = f > 0
    var down = f >= 0 && f < rank.favorites - 1
    if r.kind == CARD {
        card.actions()
        return
    }
    if r.kind == FILE {
        files.menu_for(r.at, up, down)
        return
    }
    if r.kind == FALLBACK {
        menu.begin(words.t('Search Files'))
        menu.add(pal.RUN, words.t('Search Files'), 'list.bullet.rectangle', '↵')
        menu.add(pal.CONFIGURE, words.t('Configure Fallbacks…'), 'slider.horizontal.3', '')
        menu.part()
        return
    }
    var e = entry()
    menu.begin(e.name)
    var symbol = 'list.bullet.rectangle'
    if e.kind == items.APP || e.kind == items.COMMAND { symbol = 'list.dash.header.rectangle' }
    menu.add(pal.RUN, items.verb(e.kind), symbol, '↵')
    if e.kind == items.APP || e.kind == items.PANE { menu.add(pal.SECOND, words.t('Show in Finder'), 'folder', '⌘↵') }
    menu.favorite(favorite(), up, down)
    menu.add(pal.COPY_ONE, words.t('Copy Deeplink'), 'link', '⇧⌘C')
    if rank.known(e.key) { menu.add(pal.RESET, words.t('Reset Ranking'), 'arrow.counterclockwise', '') }
    menu.add(pal.HIDE, words.t('Hide from Search'), 'eye.slash', '⇧⌘H')
    if e.kind == items.APP && runs(e.id) {
        menu.add(pal.RESTART, words.t('Restart Application'), 'arrow.clockwise', '⌘R')
        menu.part()
        menu.add(pal.QUIT, words.t('Quit Application'), 'power', '⌃⇧Q')
        if mac.can('force-quit') { menu.add(pal.FORCE, words.t('Force Quit Application'), 'xmark.circle', '⌃⌥⇧Q') }
    }
}

pub fn command(string id) {
    if id == 'command:calculator-history' { pal.wish = pal.TO_SUMS } else if id == 'command:clipboard-history' { pal.wish = pal.TO_CLIPS } else if id == 'command:paste-sequentially' { pal.wish = pal.TO_PASTE_NEXT } else if id == 'command:search-emoji' { pal.wish = pal.TO_EMOJI } else if id == 'command:search-files' { pal.wish = pal.TO_FILES } else if id == 'command:settings' { pal.wish = pal.TO_SETTINGS } else if id == 'command:about' { pal.wish = pal.TO_ABOUT } else if id == 'command:quit' { pal.wish = pal.TO_QUIT }
}

pub fn run(ptr<items.entry_t> e, string query) {
    var term = query
    if term.len() > 0 && rank.names_kind(e.kind, term) > 0 { term = '' }
    var id = str.sub(e.id, 0, e.id.len())
    var kind = e.kind
    var key = e.key
    if kind == items.COMMAND {
        command(id)
    } else if kind == items.ACTION {
        str.assign(&pal.action, str.sub(id, 14, id.len()))
    } else {
        pal.leave = 2
        if kind == items.APP { mac.open(id) } else { mac.open(str.cat('x-apple.systempreferences:', key)) }
    }
    rank.visit(key, term)
}

// Changes places with the next favorite that shows; there may be others between them that do not.
fn swap(int by):bool {
    var f = slot()
    if f < 0 || f + by < 0 || f + by >= rank.favorites { return false }
    var all = store.get('favorites')
    var a = store.list_at(all, key())
    pal.selection += by
    pal.follow = 2
    var b = store.list_at(all, key())
    var keys = str.split(all, 31)
    var moved = keys[a]
    keys[a] = keys[b]
    keys[b] = moved
    store.put('favorites', store.joined(keys))
    keys.deinit()
    return true
}

pub fn perform(int what):bool {
    if what >= pal.SLOT {
        var n = what - pal.SLOT
        if !blank() || n >= rank.favorites { return false }
        if rank.found[n] < 0 { return files.act(rank.found[n], pal.RUN) }
        run(&items.all[rank.found[n]], '')
        return true
    }
    if picks.len() == 0 { return false }
    var r = row()
    if r.kind == CARD { return card.perform(what) }
    if r.kind == FALLBACK {
        if what == pal.CONFIGURE { pal.wish = pal.TO_FALLBACKS } else if what == pal.RUN { pal.wish = pal.TO_FIND } else { return false }
        return true
    }
    if what == pal.FAVORITE {
        var f = slot()
        store.list_set('favorites', key(), !favorite())
        if blank() {
            pal.selection = 0
            if f > 0 { pal.selection = f - 1 }
            pal.follow = 2
        }
        return true
    }
    if what == pal.UP { return swap(-1) }
    if what == pal.DOWN { return swap(1) }
    if r.kind == FILE { return files.act(r.at, what) }
    var e = entry()
    if what == pal.RUN {
        run(e, str.trim(pal.query.text))
        return true
    }
    if what == pal.SECOND {
        if e.kind != items.APP && e.kind != items.PANE { return false }
        pal.leave = 2
        mac.reveal(e.id)
        return true
    }
    if what == pal.COPY_ONE {
        pal.leave = 2
        mac.clip_text(link.to(e))
        hud.say(words.t('Deeplink copied'), hud.GOOD)
        return true
    }
    if what == pal.RESET {
        rank.forget(e.key)
        return true
    }
    if what == pal.HIDE {
        store.list_set('hidden', e.key, true)
        if pal.selection >= picks.len() - 1 && pal.selection > 0 { pal.selection -= 1 }
        pal.follow = 2
        return true
    }
    if e.kind != items.APP || !runs(e.id) { return false }
    if what == pal.RESTART {
        pal.leave = 2
        mac.restart(e.id)
        return true
    }
    if what == pal.QUIT || (what == pal.FORCE && mac.can('force-quit')) {
        var before = mac.target()
        pal.leave = 1
        if str.ends(before, str.cat('\t', e.id)) { pal.leave = 2 }
        mac.quit(e.id, what == pal.FORCE)
        return true
    }
    return false
}
